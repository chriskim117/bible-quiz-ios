import XCTest
@testable import BibleQuizNote

/// 성경 인물 줄(2026-12-28 시안 C) — 어느 쪽에 더 있는지, 화살표가 어디로 옮기는지
final class TogetherFigureStripTests: XCTestCase {
    func testEdges() {
        let first = TogetherFigureStrip.edges(offset: 0, content: 846, width: 361)
        XCTAssertFalse(first.back); XCTAssertTrue(first.next)
        let middle = TogetherFigureStrip.edges(offset: 258, content: 846, width: 361)
        XCTAssertTrue(middle.back); XCTAssertTrue(middle.next)
        let last = TogetherFigureStrip.edges(offset: 484.7, content: 846, width: 361)
        XCTAssertTrue(last.back); XCTAssertFalse(last.next)
    }

    func testContentWidth() {
        XCTAssertEqual(TogetherFigureStrip.contentWidth(10), 846)
        XCTAssertEqual(TogetherFigureStrip.contentWidth(1), 72)
        XCTAssertEqual(TogetherFigureStrip.contentWidth(0), 0)
    }

    func testEverythingFits() {
        let wide = TogetherFigureStrip.edges(offset: 0, content: 846, width: 1000)
        XCTAssertFalse(wide.back); XCTAssertFalse(wide.next)
        let unmeasured = TogetherFigureStrip.edges(offset: 0, content: 0, width: 0)
        XCTAssertFalse(unmeasured.back); XCTAssertFalse(unmeasured.next)
    }

    func testTargetStaysInside() {
        XCTAssertEqual(TogetherFigureStrip.target(offset: 0, by: 3, count: 10), 3)
        XCTAssertEqual(TogetherFigureStrip.target(offset: 258, by: 3, count: 10), 6)
        XCTAssertEqual(TogetherFigureStrip.target(offset: 258, by: -3, count: 10), 0)
        XCTAssertEqual(TogetherFigureStrip.target(offset: -20, by: -3, count: 10), 0)
        XCTAssertEqual(TogetherFigureStrip.target(offset: 860, by: 3, count: 10), 9)
        XCTAssertEqual(TogetherFigureStrip.target(offset: 0, by: 3, count: 0), 0)
    }
}
