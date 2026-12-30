import XCTest
@testable import BibleQuizNote

/// 게시판별 알림(2026-12-30 시안 A) — 요약·요청 모양·낙관적 변경과 되돌리기, 인원 표기, 목사님 줄 폭
@MainActor
final class GroupBoardPushTests: XCTestCase {
    private func ok(_ json: String) -> ApiResult { .ok(status: 200, data: Data(json.utf8)) }
    private func status(_ push: String, id: String = "g1") -> GroupStatus {
        try! JSONDecoder().decode(GroupStatus.self, from: Data(#"{"role":"member","loggedIn":true,"group":{"id":"\#(id)","name":"셀","memberCount":2,"capacity":8\#(push)}}"#.utf8))
    }
    private let allOn = #","boardPush":{"news":true,"board":true,"prayer":true,"discussion":true,"reply":true}"#

    func testSummaryAndHeadcount() {
        XCTAssertEqual(GroupBoardPushText.summary(GroupBoardPush()), "5개 모두 받는 중")
        XCTAssertEqual(GroupBoardPushText.summary(GroupBoardPush(discussion: false)), "5개 중 4개 받는 중")
        XCTAssertEqual(GroupBoardPushText.summary(GroupBoardPush().with(GroupBoardPushText.allBoards(false))), "모두 꺼짐")
        XCTAssertEqual(GroupBoardPushText.headcount(members: 1, capacity: 8), "리더 1명 · 조원 1 / 8명")
        XCTAssertEqual(GroupBoardPushText.headcount(members: 3, capacity: nil), "리더 1명 · 조원 3명")
        XCTAssertNil(GroupBoardPush()["qt"])
    }

    func testRequestShape() {
        let req = GroupApi.makeRequest(GroupBoardPushText.path, method: "PUT", body: GroupBoardPushText.body(["prayer": false]), selected: "g7")
        XCTAssertEqual(req.httpBody.flatMap { String(data: $0, encoding: .utf8) }, #"{"boards":{"prayer":false}}"#)
        XCTAssertEqual(req.value(forHTTPHeaderField: GroupSelection.header), "g7")
    }

    func testOldServerHasNoRow() {
        let m = GroupHomeModel()
        m.status = status("")
        XCTAssertNil(m.status?.group?.boardPush)
        XCTAssertNil(m.setBoardPush(["news": false]))
    }

    func testOptimisticThenServerValue() async {
        let m = GroupHomeModel()
        m.status = status(allOn)
        var sent: [[String: Bool]] = []
        m.sendBoardPush = { sent.append($0); return self.ok(#"{"muted":false,"boards":{"news":true,"board":true,"prayer":false,"discussion":true,"reply":true}}"#) }
        let t = m.setBoardPush(["prayer": false])
        XCTAssertEqual(m.status?.group?.boardPush?.prayer, false) // 응답 전에 이미 바뀐다
        await t?.value
        XCTAssertEqual(sent, [["prayer": false]])
        XCTAssertEqual(m.status?.group?.boardPush, GroupBoardPush(prayer: false))
        XCTAssertFalse(m.boardPushFailed)
    }

    func testFailureRevertsOnlyThatBoard() async {
        let m = GroupHomeModel()
        m.status = status(allOn)
        var n = 0
        m.sendBoardPush = { _ in
            n += 1
            return n == 1 ? .http(status: 503, error: ApiError(error: "잠시 후", code: nil))
                : self.ok(#"{"boards":{"news":true,"board":false,"prayer":true,"discussion":true,"reply":true}}"#)
        }
        m.setBoardPush(["prayer": false])
        let last = m.setBoardPush(["board": false])
        await last?.value
        XCTAssertEqual(m.status?.group?.boardPush, GroupBoardPush(board: false))
        XCTAssertTrue(m.boardPushFailed)
    }

    func testTooFastIsSentAgainNotReverted() async {
        let m = GroupHomeModel()
        m.status = status(allOn)
        var n = 0
        m.sendBoardPush = { _ in
            n += 1
            return n == 1 ? .http(status: 429, error: nil) : self.ok(#"{"boards":{"news":true,"board":true,"prayer":false,"discussion":true,"reply":true}}"#)
        }
        await m.setBoardPush(["prayer": false])?.value
        XCTAssertEqual(n, 2)
        XCTAssertEqual(m.status?.group?.boardPush, GroupBoardPush(prayer: false))
        XCTAssertFalse(m.boardPushFailed)
    }

    func testAnotherGroupIsNotTouched() async {
        let m = GroupHomeModel()
        m.status = status(allOn)
        m.sendBoardPush = { _ in self.ok(#"{"boards":{"news":false,"board":false,"prayer":false,"discussion":false,"reply":false}}"#) }
        let t = m.setBoardPush(GroupBoardPushText.allBoards(false))
        m.status = status(allOn, id: "g2")
        await t?.value
        XCTAssertEqual(m.status?.group?.boardPush, GroupBoardPush())
    }

    func testPastorCellsAreWider() {
        XCTAssertEqual(TogetherFigureStrip.contentWidth(5, cell: 84), 476)
        XCTAssertEqual(TogetherFigureStrip.target(offset: 98, by: 3, count: 5, cell: 84), 4)
    }
}
