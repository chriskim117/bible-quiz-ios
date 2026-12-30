import XCTest

/// 검증 브랜치 전용(2026-12-30) — 「게시판 알림」 스위치를 실제로 누르고, 앱을 완전히 껐다 켜도 남는지 본다
final class BoardPushTapUITests: XCTestCase {
    private let ids = ["news", "board", "prayer", "discussion", "reply"]
    override func setUp() { continueAfterFailure = false }

    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-onboarded", "YES", "-uiFixture", "member", "-startTab", "group"]
        app.launch()
        return app
    }
    private func sw(_ app: XCUIApplication, _ id: String) -> XCUIElement { app.switches["group.boardPush.\(id)"].firstMatch }
    private func tap(_ app: XCUIApplication, _ id: String) {
        sw(app, id).coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
    }
    private func expect(_ app: XCUIApplication, _ want: [String: String], _ why: String) {
        for (id, v) in want {
            let e = expectation(for: NSPredicate(format: "value == %@", v), evaluatedWith: sw(app, id))
            XCTAssertEqual(XCTWaiter.wait(for: [e], timeout: 6), .completed, "\(why): \(id) 값이 \(String(describing: sw(app, id).value))")
        }
    }
    private func openSheet(_ app: XCUIApplication, _ summary: String) {
        let row = app.buttons["group.boardPush"]
        XCTAssertTrue(row.waitForExistence(timeout: 30), "줄이 없다")
        let e = expectation(for: NSPredicate(format: "label CONTAINS %@", summary), evaluatedWith: row)
        XCTAssertEqual(XCTWaiter.wait(for: [e], timeout: 10), .completed, "요약: \(row.label)")
        for _ in 0..<4 where !row.isHittable { app.swipeUp() }
        row.tap()
        XCTAssertTrue(sw(app, "all").waitForExistence(timeout: 8), "창이 열리지 않았다")
        sleep(1)
    }
    private func all(_ v: String) -> [String: String] { Dictionary(uniqueKeysWithValues: (ids + ["all"]).map { ($0, v) }) }

    func testTapPersistsAcrossRelaunch() {
        var app = launch()
        openSheet(app, "개")
        // 앞 시험이 남긴 값과 무관하게 시작 — 모두 켠다
        if sw(app, "all").value as? String == "0" { tap(app, "all") }
        expect(app, all("1"), "모두 켜기")
        tap(app, "prayer")
        expect(app, ["prayer": "0", "all": "0", "news": "1", "board": "1", "discussion": "1", "reply": "1"], "하나 끄기")
        sleep(2) // 저장이 끝난 뒤에도 그대로인가(실패하면 되돌아온다)
        expect(app, ["prayer": "0"], "저장 뒤")
        XCTAssertFalse(app.staticTexts["group.boardPush.failed"].exists, "저장 실패 문구")
        app.buttons["group.boardPush.close"].tap()
        app.terminate()

        app = launch()
        openSheet(app, "5개 중 4개 받는 중")
        expect(app, ["prayer": "0", "all": "0", "news": "1"], "껐다 켠 뒤")
        tap(app, "all"); expect(app, all("1"), "모두 켜기 2")
        sleep(1)
        tap(app, "all"); expect(app, all("0"), "모두 끄기")
        sleep(1)
        app.terminate()

        app = launch()
        openSheet(app, "모두 꺼짐")
        expect(app, all("0"), "모두 끈 뒤 껐다 켬")
        // 두 칸을 빠르게 이어 누르기
        tap(app, "news"); tap(app, "reply")
        expect(app, ["news": "1", "reply": "1", "board": "0", "all": "0"], "이어 누르기")
        sleep(2)
        tap(app, "all"); expect(app, all("1"), "원래대로")
        sleep(1)
        XCTAssertFalse(app.staticTexts["group.boardPush.failed"].exists, "저장 실패 문구")
        app.buttons["group.boardPush.close"].tap()
        let row = app.buttons["group.boardPush"]
        XCTAssertTrue(row.waitForExistence(timeout: 5) && row.label.contains("5개 모두 받는 중"), row.label)
    }
}
