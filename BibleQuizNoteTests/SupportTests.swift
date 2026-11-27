import XCTest
@testable import BibleQuizNote

/// 고객지원·문의 내역·설정 제보 응답 모양
@MainActor
final class SupportTests: XCTestCase {
    private let code = String(repeating: "A", count: 43)

    func testSupportCreatedDecodesWhere() throws {
        let json = #"{"id":"r1","code":"\#(code)","where":"답변은 이 화면에서 확인 코드로 볼 수 있어요."}"#
        let c = try JSONDecoder().decode(SupportCreated.self, from: Data(json.utf8))
        XCTAssertEqual(c.whereText, "답변은 이 화면에서 확인 코드로 볼 수 있어요.")
        XCTAssertTrue(SupportText.validCode(c.code))
        XCTAssertFalse(SupportText.validCode("short"))
        XCTAssertEqual(SupportText.createdNotice(c), "문의가 접수됐습니다. 답변은 이 화면에서 확인 코드로 볼 수 있어요.")
    }

    func testLookupReply() throws {
        let json = #"{"report":{"status":"received","statusLabel":"접수","reply":null,"createdAt":"2026-11-27T00:00:00.000Z"}}"#
        let r = try JSONDecoder().decode(SupportLookupReply.self, from: Data(json.utf8)).report
        XCTAssertEqual(SupportText.lookupText(r), "처리 상태: 접수\n" + SupportText.noReplyYet)
        XCTAssertEqual(SupportText.lookupText(SupportLookup(status: "resolved", statusLabel: "처리 완료", reply: "고쳤어요")), "처리 상태: 처리 완료\n고쳤어요")
    }

    func testMyReportsPage() throws {
        let json = #"{"reports":[{"id":"a","kind":"narration","status":"resolved","message":"m","reply":"답","repliedAt":"2026-11-02T00:00:00.000Z","createdAt":"2026-11-01T00:00:00.000Z"}],"total":11,"page":1,"pageSize":10}"#
        let p = try JSONDecoder().decode(MyReportsPage.self, from: Data(json.utf8))
        XCTAssertTrue(p.valid)
        XCTAssertEqual(p.pageCount, 2)
        XCTAssertEqual(SupportText.reportKinds[p.reports[0].kind], "낭독 어색")
        let empty = try JSONDecoder().decode(MyReportsPage.self, from: Data(#"{"reports":[],"total":0,"page":0,"pageSize":10}"#.utf8))
        XCTAssertTrue(empty.valid)
        XCTAssertEqual(empty.pageCount, 1)
        XCTAssertFalse(MyReportsPage(reports: [], total: 0, page: 0, pageSize: 0).valid)
    }

    func testReportReplyAndHint() throws {
        let r = try JSONDecoder().decode(UserReportReply.self, from: Data(#"{"ok":true,"userCode":"MD8CUBU8"}"#.utf8))
        XCTAssertEqual(r.ok, true)
        XCTAssertEqual(r.userCode, "MD8CUBU8")
        let guest = try JSONDecoder().decode(UserReportReply.self, from: Data(#"{"ok":true,"userCode":null}"#.utf8))
        XCTAssertNil(guest.userCode)
        let hint = SupportReportModel.clientHint()
        XCTAssertTrue(hint.hasPrefix("iOS "))
        XCTAssertLessThanOrEqual(hint.count, 200, "서버 clientHint 최대 200자")
        XCTAssertEqual(SupportReportModel.kinds.map(\.0), ["bug", "content", "payment", "idea", "etc"])
        XCTAssertEqual(SupportText.kinds.map(\.0), ["payment", "recovery", "deletion", "bug", "content", "idea", "etc"])
    }
}
