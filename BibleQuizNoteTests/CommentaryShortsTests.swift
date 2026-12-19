import XCTest
@testable import BibleQuizNote

/// 해설 쇼츠 — 응답 해석(200·402·404·오류)·받기 흐름·쪽 나누기·글자. 12-10 음성 제거(글로만).
/// 계약: ~/bible-quiz-artifacts/2026-12-09/commentary-shorts/CONTRACT.md
@MainActor
final class CommentaryShortsTests: XCTestCase {
    /// 가짜 바깥 세상
    @MainActor
    final class Fake {
        var reply: ApiResult = .network(message: NetworkMessages.offline)
        var requests: [String] = []

        var deps: CommentaryShortsDeps {
            CommentaryShortsDeps(get: { path in
                await MainActor.run { self.requests.append(path) }
                return await MainActor.run { self.reply }
            })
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
        XCTAssertEqual(CommentaryShortsCopy.prev, "이전")
        XCTAssertEqual(CommentaryShortsCopy.next, "다음")
        XCTAssertEqual(CommentaryShortsCopy.stepLabel(0, 4), "4쪽 중 1쪽")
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

    // MARK: 쪽 나누기 — 웹 lib/shorts/commentary-pages.test.ts·안드와 같은 사례

    /// 가짜 칸 — 글자 수 × 글자 크기가 budget 이하면 들어간다
    private func box(_ budget: Int) -> (String, Int) -> Bool { { text, size in text.count * size <= budget } }
    private let ten = [String(repeating: "가", count: 10), String(repeating: "나", count: 10),
                       String(repeating: "다", count: 10), String(repeating: "라", count: 10)]

    func testPagesFitOnOnePageShrinkingTheFontThenSplitBySentence() {
        XCTAssertEqual(CommentaryPages.paginate(ten, fits: box(10_000)), .init(size: CommentaryPages.maxPt, pages: [ten]))
        // 43자 × 23 = 989 ≤ 1000, × 24 > 1000
        XCTAssertEqual(CommentaryPages.paginate(ten, fits: box(1000)), .init(size: 23, pages: [ten]))
        // 최소 20 에서도 안 들어가면 최소 크기로 문장 단위로
        XCTAssertEqual(CommentaryPages.paginate(ten, fits: box(450)), .init(size: CommentaryPages.minPt, pages: [Array(ten[0..<2]), Array(ten[2..<4])]))
        // 문장 하나가 칸보다 길면 그 문장만 한 쪽
        let long = [String(repeating: "가", count: 50), "짧다", "또 짧다"]
        XCTAssertEqual(CommentaryPages.paginate(long, fits: box(300)).pages, [[long[0]], [long[1], long[2]]])
        XCTAssertEqual(CommentaryPages.paginate([], fits: box(1)).pages, [])
        XCTAssertEqual(CommentaryPages.maxPt, 26)
        XCTAssertEqual(CommentaryPages.minPt, 20)
    }

    func testRealMeasureShrinksThenSplits() {
        let lines = ["요한복음 3장은 니고데모와의 대화입니다.", "밤에 찾아온 바리새인에게 예수님은 거듭남을 말씀하십니다.",
                     "16절은 그 대화의 중심입니다.", "하나님은 세상을 이처럼 사랑하셨습니다."]
        let roomy = CommentaryPages.paginate(lines) { CommentaryPages.fits($0, size: $1, width: 340, height: 2000) }
        XCTAssertEqual(roomy.pages.count, 1)
        XCTAssertEqual(roomy.size, CommentaryPages.maxPt)
        let tight = CommentaryPages.paginate(lines) { CommentaryPages.fits($0, size: $1, width: 340, height: 120) }
        XCTAssertGreaterThan(tight.pages.count, 1)
        XCTAssertEqual(tight.size, CommentaryPages.minPt)
        XCTAssertEqual(tight.pages.flatMap { $0 }, lines, "문장을 빠뜨리거나 자르지 않는다")
    }

    // MARK: 받기 흐름

    func testOpenLoadsOnceAndIgnoresLegacyAudio() async {
        let f = Fake()
        f.reply = body(audio: "https://r2.example/a.mp3", free: 0)
        let m = await opened(f)
        XCTAssertEqual(m.phase, .ready)
        XCTAssertEqual(m.lines.count, 3)
        XCTAssertTrue(m.freeUser)
        await m.open()
        XCTAssertEqual(f.requests, ["/api/shorts/commentary?verseId=7"])
    }

    func testLimitAndClosedIgnoreLateReply() async {
        let f = Fake()
        f.reply = .http(status: 402, error: ApiError(error: CommentaryShortsCopy.limit, code: "SHORTS_COMMENTARY_LIMIT"))
        let m = await opened(f)
        XCTAssertEqual(m.phase, .limit(CommentaryShortsCopy.limit))

        let g = Fake()
        g.reply = body()
        let n = CommentaryShortsModel(verseId: 7, deps: g.deps)
        n.close()
        await n.open()
        XCTAssertEqual(n.phase, .loading)
        XCTAssertTrue(g.requests.isEmpty)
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
        XCTAssertEqual(n.phase, .ready)
        XCTAssertEqual(g.requests.count, 2)
    }

    // MARK: 상태 화면 — 안드로이드 CommentaryShortsPlayer(12-19 「iOS 는 안드와 같게」)

    func testStateCardActionsMatchAndroid() {
        XCTAssertEqual(CommentaryShortsRules.cardActions(.limit("x")), [.subscribe, .close])
        XCTAssertEqual(CommentaryShortsRules.cardActions(.missing), [.close])
        XCTAssertEqual(CommentaryShortsRules.cardActions(.failed("x")), [.retry], "실패는 「다시 시도」만")
        XCTAssertEqual(CommentaryShortsRules.cardActions(.loading), [])
        XCTAssertEqual(CommentaryShortsRules.cardActions(.ready), [])
        XCTAssertEqual(CommentaryShortsCopy.closeButton, "닫기")
        XCTAssertEqual(CommentaryShortsCopy.retry, "다시 시도")
    }

    func testBackdropMatchesAndroid() {
        XCTAssertEqual(CommentaryShortsRules.backdrop, 0x333C2E)
        XCTAssertEqual(CommentaryShortsRules.scrim, 0.64)
    }
}
