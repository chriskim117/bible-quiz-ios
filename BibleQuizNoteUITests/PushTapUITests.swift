import XCTest

/// 검증 전용 브랜치 시험(2026-12-28, 출시하지 않는다) — 기기 알림(서버와 같은 url)을 눌러 퀴즈가 뜨는지.
/// 알림은 앱의 시험 전용 코드(-testNotify quiz|trivia)가 15초마다 띄운다 — 누른 뒤는 실제 알림과 같은 didReceive 다.
final class PushTapUITests: XCTestCase {
    private let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
    override func setUp() { continueAfterFailure = false }

    private func shot(_ name: String) {
        let att = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        att.name = name; att.lifetime = .keepAlways
        add(att)
    }

    private func launch(_ tab: String, _ kind: String = "quiz") -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-startTab", tab, "-onboarded", "YES", "-testNotify", kind]
        app.launch()
        for label in ["Allow", "허용"] {
            let b = springboard.alerts.buttons[label]
            if b.waitForExistence(timeout: 6) { b.tap(); break }
        }
        return app
    }

    private func tapBanner(_ title: String, _ name: String) {
        let hit = springboard.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", title)).firstMatch
        let end = Date().addingTimeInterval(90)
        while Date() < end {
            if hit.waitForExistence(timeout: 5), hit.isHittable { shot("\(name)-banner"); hit.tap(); return }
        }
        shot("\(name)-no-banner")
        XCTFail("\(name): 알림 배너를 누르지 못했다")
    }

    private func assertQuiz(_ app: XCUIApplication, _ name: String, inView: Bool) {
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 30), "\(name): 앱이 앞으로 오지 않았다")
        let start = app.buttons["onboarding.intro.start"]
        if start.waitForExistence(timeout: 3) { start.tap() }
        let home = app.tabBars.buttons["홈"]
        XCTAssertTrue(home.waitForExistence(timeout: 20))
        let sel = expectation(for: NSPredicate(format: "isSelected == true"), evaluatedWith: home)
        wait(for: [sel], timeout: 20)
        // 보기는 LazyVGrid 라 화면 밖이면 만들어지지 않는다 — 문제 카드(출처)가 뜬 것을 먼저 보고, 보기까지 내려가 본다
        let ref = app.descendants(matching: .any)["quiz.reference"]
        let ok = ref.waitForExistence(timeout: 40)
        shot("\(name)-after")
        XCTAssertTrue(ok, "\(name): 알림을 누른 뒤 문제가 뜨지 않았다")
        print("PUSHTAP \(name) reference=\(ref.label)")
        let choice = app.buttons["quiz.choice.0.0"]
        var n = 0
        while !choice.exists && n < 6 { app.swipeUp(velocity: .slow); n += 1 }
        shot("\(name)-choices")
        XCTAssertTrue(choice.waitForExistence(timeout: 5), "\(name): 보기가 없다")
        XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "문제를 준비하고 있어요")).firstMatch.exists, "\(name): 로딩이 남아 있다")
    }

    func test1OtherTabHomeNeverSeen() {
        let app = launch("bible")
        XCTAssertTrue(app.buttons["창세기"].waitForExistence(timeout: 30))
        tapBanner("알림시험", "bible-first"); assertQuiz(app, "bible-first", inView: true)
    }

    func test2OtherTabAfterHome() {
        let app = launch("home")
        let before = app.descendants(matching: .any)["quiz.reference"]
        XCTAssertTrue(before.waitForExistence(timeout: 40), "홈 첫 문제")
        print("PUSHTAP before=\(before.label)")
        app.tabBars.buttons["모임"].tap()
        tapBanner("알림시험", "home-then-group"); assertQuiz(app, "home-then-group", inView: true)
    }

    func test3Background() {
        let app = launch("garden")
        XCTAssertTrue(app.staticTexts["garden.title"].waitForExistence(timeout: 30))
        XCUIDevice.shared.press(.home)
        tapBanner("알림시험", "background"); assertQuiz(app, "background", inView: true)
    }

    func test4Terminated() {
        let app = launch("bible")
        XCTAssertTrue(app.buttons["창세기"].waitForExistence(timeout: 30))
        app.terminate()
        tapBanner("알림시험", "terminated"); assertQuiz(app, "terminated", inView: true)
    }

    func test5TriviaPushOtherTab() {
        let app = launch("bible", "trivia")
        XCTAssertTrue(app.buttons["창세기"].waitForExistence(timeout: 30))
        tapBanner("알림시험", "trivia"); assertQuiz(app, "trivia", inView: false)
    }
}
