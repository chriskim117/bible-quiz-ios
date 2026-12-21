import XCTest
@testable import BibleQuizNote

/// 첫 실행 순서(2026-12-21 사용자 결정, 안드로이드 FirstRunTest 와 같은 규칙) — 문제 먼저 → 맞히면 가입, 알림은 처음 맞힌 뒤
@MainActor
final class FirstRunTests: XCTestCase {
    func testStoredValueWinsElseLegacyUserCountsAsDone() {
        XCTAssertTrue(FirstRun.initial(stored: true, legacyUser: false))
        XCTAssertFalse(FirstRun.initial(stored: false, legacyUser: true))
        XCTAssertTrue(FirstRun.initial(stored: nil, legacyUser: true))
        XCTAssertFalse(FirstRun.initial(stored: nil, legacyUser: false))
    }

    func testGuestEventScreenWaitsForFirstCorrect() {
        XCTAssertFalse(FirstRun.popupAllowed(loggedIn: false, correct: false))
        XCTAssertTrue(FirstRun.popupAllowed(loggedIn: false, correct: true))
        XCTAssertTrue(FirstRun.popupAllowed(loggedIn: true, correct: false))
    }

    func testPushAskOnlyAfterCorrectAndAllClosed() {
        XCTAssertFalse(FirstRun.pushAskReady(correct: false, introSeen: true, overlayOpen: false))
        XCTAssertFalse(FirstRun.pushAskReady(correct: true, introSeen: false, overlayOpen: false))
        XCTAssertFalse(FirstRun.pushAskReady(correct: true, introSeen: true, overlayOpen: true))
        XCTAssertTrue(FirstRun.pushAskReady(correct: true, introSeen: true, overlayOpen: false))
    }

    func testNewDeviceStartsBeforeFirstAnswerAndRecordsOnce() {
        let d = UserDefaults(suiteName: "FirstRunTests.\(UUID().uuidString)")!
        let f = FirstRun(defaults: d)
        XCTAssertFalse(f.answered); XCTAssertFalse(f.correct)
        f.record(isCorrect: false)
        XCTAssertTrue(f.answered); XCTAssertFalse(f.correct)
        f.record(isCorrect: true)
        XCTAssertTrue(f.correct)
        f.record(isCorrect: false)
        XCTAssertTrue(f.correct)
        // 다시 읽어도 그대로
        let g = FirstRun(defaults: d)
        XCTAssertTrue(g.answered); XCTAssertTrue(g.correct)
    }

    func testLegacyUserIsPastFirstRun() {
        let d = UserDefaults(suiteName: "FirstRunTests.\(UUID().uuidString)")!
        d.set(true, forKey: Onboarding.introKey)
        let f = FirstRun(defaults: d)
        XCTAssertTrue(f.answered); XCTAssertTrue(f.correct)
    }
}
