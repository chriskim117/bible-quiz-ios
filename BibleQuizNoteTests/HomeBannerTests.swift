import XCTest
@testable import BibleQuizNote

/// 홈 배너(팝업·카드) — 안드로이드 HomeBannersTest 와 같은 규칙: 응답 해석·닫기 저장·팝업 처음 한 번·이벤트 배너(§11 부터 iOS 도 그린다)
final class HomeBannerTests: XCTestCase {
    private func defaults() -> UserDefaults {
        let name = "home-banner-tests-\(UUID().uuidString)"
        let d = UserDefaults(suiteName: name)!
        d.removePersistentDomain(forName: name)
        return d
    }

    private func banner(_ id: String, placement: String = BannerRules.card, version: Int = 1, title: String = "제목",
                        template: String = "text", kind: String = "info", dismiss: String = "forever_allowed", event: Bool = false) -> HomeBanner {
        HomeBanner(id: id, version: version, kind: kind, template: template, title: title, placement: placement, dismissPolicy: dismiss, hasEvent: event)
    }

    private func ok(_ json: String) -> ApiResult { .ok(status: 200, data: Data(json.utf8)) }

    // MARK: 응답 해석

    func testPathAsksForIosPlatform() {
        XCTAssertEqual(BannerRules.path(BannerRules.popup), "/api/banners?placement=home_popup&platform=ios")
        XCTAssertEqual(BannerRules.path(BannerRules.card), "/api/banners?placement=home_card&platform=ios")
    }

    func testDecodeContractNumericIdAndBrokenRow() throws {
        let json = #"""
        {"banners":[
          {"id":12,"version":3,"kind":"info","template":"image_cta","title":"새 코스","body":" 본문 ","imageUrl":"https://cdn.example.com/a.png","ctaLabel":"열기","ctaPath":"/library/abc","placement":"home_card","dismissPolicy":"forever_allowed","priority":5},
          {"id":"ev1","version":1,"kind":"event","template":"event_quiz","title":"오픈 이벤트","placement":"home_popup","dismissPolicy":"session","priority":9,"event":{"code":"OPEN","claimable":false,"reason":"APP_ONLY","claimPlatforms":["android"],"quiz":{"reference":"요 3:16","text":"…","choices":["a","b","c","d"]}}},
          {"version":1,"title":"id 없음","placement":"home_card"},
          {"id":"","title":"빈 id","placement":"home_card"}
        ]}
        """#
        let list = try XCTUnwrap(ApiClient.decode(HomeBannerList.self, Data(json.utf8)))
        XCTAssertEqual(list.banners.count, 2, "망가진 줄은 버리고 나머지는 읽는다")
        let a = list.banners[0]
        XCTAssertEqual(a.id, "12", "숫자 id 도 문자열로")
        XCTAssertEqual(a.version, 3)
        XCTAssertEqual(BannerRules.key(a), "12@3")
        XCTAssertEqual(BannerRules.trimmedBody(a), "본문")
        XCTAssertEqual(BannerRules.safePath(a.ctaPath), "/library/abc")
        XCTAssertEqual(BannerRules.safeImage(a.imageUrl)?.absoluteString, "https://cdn.example.com/a.png")
        XCTAssertFalse(a.isEvent)
        XCTAssertTrue(list.banners[1].isEvent)
        XCTAssertTrue(list.banners[1].hasEvent)
        XCTAssertNil(ApiClient.decode(HomeBannerList.self, Data("oops".utf8)))
        XCTAssertEqual(try XCTUnwrap(ApiClient.decode(HomeBannerList.self, Data("{}".utf8))).banners, [])
    }

    func testDefaultsWhenFieldsMissing() throws {
        let b = try JSONDecoder().decode(HomeBanner.self, from: Data(#"{"id":"x","title":"t","placement":"home_card","event":null}"#.utf8))
        XCTAssertEqual(b.version, 1)
        XCTAssertEqual(b.template, "text")
        XCTAssertEqual(b.dismissPolicy, "session")
        XCTAssertFalse(b.hasEvent, "event:null 은 이벤트가 아니다")
    }

    func testSafePathAndImage() {
        XCTAssertNil(BannerRules.safePath("https://evil.example.com"))
        XCTAssertNil(BannerRules.safePath("//evil.example.com"))
        XCTAssertNil(BannerRules.safePath("/a\\b"))
        XCTAssertNil(BannerRules.safePath("/" + String(repeating: "a", count: 300)))
        XCTAssertEqual(BannerRules.safePath("  /help "), "/help")
        XCTAssertNil(BannerRules.safeImage("http://cdn.example.com/a.png"))
        XCTAssertNil(BannerRules.safeImage("https://user:pw@cdn.example.com/a.png"))
        XCTAssertNil(BannerRules.safeImage("javascript:alert(1)"))
        XCTAssertEqual(BannerRules.ctaLabel(banner("a")), "자세히 보기")
    }

    func testEncodedIdKeepsServerIdShape() {
        XCTAssertEqual(BannerRules.dismissPath(banner("abc_D-1")), "/api/banners/abc_D-1/dismiss")
        XCTAssertEqual(BannerRules.dismissPath(banner("a b/c")), "/api/banners/a%20b%2Fc/dismiss")
    }

    // MARK: 고르기

    func testEventBannersRenderOnIosOnlyWhenQuizIsWhole() {
        // 2026-12-12(§11) — iOS 도 받는다. 이벤트 칸이 망가졌거나 보기가 넷이 아니면 그리지 않는다
        let quiz = PromoQuiz(reference: "창 1:1", text: "태초에 하나님이 [ ? ] 를 창조하시니라", choices: ["천지", "사람", "빛", "바다"])
        let ok = HomeBanner(id: "ev", kind: "event", template: "event_quiz", title: "오픈 이벤트", placement: BannerRules.popup,
                            event: HomeBannerEvent(code: "OPEN", claimable: true, claimPlatforms: ["android", "ios"], quiz: quiz))
        XCTAssertTrue(BannerRules.renderable(ok, placement: BannerRules.popup))
        XCTAssertTrue(ok.hasEvent)
        let broken = banner("ev0", placement: BannerRules.popup, template: "event_quiz", kind: "event", event: true)
        XCTAssertFalse(BannerRules.renderable(broken, placement: BannerRules.popup), "이벤트 칸을 읽지 못했다")
        var three = ok; three.event?.quiz?.choices = ["a", "b", "c"]
        XCTAssertFalse(BannerRules.renderable(three, placement: BannerRules.popup))
        var blank = ok; blank.event?.quiz?.choices = ["a", " ", "c", "d"]
        XCTAssertFalse(BannerRules.renderable(blank, placement: BannerRules.popup))
        var badCode = ok; badCode.event?.code = "a/b"
        XCTAssertFalse(BannerRules.renderable(badCode, placement: BannerRules.popup))
        var androidOnly = ok; androidOnly.event?.claimPlatforms = ["android"]
        XCTAssertFalse(BannerRules.renderable(androidOnly, placement: BannerRules.popup), "이 기기에서 받을 수 없는 이벤트는 숨긴다")
        var anyPlatform = ok; anyPlatform.event?.claimPlatforms = []
        XCTAssertTrue(BannerRules.renderable(anyPlatform, placement: BannerRules.popup))
        var claimed = androidOnly; claimed.event?.quiz = nil; claimed.event?.claimed = PromoClaimed(label: "오픈 이벤트 월간", endsAt: nil)
        XCTAssertTrue(BannerRules.renderable(claimed, placement: BannerRules.popup), "받은 기록은 퀴즈 없이도 그린다")
        // 이벤트 종류여도 틀이 text 면 글 배너로 그린다(안드로이드와 같다)
        XCTAssertTrue(BannerRules.renderable(banner("t", template: "text", kind: "event"), placement: BannerRules.card))
    }

    func testPopupPickSkipsClaimedEvents() {
        let quiz = PromoQuiz(text: "q", choices: ["a", "b", "c", "d"])
        let ev = HomeBanner(id: "ev", template: "event_quiz", title: "이벤트", placement: BannerRules.popup,
                            event: HomeBannerEvent(code: "OPEN", claimable: true, quiz: quiz))
        XCTAssertEqual(BannerRules.pick([ev], placement: BannerRules.popup, forever: [], session: []), ev)
        XCTAssertNil(BannerRules.pick([ev], placement: BannerRules.popup, forever: [], session: [], claimed: ["OPEN"]), "이 기기에서 받은 이벤트")
        var serverClaimed = ev; serverClaimed.event?.claimed = PromoClaimed(label: "x")
        XCTAssertNil(BannerRules.pick([serverClaimed], placement: BannerRules.popup, forever: [], session: []))
        var card = serverClaimed; card.placement = BannerRules.card
        XCTAssertEqual(BannerRules.pick([card], placement: BannerRules.card, forever: [], session: [], claimed: ["OPEN"]), card, "카드는 받은 기록으로 남는다")
    }

    func testPickSkipsUnknownTemplateBlankTitleAndOtherPlacement() {
        let list = [banner("a", template: "carousel"), banner("b", title: "  "), banner("c", placement: BannerRules.popup), banner("d")]
        XCTAssertEqual(BannerRules.pick(list, placement: BannerRules.card, forever: [], session: [])?.id, "d")
    }

    func testPickSkipsForeverSessionAndSeenPopupByIdAndVersion() {
        let v1 = banner("p", placement: BannerRules.popup, version: 1)
        let v2 = banner("p", placement: BannerRules.popup, version: 2)
        XCTAssertNil(BannerRules.pick([v1], placement: BannerRules.popup, forever: ["p@1"], session: []))
        XCTAssertEqual(BannerRules.pick([v2], placement: BannerRules.popup, forever: ["p@1"], session: []), v2, "판이 오르면 다시 보인다")
        XCTAssertNil(BannerRules.pick([v1], placement: BannerRules.popup, forever: [], session: ["home_popup:p@1"]))
        XCTAssertNil(BannerRules.pick([v1], placement: BannerRules.popup, forever: [], session: [], popupSeen: ["p@1"]))
        let card = banner("p", placement: BannerRules.card)
        XCTAssertEqual(BannerRules.pick([card], placement: BannerRules.card, forever: [], session: ["home_popup:p@1"], popupSeen: ["p@1"]), card,
                       "팝업으로 본 것·팝업에서 닫은 것은 카드에 남는다")
    }

    func testClosePolicies() {
        XCTAssertTrue(BannerRules.canClose(banner("a", dismiss: "none"), placement: BannerRules.popup), "팝업은 언제나 닫는다")
        XCTAssertFalse(BannerRules.canClose(banner("a", dismiss: "none"), placement: BannerRules.card))
        XCTAssertTrue(BannerRules.canClose(banner("a", dismiss: "session"), placement: BannerRules.card))
        XCTAssertFalse(BannerRules.canForever(banner("a", dismiss: "session")))
        XCTAssertTrue(BannerRules.canForever(banner("a", dismiss: "forever_allowed")))
    }

    func testAddCappedKeepsNewestUnique() {
        var raw: String? = nil
        for i in 0..<5 { raw = BannerRules.addCapped(raw, "k\(i)", cap: 3) }
        XCTAssertEqual(raw, "k2\nk3\nk4")
        raw = BannerRules.addCapped(raw, "k2", cap: 3)
        XCTAssertEqual(raw, "k3\nk4\nk2", "같은 값은 끝으로 옮긴다")
        XCTAssertEqual(BannerRules.readList("a\n\n b\n"), ["a", " b"])
        XCTAssertEqual(BannerRules.readList(nil), [])
    }

    func testA11yNamesCarryTitle() {
        XCTAssertEqual(BannerA11y.pane("새 코스"), "알림 — 새 코스")
        XCTAssertEqual(BannerA11y.scrim("새 코스"), "「새 코스」 알림 닫기")
        XCTAssertEqual(BannerA11y.close("새 코스"), "「새 코스」 닫기")
    }

    // MARK: 저장·팝업 한 번

    func testDefaultsStorePersists() {
        let d = defaults()
        let a = DefaultsBannerStore(defaults: d)
        a.addForever("x@1"); a.addPopupSeen("p@2")
        let b = DefaultsBannerStore(defaults: d)
        XCTAssertEqual(b.forever(), ["x@1"])
        XCTAssertEqual(b.popupSeen(), ["p@2"])
    }

    private let popupJSON = #"{"banners":[{"id":"p1","version":1,"template":"text","title":"공지 팝업","placement":"home_popup","dismissPolicy":"forever_allowed"}]}"#
    private let cardJSON = #"{"banners":[{"id":"p1","version":1,"template":"text","title":"공지 팝업","placement":"home_card","dismissPolicy":"forever_allowed"},{"id":"c2","version":1,"title":"둘째","placement":"home_card","dismissPolicy":"session"}]}"#

    @MainActor
    private func model(_ store: BannerStore, posts: PostLog? = nil) -> HomeBannersModel {
        let popup = popupJSON, card = cardJSON
        return HomeBannersModel(store: store, get: { path in
            if path.contains("home_popup") { return .ok(status: 200, data: Data(popup.utf8)) }
            return .ok(status: 200, data: Data(card.utf8))
        }, post: { path, body in
            let forever = body["forever"] as? Bool ?? false
            await posts?.add(path, forever)
            return .ok(status: 200, data: Data(#"{"ok":true}"#.utf8))
        })
    }

    actor PostLog {
        var calls: [(String, Bool)] = []
        func add(_ path: String, _ forever: Bool) { calls.append((path, forever)) }
    }

    @MainActor
    func testPopupOpensOnlyOncePerDeviceAndRun() async {
        BannerSession.resetForTesting()
        let store = DefaultsBannerStore(defaults: defaults())
        let m = model(store)
        await m.load()
        XCTAssertEqual(m.popup?.id, "p1")
        XCTAssertEqual(m.card?.id, "p1")
        XCTAssertEqual(m.visibleCard?.id, "p1", "팝업을 아직 열지 않았으면 카드가 보인다")
        m.openPopup()
        XCTAssertTrue(m.popupOpen)
        XCTAssertEqual(store.popupSeen(), ["p1@1"], "연 순간 보였음을 남긴다")
        XCTAssertNil(m.visibleCard, "같은 배너가 팝업으로 떠 있는 동안 카드 자리는 비운다")

        // 이번 실행 안: 닫으면 팝업은 다시 열리지 않는다, 카드는 남는다
        m.dismiss(m.popup!, placement: BannerRules.popup, forever: false)
        XCTAssertFalse(m.popupOpen)
        XCTAssertNil(m.popup)
        XCTAssertEqual(m.visibleCard?.id, "p1")
        await m.load()
        m.openPopup()
        XCTAssertFalse(m.popupOpen)

        // 새 실행: 이 기기에서 이미 본 팝업은 다시 뜨지 않는다
        BannerSession.resetForTesting()
        let again = model(store)
        await again.load()
        XCTAssertNil(again.popup, "처음 한 번만")
        again.openPopup()
        XCTAssertFalse(again.popupOpen)
        XCTAssertEqual(again.card?.id, "p1", "그 뒤엔 카드만")
        BannerSession.resetForTesting()
    }

    @MainActor
    func testRunSessionLimitsToOnePopup() async {
        BannerSession.resetForTesting()
        BannerSession.popupShown = true
        let m = model(DefaultsBannerStore(defaults: defaults()))
        await m.load()
        m.openPopup()
        XCTAssertFalse(m.popupOpen, "실행당 한 번 — 이미 다른 팝업을 띄운 실행이면 열지 않는다")
        BannerSession.resetForTesting()
    }

    @MainActor
    func testDismissForeverSavesOnDeviceAndTellsServer() async throws {
        BannerSession.resetForTesting()
        let store = DefaultsBannerStore(defaults: defaults())
        let log = PostLog()
        let m = model(store, posts: log)
        await m.load()
        let card = try XCTUnwrap(m.card)
        m.dismiss(card, placement: BannerRules.card, forever: true)
        XCTAssertEqual(store.forever(), ["p1@1"])
        XCTAssertEqual(m.card?.id, "c2", "다음 카드로 넘어간다")
        // 서버 기록은 따로 돈다 — 잠깐 기다려 본다
        for _ in 0..<50 {
            if await !log.calls.isEmpty { break }
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        let calls = await log.calls
        XCTAssertEqual(calls.count, 1)
        XCTAssertEqual(calls.first?.0, "/api/banners/p1/dismiss")
        XCTAssertEqual(calls.first?.1, true)

        // session 정책 카드의 「닫기」는 이번 실행만 — 서버에 보내지 않는다, forever 를 눌렀어도 정책이 막는다
        let c2 = try XCTUnwrap(m.card)
        m.dismiss(c2, placement: BannerRules.card, forever: true)
        XCTAssertNil(m.card)
        XCTAssertEqual(store.forever(), ["p1@1"])
        XCTAssertTrue(BannerSession.hidden.contains("home_card:c2@1"))

        // 새 실행이면 session 으로 닫은 카드는 돌아오고, 영구로 닫은 것은 돌아오지 않는다
        BannerSession.resetForTesting()
        let again = model(store)
        await again.load()
        XCTAssertEqual(again.card?.id, "c2")
        BannerSession.resetForTesting()
    }

    @MainActor
    func testFailedLoadKeepsLastListAndNeverThrows() async {
        BannerSession.resetForTesting()
        var fail = false
        let popup = popupJSON
        let m = HomeBannersModel(store: DefaultsBannerStore(defaults: defaults()), get: { _ in
            fail ? .network(message: NetworkMessages.offline) : .ok(status: 200, data: Data(popup.utf8))
        }, post: { _, _ in .ok(status: 200, data: Data()) })
        await m.load()
        XCTAssertEqual(m.popup?.id, "p1")
        fail = true
        await m.load()
        XCTAssertEqual(m.popup?.id, "p1", "실패한 조회는 지난 목록을 둔다")
        let empty = HomeBannersModel(store: DefaultsBannerStore(defaults: defaults()), get: { _ in .http(status: 400, error: nil) }, post: { _, _ in .ok(status: 200, data: Data()) })
        await empty.load()
        XCTAssertNil(empty.popup)
        XCTAssertNil(empty.card)
    }

    // MARK: 공지 닫기 id 집합(안드로이드 NoticeDismissals)

    func testNoticeDismissalsMergeLegacyAndCap() {
        XCTAssertEqual(NoticeDismissals.read(nil, legacy: "old"), ["old"])
        let next = NoticeDismissals.add(nil, legacy: "old", id: "n1")
        XCTAssertEqual(next, "old\nn1", "옛 한 칸을 앞에 세운다")
        XCTAssertEqual(NoticeDismissals.read(next, legacy: nil), ["old", "n1"])
        var raw: String? = nil
        for i in 0..<60 { raw = NoticeDismissals.add(raw, legacy: nil, id: "n\(i)") }
        XCTAssertEqual(NoticeDismissals.read(raw, legacy: nil).count, NoticeDismissals.cap)
        XCTAssertFalse(NoticeDismissals.read(raw, legacy: nil).contains("n0"))
    }

    // MARK: 홈 「이어서 하기 · 코스」

    func testContinueCoursePathAndTitle() {
        XCTAssertEqual(HomeContinue.path(courseId: "psalms-23"), "/library/psalms-23")
        XCTAssertEqual(HomeContinue.path(courseId: "a b"), "/library/a%20b")
        XCTAssertEqual(HomeContinue.title("  시편 묵상 "), "시편 묵상")
        XCTAssertEqual(HomeContinue.title(""), "코스")
    }

    func testUnclaimedEventCardGoesUnderShortsOthersStayAtBottom() {
        // 12-15 사용자 지시 — 받지 않은 이벤트는 쇼츠 바로 아래, 받은 이벤트·공지는 맨 아래
        var e = HomeBanner(id: "e", kind: "event", template: "event_quiz", title: "오픈", placement: BannerRules.card, event: HomeBannerEvent(code: "open_2026", claimable: true))
        XCTAssertTrue(BannerRules.cardOnTop(e))
        e.event?.claimed = try? JSONDecoder().decode(PromoClaimed.self, from: Data(#"{"label":"오픈 이벤트 월간","endsAt":"2027-01-01T00:00:00Z"}"#.utf8))
        XCTAssertNotNil(e.event?.claimed, "받은 표시를 읽었다")
        XCTAssertFalse(BannerRules.cardOnTop(e))
        XCTAssertFalse(BannerRules.cardOnTop(banner("n")))
    }

    func testContinueCourseComesRightAfterDueRow() {
        let o = HomeSection.order
        XCTAssertEqual(o.firstIndex(of: .course), o.firstIndex(of: .due).map { $0 + 1 })
        XCTAssertEqual(o.firstIndex(of: .banner), o.firstIndex(of: .deeper).map { $0 + 1 }, "배너 카드는 말씀 더 깊이 바로 뒤(안드로이드 ⑨)")
    }
}
