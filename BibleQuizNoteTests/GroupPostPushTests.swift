import XCTest
@testable import BibleQuizNote

/// 모임 새 글 푸시 알림(2026-12-24) — 설정의 「모임 새 글」 행(groupPost)과 공유 게시판 머리의 알림 단추(pushMuted).
/// 앱이 서버보다 먼저 나갈 수 있다: 서버가 값을 안 주면 행·단추를 숨기고 PUT 에도 싣지 않는다.
@MainActor
final class GroupPostPushTests: XCTestCase {
    final class NewsFake {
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

    final class KindsFake {
        var calls: [(method: String, path: String, body: [String: Any]?)] = []
        var replies: [String: ApiResult] = [:]
        var client: NotifyClient {
            NotifyClient(
                get: { path in
                    await MainActor.run {
                        self.calls.append(("GET", path, nil))
                        return self.replies["GET \(path)"] ?? .network(message: NetworkMessages.offline)
                    }
                },
                put: { path, body in
                    await MainActor.run {
                        self.calls.append(("PUT", path, body))
                        return self.replies["PUT \(path)"] ?? .network(message: NetworkMessages.offline)
                    }
                }
            )
        }
    }

    private func ok(_ json: String) -> ApiResult { .ok(status: 200, data: Data(json.utf8)) }

    private func page(_ extra: String) -> String {
        #"{"group":true,"isLeader":false,"page":0,"pageSize":5,"total":0,"pageCount":1,"news":[]"# + extra + "}"
    }

    // MARK: 설정 — groupPost

    func testKindsGroupPostAbsentIsNilAndNotSent() throws {
        let v = try JSONDecoder().decode(NotifyKinds.self, from: Data(#"{"reviewReminder":true,"groupNews":false}"#.utf8))
        XCTAssertNil(v.groupPost)
        XCTAssertEqual(Set(v.body.keys), ["reviewReminder", "groupNews"])
        XCTAssertNil(NotifyKinds().groupPost)
    }

    func testKindsGroupPostPresentIsDecodedAndSent() throws {
        let off = try JSONDecoder().decode(NotifyKinds.self, from: Data(#"{"reviewReminder":true,"groupNews":true,"groupPost":false}"#.utf8))
        XCTAssertEqual(off.groupPost, false)
        XCTAssertEqual(off, NotifyKinds(reviewReminder: true, groupNews: true, groupPost: false))
        XCTAssertEqual(Set(off.body.keys), ["reviewReminder", "groupNews", "groupPost"])
        XCTAssertEqual(off.body["groupPost"] as? Bool, false)
        let on = try JSONDecoder().decode(NotifyKinds.self, from: Data(#"{"groupPost":true}"#.utf8))
        XCTAssertEqual(on.groupPost, true)
        XCTAssertEqual(on.body["groupPost"] as? Bool, true)
    }

    func testGroupPostCopy() {
        XCTAssertEqual(NotifyCopy.groupPostTitle, "모임 새 글")
        XCTAssertEqual(NotifyCopy.groupPostBody, "내가 속한 모임 게시판의 새 글과 내 글에 달린 답을 알려 드려요. 모임마다 게시판별로 고를 수 있어요.")
        XCTAssertEqual(NotifyCopy.kindSaved(NotifyCopy.groupPostTitle, on: false), "모임 새 글을 받지 않도록 저장했어요.")
        XCTAssertEqual(NotifyCopy.kindSaved(NotifyCopy.groupPostTitle, on: true), "모임 새 글을 받도록 저장했어요.")
    }

    func testKindsSaveSendsGroupPostAndKeepsRowWhenReplyOmitsIt() async {
        let f = KindsFake()
        f.replies["GET /api/notify/kinds"] = ok(#"{"reviewReminder":true,"groupNews":true,"groupPost":true}"#)
        let c = NotifyKindsController(client: f.client)
        await c.load()
        XCTAssertEqual(c.ui.value?.groupPost, true)
        // 응답이 groupPost 를 빠뜨려도 행은 남는다(보낸 값으로)
        f.replies["PUT /api/notify/kinds"] = ok(#"{"ok":true,"reviewReminder":true,"groupNews":true}"#)
        await c.save(NotifyKinds(reviewReminder: true, groupNews: true, groupPost: false), changedTitle: NotifyCopy.groupPostTitle, on: false)
        XCTAssertEqual(f.calls.last?.body?["groupPost"] as? Bool, false)
        XCTAssertEqual(c.ui.value?.groupPost, false)
        XCTAssertEqual(c.ui.notice, "모임 새 글을 받지 않도록 저장했어요.")
        // 응답이 주면 그 값
        f.replies["PUT /api/notify/kinds"] = ok(#"{"ok":true,"reviewReminder":true,"groupNews":true,"groupPost":true}"#)
        await c.save(NotifyKinds(reviewReminder: true, groupNews: true, groupPost: true), changedTitle: NotifyCopy.groupPostTitle, on: true)
        XCTAssertEqual(c.ui.value?.groupPost, true)
    }

    func testKindsOldServerNeverSendsGroupPost() async {
        let f = KindsFake()
        f.replies["GET /api/notify/kinds"] = ok(#"{"reviewReminder":true,"groupNews":true}"#)
        f.replies["PUT /api/notify/kinds"] = ok(#"{"ok":true,"reviewReminder":false,"groupNews":true}"#)
        let c = NotifyKindsController(client: f.client)
        await c.load()
        XCTAssertNil(c.ui.value?.groupPost)
        await c.save(NotifyKinds(reviewReminder: false, groupNews: true), changedTitle: NotifyCopy.reviewTitle, on: false)
        XCTAssertNil(f.calls.last?.body?["groupPost"])
        XCTAssertNil(c.ui.value?.groupPost)
    }

    // MARK: 게시판 단추 — pushMuted

    func testPageDecodesPushMuted() throws {
        let none = try XCTUnwrap(ApiClient.decode(GroupNewsPage.self, Data(page("").utf8)))
        XCTAssertNil(none.pushMuted)
        let muted = try XCTUnwrap(ApiClient.decode(GroupNewsPage.self, Data(page(#","pushMuted":true"#).utf8)))
        XCTAssertEqual(muted.pushMuted, true)
        let on = try XCTUnwrap(ApiClient.decode(GroupNewsPage.self, Data(page(#","pushMuted":false"#).utf8)))
        XCTAssertEqual(on.pushMuted, false)
        XCTAssertEqual(ApiClient.decode(GroupNewsPushReply.self, Data(#"{"muted":true}"#.utf8))?.muted, true)
        XCTAssertNil(ApiClient.decode(GroupNewsPushReply.self, Data("{}".utf8))?.muted)
    }

    func testPushCopyAndBody() {
        XCTAssertEqual(GroupNewsPush.label(muted: false), "🔔 새 글 알림 켜짐")
        XCTAssertEqual(GroupNewsPush.label(muted: true), "🔕 새 글 알림 꺼짐")
        XCTAssertEqual(GroupNewsPush.notice(muted: true), "이 모임의 새 글 알림을 껐어요")
        XCTAssertEqual(GroupNewsPush.notice(muted: false), "이 모임의 새 글 알림을 켰어요")
        XCTAssertEqual(GroupNewsPush.failed, "잠시 후 다시 시도해 주세요")
        XCTAssertEqual(GroupNewsPush.accessibilityValue(muted: false), "켜짐")
        XCTAssertEqual(GroupNewsPush.accessibilityValue(muted: true), "꺼짐")
        XCTAssertEqual(GroupNewsPush.path, "/api/group/news/push")
        let body = GroupNewsPush.body(muted: true)
        XCTAssertEqual(Set(body.keys), ["muted"])
        XCTAssertEqual(body["muted"] as? Bool, true)
        XCTAssertEqual(GroupNewsPush.body(muted: false)["muted"] as? Bool, false)
        // 본문은 JSON 불리언으로 나간다(1/0 이 아니다)
        let json = String(data: (try? JSONSerialization.data(withJSONObject: body)) ?? Data(), encoding: .utf8)
        XCTAssertEqual(json, #"{"muted":true}"#)
    }

    func testPushSavedPrefersServerReply() {
        XCTAssertEqual(GroupNewsPush.saved(GroupNewsPushReply(muted: false), sent: true), false)
        XCTAssertEqual(GroupNewsPush.saved(GroupNewsPushReply(muted: nil), sent: true), true)
        XCTAssertEqual(GroupNewsPush.saved(nil, sent: false), false)
    }

    func testPushRequestCarriesSelectedGroupHeader() {
        let req = GroupApi.makeRequest(GroupNewsPush.path, method: "PUT", body: GroupNewsPush.body(muted: true), selected: "g7")
        XCTAssertEqual(req.httpMethod, "PUT")
        XCTAssertEqual(req.url?.path, "/api/group/news/push")
        XCTAssertEqual(req.value(forHTTPHeaderField: GroupSelection.header), "g7")
        XCTAssertEqual(req.value(forHTTPHeaderField: "Content-Type"), "application/json")
        XCTAssertEqual(req.httpBody.flatMap { String(data: $0, encoding: .utf8) }, #"{"muted":true}"#)
    }

    func testOldServerHidesButtonAndToggleDoesNothing() async {
        let f = NewsFake()
        f.replies["GET /api/group/news?page=0"] = ok(page(""))
        let m = GroupNewsModel(client: f.client)
        await m.load()
        XCTAssertNil(m.pushMuted)
        await m.togglePush()
        XCTAssertFalse(f.calls.contains { $0.method == "PUT" })
        XCTAssertNil(m.pushNotice)
    }

    func testToggleMutesThenUnmutes() async {
        let f = NewsFake()
        f.replies["GET /api/group/news?page=0"] = ok(page(#","pushMuted":false"#))
        f.replies["PUT /api/group/news/push"] = ok(#"{"muted":true}"#)
        let m = GroupNewsModel(client: f.client)
        await m.load()
        XCTAssertEqual(m.pushMuted, false)
        await m.togglePush()
        XCTAssertEqual(m.pushMuted, true)
        XCTAssertEqual(m.pushNotice, "이 모임의 새 글 알림을 껐어요")
        XCTAssertEqual(f.calls.last?.method, "PUT")
        XCTAssertEqual(f.calls.last?.path, "/api/group/news/push")
        XCTAssertEqual(f.calls.last?.body?["muted"] as? Bool, true)
        f.replies["PUT /api/group/news/push"] = ok(#"{"muted":false}"#)
        await m.togglePush()
        XCTAssertEqual(m.pushMuted, false)
        XCTAssertEqual(m.pushNotice, "이 모임의 새 글 알림을 켰어요")
        XCTAssertEqual(f.calls.last?.body?["muted"] as? Bool, false)
    }

    func testToggleFailureReverts() async {
        let f = NewsFake()
        f.replies["GET /api/group/news?page=0"] = ok(page(#","pushMuted":false"#))
        let m = GroupNewsModel(client: f.client)
        await m.load()
        // 연결 끊김
        await m.togglePush()
        XCTAssertEqual(m.pushMuted, false)
        XCTAssertEqual(m.pushNotice, "잠시 후 다시 시도해 주세요")
        // 서버 거절(모임 없음 404)
        f.replies["PUT /api/group/news/push"] = .http(status: 404, error: ApiError(error: "모임이 없어요", code: "NO_GROUP"))
        await m.togglePush()
        XCTAssertEqual(m.pushMuted, false)
        XCTAssertEqual(m.pushNotice, GroupNewsPush.failed)
    }

    func testOtherPagesDoNotChangeButton() async {
        let f = NewsFake()
        f.replies["GET /api/group/news?page=0"] = ok(#"{"group":true,"page":0,"pageSize":5,"total":6,"pageCount":2,"news":[],"pushMuted":true}"#)
        f.replies["GET /api/group/news?page=1"] = ok(#"{"group":true,"page":1,"pageSize":5,"total":6,"pageCount":2,"news":[]}"#)
        let m = GroupNewsModel(client: f.client)
        await m.load()
        await m.goPage(1)
        XCTAssertEqual(m.page, 1)
        XCTAssertEqual(m.pushMuted, true)
    }
}
