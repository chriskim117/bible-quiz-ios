import XCTest
@testable import BibleQuizNote

/// 1.2.3(2026-12-23 사용자 결정) — 오늘의 성경 상식·가입 다시 권하기·알림 사전 안내. 안드로이드 DailyTriviaTest·SignupNudgeTest·PushPrimeTest 와 같은 규칙
@MainActor
final class GrowthTests: XCTestCase {
    func testTriviaPushOpensHome() {
        XCTAssertEqual(AppRoute.of("/?trivia=1&dailyQuiz=900&new=2026-12-24"), .tab(.home))
        XCTAssertEqual(AppRoute.of("/?dailyQuiz=900&new=2026-12-24"), .quiz(.daily(verseId: 900)))
    }

    func testTriviaChoiceTones() {
        let r = TriviaResult(correct: false, answer: "여섯 규빗 한 뼘", explain: "", ref: "", verses: [], nextVerseId: nil, choice: "네 규빗")
        XCTAssertEqual(DailyTriviaStore.tone(nil, "네 규빗"), 0)
        XCTAssertEqual(DailyTriviaStore.tone(r, "여섯 규빗 한 뼘"), 1)
        XCTAssertEqual(DailyTriviaStore.tone(r, "네 규빗"), 2)
        XCTAssertEqual(DailyTriviaStore.tone(r, "열 규빗"), 3)
    }

    func testTriviaStoreKeepsOnlyToday() {
        let d = UserDefaults(suiteName: "growth-tests")!
        d.removePersistentDomain(forName: "growth-tests")
        let r = TriviaResult(correct: true, answer: "a", explain: "e", ref: "r", verses: [], nextVerseId: 1, choice: "a")
        DailyTriviaStore.save(r, date: "2026-12-24", id: "t001", defaults: d)
        DailyTriviaStore.save(r, date: "2026-12-25", id: "t002", defaults: d)
        XCTAssertNil(DailyTriviaStore.load("2026-12-24", "t001", defaults: d))
        XCTAssertEqual(DailyTriviaStore.load("2026-12-25", "t002", defaults: d), r)
    }

    func testTriviaTodayDecodesClosedSwitch() throws {
        let t = try JSONDecoder().decode(TriviaToday.self, from: Data(#"{"enabled":false}"#.utf8))
        XCTAssertFalse(t.enabled)
        XCTAssertNil(t.question)
    }

    func testSignupNudgeRules() {
        let t = "2026-12-24"
        XCTAssertFalse(SignupNudge.shouldShow(loggedIn: false, correct: true, gradedToday: 2, firstCorrectDay: t, dismissedDay: nil, today: t))
        XCTAssertTrue(SignupNudge.shouldShow(loggedIn: false, correct: true, gradedToday: 3, firstCorrectDay: t, dismissedDay: nil, today: t))
        XCTAssertTrue(SignupNudge.shouldShow(loggedIn: false, correct: true, gradedToday: 0, firstCorrectDay: "2026-12-23", dismissedDay: nil, today: t))
        XCTAssertFalse(SignupNudge.shouldShow(loggedIn: true, correct: true, gradedToday: 5, firstCorrectDay: "2026-12-20", dismissedDay: nil, today: t))
        XCTAssertFalse(SignupNudge.shouldShow(loggedIn: false, correct: false, gradedToday: 5, firstCorrectDay: nil, dismissedDay: nil, today: t))
        XCTAssertFalse(SignupNudge.shouldShow(loggedIn: false, correct: true, gradedToday: 5, firstCorrectDay: "2026-12-20", dismissedDay: t, today: t))
        XCTAssertTrue(SignupNudge.shouldShow(loggedIn: false, correct: true, gradedToday: 0, firstCorrectDay: "2026-12-20", dismissedDay: "2026-12-23", today: t))
    }

    func testSignupNudgeCountsPerKstDay() {
        let d = UserDefaults(suiteName: "growth-nudge")!
        d.removePersistentDomain(forName: "growth-nudge")
        let n = SignupNudge(defaults: d)
        n.record(isCorrect: false); n.record(isCorrect: true)
        XCTAssertFalse(n.visible(loggedIn: false, correct: true))
        n.record(isCorrect: false)
        XCTAssertTrue(n.visible(loggedIn: false, correct: true))
        n.dismissToday()
        XCTAssertFalse(n.visible(loggedIn: false, correct: true))
    }

    func testKstToday() {
        XCTAssertEqual(SignupNudge.kstToday(ISO8601DateFormatter().date(from: "2026-12-23T15:00:00Z")!), "2026-12-24")
        XCTAssertEqual(SignupNudge.kstToday(ISO8601DateFormatter().date(from: "2026-12-23T14:59:00Z")!), "2026-12-23")
    }

    func testPushPrimeOnlyBeforeSystemPrompt() {
        XCTAssertTrue(PushPrime.shouldShow(asked: false, enabled: false, notAsked: true))
        XCTAssertFalse(PushPrime.shouldShow(asked: true, enabled: false, notAsked: true))
        XCTAssertFalse(PushPrime.shouldShow(asked: false, enabled: true, notAsked: true))
        XCTAssertFalse(PushPrime.shouldShow(asked: false, enabled: false, notAsked: false)) // 이미 허용·거절된 기기는 카드 없이
        // 약속하는 시각(2026-12-26, 안드로이드 PushPrimeTest 와 같은 값)
        XCTAssertEqual(PushPrime.promise(hour: 14, minute: 44), .init(hour: 14, minute: 30, tomorrow: true, title: "내일 이 시간에 다음 말씀 문제를 보내 드릴까요?"))
        XCTAssertEqual(PushPrime.promise(hour: 21, minute: 0), .init(hour: 20, minute: 0, tomorrow: true, title: "내일 저녁 8시에 다음 말씀 문제를 보내 드릴까요?"))
        XCTAssertEqual(PushPrime.promise(hour: 0, minute: 10), .init(hour: 9, minute: 0, tomorrow: false, title: "오늘 아침 9시에 다음 말씀 문제를 보내 드릴까요?"))
    }

    /// 12-23 「어느 탭에서든 바로 묻기」 — 창은 RootView 한 자리(PushPrimeGate)에서, 처음엔 닫혀 있다
    @MainActor func testPushPrimeGateStartsClosed() {
        XCTAssertFalse(PushPrimeGate.shared.show)
    }
}
