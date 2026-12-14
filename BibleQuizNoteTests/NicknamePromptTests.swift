import XCTest
@testable import BibleQuizNote

/// 닉네임 확정 창 — 서버 lib/auth/nickname-lock.ts 의 문장·규칙과 409 NICKNAME_REQUIRED 재전송(2026-12-01)
@MainActor
final class NicknamePromptTests: XCTestCase {
    private func freshDefaults() -> UserDefaults {
        let name = "nickname-prompt-test-\(UUID().uuidString)"
        let d = UserDefaults(suiteName: name)!
        d.removePersistentDomain(forName: name)
        return d
    }

    private func user(locked: Bool? = false, code: String? = "AB12CD34", name: String? = "기쁜 다윗", lockAt: String? = "2026-12-08T03:00:00.000Z") -> MeResponse.User {
        MeResponse.User(nickname: name, nicknameLocked: locked, nicknameAutoLockAt: lockAt, userCode: code)
    }

    private func required409() -> ApiResult {
        .http(status: 409, error: ApiError(error: NicknamePromptCopy.requiredMessage, code: "NICKNAME_REQUIRED"))
    }

    private func okLocked(_ name: String) -> ApiResult {
        .ok(status: 200, data: Data(#"{"nickname":"\#(name)","nicknameLocked":true}"#.utf8))
    }

    // MARK: 문장 — 서버와 같은 글자

    func testCopyMatchesServer() {
        XCTAssertEqual(NicknamePromptCopy.title, "닉네임을 정해 주세요")
        XCTAssertEqual(NicknamePromptCopy.keep, "이 이름 그대로 쓰기")
        XCTAssertEqual(NicknamePromptCopy.set, "내가 정한 닉네임 쓰기")
        XCTAssertEqual(NicknamePromptCopy.later, "나중에")
        XCTAssertEqual(NicknamePromptCopy.requiredMessage, "글을 남기기 전에 닉네임을 먼저 정해 주세요. 한 번 정하면 바꿀 수 없어요.")
    }

    func testBodyWithKoreanDate() {
        let base = "지금 이름은 「기쁜 다윗」예요. 나눔과 모임 글에 이 이름이 남고, 한 번 정하면 바꿀 수 없어요."
        XCTAssertEqual(NicknamePromptCopy.body(current: "기쁜 다윗", autoLockAt: nil), base)
        let d = NicknamePromptCopy.parseDate("2026-12-08T03:00:00.000Z")
        XCTAssertEqual(NicknamePromptCopy.body(current: "기쁜 다윗", autoLockAt: d), base + " 12월 8일까지 정하지 않으면 지금 이름으로 정해져요.")
        // UTC 로는 7일 밤이지만 한국은 8일 새벽 — 한국 날짜로 적는다
        let edge = NicknamePromptCopy.parseDate("2026-12-07T15:30:00Z")
        XCTAssertNotNil(edge)
        XCTAssertTrue(NicknamePromptCopy.body(current: "기쁜 다윗", autoLockAt: edge).hasSuffix(" 12월 8일까지 정하지 않으면 지금 이름으로 정해져요."))
        XCTAssertNil(NicknamePromptCopy.parseDate(nil))
        XCTAssertNil(NicknamePromptCopy.parseDate("내일"))
    }

    func testMeDecodesAutoLockAt() throws {
        let json = #"{"user":{"nickname":"기쁜 다윗","nicknameLocked":false,"nicknameAutoLockAt":"2026-12-08T03:00:00.000Z","userCode":"AB12CD34"}}"#
        let me = try JSONDecoder().decode(MeResponse.self, from: Data(json.utf8))
        XCTAssertEqual(me.user?.nicknameAutoLockAt, "2026-12-08T03:00:00.000Z")
        let locked = try JSONDecoder().decode(MeResponse.self, from: Data(#"{"user":{"nicknameLocked":true,"nicknameAutoLockAt":null}}"#.utf8))
        XCTAssertNil(locked.user?.nicknameAutoLockAt)
    }

    /// 탈퇴 직전 Apple 확인 창은 서버가 appleRevoke 를 true 로 줄 때만(심사 5.1.1(v), 2026-12-10). 옛 서버는 칸이 없다
    func testMeDecodesAppleRevoke() throws {
        let on = try JSONDecoder().decode(MeResponse.self, from: Data(#"{"user":{"nickname":"a","appleRevoke":true,"providers":{"apple":true}}}"#.utf8))
        XCTAssertEqual(on.user?.appleRevoke, true)
        let old = try JSONDecoder().decode(MeResponse.self, from: Data(#"{"user":{"nickname":"a"}}"#.utf8))
        XCTAssertNil(old.user?.appleRevoke)
    }

    // MARK: 처음 한 번

    func testShouldOfferOnlyOnceForUnlockedMember() {
        let none: (String) -> Bool = { _ in false }
        XCTAssertTrue(NicknamePromptRules.shouldOffer(user(), seen: none, suppressed: false))
        XCTAssertFalse(NicknamePromptRules.shouldOffer(nil, seen: none, suppressed: false), "손님")
        XCTAssertFalse(NicknamePromptRules.shouldOffer(user(locked: true), seen: none, suppressed: false), "이미 정했다")
        XCTAssertFalse(NicknamePromptRules.shouldOffer(user(locked: nil), seen: none, suppressed: false), "모르는 상태")
        XCTAssertFalse(NicknamePromptRules.shouldOffer(user(code: nil), seen: none, suppressed: false))
        XCTAssertFalse(NicknamePromptRules.shouldOffer(user(), seen: { $0 == "AB12CD34" }, suppressed: false), "이 계정엔 이미 띄웠다")
        XCTAssertTrue(NicknamePromptRules.shouldOffer(user(code: "ZZ99ZZ99"), seen: { $0 == "AB12CD34" }, suppressed: false), "다른 계정은 따로")
        XCTAssertFalse(NicknamePromptRules.shouldOffer(user(), seen: none, suppressed: true))
    }

    func testSuppressedForScreenshotsAndTests() {
        XCTAssertTrue(NicknamePromptRules.suppressed(arguments: ["app", "-onboarded", "YES"], environment: [:]))
        XCTAssertTrue(NicknamePromptRules.suppressed(arguments: ["app", "-startTab", "quiz"], environment: [:]))
        XCTAssertTrue(NicknamePromptRules.suppressed(arguments: ["app"], environment: ["XCTestConfigurationFilePath": "/x"]))
        XCTAssertFalse(NicknamePromptRules.suppressed(arguments: ["app"], environment: [:]))
    }

    func testFirstOfferMarksSeenAndDoesNotRepeat() async {
        let defaults = freshDefaults()
        var presented = 0
        let m = NicknamePromptModel(post: { _, _ in .network(message: "x") }, user: { self.user() }, refresh: {}, defaults: defaults)
        m.present = { model in presented += 1; model.later() }
        m.dismiss = {}
        m.offerFirstIfNeeded(suppressed: false)
        for _ in 0..<200 where presented == 0 { await Task.yield() }
        XCTAssertEqual(presented, 1)
        XCTAssertTrue(defaults.bool(forKey: NicknamePromptRules.seenKey("AB12CD34")))
        m.offerFirstIfNeeded(suppressed: false)
        for _ in 0..<50 { await Task.yield() }
        XCTAssertEqual(presented, 1, "같은 기기·같은 계정에 두 번 띄우지 않는다")
    }

    // MARK: 요청 모양

    func testKeepAndSetBodies() async {
        XCTAssertEqual(NicknamePromptRules.keepBody() as NSDictionary, ["keep": true] as NSDictionary)
        XCTAssertEqual(NicknamePromptRules.setBody("  새벽   이슬 ") as NSDictionary, ["nickname": "새벽 이슬"] as NSDictionary)

        var sent: [(String, NSDictionary)] = []
        let m = NicknamePromptModel(post: { p, b in sent.append((p, b as NSDictionary)); return self.okLocked("기쁜 다윗") },
                                    user: { self.user() }, refresh: {}, defaults: freshDefaults())
        m.present = { model in Task { await model.keep() } }
        m.dismiss = {}
        let ok = await m.ask(.first)
        XCTAssertTrue(ok)
        XCTAssertEqual(sent.count, 1)
        XCTAssertEqual(sent.first?.0, "/api/auth/nickname")
        XCTAssertEqual(sent.first?.1, ["keep": true] as NSDictionary)
        XCTAssertFalse(m.isPresented)
    }

    /// §11-3(2026-12-12) — 첫 닉네임 창에서 확정하면 그 자리에서 공용 계정(AuthModel.shared)을 다시 읽는다.
    /// 홈 계정 단추(HomeView accountRow)·설정 탭(SettingsView)·계정 화면이 모두 같은 AuthModel.shared.user 를 보므로 곧바로 바뀐다
    func testFirstPromptConfirmRefreshesSharedAccount() async {
        var refreshed = 0
        let m = NicknamePromptModel(post: { _, _ in self.okLocked("기쁜 다윗") },
                                    user: { self.user() }, refresh: { refreshed += 1 }, defaults: freshDefaults())
        m.present = { model in Task { await model.keep() } }
        m.dismiss = {}
        let ok = await m.ask(.first)
        XCTAssertTrue(ok)
        XCTAssertEqual(refreshed, 1, "확정 직후 계정을 다시 읽는다 — 다른 화면에 다녀오지 않아도 닉네임이 바뀐다")

        var refreshedSet = 0
        let s = NicknamePromptModel(post: { _, _ in self.okLocked("새벽 이슬") },
                                    user: { self.user() }, refresh: { refreshedSet += 1 }, defaults: freshDefaults())
        s.present = { model in Task { await model.set("새벽 이슬") } }
        s.dismiss = {}
        _ = await s.ask(.first)
        XCTAssertEqual(refreshedSet, 1)
    }

    func testConfirmedNeedsLockAndEcho() {
        XCTAssertTrue(NicknamePromptRules.confirmed(Data(#"{"nickname":"기쁜 다윗","nicknameLocked":true}"#.utf8), sent: nil))
        XCTAssertTrue(NicknamePromptRules.confirmed(Data(#"{"nickname":"새벽 이슬","nicknameLocked":true}"#.utf8), sent: "새벽 이슬"))
        XCTAssertFalse(NicknamePromptRules.confirmed(Data(#"{"nickname":"다른","nicknameLocked":true}"#.utf8), sent: "새벽 이슬"))
        XCTAssertFalse(NicknamePromptRules.confirmed(Data(#"{"nickname":"기쁜 다윗","nicknameLocked":false}"#.utf8), sent: nil))
    }

    // MARK: 409 해석·재전송

    func testRequiredParsing() {
        XCTAssertTrue(NicknameGate.isRequired(required409()))
        XCTAssertFalse(NicknameGate.isRequired(.http(status: 409, error: ApiError(error: "이미 누군가", code: "TAKEN"))))
        XCTAssertFalse(NicknameGate.isRequired(.http(status: 403, error: ApiError(error: nil, code: "NICKNAME_REQUIRED"))))
        XCTAssertFalse(NicknameGate.isRequired(.ok(status: 200, data: Data())))
        XCTAssertFalse(NicknameGate.isRequired(.network(message: "x")))
        let raw = GardenRaw(status: 409, data: Data(#"{"error":"글을 남기기 전에","code":"NICKNAME_REQUIRED"}"#.utf8))
        XCTAssertTrue(NicknameGate.isRequired(raw))
        XCTAssertFalse(NicknameGate.isRequired(GardenRaw(status: 201, data: Data("{}".utf8))))
        XCTAssertFalse(NicknameGate.isRequired(nil as GardenRaw?))
    }

    func testResendsSameRequestAfterSet() async {
        var calls = 0
        var refreshed = 0
        var posted: NSDictionary?
        let m = NicknamePromptModel(post: { _, b in posted = b as NSDictionary; return self.okLocked("새벽 이슬") },
                                    user: { self.user() }, refresh: { refreshed += 1 }, defaults: freshDefaults())
        m.present = { model in Task { await model.set(" 새벽  이슬") } }
        m.dismiss = {}
        let r = await NicknameGate.send(prompt: m) { () async -> ApiResult in
            calls += 1
            return calls == 1 ? self.required409() : .ok(status: 201, data: Data(#"{"id":"c1"}"#.utf8))
        }
        XCTAssertEqual(calls, 2, "정한 뒤 같은 글을 한 번 더 보낸다")
        if case .ok(let s, _) = r { XCTAssertEqual(s, 201) } else { XCTFail("재전송 결과가 아니다") }
        XCTAssertEqual(posted, ["nickname": "새벽 이슬"] as NSDictionary)
        XCTAssertGreaterThanOrEqual(refreshed, 2, "409 를 받으면 계정을 새로 읽고, 정한 뒤에도 읽는다")
    }

    func testLaterKeepsFirstResultAndDoesNotResend() async {
        var calls = 0
        var posts = 0
        let m = NicknamePromptModel(post: { _, _ in posts += 1; return .network(message: "x") },
                                    user: { self.user() }, refresh: {}, defaults: freshDefaults())
        m.present = { model in model.later() }
        m.dismiss = {}
        let r = await NicknameGate.send(prompt: m) { () async -> ApiResult in calls += 1; return self.required409() }
        XCTAssertEqual(calls, 1)
        XCTAssertEqual(posts, 0)
        XCTAssertTrue(NicknameGate.isRequired(r), "「나중에」면 서버 안내 문장을 그대로 보인다(글은 입력칸에 남는다)")
        XCTAssertEqual(CommonApi.message(r, "x"), NicknamePromptCopy.requiredMessage)
    }

    func testOtherFailuresAreNotIntercepted() async {
        var presented = 0
        let m = NicknamePromptModel(post: { _, _ in .network(message: "x") }, user: { self.user() }, refresh: {}, defaults: freshDefaults())
        m.present = { _ in presented += 1 }
        let r = await NicknameGate.send(prompt: m) { () async -> ApiResult in .http(status: 403, error: ApiError(error: "구독", code: "PREMIUM_REQUIRED")) }
        XCTAssertEqual(presented, 0)
        if case .http(403, _) = r {} else { XCTFail() }
    }

    func testAlreadyLockedElsewhereResends() async {
        var calls = 0
        let m = NicknamePromptModel(post: { _, _ in .http(status: 409, error: ApiError(error: "닉네임은 한 번 정하면 바꿀 수 없어요", code: "LOCKED")) },
                                    user: { self.user() }, refresh: {}, defaults: freshDefaults())
        m.present = { model in Task { await model.keep() } }
        m.dismiss = {}
        _ = await NicknameGate.send(prompt: m) { () async -> ApiResult in calls += 1; return calls == 1 ? self.required409() : .ok(status: 201, data: Data()) }
        XCTAssertEqual(calls, 2, "다른 기기·7일 자동 확정으로 이미 정해졌으면 글을 다시 보낸다")
    }
}
