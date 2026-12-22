import XCTest
@testable import BibleQuizNote

/// 오픈 이벤트 퀴즈·자동 적용·힌트·이어서 받기(docs/OPEN-EVENT-BANNERS-LOGIN-DESIGN-20261128.md §11) — 안드로이드 HomeBannersTest 와 같은 규칙
final class PromoEventTests: XCTestCase {
    private func defaults() -> UserDefaults {
        let name = "promo-event-tests-\(UUID().uuidString)"
        let d = UserDefaults(suiteName: name)!
        d.removePersistentDomain(forName: name)
        return d
    }

    private let quiz = PromoQuiz(reference: "창세기 1:1", text: "태초에 하나님이 [ ? ] 를 창조하시니라", choices: ["천지", "사람", "빛", "바다"])

    private func eventBanner(_ id: String = "ev", placement: String = BannerRules.popup, code: String = "OPEN", claimable: Bool = true,
                             claimed: PromoClaimed? = nil, version: Int = 1) -> HomeBanner {
        HomeBanner(id: id, version: version, kind: "event", template: "event_quiz", title: "오픈 이벤트", body: "한 달 무료", placement: placement,
                   event: HomeBannerEvent(code: code, claimable: claimable, claimPlatforms: ["android", "ios"], quiz: quiz, claimed: claimed))
    }

    private func ok(_ json: String, status: Int = 200) -> ApiResult { .ok(status: status, data: Data(json.utf8)) }
    private func err(_ status: Int, _ message: String?, _ code: String?) -> ApiResult { .http(status: status, error: ApiError(error: message, code: code)) }

    // MARK: 이벤트 칸 해석

    func testDecodeEventFieldFromContract() throws {
        let json = #"""
        {"banners":[{"id":"ev1","version":2,"kind":"event","template":"event_quiz","title":"오픈 이벤트","body":"가입하면 한 달","placement":"home_popup",
          "dismissPolicy":"session","priority":9,"event":{"code":"OPEN_2026","claimable":true,"claimPlatforms":["android","ios"],
          "quiz":{"reference":"창세기 1:1","text":"태초에…","choices":["천지","사람","빛","바다"]}}}]}
        """#
        let b = try XCTUnwrap(ApiClient.decode(HomeBannerList.self, Data(json.utf8))?.banners.first)
        let e = try XCTUnwrap(b.event)
        XCTAssertEqual(e.code, "OPEN_2026")
        XCTAssertTrue(e.claimable)
        XCTAssertEqual(e.quiz?.choices.count, 4)
        XCTAssertNil(e.claimed)
        XCTAssertTrue(BannerRules.renderable(b, placement: BannerRules.popup))

        let claimedJSON = #"{"id":"c","template":"event_quiz","title":"t","placement":"home_card","event":{"code":"OPEN","claimed":{"label":"오픈 이벤트 월간","endsAt":"2027-01-12T14:59:59.000Z"}}}"#
        let c = try JSONDecoder().decode(HomeBanner.self, from: Data(claimedJSON.utf8))
        XCTAssertEqual(c.event?.claimed?.label, "오픈 이벤트 월간")
        XCTAssertFalse(c.event?.claimable ?? true)

        let noCode = try JSONDecoder().decode(HomeBanner.self, from: Data(#"{"id":"n","template":"event_quiz","title":"t","placement":"home_popup","event":{"claimable":true}}"#.utf8))
        XCTAssertTrue(noCode.hasEvent)
        XCTAssertNil(noCode.event, "code 없는 이벤트 칸은 읽지 않는다")
        XCTAssertFalse(BannerRules.renderable(noCode, placement: BannerRules.popup))
    }

    /// 첫 정답 한 줄(2026-12-23) — 손님이 처음 맞혔고 가입 단추가 보일 때만. 회원·아직 못 맞힘·퀴즈 화면은 아님
    func testJustCorrectLineOnlyForGuestAfterFirstCorrect() {
        XCTAssertTrue(PromoRules.showJustCorrect(loggedIn: false, firstCorrect: true, signupShown: true))
        XCTAssertFalse(PromoRules.showJustCorrect(loggedIn: true, firstCorrect: true, signupShown: true))
        XCTAssertFalse(PromoRules.showJustCorrect(loggedIn: false, firstCorrect: false, signupShown: true))
        XCTAssertFalse(PromoRules.showJustCorrect(loggedIn: false, firstCorrect: true, signupShown: false))
    }

    func testValidCodeAndPaths() {
        XCTAssertTrue(PromoRules.validCode("OPEN_2026-a"))
        XCTAssertFalse(PromoRules.validCode(""))
        XCTAssertFalse(PromoRules.validCode("a/b"))
        XCTAssertFalse(PromoRules.validCode("이벤트"))
        XCTAssertFalse(PromoRules.validCode(String(repeating: "a", count: 65)))
        XCTAssertFalse(PromoRules.validCode(nil))
        XCTAssertEqual(PromoRules.answerPath("OPEN"), "/api/promo-events/OPEN/answer")
        XCTAssertEqual(PromoRules.claimPath("OPEN"), "/api/promo-events/OPEN/claim")
    }

    // MARK: 저장 — 정답 표 10분·이어서 받기 30분

    func testStampedValuesExpire() {
        let t0 = Date(timeIntervalSince1970: 1_800_000_000)
        let raw = PromoRules.stamped("tk|with-bar", at: t0)
        XCTAssertEqual(PromoRules.readStamped(raw, now: t0, ttl: 600), "tk|with-bar", "값 안의 | 는 그대로")
        XCTAssertEqual(PromoRules.readStamped(raw, now: t0.addingTimeInterval(599), ttl: 600), "tk|with-bar")
        XCTAssertNil(PromoRules.readStamped(raw, now: t0.addingTimeInterval(600), ttl: 600), "10분이 지나면 버린다")
        XCTAssertNil(PromoRules.readStamped(raw, now: t0.addingTimeInterval(-5), ttl: 600), "미래 시각(시계가 뒤로 감)은 버린다")
        XCTAssertNil(PromoRules.readStamped("oops", now: t0, ttl: 600))
        XCTAssertNil(PromoRules.readStamped("123|", now: t0, ttl: 600))
        XCTAssertNil(PromoRules.readStamped(nil, now: t0, ttl: 600))
        // 밀리초 아래 끝수가 0.5 이상이어도 저장 직후 같은 시각으로 읽힌다(반올림하면 미래 시각이 되어 버려졌다 — 12-12 CI)
        let t1 = Date(timeIntervalSince1970: 1_800_000_000.0009)
        XCTAssertEqual(PromoRules.readStamped(PromoRules.stamped("x", at: t1), now: t1, ttl: 600), "x")
    }

    func testStoreTicketResumeAndClaimedCodes() {
        let t0 = Date(timeIntervalSince1970: 1_800_000_000)
        let d = defaults()
        let s = DefaultsBannerStore(defaults: d)
        s.saveTicket("OPEN", "tk1", now: t0)
        XCTAssertEqual(DefaultsBannerStore(defaults: d).ticket("OPEN", now: t0.addingTimeInterval(60)), "tk1", "재실행 때 이어 쓴다")
        XCTAssertNil(s.ticket("OPEN", now: t0.addingTimeInterval(PromoRules.ticketTTL)))
        XCTAssertNil(s.ticket("OTHER", now: t0))
        s.clearTicket("OPEN")
        XCTAssertNil(s.ticket("OPEN", now: t0))

        s.saveResume("OPEN", now: t0)
        XCTAssertEqual(s.resumeCode(now: t0.addingTimeInterval(29 * 60)), "OPEN")
        XCTAssertNil(s.resumeCode(now: t0.addingTimeInterval(30 * 60)), "30분이 지나면 이어서 받지 않는다")
        s.saveResume("a/b", now: t0)
        XCTAssertNil(s.resumeCode(now: t0), "모양이 틀린 code 는 버린다")
        s.clearResume()
        XCTAssertNil(s.resumeCode(now: t0))

        s.addClaimed("OPEN")
        XCTAssertEqual(DefaultsBannerStore(defaults: d).claimedCodes(), ["OPEN"])
    }

    // MARK: 전체 화면·재오픈 판정

    func testFullScreenTarget() {
        let ev = eventBanner()
        XCTAssertTrue(PromoRules.fullScreenTarget(ev, loggedIn: false, claimed: []), "손님 — 가입 유도")
        XCTAssertTrue(PromoRules.fullScreenTarget(ev, loggedIn: true, claimed: []), "받을 수 있는 회원 — 바로 퀴즈")
        XCTAssertFalse(PromoRules.fullScreenTarget(eventBanner(claimable: false), loggedIn: true, claimed: []), "받을 수 없는 회원은 띄우지 않는다")
        XCTAssertTrue(PromoRules.fullScreenTarget(eventBanner(claimable: false), loggedIn: false, claimed: []), "손님은 서버가 LOGIN_REQUIRED 로 claimable=false 를 준다")
        XCTAssertFalse(PromoRules.fullScreenTarget(eventBanner(claimed: PromoClaimed(label: "x")), loggedIn: true, claimed: []), "이미 받았다")
        XCTAssertFalse(PromoRules.fullScreenTarget(ev, loggedIn: true, claimed: ["OPEN"]), "이 기기에서 받았다")
        XCTAssertFalse(PromoRules.fullScreenTarget(eventBanner(placement: BannerRules.card), loggedIn: false, claimed: []), "카드는 전체 화면이 아니다")
        let text = HomeBanner(id: "t", title: "공지", placement: BannerRules.popup)
        XCTAssertFalse(PromoRules.fullScreenTarget(text, loggedIn: false, claimed: []), "text 팝업은 지금처럼 아래 판")
    }

    func testResumeTarget() {
        let other = eventBanner("o", code: "OTHER")
        let mine = eventBanner("m", code: "OPEN")
        XCTAssertEqual(PromoRules.resumeTarget([other, mine], code: "OPEN", claimed: []), mine)
        XCTAssertNil(PromoRules.resumeTarget([other], code: "OPEN", claimed: []), "같은 code 가 안 오면 표만 지운다")
        XCTAssertNil(PromoRules.resumeTarget([mine], code: "OPEN", claimed: ["OPEN"]))
        XCTAssertNil(PromoRules.resumeTarget([eventBanner(placement: BannerRules.card)], code: "OPEN", claimed: []), "팝업 자리만")
        XCTAssertNil(PromoRules.resumeTarget([eventBanner(claimed: PromoClaimed(label: "x"))], code: "OPEN", claimed: []))
        XCTAssertEqual(PromoRules.resumeTarget([eventBanner(claimable: false)], code: "OPEN", claimed: [])?.id, "ev",
                       "로그인 뒤 받을 수 없게 됐어도 다시 열어 이유를 보인다")
    }

    // MARK: 힌트

    func testEliminateParsingAndHint() {
        XCTAssertEqual(PromoRules.eliminate([2, 3]), [2, 3])
        XCTAssertEqual(PromoRules.eliminate([2, 2, 9, -1, 1, 0]), [2, 1], "범위 밖·겹침은 버리고 최대 둘")
        XCTAssertEqual(PromoRules.eliminate(nil), [])
        XCTAssertEqual(PromoRules.mergeRemoved([2, 3], [1, 3]), [2, 3, 1])
        XCTAssertEqual(PromoRules.mergeRemoved([0, 1, 2], [3]), [0, 1, 2], "넷을 다 지우지 않는다")

        var ui = PromoEventUi(phase: .wrong, selected: 2, message: PromoRules.wrong, eliminate: [2, 3])
        XCTAssertTrue(PromoRules.hintAvailable(ui))
        ui.removed = [2, 3]
        XCTAssertFalse(PromoRules.hintAvailable(ui), "이미 지웠다")
        XCTAssertFalse(PromoRules.hintAvailable(PromoEventUi(phase: .wrong, selected: 1)), "eliminate 가 없으면 힌트 단추가 없다")
        XCTAssertFalse(PromoRules.hintAvailable(PromoEventUi(phase: .quiz, eliminate: [2, 3])))
    }

    // MARK: 정답 응답 해석

    func testAfterAnswer() {
        let base = PromoEventUi(phase: .checking, selected: 1)
        let right = PromoRules.afterAnswer(base, choice: 0, ok(#"{"correct":true,"ticket":"tk"}"#))
        XCTAssertEqual(right.phase, .correct)
        XCTAssertEqual(right.ticket, "tk")
        XCTAssertEqual(right.selected, 0)

        let wrong = PromoRules.afterAnswer(base, choice: 1, ok(#"{"correct":false,"eliminate":[1,3]}"#))
        XCTAssertEqual(wrong.phase, .wrong)
        XCTAssertEqual(wrong.message, "아쉬워요, 다시 골라 보세요.")
        XCTAssertEqual(wrong.eliminate, [1, 3])

        let oldServer = PromoRules.afterAnswer(base, choice: 1, ok(#"{"correct":false}"#))
        XCTAssertEqual(oldServer.phase, .wrong)
        XCTAssertEqual(oldServer.eliminate, [], "옛 서버 — 힌트 없이 오답만")

        var hinted = base; hinted.removed = [2, 3]
        XCTAssertEqual(PromoRules.afterAnswer(hinted, choice: 1, ok(#"{"correct":false,"eliminate":[1,3]}"#)).removed, [2, 3], "지운 보기는 화면 동안 유지")

        XCTAssertEqual(PromoRules.afterAnswer(base, choice: 0, ok(#"{"correct":true}"#)).message, PromoRules.answerFailed, "표 없는 정답은 다시 고르게")
        XCTAssertEqual(PromoRules.afterAnswer(base, choice: 0, ok("oops")).phase, .quiz)

        let limited = PromoRules.afterAnswer(base, choice: 0, err(429, nil, nil))
        XCTAssertEqual(limited.phase, .quiz)
        XCTAssertEqual(limited.code, "RATE_LIMITED")
        XCTAssertEqual(limited.message, "요청이 너무 잦아요. 잠시 후 다시 시도해 주세요.")
        XCTAssertEqual(PromoRules.afterAnswer(base, choice: 0, err(429, "서버 문장", "RATE_LIMITED")).message, "서버 문장", "서버 문장이 먼저")

        let ended = PromoRules.afterAnswer(base, choice: 0, err(410, "이벤트가 끝났어요.", "NOT_ACTIVE"))
        XCTAssertEqual(ended.phase, .blocked)
        XCTAssertEqual(ended.message, "이벤트가 끝났어요.")

        let offline = PromoRules.afterAnswer(base, choice: 0, .network(message: NetworkMessages.offline))
        XCTAssertEqual(offline.phase, .quiz)
        XCTAssertEqual(offline.message, NetworkMessages.offline)
    }

    // MARK: 받기 본문·응답 해석

    func testClaimBody() {
        let full = PromoRules.claimBody(ticket: "tk", deviceKey: "abc-def", tokens: PromoDeviceTokens(query: "q==", update: "u=="))
        XCTAssertEqual(full as NSDictionary, ["ticket": "tk", "platform": "ios", "deviceKey": "abc-def",
                                              "deviceCheckToken": "q==", "deviceCheckUpdateToken": "u=="] as NSDictionary)
        let simulator = PromoRules.claimBody(ticket: "tk", deviceKey: nil, tokens: nil)
        XCTAssertEqual(simulator as NSDictionary, ["ticket": "tk", "platform": "ios"] as NSDictionary, "지원하지 않는 기기는 칸을 뺀다")
        let half = PromoRules.claimBody(ticket: "tk", deviceKey: " ", tokens: PromoDeviceTokens(query: "q", update: ""))
        XCTAssertEqual(half as NSDictionary, ["ticket": "tk", "platform": "ios"] as NSDictionary, "토큰은 둘 다 있을 때만")

        let id = UUID(uuidString: "E621E1F8-C36C-495A-93FC-0C247A3E6E5F")
        XCTAssertEqual(PromoRules.deviceKey(id), "e621e1f8-c36c-495a-93fc-0c247a3e6e5f")
        XCTAssertNil(PromoRules.deviceKey(nil))
    }

    func testAfterClaim() {
        let correct = PromoEventUi(phase: .claiming, selected: 0, ticket: "tk", removed: [2, 3])
        let done = PromoRules.afterClaim(correct, ok(#"{"ok":true,"label":"오픈 이벤트 월간","endsAt":"2027-01-12T14:59:59.000Z"}"#))
        XCTAssertEqual(done.phase, .claimed)
        XCTAssertEqual(done.label, "오픈 이벤트 월간")
        XCTAssertEqual(done.endsAt, "2027-01-12T14:59:59.000Z")
        XCTAssertEqual(PromoRules.afterClaim(correct, ok(#"{"ok":true}"#)).label, "오픈 이벤트 월간")

        let expired = PromoRules.afterClaim(correct, err(400, "퀴즈를 다시 풀어 주세요.", "TICKET_INVALID"))
        XCTAssertEqual(expired.phase, .quiz, "표 만료는 퀴즈로 되돌린다")
        XCTAssertNil(expired.ticket)
        XCTAssertEqual(expired.message, "퀴즈를 다시 풀어 주세요.")
        XCTAssertEqual(expired.removed, [2, 3])

        let device = PromoRules.afterClaim(correct, err(409, "이 기기에서 이미 받은 기록이 있어요.", "ALREADY_CLAIMED_DEVICE"))
        XCTAssertEqual(device.phase, .blocked)
        XCTAssertNil(device.ticket)
        XCTAssertEqual(device.message, "이 기기에서 이미 받은 기록이 있어요.", "서버 문장 그대로")

        let unavailable = PromoRules.afterClaim(correct, err(503, "잠시 뒤 다시 시도해 주세요.", nil))
        XCTAssertEqual(unavailable.phase, .correct)
        XCTAssertTrue(unavailable.retryable, "503 은 「다시 시도」")
        XCTAssertEqual(unavailable.ticket, "tk")

        let offline = PromoRules.afterClaim(correct, .network(message: NetworkMessages.offline))
        XCTAssertEqual(offline.phase, .correct)
        XCTAssertTrue(offline.retryable, "연결 끊김은 「다시 시도」")
        XCTAssertEqual(offline.message, NetworkMessages.offline)

        let integrity = PromoRules.afterClaim(correct, err(403, "기기 확인을 통과하지 못했어요(iOS).", "INTEGRITY_FAILED"))
        XCTAssertEqual(integrity.phase, .correct)
        XCTAssertFalse(integrity.retryable)
        XCTAssertEqual(integrity.message, "기기 확인을 통과하지 못했어요(iOS).", "무결성 문장은 서버 것을 그대로(§11-1)")

        let login = PromoRules.afterClaim(correct, err(401, nil, nil))
        XCTAssertEqual(login.code, "LOGIN_REQUIRED")
        XCTAssertFalse(login.retryable)
        XCTAssertEqual(login.message, "로그인하고 받을 수 있어요.")

        XCTAssertTrue(PromoRules.afterClaim(correct, err(429, nil, nil)).retryable)
        XCTAssertEqual(PromoRules.afterClaim(correct, err(500, nil, nil)).message, PromoRules.claimFailed)
    }

    // MARK: 받은 문장

    func testClaimedLineMatchesAndroid() {
        XCTAssertEqual(PromoRules.claimedLine(label: "오픈 이벤트 월간", endsAt: "2027-01-12T14:59:59.000Z"), "오픈 이벤트 월간이 적용됐어요 · 2027년 1월 12일까지")
        XCTAssertEqual(PromoRules.claimedLine(label: "오픈 이벤트 월간", endsAt: "2027-01-12T15:00:00Z"), "오픈 이벤트 월간이 적용됐어요 · 2027년 1월 13일까지", "날짜는 한국 날짜")
        XCTAssertEqual(PromoRules.claimedLine(label: "봄 이벤트 구독권", endsAt: nil), "봄 이벤트 구독권이 적용됐어요")
        XCTAssertEqual(PromoRules.claimedLine(label: "봄 선물", endsAt: "bad"), "봄 선물이 적용됐어요")
        XCTAssertEqual(PromoRules.claimedLine(label: "새해 이벤트 패스", endsAt: nil), "새해 이벤트 패스가 적용됐어요", "받침 없으면 「가」")
        XCTAssertEqual(PromoRules.claimedLine(label: " ", endsAt: nil), "오픈 이벤트 월간이 적용됐어요")
    }

    // MARK: 화면 모델 — 정답이면 곧바로 적용, 이어서 받기

    final class FakeDevice: PromoDevice {
        var calls = 0
        /// 앞의 몇 번은 토큰을 못 만든다(일시 실패 흉내)
        var failFirst = 0
        var supported = true
        func deviceKey() -> String? { "device-1" }
        func deviceCheckTokens() async -> PromoDeviceTokens? {
            calls += 1
            if calls <= failFirst || !supported { return nil }
            return PromoDeviceTokens(query: "q\(calls)", update: "u\(calls)")
        }
        func deviceCheckSupported() -> Bool { supported }
    }

    final class Recorder {
        var posts: [(String, NSDictionary)] = []
        var refreshed = 0
        var answer: ApiResult = .ok(status: 200, data: Data(#"{"correct":true,"ticket":"tk"}"#.utf8))
        var claim: ApiResult = .ok(status: 200, data: Data(#"{"ok":true,"label":"오픈 이벤트 월간","endsAt":"2027-01-12T14:59:59.000Z"}"#.utf8))
        var popupJSON = ""
    }

    @MainActor
    private func model(_ rec: Recorder, store: BannerStore, device: FakeDevice = FakeDevice(), now: Date = Date()) -> HomeBannersModel {
        HomeBannersModel(store: store, get: { path in
            if path.contains("home_popup") { return .ok(status: 200, data: Data(rec.popupJSON.utf8)) }
            return .ok(status: 200, data: Data(#"{"banners":[]}"#.utf8))
        }, post: { path, body in
            rec.posts.append((path, body as NSDictionary))
            return path.hasSuffix("/answer") ? rec.answer : rec.claim
        }, device: device, refreshAccount: { rec.refreshed += 1 }, now: { now })
    }

    private let popupJSON = #"{"banners":[{"id":"ev","version":1,"kind":"event","template":"event_quiz","title":"오픈 이벤트","placement":"home_popup","dismissPolicy":"session","event":{"code":"OPEN","claimable":true,"claimPlatforms":["ios"],"quiz":{"reference":"창세기 1:1","text":"q","choices":["천지","사람","빛","바다"]}}}]}"#

    /// 2026-12-13 점검 — 지원 기기에서 DeviceCheck 토큰을 못 만들면 받기를 보내지 않고 「다시 시도」, 다시 누르면 새 토큰으로 받는다
    @MainActor
    func testDeviceCheckTokenFailureOffersRetryWithoutPosting() async {
        BannerSession.resetForTesting()
        let rec = Recorder()
        rec.popupJSON = popupJSON
        let store = DefaultsBannerStore(defaults: defaults())
        let device = FakeDevice()
        device.failFirst = 1
        let m = model(rec, store: store, device: device)
        await m.load()
        m.openEvent(loggedIn: true)
        await m.answer("OPEN", choice: 0, loggedIn: true)
        XCTAssertEqual(rec.posts.map { $0.0 }, ["/api/promo-events/OPEN/answer"], "토큰 없이 받기를 보내지 않는다")
        XCTAssertEqual(m.eventUi("OPEN").phase, .correct)
        XCTAssertTrue(m.eventUi("OPEN").retryable)
        XCTAssertEqual(m.eventUi("OPEN").message, PromoRules.deviceCheckRetry)
        await m.claim("OPEN")
        XCTAssertEqual(rec.posts.last?.1["deviceCheckToken"] as? String, "q2")
        XCTAssertEqual(m.eventUi("OPEN").phase, .claimed)
        BannerSession.resetForTesting()
    }

    func testIntegrityFailed503IsRetryable() {
        let start = PromoEventUi(phase: .claiming, ticket: "t")
        let err = ApiError(error: "기기 확인 서버에 닿지 못했어요.", code: "INTEGRITY_FAILED", path: nil)
        XCTAssertTrue(PromoRules.afterClaim(start, .http(status: 503, error: err)).retryable)
        XCTAssertFalse(PromoRules.afterClaim(start, .http(status: 403, error: err)).retryable)
    }

    @MainActor
    func testCorrectAnswerClaimsRightAwayWithFreshTokens() async {
        BannerSession.resetForTesting()
        let rec = Recorder()
        rec.popupJSON = popupJSON
        let store = DefaultsBannerStore(defaults: defaults())
        let device = FakeDevice()
        let m = model(rec, store: store, device: device)
        await m.load()
        XCTAssertEqual(m.eventPopup?.id, "ev")
        XCTAssertNil(m.popup, "이벤트는 아래 판 팝업이 아니다")
        XCTAssertTrue(m.eventWaiting(loggedIn: true))
        m.openEvent(loggedIn: true)
        XCTAssertTrue(m.eventOpen)

        await m.answer("OPEN", choice: 0, loggedIn: true)
        XCTAssertEqual(rec.posts.map { $0.0 }, ["/api/promo-events/OPEN/answer", "/api/promo-events/OPEN/claim"], "정답이면 단추 없이 곧바로 받는다")
        XCTAssertEqual(rec.posts[0].1, ["choiceIndex": 0] as NSDictionary)
        XCTAssertEqual(rec.posts[1].1, ["ticket": "tk", "platform": "ios", "deviceKey": "device-1",
                                        "deviceCheckToken": "q1", "deviceCheckUpdateToken": "u1"] as NSDictionary)
        XCTAssertEqual(m.eventUi("OPEN").phase, .claimed)
        XCTAssertEqual(rec.refreshed, 1, "받은 뒤 구독 상태를 새로 읽는다")
        XCTAssertEqual(store.claimedCodes(), ["OPEN"])
        XCTAssertNil(store.ticket("OPEN", now: Date()), "받으면 정답 표를 지운다")

        m.closeEvent()
        XCTAssertFalse(m.eventOpen)
        BannerSession.resetForTesting()
        let again = model(rec, store: store)
        await again.load()
        XCTAssertNil(again.eventPopup, "받은 이벤트는 다시 띄우지 않는다")
        BannerSession.resetForTesting()
    }

    @MainActor
    func testRetryClaimUsesNewTokensAndGuestStopsAtTicket() async {
        BannerSession.resetForTesting()
        let rec = Recorder()
        rec.popupJSON = popupJSON
        rec.claim = .network(message: NetworkMessages.offline)
        let store = DefaultsBannerStore(defaults: defaults())
        let device = FakeDevice()
        let m = model(rec, store: store, device: device)
        await m.load()
        await m.answer("OPEN", choice: 0, loggedIn: true)
        XCTAssertEqual(m.eventUi("OPEN").phase, .correct)
        XCTAssertTrue(m.eventUi("OPEN").retryable)
        XCTAssertEqual(store.ticket("OPEN", now: Date()), "tk", "실패해도 표는 남는다(10분)")
        rec.claim = .ok(status: 200, data: Data(#"{"ok":true}"#.utf8))
        await m.claim("OPEN")
        XCTAssertEqual(rec.posts.filter { $0.0.hasSuffix("/claim") }.count, 2)
        XCTAssertEqual(rec.posts.last?.1["deviceCheckToken"] as? String, "q2", "다시 시도는 새 토큰으로")
        XCTAssertEqual(m.eventUi("OPEN").phase, .claimed)

        // 손님 — 정답 표만 남기고 받지 않는다
        let guestRec = Recorder()
        guestRec.popupJSON = popupJSON
        let guestStore = DefaultsBannerStore(defaults: defaults())
        let g = model(guestRec, store: guestStore)
        await g.load()
        await g.answer("OPEN", choice: 0, loggedIn: false)
        XCTAssertEqual(guestRec.posts.map { $0.0 }, ["/api/promo-events/OPEN/answer"])
        XCTAssertEqual(g.eventUi("OPEN").phase, .correct)
        // 로그인 뒤 한 번 자동 적용
        await g.autoClaimIfReady("OPEN", loggedIn: true)
        XCTAssertEqual(guestRec.posts.last?.0, "/api/promo-events/OPEN/claim")
        XCTAssertEqual(g.eventUi("OPEN").phase, .claimed)
        BannerSession.resetForTesting()
    }

    @MainActor
    func testWrongAnswerHintStaysForScreen() async {
        BannerSession.resetForTesting()
        let rec = Recorder()
        rec.popupJSON = popupJSON
        rec.answer = .ok(status: 200, data: Data(#"{"correct":false,"eliminate":[1,3]}"#.utf8))
        let m = model(rec, store: DefaultsBannerStore(defaults: defaults()))
        await m.load()
        await m.answer("OPEN", choice: 1, loggedIn: true)
        XCTAssertEqual(m.eventUi("OPEN").phase, .wrong)
        m.showHint("OPEN")
        XCTAssertEqual(m.eventUi("OPEN").removed, [1, 3])
        let before = rec.posts.count
        await m.answer("OPEN", choice: 3, loggedIn: true)
        XCTAssertEqual(rec.posts.count, before, "힌트로 지운 보기는 누를 수 없다")
        rec.answer = .ok(status: 200, data: Data(#"{"correct":false,"eliminate":[2,3]}"#.utf8))
        await m.answer("OPEN", choice: 2, loggedIn: true)
        XCTAssertEqual(m.eventUi("OPEN").removed, [1, 3], "다음 오답에도 지운 보기는 그대로")
        BannerSession.resetForTesting()
    }

    /// 12-18 안드로이드 실측과 같은 구조 — 손님이 전체 화면을 「나중에」로 닫고 다른 길로 가입해도 30분 안이면 한 번 더 연다.
    /// 받을 수 없는 이벤트면(기존 회원) 아무 말 없이 표만 지운다
    @MainActor
    func testGuestDismissThenOtherLoginReopensOnlyWhenClaimable() async {
        BannerSession.resetForTesting()
        let rec = Recorder()
        rec.popupJSON = popupJSON
        let store = DefaultsBannerStore(defaults: defaults())
        let m = model(rec, store: store)
        await m.load()
        m.openEvent(loggedIn: false)
        XCTAssertTrue(m.eventOpen)
        XCTAssertEqual(store.softResumeCode(now: Date()), "OPEN", "손님에게 열린 순간 조용한 표")
        m.closeEvent()
        XCTAssertNil(store.resumeCode(now: Date()), "가입 단추를 누른 표는 없다")
        let found = await m.prepareResume()
        XCTAssertTrue(found)
        m.openResumed()
        XCTAssertTrue(m.eventOpen)
        XCTAssertNil(store.softResumeCode(now: Date()), "표는 한 번 쓰고 지운다")

        BannerSession.resetForTesting()
        let rec2 = Recorder()
        rec2.popupJSON = popupJSON.replacingOccurrences(of: #""claimable":true"#, with: #""claimable":false,"reason":"NOT_NEW_MEMBER""#)
        let store2 = DefaultsBannerStore(defaults: defaults())
        store2.saveSoftResume("OPEN", now: Date())
        let m2 = model(rec2, store: store2)
        let found2 = await m2.prepareResume()
        XCTAssertFalse(found2, "받을 수 없는 이벤트는 조용한 표로 열지 않는다")
        XCTAssertNil(store2.softResumeCode(now: Date()))
        BannerSession.resetForTesting()
    }

    func testClaimShowsTalentsOnlyWhenGranted() {
        let ok = PromoRules.afterClaim(PromoEventUi(phase: .claiming), .ok(status: 200, data: Data(#"{"ok":true,"label":"오픈 이벤트 월간","endsAt":"2026-12-29T14:59:59.000Z","talents":3000}"#.utf8)))
        XCTAssertEqual(ok.talents, 3000)
        XCTAssertEqual(PromoRules.talentsLine(ok.talents), "달란트 3,000도 넣어 드렸어요. 정원 꾸미기에 써 보세요.")
        let old = PromoRules.afterClaim(PromoEventUi(phase: .claiming), .ok(status: 200, data: Data(#"{"ok":true,"label":"오픈 이벤트 월간"}"#.utf8)))
        XCTAssertEqual(old.talents, 0)
        XCTAssertNil(PromoRules.talentsLine(old.talents))
    }

    @MainActor
    func testSignupLeavesResumeMarkAndReopensAfterLogin() async {
        BannerSession.resetForTesting()
        let rec = Recorder()
        rec.popupJSON = popupJSON
        let store = DefaultsBannerStore(defaults: defaults())
        let m = model(rec, store: store)
        await m.load()
        m.openEvent(loggedIn: false)
        XCTAssertTrue(m.eventOpen)
        m.startSignup(code: "OPEN")
        XCTAssertFalse(m.eventOpen)
        XCTAssertEqual(store.resumeCode(now: Date()), "OPEN")
        XCTAssertNil(m.eventPopup, "이번 실행·이 기기에서는 이미 보였다")

        // 로그인 뒤 — 한 번 보인 팝업이어도 다시 연다
        let found = await m.prepareResume()
        XCTAssertTrue(found)
        XCTAssertTrue(m.resuming)
        m.openResumed()
        XCTAssertTrue(m.eventOpen)
        XCTAssertFalse(m.resuming)
        XCTAssertNil(store.resumeCode(now: Date()), "표는 한 번 쓰고 지운다")

        // 같은 code 가 안 오면 표만 지운다
        BannerSession.resetForTesting()
        let rec2 = Recorder()
        rec2.popupJSON = #"{"banners":[]}"#
        let store2 = DefaultsBannerStore(defaults: defaults())
        store2.saveResume("OPEN", now: Date())
        let m2 = model(rec2, store: store2)
        let found2 = await m2.prepareResume()
        XCTAssertFalse(found2)
        XCTAssertFalse(m2.resuming)
        XCTAssertNil(store2.resumeCode(now: Date()))
        BannerSession.resetForTesting()
    }

    @MainActor
    func testLaterHidesForRunOnlyAndMemberWhoCannotClaimGetsNoFullScreen() async {
        BannerSession.resetForTesting()
        let rec = Recorder()
        rec.popupJSON = popupJSON
        let store = DefaultsBannerStore(defaults: defaults())
        let m = model(rec, store: store)
        await m.load()
        m.openEvent(loggedIn: true)
        m.closeEvent()
        XCTAssertTrue(BannerSession.hidden.contains("home_popup:ev@1"), "「나중에」는 이번 실행만")
        XCTAssertEqual(store.popupSeen(), ["ev@1"])
        m.openEvent(loggedIn: true)
        XCTAssertFalse(m.eventOpen)

        BannerSession.resetForTesting()
        let rec2 = Recorder()
        rec2.popupJSON = popupJSON.replacingOccurrences(of: #""claimable":true"#, with: #""claimable":false,"reason":"NOT_NEW_MEMBER""#)
        let m2 = model(rec2, store: DefaultsBannerStore(defaults: defaults()))
        await m2.load()
        XCTAssertFalse(m2.eventWaiting(loggedIn: true))
        m2.openEvent(loggedIn: true)
        XCTAssertFalse(m2.eventOpen, "받을 수 없는 회원에게 전체 화면을 띄우지 않는다")
        XCTAssertTrue(m2.eventWaiting(loggedIn: false), "손님에게는 띄운다")
        BannerSession.resetForTesting()
    }
}
