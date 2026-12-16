import XCTest
@testable import BibleQuizNote

/// G3 동등 적용(2026-12-09) — 계정·구독·닉네임·설정·지원·묵상·통계·도움말 문장과 판단, R3 리뷰(P1·P2) 고침을 잠근다.
/// 문장은 안드로이드 원본(nativeui/Account.kt·NicknameLock·SettingsScreen.kt·Journal.kt·StatsScreen.kt) 글자 그대로다.
final class ParityG3Tests: XCTestCase {
    private func data(_ s: String) -> Data { Data(s.utf8) }

    // MARK: GET /api/subscription 해석 — 안드로이드 AccountViewModel.subscription 검증 규칙

    func testSubscriptionParseRules() throws {
        XCTAssertNil(AccountSubscriptionReply.parse(data(#"{"subscription":null,"loggedIn":false}"#)), "손님은 받지 않는다")
        XCTAssertNil(AccountSubscriptionReply.parse(data(#"{"loggedIn":true}"#)), "subscription 칸이 없으면 받지 않는다")
        XCTAssertNil(AccountSubscriptionReply.parse(data("<html>")), "JSON 이 아니면 nil")
        let none = try XCTUnwrap(AccountSubscriptionReply.parse(data(#"{"subscription":null,"loggedIn":true,"lastOriginCode":"invite"}"#)))
        XCTAssertNil(none.subscription)
        XCTAssertEqual(none.lastOriginCode, "invite")
        XCTAssertNil(AccountSubscriptionReply.parse(data(#"{"loggedIn":true,"subscription":{"label":"","status":"active","currentPeriodEnd":"2026-12-27T00:00:00Z"}}"#)), "이름이 비면 nil")
        XCTAssertNil(AccountSubscriptionReply.parse(data(#"{"loggedIn":true,"subscription":{"label":"베이직 월간","status":"active","currentPeriodEnd":"어제"}}"#)), "끝날을 못 읽으면 nil")
        let sub = try XCTUnwrap(AccountSubscriptionReply.parse(data(#"{"loggedIn":true,"subscription":{"label":"베이직 월간","status":"active","currentPeriodEnd":"2026-12-27T00:00:00.000Z","autoRenew":true,"source":"billing","upcomingPaid":{"startsAt":"2026-12-27T00:00:00Z","endsAt":"2027-01-27T00:00:00Z","label":"베이직 월간"}},"lapsedRetry":{"lapsed":true,"label":"x","currentPeriodEnd":"2026-12-01T00:00:00Z","notice":{"body":"b"}}}"#)))
        XCTAssertEqual(sub.subscription?.label, "베이직 월간")
        XCTAssertNotNil(sub.subscription?.upcomingPaid)
        XCTAssertNil(sub.lapsedRetry, "구독이 있으면 재시도 정보는 버린다")
        let lapsed = try XCTUnwrap(AccountSubscriptionReply.parse(data(#"{"loggedIn":true,"subscription":null,"lapsedRetry":{"lapsed":true,"label":"베이직 월간","currentPeriodEnd":"2026-12-01T00:00:00Z","nextChargeAt":"2026-12-03T00:00:00Z","notice":{"body":"결제가 안 됐어요"}}}"#)))
        XCTAssertNotNil(lapsed.lapsedRetry)
        let unusable = try XCTUnwrap(AccountSubscriptionReply.parse(data(#"{"loggedIn":true,"subscription":null,"lapsedRetry":{"lapsed":true,"label":"베이직 월간","currentPeriodEnd":"2026-12-01T00:00:00Z","notice":{"body":" "}}}"#)))
        XCTAssertNil(unusable.lapsedRetry, "안내 본문이 비면 그리지 않는다")
    }

    // MARK: 구독 칸 문장 — 안드로이드 SubscriptionSection

    private func info(_ f: (inout AccountSubscriptionReply.Info) -> Void) -> AccountSubscriptionReply.Info {
        var s = AccountSubscriptionReply.Info(label: "베이직 월간", status: "active", autoRenew: false, currentPeriodEnd: "2026-12-27T03:00:00Z", daysLeft: 18)
        f(&s)
        return s
    }

    func testSubscriptionHeadlines() {
        XCTAssertEqual(AccountSubscriptionCopy.headline(info { $0.autoRenew = true; $0.source = "billing" }), "자동결제 켜짐 · 2026년 12월 27일에 같은 금액으로 결제 예정")
        XCTAssertEqual(AccountSubscriptionCopy.headline(info { $0.autoRenew = true; $0.status = "past_due"; $0.nextChargeAt = "2026-12-29T00:00:00Z" }),
                       "자동결제 켜짐 · 결제가 실패해 2026년 12월 29일에 다시 시도해요")
        XCTAssertEqual(AccountSubscriptionCopy.headline(info { $0.source = "play" }), "Google Play 정기 결제 · 2026년 12월 27일에 Google Play 가 갱신해요")
        XCTAssertEqual(AccountSubscriptionCopy.headline(info { $0.source = "play"; $0.status = "canceled" }), "Google Play 정기 결제 해지됨 · 2026년 12월 27일까지 이용")
        XCTAssertEqual(AccountSubscriptionCopy.headline(info { $0.source = "apple" }), "App Store 정기 결제 · 2026년 12월 27일에 App Store 가 갱신해요")
        XCTAssertEqual(AccountSubscriptionCopy.headline(info { $0.source = "apple"; $0.status = "canceled" }), "App Store 정기 결제 해지됨 · 2026년 12월 27일까지 이용")
        XCTAssertEqual(AccountSubscriptionCopy.headline(info { $0.source = "billing" }), "자동결제 꺼짐 · 2026년 12월 27일까지 이용")
        XCTAssertEqual(AccountSubscriptionCopy.headline(info { $0.source = "gift_pass" }), "자동결제 없음 · 2026년 12월 27일까지 이용")
        XCTAssertEqual(AccountSubscriptionCopy.ownLine(info { $0.source = "gift_pass" }),
                       "코드로 받은 기간이라 자동으로 갱신되지 않아요 · 구독은 내 계정에만 적용돼요. 모임 조원에게는 따로 적용되지 않아요.")
        XCTAssertEqual(AccountSubscriptionCopy.ownLine(info { $0.source = nil }), "구독은 내 계정에만 적용돼요. 모임 조원에게는 따로 적용되지 않아요.")
    }

    func testSubscriptionWarnings() {
        XCTAssertEqual(AccountSubscriptionCopy.pastDue(info { $0.status = "past_due"; $0.nextChargeAt = "2026-12-29T00:00:00Z"; $0.paymentMethodSummary = "카카오페이" }),
                       "자동 결제가 실패했어요 · 2026년 12월 29일에 다시 시도해요. 카카오페이 잔액과 연결된 카드를 확인해 주세요.")
        XCTAssertEqual(AccountSubscriptionCopy.pastDue(info { $0.status = "past_due" }), "자동 결제가 실패했어요. 카드 상태(잔액·유효기간)를 확인해 주세요.")
        XCTAssertNil(AccountSubscriptionCopy.pastDue(info { _ in }))
        XCTAssertEqual(AccountSubscriptionCopy.ending(info { $0.daysLeft = 3 }), "구독이 3일 뒤 2026년 12월 27일에 끝나요. 그 뒤에는 해설과 나눔 쓰기가 멈춰요.")
        XCTAssertEqual(AccountSubscriptionCopy.ending(info { $0.daysLeft = 0 }), "구독이 오늘 오후 12:00에 끝나요. 그 뒤에는 해설과 나눔 쓰기가 멈춰요.")
        XCTAssertEqual(AccountSubscriptionCopy.ending(info { $0.daysLeft = -1 }), "구독이 2026년 12월 27일에 끝났어요. 해설과 나눔 쓰기가 멈춰 있어요.")
        XCTAssertNil(AccountSubscriptionCopy.ending(info { $0.daysLeft = 3; $0.autoRenew = true }), "자동결제는 남은 날을 세지 않는다")
        XCTAssertNil(AccountSubscriptionCopy.ending(info { $0.daysLeft = 3; $0.source = "apple" }), "App Store 갱신 중도 세지 않는다")
        let complimentary = info { $0.daysLeft = 3; $0.originCode = "open_event"; $0.notice = .init(kind: "ending", title: "체험이 곧 끝나요", body: "b", daysLeft: 3) }
        XCTAssertNil(AccountSubscriptionCopy.ending(complimentary), "무상 구분은 서버 문장이 대신한다")
        XCTAssertEqual(AccountSubscriptionCopy.serverNotice(complimentary)?.title, "체험이 곧 끝나요")
        XCTAssertNil(AccountSubscriptionCopy.serverNotice(info { $0.daysLeft = 3; $0.notice = .init(kind: "ending", title: "곧 끝나요", body: nil, daysLeft: 3) }),
                     "앱의 만료 안내가 서면 서버 예고는 겹쳐 그리지 않는다")
        XCTAssertEqual(AccountSubscriptionCopy.renewal(info { $0.autoRenew = true; $0.daysLeft = 2 }), "2일 뒤에 갱신돼요. 카드가 바뀌었다면 미리 확인해 주세요.")
        XCTAssertEqual(AccountSubscriptionCopy.renewal(info { $0.autoRenew = true; $0.daysLeft = 0; $0.paymentMethodSummary = "카카오페이" }), "오늘 갱신돼요. 카카오페이가 바뀌었다면 미리 확인해 주세요.")
        XCTAssertNil(AccountSubscriptionCopy.renewal(info { $0.autoRenew = true; $0.daysLeft = 9 }))
    }

    func testSubscriptionRowsAndToggle() {
        let on = info { $0.autoRenew = true; $0.source = "billing"; $0.nextChargeAt = "2026-12-28T00:00:00Z"; $0.paymentMethodSummary = "신한카드 1234" }
        XCTAssertEqual(AccountSubscriptionCopy.rows(on).map { "\($0.0)=\($0.1)" },
                       ["플랜=베이직 월간", "자동 결제=켜짐", "다음 결제일=2026년 12월 28일", "결제수단=신한카드 1234"])
        let off = info { $0.source = "billing"; $0.hasPaymentMethod = true }
        XCTAssertEqual(AccountSubscriptionCopy.rows(off).map { "\($0.0)=\($0.1)" },
                       ["플랜=베이직 월간", "자동 결제=꺼짐", "이용 만료일=2026년 12월 27일", "등록된 결제수단=등록된 결제수단이 있어요 (자동 결제는 꺼져 있어요)"])
        XCTAssertEqual(AccountSubscriptionCopy.toggleLine(on), "자동 결제 켜짐 · 신한카드 1234")
        XCTAssertEqual(AccountSubscriptionCopy.toggleLine(off), "자동 결제 꺼짐 · 2026년 12월 27일까지 혜택 그대로")
        XCTAssertEqual(AccountSubscriptionCopy.toggleLine(info { $0.source = "one_time" }), "이 이용권은 자동으로 갱신되지 않아요. 2026년 12월 27일까지 쓰실 수 있어요.")
        XCTAssertEqual(AccountSubscriptionCopy.toggleLine(info { $0.source = "apple" }), AccountSubscriptionCopy.appleManage)
        // Google Play 기간 끝 바꾸기 예약(2026-12-16) — 서버 문장을 덧붙인다
        let playLine = AccountSubscriptionCopy.toggleLine(info { $0.source = "play"; $0.status = "active" })
        let deferred = AccountSubscriptionCopy.toggleLine(info { $0.source = "play"; $0.status = "active"; $0.deferredChange = .init(plan: "basic_monthly", label: "월간", startsAt: "2027-01-10T00:00:00Z", message: "1월 10일부터 월간으로 바뀌어요.") })
        XCTAssertEqual(deferred, playLine + " 1월 10일부터 월간으로 바뀌어요.")
        XCTAssertTrue(AccountSubscriptionCopy.canStop(on))
        XCTAssertFalse(AccountSubscriptionCopy.canStop(off))
        XCTAssertFalse(AccountSubscriptionCopy.canStop(info { $0.source = "apple"; $0.autoRenew = true }), "App Store 구독은 App Store 에서")
    }

    func testSubscriptionEmptyAndMemberLines() {
        XCTAssertEqual(AccountSubscriptionCopy.trialOver("invite")?.body, "초대권으로 열어 두었던 기능이 잠겼어요. 심은 말씀과 기록은 그대로 남아요.")
        XCTAssertNil(AccountSubscriptionCopy.trialOver("paid"))
        XCTAssertEqual(AccountSubscriptionCopy.emptyLine(loaded: true, failed: false), "지금은 구독 중이 아니에요.")
        XCTAssertEqual(AccountSubscriptionCopy.emptyLine(loaded: false, failed: true), "구독 정보를 확인하지 못했어요.")
        XCTAssertEqual(AccountSubscriptionCopy.emptyLine(loaded: false, failed: false), "구독 정보를 불러오는 중…")
        let lapsed = AccountSubscriptionReply.Lapsed(label: "베이직 월간", currentPeriodEnd: "2026-12-01T00:00:00Z", nextChargeAt: "2026-12-03T00:00:00Z")
        XCTAssertEqual(AccountSubscriptionCopy.lapsedStopAsk(lapsed), "자동 결제를 끌까요? 2026년 12월 3일의 재시도를 하지 않아요. 구독 기능은 2026년 12월 1일부터 이미 잠겨 있어요.")
        XCTAssertEqual(AccountSubscriptionCopy.planLabel(userPlan: nil, reply: nil), nil)
        XCTAssertEqual(AccountSubscriptionCopy.planLabel(userPlan: "basic", reply: nil), "구독 상품")
        XCTAssertEqual(AccountSubscriptionCopy.memberLine(userCode: "ABC123", planLabel: "베이직 월간"), "내 코드 ABC123  ·  베이직 월간 구독 중 🌿")
        XCTAssertEqual(AccountSubscriptionCopy.memberLine(userCode: "ABC123", planLabel: nil), "내 코드 ABC123  ·  무료 이용 중")
        XCTAssertEqual(AccountSubscriptionCopy.planLine("베이직 월간"), "베이직 월간 이용 중")
        XCTAssertEqual(AccountSubscriptionCopy.planLine(nil), "무료로 이용 중이에요")
        XCTAssertFalse(AccountSubscriptionCopy.offerSubscribe(nil), "구독 정보를 못 읽으면 구독하기를 세우지 않는다")
        XCTAssertTrue(AccountSubscriptionCopy.offerSubscribe(AccountSubscriptionReply(subscription: nil, loggedIn: true)))
        XCTAssertTrue(AccountSubscriptionCopy.mustWait(info { $0.source = "gift_pass" }))
        XCTAssertFalse(AccountSubscriptionCopy.mustWait(info { $0.source = "apple" }))
    }

    // MARK: 계정 칸 이름·닉네임 확인 창

    func testAccountAndNicknameCopy() {
        XCTAssertEqual(AccountScreenCopy.billingTitle, "결제와 문의")
        XCTAssertEqual(AccountScreenCopy.support, "고객지원 · 복구 · 삭제 요청")
        XCTAssertEqual(AccountScreenCopy.leaveTitle, "로그아웃·탈퇴")
        XCTAssertEqual(AccountScreenCopy.leaveHint, "탈퇴하면 어떻게 되는지 함께 적어 뒀어요")
        XCTAssertEqual(WithdrawCopy.entry, "계정 탈퇴")
        XCTAssertEqual(NicknamePromptRules.confirmTitle(.keep("은혜")), "닉네임을 '은혜' 그대로 쓸까요?")
        XCTAssertEqual(NicknamePromptRules.confirmTitle(.set("소망")), "닉네임을 '소망' 로 정할까요?")
        XCTAssertEqual(NicknamePromptRules.confirmButton(.keep("은혜")), "이 이름 그대로 쓰기")
        XCTAssertEqual(NicknamePromptRules.confirmButton(.set("소망")), "내가 정한 닉네임 쓰기")
        XCTAssertEqual(NicknamePromptCopy.confirmNote, "한 번 정하면 다시는 바꿀 수 없어요.")
        XCTAssertEqual(NicknamePromptCopy.retry, "다시 고를게요")
        XCTAssertEqual(NicknamePromptCopy.fieldLabel, "새 닉네임")
    }

    // MARK: 설정·묵상·통계·도움말 문장

    func testScreenCopy() {
        XCTAssertEqual(SettingsCopy.intro, "이 기기의 화면·소리와, 계정에 저장되는 알림을 정해요. 제보와 약관도 여기 있어요.")
        XCTAssertEqual(SettingsCopy.notifyRow, "알림과 오늘의 퀴즈")
        XCTAssertEqual(SettingsCopy.accountScope, "계정에 저장돼요. 다른 기기로 로그인해도 그대로예요.")
        XCTAssertEqual(SettingsCopy.backToSettings, "설정으로 돌아가기")
        XCTAssertEqual(JournalText.notePosted, "그 구절 나눔에 올렸어요.")
        XCTAssertEqual(JournalText.noteVerseMissing, "연결된 구절을 찾지 못했어요. 잠시 후 다시 시도해 주세요.")
        XCTAssertEqual(JournalText.noteFailed, "나눔에 올리지 못했어요. 복사본은 그대로 있어요.")
        XCTAssertEqual(StatsCopy.backToQuiz, "← 퀴즈로")
        let help = HelpReply(consumptionOnly: false, sections: [
            HelpSection(id: "premium", icon: nil, title: "구독", summary: "  구독하면 해설을 봐요  ", points: nil),
        ], business: [])
        XCTAssertEqual(HelpText.premiumPath(help), "구독하면 해설을 봐요")
        XCTAssertNil(HelpText.premiumPath(HelpReply(consumptionOnly: false, sections: [], business: [])))
    }

    // MARK: R3 P1-1 — 서버가 거래를 판정한 답일 때만 finish

    func testStoreFinishesOnlyOnServerVerdict() {
        XCTAssertFalse(StoreVerified.from(.http(status: 404, error: ApiError(error: "not found"))).finishes, "결제 스위치 꺼짐(404)은 남긴다")
        XCTAssertEqual(StoreVerified.from(.http(status: 404, error: ApiError(error: "not found"))).message, StoreCopy.payClosed, "404 의 영어 본문을 보이지 않는다")
        XCTAssertFalse(StoreVerified.from(.http(status: 401, error: ApiError(error: "로그인한 뒤에 구독할 수 있어요.", code: "LOGIN_REQUIRED"))).finishes)
        XCTAssertFalse(StoreVerified.from(.ok(status: 200, data: data("<html>wifi</html>"))).finishes, "캡티브 포털 HTML 은 판정이 아니다")
        XCTAssertFalse(StoreVerified.from(.ok(status: 200, data: data(#"{"ok":false}"#))).finishes)
        XCTAssertFalse(StoreVerified.from(.http(status: 400, error: nil)).finishes, "code 없는 4xx 는 남긴다")
        XCTAssertFalse(StoreVerified.from(.http(status: 400, error: ApiError(error: "잘못된 요청", code: "BAD_REQUEST"))).finishes)
        XCTAssertFalse(StoreVerified.from(.http(status: 409, error: ApiError(error: "구독을 확인하지 못했어요.", code: "SUBSCRIPTION_MISMATCH"))).finishes)
        for code in ["BAD_SIGNATURE", "BUNDLE_MISMATCH", "ENVIRONMENT_MISMATCH", "UNKNOWN_PRODUCT", "NOT_SUBSCRIPTION", "FAMILY_SHARED", "ACCOUNT_MISMATCH", "TRANSACTION_OWNED_BY_OTHER"] {
            let v = StoreVerified.from(.http(status: 403, error: ApiError(error: "거절", code: code)))
            XCTAssertEqual(v, .refused("거절"), code)
            XCTAssertTrue(v.finishes, code)
        }
        XCTAssertTrue(StoreVerified.from(.ok(status: 200, data: data(#"{"ok":true,"active":false}"#))).finishes, "확인된 옛 거래는 끝낸다")
    }

    // MARK: R3 P2-3 — 만료된 옛 거래만 있으면 「결제할 수 없어요」가 아니다

    func testInactiveMessageIsNotPayClosed() {
        XCTAssertNotEqual(StoreVerified.inactive.message, StoreCopy.payClosed)
        XCTAssertEqual(StoreVerified.inactive.message, StoreCopy.inactive)
    }

    // MARK: R3 P2-1 — Keychain 을 늦게 읽었을 때 기록이 이긴다

    func testLateRestoreRecordWins() {
        let rec = VaultCookie(name: "bq_session", value: "old", domain: "play.biblequiznote.com", path: "/", expires: 2_000, secure: true, httpOnly: true, sameSite: nil)
        let fresh = SeenCookie(name: "bq_session", value: "new", domain: "play.biblequiznote.com", path: "/", expires: nil, secure: true, httpOnly: true, sameSite: nil)
        let other = SeenCookie(name: "bq_other", value: "x", domain: "play.biblequiznote.com", path: "/", expires: nil, secure: true, httpOnly: true, sameSite: nil)
        let plan = CookieVaultRules.lateRestore(stored: [rec], current: [fresh, other], now: 1_000)
        XCTAssertEqual(plan.restore, [rec])
        XCTAssertTrue(plan.replaced, "그 사이 생긴 세션을 바꿨다고 알린다")
        XCTAssertFalse(CookieVaultRules.lateRestore(stored: [rec], current: [], now: 1_000).replaced)
        XCTAssertTrue(CookieVaultRules.lateRestore(stored: [rec], current: [fresh], now: 3_000).restore.isEmpty, "만료된 기록은 되살리지 않는다")
    }

    // MARK: R3 P2-4 — Apple nonce 는 9분 안의 것만

    func testAppleNonceFreshness() {
        let t0 = Date(timeIntervalSince1970: 1_000_000)
        XCTAssertFalse(AuthModel.appleNonceUsable(nil, fetchedAt: t0, now: t0))
        XCTAssertFalse(AuthModel.appleNonceUsable("n", fetchedAt: nil, now: t0))
        XCTAssertTrue(AuthModel.appleNonceUsable("n", fetchedAt: t0, now: t0.addingTimeInterval(8 * 60)))
        XCTAssertFalse(AuthModel.appleNonceUsable("n", fetchedAt: t0, now: t0.addingTimeInterval(9 * 60)))
    }

    // MARK: R3 P2-5 — 앞 요청의 시간 초과가 뒤 요청을 끝내지 않는다

    func testPushWaitersExpireOnlyTheirOwn() {
        var w = PushTokenWaiters()
        var first: [String?] = []
        var second: [String?] = []
        let a = w.add { first.append($0) }
        _ = w.add { second.append($0) }
        w.expire(a)
        XCTAssertEqual(first, [nil])
        XCTAssertTrue(second.isEmpty, "뒤 요청은 아직 기다린다")
        w.resolveAll("abcd")
        XCTAssertEqual(second, ["abcd"])
        w.expire(a)
        XCTAssertEqual(first, [nil], "끝난 것은 다시 부르지 않는다")
        XCTAssertTrue(w.isEmpty)
    }

    // MARK: R3 P2-6 — 로그아웃·탈퇴 성공이면 다시 읽기 전에 사람을 비운다

    func testSignedOutClearsUser() throws {
        let me = try XCTUnwrap(ApiClient.decode(MeResponse.self, data(#"{"user":{"nickname":"은혜","userCode":"ABC"},"providers":{"kakao":true},"deletion":["d"]}"#)))
        let out = try XCTUnwrap(AuthModel.signedOut(me))
        XCTAssertNil(out.user)
        XCTAssertNil(out.deletion)
        XCTAssertEqual(out.providers, me.providers, "로그인 수단 표시는 남긴다")
        XCTAssertNil(AuthModel.signedOut(nil))
    }

    // MARK: G2 넘김 ① — 모든 요청에 고른 모임(x-bq-group)

    func testEveryRequestCarriesSelectedGroup() {
        let api = ApiClient(origin: URL(string: "https://g3-stub.invalid")!, session: URLSession(configuration: .ephemeral), warmPath: nil)
        api.selectedGroup = { "GRP12345abc" }
        XCTAssertEqual(api.request("/api/recitation", method: "POST").value(forHTTPHeaderField: "x-bq-group"), "GRP12345abc")
        XCTAssertEqual(api.request("/api/bible/1/1", method: "GET").value(forHTTPHeaderField: "x-bq-group"), "GRP12345abc", "안드로이드처럼 모든 요청")
        api.selectedGroup = { nil }
        XCTAssertNil(api.request("/api/recitation", method: "POST").value(forHTTPHeaderField: "x-bq-group"))
        api.selectedGroup = { "bad/../id" }
        XCTAssertNil(api.request("/api/recitation", method: "POST").value(forHTTPHeaderField: "x-bq-group"), "형식이 틀린 값은 싣지 않는다")
    }

    func testRecitationPostSendsGroupHeader() async {
        G3Stub.routes["POST /api/recitation"] = [(200, "{}")]
        let api = stubClient()
        api.selectedGroup = { "GRP12345abc" }
        _ = await api.postJSON("/api/recitation", ["verseId": 1])
        XCTAssertEqual(G3Stub.lastHeader("POST /api/recitation", "x-bq-group"), "GRP12345abc")
    }

    // MARK: G2 넘김 ② — 내 선물권(조회·전달만)

    func testMyGiftPassText() throws {
        let parsed = try XCTUnwrap(MyGiftText.parse(data(#"{"loggedIn":true,"giftPage":{"page":0,"pageCount":2,"total":7},"giftCounts":{"total":7,"redeemed":2,"available":5,"expired":0,"revoked":0},"giftPasses":[{"code":"GIFT-AAAA","days":30,"status":"available","expiresAt":"2027-01-10T00:00:00Z","shareUrl":"https://biblequiznote.com/gift/GIFT-AAAA?ref=ABC"},{"code":"GIFT-BBBB","days":365,"redeemed":true,"redeemedAt":"2026-12-01T00:00:00Z","shareUrl":"https://biblequiznote.com/gift/GIFT-BBBB"}]}"#)))
        XCTAssertEqual(parsed.passes.count, 2)
        XCTAssertEqual(MyGiftText.summary(counts: parsed.counts, page: parsed.page), "전체 7장 · 등록 2 · 미등록 5 · 받는 분이 로그인해 등록하면 그 계정에 더해져요.")
        XCTAssertEqual(MyGiftText.detail(parsed.passes[0]), "30일 구독 · 2027년 1월 10일까지 등록")
        XCTAssertEqual(MyGiftText.detail(parsed.passes[1]), "365일 구독 · 2026년 12월 1일 등록됨")
        XCTAssertEqual(MyGiftText.statusLabel[MyGiftText.status(parsed.passes[1])], "등록됨")
        XCTAssertNotNil(MyGiftText.shareURL(parsed.passes[0]))
        XCTAssertNil(MyGiftText.shareURL(parsed.passes[1]), "이미 등록된 선물권은 전달 단추가 없다")
        XCTAssertNil(MyGiftText.shareURL(MyGiftPass(code: "X", days: 30, status: "available", shareUrl: "http://x")), "https 만")
        let empty = try XCTUnwrap(MyGiftText.parse(data(#"{"loggedIn":true,"giftPasses":[]}"#)))
        XCTAssertTrue(empty.passes.isEmpty)
        XCTAssertEqual(MyGiftText.empty, "아직 구매한 선물권이 없어요.")
        // iOS 는 한 장이라도 있을 때만 칸을 보인다(2026-12-10, App Store 3.1.1)
        XCTAssertFalse(MyGiftText.visible(nil))
        XCTAssertFalse(MyGiftText.visible([]))
        XCTAssertEqual(MyGiftText.shareTitle(days: 30), "말씀 더 깊이 30일 구독 선물")
    }

    // MARK: 망을 흉내 낸 시험 — R3 P1-2 세션 굽기 1회, 자동 결제 끄기, 제보 오류 걷기

    override func tearDown() {
        G3Stub.reset()
        URLProtocol.unregisterClass(G3Stub.self)
        super.tearDown()
    }

    private func stubClient(warm: String? = nil) -> ApiClient {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [G3Stub.self]
        // 이 호스트에는 쿠키가 없다 — 매번 굽기 대상이 된다
        return ApiClient(origin: URL(string: "https://g3-stub.invalid")!, session: URLSession(configuration: config), warmPath: warm)
    }

    func testConcurrentRequestsWarmSessionOnce() async {
        G3Stub.delay = 0.3
        G3Stub.routes["GET /offline"] = [(200, "<html></html>")]
        G3Stub.routes["GET /api/features"] = [(200, "{}")]
        let api = stubClient(warm: "/offline")
        await withTaskGroup(of: Void.self) { g in
            for _ in 0..<10 { g.addTask { _ = await api.get("/api/features") } }
        }
        XCTAssertEqual(G3Stub.count("GET /offline"), 1, "동시 10회에 굽기는 한 번")
        XCTAssertEqual(G3Stub.count("GET /api/features"), 10)
    }

    @MainActor
    func testAutoRenewOffRechecks() async {
        URLProtocol.registerClass(G3Stub.self) // CommonApi.deleteJSON 은 URLSession.shared 를 쓴다
        let on = #"{"loggedIn":true,"subscription":{"label":"베이직 월간","status":"active","currentPeriodEnd":"2026-12-27T00:00:00Z","autoRenew":true,"source":"billing"}}"#
        let off = #"{"loggedIn":true,"subscription":{"label":"베이직 월간","status":"active","currentPeriodEnd":"2026-12-27T00:00:00Z","autoRenew":false,"source":"billing"}}"#
        G3Stub.routes["GET /api/subscription"] = [(200, on), (200, off)]
        G3Stub.routes["GET /api/talents"] = [(500, "{}")]
        G3Stub.routes["GET /api/account/privacy"] = [(500, "{}")]
        G3Stub.routes["GET /api/report/unread"] = [(200, #"{"count":0}"#)]
        G3Stub.routes["DELETE /api/subscription"] = [(200, #"{"ok":true,"currentPeriodEnd":"2026-12-27T00:00:00Z"}"#)]
        let model = AccountExtrasModel(api: stubClient())
        await model.load(loggedIn: true)
        XCTAssertEqual(model.sub?.subscription?.autoRenew, true)
        await model.autoRenewOff()
        XCTAssertEqual(G3Stub.count("DELETE /api/subscription"), 1)
        XCTAssertEqual(model.sub?.subscription?.autoRenew, false)
        XCTAssertEqual(model.notice, AccountSubscriptionCopy.stopped)
        XCTAssertNil(model.busy)
    }

    @MainActor
    func testReportEditClearsError() async {
        G3Stub.routes["POST /api/report"] = [(400, #"{"error":"x"}"#)]
        let model = SupportReportModel(api: stubClient())
        model.message = "앱이 멈춰요 다섯 글자 넘게"
        await model.send()
        XCTAssertEqual(model.error, "제보를 접수하지 못했어요. 내용을 확인하고 다시 시도해 주세요.")
        model.message += "!"
        XCTAssertNil(model.error, "고치기 시작하면 오류 문장을 걷는다(안드로이드 ReportController)")
    }
}

/// 경로별로 정해 둔 답을 차례로 돌려주는 가짜 망. 마지막 답은 계속 쓴다.
final class G3Stub: URLProtocol {
    private static let lock = NSLock()
    static var routes: [String: [(Int, String)]] = [:]
    static var delay: TimeInterval = 0
    private static var hits: [String: Int] = [:]
    private static var headers: [String: [String: String]] = [:]

    static func lastHeader(_ key: String, _ name: String) -> String? {
        lock.lock(); defer { lock.unlock() }
        return headers[key]?[name.lowercased()]
    }

    static func reset() {
        lock.lock(); routes = [:]; hits = [:]; headers = [:]; delay = 0; lock.unlock()
    }

    static func count(_ key: String) -> Int {
        lock.lock(); defer { lock.unlock() }
        return hits[key] ?? 0
    }

    override class func canInit(with request: URLRequest) -> Bool { request.url?.host == "g3-stub.invalid" }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let key = "\(request.httpMethod ?? "GET") \(request.url?.path ?? "")"
        Self.lock.lock()
        let n = Self.hits[key] ?? 0
        Self.hits[key] = n + 1
        Self.headers[key] = Dictionary((request.allHTTPHeaderFields ?? [:]).map { ($0.key.lowercased(), $0.value) }, uniquingKeysWith: { a, _ in a })
        let list = Self.routes[key] ?? [(404, "{}")]
        let answer = list[min(n, list.count - 1)]
        let wait = Self.delay
        Self.lock.unlock()
        let respond = { [weak self] in
            guard let self, let url = self.request.url else { return }
            let response = HTTPURLResponse(url: url, statusCode: answer.0, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "application/json"])!
            self.client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            self.client?.urlProtocol(self, didLoad: Data(answer.1.utf8))
            self.client?.urlProtocolDidFinishLoading(self)
        }
        if wait > 0 { DispatchQueue.global().asyncAfter(deadline: .now() + wait, execute: respond) } else { respond() }
    }

    override func stopLoading() {}
}
