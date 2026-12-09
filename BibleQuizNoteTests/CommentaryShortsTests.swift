import XCTest
@testable import BibleQuizNote

/// 해설 쇼츠 — 응답 해석(200·402·404·오류)·자막 넘김(파일 길이 비례·기기 음성·글만)·일시정지·닫기·배경 음악 hold·글자.
/// 계약: ~/bible-quiz-artifacts/2026-12-09/commentary-shorts/CONTRACT.md
@MainActor
final class CommentaryShortsTests: XCTestCase {
    /// 가짜 타이머 — 취소 표시는 격리 없는 상자에 둔다
    final class FakeTimer {
        let seconds: Double
        let fire: @MainActor () -> Void
        var cancelled = false
        init(seconds: Double, fire: @escaping @MainActor () -> Void) { self.seconds = seconds; self.fire = fire }
    }

    /// 가짜 바깥 세상 — 타이머·음성·파일을 손으로 움직인다
    @MainActor
    final class Fake {
        var reply: ApiResult = .network(message: NetworkMessages.offline)
        var requests: [String] = []
        var voiceAvailable = true
        var spoken: [String] = []
        var speechDone: (@MainActor (Bool) -> Void)?
        var speechStops = 0
        var files: [URL] = []
        var events: CommentaryAudioEvents?
        var filePauses = 0
        var fileResumes = 0
        var fileStops = 0
        var timers: [FakeTimer] = []
        var holds: [Bool] = []
        var announced: [String] = []

        /// 아직 취소되지 않은 마지막 타이머
        var liveTimer: Int? { timers.lastIndex { !$0.cancelled } }
        var liveSeconds: Double? { liveTimer.map { timers[$0].seconds } }

        func fire() {
            guard let i = liveTimer else { XCTFail("살아 있는 타이머가 없다"); return }
            timers[i].cancelled = true
            timers[i].fire()
        }

        func finishSpeech(_ ok: Bool = true) {
            let done = speechDone
            speechDone = nil
            done?(ok)
        }

        var deps: CommentaryShortsDeps {
            CommentaryShortsDeps(
                get: { path in
                    await MainActor.run { self.requests.append(path) }
                    return await MainActor.run { self.reply }
                },
                origin: { URL(string: "https://example.test")! },
                hasDeviceVoice: { self.voiceAvailable },
                speak: { text, done in
                    self.spoken.append(text)
                    self.speechDone = done
                },
                stopSpeech: { self.speechStops += 1; self.speechDone = nil },
                playFile: { url, events in self.files.append(url); self.events = events },
                pauseFile: { self.filePauses += 1 },
                resumeFile: { self.fileResumes += 1 },
                stopFile: { self.fileStops += 1 },
                after: { seconds, fire in
                    let timer = FakeTimer(seconds: seconds, fire: fire)
                    self.timers.append(timer)
                    return { timer.cancelled = true }
                },
                hold: { self.holds.append($0) },
                announce: { self.announced.append($0) })
        }
    }

    private func ok(_ json: String) -> ApiResult { .ok(status: 200, data: Data(json.utf8)) }

    private func body(audio: String? = nil, free: Int? = nil, lines: [String] = ["첫 문장이에요.", "두 번째 문장이에요.", "세 번째."]) -> ApiResult {
        let quoted = lines.map { "\"\($0)\"" }.joined(separator: ",")
        let a = audio.map { "\"\($0)\"" } ?? "null"
        let f = free.map(String.init) ?? "null"
        return ok(#"{"verseId":7,"reference":"요한복음 3:16","lines":[\#(quoted)],"audioUrl":\#(a),"fullHref":"/bible/43/3#v16","remainingFree":\#(f)}"#)
    }

    private func opened(_ f: Fake) async -> CommentaryShortsModel {
        let m = CommentaryShortsModel(verseId: 7, deps: f.deps)
        await m.open()
        return m
    }

    // MARK: 글자 — 웹·안드로이드와 같다

    func testCopyMatchesContract() {
        XCTAssertEqual(CommentaryShortsCopy.button, "🎬 해설 보기")
        XCTAssertEqual(CommentaryShortsCopy.missing, "이 말씀의 해설은 아직 준비 중이에요")
        XCTAssertEqual(CommentaryShortsCopy.limit, "오늘 무료 해설 쇼츠는 다 봤어요. 구독하면 언제든 볼 수 있어요.")
        XCTAssertEqual(CommentaryShortsCopy.freeUsed, "오늘 무료 해설 쇼츠를 봤어요 · 구독하면 언제든 볼 수 있어요")
        XCTAssertEqual(CommentaryShortsCopy.full, "해설 전문 보기")
        XCTAssertEqual(CommentaryShortsCopy.replay, "다시 보기")
        XCTAssertEqual(CommentaryShortsCopy.step(0, 4), "1/4")
        XCTAssertEqual(CommentaryShortsRules.path(45318), "/api/shorts/commentary?verseId=45318")
        // 구독 단추 자리 이름이 SubscribeGate 가 받는 모양이어야 단추가 표지를 단다
        XCTAssertEqual(SubscribeGate.from(CommentaryShortsCopy.subscribeFrom), "commentary_shorts")
    }

    // MARK: 응답 해석

    func testDecodeKeepsLinesAndDropsBlank() {
        let r = body(free: 0, lines: ["하나.", "  ", "둘."])
        guard case .ready(let s) = CommentaryShortsRules.outcome(r) else { return XCTFail("ready 가 아니다") }
        XCTAssertEqual(s.lines, ["하나.", "둘."])
        XCTAssertEqual(s.reference, "요한복음 3:16")
        XCTAssertEqual(s.remainingFree, 0)
        XCTAssertNil(s.audioUrl)
    }

    func testSubscriberHasNilRemainingFree() {
        guard case .ready(let s) = CommentaryShortsRules.outcome(body()) else { return XCTFail("ready 가 아니다") }
        XCTAssertNil(s.remainingFree)
    }

    func testEmptyLinesIsFailure() {
        let r = body(lines: [])
        XCTAssertEqual(CommentaryShortsRules.outcome(r), .failed(CommentaryShortsCopy.failed))
    }

    func testLimitUsesServerTextOrDefault() {
        let server = ApiResult.http(status: 402, error: ApiError(error: "서버 문장", code: "SHORTS_COMMENTARY_LIMIT"))
        XCTAssertEqual(CommentaryShortsRules.outcome(server), .limit("서버 문장"))
        let bare = ApiResult.http(status: 402, error: ApiError(error: nil, code: "SHORTS_COMMENTARY_LIMIT"))
        XCTAssertEqual(CommentaryShortsRules.outcome(bare), .limit(CommentaryShortsCopy.limit))
    }

    func testMissingAndErrors() {
        let missing = ApiResult.http(status: 404, error: ApiError(error: nil, code: "NO_COMMENTARY"))
        XCTAssertEqual(CommentaryShortsRules.outcome(missing), .missing)
        let server = ApiResult.http(status: 500, error: nil)
        XCTAssertEqual(CommentaryShortsRules.outcome(server), .failed(CommentaryShortsCopy.failed))
        let offline = ApiResult.network(message: NetworkMessages.offline)
        XCTAssertEqual(CommentaryShortsRules.outcome(offline), .failed(NetworkMessages.offline))
    }

    // MARK: 순수 규칙

    func testBoundariesAreProportionalToCharacters() {
        let b = CommentaryShortsRules.boundaries(["가나", "가나다라"], total: 6)
        XCTAssertEqual(b.count, 2)
        XCTAssertEqual(b[0], 2, accuracy: 0.0001)
        XCTAssertEqual(b[1], 6, accuracy: 0.0001)
        XCTAssertEqual(CommentaryShortsRules.lineIndex(at: 0, boundaries: b), 0)
        XCTAssertEqual(CommentaryShortsRules.lineIndex(at: 1.99, boundaries: b), 0)
        XCTAssertEqual(CommentaryShortsRules.lineIndex(at: 2, boundaries: b), 1)
        XCTAssertEqual(CommentaryShortsRules.lineIndex(at: 99, boundaries: b), 1)
        XCTAssertEqual(CommentaryShortsRules.boundaries(["가"], total: 0), [])
    }

    func testSilentSecondsHasFloor() {
        XCTAssertEqual(CommentaryShortsRules.silentSeconds("짧다"), 2.5)
        let long = String(repeating: "가", count: 40)
        XCTAssertEqual(CommentaryShortsRules.silentSeconds(long), 6, accuracy: 0.0001)
    }

    func testAudioURL() {
        let origin = URL(string: "https://example.test")!
        XCTAssertEqual(CommentaryShortsRules.audioURL("https://cdn.test/a.mp3", origin: origin)?.absoluteString, "https://cdn.test/a.mp3")
        XCTAssertEqual(CommentaryShortsRules.audioURL("/tts/a.mp3", origin: origin)?.absoluteString, "https://example.test/tts/a.mp3")
        XCTAssertNil(CommentaryShortsRules.audioURL(nil, origin: origin))
        XCTAssertNil(CommentaryShortsRules.audioURL("", origin: origin))
        XCTAssertNil(CommentaryShortsRules.audioURL("//evil.test/a.mp3", origin: origin))
        XCTAssertNil(CommentaryShortsRules.audioURL("javascript:alert(1)", origin: origin))
    }

    // MARK: 기기 음성 — 문장마다 읽고, 다 읽고 2.5초가 지나야 다음

    func testDeviceVoiceWaitsForSpeechAndMinimum() async {
        let f = Fake()
        f.reply = body()
        let m = await opened(f)
        XCTAssertEqual(f.requests, ["/api/shorts/commentary?verseId=7"])
        XCTAssertEqual(m.phase, .playing)
        XCTAssertEqual(m.voice, .device)
        XCTAssertEqual(f.holds, [true])
        XCTAssertEqual(f.spoken, ["첫 문장이에요."])
        XCTAssertEqual(f.announced, ["첫 문장이에요."])
        XCTAssertEqual(f.liveSeconds, 2.5)

        // 음성이 먼저 끝나도 2.5초 전에는 넘어가지 않는다
        f.finishSpeech()
        XCTAssertEqual(m.index, 0)
        f.fire()
        XCTAssertEqual(m.index, 1)
        XCTAssertEqual(f.spoken.last, "두 번째 문장이에요.")
        XCTAssertEqual(f.announced.last, "두 번째 문장이에요.")

        // 2.5초가 먼저 지나면 음성이 끝날 때 넘어간다
        f.fire()
        XCTAssertEqual(m.index, 1)
        f.finishSpeech()
        XCTAssertEqual(m.index, 2)

        f.fire()
        f.finishSpeech()
        XCTAssertEqual(m.phase, .ended)
        XCTAssertFalse(m.freeUser)
    }

    func testNoDeviceVoiceStillAdvances() async {
        let f = Fake()
        f.voiceAvailable = false
        f.reply = body(free: 0)
        let m = await opened(f)
        XCTAssertEqual(m.voice, .silent)
        XCTAssertTrue(f.spoken.isEmpty)
        f.fire()
        XCTAssertEqual(m.index, 1)
        f.fire()
        f.fire()
        XCTAssertEqual(m.phase, .ended)
        XCTAssertTrue(m.freeUser)
    }

    func testSpeechFailureFallsBackToSilent() async {
        let f = Fake()
        f.reply = body()
        let m = await opened(f)
        f.finishSpeech(false)
        XCTAssertEqual(m.voice, .silent)
        XCTAssertEqual(m.index, 0)
        f.fire()
        XCTAssertEqual(m.index, 1)
        XCTAssertEqual(m.voice, .silent)
        XCTAssertEqual(f.spoken.count, 1)
    }

    // MARK: 음성 파일 — 길이를 글자 수 비례로 나눠 넘긴다

    func testFileAdvancesByProportionalTime() async {
        let f = Fake()
        f.reply = body(audio: "https://cdn.test/c.mp3", lines: ["가나", "가나다라"])
        let m = await opened(f)
        XCTAssertEqual(m.voice, .file)
        XCTAssertEqual(f.files.map(\.absoluteString), ["https://cdn.test/c.mp3"])
        XCTAssertEqual(f.liveSeconds, CommentaryShortsRules.audioReadyTimeout)
        f.events?.ready(6)
        XCTAssertNil(f.liveTimer, "준비되면 대기 시한을 거둔다")
        f.events?.time(1)
        XCTAssertEqual(m.index, 0)
        f.events?.time(2.5)
        XCTAssertEqual(m.index, 1)
        XCTAssertEqual(f.announced, ["가나", "가나다라"])
        // 뒤로 가는 시각은 무시
        f.events?.time(0.5)
        XCTAssertEqual(m.index, 1)
        f.events?.ended()
        XCTAssertEqual(m.phase, .ended)
        XCTAssertTrue(f.spoken.isEmpty)
    }

    func testFileFailureFallsBackToDeviceVoice() async {
        let f = Fake()
        f.reply = body(audio: "/tts/c.mp3")
        let m = await opened(f)
        XCTAssertEqual(f.files.first?.absoluteString, "https://example.test/tts/c.mp3")
        f.events?.failed()
        XCTAssertEqual(m.voice, .device)
        XCTAssertEqual(f.spoken, ["첫 문장이에요."])
    }

    func testFileNotReadyInTimeFallsBack() async {
        let f = Fake()
        f.reply = body(audio: "https://cdn.test/c.mp3")
        let m = await opened(f)
        f.fire() // 10초 시한
        XCTAssertEqual(m.voice, .device)
        // 늦게 온 파일 알림은 무시한다
        f.events?.ready(10)
        f.events?.time(9)
        XCTAssertEqual(m.index, 0)
    }

    // MARK: 일시정지·다시 보기·닫기

    func testPauseResumeDeviceRestartsLine() async {
        let f = Fake()
        f.reply = body()
        let m = await opened(f)
        m.pause()
        XCTAssertTrue(m.paused)
        XCTAssertNil(f.liveTimer)
        XCTAssertGreaterThan(f.speechStops, 0)
        // 멈춘 동안 늦게 온 음성 끝 알림은 넘기지 않는다
        f.finishSpeech()
        XCTAssertEqual(m.index, 0)
        m.resume()
        XCTAssertFalse(m.paused)
        XCTAssertEqual(f.spoken, ["첫 문장이에요.", "첫 문장이에요."])
        XCTAssertNotNil(f.liveTimer)
    }

    func testPauseResumeFile() async {
        let f = Fake()
        f.reply = body(audio: "https://cdn.test/c.mp3")
        let m = await opened(f)
        f.events?.ready(9)
        m.togglePause()
        XCTAssertEqual(f.filePauses, 1)
        m.togglePause()
        XCTAssertEqual(f.fileResumes, 1)
        XCTAssertEqual(m.voice, .file)
    }

    func testReplayStartsOverWithoutRefetch() async {
        let f = Fake()
        f.voiceAvailable = false
        f.reply = body()
        let m = await opened(f)
        f.fire(); f.fire(); f.fire()
        XCTAssertEqual(m.phase, .ended)
        m.replay()
        XCTAssertEqual(m.phase, .playing)
        XCTAssertEqual(m.index, 0)
        XCTAssertEqual(f.requests.count, 1)
        XCTAssertEqual(f.holds, [true], "다시 보기는 hold 를 다시 잡지 않는다(이미 잡혀 있다)")
    }

    func testCloseStopsAndReleasesHold() async {
        let f = Fake()
        f.reply = body(audio: "https://cdn.test/c.mp3")
        let m = await opened(f)
        m.close()
        XCTAssertEqual(f.holds, [true, false])
        XCTAssertGreaterThan(f.fileStops, 0)
        XCTAssertNil(f.liveTimer)
        m.close()
        XCTAssertEqual(f.holds, [true, false], "두 번 닫아도 한 번만 놓는다")
    }

    func testLimitDoesNotHoldOrPlay() async {
        let f = Fake()
        f.reply = .http(status: 402, error: ApiError(error: CommentaryShortsCopy.limit, code: "SHORTS_COMMENTARY_LIMIT"))
        let m = await opened(f)
        XCTAssertEqual(m.phase, .limit(CommentaryShortsCopy.limit))
        XCTAssertTrue(f.holds.isEmpty)
        XCTAssertTrue(f.spoken.isEmpty)
        XCTAssertTrue(f.files.isEmpty)
    }

    func testMissingThenRetryOnlyForFailure() async {
        let f = Fake()
        f.reply = .http(status: 404, error: ApiError(error: nil, code: "NO_COMMENTARY"))
        let m = await opened(f)
        XCTAssertEqual(m.phase, .missing)
        await m.retry()
        XCTAssertEqual(f.requests.count, 1, "준비 중인 해설은 다시 묻지 않는다")

        let g = Fake()
        let n = await opened(g)
        XCTAssertEqual(n.phase, .failed(NetworkMessages.offline))
        g.reply = body()
        await n.retry()
        XCTAssertEqual(n.phase, .playing)
        XCTAssertEqual(g.requests.count, 2)
    }
}
