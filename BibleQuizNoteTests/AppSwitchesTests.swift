import XCTest
@testable import BibleQuizNote

/// 앱 운영 스위치 — 사례 파일은 서버(lib/app-switches.test.ts)·안드로이드(AppSwitchesTest)와 같은 것
final class AppSwitchesTests: XCTestCase {
    private func fixture() throws -> Data {
        try Data(contentsOf: XCTUnwrap(Bundle(for: AppSwitchesTests.self).url(forResource: "AppSwitchCases", withExtension: "json")))
    }

    func testSharedCases() throws {
        let data = try fixture()
        let rules = try XCTUnwrap(AppSwitchRules.parse(data))
        let root = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let cases = try XCTUnwrap(root["cases"] as? [[String: Any]])
        XCTAssertGreaterThanOrEqual(cases.count, 13)
        for c in cases {
            let hit = AppSwitchRules.match(rules, key: c["key"] as! String, platform: c["platform"] as! String, version: c["version"] as! String)
            XCTAssertEqual(hit != nil, c["off"] as! Bool, c["name"] as! String)
        }
    }

    func testBrokenBodyIsNotAnEmptyList() {
        for raw in ["[]", "{}", #"{"rules":"x"}"#, "oops"] { XCTAssertNil(AppSwitchRules.parse(Data(raw.utf8)), raw) }
        XCTAssertEqual(AppSwitchRules.parse(Data(#"{"rules":[]}"#.utf8)), [])
        XCTAssertEqual(AppSwitchRules.parse(Data(#"{"rules":[1,{"key":3},{"key":"shorts","platform":"ios"}]}"#.utf8))?.map(\.key), ["shorts"])
    }

    /// 읽은 목록은 기기에 남고, 깨진 응답은 그것을 지우지 못한다
    @MainActor func testKeepsLastGoodList() throws {
        let store = try XCTUnwrap(UserDefaults(suiteName: "AppSwitchesTests"))
        store.removePersistentDomain(forName: "AppSwitchesTests")
        defer { store.removePersistentDomain(forName: "AppSwitchesTests") }
        let first = AppSwitches(store: store, version: "1.2.12")
        XCTAssertTrue(first.isOn("shorts"))
        first.accept(Data(#"{"rules":[{"key":"shorts","platform":"ios","minVersion":null,"maxVersion":"1.2.12","message":"고치는 중"}]}"#.utf8))
        XCTAssertEqual(first.off("shorts")?.message, "고치는 중")
        first.accept(Data("<html>".utf8))
        XCTAssertFalse(first.isOn("shorts"))
        XCTAssertFalse(AppSwitches(store: store, version: "1.2.12").isOn("shorts"))
        XCTAssertTrue(AppSwitches(store: store, version: "1.2.13").isOn("shorts"))
        first.accept(Data(#"{"rules":[]}"#.utf8))
        XCTAssertTrue(AppSwitches(store: store, version: "1.2.12").isOn("shorts"))
    }

    /// 「웹으로」(약속 §3) — 없거나 틀린 web 은 빈 것, 표에 없는 열쇠는 버리고, 끈 것이 이긴다. 옛 저장값(web 없음)도 그대로 읽는다
    @MainActor func testWebList() throws {
        let store = try XCTUnwrap(UserDefaults(suiteName: "AppSwitchesWebTests"))
        store.removePersistentDomain(forName: "AppSwitchesWebTests")
        defer { store.removePersistentDomain(forName: "AppSwitchesWebTests") }
        store.set(Data(#"{"rules":[{"key":"shorts","platform":"ios"}]}"#.utf8), forKey: AppSwitches.storeKey)
        let s = AppSwitches(store: store, version: "1.2.12")
        XCTAssertFalse(s.isOn("shorts"))
        XCTAssertEqual(s.web, [])
        s.accept(Data(#"{"rules":[{"key":"cert","platform":"ios"}],"web":[{"key":"garden","platform":"ios"},{"key":"cert","platform":"ios"},{"key":"shorts","platform":"ios"},{"key":"group","platform":"android"},7]}"#.utf8))
        XCTAssertTrue(s.isWeb("garden"))
        XCTAssertFalse(s.isWeb("cert"), "끈 것이 이긴다")
        XCTAssertFalse(s.isWeb("shorts"), "웹 주소가 없는 기능은 돌리지 않는다")
        XCTAssertFalse(s.isWeb("group"))
        XCTAssertTrue(AppSwitches(store: store, version: "1.2.12").isWeb("garden"), "기기에 남는다")
        s.accept(Data(#"{"rules":[],"web":"x"}"#.utf8))
        XCTAssertEqual(s.web, [])
    }
}
