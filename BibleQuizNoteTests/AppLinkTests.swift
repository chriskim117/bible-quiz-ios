import XCTest
@testable import BibleQuizNote

/// 바깥 링크·푸시 경로 → 탭과 하위 화면(AppRoute·GardenRouter·CommonRoute), 계정 복구(RecoveryLink), 초대 코드(InviteRef), 로그인 challenge(AppChallenge).
/// 기준은 안드로이드 NativeRoutes.kt 의 경로 표다.
final class AppLinkTests: XCTestCase {

    // MARK: 경로 → 정원 탭 하위 화면

    func testGardenSubScreensOpenInsideGardenTab() {
        let cases: [(String, GardenPath)] = [
            ("/cert", .cert),
            ("/stats", .stats),
            ("/ranking", .ranking),
            ("/meadow", .meadow),
            ("/list?kind=due", .list(kind: "due")),
            ("/library", .library(shelf: nil)),
            ("/library?shelf=jesus", .library(shelf: "jesus")),
            ("/library/trial", .trial),
            ("/library/sermon-mount", .course(id: "sermon-mount")),
            ("/journey", .journey(id: nil)),
            ("/journey?id=abc", .journey(id: "abc")),
            ("/advent", .advent),
            ("/seasons/lent-2027", .season(id: "lent-2027")),
            ("/account/journal?verseId=5", .journal(verseId: 5)),
            ("/account/journal", .journal(verseId: nil)),
            ("/decor-share/" + String(repeating: "a", count: 48), .decorShare(token: String(repeating: "a", count: 48))),
            // 받은 선물권 — 2026-12-19 사용자 결정으로 안드로이드처럼 앱 화면(GardenGiftPassView)으로 연다
            ("/gift-pass/ABCD-EFGH-IJKL?ref=T009", .giftPass(code: "ABCD-EFGH-IJKL", ref: "T009")),
        ]
        for (path, screen) in cases {
            XCTAssertEqual(AppRoute.of(path), .garden(path), path)
            XCTAssertEqual(GardenRouter.action(path), .push(screen), path)
        }
    }

    func testGardenRootAndUnknownStayOnGardenTab() {
        XCTAssertEqual(AppRoute.of("/garden"), .tab(.garden))
        XCTAssertEqual(AppRoute.of("/garden#faith-tree"), .garden("/garden#faith-tree"), "나무 자리를 버리지 않는다")
        XCTAssertEqual(AppRoute.of("/seasons"), .tab(.garden), "절기 id 가 없으면 정원 첫 화면")
        XCTAssertEqual(AppRoute.of("/gift-pass/preview"), .tab(.garden), "맛보기는 웹 화면 — 선물권 코드로 열지 않는다")
        XCTAssertEqual(GardenRouter.action("/gift-pass/preview"), .unknown)
    }

    /// 구독 링크는 앱 안 「내 이용권」으로, 결제 내역은 결제 내역 화면으로 — 안드로이드 NativeRoutes(access·billing)와 같다(2026-12-19)
    func testPremiumLinksOpenSubscription() {
        for p in ["/premium", "/premium?from=quiz", "/access", "/products"] {
            XCTAssertEqual(CommonRoute(path: p), .subscription, p)
            XCTAssertEqual(AppRoute.of(p), .settings(p), p)
        }
        XCTAssertEqual(CommonRoute(path: "/settings/billing"), .billing(refunds: false))
        XCTAssertEqual(CommonRoute(path: "/settings/billing#refunds"), .billing(refunds: true))
        for p in ["/settings/billing", "/settings/billing#refunds"] { XCTAssertEqual(AppRoute.of(p), .settings(p), p) }
    }

    // MARK: 경로 → 설정 탭 하위 화면

    func testSettingsSubScreensOpenInsideSettingsTab() {
        let cases: [(String, CommonRoute)] = [
            ("/settings/reports", .reports),
            ("/help", .help),
            ("/support", .support),
            ("/terms", .legal(document: "terms", anchor: nil)),
            ("/privacy", .legal(document: "privacy", anchor: nil)),
            ("/refund-policy#refunds", .legal(document: "refund-policy", anchor: "refunds")),
        ]
        for (path, screen) in cases {
            XCTAssertEqual(AppRoute.of(path), .settings(path), path)
            XCTAssertEqual(CommonRoute(path: path), screen, path)
        }
        XCTAssertEqual(AppRoute.of("/settings"), .tab(.settings))
        // 내 계정·로그인은 따로 된 화면(2026-12-09, 안드로이드 /account·/login) — 설정 탭 안에 그 화면까지 연다
        let accountScreens: [(String, CommonRoute)] = [
            ("/login", .login(deleted: false)),
            ("/login?next=%2Flibrary", .login(deleted: false, next: "/library")),
            ("/login?deleted=1", .login(deleted: true)),
            ("/account", .account),
        ]
        for (path, screen) in accountScreens {
            XCTAssertEqual(AppRoute.of(path), .settings(path), path)
            XCTAssertEqual(CommonRoute(path: path), screen, path)
        }
    }

    // MARK: 그 밖의 탭

    func testOtherTabsKeepTheirRoutes() {
        XCTAssertEqual(AppRoute.of("/"), .tab(.home))
        XCTAssertEqual(AppRoute.of("/?ref=AB12CD34"), .tab(.home), "초대 코드는 홈 위에서 따로 알린다")
        XCTAssertEqual(AppRoute.of("/?verse=3"), .quiz(.picked(verseId: 3, recite: false)), "고른 절 — 안드로이드 QuizEntry.pickedVerseId")
        XCTAssertEqual(AppRoute.of("/bible/43/3"), .bible("/bible/43/3"))
        XCTAssertEqual(AppRoute.of("/shorts?start=45318"), .shorts(start: 45318))
        XCTAssertEqual(AppRoute.of("/group?g=abc"), .group("/group?g=abc"))
        XCTAssertEqual(AppRoute.of("/group/meeting"), .group("/group/meeting"))
        XCTAssertEqual(AppRoute.of("/join/ab12"), .group("/join/ab12"))
        XCTAssertEqual(AppRoute.of("/goldenbell?code=123456"), .group("/goldenbell?code=123456"))
    }

    // MARK: 계정 복구

    private let token = String(repeating: "A", count: 21) + "_-" + String(repeating: "z", count: 20)

    func testRecoverIsAccountRecoveryNotCert() {
        XCTAssertEqual(token.count, 43)
        XCTAssertEqual(AppRoute.of("/recover"), .recover)
        XCTAssertNotEqual(GardenRouter.action("/recover"), .push(.cert), "/recover 는 인증서 화면이 아니다")
    }

    func testRecoveryLinkReadsTokenFromFragmentOnly() {
        let ok = RecoveryLink.parse(URL(string: "https://biblequiznote.com/recover#token=\(token)")!)
        XCTAssertEqual(ok?.token, token)
        XCTAssertEqual(RecoveryLink.parse(URL(string: "https://play.biblequiznote.com/recover/#token=\(token)")!)?.token, token)
        XCTAssertEqual(RecoveryLink.parse(URL(string: "biblequiznote://open/recover#token=\(token)")!)?.token, token)
        // 복구 주소지만 토큰이 없거나 틀리면 안내만
        XCTAssertNotNil(RecoveryLink.parse(URL(string: "https://biblequiznote.com/recover")!))
        XCTAssertNil(RecoveryLink.parse(URL(string: "https://biblequiznote.com/recover")!)?.token)
        XCTAssertNil(RecoveryLink.parse(URL(string: "https://biblequiznote.com/recover#token=short")!)?.token)
        XCTAssertNil(RecoveryLink.parse(URL(string: "https://biblequiznote.com/recover#token=\(token)&token=\(token)")!)?.token, "두 번 오면 받지 않는다")
        XCTAssertNil(RecoveryLink.parse(URL(string: "https://biblequiznote.com/recover?token=\(token)")!)?.token, "쿼리의 토큰은 받지 않는다(서버 로그에 남는다)")
        // 다른 호스트·다른 경로는 복구가 아니다
        XCTAssertNil(RecoveryLink.parse(URL(string: "https://evil.example/recover#token=\(token)")!))
        XCTAssertNil(RecoveryLink.parse(URL(string: "https://biblequiznote.com/cert#token=\(token)")!))
    }

    func testRecoveryOutcomeMatchesAndroidContract() {
        XCTAssertEqual(RecoveryLink.outcome(.ok(status: 200, data: Data(#"{"ok":true}"#.utf8))), .recovered)
        XCTAssertEqual(RecoveryLink.outcome(.http(status: 410, error: ApiError(error: "만료되거나 이미 사용한 링크입니다. 새 복구 링크를 요청해 주세요."))),
                       .failed("만료되거나 이미 사용한 링크입니다. 새 복구 링크를 요청해 주세요.", terminal: true))
        XCTAssertEqual(RecoveryLink.outcome(.http(status: 429, error: ApiError(error: "로그인 전환이 많습니다. 10분 후 다시 시도해 주세요."))),
                       .failed("로그인 전환이 많습니다. 10분 후 다시 시도해 주세요.", terminal: false))
        XCTAssertEqual(RecoveryLink.outcome(.http(status: 409, error: nil)), .failed("복구할 수 없습니다. 고객지원에 문의해 주세요.", terminal: true))
        XCTAssertEqual(RecoveryLink.outcome(.network(message: "x")), .failed("연결을 확인한 뒤 다시 시도해 주세요.", terminal: false))
    }

    // MARK: 초대 코드(/?ref=)

    func testInviteRefMatchesAndroidConditions() {
        XCTAssertEqual(InviteRef.code(from: "/?ref=AB12CD34"), "AB12CD34")
        XCTAssertEqual(InviteRef.code(from: "/?ref=%20T009%20"), "T009", "앞뒤 공백을 뗀다")
        XCTAssertEqual(InviteRef.code(from: "/?verse=3&ref=T009"), "T009", "퀴즈 진입에 함께 와도 받는다")
        XCTAssertNil(InviteRef.code(from: "/?ref=AB"), "3자 미만")
        XCTAssertNil(InviteRef.code(from: "/?ref=ABCDEFGHIJKLM"), "12자 초과")
        XCTAssertNil(InviteRef.code(from: "/"))
        XCTAssertNil(InviteRef.code(from: "/gift/abc123?ref=T009"), "선물 화면의 ref 는 그 화면이 쓴다")
    }

    func testKakaoLinkInPassesRefThroughToClaim() {
        let shared = KakaoLinkIn.sharedPath("/?ref=AB12CD34")
        XCTAssertEqual(shared, "/?ref=AB12CD34")
        XCTAssertEqual(InviteRef.code(from: shared ?? ""), "AB12CD34")
        XCTAssertNil(KakaoLinkIn.sharedPath("/recover"), "복구는 카카오 공유 경로가 아니다")
    }

    // MARK: 로그인 challenge

    func testAppChallengeShape() {
        let c = PKCE.challenge(PKCE.verifier())
        XCTAssertTrue(AppChallenge.valid(c), "S256 challenge 는 43자 base64url — 서버 isChallenge 와 같다")
        XCTAssertFalse(AppChallenge.valid("short"))
        XCTAssertFalse(AppChallenge.valid(String(repeating: "a", count: 42) + "="))
        XCTAssertEqual(AppChallenge.path, "/api/auth/app/challenge")
    }
}
