import XCTest
@testable import BibleQuizNote

/// 공유 게시판(2026-12-09) — 계약 group-news-contract.md: 디코드·접힘 힌트 문구·1000자 상한·요청 모양·리더 공지
@MainActor
final class GroupNewsTests: XCTestCase {
    final class Fake {
        var calls: [(method: String, path: String, body: [String: Any]?)] = []
        var replies: [String: ApiResult] = [:]
        var client: GroupNewsClient {
            GroupNewsClient { method, path, body in
                await MainActor.run {
                    self.calls.append((method, path, body))
                    return self.replies["\(method) \(path)"] ?? .network(message: NetworkMessages.offline)
                }
            }
        }
    }

    private func ok(_ json: String, status: Int = 200) -> ApiResult { .ok(status: status, data: Data(json.utf8)) }
    private func http(_ s: Int, code: String? = nil, error: String? = nil) -> ApiResult { .http(status: s, error: ApiError(error: error, code: code)) }

    private let pageJson = #"""
    {"group":true,"isLeader":true,"page":0,"pageSize":20,"total":21,"pageCount":2,"news":[
      {"id":"n1","content":"이번 주 모임은 쉬어요","author":"크리스","authorCode":"AB12","createdAt":"2026-12-09T10:00:00.000Z","editedAt":null,"mine":true,"canDelete":true,"notice":true},
      {"id":"n2","content":"간식 가져올게요","author":"요한","authorCode":"CD34","createdAt":"2026-12-09T09:00:00.000Z","editedAt":"2026-12-09T09:30:00.000Z","mine":false,"canDelete":true,"notice":false}
    ]}
    """#

    // MARK: 디코드

    func testDecodesListPage() throws {
        let p = try XCTUnwrap(ApiClient.decode(GroupNewsPage.self, Data(pageJson.utf8)))
        XCTAssertEqual(p.group, true)
        XCTAssertEqual(p.isLeader, true)
        XCTAssertEqual(p.total, 21)
        XCTAssertEqual(p.pageCount, 2)
        XCTAssertEqual(p.pageSize, 20)
        let n = try XCTUnwrap(p.news)
        XCTAssertEqual(n.map(\.id), ["n1", "n2"])
        XCTAssertNil(n[0].editedAt)
        XCTAssertEqual(n[0].notice, true)
        XCTAssertEqual(n[1].notice, false)
        XCTAssertEqual(n[0].mine, true)
        XCTAssertEqual(n[1].editedAt, "2026-12-09T09:30:00.000Z")
        XCTAssertEqual(n[1].authorCode, "CD34")
    }

    func testDecodesEmptyAndOlderShapes() throws {
        // 비로그인·모임 없음
        let empty = try XCTUnwrap(ApiClient.decode(GroupNewsPage.self, Data(#"{"group":false,"news":[],"page":0,"pageSize":20,"total":0,"pageCount":1}"#.utf8)))
        XCTAssertEqual(empty.group, false)
        XCTAssertNil(empty.isLeader)
        XCTAssertEqual(empty.news, [])
        let one = try XCTUnwrap(ApiClient.decode(GroupNewsItem.self, Data(#"{"id":"x","content":"a","author":"b","authorCode":"c","createdAt":"2026-12-09T00:00:00.000Z","editedAt":null,"mine":false,"canDelete":false}"#.utf8)))
        XCTAssertEqual(one.canDelete, false)
        XCTAssertNil(one.notice)
        let reply = try XCTUnwrap(ApiClient.decode(GroupNewsReply.self, Data(#"{"news":{"id":"n9","content":"새 글","mine":true,"canDelete":true,"notice":true}}"#.utf8)))
        XCTAssertEqual(reply.news?.id, "n9")
        XCTAssertEqual(reply.news?.mine, true)
        XCTAssertEqual(reply.news?.notice, true)
    }

    // MARK: 문구

    func testFoldHintAndCopy() {
        XCTAssertEqual(GroupNewsText.title, "📢 공유 게시판")
        XCTAssertEqual(GroupNewsText.hint(nil), "모임에 알릴 내용을 함께 봐요")
        XCTAssertEqual(GroupNewsText.hint(0), "아직 공유한 글이 없어요 · 먼저 남겨 보세요")
        XCTAssertEqual(GroupNewsText.hint(3), "공유 글 3 · 내 글은 고치거나 내릴 수 있어요")
        XCTAssertEqual(GroupNewsText.placeholder, "모임에 공유할 내용을 적어 주세요 (1000자까지)")
        XCTAssertEqual(GroupNewsText.submit, "올리기")
        XCTAssertEqual(GroupNewsText.deleteConfirm, "이 글을 내릴까요?")
        XCTAssertEqual(GroupNewsText.empty, "아직 공유한 글이 없어요")
        XCTAssertEqual(GroupNewsText.failed, "공유 게시판을 불러오지 못했어요")
        XCTAssertEqual(GroupNewsText.retry, "다시 시도")
        XCTAssertEqual(GroupNewsText.edited, "(수정함)")
        XCTAssertEqual(GroupNewsText.noticeToggle, "공지로 올리기")
        XCTAssertEqual(GroupNewsText.noticeBadge, "📌 공지")
        XCTAssertEqual(GroupNewsText.serverMessage("소식을 찾을 수 없어요"), "글을 찾을 수 없어요")
    }

    // MARK: 1000자 상한

    func testThousandCharacterLimit() {
        XCTAssertEqual(GroupNewsRules.max, 1000)
        XCTAssertFalse(GroupNewsRules.valid(""))
        XCTAssertFalse(GroupNewsRules.valid("   \n "))
        XCTAssertTrue(GroupNewsRules.valid("가"))
        XCTAssertTrue(GroupNewsRules.valid(String(repeating: "가", count: 1000)))
        XCTAssertFalse(GroupNewsRules.valid(String(repeating: "가", count: 1001)))
        // 앞뒤 공백은 세지 않는다(서버 공백 정리와 같게)
        XCTAssertTrue(GroupNewsRules.valid("  " + String(repeating: "가", count: 1000) + "\n"))
        // 글자 수는 안드로이드 GroupNewsText.counter 와 같이 적은 그대로(공백 포함) 센다(2026-12-19)
        XCTAssertEqual(GroupNewsText.counter("  안녕 "), "5/1000")
        XCTAssertEqual(GroupNewsText.counter("가 나"), "3/1000")
        XCTAssertEqual(GroupNewsText.counter(""), "0/1000")
    }

    /// 실패 안내 조건 — 안드로이드 GroupNewsText.invalid(빈 글 「내용을 적어 주세요」·1000자 넘음), 「올리기」는 공백만이면 꺼진다
    func testInvalidAndSubmitMatchAndroid() async {
        XCTAssertEqual(GroupNewsRules.invalid("  \n "), "내용을 적어 주세요")
        XCTAssertEqual(GroupNewsRules.invalid(String(repeating: "가", count: 1001)), "1000자까지 쓸 수 있어요")
        XCTAssertNil(GroupNewsRules.invalid(" 가 "))
        XCTAssertFalse(GroupNewsRules.canSubmit("   ", busy: false))
        XCTAssertFalse(GroupNewsRules.canSubmit("가", busy: true))
        XCTAssertTrue(GroupNewsRules.canSubmit(" 가 ", busy: false))
        let f = Fake()
        let m = GroupNewsModel(client: f.client)
        let sent = await m.post("   ")
        XCTAssertFalse(sent)
        XCTAssertEqual(m.error, "내용을 적어 주세요")
        XCTAssertTrue(f.calls.isEmpty, "빈 글은 서버에 보내지 않는다")
    }

    /// 첫 쪽을 못 받으면 글쓰기 칸 없이 실패 안내(received=false), 다른 쪽을 못 받으면 목록 아래 한 줄(moreFailed) — 안내 띠(notice)는 건드리지 않는다
    func testPageFailureMatchesAndroid() async {
        let f = Fake()
        let m = GroupNewsModel(client: f.client)
        await m.load()
        XCTAssertFalse(m.received)
        XCTAssertTrue(m.failed)
        f.replies["GET /api/group/news?page=0"] = ok(pageJson)
        await m.load()
        XCTAssertTrue(m.received)
        XCTAssertFalse(m.failed)
        m.notice = "신고했어요."
        await m.goPage(1)
        XCTAssertTrue(m.moreFailed)
        XCTAssertEqual(m.notice, "신고했어요.", "쪽 넘김 실패는 안내 띠가 아니라 목록 아래 한 줄")
        XCTAssertEqual(m.page, 0)
        f.replies["GET /api/group/news?page=1"] = ok(#"{"group":true,"isLeader":true,"page":1,"pageSize":5,"total":21,"pageCount":2,"news":[]}"#)
        await m.goPage(1)
        XCTAssertFalse(m.moreFailed)
        XCTAssertEqual(m.page, 1)
    }

    func testTooLongPostIsNotSent() async {
        let f = Fake()
        let m = GroupNewsModel(client: f.client)
        let sent = await m.post(String(repeating: "가", count: 1001))
        XCTAssertFalse(sent)
        XCTAssertEqual(m.error, "1000자까지 쓸 수 있어요")
        XCTAssertTrue(f.calls.isEmpty)
    }

    // MARK: 요청 모양

    func testRequestShapesAndLeaderNotice() async {
        let defaults = UserDefaults(suiteName: "GroupNewsTests.shape")!
        defaults.removePersistentDomain(forName: "GroupNewsTests.shape")
        let f = Fake()
        f.replies["GET /api/group/news?page=0"] = ok(pageJson)
        f.replies["POST /api/group/news"] = ok(#"{"news":{"id":"n3","content":"공지","mine":true,"canDelete":true,"notice":true}}"#, status: 201)
        f.replies["DELETE /api/group/news"] = ok(#"{"ok":true}"#)
        f.replies["POST /api/group/news/report"] = ok(#"{"ok":true,"hidden":true}"#)
        let m = GroupNewsModel(client: f.client)
        await m.load()
        XCTAssertTrue(m.isLeader)
        XCTAssertEqual(m.total, 21)
        XCTAssertEqual(m.items.first?.notice, true)
        XCTAssertTrue(m.hasMore)
        // 12-10 사용자: 모임 게시판은 모두 5개씩 쪽 넘김 — 다음 쪽은 잇지 않고 그 쪽으로 바꾼다
        f.replies["GET /api/group/news?page=1"] = ok(#"{"group":true,"isLeader":true,"page":1,"pageSize":5,"total":21,"pageCount":2,"news":[{"id":"n9","content":"둘째 쪽","mine":false,"canDelete":true}]}"#)
        await m.goPage(1)
        XCTAssertEqual(m.page, 1)
        XCTAssertEqual(m.items.map(\.id), ["n9"])
        await m.goPage(5) // 범위 밖은 묻지 않는다
        XCTAssertEqual(m.page, 1)

        let posted = await m.post("  공지  ", notice: true)
        XCTAssertTrue(posted)
        let post = f.calls.first(where: { $0.method == "POST" && $0.path == "/api/group/news" })
        XCTAssertEqual(post?.body?["content"] as? String, "공지")
        XCTAssertEqual(post?.body?["notice"] as? Bool, true)

        await m.remove("n1")
        XCTAssertEqual(f.calls.last(where: { $0.method == "DELETE" })?.body?["id"] as? String, "n1")

        await m.report("n2", reason: "spam")
        let report = f.calls.first(where: { $0.path == "/api/group/news/report" })
        XCTAssertEqual(report?.body?["id"] as? String, "n2")
        XCTAssertEqual(report?.body?["reason"] as? String, "spam")
        XCTAssertEqual(m.notice, GroupNewsText.reported)
    }

    func testMemberPostOmitsNotice() async {
        let defaults = UserDefaults(suiteName: "GroupNewsTests.member")!
        defaults.removePersistentDomain(forName: "GroupNewsTests.member")
        let f = Fake()
        f.replies["GET /api/group/news?page=0"] = ok(#"{"group":true,"isLeader":false,"page":0,"pageSize":20,"total":0,"pageCount":1,"news":[]}"#)
        f.replies["POST /api/group/news"] = ok(#"{"news":{"id":"n3","content":"안녕","mine":true,"canDelete":true,"notice":false}}"#, status: 201)
        let m = GroupNewsModel(client: f.client)
        await m.load()
        XCTAssertFalse(m.isLeader)
        _ = await m.post("안녕", notice: true)
        let post = f.calls.first(where: { $0.method == "POST" })
        XCTAssertNil(post?.body?["notice"])
    }

    func testLoadFailureAndServerSentence() async {
        let f = Fake()
        let m = GroupNewsModel(client: f.client)
        await m.load()
        XCTAssertTrue(m.loaded)
        XCTAssertTrue(m.failed)
        XCTAssertEqual(GroupNewsModel.failure(http(403, code: "NO_GROUP", error: "모임 소식은 구성원만 쓸 수 있어요"), GroupNewsText.postFailed), "모임 글은 구성원만 쓸 수 있어요")
        XCTAssertEqual(GroupNewsModel.failure(http(500), GroupNewsText.postFailed), GroupNewsText.postFailed)
    }

    func testOnlyOthersPostsCanBeBlockedOrReported() {
        let mine = GroupNewsItem(id: "a", content: "x", mine: true, canDelete: true)
        let other = GroupNewsItem(id: "b", content: "y", mine: false, canDelete: false)
        XCTAssertFalse(GroupNewsRules.canBlock(mine))
        XCTAssertFalse(GroupNewsRules.canReport(mine))
        XCTAssertTrue(GroupNewsRules.canEdit(mine))
        XCTAssertTrue(GroupNewsRules.canBlock(other))
        XCTAssertTrue(GroupNewsRules.canReport(other))
        XCTAssertFalse(GroupNewsRules.canEdit(other))
        XCTAssertFalse(GroupNewsRules.canDelete(other))
    }
}
