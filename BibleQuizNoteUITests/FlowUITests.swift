import XCTest

/// 실제 서버(앱 호스트)와 맞물려 화면을 끝까지 눌러 본다. 손님 한 명이 문제 하나를 풀고 성경 한 장을 읽는 것과 같다.
/// 캡처는 TEST_RUNNER_SHOTS_DIR(xcodebuild 가 SHOTS_DIR 로 넘긴다)에 PNG 로 남긴다.
final class FlowUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func shot(_ name: String) {
        let png = XCUIScreen.main.screenshot().pngRepresentation
        let att = XCTAttachment(data: png, uniformTypeIdentifier: "public.png")
        att.name = name
        att.lifetime = .keepAlways
        add(att)
        if let dir = ProcessInfo.processInfo.environment["SHOTS_DIR"], !dir.isEmpty {
            try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
            try? png.write(to: URL(fileURLWithPath: dir).appendingPathComponent("\(name).png"))
        }
    }

    func testQuizPickSubmitAndNext() {
        let app = XCUIApplication()
        app.launchArguments = ["-startTab", "quiz"]
        app.launch()

        // 빈칸마다 첫 보기를 고른다(맞고 틀림은 상관없다 — 채점 흐름만 본다)
        let first = app.buttons["quiz.choice.0.0"]
        XCTAssertTrue(first.waitForExistence(timeout: 30), "문제가 뜨지 않았다")
        var no = 0
        while app.buttons["quiz.choice.\(no).0"].exists {
            app.buttons["quiz.choice.\(no).0"].tap()
            no += 1
        }
        XCTAssertGreaterThan(no, 0)
        shot("quiz-picked")

        let submit = app.buttons["quiz.submit"]
        XCTAssertTrue(submit.isEnabled, "보기를 다 골랐는데 채점 단추가 꺼져 있다")
        submit.tap()

        XCTAssertTrue(app.descendants(matching: .any)["quiz.result"].waitForExistence(timeout: 30), "채점 결과가 뜨지 않았다")
        shot("quiz-result")

        app.buttons["quiz.next"].tap()
        XCTAssertTrue(app.buttons["quiz.choice.0.0"].waitForExistence(timeout: 30), "다음 문제가 뜨지 않았다")
    }

    func testBibleOpenGenesisOneAndNext() {
        let app = XCUIApplication()
        app.launchArguments = ["-startTab", "bible"]
        app.launch()

        let genesis = app.buttons["창세기"]
        XCTAssertTrue(genesis.waitForExistence(timeout: 30), "책 목록이 뜨지 않았다")
        genesis.tap()

        let ch1 = app.buttons["창세기 1장"]
        XCTAssertTrue(ch1.waitForExistence(timeout: 30), "장 목록이 뜨지 않았다")
        ch1.tap()

        // 절 한 줄은 번호와 본문을 하나로 읽힌다(접근성 묶음) — 본문이 들어 있는지로 찾는다
        let v1 = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "태초에 하나님이 천지를 창조하시니라")).firstMatch
        XCTAssertTrue(v1.waitForExistence(timeout: 30), "창세기 1:1 이 보이지 않는다")
        shot("bible-gen-1")

        let next = app.buttons["다음 장"]
        var swipes = 0
        while !next.isHittable && swipes < 15 { app.swipeUp(); swipes += 1 }
        next.tap()
        XCTAssertTrue(app.navigationBars["창세기 2장"].waitForExistence(timeout: 30), "다음 장으로 넘어가지 않았다")
        shot("bible-gen-2")
    }
}
