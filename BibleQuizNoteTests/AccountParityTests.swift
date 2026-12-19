import XCTest
@testable import BibleQuizNote

/// 안드로이드 1.1.31 동등 — 「구독하기」(SubscribeCta.kt)·계정 바로가기(Account.kt)·설정(SettingsScreen.kt)·
/// 심사용 로그인(NativeAccountEntry.kt·LoginAccess.kt, 서버 app/api/auth/review)·오프라인 착륙(NativeAccountEntryScreen.kt).
final class AccountParityTests: XCTestCase {
    private func data(_ s: String) -> Data { s.data(using: .utf8)! }

    // MARK: 구독하기

    func testSubscribeCtaHiddenUnlessIapOnAndProductsLoaded() {
        XCTAssertTrue(SubscribeGate.visible(iapOn: true, productCount: 2))
        XCTAssertFalse(SubscribeGate.visible(iapOn: false, productCount: 2), "서버 appleIap 이 꺼지면 숨긴다")
        XCTAssertFalse(SubscribeGate.visible(iapOn: true, productCount: 0), "App Store 상품을 못 받으면 숨긴다")
        XCTAssertEqual(StoreCopy.label, "구독하기", "안드로이드 SubscribeCopy.LABEL 과 같다")
    }

    func testSubscribeFromAcceptsOnlyAndroidShape() {
        // 안드로이드 SubscribeCta 를 부르는 자리 이름 전부
        for f in ["daily_bible_video", "gift", "commentary", "group_post", "goldenbell", "relay", "cert", "playlist", "help", "decor", "trial", "weekly-plan", "library", "quiz"] {
            XCTAssertEqual(SubscribeGate.from(f), f)
        }
        XCTAssertNil(SubscribeGate.from(nil))
        XCTAssertNil(SubscribeGate.from("Quiz"))
        XCTAssertNil(SubscribeGate.from("1quiz"))
        XCTAssertNil(SubscribeGate.from("a/b"))
        XCTAssertNil(SubscribeGate.from(String(repeating: "a", count: 31)))
        XCTAssertEqual(SubscribeGate.identifier("library"), "subscribe-cta.library")
        XCTAssertEqual(SubscribeGate.identifier("https://x"), "subscribe-cta")
    }

    func testSubscribeAvailabilityRechecksAfterTtl() {
        let now = Date()
        XCTAssertTrue(SubscribeGate.stale(checkedAt: nil, now: now))
        XCTAssertFalse(SubscribeGate.stale(checkedAt: now.addingTimeInterval(-60), now: now))
        XCTAssertTrue(SubscribeGate.stale(checkedAt: now.addingTimeInterval(-SubscribeGate.ttl), now: now))
    }

    @MainActor
    func testSubscribeAvailabilityStartsHidden() {
        XCTAssertFalse(SubscribeAvailability().available, "한 번도 못 읽었으면 단추가 없다")
    }

    // MARK: 계정 화면

    func testAccountShortcutsMatchAndroidAndOpenGardenScreens() {
        XCTAssertEqual(AccountShortcuts.journal.title, "나의 묵상·기도 기록")
        XCTAssertEqual(AccountShortcuts.stats.title, "내 기록 보기")
        XCTAssertEqual(AccountShortcuts.meadow.title, "🐑 선한 목자의 초장 — 친구 초대하기")
        for s in AccountShortcuts.all {
            XCTAssertEqual(AppRoute.of(s.path), .garden(s.path), s.path)
            guard case .push = GardenRouter.action(s.path) else { return XCTFail("정원 스택 화면이어야 한다: \(s.path)") }
        }
    }

    /// 안드로이드 ONE_DEVICE_NOTICE 의 첫 문장·끝 문장과 같다(2026-12-19 대조 A22). 「브라우저 로그인 함께 유지」는 iOS 에서 사실이 아니라 뺀다
    func testOneDeviceNoticeSaysOneAccountOneDevice() {
        XCTAssertEqual(AuthModel.oneDeviceNotice, "한 계정은 한 기기에서 쓸 수 있어요. 다른 기기에서 새로 로그인하면 이전 기기는 로그아웃돼요.")
        XCTAssertFalse(AuthModel.oneDeviceNotice.contains("한 기기에서만"), "웹·안드로이드 문장과 같게")
        XCTAssertFalse(AuthModel.oneDeviceNotice.contains("브라우저"), "iOS 로그인 창은 임시 세션이라 Safari 로그인과 함께 유지되지 않는다")
    }

    // MARK: 설정 — 앱을 떠나면 소리 멈추기

    func testStopOnLeaveDefaultsOnAndUsesAndroidSentence() {
        let d = UserDefaults.standard
        let saved = d.object(forKey: SoundPrefs.stopOnLeaveKey)
        defer { if let saved { d.set(saved, forKey: SoundPrefs.stopOnLeaveKey) } else { d.removeObject(forKey: SoundPrefs.stopOnLeaveKey) } }
        d.removeObject(forKey: SoundPrefs.stopOnLeaveKey)
        XCTAssertTrue(SoundPrefs.stopOnLeave, "기본 켜짐 — 안드로이드는 늘 멈춘다")
        d.set(false, forKey: SoundPrefs.stopOnLeaveKey)
        XCTAssertTrue(SoundPrefs.stopOnLeave, "12-18 사용자 결정 — 예전에 끈 저장값이 있어도 늘 켜짐(안드로이드와 같다)")
        XCTAssertEqual(SoundPrefs.stopOnLeaveTitle, "앱을 떠나면 소리 멈추기")
        XCTAssertEqual(SoundPrefs.stopOnLeaveHint(true), "홈으로 나가거나 화면을 끄면 낭독·배경 음악을 멈춰요")
        XCTAssertNotEqual(SoundPrefs.stopOnLeaveHint(false), SoundPrefs.stopOnLeaveHint(true))
    }

    // MARK: 심사용 로그인

    func testReviewRoutesOpenInSettingsStack() {
        XCTAssertEqual(CommonRoute(path: "/review-login"), .reviewLogin)
        XCTAssertEqual(CommonRoute(path: "/offline"), .offline)
        XCTAssertEqual(AppRoute.of("/review-login"), .settings("/review-login"))
        XCTAssertEqual(AppRoute.of("/offline"), .settings("/offline"))
        // 기존 오프라인 문서 경로는 그대로
        XCTAssertEqual(CommonRoute(path: "/offline/help.html"), .legal(document: "offline-help", anchor: nil))
        XCTAssertEqual(CommonRoute(path: "/offline/policies.html"), .legal(document: "offline-policies", anchor: nil))
    }

    func testReviewDoorFromServer() {
        XCTAssertEqual(ReviewLogin.door(.ok(status: 200, data: data(#"{"open":true}"#))), .open)
        XCTAssertEqual(ReviewLogin.door(.http(status: 404, error: ApiError(error: "Not Found"))), .closed, "닫힌 문은 404")
        XCTAssertEqual(ReviewLogin.door(.http(status: 500, error: nil)), .unknown)
        XCTAssertEqual(ReviewLogin.door(.network(message: "x")), .unknown)
        // 로그인 칸의 링크는 {open:true} 일 때만(안드로이드 LoginAccess)
        XCTAssertTrue(ReviewLogin.linkVisible(.ok(status: 200, data: data(#"{"open":true}"#))))
        XCTAssertFalse(ReviewLogin.linkVisible(.ok(status: 200, data: data(#"{"open":false}"#))))
        XCTAssertFalse(ReviewLogin.linkVisible(.ok(status: 200, data: data("<html>"))))
        XCTAssertFalse(ReviewLogin.linkVisible(.http(status: 404, error: nil)))
        XCTAssertFalse(ReviewLogin.linkVisible(.network(message: "x")))
    }

    func testReviewLoginOutcomeMatchesAndroid() {
        XCTAssertEqual(ReviewLogin.outcome(.ok(status: 200, data: data(#"{"path":"/?login=ok"}"#))), .open(path: "/?login=ok"))
        XCTAssertEqual(ReviewLogin.outcome(.ok(status: 200, data: data(#"{"path":"//evil.example"}"#))), .error(ReviewLoginCopy.rejected, terminal: false), "앱 밖 경로는 받지 않는다")
        XCTAssertEqual(ReviewLogin.outcome(.ok(status: 200, data: data(#"{"path":"https://evil.example"}"#))), .error(ReviewLoginCopy.rejected, terminal: false))
        XCTAssertEqual(ReviewLogin.outcome(.http(status: 429, error: nil)), .error("시도가 너무 많아요. 잠시 뒤에 다시 해 주세요.", terminal: false))
        XCTAssertEqual(ReviewLogin.outcome(.http(status: 404, error: nil)), .error("이 로그인은 지금 열려 있지 않아요.", terminal: true))
        XCTAssertEqual(ReviewLogin.outcome(.network(message: "x")), .error("연결에 실패했어요. 잠시 뒤에 다시 해 주세요.", terminal: false))
        XCTAssertEqual(ReviewLogin.outcome(.http(status: 401, error: ApiError(error: "아이디 또는 비밀번호가 올바르지 않아요."))),
                       .error("아이디 또는 비밀번호가 올바르지 않아요.", terminal: false), "서버 문장을 그대로")
        XCTAssertEqual(ReviewLogin.outcome(.http(status: 401, error: nil)), .error("아이디 또는 비밀번호를 확인해 주세요.", terminal: false))
    }

    func testReviewLoginBodyAndSubmitGate() {
        let b = ReviewLogin.body(id: "  paytest_01 \n", password: "pw")
        XCTAssertEqual(b["id"] as? String, "paytest_01")
        XCTAssertEqual(b["password"] as? String, "pw")
        XCTAssertEqual((ReviewLogin.body(id: String(repeating: "a", count: 70), password: String(repeating: "p", count: 210))["password"] as? String)?.count, 200)
        XCTAssertTrue(ReviewLogin.canSubmit(door: .open, busy: false, id: "a", password: "b"))
        XCTAssertFalse(ReviewLogin.canSubmit(door: .closed, busy: false, id: "a", password: "b"), "닫힌 문에는 보내지 않는다")
        XCTAssertFalse(ReviewLogin.canSubmit(door: .open, busy: true, id: "a", password: "b"))
        XCTAssertFalse(ReviewLogin.canSubmit(door: .open, busy: false, id: "  ", password: "b"))
        XCTAssertFalse(ReviewLogin.canSubmit(door: .open, busy: false, id: "a", password: ""))
    }

    func testReviewCopyMatchesAndroid() {
        XCTAssertEqual(ReviewLoginCopy.link, "결제 심사용 로그인")
        XCTAssertEqual(ReviewLoginCopy.closed, "이 로그인은 지금 열려 있지 않아요. 심사 기간에만 열어 둡니다.")
        XCTAssertEqual(ReviewLoginCopy.intro, "결제대행사 사이트 심사를 위한 로그인이에요. 일반 이용자는 첫 화면에서 카카오·구글 로그인 또는 게스트로 시작해 주세요.")
    }

    // MARK: 오프라인 착륙

    func testOfflineLandingCopyAndLinks() {
        XCTAssertEqual(OfflineCopy.title, "지금은 오프라인이에요")
        XCTAssertEqual(OfflineCopy.readable, "연결 없이도 읽을 수 있어요")
        XCTAssertEqual(OfflineCopy.body, "퀴즈를 내고 채점하려면 인터넷 연결이 필요해요.\n연결된 뒤 다시 열어 주세요.")
        // 아래 두 링크는 앱에 든 문서로 열린다(연결 없이)
        XCTAssertEqual(CommonRoute(path: OfflineCopy.helpPath), .legal(document: "offline-help", anchor: nil))
        XCTAssertEqual(CommonRoute(path: OfflineCopy.policiesPath), .legal(document: "offline-policies", anchor: nil))
    }

    // 12-18 iOS 동등 검수 — 로그인 뒤 돌아갈 경로는 앱 안 경로만
    func testLoginNextOnlyInAppPaths() {
        XCTAssertEqual(LoginNext.safe("/account/journal"), "/account/journal")
        XCTAssertEqual(LoginNext.safe("/library?course=3"), "/library?course=3")
        XCTAssertNil(LoginNext.safe("//evil.example"))
        XCTAssertNil(LoginNext.safe("https://evil.example"))
        XCTAssertNil(LoginNext.safe("/login?next=%2Faccount"), "로그인으로 다시 돌지 않는다")
        XCTAssertNil(LoginNext.safe("/api/auth/kakao"))
        XCTAssertNil(LoginNext.safe("/"), "홈은 돌아갈 곳이 아니다")
        XCTAssertNil(LoginNext.safe(nil))
    }

    func testWidgetGuideCopyMatchesAndroid() {
        XCTAssertEqual(SettingsCopy.widgetLead, "날마다 한 구절을 홈 화면에서 만나요. 누르면 그 장이 열려요.")
    }
}
