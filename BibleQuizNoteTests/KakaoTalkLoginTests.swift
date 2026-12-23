import XCTest
@testable import BibleQuizNote

/// 카카오톡 앱 로그인(iOS, 2026-12-07) — 안드로이드 KakaoTalkLoginTest 와 같은 결: 언제 쓰는가·스위치는 진짜 true 만·
/// 서버에 무엇을 보내는가·토큰이 문자열화에 안 드러나는가·취소는 로그인 화면으로. SDK 호출 자체는 실기기에서 본다.
final class KakaoTalkLoginTests: XCTestCase {
    func testUsesTalkOnlyWhenKeyServerAndTalkAllAgree() {
        XCTAssertTrue(KakaoTalkLogin.shouldUse(keyPresent: true, serverOn: true, talkInstalled: true))
        XCTAssertFalse(KakaoTalkLogin.shouldUse(keyPresent: false, serverOn: true, talkInstalled: true))
        XCTAssertFalse(KakaoTalkLogin.shouldUse(keyPresent: true, serverOn: false, talkInstalled: true))
        XCTAssertFalse(KakaoTalkLogin.shouldUse(keyPresent: true, serverOn: true, talkInstalled: false))
    }

    func testServerSwitchIsOffUnlessExplicitlyTrue() {
        XCTAssertTrue(KakaoTalkLogin.serverOn(featuresJSON: Data(#"{"kakaoAppLogin":true}"#.utf8)))
        XCTAssertFalse(KakaoTalkLogin.serverOn(featuresJSON: Data(#"{"kakaoAppLogin":false}"#.utf8)))
        XCTAssertFalse(KakaoTalkLogin.serverOn(featuresJSON: Data(#"{"kakaoAppLogin":"true"}"#.utf8)))
        XCTAssertFalse(KakaoTalkLogin.serverOn(featuresJSON: Data(#"{"kakaoAppLogin":1}"#.utf8)))
        XCTAssertFalse(KakaoTalkLogin.serverOn(featuresJSON: Data(#"{"appleIap":true}"#.utf8)), "옛 서버")
        XCTAssertFalse(KakaoTalkLogin.serverOn(featuresJSON: Data("[]".utf8)))
        XCTAssertFalse(KakaoTalkLogin.serverOn(featuresJSON: nil))
        XCTAssertFalse(KakaoTalkLogin.serverOn([:]))
    }

    func testBodyCarriesTokenAndOnlyInternalNext() {
        let t = KakaoTalkLogin.Token(value: "tok_abcdefghijklmnopqrst")
        let b = KakaoTalkLogin.body(t, next: "/garden?kind=due")
        XCTAssertEqual(b["accessToken"] as? String, "tok_abcdefghijklmnopqrst")
        XCTAssertEqual(b["next"] as? String, "/garden?kind=due")
        XCTAssertNil(KakaoTalkLogin.body(t, next: "https://evil.example")["next"])
        XCTAssertNil(KakaoTalkLogin.body(t, next: "//evil.example")["next"])
        XCTAssertNil(KakaoTalkLogin.body(t, next: "/\\evil.example")["next"])
        XCTAssertNil(KakaoTalkLogin.body(t, next: nil)["next"])
        XCTAssertEqual(KakaoTalkLogin.path, "/api/auth/app/kakao")
    }

    func testTokenNeverPrintsItself() {
        let secret = "secret_token_value"
        let o = KakaoTalkLogin.outcome(accessToken: secret, failure: nil)
        XCTAssertEqual(o, .token(KakaoTalkLogin.Token(value: secret)))
        for s in [String(describing: o), String(reflecting: o), "\(o)",
                  String(describing: KakaoTalkLogin.Token(value: secret)), String(reflecting: KakaoTalkLogin.Token(value: secret))] {
            XCTAssertFalse(s.contains("secret"), s)
        }
        var dumped = ""
        dump(o, to: &dumped)
        XCTAssertFalse(dumped.contains("secret"), dumped)
        XCTAssertTrue(Mirror(reflecting: KakaoTalkLogin.Token(value: secret)).children.isEmpty)
    }

    func testCancelReturnsToLoginAndErrorsFallBackToBrowser() {
        // 카카오톡에서 취소·동의 거절 → 로그인 화면(브라우저로 넘기지 않는다)
        XCTAssertEqual(KakaoTalkLogin.outcome(accessToken: nil, failure: .cancelled), .cancelled)
        XCTAssertEqual(KakaoTalkLogin.outcome(accessToken: nil, failure: .accessDenied), .cancelled)
        XCTAssertEqual(LoginOutcome.errorText("cancelled"), "로그인을 취소했어요.")
        // SDK 오류·빈 토큰 → 브라우저로
        XCTAssertEqual(KakaoTalkLogin.outcome(accessToken: nil, failure: .other), .failed)
        XCTAssertEqual(KakaoTalkLogin.outcome(accessToken: "tok", failure: .other), .failed, "오류가 있으면 토큰이 있어도 실패")
        XCTAssertEqual(KakaoTalkLogin.outcome(accessToken: "  ", failure: nil), .failed)
        XCTAssertEqual(KakaoTalkLogin.outcome(accessToken: nil, failure: nil), .failed)
        XCTAssertEqual(KakaoTalkLoginBridge.classify(NSError(domain: "x", code: 1)), .other)
    }

    func testServer503FallsBackToBrowserOthersFinish() {
        XCTAssertEqual(KakaoTalkLogin.afterServer(.http(status: 503, error: nil)), .browser)
        XCTAssertEqual(KakaoTalkLogin.afterServer(.http(status: 400, error: nil)), .browser)
        XCTAssertEqual(KakaoTalkLogin.afterServer(.http(status: 403, error: nil)), .browser)
        XCTAssertEqual(KakaoTalkLogin.afterServer(.http(status: 500, error: nil)), .browser)
        XCTAssertEqual(KakaoTalkLogin.afterServer(.http(status: 409, error: nil)), .finish)
        XCTAssertEqual(KakaoTalkLogin.afterServer(.ok(status: 200, data: Data(#"{"path":"/?login=ok"}"#.utf8))), .finish)
        XCTAssertEqual(KakaoTalkLogin.afterServer(.network(message: "x")), .browser)
    }

    @MainActor
    func testEmptyKeyNeverWakesSdk() {
        // 이 시험 빌드는 키가 비어 있다(project.yml 기본값) — 로그인 길도, 돌아오는 주소 처리도 열리지 않는다
        XCTAssertEqual(BqShareConfig.kakaoKey, "")
        XCTAssertFalse(KakaoTalkLoginBridge.talkInstalled(key: ""))
        XCTAssertFalse(KakaoSdkSetup.ensure(""))
        XCTAssertNil(KakaoSdkSetup.initializedKey)
        XCTAssertFalse(KakaoTalkLoginBridge.handleOpenUrl(URL(string: "kakaoabc://oauth?code=x")!))
    }

    @MainActor
    func testInfoPlistAllowsKakaoTalkLoginProbe() {
        let schemes = Bundle.main.object(forInfoDictionaryKey: "LSApplicationQueriesSchemes") as? [String] ?? []
        for s in ["kakaokompassauth", "kakaolink", "kakaoplus"] { XCTAssertTrue(schemes.contains(s), s) }
        XCTAssertEqual(URL(string: KakaoTalkLoginBridge.talkAuthProbe)?.scheme, "kakaokompassauth")
    }

    // 2026-12-19 — 카카오톡 로그인 실패 → 브라우저로 물러날 때의 기록·안내
    func testFallbackReportCarriesOnlySanitizedReason() {
        let r = KakaoTalkLogin.fallbackReport(reason: "client_NotSupported")
        XCTAssertEqual(r["message"] as? String, "kakao_talk_login_fallback:client_NotSupported")
        XCTAssertEqual(r["path"] as? String, "/login")
        XCTAssertEqual(r["clientHint"] as? String, "ios-kakao-talk")
        XCTAssertEqual(Set(r.keys), ["message", "path", "clientHint"])
    }

    func testSanitizeDropsEverythingButAsciiWordChars() {
        XCTAssertEqual(KakaoTalkLogin.sanitize("auth_Misconfigured"), "auth_Misconfigured")
        XCTAssertEqual(KakaoTalkLogin.sanitize("token=abc.def 홍길동@kakao.com"), "tokenabcdefkakaocom")
        XCTAssertEqual(KakaoTalkLogin.sanitize("한글만"), "unknown")
        XCTAssertEqual(KakaoTalkLogin.sanitize(""), "unknown")
        XCTAssertEqual(KakaoTalkLogin.sanitize(String(repeating: "a", count: 200)).count, 60)
    }

    func testFallbackNoticeMentionsPrivateRelayAndVpn() {
        for t in [KakaoTalkLogin.fallbackNotice, KakaoTalkLogin.relayHint] {
            XCTAssertTrue(t.contains("iCloud 비공개 릴레이"), t)
            XCTAssertTrue(t.contains("VPN"), t)
        }
        XCTAssertTrue(KakaoTalkLogin.fallbackNotice.hasPrefix("카카오톡 로그인이 되지 않아"))
    }

    func testFailureCodeForNonSdkError() {
        struct E: Error {}
        XCTAssertEqual(KakaoTalkLoginBridge.failureCode(E()), "non_sdk")
    }
}
