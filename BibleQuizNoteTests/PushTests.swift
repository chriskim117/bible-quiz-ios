import XCTest
@testable import BibleQuizNote

/// 푸시 계약 — 서버 app/api/push/native(GET 응답 {enabled, subscribed, state})·app/api/push DELETE({ok, removed}).
final class PushTests: XCTestCase {
    func testServerStateDecodesAndIgnoresUnknown() throws {
        let json = #"{"enabled":true,"subscribed":false,"state":"ready","futureField":1}"#.data(using: .utf8)!
        let s = try JSONDecoder().decode(PushServerState.self, from: json)
        XCTAssertEqual(s, PushServerState(enabled: true, subscribed: false, state: "ready"))
    }

    func testServerStateMissingFieldsDefault() throws {
        let s = try JSONDecoder().decode(PushServerState.self, from: "{}".data(using: .utf8)!)
        XCTAssertFalse(s.enabled)
        XCTAssertEqual(s.state, "unconfigured")
    }

    func testRemovedDecodes() throws {
        XCTAssertEqual(try JSONDecoder().decode(PushRemoved.self, from: #"{"ok":true,"removed":0}"#.data(using: .utf8)!).removed, 0)
        XCTAssertNil(try JSONDecoder().decode(PushRemoved.self, from: #"{"ok":true}"#.data(using: .utf8)!).removed)
    }

    func testTokenHexAndEndpoint() {
        let hex = PushToken.hex(Data([0x00, 0x0f, 0xab, 0xff]))
        XCTAssertEqual(hex, "000fabff")
        XCTAssertEqual(PushToken.endpoint(hex), "apns:000fabff")
        // 서버 TokenSchema 정규식(^[A-Za-z0-9_:\-]+$)을 통과하는 모양
        XCTAssertNil(PushToken.hex(Data(repeating: 0x5a, count: 32)).range(of: "[^A-Za-z0-9_:\\-]", options: .regularExpression))
    }

    func testInternalPathOnlyAppPaths() {
        XCTAssertEqual(PushPath.internalPath("/garden?verse=1"), "/garden?verse=1")
        XCTAssertEqual(PushPath.internalPath("/"), "/")
        XCTAssertNil(PushPath.internalPath("//evil.com/x"))
        XCTAssertNil(PushPath.internalPath("https://evil.com"))
        XCTAssertNil(PushPath.internalPath("/a\\b"))
        XCTAssertNil(PushPath.internalPath("/a\nb"))
        XCTAssertNil(PushPath.internalPath(nil))
    }

    func testUrlFromUserInfo() {
        XCTAssertEqual(PushPath.url(from: ["aps": ["alert": "x"], "url": "/quiz"]), "/quiz")
        XCTAssertEqual(PushPath.url(from: ["data": ["url": "/garden"]]), "/garden")
        XCTAssertNil(PushPath.url(from: ["aps": [:]]))
    }

    func testMessagesMatchAndroid() {
        var ui = PushUi(server: PushServerState(enabled: true, subscribed: true, state: "subscribed"), permission: .allowed)
        XCTAssertEqual(PushCopy.message(ui), "알림이 켜져 있어요. 물 줄 때가 되면 이 기기로 알려드려요.")
        ui.permission = .denied
        XCTAssertEqual(PushCopy.message(ui), "휴대폰에서 알림이 차단되어 이 기기로 받을 수 없어요.")
        ui.server = PushServerState(enabled: false)
        XCTAssertEqual(PushCopy.message(ui), "알림 기능이 아직 서버에 준비되지 않았어요. 준비되면 이 자리에서 켤 수 있어요.")
        ui.failed = true
        XCTAssertEqual(PushCopy.message(ui), "알림 상태를 불러오지 못했어요. 연결을 확인하고 다시 시도해 주세요.")
    }

    // 알림 기본 켜짐(2026-12-08) — 첫 실행에 한 번만, 직접 켜고 끈 기기는 묻지 않는다
    func testFirstRunAsksOnlyOnce() {
        XCTAssertTrue(PushFirstRun.shouldAsk(asked: false, enabled: false))
        XCTAssertFalse(PushFirstRun.shouldAsk(asked: true, enabled: false))
        XCTAssertFalse(PushFirstRun.shouldAsk(asked: false, enabled: true))
    }

    func testManualToggleMarksAutoAsked() {
        let d = UserDefaults.standard
        let keys = ["push.enabled", "push.autoAsked"]
        let saved = keys.map { d.object(forKey: $0) }
        defer { for (k, v) in zip(keys, saved) { d.set(v, forKey: k) } }
        PushPrefs.autoAsked = false
        PushPrefs.enabled = false
        XCTAssertTrue(PushPrefs.autoAsked)
    }
}
