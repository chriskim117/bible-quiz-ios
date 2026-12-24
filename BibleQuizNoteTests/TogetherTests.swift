import XCTest
@testable import BibleQuizNote

/// 「함께」 탭 v2(2026-12-23, docs/TOGETHER-V2-API.md · docs/TOGETHER-TAB-IMPL-PLAN-20261221.md 원칙 3·7).
/// 가장 중요한 잠금: 판정이 false·오류·오프라인이면 탭 목록·경로 해석이 예전 그대로다.
final class TogetherTests: XCTestCase {
    private func data(_ s: String) -> Data { Data(s.utf8) }

    override func tearDown() {
        G3Stub.reset()
        super.tearDown()
    }

    private func stubClient() -> ApiClient {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [G3Stub.self]
        return ApiClient(origin: URL(string: "https://g3-stub.invalid")!, session: URLSession(configuration: config), warmPath: nil)
    }

    private func me(_ code: String?) -> MeResponse? {
        let json = code.map { #"{"user":{"userCode":"\#($0)","nickname":"시험"}}"# } ?? #"{"user":null}"#
        return ApiClient.decode(MeResponse.self, data(json))
    }

    // MARK: 판정 false = 지금 그대로

    func testTabsUnchangedWhenVerdictFalse() {
        XCTAssertEqual(TogetherGate.tabs(together: false), [.garden, .group, .home, .bible, .settings], "판정 false 의 탭 목록은 예전 그대로다")
        XCTAssertEqual(TogetherGate.tabs(together: true), [.garden, .group, .home, .bible, .together], "true 일 때만 마지막 탭이 「함께」")
        XCTAssertEqual(TogetherGate.tabs(together: true).count, 5)
    }

    func testStartTabArgumentKeepsOldRules() {
        XCTAssertEqual(TogetherGate.startTab(nil), .home)
        XCTAssertEqual(TogetherGate.startTab("quiz"), .home)
        XCTAssertEqual(TogetherGate.startTab("shorts"), .home)
        XCTAssertEqual(TogetherGate.startTab("stats"), .garden)
        XCTAssertEqual(TogetherGate.startTab("settings"), .settings, "UI 시험 -startTab settings 는 그대로 설정 탭")
        XCTAssertEqual(TogetherGate.startTab("garden"), .garden)
        XCTAssertEqual(TogetherGate.startTab("group"), .group)
        XCTAssertEqual(TogetherGate.startTab("bible"), .bible)
        XCTAssertEqual(TogetherGate.startTab("nope"), .home)
        XCTAssertEqual(TogetherGate.startTab("together"), .home, "판정 전에는 없는 탭 — 실행 인자로 열지 않는다")
    }

    /// 판정 false 면 resolve 는 AppRoute.of 그 자체다 — 「함께」 경로도 예전 결과(정원 첫 화면) 그대로
    func testRouteResolveEqualsOfWhenVerdictFalse() {
        let paths = [
            "/", "/?ref=AB12CD34", "/?verse=3", "/?retry=5", "/quiz", "/recite", "/bible", "/bible/43/3", "/shorts?start=45318",
            "/recover", "/group?g=abc", "/goldenbell?code=123456", "/join/ab12", "/gift/x",
            "/settings", "/settings/billing", "/settings/billing#refunds", "/settings/reports", "/login", "/login?deleted=1", "/account",
            "/account?focus=privacy", "/account/journal", "/help", "/support", "/terms", "/privacy", "/licenses", "/refund-policy",
            "/premium", "/access", "/products", "/offline", "/review-login", "/garden", "/cert", "/stats", "/journey", "/library", "/seasons",
            "/together", "/together/saved", "/together/columns/abc", "/together/authors/abc", "/together/stories/abc", "/help-settings",
            "/help-settings?tab=help", "/unknown",
        ]
        for p in paths {
            XCTAssertEqual(AppRoute.resolve(p, together: false), AppRoute.of(p), p)
        }
        XCTAssertEqual(AppRoute.of("/together"), .tab(.garden), "of(_:) 는 「함께」를 모른다 — 예전처럼 정원 첫 화면")
        XCTAssertEqual(AppRoute.of("/together/columns/abc"), .tab(.garden))
        XCTAssertEqual(AppRoute.of("/help-settings"), .tab(.garden))
        XCTAssertEqual(AppRoute.of("/settings"), .tab(.settings))
        XCTAssertEqual(AppRoute.of("/help"), .settings("/help"))
    }

    func testRouteResolveWhenVerdictTrue() {
        XCTAssertEqual(AppRoute.resolve("/together", together: true), .together("/together"))
        XCTAssertEqual(AppRoute.resolve("/together/columns/abc", together: true), .together("/together/columns/abc"))
        XCTAssertEqual(AppRoute.resolve("/help-settings", together: true), .tab(.settings))
        XCTAssertEqual(AppRoute.resolve("/help-settings?tab=help", together: true), .tab(.settings))
        XCTAssertEqual(AppRoute.resolve("/togetherness", together: true), AppRoute.of("/togetherness"), "앞머리만 같은 경로는 「함께」가 아니다")
        // 그 밖의 경로는 true 여도 예전 결과 그대로 — 설정·도움말은 RootView 가 「도움말·설정」으로 연다
        for p in ["/", "/?retry=5", "/bible/43/3", "/settings", "/help", "/login", "/account", "/support", "/settings/billing#refunds", "/garden", "/group?g=abc"] {
            XCTAssertEqual(AppRoute.resolve(p, together: true), AppRoute.of(p), p)
        }
    }

    // MARK: 판정 읽기

    func testVerdictOnlyTrueForBooleanTrue() {
        XCTAssertEqual(TogetherGate.verdict(.ok(status: 200, data: data(#"{"together":true}"#))), true)
        XCTAssertEqual(TogetherGate.verdict(.ok(status: 200, data: data(#"{"together":false}"#))), false)
        XCTAssertEqual(TogetherGate.verdict(.ok(status: 200, data: data(#"{}"#))), false, "필드가 없으면 false")
        XCTAssertEqual(TogetherGate.verdict(.ok(status: 200, data: data(#"{"together":"yes"}"#))), false, "참(Bool)이 아니면 false")
        XCTAssertEqual(TogetherGate.verdict(.ok(status: 200, data: data(#"{"together":1}"#))), false)
        XCTAssertEqual(TogetherGate.verdict(.ok(status: 200, data: data("<html>"))), false)
        XCTAssertEqual(TogetherGate.verdict(.ok(status: 200, data: data(#"{"together":true,"future":{"x":1}}"#))), true, "모르는 필드는 무시")
        XCTAssertNil(TogetherGate.verdict(.http(status: 404, error: nil)), "옛 서버 — 답 없음(화면은 false)")
        XCTAssertNil(TogetherGate.verdict(.http(status: 500, error: nil)))
        XCTAssertNil(TogetherGate.verdict(.network(message: NetworkMessages.offline)), "오프라인 — 답 없음(화면은 false)")
        XCTAssertEqual(TogetherGate.path, "/api/me/previews")
    }

    @MainActor
    func testPreviewDefaultsFalseAndGuestIsNeverAsked() async {
        G3Stub.routes["GET /api/me/previews"] = [(200, #"{"together":true}"#)]
        let preview = TogetherPreview()
        XCTAssertFalse(preview.together, "기본은 false")
        await preview.sync(me: nil, api: stubClient())
        await preview.sync(me: me(nil), api: stubClient())
        XCTAssertFalse(preview.together)
        XCTAssertEqual(G3Stub.count("GET /api/me/previews"), 0, "손님은 묻지 않는다")
    }

    @MainActor
    func testPreviewFalseOnErrorOfflineOldServerAndDeniedMember() async {
        let api = stubClient()
        let preview = TogetherPreview()
        // 옛 서버(404) → false, 메모하지 않아 다음에 다시 묻는다
        G3Stub.routes["GET /api/me/previews"] = [(404, #"{"code":"not_found"}"#), (500, "{}"), (200, "oops"), (200, #"{"together":false}"#)]
        await preview.sync(me: me("AAAA1111"), api: api)
        XCTAssertFalse(preview.together)
        await preview.sync(me: me("AAAA1111"), api: api)
        XCTAssertFalse(preview.together, "서버 오류")
        XCTAssertEqual(G3Stub.count("GET /api/me/previews"), 2, "답을 못 받은 판정은 메모하지 않는다")
        await preview.sync(me: me("AAAA1111"), api: api)
        XCTAssertFalse(preview.together, "깨진 본문은 false")
        // 200 으로 받은 답(참이 아니면 false)은 그 계정의 답이다 — 다시 묻지 않는다
        await preview.sync(me: me("AAAA1111"), api: api)
        XCTAssertEqual(G3Stub.count("GET /api/me/previews"), 3)
        XCTAssertFalse(preview.together)
    }

    @MainActor
    func testPreviewTrueIsPerAccountAndDroppedOnLogout() async {
        let api = stubClient()
        let preview = TogetherPreview()
        G3Stub.routes["GET /api/me/previews"] = [(200, #"{"together":true}"#), (200, #"{"together":false}"#)]
        await preview.sync(me: me("MD8CUBU8"), api: api)
        XCTAssertTrue(preview.together, "허용 회원만 true")
        await preview.sync(me: me("MD8CUBU8"), api: api)
        XCTAssertEqual(G3Stub.count("GET /api/me/previews"), 1, "같은 계정은 다시 묻지 않는다")
        // 다른 계정으로 바뀌면 앞 계정의 판정을 쓰지 않는다
        await preview.sync(me: me("BBBB2222"), api: api)
        XCTAssertFalse(preview.together)
        XCTAssertEqual(G3Stub.count("GET /api/me/previews"), 2)
        // 로그아웃 → 바로 false, 메모도 버린다
        G3Stub.routes["GET /api/me/previews"] = [(200, #"{"together":true}"#)]
        await preview.sync(me: me("MD8CUBU8"), api: api)
        XCTAssertTrue(preview.together)
        await preview.sync(me: me(nil), api: api)
        XCTAssertFalse(preview.together, "로그아웃하면 지금 탭으로 돌아간다")
    }

    // 마지막 「참」을 단말에 남긴다(12-24) — 앱을 켤 때 답을 기다리는 동안 예전 탭이 보였다 바뀌던 것
    @MainActor
    func testPreviewKeepsLastTrueAcrossLaunches() async {
        let api = stubClient()
        let name = "together-keep-\(UUID().uuidString)"
        let keep = UserDefaults(suiteName: name)!
        defer { keep.removePersistentDomain(forName: name) }
        G3Stub.routes["GET /api/me/previews"] = [(200, #"{"together":true}"#), (500, "{}"), (200, #"{"together":false}"#)]
        let first = TogetherPreview(keep: keep)
        XCTAssertFalse(first.together, "남긴 것이 없으면 기본은 false")
        await first.sync(me: me("MD8CUBU8"), api: api)
        XCTAssertTrue(first.together)
        XCTAssertEqual(keep.string(forKey: TogetherPreview.keepKey), "MD8CUBU8")

        // 앱을 껐다 켰다 — 요청 없이 첫 그림부터 참, 로그인 정보가 오기 전(nil)에도 그대로
        let second = TogetherPreview(keep: keep)
        XCTAssertTrue(second.together)
        await second.sync(me: nil, api: api)
        XCTAssertTrue(second.together)
        // 같은 계정으로 확인됐는데 답을 못 받았다(500) — 남긴 참을 그대로 쓴다
        await second.sync(me: me("MD8CUBU8"), api: api)
        XCTAssertTrue(second.together)
        XCTAssertEqual(keep.string(forKey: TogetherPreview.keepKey), "MD8CUBU8")

        // 서버가 아니오라고 답하면 지운다
        let third = TogetherPreview(keep: keep)
        XCTAssertTrue(third.together)
        await third.sync(me: me("MD8CUBU8"), api: api)
        XCTAssertFalse(third.together)
        XCTAssertNil(keep.string(forKey: TogetherPreview.keepKey))
    }

    @MainActor
    func testKeptTrueIsNotUsedForOtherAccountOrGuest() async {
        let api = stubClient()
        let name = "together-keep-\(UUID().uuidString)"
        let keep = UserDefaults(suiteName: name)!
        defer { keep.removePersistentDomain(forName: name) }
        keep.set("MD8CUBU8", forKey: TogetherPreview.keepKey)
        G3Stub.routes["GET /api/me/previews"] = [(500, "{}")]
        // 다른 계정 — 답을 기다리는 동안에도, 답을 못 받아도 앞 계정의 기록으로 열지 않는다
        let other = TogetherPreview(keep: keep)
        await other.sync(me: me("BBBB2222"), api: api)
        XCTAssertFalse(other.together)
        // 손님으로 확인되면(로그아웃) 바로 false 이고 남긴 것도 지운다
        let guest = TogetherPreview(keep: keep)
        XCTAssertTrue(guest.together)
        await guest.sync(me: me(nil), api: api)
        XCTAssertFalse(guest.together)
        XCTAssertNil(keep.string(forKey: TogetherPreview.keepKey))
    }

    // MARK: 경로

    func testTogetherRouteParsing() {
        XCTAssertEqual(TogetherRoute(path: "/together/columns/c_1"), .column("c_1"))
        XCTAssertEqual(TogetherRoute(path: "/together/authors/a-1"), .author("a-1"))
        XCTAssertEqual(TogetherRoute(path: "/together/stories/s1?x=1"), .story("s1"))
        XCTAssertEqual(TogetherRoute(path: "/together/series/k1"), .series("k1"))
        XCTAssertEqual(TogetherRoute(path: "/together/saved"), .saved)
        XCTAssertNil(TogetherRoute(path: "/together"), "첫 화면은 쌓을 화면이 없다")
        XCTAssertNil(TogetherRoute(path: "/together/columns"))
        XCTAssertNil(TogetherRoute(path: "/together/columns/a/b"))
        XCTAssertNil(TogetherRoute(path: "/together/unknown/x"))
        XCTAssertNil(TogetherRoute(path: "/together/columns/" + String(repeating: "a", count: 41)), "서버 id 는 40자까지")
        XCTAssertNil(TogetherRoute(path: "/settings"))
        XCTAssertTrue(TogetherRoute.owns("/together"))
        XCTAssertTrue(TogetherRoute.owns("/together/saved"))
        XCTAssertFalse(TogetherRoute.owns("/togetherness"))
        XCTAssertFalse(TogetherRoute.owns("/"))
    }

    func testApiPaths() {
        XCTAssertEqual(TogetherApi.column("abc"), "/api/together/columns/abc")
        XCTAssertEqual(TogetherApi.author("a b"), "/api/together/authors/a%20b")
        XCTAssertEqual(TogetherApi.story("s/1"), "/api/together/stories/s%2F1", "id 가 경로를 벗어나지 못한다")
        XCTAssertEqual(TogetherApi.series(category: ""), "/api/together/series")
        XCTAssertEqual(TogetherApi.series(category: "next_gen"), "/api/together/series?category=next_gen")
        XCTAssertEqual(TogetherApi.stories(series: "k1"), "/api/together/stories?series=k1")
        XCTAssertEqual(TogetherCopy.quizPath(45318), "/?retry=45318")
        XCTAssertEqual(AppRoute.of(TogetherCopy.quizPath(45318)), .quiz(.retry(verseId: 45318)), "「이 구절로 퀴즈 풀기」는 그 절 퀴즈로 간다")
        XCTAssertEqual(TogetherCopy.shareURL(.column("abc"), origin: URL(string: "https://play.biblequiznote.com")!)?.absoluteString,
                       "https://play.biblequiznote.com/together/columns/abc")
    }

    // MARK: 도움말·설정 합친 화면

    func testHelpSettingsSegments() {
        XCTAssertEqual(HelpSettings.segments.map(\.label), ["설정", "사용법"], "첫 칸은 설정")
        XCTAssertEqual(HelpSettings.startSegment(nil), HelpSettings.settings)
        XCTAssertEqual(HelpSettings.startSegment("/settings"), HelpSettings.settings)
        XCTAssertEqual(HelpSettings.startSegment("/help-settings"), HelpSettings.settings)
        XCTAssertEqual(HelpSettings.startSegment("/help-settings?tab=help"), HelpSettings.help)
        XCTAssertEqual(HelpSettings.startSegment("/help"), HelpSettings.help, "도움말 링크는 사용법 칸에 도착한다")
        XCTAssertEqual(HelpSettings.startSegment("/login?next=%2F"), HelpSettings.settings)
        XCTAssertEqual(HelpSettings.segment(for: .help), HelpSettings.help)
        for r: CommonRoute in [.support, .reports, .account, .accountPrivacy, .subscription, .billing(refunds: true), .login(deleted: false),
                               .legal(document: "terms", anchor: nil), .reviewLogin, .offline] {
            XCTAssertEqual(HelpSettings.segment(for: r), HelpSettings.settings, "\(r)")
        }
        XCTAssertEqual(TogetherCopy.helpSettings, "도움말·설정")
    }

    // MARK: 응답 디코딩 — 계약 문서의 모양, 옛 서버(새 필드 없음), 모르는 필드

    private let author = #"{"id":"a1","name":"김은혜","church":"새빛교회","denomination":"가상 교단","motto":"말씀 앞에 서는 하루","photoUrl":"https://biblequiznote.com/together/faces/a1.webp","kind":"pastor","tagline":"","keyVerseRef":"","synthetic":true}"#
    private let org = #"{"id":"o1","name":"작은손","description":"가상의 단체","officialUrl":"","donateUrl":null,"synthetic":true}"#

    func testColumnsReplyDecoding() throws {
        let card = #"{"id":"c1","title":"기다림","excerpt":"첫 문장","verseRef":"시 23:1","publishedAt":"2026-12-23T00:00:00.000Z","author":\#(author),"opened":true,"amenCount":12,"amened":false,"saved":true}"#
        let card2 = #"{"id":"c2","title":"둘째","excerpt":"","verseRef":"","publishedAt":null,"author":\#(author),"opened":false,"amenCount":0,"amened":false,"saved":false,"readCount":null}"#
        let json = #"{"authors":[\#(author)],"columns":[\#(card),\#(card2)],"popular":[\#(card2)],"nextBefore":null,"quota":{"unlimited":false,"limit":3,"remaining":2},"synthetic":true,"future":[1,2]}"#
        let r = try XCTUnwrap(ApiClient.decode(TogetherColumnsReply.self, data(json)))
        XCTAssertEqual(r.authors?.first?.byline, "새빛교회 김은혜")
        XCTAssertEqual(r.authors?.first?.isFigure, false)
        XCTAssertEqual(r.columns?.count, 2)
        XCTAssertEqual(r.columns?.first?.amenCount, 12)
        XCTAssertEqual(r.synthetic, true)
        XCTAssertTrue(TogetherCopy.beta(r.synthetic))
        XCTAssertEqual(TogetherCopy.quotaLine(r.quota), "오늘 새로 읽을 수 있는 칼럼 2편 · 무료는 하루 3편, 이미 읽은 글은 다시 읽을 수 있어요")
        XCTAssertEqual(TogetherCopy.older(r).map(\.id), [], "새 칼럼 한 편과 많이 읽은 칼럼에 나온 글은 지난 칼럼에서 뺀다")
        XCTAssertEqual(TogetherCopy.columnMeta(try XCTUnwrap(r.columns?.first)), "새빛교회 김은혜 · 12월 23일 · 읽음 · 아멘 12")

        // 옛 서버(v1) — popular·synthetic·kind 가 없다
        let old = #"{"authors":[{"id":"a1","name":"김은혜","church":"","denomination":"","motto":"","photoUrl":null}],"columns":[],"quota":{"unlimited":true,"limit":null,"remaining":null}}"#
        let o = try XCTUnwrap(ApiClient.decode(TogetherColumnsReply.self, data(old)))
        XCTAssertNil(o.popular)
        XCTAssertFalse(TogetherCopy.beta(o.synthetic), "새 필드가 없으면 베타 안내를 띄우지 않는다")
        XCTAssertNil(TogetherCopy.quotaLine(o.quota), "구독자는 한도 안내가 없다")
        XCTAssertEqual(o.authors?.first?.byline, "김은혜")
        XCTAssertNil(TogetherCopy.photoURL(o.authors?.first?.photoUrl))
        XCTAssertEqual(TogetherCopy.initial(o.authors?.first?.name), "김")
    }

    func testFiguresAndAuthorReplyDecoding() throws {
        let figures = #"{"figures":[{"id":"f1","name":"다윗","church":"","denomination":"","motto":"하나님 마음에 맞는 사람","photoUrl":"https://biblequiznote.com/together/faces/david.webp","kind":"figure","tagline":"통일 왕국 · 기원전 10세기","keyVerseRef":"삼상 16:7","synthetic":false,"storyCount":20,"keyVerse":{"id":7500,"ref":"사무엘상 16:7","text":"여호와는 중심을 보느니라"}},{"id":"f2","name":"룻","kind":"figure","storyCount":0,"keyVerse":null}]}"#
        let f = try XCTUnwrap(ApiClient.decode(TogetherFiguresReply.self, data(figures)))
        XCTAssertEqual(f.figures?.count, 2)
        XCTAssertEqual(f.figures?.first?.isFigure, true)
        XCTAssertEqual(f.figures?.first?.storyCount, 20)
        XCTAssertEqual(f.figures?.first?.keyVerse?.id, 7500)
        XCTAssertNil(f.figures?.last?.keyVerse)
        XCTAssertEqual(TogetherCopy.photoURL(f.figures?.first?.photoUrl)?.host, "biblequiznote.com")

        let reply = #"{"author":{"id":"f1","name":"다윗","kind":"figure","tagline":"통일 왕국","synthetic":false},"keyVerse":{"id":7500,"ref":"사무엘상 16:7","text":"…"},"notify":false,"columns":[{"id":"s1","title":"목동의 물맷돌","excerpt":"…","verseRef":"삼상 17:45","seq":1,"publishedAt":"2026-12-01T00:00:00Z","opened":false,"saved":false},{"id":"s2","title":"굴 속의 왕","excerpt":"…","verseRef":"삼상 24:6","seq":2,"publishedAt":null,"opened":true,"saved":true}]}"#
        let a = try XCTUnwrap(ApiClient.decode(TogetherAuthorReply.self, data(reply)))
        XCTAssertEqual(a.columns?.map(\.seq), [1, 2], "인물 이야기는 본문 순서(seq) 그대로 그린다")
        XCTAssertEqual(a.keyVerse?.ref, "사무엘상 16:7")
        XCTAssertEqual(TogetherAuthorView.meta(try XCTUnwrap(a.columns?.last), figure: true), "읽음")
        XCTAssertEqual(TogetherAuthorView.meta(try XCTUnwrap(a.columns?.first), figure: true), "이야기로 읽기 ›")
        XCTAssertNil(ApiClient.decode(TogetherAuthorReply.self, data(#"{"notify":false}"#)), "필자가 없으면 읽지 못한 것이다")
    }

    func testColumnPhaseOkLockedGoneFailed() throws {
        let pastor = #"{"column":{"id":"c1","title":"기다림","verseRef":"시 23:1","publishedAt":"2026-12-23T00:00:00Z","author":\#(author),"body":"첫 문단\n둘째 줄\n\n둘째 문단\n\n\n셋째 문단","ask":"","seq":0,"verse":{"id":14237,"ref":"시편 23:1","text":"여호와는 나의 목자시니"}},"amenCount":3,"amened":true,"saved":false,"quota":{"unlimited":false,"limit":3,"remaining":0}}"#
        guard case .ok(let ok) = TogetherColumnPhase.of(status: 200, data: data(pastor)) else { return XCTFail("200 은 본문") }
        XCTAssertEqual(ok.column.verse?.id, 14237)
        XCTAssertEqual(TogetherCopy.paragraphs(ok.column.body), ["첫 문단\n둘째 줄", "둘째 문단", "셋째 문단"])
        XCTAssertNil(TogetherCopy.ask(ok.column.ask), "빈 ask 는 칸을 그리지 않는다")
        XCTAssertEqual(TogetherCopy.quotaLine(ok.quota), "오늘 새로 읽을 수 있는 칼럼 0편 · 무료는 하루 3편, 이미 읽은 글은 다시 읽을 수 있어요")
        XCTAssertTrue(TogetherCopy.beta(ok.column.author?.synthetic), "가상의 목사님 칼럼에는 베타 안내")

        // 성경 인물 이야기 — quota null(무료), ask 있음
        let figure = #"{"column":{"id":"s1","title":"목동의 물맷돌","verseRef":"삼상 17:45","publishedAt":null,"author":{"id":"f1","name":"다윗","kind":"figure","synthetic":false},"body":"이야기","ask":" 오늘 내가 맡길 싸움은? ","seq":1,"verse":null},"amenCount":0,"amened":false,"saved":true,"quota":null}"#
        guard case .ok(let fig) = TogetherColumnPhase.of(status: 200, data: data(figure)) else { return XCTFail("인물 이야기") }
        XCTAssertEqual(fig.column.author?.isFigure, true)
        XCTAssertNil(fig.quota)
        XCTAssertNil(TogetherCopy.quotaLine(fig.quota), "인물 이야기에는 한도 문구가 없다")
        XCTAssertEqual(TogetherCopy.ask(fig.column.ask), "오늘 내가 맡길 싸움은?")
        XCTAssertNil(fig.column.verse, "구절을 못 읽으면 카드·퀴즈 단추를 그리지 않는다")
        XCTAssertFalse(TogetherCopy.beta(fig.column.author?.synthetic))

        // 402 — 제목·첫 문장만
        let locked = #"{"error":"오늘 읽을 수 있는 칼럼을 모두 읽었어요.","code":"TOGETHER_COLUMN_LIMIT","column":{"id":"c9","title":"넷째 글","verseRef":"요 3:16","publishedAt":"2026-12-23T00:00:00Z","author":\#(author),"excerpt":"첫 문장…"},"quota":{"unlimited":false,"limit":3,"remaining":0}}"#
        guard case .locked(let l) = TogetherColumnPhase.of(status: 402, data: data(locked)) else { return XCTFail("402 는 잠금") }
        XCTAssertEqual(l.code, "TOGETHER_COLUMN_LIMIT")
        XCTAssertEqual(l.column.excerpt, "첫 문장…")
        XCTAssertNil(l.column.body)
        XCTAssertEqual(TogetherCopy.lockedText(l.error), "오늘 읽을 수 있는 칼럼을 모두 읽었어요.")
        XCTAssertEqual(TogetherCopy.lockedText(" "), TogetherCopy.lockedFallback)

        XCTAssertEqual(TogetherColumnPhase.of(status: 404, data: data(#"{"error":"찾을 수 없어요","code":"not_found"}"#)), .gone)
        XCTAssertEqual(TogetherColumnPhase.of(status: 402, data: data("{}")), .failed, "본문 없는 402 는 잠금으로 그릴 수 없다")
        XCTAssertEqual(TogetherColumnPhase.of(status: 500, data: Data()), .failed)
        XCTAssertEqual(TogetherColumnPhase.of(status: 0, data: Data()), .failed, "오프라인")
        XCTAssertEqual(TogetherColumnPhase.of(status: 200, data: data("oops")), .failed)
    }

    func testSeriesStoriesAndSavedDecoding() throws {
        let series = #"{"series":[{"id":"k1","name":"산골 작은 교회","intro":"열두 명이 모이는 예배당","category":"small_church","photoUrl":"https://biblequiznote.com/together/scenes/k1.webp","org":\#(org),"storyCount":3,"latest":{"id":"t3","title":"난로가 들어왔어요","excerpt":"…","needs":"겨울 난방비\n  아이들 간식","publishedAt":"2026-12-22T00:00:00Z"}},{"id":"k2","name":"새 대상","intro":"","category":"","photoUrl":null,"org":\#(org),"storyCount":0,"latest":null}],"category":null,"synthetic":true}"#
        let s = try XCTUnwrap(ApiClient.decode(TogetherSeriesReply.self, data(series)))
        XCTAssertEqual(s.series?.count, 2)
        XCTAssertEqual(TogetherCopy.categoryLabel(s.series?.first?.category), "미자립 교회")
        XCTAssertNil(TogetherCopy.categoryLabel(s.series?.last?.category), "분류 없음")
        XCTAssertEqual(TogetherCopy.needsLine(s.series?.first?.latest?.needs), "필요한 것: 겨울 난방비 아이들 간식")
        XCTAssertNil(s.series?.last?.latest)
        XCTAssertNil(s.series?.first?.org?.donateUrl, "후원 연결은 오지 않는다")
        XCTAssertNil(TogetherCopy.photoURL(s.series?.first?.org?.officialUrl), "누리집 주소가 비면 링크를 그리지 않는다")
        XCTAssertTrue(TogetherCopy.beta(s.synthetic))

        let stories = #"{"stories":[{"id":"t3","title":"난로가 들어왔어요","photoUrl":null,"excerpt":"…","category":"small_church","needs":"","publishedAt":"2026-12-22T00:00:00Z","series":{"id":"k1","name":"산골 작은 교회"},"seriesNo":3,"org":\#(org),"prayCount":1234,"prayed":true,"saved":false}],"category":null,"series":{"id":"k1","name":"산골 작은 교회","intro":"…","category":"small_church","photoUrl":null,"org":\#(org)},"categoryCounts":{"small_church":3,"":1},"nextBefore":null,"synthetic":true}"#
        let st = try XCTUnwrap(ApiClient.decode(TogetherStoriesReply.self, data(stories)))
        XCTAssertEqual(st.series?.id, "k1")
        XCTAssertEqual(st.categoryCounts?["small_church"], 3)
        let card = try XCTUnwrap(st.stories?.first)
        XCTAssertEqual(TogetherCopy.storyHead(card), "3번째 소식 · 12월 22일")
        XCTAssertTrue(TogetherCopy.storyMeta(card).hasPrefix("함께 기도하는 사람 "))
        // 옛 서버(v1) — series·seriesNo·synthetic 가 없다
        let old = try XCTUnwrap(ApiClient.decode(TogetherStoriesReply.self, data(#"{"stories":[{"id":"t1","title":"옛 글","photoUrl":null,"excerpt":"","org":{"name":"단체"},"prayCount":0}],"categoryCounts":null}"#)))
        XCTAssertNil(old.series)
        XCTAssertNil(old.stories?.first?.seriesNo)
        XCTAssertEqual(TogetherCopy.storyHead(try XCTUnwrap(old.stories?.first)), "")

        let story = #"{"story":{"id":"t3","title":"난로가 들어왔어요","photoUrl":"https://biblequiznote.com/together/scenes/t3.webp","body":"문단 하나\n\n문단 둘","needs":"난방비","category":"small_church","publishedAt":"2026-12-22T00:00:00Z","series":{"id":"k1","name":"산골 작은 교회"},"seriesNo":3,"org":\#(org)},"prayCount":5,"prayed":false,"saved":false}"#
        guard case .ok(let one) = TogetherApi.parse(TogetherStoryReply.self, status: 200, data: data(story)) else { return XCTFail("소식 한 편") }
        XCTAssertEqual(one.story.series?.id, "k1")
        XCTAssertEqual(TogetherCopy.paragraphs(one.story.body).count, 2)
        XCTAssertTrue(TogetherCopy.beta(one.story.org?.synthetic), "가상의 단체 소식에는 베타 안내")
        XCTAssertEqual(TogetherApi.parse(TogetherStoryReply.self, status: 404, data: data("{}")), .gone)
        XCTAssertEqual(TogetherApi.parse(TogetherStoryReply.self, status: 200, data: data("{}")), .failed)
        XCTAssertEqual(TogetherApi.parse(TogetherStoryReply.self, status: 0, data: Data()), .failed)

        let saved = #"{"columns":[{"id":"c1","title":"기다림","excerpt":"…","verseRef":"시 23:1","author":\#(author)}],"stories":[{"id":"t3","title":"난로","photoUrl":null,"excerpt":"…","org":\#(org)}]}"#
        let sv = try XCTUnwrap(ApiClient.decode(TogetherSavedReply.self, data(saved)))
        XCTAssertEqual(sv.columns?.first?.author?.name, "김은혜")
        XCTAssertEqual(sv.stories?.first?.org?.name, "작은손")

        let react = try XCTUnwrap(ApiClient.decode(TogetherReactReply.self, data(#"{"ok":true,"on":true,"count":null}"#)))
        XCTAssertNil(react.count, "알림·저장은 수를 주지 않는다")
        XCTAssertEqual(ApiClient.decode(TogetherReactReply.self, data(#"{"ok":true,"on":true,"count":7}"#))?.count, 7)
    }

    // MARK: 문구 — 계약 문서의 글자 그대로

    func testBetaCopyMatchesContract() {
        XCTAssertEqual(TogetherCopy.betaBadge, "BETA")
        XCTAssertEqual(TogetherCopy.betaColumns, "베타 버전이에요. 여기 나오는 목사님·교회와 칼럼은 모두 AI로 생성된 가상의 글입니다.")
        XCTAssertEqual(TogetherCopy.betaStories, "베타 버전이에요. 여기 나오는 사연·단체·그림은 모두 AI로 생성된 가상의 글입니다. 실제 모금이 아니에요.")
        XCTAssertEqual(TogetherCopy.figureNote, "성경 본문을 바탕으로 쉽게 풀어 쓴 이야기예요.")
        XCTAssertTrue(TogetherCopy.noMoney.hasPrefix("성경 퀴즈 노트는 후원금을 받거나 전하지 않아요"))
        XCTAssertFalse(TogetherCopy.beta(nil, false))
        XCTAssertTrue(TogetherCopy.beta(nil, true))
        XCTAssertEqual(TogetherCopy.categories.map(\.key), ["", "small_church", "neighbor", "next_gen", "mission"])
        XCTAssertNil(TogetherCopy.photoURL("http://example.com/a.webp"), "https 만")
        XCTAssertNil(TogetherCopy.photoURL(""))
    }
}
