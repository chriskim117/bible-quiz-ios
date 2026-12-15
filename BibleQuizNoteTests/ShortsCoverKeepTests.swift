import XCTest
@testable import BibleQuizNote

/// 홈 쇼츠 배너 — 저장한 구절을 바로 그리고, 한 번 그린 그림은 바꾸지 않는다(12-15 사용자 신고 2차, 안드로이드 ShortsCoverKeepTest)
final class ShortsCoverKeepTests: XCTestCase {
    func testKeepsShownVerse() { XCTAssertEqual(ShortsCover.keepShown(7, 9), 7) }
    func testUsesLoadedWhenNothingShown() { XCTAssertEqual(ShortsCover.keepShown(nil, 9), 9) }
    func testSavedVerseRoundTrip() {
        let d = UserDefaults(suiteName: "ShortsCoverKeepTests")!
        d.removePersistentDomain(forName: "ShortsCoverKeepTests")
        XCTAssertNil(ShortsCover.lastVerse(d))
        ShortsCover.saveVerse(31102, d)
        XCTAssertEqual(ShortsCover.lastVerse(d), 31102)
        d.removePersistentDomain(forName: "ShortsCoverKeepTests")
    }
}
