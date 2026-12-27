import XCTest
@testable import BibleQuizNote

/// G1(홈·퀴즈·성경·낭독·쇼츠·여정·서재·인증) 동등 적용과 R1 리뷰 결함 — 2026-12-09.
/// 문구는 안드로이드 문자열을 글자 그대로 적는다(그쪽이 바뀌면 여기도 같이 바뀌어야 한다).
final class ParityG1Tests: XCTestCase {

    // MARK: 퀴즈 빈칸·보기 — 안드로이드 QuizScreen Question: 조사는 칸·보기 안(받침에 맞춰), 문장에는 구두점만

    func testBlankHoleShowsNumberOrChosenWithJosa() {
        XCTAssertEqual(QuizBlankText.hole(chosen: nil, no: 0, suffix: "을,"), "빈칸 1")
        XCTAssertEqual(QuizBlankText.hole(chosen: nil, no: 2, suffix: ""), "빈칸 3")
        XCTAssertEqual(QuizBlankText.hole(chosen: "하나님", no: 0, suffix: "을,"), "하나님을", "받침 있음 — 을")
        XCTAssertEqual(QuizBlankText.hole(chosen: "예수", no: 0, suffix: "을,"), "예수를", "받침 없음 — 를(고른 보기에 맞춘다)")
        XCTAssertEqual(QuizBlankText.hole(chosen: "말씀", no: 0, suffix: ""), "말씀")
    }

    func testBlankPunctKeepsOnlyPunctuation() {
        XCTAssertEqual(QuizBlankText.punct("을,"), ",")
        XCTAssertEqual(QuizBlankText.punct("이니라."), ".")
        XCTAssertEqual(QuizBlankText.punct("과"), "")
        XCTAssertEqual(QuizBlankText.punct(""), "")
    }

    func testChoiceLabelCarriesJosa() {
        XCTAssertEqual(QuizBlankText.choice("빛", suffix: "이"), "빛이")
        XCTAssertEqual(QuizBlankText.choice("하늘", suffix: "이"), "하늘이")
        XCTAssertEqual(QuizBlankText.choice("바다", suffix: "이"), "바다가")
        XCTAssertEqual(QuizBlankText.choice("땅", suffix: ""), "땅")
    }

    func testBlankSuffixByHoleNumber() throws {
        let json = #"{"attemptId":"a","reference":{"bookId":1,"bookName":"창세기","chapter":1,"verse":1},"maskedText":"____을, 창조하시니라","blanks":[{"index":0,"suffix":"을,"}],"choices":[["천지","하늘"]]}"#
        let quiz = try XCTUnwrap(ApiClient.decode(Quiz.self, Data(json.utf8)))
        XCTAssertEqual(QuizBlankText.suffix(quiz, 0), "을,")
        XCTAssertEqual(QuizBlankText.suffix(quiz, 1), "", "없는 번호는 빈 꼬리")
    }

    // MARK: 오늘의 진행·참조 배지·불러오는 중 — 안드로이드 TodayProgress·ReferenceBadge·LoadingSkeleton

    func testTodayProgressDotsAndLabel() {
        XCTAssertEqual(QuizTodayProgress.label(3), "오늘 3번째 문제")
        XCTAssertEqual(QuizTodayProgress.dots, 7)
        XCTAssertEqual(QuizTodayProgress.opacity(index: 2, todayCount: 3), 1)
        XCTAssertEqual(QuizTodayProgress.opacity(index: 0, todayCount: 3), 0.7)
        XCTAssertEqual(QuizTodayProgress.opacity(index: 5, todayCount: 3), 0.25)
        XCTAssertTrue(QuizTodayProgress.isCurrent(index: 6, todayCount: 12), "7을 넘으면 마지막 점이 지금 것")
        XCTAssertFalse(QuizTodayProgress.isCurrent(index: 0, todayCount: 0))
    }

    func testReferenceBadgeAndLoadingLabel() {
        XCTAssertEqual(QuizReference.badge("요한복음 3:16"), "📖 요한복음 3:16")
        XCTAssertEqual(QuizLoadingSkeleton.accessibilityText, "문제 불러오는 중")
    }

    func testLimitDetailsLink() {
        XCTAssertEqual(QuizLimitCopy.detailsLink, "오늘 남은 횟수 자세히 보기")
        XCTAssertEqual(QuizLimitCopy.detailsPath, "/")
    }

    // MARK: 결과 낭독 — 안드로이드 NativeQuizListen·QuizNarrationController

    func testQuizNarrationButtonLabels() {
        typealias R = QuizNarrationRules
        XCTAssertEqual(R.buttonLabel(phase: .idle, deviceVoice: false, outcome: .none), "🔊 말씀 듣기")
        XCTAssertEqual(R.buttonLabel(phase: .idle, deviceVoice: false, outcome: .ended), "🔊 말씀 듣기")
        XCTAssertEqual(R.buttonLabel(phase: .idle, deviceVoice: true, outcome: .failed), "다시 듣기")
        XCTAssertEqual(R.buttonLabel(phase: .idle, deviceVoice: true, outcome: .unavailable), "다시 듣기")
        XCTAssertEqual(R.buttonLabel(phase: .loading, deviceVoice: false, outcome: .none), "불러오는 중… (누르면 멈춤)")
        XCTAssertEqual(R.buttonLabel(phase: .loading, deviceVoice: true, outcome: .none), "기기 음성을 준비하는 중… (누르면 멈춤)")
        XCTAssertEqual(R.buttonLabel(phase: .playing, deviceVoice: false, outcome: .none), "⏹ 멈추기")
        XCTAssertEqual(R.buttonLabel(phase: .playing, deviceVoice: true, outcome: .none), "기기 음성으로 낭독 중 · 멈추기")
    }

    func testQuizNarrationMessages() {
        typealias R = QuizNarrationRules
        XCTAssertNil(R.message(phase: .idle, outcome: .none, deviceVoice: false))
        XCTAssertNil(R.message(phase: .playing, outcome: .ended, deviceVoice: false), "읽는 동안은 비운다")
        XCTAssertEqual(R.message(phase: .idle, outcome: .ended, deviceVoice: false), "낭독을 마쳤어요.")
        XCTAssertEqual(R.message(phase: .idle, outcome: .ended, deviceVoice: true), "낭독을 마쳤어요. 준비된 음성을 받지 못해 이 기기의 음성으로 읽었어요.")
        XCTAssertEqual(R.message(phase: .idle, outcome: .stopped, deviceVoice: false), "낭독을 멈췄어요.")
        XCTAssertEqual(R.message(phase: .idle, outcome: .unavailable, deviceVoice: true),
                       "음원을 받지 못했고 설치된 한국어 기기 음성을 찾지 못했어요. 기기의 음성 출력 설정에서 한국어 음성을 확인해 주세요.")
        XCTAssertEqual(R.message(phase: .idle, outcome: .failed, deviceVoice: true), "음원과 기기 음성으로 낭독하지 못했어요. 다시 시도해 주세요.")
    }

    func testQuizNarrationPhase() {
        typealias R = QuizNarrationRules
        XCTAssertEqual(R.phase(deviceVoice: false, devicePhase: .idle, remoteActive: true, narratorCurrent: 7, narratorLoading: true, verseId: 7), .loading)
        XCTAssertEqual(R.phase(deviceVoice: false, devicePhase: .idle, remoteActive: true, narratorCurrent: 7, narratorLoading: false, verseId: 7), .playing)
        XCTAssertEqual(R.phase(deviceVoice: false, devicePhase: .idle, remoteActive: true, narratorCurrent: 8, narratorLoading: false, verseId: 7), .idle, "다른 절을 읽으면 이 단추는 멈춤")
        XCTAssertEqual(R.phase(deviceVoice: false, devicePhase: .idle, remoteActive: false, narratorCurrent: 7, narratorLoading: false, verseId: 7), .idle, "이 단추가 건 낭독이 아니면 멈춤")
        XCTAssertEqual(R.phase(deviceVoice: true, devicePhase: .playing, remoteActive: false, narratorCurrent: nil, narratorLoading: false, verseId: 7), .playing)
    }

    func testKoreanDeviceVoicePick() {
        typealias V = QuizNarrationRules.VoiceChoice
        let voices = [V(identifier: "en.a", language: "en-US", quality: 3),
                      V(identifier: "ko.b", language: "ko-KR", quality: 1),
                      V(identifier: "ko.a", language: "ko-KR", quality: 2),
                      V(identifier: "ko.z", language: "ko", quality: 3)]
        XCTAssertEqual(QuizNarrationRules.koreanVoice(voices)?.identifier, "ko.a", "ko-KR 먼저, 그 안에서 품질 높은 것")
        XCTAssertEqual(QuizNarrationRules.koreanVoice([V(identifier: "ko.z", language: "ko", quality: 1)])?.identifier, "ko.z")
        XCTAssertNil(QuizNarrationRules.koreanVoice([V(identifier: "en.a", language: "en-US", quality: 3)]), "한국어가 없으면 고르지 않는다(unavailable)")
    }

    func testListenButtonLabels() {
        XCTAssertEqual(ListenLabel.text(loading: false, playing: false, failed: false), "🔊 말씀 듣기")
        XCTAssertEqual(ListenLabel.text(loading: true, playing: false, failed: false), "불러오는 중… (누르면 멈춤)")
        XCTAssertEqual(ListenLabel.text(loading: false, playing: true, failed: false), "⏹ 멈추기")
        XCTAssertEqual(ListenLabel.text(loading: false, playing: false, failed: true), "음성을 불러오지 못했어요 · 다시 듣기")
    }

    @MainActor
    func testNarratorEmptyPlayReportsFailed() {
        var got: Narrator.Ending?
        Narrator.shared.play(verses: [], title: "x") { got = $0 }
        XCTAssertEqual(got, .failed, "읽을 절이 없으면 곧바로 실패로 알린다 — 퀴즈 낭독은 기기 음성으로 넘어간다")
    }

    // MARK: 홈 — 돌아오면 다시 읽기(안드로이드 OnReturn·ReturnGap)

    func testHomeReturnGap() {
        let t0 = Date(timeIntervalSince1970: 1_000)
        XCTAssertTrue(HomeReturn.due(last: nil, now: t0, minGap: 30), "읽은 적이 없으면 읽는다")
        XCTAssertFalse(HomeReturn.due(last: t0, now: t0.addingTimeInterval(10), minGap: HomeReturn.browseGap))
        XCTAssertTrue(HomeReturn.due(last: t0, now: t0.addingTimeInterval(30), minGap: HomeReturn.browseGap))
        XCTAssertTrue(HomeReturn.due(last: t0, now: t0.addingTimeInterval(1), minGap: 0), "간격 0 이면 늘")
        XCTAssertEqual(HomeReturn.browseGap, 30)
    }

    // MARK: 쇼츠·한 줄

    func testShortsAudioDescription() {
        XCTAssertEqual(ShortsCopy.audioDescription(loading: true, playing: true), "듣기 정지, 불러오는 중")
        XCTAssertEqual(ShortsCopy.audioDescription(loading: false, playing: true), "듣기 정지")
        XCTAssertEqual(ShortsCopy.audioDescription(loading: false, playing: false), "듣기")
    }

    func testLineShareOnlyForNonEmptyPlan() {
        XCTAssertFalse(JournalLine.canShare(plan: nil))
        XCTAssertFalse(JournalLine.canShare(plan: ""), "빈 글자 플랜은 무료(안드로이드 plan.isNotEmpty)")
        XCTAssertTrue(JournalLine.canShare(plan: "basic"))
    }

    // MARK: R1-01·02·07 — 공용 오디오 세션

    func testSessionDeactivationRules() {
        XCTAssertTrue(AudioSessionRules.mayDeactivate(wasNarrating: true, bgm: .off, videoActive: false))
        XCTAssertFalse(AudioSessionRules.mayDeactivate(wasNarrating: false, bgm: .off, videoActive: false), "낭독하지 않았으면 세션을 건드리지 않는다(다음 문제·장 이동)")
        XCTAssertFalse(AudioSessionRules.mayDeactivate(wasNarrating: true, bgm: .playing, videoActive: false), "배경 음악이 흐르면 끄지 않는다")
        XCTAssertFalse(AudioSessionRules.mayDeactivate(wasNarrating: true, bgm: .loading, videoActive: false))
        XCTAssertTrue(AudioSessionRules.mayDeactivate(wasNarrating: true, bgm: .paused, videoActive: false))
        XCTAssertFalse(AudioSessionRules.mayDeactivate(wasNarrating: true, bgm: .off, videoActive: true), "영상이 쓰고 있으면 끄지 않는다")
    }

    func testVideoHoldsBgmWhileLoadingOrPlaying() {
        XCTAssertTrue(AudioSessionRules.videoHoldsBgm(.loading))
        XCTAssertTrue(AudioSessionRules.videoHoldsBgm(.playing))
        for p: BibleVideoModel.Phase in [.idle, .paused, .ended, .error] {
            XCTAssertFalse(AudioSessionRules.videoHoldsBgm(p), "\(p)")
        }
    }

    @MainActor
    func testVideoModelTakesAndReleasesHold() {
        let m = BibleVideoModel()
        AudioUsers.videoActive = false
        m.phase = .loading
        XCTAssertTrue(AudioUsers.videoActive, "준비 중부터 배경 음악을 쉬게 한다")
        m.phase = .playing
        XCTAssertTrue(AudioUsers.videoActive)
        m.phase = .paused
        XCTAssertFalse(AudioUsers.videoActive, "멈추면 놓는다")
        m.phase = .playing
        m.stop()
        XCTAssertFalse(AudioUsers.videoActive, "화면을 떠나면(stop) 반드시 놓는다")
        m.phase = .playing
        m.phase = .error
        XCTAssertFalse(AudioUsers.videoActive)
    }

    // MARK: R1-03 — 첫 출제가 취소되면 오류 카드 없이 되돌린다

    func testQuizCancelRule() {
        XCTAssertFalse(QuizCancel.isCancelled(false, .network(message: "x")), "취소되지 않은 연결 오류는 오류 카드")
        XCTAssertTrue(QuizCancel.isCancelled(true, .network(message: "x")))
        XCTAssertTrue(QuizCancel.isCancelled(true, .http(status: 429, error: nil)), "429 재시도 대기 중 취소")
        XCTAssertFalse(QuizCancel.isCancelled(true, .ok(status: 200, data: Data())), "받은 문제는 버리지 않는다")
    }

    @MainActor
    func testCancelledFirstIssueRestartsInsteadOfFailing() async throws {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [HangingURLProtocol.self]
        let api = ApiClient(origin: URL(string: "https://example.invalid")!, session: URLSession(configuration: config), warmPath: nil)
        let model = QuizModel(api: api, drafts: nil)
        let task = Task { await model.start() }
        try await Task.sleep(nanoseconds: 300_000_000)
        task.cancel()
        await task.value
        XCTAssertEqual(model.state, .loading, "취소는 「연결 오류」 카드가 아니다")
        XCTAssertFalse(model.hasStarted, "다시 보일 때 start() 가 resume 으로 다시 받는다")
    }

    /// 화면이 사라졌다가 곧바로 다시 나타나면 새 start() 가 취소보다 먼저 온다 — 그때도 다시 받아야 한다
    /// (12-26: 정원 「첫 구절 심으러 가기」 뒤 「문제를 준비하고 있어요」에서 멈춤)
    @MainActor
    func testReappearDuringCancelledIssueStartsAgain() async throws {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [HangingURLProtocol.self]
        let api = ApiClient(origin: URL(string: "https://example.invalid")!, session: URLSession(configuration: config), warmPath: nil)
        let model = QuizModel(api: api, drafts: nil)
        let first = Task { await model.start() }
        try await Task.sleep(nanoseconds: 300_000_000)
        // 다시 나타난 화면의 start() — 앞선 출제가 아직 돌고 있어 그냥 돌아온다
        await model.start()
        XCTAssertTrue(model.hasStarted)
        first.cancel()
        await first.value
        // 취소 갈래가 다시 건 출제가 시작될 틈
        try await Task.sleep(nanoseconds: 300_000_000)
        XCTAssertTrue(model.hasStarted, "취소로 끝난 뒤 다시 받지 않으면 로딩에서 영영 멈춘다")
        XCTAssertTrue(QuizRestart.afterCancel(wanted: true))
        XCTAssertFalse(QuizRestart.afterCancel(wanted: false), "화면이 그냥 사라진 것이면 다시 걸지 않는다")
    }

    /// 화면의 .task 가 전환 도중 취소돼도(정원 「첫 구절 심으러 가기」 — 새 판 + 탭 이동) 출제는 끝까지 간다.
    /// kick() 이 띄운 출제는 부른 쪽 Task 의 취소를 물려받지 않는다(1.2.7(44) 실기기 재신고, 2026-12-26 밤)
    @MainActor
    func testKickSurvivesCallerCancellation() async throws {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [HangingURLProtocol.self]
        let api = ApiClient(origin: URL(string: "https://example.invalid")!, session: URLSession(configuration: config), warmPath: nil)
        let model = QuizModel(api: api, drafts: nil)
        // 화면의 .task 를 흉내 — kick 을 부르고 곧바로 취소된다
        let viewTask = Task { @MainActor in model.kick() }
        viewTask.cancel()
        await viewTask.value
        try await Task.sleep(nanoseconds: 300_000_000)
        XCTAssertTrue(model.hasStarted, "부른 쪽이 취소돼도 출제는 돌고 있어야 한다 — 취소 갈래로 물러나면 로딩에서 멈춘다")
        XCTAssertEqual(model.state, .loading)
        // 다시 불려도(onAppear) 한 번만 받는다
        model.kick()
        try await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertTrue(model.hasStarted)
    }

    /// 「불러오는 중」 감시(2026-12-27) — 답이 오지 않는 출제는 한 번 다시 받고, 그래도 안 오면 「다시 시도」 안내로 바뀐다. 영영 멈춰 있지 않는다
    @MainActor
    func testLoadingWatchdogRetriesOnceThenShowsRetryNotice() async throws {
        XCTAssertEqual(QuizWatchdog.action(retried: 0), .retry)
        XCTAssertEqual(QuizWatchdog.action(retried: 1), .giveUp)
        let body = QuizWatchdog.report(action: .giveUp, stage: "post", request: 2, started: true, restartWanted: false, mode: "quiz")
        XCTAssertEqual(body["message"] as? String, "ios_quiz_loading_stuck_give_up")
        XCTAssertEqual(body["clientHint"] as? String, "stage=post req=2 started=true restart=false mode=quiz")
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [HangingURLProtocol.self]
        let api = ApiClient(origin: URL(string: "https://example.invalid")!, session: URLSession(configuration: config), warmPath: nil)
        // 만들어지는 순간 시작한다 — 화면이 kick 을 부르지 않아도
        let model = QuizModel(api: api, drafts: nil, autoStart: true, watchSeconds: 0.3)
        try await Task.sleep(nanoseconds: 150_000_000)
        XCTAssertTrue(model.hasStarted, "autoStart 는 화면 없이도 첫 출제를 건다")
        XCTAssertEqual(model.state, .loading)
        try await Task.sleep(nanoseconds: 1_200_000_000)
        XCTAssertEqual(model.state, .failed(QuizModel.generic), "두 번 기다려도 답이 없으면 다시 시도 안내")
    }

    /// 2026-12-27 장애(P0) 재현 — 서버 요청 기록에서 본 그대로: 화면 .task 가 출제를 보내기도 전에 취소되고, start() 는 다시 불리지 않는다.
    /// 예전에는 여기서 「불러오는 중」에 영영 남았다. 감시가 스스로 다시 받아야 한다(화면이 다시 부르기를 기다리지 않는다)
    @MainActor
    func testCancelledBeforeSendAndNeverCalledAgainRecovers() async throws {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [HangingURLProtocol.self]
        let api = ApiClient(origin: URL(string: "https://example.invalid")!, session: URLSession(configuration: config), warmPath: nil)
        let model = QuizModel(api: api, drafts: nil, watchSeconds: 1.0)
        let viewTask = Task { @MainActor in await model.start() }
        viewTask.cancel()
        await viewTask.value
        XCTAssertEqual(model.state, .loading)
        XCTAssertFalse(model.hasStarted, "취소 갈래로 물러난 상태 — 장애 때의 모양")
        try await Task.sleep(nanoseconds: 1_500_000_000)
        XCTAssertTrue(model.hasStarted, "아무도 다시 부르지 않아도 감시가 다시 받는다")
    }

    // MARK: R1-04 — 인증서 공유 임시 파일

    func testCertLeftoverFileUsesStagedWhenItemCleared() {
        let a = URL(fileURLWithPath: "/tmp/share/a.png"), b = URL(fileURLWithPath: "/tmp/share/b.png")
        XCTAssertEqual(CertFileSheet.leftover(current: nil, staged: a), a, "onDismiss 때 file 은 이미 nil — 쥐어 둔 것을 지운다")
        XCTAssertEqual(CertFileSheet.leftover(current: b, staged: a), b)
        XCTAssertNil(CertFileSheet.leftover(current: nil, staged: nil))
    }

    // MARK: R1-05·06 — 암송 초안의 주인과 제안

    func testDraftOwnerKnownOnlyWhenMeAnswered() {
        let member = ReciteDraftOwner.resolve(.ok(status: 200, data: Data(#"{"user":{"userCode":"ABC123"}}"#.utf8)))
        XCTAssertEqual(member, .init(known: true, user: "ABC123"))
        let guest = ReciteDraftOwner.resolve(.ok(status: 200, data: Data(#"{"user":null}"#.utf8)))
        XCTAssertEqual(guest, .init(known: true, user: nil), "서버가 손님이라고 답했으면 손님 키")
        XCTAssertEqual(ReciteDraftOwner.resolve(.network(message: "x")), .init(known: false, user: nil), "연결 실패는 모른다 — 손님 키로 쓰지 않는다")
        XCTAssertEqual(ReciteDraftOwner.resolve(.http(status: 500, error: nil)), .init(known: false, user: nil))
    }

    func testTypingClosesOfferOnly() {
        XCTAssertTrue(ReciteDraftOwner.closesOffer(.offer(text: "t", age: "어제", stale: false)))
        XCTAssertFalse(ReciteDraftOwner.closesOffer(.restored(age: "어제")), "불러온 안내는 「지우고 새로 쓰기」가 남는다")
        XCTAssertFalse(ReciteDraftOwner.closesOffer(nil))
    }
}

/// 답하지 않는 요청 — 취소만 끝낼 수 있다
private final class HangingURLProtocol: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {}
    override func stopLoading() {}
}

/// 12-09 사용자 지시: 「아직 열리지 않았어요」는 바로 다음 하루만 — 웹 lib/season-days.test.ts 와 같은 표
final class SeasonShownDayTests: XCTestCase {
    func testNextDayOnly() {
        let shown = (1...25).filter { SeasonText.shownDay(it: $0, hasVerse: $0 <= 3, openCount: 3) }
        XCTAssertEqual(shown, [1, 2, 3, 4])
        XCTAssertTrue(SeasonText.shownDay(it: 2, hasVerse: false, openCount: 3))
    }
    func testFollowGapIsTenSeconds() { XCTAssertEqual(GardenPlaylist.followGapSeconds, 10) }
}
