import XCTest
@testable import BibleQuizNote

/// 앱 안 평점 요청 규칙(2026-12-15) — 안드로이드 ReviewPromptTest 와 같은 수치
final class ReviewPromptTests: XCTestCase {
    private let day: TimeInterval = 24 * 60 * 60
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)
    private func ask(_ after: TimeInterval, correct: Int, last: TimeInterval? = nil, asked: Int = 0) -> Bool {
        ReviewPromptRule.shouldAsk(now: t0.addingTimeInterval(after), firstSeen: t0, correct: correct,
                                   lastAsked: last.map { t0.addingTimeInterval($0) }, asked: asked)
    }

    func testNeedsFiveCorrect() { XCTAssertFalse(ask(10 * day, correct: 4)) }
    func testNeedsThreeDays() { XCTAssertFalse(ask(3 * day - 1, correct: 9)) }
    func testAsksAtFiveCorrectAndThreeDays() { XCTAssertTrue(ask(3 * day, correct: 5)) }
    func testWaits120DaysAfterLastAsk() {
        XCTAssertFalse(ask(200 * day, correct: 30, last: 81 * day, asked: 1))
        XCTAssertTrue(ask(201 * day, correct: 30, last: 81 * day, asked: 1))
    }
    func testNeverMoreThanThreeTimes() { XCTAssertFalse(ask(999 * day, correct: 99, last: 0, asked: 3)) }

    @MainActor func testRecordCorrectCountsAndMarksAsk() {
        let d = UserDefaults(suiteName: "ReviewPromptTests")!
        d.removePersistentDomain(forName: "ReviewPromptTests")
        for _ in 0..<4 { XCTAssertFalse(ReviewPrompt.recordCorrect(now: t0, defaults: d)) }
        // 다섯 번째 정답이지만 처음 본 날이라 아직
        XCTAssertFalse(ReviewPrompt.recordCorrect(now: t0, defaults: d))
        // 운영 스위치로 끈 동안은 세기만 하고 「요청했다」로 적지 않는다 — 다시 켜면 그때 묻는다
        XCTAssertFalse(ReviewPrompt.recordCorrect(now: t0.addingTimeInterval(3 * day), defaults: d, allowed: false))
        XCTAssertTrue(ReviewPrompt.recordCorrect(now: t0.addingTimeInterval(3 * day), defaults: d))
        // 방금 요청했으니 다음 정답은 묻지 않는다
        XCTAssertFalse(ReviewPrompt.recordCorrect(now: t0.addingTimeInterval(3 * day + 60), defaults: d))
        d.removePersistentDomain(forName: "ReviewPromptTests")
    }
}
