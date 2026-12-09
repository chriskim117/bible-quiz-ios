import XCTest
@testable import BibleQuizNote

/// 사용자 차단(App Store 1.2) — 계약 docs/USER-BLOCK-DESIGN-20261130.md: 요청 모양·오류 처리·남의 글에만 단추·목록·풀기
@MainActor
final class UserBlockTests: XCTestCase {
    final class Fake {
        var calls: [(method: String, path: String, body: [String: String]?)] = []
        var replies: [String: ApiResult] = [:]
        var client: UserBlockClient {
            UserBlockClient { method, path, body in
                await MainActor.run {
                    self.calls.append((method, path, body as? [String: String]))
                    return self.replies["\(method) \(path)"] ?? .network(message: NetworkMessages.offline)
                }
            }
        }
    }

    private func ok(_ json: String) -> ApiResult { .ok(status: 200, data: Data(json.utf8)) }
    private func http(_ s: Int, code: String? = nil, error: String? = nil) -> ApiResult { .http(status: s, error: ApiError(error: error, code: code)) }

    func testRequestShapeForNotesAndGroupPosts() async {
        let f = Fake()
        f.replies["POST /api/blocks"] = ok(#"{"ok":true,"id":"b1"}"#)
        let a = await f.client.block(.note("n1"))
        let b = await f.client.block(.comment("c1"))
        XCTAssertEqual(a, .blocked)
        XCTAssertEqual(b, .blocked)
        XCTAssertEqual(f.calls.map(\.method), ["POST", "POST"])
        XCTAssertEqual(f.calls.map(\.path), ["/api/blocks", "/api/blocks"])
        XCTAssertEqual(f.calls[0].body, ["noteId": "n1"])
        XCTAssertEqual(f.calls[1].body, ["commentId": "c1"])
    }

    func testErrorsKeepTheServerSentenceAndLoginNeedsItsOwnLine() async {
        let f = Fake()
        f.replies["POST /api/blocks"] = http(401, code: "LOGIN_REQUIRED", error: "로그인이 필요해요")
        let login = await f.client.block(.note("n1"))
        XCTAssertEqual(login, .loginRequired)
        XCTAssertEqual(UserBlockRules.noteOutcome(login).error, "차단하려면 로그인이 필요해요")

        f.replies["POST /api/blocks"] = http(400, code: "SELF", error: "내 글은 차단할 수 없어요")
        let selfBlock = await f.client.block(.note("n1"))
        XCTAssertEqual(selfBlock, .failed("내 글은 차단할 수 없어요"))
        XCTAssertEqual(UserBlockRules.noteOutcome(selfBlock).error, "내 글은 차단할 수 없어요")

        f.replies["POST /api/blocks"] = http(409, code: "BLOCK_LIMIT")
        let limit = await f.client.block(.comment("c1"))
        XCTAssertEqual(limit, .failed(UserBlockText.failed), "문구가 없으면 대체 문구")

        f.replies["POST /api/blocks"] = http(404) // 서버 배포 전(라우트 없음)
        let missing = await f.client.block(.comment("c1"))
        XCTAssertEqual(missing, .failed(UserBlockText.failed))

        f.replies["POST /api/blocks"] = nil
        let off = await f.client.block(.comment("c1"))
        XCTAssertEqual(off, .offline(NetworkMessages.offline))

        XCTAssertEqual(UserBlockRules.noteOutcome(.blocked).notice, UserBlockText.done)
        XCTAssertNil(UserBlockRules.noteOutcome(.blocked).error)
    }

    func testGroupFallsBackToHidingOnThisDeviceOnlyWhenTheServerFails() {
        let done = UserBlockRules.groupOutcome(.blocked)
        XCTAssertEqual(done.notice, "차단했어요. 설정 › 차단한 사용자에서 풀 수 있어요.")
        XCTAssertFalse(done.hideLocally)
        XCTAssertTrue(done.reload, "성공하면 목록을 다시 읽는다(서버가 거른다)")
        for r: UserBlockResult in [.loginRequired, .failed(UserBlockText.failed)] {
            let o = UserBlockRules.groupOutcome(r)
            XCTAssertTrue(o.hideLocally)
            XCTAssertFalse(o.reload)
        }
        // 안드로이드 GroupBoard.block 과 같은 문구(2026-12-09 동등화) — 손님은 로그인 안내 + 이 기기에서만 가림
        XCTAssertEqual(UserBlockRules.groupOutcome(.loginRequired).notice, "차단하려면 로그인이 필요해요 — 지금은 이 기기에서만 가렸어요.")
        XCTAssertEqual(UserBlockRules.groupOutcome(.failed(UserBlockText.failed)).notice, "차단하지 못해 이 기기에서만 가렸어요.")
        XCTAssertEqual(UserBlockRules.groupOutcome(.failed("차단은 500명까지예요")).notice, "차단은 500명까지예요")
        XCTAssertEqual(UserBlockRules.groupOutcome(.offline("x")).notice, "연결이 끊겨 이 기기에서만 가렸어요.")
    }

    func testButtonOnlyOnOtherPeoplesPosts() throws {
        XCTAssertTrue(UserBlockRules.canBlock(note: VerseNote(id: "n", nickname: "a", content: "c")))
        XCTAssertTrue(UserBlockRules.canBlock(note: VerseNote(id: "n", nickname: "a", content: "c", mine: false)))
        XCTAssertFalse(UserBlockRules.canBlock(note: VerseNote(id: "n", nickname: "a", content: "c", mine: true)))
        let theirs = try XCTUnwrap(ApiClient.decode(GroupComment.self, Data(#"{"id":"c1","kind":"note","content":"x","authorCode":"AAA111","mine":false}"#.utf8)))
        let mine = try XCTUnwrap(ApiClient.decode(GroupComment.self, Data(#"{"id":"c2","kind":"note","content":"x","authorCode":"ME1","mine":true}"#.utf8)))
        XCTAssertTrue(UserBlockRules.canBlock(comment: theirs))
        XCTAssertFalse(UserBlockRules.canBlock(comment: mine))
        XCTAssertTrue(UserBlockRules.canBlock(answerAuthor: "AAA111", myCode: "ME1"))
        XCTAssertFalse(UserBlockRules.canBlock(answerAuthor: "ME1", myCode: "ME1"), "내 답")
        XCTAssertFalse(UserBlockRules.canBlock(answerAuthor: nil, myCode: "ME1"))
        XCTAssertFalse(UserBlockRules.canBlock(answerAuthor: "", myCode: nil))
    }

    func testListAndUnblock() async {
        let f = Fake()
        f.replies["GET /api/blocks"] = ok(#"{"items":[{"id":"b1","nickname":"요한","createdAt":"2026-11-30T01:00:00.000Z"},{"id":"b 2","nickname":"마리아","createdAt":"2026-11-29T01:00:00.000Z"}]}"#)
        f.replies["DELETE /api/blocks/b%202"] = ok(#"{"ok":true}"#)
        let m = BlockedUsersModel(client: f.client)
        await m.load()
        XCTAssertTrue(m.loaded)
        XCTAssertEqual(m.items?.map(\.nickname), ["요한", "마리아"])
        f.replies["GET /api/blocks"] = ok(#"{"items":[{"id":"b1","nickname":"요한"}]}"#)
        await m.unblock("b 2")
        XCTAssertEqual(f.calls.filter { $0.method == "DELETE" }.map(\.path), ["/api/blocks/b%202"], "id 는 경로에 인코딩")
        XCTAssertNil(f.calls.first { $0.method == "DELETE" }?.body, "DELETE 는 본문 없음")
        XCTAssertEqual(m.items?.map(\.id), ["b1"], "풀고 나면 다시 읽는다")
        XCTAssertNil(m.error)

        await m.unblock("b1") // 답 없음(연결 끊김)
        XCTAssertEqual(m.error, "차단을 풀지 못했어요. 잠시 뒤 다시 해 주세요.")

        f.replies["GET /api/blocks"] = http(401, code: "LOGIN_REQUIRED")
        await m.load()
        XCTAssertNil(m.items, "손님은 목록이 없다")
        f.replies["GET /api/blocks"] = ok(#"{"items":[]}"#)
        await m.load()
        XCTAssertEqual(m.items, [])
    }

    func testCopyMatchesTheContract() {
        XCTAssertEqual(UserBlockText.button, "차단")
        XCTAssertEqual(UserBlockText.confirmLabel, "차단하기")
        XCTAssertEqual(UserBlockText.confirmNote, "이 사람을 차단할까요? 이 사람의 나눔이 더 이상 보이지 않아요. 상대에게 알리지 않고, 설정에서 언제든 풀 수 있어요.")
        XCTAssertEqual(UserBlockText.confirmGroup, "이 사람을 차단할까요? 이 사람의 글과 답이 더 이상 보이지 않아요. 상대에게 알리지 않고, 설정에서 언제든 풀 수 있어요.")
        XCTAssertEqual(UserBlockText.settingsTitle, "차단한 사용자")
        XCTAssertEqual(UserBlockText.settingsBody, "차단한 사람의 나눔과 모임 글은 보이지 않아요. 상대에게는 알리지 않아요.")
        XCTAssertEqual(UserBlockText.empty, "차단한 사람이 없어요.")
        XCTAssertEqual(UserBlockText.unblock, "차단 풀기")
    }
}
