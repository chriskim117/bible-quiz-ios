import XCTest
@testable import BibleQuizNote

/// 로그인 계약 — 서버 lib/auth/app-handoff.ts(콜백 주소·PKCE S256)·lib/auth/apple.ts(nonce SHA-256 16진)·lib/auth/service.ts(결과 쿼리)와 맞물린다.
final class AuthTests: XCTestCase {
    func testPkceChallengeMatchesServerS256() {
        // 같은 입력을 서버 challengeOf(Node sha256 → base64url)와 파이썬으로 계산한 값
        XCTAssertEqual(PKCE.challenge("dBjftJeZ4CVP-mJ92K9mmLUVxgqcZDf5x8uuL3BBqAgS"), "5Zb-hJTpCd6Z2Cl2xoeSK96oaDTU9Ayb9P0ptGP1xf0")
    }

    func testVerifierIs43Base64Url() {
        let v = PKCE.verifier()
        XCTAssertEqual(v.count, 43) // 서버 B64URL_43
        XCTAssertNil(v.range(of: "[^A-Za-z0-9_-]", options: .regularExpression))
        XCTAssertNotEqual(v, PKCE.verifier())
    }

    func testAppleNonceHashIsHexSha256() {
        XCTAssertEqual(PKCE.sha256Hex("abc"), "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
    }

    func testCallbackParse() {
        XCTAssertEqual(AuthCallback.parse(URL(string: "com.biblequiznote.app://auth?code=abc_DEF-123")!), .code("abc_DEF-123"))
        XCTAssertEqual(AuthCallback.parse(URL(string: "com.biblequiznote.app://auth?error=blocked")!), .error("blocked"))
        XCTAssertEqual(AuthCallback.parse(URL(string: "com.biblequiznote.app://auth?code=a%20b")!), .error("oauth_failed"))
        XCTAssertEqual(AuthCallback.parse(URL(string: "com.biblequiznote.app://evil?code=abc")!), .unrelated)
        XCTAssertEqual(AuthCallback.parse(URL(string: "https://auth?code=abc")!), .unrelated)
    }

    func testLoginOutcomeReadsServerMarkers() {
        XCTAssertEqual(LoginOutcome.message(for: "/?login=ok").ok, true)
        XCTAssertEqual(LoginOutcome.message(for: "/?login=ok&moved=3").text, "로그인했어요.")
        XCTAssertEqual(LoginOutcome.message(for: "/?login=ok&restored=1").text, "탈퇴가 취소됐어요. 자동결제·알림은 꺼진 채라 필요하면 다시 켜 주세요.",
                       "안드로이드 LoginLanding.RESTORED 와 같은 글")
        XCTAssertEqual(LoginOutcome.message(for: "/login?error=blocked").ok, false)
        XCTAssertTrue(LoginOutcome.message(for: "/login?error=blocked").text.contains("제한"))
    }

    func testMeDecodesAppleProvider() throws {
        let json = #"{"revoked":false,"user":{"nickname":"새벽의 요한","userCode":"MD8CUBU8","plan":null,"providers":{"kakao":false,"google":false,"apple":true}},"providers":{"kakao":true,"google":true,"apple":true},"deletion":["구독이 없어요"]}"#
        let me = try JSONDecoder().decode(MeResponse.self, from: Data(json.utf8))
        XCTAssertEqual(me.user?.providers?.apple, true)
        XCTAssertEqual(me.providers?.apple, true)
        XCTAssertEqual(me.deletion?.first, "구독이 없어요")
    }

    func testMeWithoutAppleKeepsLoginClosed() async throws {
        // 서버가 Apple 을 켜지 않았으면(providers.apple 없음) 카카오·구글도 열지 않는다 — 심사 4.8
        let json = #"{"revoked":false,"user":null,"providers":{"kakao":true,"google":true}}"#
        let me = try JSONDecoder().decode(MeResponse.self, from: Data(json.utf8))
        XCTAssertNotEqual(me.providers?.apple, true)
    }

    func testAccountOutcomeSentences() {
        XCTAssertNil(AuthModel.outcome(.ok(status: 200, data: Data()), what: "로그아웃"))
        XCTAssertTrue(AuthModel.outcome(.http(status: 401, error: nil), what: "탈퇴")!.contains("로그인이 풀렸어요"))
        XCTAssertTrue(AuthModel.outcome(.network(message: "x"), what: "탈퇴")!.hasPrefix("탈퇴 요청을"))
    }

    func testTtsPathsCarryVersion() {
        XCTAssertEqual(TTSPath.bible(31085), "/api/tts?verseId=31085&v=\(ttsURLVersion)&source=bible")
        XCTAssertFalse(TTSPath.quiz(1).contains("source="))
    }
}
