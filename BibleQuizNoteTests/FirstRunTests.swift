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

    // 2026-12-26 「정답 뒤 창 정리」 — 첫 정답 뒤에는 알림 안내 하나만, 이벤트·팝업은 세 번째 답 뒤
    func testGuestEventScreenWaitsForThirdAnswer() {
        XCTAssertFalse(FirstRun.popupAllowed(loggedIn: false, correct: true, graded: 1))
        XCTAssertFalse(FirstRun.popupAllowed(loggedIn: false, correct: true, graded: 2))
        XCTAssertTrue(FirstRun.popupAllowed(loggedIn: false, correct: true, graded: 3))
        XCTAssertFalse(FirstRun.popupAllowed(loggedIn: false, correct: false, graded: 3))
        XCTAssertTrue(FirstRun.popupAllowed(loggedIn: true, correct: false, graded: 0))
        XCTAssertEqual(FirstRun.initialGraded(stored: nil, correct: true), FirstRun.popupAfter, "이 판 전에 맞힌 기기는 다 센 것으로")
        XCTAssertEqual(FirstRun.initialGraded(stored: nil, correct: false), 0)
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
        XCTAssertEqual(f.graded, 3); XCTAssertEqual(g.graded, 3)
    }

    /// 홈 첫 화면 덜어내기(2026-12-24) — 아직 채점받지 않은 손님에게만 모드 전환·출제 범위를 숨긴다
    func testQuizControlsHiddenOnlyForGuestBeforeFirstGrade() {
        XCTAssertFalse(FirstRun.quizControlsVisible(loggedIn: false, answered: false, hasEntry: false, recite: false), "첫 실행 손님 — 문제 먼저")
        XCTAssertTrue(FirstRun.quizControlsVisible(loggedIn: false, answered: true, hasEntry: false, recite: false), "첫 채점 뒤에는 보인다")
        XCTAssertTrue(FirstRun.quizControlsVisible(loggedIn: true, answered: false, hasEntry: false, recite: false), "회원은 늘 보인다")
        XCTAssertTrue(FirstRun.quizControlsVisible(loggedIn: false, answered: false, hasEntry: true, recite: false), "절을 집어 들어온 깊은 링크는 숨기지 않는다")
        XCTAssertTrue(FirstRun.quizControlsVisible(loggedIn: false, answered: false, hasEntry: false, recite: true), "암송 모드로 열린 화면은 숨기지 않는다")
        XCTAssertEqual(QuizView.modeItems.map { $0.id }, ["quiz", "recite"])
        XCTAssertEqual(QuizView.modeItems.map { $0.label }, ["빈칸 퀴즈", "암송 모드"])
    }

    /// 저장값은 Bool 로도, 실행 인자가 넣는 글자(「YES」)로도 읽힌다 — UI 시험이 -firstRun.answered YES 로 첫 채점을 지난 기기를 만든다
    func testStoredReadsBoolAndArgumentString() {
        let d = UserDefaults(suiteName: "FirstRunTests.\(UUID().uuidString)")!
        XCTAssertNil(FirstRun.stored(d, FirstRun.answeredKey))
        d.set(false, forKey: FirstRun.answeredKey)
        XCTAssertEqual(FirstRun.stored(d, FirstRun.answeredKey), false)
        d.set("YES", forKey: FirstRun.answeredKey)
        XCTAssertEqual(FirstRun.stored(d, FirstRun.answeredKey), true)
        XCTAssertTrue(FirstRun(defaults: d).answered)
    }

    func testLegacyUserIsPastFirstRun() {
        let d = UserDefaults(suiteName: "FirstRunTests.\(UUID().uuidString)")!
        d.set(true, forKey: Onboarding.introKey)
        let f = FirstRun(defaults: d)
        XCTAssertTrue(f.answered); XCTAssertTrue(f.correct)
    }
}
