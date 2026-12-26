import XCTest
@testable import BibleQuizNote

/// 계정 칸 계약 — 서버 app/api/{talents,attendance,briefing,account/privacy,report/unread,auth/nickname,auth/link,auth/app/redeem}
/// 의 응답 모양과 안드로이드 Account.kt·NativeAuthFlow.kt 의 해석이 iOS 와 같은지 잠근다.
final class AccountExtrasTests: XCTestCase {
    private func data(_ s: String) -> Data { Data(s.utf8) }

    // MARK: 닉네임 규칙 — 웹이 만든 기대값(안드로이드 AccountTest 와 같은 파일)

    func testNicknameRulesMatchWebFixture() throws {
        struct Case: Decodable { let name: String; let error: String? }
        let url = try XCTUnwrap(Bundle(for: AccountExtrasTests.self).url(forResource: "NicknameCases", withExtension: "json"))
        let cases = try JSONDecoder().decode([Case].self, from: Data(contentsOf: url))
        XCTAssertGreaterThanOrEqual(cases.count, 20)
        for c in cases { XCTAssertEqual(Nickname.validate(c.name), c.error, "닉네임 \(c.name)") }
        XCTAssertEqual(Nickname.normalize("  새벽   이슬  "), "새벽 이슬")
    }

    func testNicknameReplyMustEchoSentNameAndLock() {
        XCTAssertNotNil(AccountDecode.nickname(data(#"{"nickname":"새벽 이슬","nicknameLocked":true}"#), sent: "새벽 이슬"))
        XCTAssertNil(AccountDecode.nickname(data(#"{"nickname":"다른이름","nicknameLocked":true}"#), sent: "새벽 이슬"))
        XCTAssertNil(AccountDecode.nickname(data(#"{"nickname":"새벽 이슬","nicknameLocked":false}"#), sent: "새벽 이슬"))
        XCTAssertNil(AccountDecode.nickname(data(#"{"error":"이미 누군가 쓰고 있는 닉네임이에요. 다른 이름으로 정해주세요","code":"TAKEN"}"#), sent: "새벽 이슬"))
    }

    func testMeDecodesNicknameLockedAndSwitchWarning() throws {
        let json = #"{"revoked":false,"loginSwitchWarning":true,"user":{"nickname":null,"nicknameLocked":false,"userCode":"AB12CD34","isAdult":false,"plan":null,"providers":{"kakao":true,"google":false,"apple":false}},"providers":{"kakao":true,"google":true,"apple":true}}"#
        let me = try JSONDecoder().decode(MeResponse.self, from: data(json))
        XCTAssertEqual(me.user?.nicknameLocked, false)
        XCTAssertEqual(me.loginSwitchWarning, true)
    }

    // MARK: 출석·달란트

    func testTalentsDecodesServerShape() throws {
        // app/api/talents 의 실제 모양(tiers·cert:null·plantedToday 같은 더 있는 필드는 무시한다)
        let json = #"{"balance":1250,"attendedToday":false,"canEarn":true,"premium":true,"remaining":{"quiz":7,"quizLimit":10,"retry":3,"retryLimit":5,"commentary":4,"commentaryLimit":5,"cert":null,"certLimit":3},"tiers":{"free":{"quiz":3}},"plantedToday":2,"plantedTotal":40}"#
        let t = try XCTUnwrap(AccountDecode.talents(data(json)))
        XCTAssertEqual(t.balance, 1250)
        XCTAssertTrue(t.premium)
        XCTAssertEqual(TalentCopy.cells(t.remaining).map(\.1), ["3/10", "2/5", "1/5"]) // 웹처럼 쓴 수/한도
        XCTAssertEqual(TalentCopy.earnLine(t), "출석하면 50 달란트가 쌓이고 그날이 출석표에 남아요.")
        XCTAssertNil(AccountDecode.talents(data(#"{"balance":-1,"attendedToday":false,"premium":false,"remaining":{"quiz":0,"quizLimit":3,"retry":0,"retryLimit":3,"commentary":0,"commentaryLimit":1}}"#)))
        XCTAssertNil(AccountDecode.talents(data(#"{"balance":10,"attendedToday":false,"premium":false}"#))) // remaining 없음
        XCTAssertNil(AccountDecode.talents(data(#"{"error":"잠시 후 다시 시도해 주세요."}"#)))
    }

    /// 무료 회원도 달란트를 모은다(2026-12-26) — 문구는 premium 이 아니라 canEarn 으로 갈린다
    func testFreeMemberEarnsTalents() {
        let json = #"{"balance":0,"attendedToday":false,"canEarn":true,"premium":false,"remaining":{"quiz":10,"quizLimit":10,"retry":3,"retryLimit":3,"commentary":3,"commentaryLimit":3}}"#
        guard let t = AccountDecode.talents(json.data(using: .utf8)!) else { return XCTFail("무료 응답을 읽지 못했다") }
        XCTAssertTrue(t.earns)
        XCTAssertEqual(TalentCopy.earnLine(t), "출석하면 50 달란트가 쌓이고 그날이 출석표에 남아요.")
    }

    func testFreeTalentCopy() throws {
        let t = TalentsReply(balance: 0, attendedToday: true, premium: false,
                             remaining: .init(quiz: 0, quizLimit: 3, retry: 0, retryLimit: 3, commentary: 0, commentaryLimit: 1))
        XCTAssertEqual(TalentCopy.earnLine(t), "오늘 출석이 기록에 남았어요 — 기록 화면의 출석표에서 볼 수 있어요.")
        XCTAssertEqual(TalentCopy.forEveryone, "달란트는 누구나 무료로 모을 수 있어요")
    }

    /// 달란트 보상 문구 — 웹 lib/constants.ts·안드로이드 TalentCopy 와 글자 그대로(계약 talent-rewards-contract 2026-12-09)
    func testTalentRewardCopy() {
        XCTAssertEqual(TalentCopy.inviteReward, "친구가 링크로 들어오면 나와 친구 모두 +1000, 가입하면 모두 +3000 달란트 (들어온 보상은 하루 5명까지)")
        XCTAssertEqual(TalentCopy.notice, "달란트로 초장·다시 세운 돌·절기 정원을 꾸며요 · 현금이나 유료 기능에는 쓸 수 없어요")
        XCTAssertEqual(TalentCopy.inviteGiftLine(1000), "초대 선물로 1000 달란트를 받았어요")
        XCTAssertEqual(TalentCopy.inviteGiftLine(3000), "가입 선물로 3000 달란트를 받았어요")
        XCTAssertNil(TalentCopy.inviteGiftLine(nil))
        XCTAssertNil(TalentCopy.inviteGiftLine(0))
        XCTAssertNil(TalentCopy.inviteGiftLine(500))
        XCTAssertEqual(TalentCopy.withInviteGift("환영", reward: 1000), "환영\n초대 선물로 1000 달란트를 받았어요")
        XCTAssertEqual(TalentCopy.withInviteGift("환영", reward: nil), "환영")
        func claim(_ json: String) throws -> InviteClaimReply { try JSONDecoder().decode(InviteClaimReply.self, from: data(json)) }
        XCTAssertEqual(try claim(#"{"welcomed":true,"reward":1000}"#).reward, 1000)
        XCTAssertEqual(try claim(#"{"welcomed":true,"reward":{"kind":"invitee-signup","amount":3000}}"#).reward, 3000)
        XCTAssertNil(try claim(#"{"welcomed":true}"#).reward)
        XCTAssertNil(try claim(#"{"welcomed":true,"reward":0}"#).reward)
        XCTAssertEqual(try claim(#"{"welcomed":true,"reward":"x"}"#).welcomed, true)
        XCTAssertEqual(TalentCopy.moreWaysTitle, "더 받는 법")
        XCTAssertEqual(TalentCopy.moreWays, "연속 출석 7일 +300 · 30일 +1500 / 암송 완성 +100 / 모임 첫 글 +30 · 릴레이·골든벨 +50 · 우승 +300 / 여정 완주 +1000 · 절기 완주 +2000")
    }

    func testAttendanceNeedsAllFields() {
        let a = AccountDecode.attendance(data(#"{"attendedToday":true,"eligible":true,"granted":true,"earned":50,"balance":1300}"#))
        XCTAssertEqual(a, AttendanceReply(attendedToday: true, granted: true, earned: 50, balance: 1300))
        XCTAssertNil(AccountDecode.attendance(data(#"{"attendedToday":true,"balance":1300}"#)))
    }

    // MARK: 브리핑·공개 설정·문의 답변 수

    func testBriefingNullAndFull() throws {
        let none = try XCTUnwrap(AccountDecode.briefing(data(#"{"briefing":null}"#)))
        XCTAssertNil(none.briefing)
        XCTAssertNil(AccountDecode.briefing(data(#"{"premium":false}"#))) // briefing 키가 없으면 응답이 아니다
        let json = #"{"premium":true,"briefing":{"weekKey":"2026-W49","stats":{"planted":3,"fruits":12,"dawn":1,"notes":0},"dueTop":[{"verseId":45318,"reference":"요한복음 3:16"}],"suggestion":{"kind":"water","label":"잊히기 전에 물 줄 말씀부터 돌봐요","href":"/garden"},"coach":null}}"#
        let b = try XCTUnwrap(AccountDecode.briefing(data(json))?.briefing)
        XCTAssertEqual(b.stats.fruits, 12)
        XCTAssertEqual(b.dueTop.first?.verseId, 45318)
        XCTAssertEqual(b.suggestion?.href, "/garden")
        // /?retry= 는 앱 경로에서 그 절의 퀴즈다(브리핑 「물주기 →」)
        XCTAssertEqual(AppRoute.of("/?retry=45318"), .quiz(.of(verseId: 45318, recite: false)))
    }

    func testPrivacyAndUnread() {
        XCTAssertEqual(AccountDecode.privacy(data(#"{"showLastActive":false}"#)), PrivacyReply(showLastActive: false))
        XCTAssertNil(AccountDecode.privacy(data(#"{"error":"로그인이 필요해요"}"#)))
        XCTAssertEqual(AccountDecode.unread(data(#"{"unread":2}"#)), 2)
        XCTAssertEqual(AccountDecode.unread(data(#"{"unread":0}"#)), 0)
        XCTAssertNil(AccountDecode.unread(data(#"{"unread":-1}"#)))
        XCTAssertNil(AccountDecode.unread(data(#"{"unread":"3"}"#)))
    }

    // MARK: 로그인 수단 연결

    private let state = "link_" + String(repeating: "A", count: 43)
    private let origin = URL(string: "https://biblequiznote.com")!

    func testLinkStartURLFromAuthorizeURL() throws {
        XCTAssertEqual(AccountDecode.linkURL(data(#"{"url":"https://kauth.kakao.com/oauth/authorize?state=x"}"#)), "https://kauth.kakao.com/oauth/authorize?state=x")
        XCTAssertNil(AccountDecode.linkURL(data(#"{"error":"로그인 수단이 준비되지 않았습니다."}"#)))

        let google = "https://accounts.google.com/o/oauth2/v2/auth?client_id=c&state=\(state)&prompt=login"
        let url = try XCTUnwrap(AccountLink.startURL(authorize: google, origin: origin, challenge: "ch"))
        let c = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false))
        XCTAssertEqual(c.host, "biblequiznote.com")
        XCTAssertEqual(c.path, "/api/auth/app/link-start")
        let q = Dictionary(uniqueKeysWithValues: (c.queryItems ?? []).map { ($0.name, $0.value ?? "") })
        XCTAssertEqual(q, ["provider": "google", "state": state, "app_challenge": "ch"])

        let kakao = "https://kauth.kakao.com/oauth/authorize?state=\(state)"
        XCTAssertEqual(AccountLink.startURL(authorize: kakao, origin: origin, challenge: "ch")
            .flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "provider" }?.value }, "kakao")
    }

    func testLinkStartRejectsForeignOrMalformed() {
        XCTAssertNil(AccountLink.startURL(authorize: "https://evil.example/oauth?state=\(state)", origin: origin, challenge: "ch"))
        XCTAssertNil(AccountLink.startURL(authorize: "http://kauth.kakao.com/oauth?state=\(state)", origin: origin, challenge: "ch"))
        XCTAssertNil(AccountLink.startURL(authorize: "https://kauth.kakao.com:8443/oauth?state=\(state)", origin: origin, challenge: "ch"))
        XCTAssertNil(AccountLink.startURL(authorize: "https://kauth.kakao.com/oauth?state=login_abc", origin: origin, challenge: "ch"))
        XCTAssertNil(AccountLink.startURL(authorize: "https://kauth.kakao.com/oauth", origin: origin, challenge: "ch"))
    }

    func testRedeemPathOutcome() {
        // continueSocialLink: 끝 → 절대 주소 /login?linked=, 다음 재인증 → 공급자 인가 URL, 실패 → /login?error=
        XCTAssertEqual(AccountLink.outcome("https://biblequiznote.com/login?linked=google"), .linked("google"))
        XCTAssertEqual(AccountLink.outcome("/login?linked=kakao"), .linked("kakao"))
        let next = "https://kauth.kakao.com/oauth/authorize?state=\(state)"
        XCTAssertEqual(AccountLink.outcome(next), .next(next))
        XCTAssertEqual(AccountLink.outcome("https://biblequiznote.com/login?error=link_conflict"), .failed("link_conflict"))
        XCTAssertEqual(AccountLink.outcome("/login?error=link_expired"), .failed("link_expired"))
        XCTAssertEqual(AccountLink.outcome("/account"), .failed("oauth_failed"))
    }

    func testLinkSentencesMatchWeb() {
        XCTAssertEqual(AccountLink.linkedMessage("kakao"), "카카오 계정이 연결됐어요. 어느 쪽으로 로그인해도 같은 기록을 만나요.")
        XCTAssertEqual(AccountLink.error("link_conflict"), "그 계정은 이미 다른 사용자에 연결돼 있어요. 계정 복구가 필요하면 로그인 없이도 되는 고객지원(/support)으로 알려주세요.")
        XCTAssertEqual(AccountLink.error("unknown"), "문제가 생겼어요. 다시 시도해 주세요.")
        XCTAssertEqual(AccountLink.errorMessages.count, 9)
    }

    /// Apple 로만 가입한 계정은 Apple 로 본인 확인하고 연결한다(2026-12-07, 서버 POST /api/auth/app/apple/link)
    func testAppleOnlyMemberReauthsWithApple() throws {
        func me(_ json: String) throws -> MeResponse { try JSONDecoder().decode(MeResponse.self, from: data(json)) }
        let appleOnly = try me(#"{"user":{"providers":{"kakao":false,"google":false,"apple":true}},"providers":{"kakao":true,"google":true,"apple":true}}"#)
        let appleKakao = try me(#"{"user":{"providers":{"kakao":true,"google":false,"apple":true}}}"#)
        let kakaoOnly = try me(#"{"user":{"providers":{"kakao":true,"google":false,"apple":false}}}"#)
        let old = try me(#"{"user":{"providers":{"kakao":true}}}"#)
        XCTAssertTrue(AccountLink.reauthByApple(appleOnly.user?.providers))
        XCTAssertFalse(AccountLink.reauthByApple(appleKakao.user?.providers), "카카오가 있으면 옛 길(카카오로 확인)")
        XCTAssertFalse(AccountLink.reauthByApple(kakaoOnly.user?.providers))
        XCTAssertFalse(AccountLink.reauthByApple(old.user?.providers), "apple 칸이 없는 옛 응답")
        XCTAssertFalse(AccountLink.reauthByApple(nil))
        XCTAssertEqual(AccountLink.confirmText(for: appleOnly), AccountLink.confirmMessageApple)
        XCTAssertEqual(AccountLink.confirmText(for: kakaoOnly), AccountLink.confirmMessage)
        XCTAssertEqual(AccountLink.confirmText(for: nil), AccountLink.confirmMessage)
        XCTAssertTrue(AccountLink.confirmMessageApple.contains("Apple 계정으로 본인임을 확인"))
        XCTAssertFalse(AccountLink.appleOnly.contains("지원하지 않아요"), "연결 단추가 보이므로 「아직 지원하지 않아요」를 말하지 않는다")
    }

    func testAppleNonceAndLinkReplyDecode() {
        let raw = String(repeating: "a", count: 43)
        XCTAssertEqual(AccountDecode.appleNonce(data(#"{"nonce":"\#(raw)"}"#)), raw)
        XCTAssertNil(AccountDecode.appleNonce(data(#"{"nonce":"short"}"#)))
        XCTAssertNil(AccountDecode.appleNonce(data(#"{"error":"not_configured"}"#)))
        // /api/auth/app/apple/link 는 /api/auth/link 와 같은 {url} — 같은 해석·같은 link-start 변환을 탄다
        let url = "https://accounts.google.com/o/oauth2/v2/auth?state=\(state)&prompt=login"
        XCTAssertEqual(AccountDecode.linkURL(data(#"{"url":"\#(url)"}"#)), url)
        XCTAssertNil(AccountDecode.linkURL(data(#"{"error":"지금 로그인한 회원의 Apple 계정이 아니에요.","code":"REAUTH_MISMATCH"}"#)))
    }

    /// 무료 회원의 해설 칸은 평생 맛보기다 — 「새 해설 0/5」가 보였다(2026-12-06)
    func testFreeCommentaryCellIsLifetimeTrial() {
        let json = #"{"balance":0,"attendedToday":false,"canEarn":false,"premium":false,"remaining":{"quiz":3,"quizLimit":3,"retry":3,"retryLimit":3,"commentary":2,"commentaryLimit":3,"commentaryPeriod":"lifetime"}}"#
        guard let r = AccountDecode.talents(json.data(using: .utf8)!)?.remaining else { return XCTFail("무료 응답을 읽지 못했다") }
        XCTAssertEqual(TalentCopy.cells(r).last?.0, "해설 맛보기")
        XCTAssertEqual(TalentCopy.cells(r).last?.1, "1/3")
    }
}
