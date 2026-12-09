import XCTest
@testable import BibleQuizNote

/// 2026-12-09 iOS 전체 동등 적용(G2 — 정원·초장·모임·골든벨·꾸미기·공유·차단·초대).
/// 안드로이드 nativeui 의 문구·동작과 글자 그대로 같은지 잠근다. 근거 파일은 각 시험 위 주석.
@MainActor
final class ParityG2Tests: XCTestCase {

    // MARK: 정원 — GardenViewModels.kt review 검사, GardenScreens.kt ListScreen 「믿음의 나무 보러 가기」(/garden#faith-tree)

    func testReviewQueueShapeCheckMatchesAndroid() {
        XCTAssertTrue(Garden.validQueue(ReviewQueue(total: 2, items: [ReviewItem(verseId: 1, reference: "창 1:1")])))
        XCTAssertTrue(Garden.validQueue(ReviewQueue(total: 0, items: [])))
        XCTAssertFalse(Garden.validQueue(ReviewQueue(total: 0, items: [ReviewItem(verseId: 1, reference: "창 1:1")])), "total < items 는 버린다")
        XCTAssertFalse(Garden.validQueue(ReviewQueue(total: 1, items: [ReviewItem(verseId: 0, reference: "창 1:1")])), "verseId 0 은 버린다")
        XCTAssertFalse(Garden.validQueue(ReviewQueue(total: 1, items: [ReviewItem(verseId: 3, reference: "")])), "빈 장절은 버린다")
        XCTAssertFalse(Garden.validQueue(ReviewQueue(total: nil, items: [ReviewItem(verseId: 3, reference: "창 1:3")])), "total 이 없으면 0 으로 본다")
    }

    func testFaithTreeAnchorRoute() {
        XCTAssertEqual(GardenRouter.fragment("/garden#faith-tree"), "faith-tree")
        XCTAssertEqual(GardenRouter.fragment("/garden#faith-tree"), GardenFaithTree.anchorId)
        XCTAssertNil(GardenRouter.fragment("/garden"))
        XCTAssertNil(GardenRouter.fragment("/garden#"))
        XCTAssertEqual(GardenRouter.action("/garden#faith-tree"), .gardenRoot, "해시가 있어도 정원 첫 화면으로 간다")
    }

    func testGroupPathFromGardenIsHandedToGroupTab() {
        // 랭킹·초장의 「모임으로 돌아가기」(go("/group")) — 정원 스택이 아니라 모임 탭이 연다
        XCTAssertEqual(GardenRouter.action("/group"), .group)
        XCTAssertEqual(GardenRouter.action("/group?join=ABC"), .group)
        XCTAssertEqual(PushPath.internalPath("/group"), "/group")
        XCTAssertEqual(RankingText.backToGroup, "모임으로 돌아가기")
    }

    // MARK: 해설 카드 — ResultCards.kt DeeperCard 「문의 내역에서 접수 확인」

    func testDeeperReportsLinkLabelAndRoute() {
        XCTAssertEqual(DeeperText.reportsLink, "문의 내역에서 접수 확인")
        XCTAssertEqual(CommonRoute(path: "/settings/reports"), .reports)
    }

    // MARK: 모임 시간 — GroupMeetingScreen.kt Console(목표 장이 없을 때)

    func testMeetingNoGoalCopy() {
        XCTAssertEqual(GroupMeetingSteps.noGoalLine, "이번 주 목표 장이 없으면 함께 읽기·큐티 단계가 비어요.")
        XCTAssertEqual(GroupMeetingSteps.setGoalLink, "목표 장 정하기")
    }

    // MARK: 차단 — UserBlocks.kt post(본문 ok:true 가 아니면 실패)·GroupBoard.kt block(손님 문구)

    final class BlockFake {
        var replies: [String: ApiResult] = [:]
        var client: UserBlockClient {
            UserBlockClient { method, path, _ in
                await MainActor.run { self.replies["\(method) \(path)"] ?? .network(message: NetworkMessages.offline) }
            }
        }
    }

    private func ok(_ json: String, status: Int = 200) -> ApiResult { .ok(status: status, data: Data(json.utf8)) }
    private func http(_ s: Int, code: String? = nil, error: String? = nil) -> ApiResult { .http(status: s, error: ApiError(error: error, code: code)) }

    func testBlockNeedsOkTrueInBody() async {
        let f = BlockFake()
        f.replies["POST /api/blocks"] = ok(#"{"ok":true,"id":"b1"}"#)
        let blocked = await f.client.block(.comment("c1"))
        XCTAssertEqual(blocked, .blocked)
        f.replies["POST /api/blocks"] = ok(#"{}"#)
        let empty = await f.client.block(.comment("c1"))
        XCTAssertEqual(empty, .failed(UserBlockText.failed), "2xx 라도 ok:true 가 없으면 차단하지 못한 것")
        f.replies["POST /api/blocks"] = ok(#"{"ok":false}"#)
        let no = await f.client.block(.note("n1"))
        XCTAssertEqual(no, .failed(UserBlockText.failed))
        XCTAssertTrue(UserBlockRules.okBody(ok(#"{"ok":true}"#)))
        XCTAssertFalse(UserBlockRules.okBody(ok("[]")))
        XCTAssertFalse(UserBlockRules.okBody(http(500)))
    }

    func testGroupBlockGuestCopy() {
        let o = UserBlockRules.groupOutcome(.loginRequired)
        XCTAssertEqual(o.notice, "차단하려면 로그인이 필요해요 — 지금은 이 기기에서만 가렸어요.")
        XCTAssertTrue(o.hideLocally)
        XCTAssertFalse(o.reload)
    }

    func testNewsBlockOutcomeNeverHidesLocally() {
        XCTAssertEqual(UserBlockRules.newsOutcome(.blocked).notice, "차단했어요. 설정 › 차단한 사용자에서 풀 수 있어요.")
        XCTAssertTrue(UserBlockRules.newsOutcome(.blocked).reload)
        XCTAssertEqual(UserBlockRules.newsOutcome(.loginRequired).notice, "차단하려면 로그인이 필요해요")
        XCTAssertEqual(UserBlockRules.newsOutcome(.failed("차단은 500명까지예요")).notice, "차단은 500명까지예요")
        XCTAssertEqual(UserBlockRules.newsOutcome(.offline("x")).notice, "연결을 확인한 뒤 다시 시도해 주세요.")
        for r: UserBlockResult in [.loginRequired, .failed("x"), .offline("x")] {
            XCTAssertFalse(UserBlockRules.newsOutcome(r).reload)
        }
    }

    // MARK: 공유 게시판 — GroupNews.kt GroupNewsController(post·edit·remove·report·block)

    final class NewsFake {
        var calls: [(method: String, path: String)] = []
        var replies: [String: ApiResult] = [:]
        var client: GroupNewsClient {
            GroupNewsClient { method, path, _ in
                await MainActor.run {
                    self.calls.append((method, path))
                    return self.replies["\(method) \(path)"] ?? .network(message: NetworkMessages.offline)
                }
            }
        }
    }

    private let leaderPage = #"{"group":true,"isLeader":true,"page":0,"pageSize":20,"total":1,"pageCount":1,"news":[{"id":"n1","content":"안녕","mine":true,"canDelete":true,"notice":false}]}"#
    private let memberPage = #"{"group":true,"isLeader":false,"page":0,"pageSize":20,"total":1,"pageCount":1,"news":[{"id":"n1","content":"안녕","mine":false,"canDelete":false,"notice":false}]}"#

    private func newsModel(_ f: NewsFake, _ suite: String) -> GroupNewsModel {
        let d = UserDefaults(suiteName: suite)!
        d.removePersistentDomain(forName: suite)
        return GroupNewsModel(client: f.client, prefs: GroupBoardPrefs(defaults: d))
    }

    func testNewsFallbackCopyMatchesAndroid() {
        XCTAssertEqual(GroupNewsText.postFailed, "올리지 못했어요. 잠시 후 다시 시도해 주세요.")
        XCTAssertEqual(GroupNewsText.editFailed, "고치지 못했어요. 잠시 후 다시 시도해 주세요.")
        XCTAssertEqual(GroupNewsText.deleteFailed, "내리지 못했어요. 잠시 후 다시 시도해 주세요.")
        XCTAssertEqual(GroupNewsText.network, "연결을 확인한 뒤 다시 시도해 주세요.")
        XCTAssertEqual(GroupNewsModel.failure(.network(message: "아무 문구"), GroupNewsText.postFailed), GroupNewsText.network)
    }

    func testNewsPostFailureCopy() {
        XCTAssertEqual(GroupNewsModel.postFailure(http(403, code: "NO_GROUP", error: "속한 모임이 없어요"), asNotice: false), "모임에 속해 있어야 올릴 수 있어요.")
        XCTAssertEqual(GroupNewsModel.postFailure(http(403, code: "LEADER_ONLY", error: "공지는 리더만 올릴 수 있어요"), asNotice: true), "공지는 리더만 올릴 수 있어요.")
        XCTAssertEqual(GroupNewsModel.postFailure(http(400, code: "BLOCKED", error: "금칙어가 있어요"), asNotice: false), "금칙어가 있어요")
        XCTAssertEqual(GroupNewsModel.postFailure(http(500), asNotice: false), GroupNewsText.postFailed)
        XCTAssertEqual(GroupNewsModel.postFailure(.network(message: "x"), asNotice: true), GroupNewsText.network)
    }

    func testNewsEditAndDelete403Copy() async {
        let f = NewsFake()
        f.replies["GET /api/group/news?page=0"] = ok(leaderPage)
        f.replies["PATCH /api/group/news"] = http(403, code: "NOT_MINE", error: "다른 문구")
        f.replies["DELETE /api/group/news"] = http(403, code: "NOT_MINE", error: "다른 문구")
        let m = newsModel(f, "ParityG2.news403")
        await m.load()
        let edited = await m.update("n1", "고친 글")
        XCTAssertFalse(edited)
        XCTAssertEqual(m.editError, "내가 쓴 글만 고칠 수 있어요.")
        XCTAssertEqual(m.editErrorId, "n1")
        XCTAssertNil(m.error, "고치기 실패는 글쓰기 칸에 보이지 않는다(R2 P2-5)")
        await m.remove("n1")
        XCTAssertEqual(m.notice, "내 글이나 리더만 내릴 수 있어요.")
    }

    func testNewsPostNoGroupSetsAppCopy() async {
        let f = NewsFake()
        f.replies["GET /api/group/news?page=0"] = ok(memberPage)
        f.replies["POST /api/group/news"] = http(403, code: "NO_GROUP", error: "속한 모임이 없어요. 초대 링크로 참여하거나 모임을 만들어 보세요")
        let m = newsModel(f, "ParityG2.noGroup")
        await m.load()
        let sent = await m.post("안녕하세요")
        XCTAssertFalse(sent)
        XCTAssertEqual(m.error, GroupNewsText.noGroup)
    }

    func testNewsReportCopyFollowsHiddenFlagAndNetwork() async {
        let f = NewsFake()
        f.replies["GET /api/group/news?page=0"] = ok(memberPage)
        f.replies["POST /api/group/news/report"] = ok(#"{"ok":true,"hidden":false}"#)
        let m = newsModel(f, "ParityG2.report")
        await m.load()
        await m.report("n1", reason: "spam")
        XCTAssertEqual(m.notice, "신고했어요.")
        f.replies["POST /api/group/news/report"] = ok(#"{"ok":true,"hidden":true}"#)
        await m.report("n1", reason: "spam")
        XCTAssertEqual(m.notice, "신고했어요. 바로 가려집니다.")
        f.replies["POST /api/group/news/report"] = nil
        await m.report("n1", reason: "spam")
        XCTAssertEqual(m.notice, "신고 접수를 확인하지 못했어요. 다시 시도해주세요.")
    }

    func testNewsBlockDoesNotHideOnThisDevice() async {
        let f = NewsFake()
        f.replies["GET /api/group/news?page=0"] = ok(memberPage)
        f.replies["POST /api/blocks"] = http(401, code: "LOGIN_REQUIRED", error: "로그인이 필요해요")
        let m = newsModel(f, "ParityG2.block")
        await m.load()
        await m.block("n1", authorCode: "CD34")
        XCTAssertEqual(m.notice, "차단하려면 로그인이 필요해요")
        XCTAssertTrue(m.hiddenAuthors.isEmpty, "안드로이드 공유 게시판은 실패해도 이 기기에서 가리지 않는다")
        f.replies["POST /api/blocks"] = ok(#"{"ok":true}"#)
        let before = f.calls.filter { $0.method == "GET" }.count
        await m.block("n1", authorCode: "CD34")
        XCTAssertEqual(m.notice, UserBlockText.done)
        XCTAssertEqual(f.calls.filter { $0.method == "GET" }.count, before + 1, "성공하면 목록을 다시 읽는다")
    }

    // MARK: R2 리뷰(2026-12-09) — P1 2건·P2 7건

    /// P1-1 모임 따라가기 — 연결·5xx 는 지난 상태를 두고(폴링 유지) 실패만 표시, 4xx 는 지운다
    func testMeetingKeepsLastStateOnTransientFailure() {
        XCTAssertTrue(GroupMeetingSteps.keepOnFailure(.network(message: NetworkMessages.offline)))
        XCTAssertTrue(GroupMeetingSteps.keepOnFailure(.http(status: 500, error: nil)))
        XCTAssertTrue(GroupMeetingSteps.keepOnFailure(.http(status: 503, error: nil)))
        XCTAssertFalse(GroupMeetingSteps.keepOnFailure(.http(status: 401, error: nil)))
        XCTAssertFalse(GroupMeetingSteps.keepOnFailure(.http(status: 404, error: nil)))
        XCTAssertFalse(GroupMeetingSteps.keepOnFailure(.ok(status: 200, data: Data("{}".utf8))))
    }

    /// P1-2 공유 게시판 글쓰기 — 409 NICKNAME_REQUIRED 면 확정 창 → 정하면 같은 글을 다시 보낸다
    func testNewsPostGoesThroughNicknameGate() async {
        // 붙잡은 값은 클래스에 둔다(@Sendable 클로저 안에서 지역 var 를 바꿀 수 없다)
        final class Box { var posts = 0; var bodies: [NSDictionary] = [] }
        let box = Box()
        let page = memberPage
        let client = GroupNewsClient { method, _, body in
            await MainActor.run { () -> ApiResult in
                if method == "GET" { return .ok(status: 200, data: Data(page.utf8)) }
                box.posts += 1
                if let body { box.bodies.append(body as NSDictionary) }
                return box.posts == 1
                    ? .http(status: 409, error: ApiError(error: NicknamePromptCopy.requiredMessage, code: "NICKNAME_REQUIRED"))
                    : .ok(status: 201, data: Data(#"{"news":{"id":"n2","content":"새 글"}}"#.utf8))
            }
        }
        let suite = "ParityG2.nickname"
        let d = UserDefaults(suiteName: suite)!
        d.removePersistentDomain(forName: suite)
        let prompt = NicknamePromptModel(post: { _, _ in .ok(status: 200, data: Data(#"{"nickname":"기쁜 다윗","nicknameLocked":true}"#.utf8)) },
                                         user: { MeResponse.User(nickname: "기쁜 다윗", nicknameLocked: false, nicknameAutoLockAt: nil, userCode: "AB12CD34") },
                                         refresh: {}, defaults: d)
        prompt.present = { model in Task { await model.keep() } }
        prompt.dismiss = {}
        let m = GroupNewsModel(client: client, prefs: GroupBoardPrefs(defaults: d), nicknamePrompt: prompt)
        await m.load()
        let sent = await m.post("새 글")
        XCTAssertTrue(sent, "닉네임을 정한 뒤 다시 보낸 글이 올라간다")
        XCTAssertEqual(box.posts, 2, "같은 글을 한 번 더 보낸다")
        XCTAssertEqual(box.bodies.count, 2)
        XCTAssertEqual(box.bodies.first, box.bodies.last, "두 번째 요청은 같은 몸통")
        XCTAssertNil(m.error)
    }

    /// P2-1 모임 머리말 — 가장 최근 요청이고, 보낸 뒤 고른 모임이 그대로일 때만 받는다
    func testGroupHomeIgnoresStaleResponse() {
        XCTAssertTrue(GroupHomeRules.isCurrent(3, latest: 3, sentKey: "u|A", nowKey: "u|A"))
        XCTAssertFalse(GroupHomeRules.isCurrent(2, latest: 3, sentKey: "u|A", nowKey: "u|A"), "늦게 온 앞 요청은 버린다")
        XCTAssertFalse(GroupHomeRules.isCurrent(3, latest: 3, sentKey: "u|A", nowKey: "u|B"), "보낸 뒤 모임을 바꿨으면 버린다")
    }

    /// P2-2 나눔 글쓰기 실패 — 「접수 여부 확인」은 연결 끊김일 때만
    func testBoardPostFailureLineOnlyForNetwork() {
        XCTAssertEqual(GroupBoardText.postFailureLine(network: true), "저장을 확인하지 못했어요. 입력은 보존했으니 새 소식 확인하기로 접수 여부를 확인해 주세요.")
        XCTAssertNil(GroupBoardText.postFailureLine(network: false), "서버가 거절했으면 서버 문장(notice)만")
    }

    /// P2-3 스토리 카드 — 디스크 캐시를 쓰지 않는다
    func testStoryCardSessionHasNoDiskCache() {
        XCTAssertNil(BqShare.storySession.configuration.urlCache)
        XCTAssertEqual(BqShare.storySession.configuration.requestCachePolicy, .reloadIgnoringLocalCacheData)
    }

    /// P2-4 토론 열기 — 장이 바뀌면 다른 열쇠
    func testDiscussionVersesKeyFollowsChapter() {
        XCTAssertEqual(GroupDiscussionRules.chapterKey(bookId: 43, chapter: 3), "43:3")
        XCTAssertNotEqual(GroupDiscussionRules.chapterKey(bookId: 43, chapter: 3), GroupDiscussionRules.chapterKey(bookId: 43, chapter: 4))
        XCTAssertNotEqual(GroupDiscussionRules.chapterKey(bookId: 1, chapter: 23), GroupDiscussionRules.chapterKey(bookId: 12, chapter: 3))
    }

    /// P2-5 고치기 실패는 그 글의 편집기에만 — 글쓰기 칸(error)과 나뉜다
    func testNewsEditErrorIsSeparateFromComposer() async {
        let f = NewsFake()
        f.replies["GET /api/group/news?page=0"] = ok(memberPage)
        f.replies["PATCH /api/group/news"] = .http(status: 500, error: nil)
        let m = newsModel(f, "ParityG2.editError")
        await m.load()
        let ok = await m.update("n1", "고친 글")
        XCTAssertFalse(ok)
        XCTAssertEqual(m.editErrorId, "n1")
        XCTAssertEqual(m.editError, GroupNewsText.editFailed)
        XCTAssertNil(m.error)
        m.clearEditError()
        XCTAssertNil(m.editError)
        XCTAssertNil(m.editErrorId)
    }

    /// P2-6 초대 코드 받기 — 서버 거절은 서버 문장, 「연결」 문구는 연결 끊김일 때만
    func testMeadowClaimUnknownCopy() {
        XCTAssertEqual(MeadowClaimText.unknown(.network(message: NetworkMessages.offline)), "초대 결과를 확인하지 못했어요. 연결을 확인한 뒤 다시 시도해 주세요.")
        XCTAssertEqual(MeadowClaimText.unknown(.http(status: 400, error: ApiError(error: "잘못된 요청", code: nil))), "잘못된 요청")
        XCTAssertEqual(MeadowClaimText.unknown(.http(status: 429, error: nil)), MeadowClaimText.rejected)
    }

    /// P2-7 골든벨 이미 보냄 — 시각을 지어내지 않는다
    func testGoldenbellAlreadyNotifiedCopy() {
        XCTAssertEqual(GoldenbellText.alreadyNotified, "이미 알림을 보냈어요")
    }
}
