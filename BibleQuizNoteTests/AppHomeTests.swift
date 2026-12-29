import XCTest
@testable import BibleQuizNote

/// 서버가 정하는 홈 카드·문구(약속 docs/SERVER-DRIVEN-APP-CONTRACT.md §4·§5)
final class AppHomeTests: XCTestCase {
    private let origin = URL(string: "https://play.biblequiznote.com")!

    private func card(_ id: String, _ audience: AppHomeItem.Audience = .all, rollout: Int = 100, slot: AppHomeItem.Slot = .home) -> AppHomeItem {
        AppHomeItem(id: id, slot: slot, kind: .row, audience: audience, rollout: rollout, title: id, path: "/" + id)
    }
    private func own(_ b: AppHomeBuiltin, hidden: Bool = false) -> AppHomeItem {
        AppHomeItem(id: "b-" + b.rawValue, slot: .home, kind: .builtin, builtin: b, hidden: hidden)
    }
    private func ids(_ cells: [AppHomeCell]) -> [String] {
        cells.map { c in
            switch c {
            case .builtin(let b): return b.rawValue
            case .card(let i): return "+" + i.id
            }
        }
    }

    /// 목록이 비면 예전 순서 그대로 — 상식 · 신년 말씀 · 쇼츠 / 물 줄 말씀 · 코스 · 여정 · 절기
    func testEmptyListKeepsTheAppOrder() {
        let l = AppHomeRules.layout([], member: nil, dice: 0)
        XCTAssertEqual(ids(l.top), ["trivia", "newYearWord", "shorts"])
        XCTAssertEqual(ids(l.bottom), ["due", "course", "journey", "season"])
        XCTAssertEqual(Set(AppHomeBuiltin.top + AppHomeBuiltin.bottom), Set(AppHomeBuiltin.allCases))
    }

    func testOrderHideAndCards() {
        let l = AppHomeRules.layout([card("a"), own(.shorts), card("b"), card("c"), own(.trivia, hidden: true), card("d"), own(.season), own(.due), card("e")],
                                    member: true, dice: 0)
        XCTAssertEqual(ids(l.top), ["+a", "shorts", "+b", "+c", "newYearWord", "+d"], "숨긴 카드 뒤의 서버 카드는 그 자리에 남는다")
        XCTAssertEqual(ids(l.bottom), ["season", "course", "journey", "due", "+e"], "목록에 없는 카드는 제자리")
    }

    func testRepeatedBuiltinUsesTheFirst() {
        XCTAssertEqual(ids(AppHomeRules.layout([own(.shorts), own(.shorts, hidden: true)], member: nil, dice: 0).top), ["trivia", "newYearWord", "shorts"])
    }

    func testAudienceAndRollout() {
        let items = [card("all"), card("guest", .guest), card("member", .member), card("half", rollout: 50)]
        func shown(_ member: Bool?, _ dice: Int) -> [String] { items.filter { AppHomeRules.shows($0, member: member, dice: dice) }.map(\.id) }
        XCTAssertEqual(shown(nil, 0), ["all", "half"], "로그인 정보를 모르면 「모두」만")
        XCTAssertEqual(shown(false, 49), ["all", "guest", "half"])
        XCTAssertEqual(shown(true, 50), ["all", "member"])
        XCTAssertEqual(AppHomeRules.menu([card("m", slot: .menu), card("h")], member: nil, dice: 0).map(\.id), ["m"])
    }

    func testParseSkipsWhatItDoesNotKnow() throws {
        let raw = #"""
        {"items":[1,
         {"id":"ok","slot":"home","kind":"row","audience":"all","rollout":100,"title":" 제목 ","body":"","path":"/events/a"},
         {"id":"ok","slot":"home","kind":"row","audience":"all","rollout":100,"title":"겹침","path":"/b"},
         {"id":"k","slot":"home","kind":"video","audience":"all","rollout":100,"title":"x","path":"/b"},
         {"id":"s","slot":"side","kind":"row","audience":"all","rollout":100,"title":"x","path":"/b"},
         {"id":"a","slot":"home","kind":"row","audience":"vip","rollout":100,"title":"x","path":"/b"},
         {"id":"r","slot":"home","kind":"row","audience":"all","rollout":true,"title":"x","path":"/b"},
         {"id":"u","slot":"home","kind":"builtin","audience":"all","rollout":100,"builtin":"quiz"},
         {"id":"p","slot":"home","kind":"row","audience":"all","rollout":100,"title":"x","path":"https://evil.com"},
         {"id":"i","slot":"home","kind":"image","audience":"all","rollout":100,"title":"x","path":"/b"},
         {"id":"m","slot":"menu","kind":"image","audience":"all","rollout":100,"title":"x","imageUrl":"/a.png","path":"/b"},
         {"id":"g","slot":"home","kind":"image","audience":"all","rollout":100,"title":"x","imageUrl":"/a.png","path":"/b"},
         {"id":"b","slot":"home","kind":"builtin","audience":"all","rollout":100,"builtin":"due","hidden":true}]}
        """#
        let items = try XCTUnwrap(AppHomeRules.parse(Data(raw.utf8), origin: origin))
        XCTAssertEqual(items.map(\.id), ["ok", "g", "b"])
        XCTAssertEqual(items[0].title, "제목")
        XCTAssertNil(items[0].body)
        XCTAssertEqual(items[1].imageUrl?.absoluteString, "https://play.biblequiznote.com/a.png")
        XCTAssertTrue(items[2].hidden)
        for bad in ["[]", "{}", "oops"] { XCTAssertNil(AppHomeRules.parse(Data(bad.utf8), origin: origin), bad) }
    }

    /// 보통 목록과 난수는 기기에 남고, 미리 보기 목록과 깨진 응답은 남지 않는다
    @MainActor func testKeepsTheLastNormalList() throws {
        let store = try XCTUnwrap(UserDefaults(suiteName: "AppHomeTests"))
        store.removePersistentDomain(forName: "AppHomeTests")
        defer { store.removePersistentDomain(forName: "AppHomeTests") }
        func body(_ id: String) -> Data {
            Data(#"{"items":[{"id":"\#(id)","slot":"home","kind":"row","audience":"all","rollout":100,"title":"x","path":"/b"}]}"#.utf8)
        }
        let first = AppHome(store: store, version: "1.2.12")
        XCTAssertTrue((0..<100).contains(first.dice))
        first.accept(body("a"))
        first.accept(Data("<html>".utf8))
        first.accept(body("p"), preview: true)
        XCTAssertEqual(first.items.map(\.id), ["p"])
        let next = AppHome(store: store, version: "1.2.12")
        XCTAssertEqual(next.items.map(\.id), ["a"])
        XCTAssertEqual(next.dice, first.dice)
        XCTAssertEqual(AppHomeRules.requestPath(version: "1.2.12", preview: true), "/api/app-home?platform=ios&version=1.2.12&preview=1")
    }

    func testPreviewFlagIsReadApartFromTogether() {
        func ok(_ s: String) -> ApiResult { .ok(status: 200, data: Data(s.utf8)) }
        XCTAssertTrue(TogetherGate.appHome(ok(#"{"together":false,"appHome":true}"#)))
        XCTAssertFalse(TogetherGate.appHome(ok(#"{"together":true}"#)))
        XCTAssertFalse(TogetherGate.appHome(.network(message: "")))
        XCTAssertEqual(TogetherGate.verdict(ok(#"{"together":true,"appHome":"x"}"#)), true)
    }

    // MARK: 문구

    func testCopyRules() throws {
        let long = String(repeating: "가", count: 301)
        let raw = #"{"copy":{"원문":"새 글","{n}개":"개수 {n}","{n}장":"장수","긴 글":"\#(long)","빈 글":"  ","수":3},"numbers":{"freeDailyQuiz":7,"zero":0,"half":1.5,"flag":true}}"#
        let book = try XCTUnwrap(AppCopyRules.parse(Data(raw.utf8)))
        XCTAssertEqual(book.copy, ["원문": "새 글", "{n}개": "개수 {n}"])
        XCTAssertEqual(book.numbers, ["freeDailyQuiz": 7])
        for bad in ["[]", "{}", "oops"] { XCTAssertNil(AppCopyRules.parse(Data(bad.utf8)), bad) }
    }

    func testCopyBookFallsBackAndPersists() throws {
        let store = try XCTUnwrap(UserDefaults(suiteName: "AppCopyTests"))
        store.removePersistentDomain(forName: "AppCopyTests")
        defer { store.removePersistentDomain(forName: "AppCopyTests") }
        let book = AppCopyBook(store: store)
        XCTAssertEqual(book.text("원문"), "원문")
        XCTAssertNil(book.number("freeDailyQuiz"))
        XCTAssertTrue(book.accept(Data(#"{"copy":{"원문":"새 글"},"numbers":{"freeDailyQuiz":7}}"#.utf8)))
        XCTAssertFalse(book.accept(Data("<html>".utf8)))
        XCTAssertEqual(AppCopyBook(store: store).text("원문"), "새 글")
        XCTAssertEqual(AppCopyBook(store: store).number("freeDailyQuiz"), 7)
        XCTAssertEqual(bqCopy("없는 글"), "없는 글")
    }
}
