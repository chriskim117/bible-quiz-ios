import XCTest
@testable import BibleQuizNote

/// 12-10 — 게시판 「(글 수) N」 판정·작성 시각·제보 감사 문구·App Store 버전 비교·예수님 선화 경로
final class BoardBadgeUpdateTests: XCTestCase {
    private let now = GroupDate.instant("2026-12-10T12:00:00.000Z")!

    // 웹 components/group/board-unread.ts isBoardUnread 와 같은 사례
    func testUnreadRule() {
        XCTAssertFalse(GroupBoardUnread.isUnread(latestOtherAt: nil, lastRead: nil, now: now))
        XCTAssertTrue(GroupBoardUnread.isUnread(latestOtherAt: "2026-12-10T11:00:00.000Z", lastRead: "2026-12-10T10:00:00.000Z", now: now))
        XCTAssertFalse(GroupBoardUnread.isUnread(latestOtherAt: "2026-12-10T10:00:00.000Z", lastRead: "2026-12-10T10:00:00.000Z", now: now))
        XCTAssertFalse(GroupBoardUnread.isUnread(latestOtherAt: "2026-12-09T10:00:00.000Z", lastRead: "2026-12-10T10:00:00.000Z", now: now))
        // 기록 없음 — 3일 안이면 새 글, 넘으면 아님
        XCTAssertTrue(GroupBoardUnread.isUnread(latestOtherAt: "2026-12-08T12:00:00.000Z", lastRead: nil, now: now))
        XCTAssertFalse(GroupBoardUnread.isUnread(latestOtherAt: "2026-12-06T12:00:00.000Z", lastRead: nil, now: now))
        XCTAssertEqual(GroupBoardUnread.readKey(groupId: "g1", board: "news"), "bq_board_read:g1:news")
        XCTAssertEqual(GroupBoardUnread.keys, ["board", "news", "qt", "discussion", "prayer"])
    }

    func testSummaryDecodes() throws {
        let json = #"{"group":true,"groupId":"g1","boards":{"board":{"count":12,"latestOtherAt":"2026-12-10T05:00:00.000Z"},"news":{"count":0,"latestOtherAt":null}}}"#
        let r = try JSONDecoder().decode(GroupBoardSummaryReply.self, from: Data(json.utf8))
        XCTAssertEqual(r.boards?["board"]?.count, 12)
        XCTAssertNil(r.boards?["news"]?.latestOtherAt)
    }

    func testPostTimeIsKstWithMinutes() {
        XCTAssertEqual(GroupDate.postTime("2026-12-10T05:05:00.000Z"), "2026년 12월 10일 14:05")
        XCTAssertEqual(GroupDate.postTime("2026-12-10T15:30:00.000Z"), "2026년 12월 11일 00:30")
        XCTAssertEqual(GroupDate.postTime(nil), "")
    }

    func testReportCopy() {
        XCTAssertEqual(ReportCopy.rewardHint, "로그인한 채 오류를 제보하면 감사의 뜻으로 3000 달란트를 드려요 (하루 1번)")
        XCTAssertEqual(ReportCopy.rewardLine(3000), "감사의 뜻으로 3,000 달란트를 드렸어요 🎁")
        let r = try? JSONDecoder().decode(UserReportReply.self, from: Data(#"{"ok":true,"userCode":"AB","reward":3000}"#.utf8))
        XCTAssertEqual(r?.reward, 3000)
    }

    func testVersionCompare() {
        XCTAssertTrue(AppStoreVersion.isNewer("1.1.32", than: "1.1.31"))
        XCTAssertTrue(AppStoreVersion.isNewer("1.2", than: "1.1.9"))
        XCTAssertTrue(AppStoreVersion.isNewer("1.1.10", than: "1.1.9"))
        XCTAssertFalse(AppStoreVersion.isNewer("1.1.31", than: "1.1.31"))
        XCTAssertFalse(AppStoreVersion.isNewer("1.1", than: "1.1.0"))
        // 심사 중 빌드는 공개판보다 높다 — 덮개가 뜨지 않는다
        XCTAssertFalse(AppStoreVersion.isNewer("1.1.30", than: "1.1.31"))
    }

    @MainActor func testUpdateURL() throws {
        let newer = try JSONDecoder().decode(AppStoreVersion.Lookup.self, from: Data(#"{"resultCount":1,"results":[{"version":"1.1.40","trackId":123}]}"#.utf8))
        XCTAssertEqual(AppStoreVersion.updateURL(newer, current: "1.1.31")?.absoluteString, "itms-apps://itunes.apple.com/app/id123")
        let same = try JSONDecoder().decode(AppStoreVersion.Lookup.self, from: Data(#"{"resultCount":1,"results":[{"version":"1.1.31","trackViewUrl":"https://apps.apple.com/kr/app/x/id1"}]}"#.utf8))
        XCTAssertNil(AppStoreVersion.updateURL(same, current: "1.1.31"))
        let empty = try JSONDecoder().decode(AppStoreVersion.Lookup.self, from: Data(#"{"resultCount":0,"results":[]}"#.utf8))
        XCTAssertNil(AppStoreVersion.updateURL(empty, current: "1.1.31"))
        XCTAssertTrue(AppStoreVersion.lookupURL(bundleId: "com.biblequiznote.app")!.absoluteString.contains("bundleId=com.biblequiznote.app&country=kr"))
        XCTAssertTrue(AppStoreUpdate.suppressed(arguments: ["app", "-startTab", "quiz"]))
        XCTAssertFalse(AppStoreUpdate.suppressed(arguments: ["app"]))
    }

    func testJesusPathsParse() {
        XCTAssertEqual(JesusArt.segments("M48 60 L48 76.5"), [.move(CGPoint(x: 48, y: 60)), .line(CGPoint(x: 48, y: 76.5))])
        XCTAssertEqual(JesusArt.segments("M33 9 L33 15 M30 12 L36 12").count, 4)
        XCTAssertEqual(JesusArt.segments(JesusArt.strokes[11]).last, .close)
        for d in JesusArt.strokes + [JesusArt.thin, JesusArt.sparkles] {
            XCTAssertGreaterThanOrEqual(JesusArt.segments(d).count, 2, d)
        }
        // 얼굴 윤곽은 viewBox 96 안에 있다(끝점 기준 37~59)
        let pts = JesusArt.segments(JesusArt.strokes[3]).compactMap { s -> CGFloat? in
            switch s { case .move(let p), .line(let p): return p.x; case .curve(let p, _, _): return p.x; case .close: return nil }
        }
        XCTAssertEqual(pts.min(), 37)
        XCTAssertEqual(pts.max(), 59)
        XCTAssertFalse(JesusArt.path(JesusArt.strokes[3], scale: 1).cgPath.isEmpty)
    }
}
