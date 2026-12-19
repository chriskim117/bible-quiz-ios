import SwiftUI
import XCTest
@testable import BibleQuizNote

/// iOS 화면 구성 대조(docs/mobile/IOS-PARITY-AUDIT-20261219.md) — 홈·퀴즈·이벤트·신년 말씀 묶음을 안드로이드 1.1.55 와 같게(2026-12-19 「iOS 는 안드와 같게」)
final class IosParityHomeQuizTests: XCTestCase {
    private func defaults() -> UserDefaults {
        let name = "ios-parity-home-quiz-\(UUID().uuidString)"
        let d = UserDefaults(suiteName: name)!
        d.removePersistentDomain(forName: name)
        return d
    }

    // MARK: A9 채점 표시 — 안드로이드 QuizScreen GradeMark

    func testGradeMarkMatchesAndroid() {
        XCTAssertEqual(GradeMarkRule.duration, 0.45, "0.45초 동안 긋는다(tween(450))")
        XCTAssertEqual(GradeMarkRule.red, 0xE0432F)
        XCTAssertEqual(GradeMarkRule.size, 80)
        XCTAssertEqual(GradeMarkRule.tilt, -6)
        XCTAssertEqual(GradeMarkRule.startAngle, -80)
        XCTAssertEqual(GradeMarkRule.initialProgress(reduceMotion: true), 1, "동작 줄이기면 다 그은 채로 둔다")
        XCTAssertEqual(GradeMarkRule.initialProgress(reduceMotion: false), 0)
        // X 두 획 — a = p×1.4(최대 1), b = (p−0.4)/0.6(0~1)
        XCTAssertEqual(GradeMarkRule.strokes(0).first, 0)
        XCTAssertEqual(GradeMarkRule.strokes(0).second, 0)
        XCTAssertEqual(GradeMarkRule.strokes(0.4).second, 0)
        XCTAssertEqual(GradeMarkRule.strokes(0.5).first, 0.7, accuracy: 0.0001)
        XCTAssertEqual(GradeMarkRule.strokes(0.7).second, 0.5, accuracy: 0.0001)
        XCTAssertEqual(GradeMarkRule.strokes(1).first, 1)
        XCTAssertEqual(GradeMarkRule.strokes(1).second, 1)
    }

    func testGradeMarkShapeDrawsNothingAtZeroAndFullAtOne() {
        let rect = CGRect(x: 0, y: 0, width: 96, height: 96)
        XCTAssertTrue(GradeMarkShape(correct: true, progress: 0).path(in: rect).isEmpty, "0 이면 점도 찍지 않는다")
        XCTAssertTrue(GradeMarkShape(correct: false, progress: 0).path(in: rect).isEmpty)
        let circle = GradeMarkShape(correct: true, progress: 1).path(in: rect).cgPath.boundingBoxOfPath
        XCTAssertEqual(circle.width, 68, accuracy: 0.5, "지름 68(중심 48)")
        XCTAssertEqual(circle.midX, 48, accuracy: 0.5)
        let x = GradeMarkShape(correct: false, progress: 1).path(in: rect).cgPath.boundingBoxOfPath
        XCTAssertEqual(x.minX, 26, accuracy: 0.01)
        XCTAssertEqual(x.maxX, 70, accuracy: 0.01)
        XCTAssertEqual(x.minY, 26, accuracy: 0.01)
        XCTAssertEqual(x.maxY, 70, accuracy: 0.01)
        // 둘째 획이 시작되기 전에는 첫 획만 — 왼쪽 위에서 오른쪽 아래로
        let half = GradeMarkShape(correct: false, progress: 0.3).path(in: rect).cgPath.boundingBoxOfPath
        XCTAssertEqual(half.maxX, 26 + 44 * 0.42, accuracy: 0.01)
        var shape = GradeMarkShape(correct: true, progress: 0.2)
        shape.animatableData = 0.8
        XCTAssertEqual(shape.progress, 0.8, "진행도로 움직인다")
    }

    // MARK: A22 퀴즈 문구·단추

    func testQuizCopyMatchesAndroid() {
        XCTAssertEqual(QuizLoadingSkeleton.message, "문제를 준비하고 있어요", "안드로이드 QuizScreen JesusLoading 글")
        XCTAssertEqual(VerseCardMoreButton.title, "이 구절 더 보기", "결과 링크에는 「📖」를 붙이지 않는다")
        XCTAssertFalse(VerseCardMoreButton.title.contains("📖"))
        XCTAssertEqual(LoopCopy.verseCardMore, "이 구절 더 보기", "공용 상수는 그대로(성경 절 메뉴가 따로 붙인다)")
        XCTAssertEqual(HomeDeeper.label, "📖 연 해설 다시 보기")
    }

    func testModeAndScopeControlsAlwaysShownLikeAndroid() {
        let entries: [QuizEntry?] = [nil, .retry(verseId: 1), .recite(verseId: 1), .picked(verseId: 1, recite: false),
                                     .picked(verseId: 1, recite: true), .daily(verseId: 1), .goal(bookId: 1, chapter: 1)]
        for e in entries { XCTAssertTrue(QuizView.showsControls(entry: e), "\(String(describing: e))") }
    }

    func testSeasonRowsAreNotCut() throws {
        let json = #"{"today":"2026-12-19","slots":[{"id":"a","name":"대림절","emoji":"🕯","status":"now","line":"x"},{"id":"b","name":"성탄절","emoji":"⭐","status":"next","line":"y"},{"id":"c","name":"주현절","emoji":"✨","status":"next","line":"z"}]}"#
        let reply = try JSONDecoder().decode(SeasonSlots.self, from: Data(json.utf8))
        XCTAssertEqual(HomeModel.seasonRows(reply).map { $0.id }, ["a", "b", "c"], "서버가 준 만큼(안드로이드 SeasonSlotsRow)")
    }

    // MARK: 홈 로그인 직후 안내 — 안드로이드 HomeTopSection · LoginLanding

    func testLoginLandingReadsServerPath() {
        XCTAssertEqual(LoginLanding.from(path: "/?login=ok"), LoginLanding(moved: nil, restored: false))
        XCTAssertEqual(LoginLanding.from(path: "/?login=ok&moved=3&restored=1"), LoginLanding(moved: 3, restored: true))
        XCTAssertNil(LoginLanding.from(path: "/login?error=blocked"))
        XCTAssertNil(LoginLanding.from(path: "/"))
        XCTAssertNil(LoginLanding.parseMoved("0"))
        XCTAssertNil(LoginLanding.parseMoved("1234567"))
        XCTAssertNil(LoginLanding.parseMoved("-2"))
        XCTAssertEqual(LoginLanding.parseMoved("42"), 42)
    }

    func testLoginLandingLinesMatchAndroid() {
        XCTAssertEqual(LoginLanding().lines(nickname: "은혜"), ["은혜님, 로그인했어요 🌿"])
        XCTAssertEqual(LoginLanding().lines(nickname: nil), ["로그인했어요 🌿"])
        XCTAssertEqual(LoginLanding().lines(nickname: "  "), ["로그인했어요 🌿"])
        XCTAssertEqual(LoginLanding(moved: 5, restored: true).lines(nickname: "은혜"),
                       ["은혜님, 로그인했어요 🌿", "탈퇴가 취소됐어요. 자동결제·알림은 꺼진 채라 필요하면 다시 켜 주세요."],
                       "옮긴 기록 수는 보이지 않는다, 탈퇴 취소 줄은 안드로이드 RESTORED 그대로")
        XCTAssertEqual(LoginOutcome.message(for: "/?login=ok&restored=1").text, LoginLanding.restoredLine, "로그인 화면 문장도 같은 글")
    }

    @MainActor
    func testHomeLandingShowsOnceThenClearsOnNextReturn() {
        let m = HomeLandingModel()
        let t0 = Date(timeIntervalSince1970: 1_000)
        m.noteLogin(path: "/?login=ok", signedIn: false)
        XCTAssertNil(m.login, "로그인이 확인되지 않으면 안내하지 않는다")
        m.noteLogin(path: "/login?error=oauth_failed", signedIn: true)
        XCTAssertNil(m.login)
        // 홈 스택 위 로그인 화면에서 로그인 — 홈이 가려진 동안 그려져도 보인 것으로 세지 않는다
        m.homeDisappeared()
        m.noteLogin(path: "/?login=ok&restored=1", signedIn: true)
        m.boxShown(now: t0)
        XCTAssertNil(m.shownAt)
        // 홈으로 돌아옴 — 이제 보였다
        m.homeAppeared(now: t0.addingTimeInterval(5))
        XCTAssertEqual(m.login?.restored, true)
        XCTAssertEqual(m.shownAt, t0.addingTimeInterval(5))
        // 같은 순간의 겹친 onAppear 는 걷지 않는다
        m.homeAppeared(now: t0.addingTimeInterval(5.2))
        XCTAssertNotNil(m.login)
        // 다른 화면에 다녀오면 걷는다
        m.homeDisappeared()
        m.homeAppeared(now: t0.addingTimeInterval(30))
        XCTAssertNil(m.login)
        XCTAssertFalse(m.hasAny)
    }

    @MainActor
    func testInviteWelcomeIsHomeBoxNotAlert() {
        let m = HomeLandingModel()
        let t0 = Date(timeIntervalSince1970: 2_000)
        m.homeAppeared(now: t0)
        m.noteInvite(reward: 1000)
        XCTAssertTrue(m.inviteWelcomed)
        XCTAssertEqual(m.inviteReward, 1000)
        m.boxShown(now: t0.addingTimeInterval(1))
        XCTAssertEqual(m.shownAt, t0.addingTimeInterval(1), "홈이 보이는 동안 그려졌으면 보인 것")
        m.signedOut()
        XCTAssertTrue(m.inviteWelcomed, "로그아웃은 로그인 안내만 걷는다")
        m.homeAppeared(now: t0.addingTimeInterval(10))
        XCTAssertFalse(m.inviteWelcomed)
        XCTAssertEqual(InviteRef.homeNotice(reward: nil), "친구의 초대로 오셨네요 🐑\n로그인하면 그 친구의 초장에 양 한 마리가 자라요.",
                       "안드로이드 HomeTopSection BqNotice 글")
        XCTAssertEqual(InviteRef.homeNotice(reward: 3000),
                       TalentCopy.withInviteGift("친구의 초대로 오셨네요 🐑\n로그인하면 그 친구의 초장에 양 한 마리가 자라요.", reward: 3000))
    }

    // MARK: A10 이벤트 정답 뒤 손님 단추·전체 화면

    func testEventGuestButtonsMatchAndroid() {
        XCTAssertEqual(PromoRules.loginToClaim, "로그인하고 받기", "정답 화면 손님 단추(안드로이드 EventQuiz)")
        XCTAssertEqual(PromoRules.signup, "가입하고 한 달 무료 받기", "전체 화면 첫 단추는 그대로")
        // 손님·정답 표 없음 → 가입 단추 + 나중에
        let fresh = PromoEventUi()
        XCTAssertTrue(PromoRules.fullScreenSignup(loggedIn: false, ui: fresh))
        XCTAssertTrue(PromoRules.fullScreenLater(loggedIn: false, ui: fresh))
        // 정답 표가 남은 손님 → 퀴즈(정답 화면·「로그인하고 받기」) + 나중에
        let ticket = PromoEventUi(phase: .correct, ticket: "tk")
        XCTAssertFalse(PromoRules.fullScreenSignup(loggedIn: false, ui: ticket))
        XCTAssertTrue(PromoRules.fullScreenLater(loggedIn: false, ui: ticket))
        // 회원 — 받는 중·받은 뒤엔 「나중에」가 없다
        XCTAssertFalse(PromoRules.fullScreenSignup(loggedIn: true, ui: fresh))
        XCTAssertTrue(PromoRules.fullScreenLater(loggedIn: true, ui: fresh))
        XCTAssertFalse(PromoRules.fullScreenLater(loggedIn: true, ui: PromoEventUi(phase: .claiming, ticket: "tk")))
        XCTAssertFalse(PromoRules.fullScreenLater(loggedIn: true, ui: PromoEventUi(phase: .claimed)))
        XCTAssertFalse(PromoRules.fullScreenSignup(loggedIn: false, ui: PromoEventUi(phase: .claimed)))
        // 로그인 안내와 같은 말은 두 번 그리지 않는다
        XCTAssertNil(PromoRules.loginPromptMessage(PromoEventUi(phase: .correct, message: "로그인하고 받을 수 있어요.", code: "LOGIN_REQUIRED")))
        XCTAssertNil(PromoRules.loginPromptMessage(PromoEventUi(phase: .correct, message: PromoRules.loginFirst)))
        XCTAssertEqual(PromoRules.loginPromptMessage(PromoEventUi(phase: .correct, message: "다른 문장")), "다른 문장")
    }

    // MARK: A11 이어서 받기 실패 안내 판

    final class Device: PromoDevice {
        func deviceKey() -> String? { "d" }
        func deviceCheckTokens() async -> PromoDeviceTokens? { PromoDeviceTokens(query: "q", update: "u") }
    }

    @MainActor
    private func model(store: BannerStore, popup: ApiResult) -> HomeBannersModel {
        HomeBannersModel(store: store, get: { path in
            path.contains("home_popup") ? popup : .ok(status: 200, data: Data(#"{"banners":[]}"#.utf8))
        }, post: { _, _ in .ok(status: 200, data: Data("{}".utf8)) }, device: Device(), refreshAccount: {}, now: { Date() })
    }

    @MainActor
    func testResumeNoticeWhenSignupResumeFindsNoEvent() async {
        BannerSession.resetForTesting()
        XCTAssertEqual(PromoRules.resumeNoticeTitle, "이벤트 안내")
        XCTAssertEqual(PromoRules.resumeNoticeOk, "확인")
        XCTAssertEqual(PromoRules.notEligibleAfterLogin,
                       "이 계정은 이번 이벤트를 받을 수 없어요. 이벤트가 시작된 뒤 새로 가입했고 구독 중이 아닌 분만, 한 사람에 한 번 받을 수 있어요.")
        // 가입 단추를 누른 표 + 같은 이벤트가 안 옴 → 한 번 안내
        let store = DefaultsBannerStore(defaults: defaults())
        store.saveResume("OPEN", now: Date())
        let m = model(store: store, popup: .ok(status: 200, data: Data(#"{"banners":[]}"#.utf8)))
        let found = await m.prepareResume()
        XCTAssertFalse(found)
        XCTAssertEqual(m.resumeNotice, PromoRules.notEligibleAfterLogin)
        m.clearResumeNotice()
        XCTAssertNil(m.resumeNotice, "「확인」으로 닫는다")

        // 조용한 표(전체 화면을 「나중에」로 닫음)는 아무 말 없이 지운다
        BannerSession.resetForTesting()
        let soft = DefaultsBannerStore(defaults: defaults())
        soft.saveSoftResume("OPEN", now: Date())
        let m2 = model(store: soft, popup: .ok(status: 200, data: Data(#"{"banners":[]}"#.utf8)))
        _ = await m2.prepareResume()
        XCTAssertNil(m2.resumeNotice)

        // 팝업 목록을 못 받았으면 대상 아님으로 오판하지 않는다
        BannerSession.resetForTesting()
        let offline = DefaultsBannerStore(defaults: defaults())
        offline.saveResume("OPEN", now: Date())
        let m3 = model(store: offline, popup: .network(message: "offline"))
        _ = await m3.prepareResume()
        XCTAssertNil(m3.resumeNotice)
        BannerSession.resetForTesting()
    }

    // MARK: A17 신년 말씀

    func testNewYearWordBannerMatchesAndroid() {
        XCTAssertEqual(NewYearWordRules.fanThumbs.map { $0.id }, ["sea-sunrise", "dawn-meadow", "sky-rays"], "안드로이드 FannedThumbs 그림")
        XCTAssertEqual(NewYearWordRules.fanThumbs.map { $0.angle }, [-14, -3, 10])
        XCTAssertEqual(NewYearWordRules.fanThumbs.map { $0.dx }, [-22, 0, 22])
        for t in NewYearWordRules.fanThumbs {
            XCTAssertTrue(NewYearWordRules.backgrounds.contains(t.id), "에셋이 있는 배경 id(\(t.id))")
            XCTAssertNotNil(UIImage(named: NewYearWordRules.assetName(background: t.id)), t.id)
        }
        XCTAssertEqual(NewYearWordRules.learn, "알아보기")
        XCTAssertEqual(NewYearWordRules.lockedLine(billing: true), "구독하면 바로 뽑을 수 있어요")
        XCTAssertEqual(NewYearWordRules.lockedLine(billing: false), "구독 회원 계정으로 로그인하면 뽑을 수 있어요", "앱 결제가 꺼진 빌드")
        XCTAssertEqual(NewYearWordRules.off, "신년 말씀 뽑기를 잠시 쉬고 있어요")
        XCTAssertEqual(NewYearWordRules.sheetLogin, "로그인하고 말씀 뽑기")
        XCTAssertTrue(NewYearWordRules.isOff(NewYearWordState(enabled: false, loggedIn: true, premium: true, word: nil)))
        XCTAssertFalse(NewYearWordRules.isOff(NewYearWordState(enabled: true, loggedIn: true, premium: true, word: nil)))
        XCTAssertFalse(NewYearWordRules.isOff(nil), "못 받았으면 준비 화면(뽑을 수 있는지는 POST 가 정한다)")
    }
}
