import XCTest
@testable import BibleQuizNote

/// 공유 게시판 링크 나누기 — 웹 lib/linkify.test.ts·안드 NewsLinksTest 와 같은 사례(2026-12-09)
final class NewsLinksTests: XCTestCase {
    func testSplitsTextAndLinkAndDropsTrailingPeriod() {
        XCTAssertEqual(NewsLinks.split("영상 https://youtu.be/abc. 같이 봐요"), [
            .init(text: "영상 ", href: nil), .init(text: "https://youtu.be/abc", href: "https://youtu.be/abc"), .init(text: ". 같이 봐요", href: nil)])
    }
    func testWwwOpensAsHttps() { XCTAssertEqual(NewsLinks.split("www.a.org").first, .init(text: "www.a.org", href: "https://www.a.org")) }
    func testJavascriptIsNotALink() { XCTAssertEqual(NewsLinks.split("javascript:alert(1)"), [.init(text: "javascript:alert(1)", href: nil)]) }
    func testPlainTextIsOnePart() { XCTAssertEqual(NewsLinks.split("오늘 말씀"), [.init(text: "오늘 말씀", href: nil)]) }
    func testAttributedMarksLinkOnly() {
        let a = NewsLinks.attributed("보기 https://a.org")
        XCTAssertEqual(a.runs.compactMap { $0.link }.count, 1)
    }
}
