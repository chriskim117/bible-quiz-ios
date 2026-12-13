import XCTest
@testable import BibleQuizNote

/// 영상 쇼츠 — 계약 docs/SHORTS-VIDEO-CONTRACT-20261213.md §2·§3. 목록 풀기·전환 숨김·무한 순환 번호·문구·공유 글·좋아요 되돌리기.
@MainActor
final class ShortsVideoTests: XCTestCase {
    /// 가짜 서버가 적는 칸 — 닫힘에서 고칠 수 있게 참조로
    final class Box<T> { var value: T; init(_ v: T) { value = v } }

    private func ok(_ json: String) -> ApiResult { .ok(status: 200, data: Data(json.utf8)) }
    private func http(_ status: Int, code: String? = nil) -> ApiResult { .http(status: status, error: ApiError(error: nil, code: code)) }

    private let host = "https://pub-9e0a60e76e0f4db58969d82db49419fb.r2.dev/shorts-video/v1/"

    private func entry(_ id: String, verseId: String = "45318", ref: String = "요한복음 3:16", video: String? = nil) -> String {
        let v = video ?? "\(host)\(id).mp4"
        return #"{"id":"\#(id)","verseId":\#(verseId),"ref":"\#(ref)","hook":"하나님은 나를, 얼마나 사랑하실까요?","seconds":29.8,"width":1080,"height":1920,"videoUrl":"\#(v)","posterUrl":"\#(host)\#(id).jpg"}"#
    }

    private func list(_ entries: [String]) -> ApiResult { ok(#"{"dateKst":"2026-12-13","items":[\#(entries.joined(separator: ","))]}"#) }

    // MARK: 목록

    func testParsesContractSample() {
        let items = ShortsVideoRules.items(list([entry("jn3-16")]))
        XCTAssertEqual(items.count, 1)
        let it = items[0]
        XCTAssertEqual(it.id, "jn3-16")
        XCTAssertEqual(it.verseId, 45318)
        XCTAssertEqual(it.ref, "요한복음 3:16")
        XCTAssertEqual(it.hook, "하나님은 나를, 얼마나 사랑하실까요?")
        XCTAssertEqual(it.seconds, 29.8, accuracy: 0.001)
        XCTAssertEqual(it.width, 1080)
        XCTAssertEqual(it.height, 1920)
        XCTAssertEqual(it.videoUrl, "\(host)jn3-16.mp4", "주소는 조립하지 않고 받은 값 그대로")
        XCTAssertEqual(it.posterUrl, "\(host)jn3-16.jpg")
    }

    func testNullVerseIdKeepsVideo() {
        let items = ShortsVideoRules.items(list([entry("a", verseId: "null")]))
        XCTAssertEqual(items.count, 1)
        XCTAssertNil(items[0].verseId, "절이 서비스 역본에 없으면 영상은 그대로, 좋아요·영상 해설만 뺀다")
    }

    func testKeepsServerOrderDropsDuplicatesAndBadEntries() {
        let items = ShortsVideoRules.items(list([
            entry("c"), entry("a"), entry("c"),
            entry("http", video: "http://example.com/x.mp4"),
            #"{"id":"broken"}"#,
            entry("b"),
        ]))
        XCTAssertEqual(items.map(\.id), ["c", "a", "b"], "순서는 서버 그대로, 같은 id 는 첫 것만, https 아님·깨진 편은 뺀다")
    }

    func testHiddenWhenOffEmptyMissingOrFailed() {
        XCTAssertTrue(ShortsVideoRules.items(http(503, code: "shorts_video_off")).isEmpty)
        XCTAssertTrue(ShortsVideoRules.items(http(503, code: "shorts_video_unavailable")).isEmpty)
        XCTAssertTrue(ShortsVideoRules.items(http(404)).isEmpty, "옛 서버(배포 전)")
        XCTAssertTrue(ShortsVideoRules.items(.network(message: "x")).isEmpty)
        XCTAssertTrue(ShortsVideoRules.items(list([])).isEmpty)
        XCTAssertTrue(ShortsVideoRules.items(ok("not json")).isEmpty)
    }

    func testModelOpensOnceAndReportsAvailability() async {
        let calls = Box<[String]>([])
        let reply = list([entry("a"), entry("b", verseId: "7")])
        let net = ShortsNet(get: { path in
            await MainActor.run { calls.value.append(path) }
            return reply
        }, like: { _, _ in .network(message: "x") })
        let m = ShortsVideoModel(net: net, loggedIn: { true })
        XCTAssertFalse(m.available)
        await m.open()
        await m.open()
        XCTAssertEqual(calls.value, ["/api/shorts/videos"], "화면을 열 때 한 번")
        XCTAssertTrue(m.available)
        XCTAssertEqual(m.index(of: 7), 1)
        XCTAssertTrue(m.has(45318))
        XCTAssertFalse(m.has(999))
    }

    // MARK: 무한 순환

    func testCyclicPaging() {
        XCTAssertEqual(ShortsVideoRules.pageCount(0), 0)
        XCTAssertEqual(ShortsVideoRules.pageCount(1), 1, "1편이면 넘김 없음")
        XCTAssertEqual(ShortsVideoRules.pageCount(15), 16, "끝에 첫 편 한 장")
        XCTAssertEqual(ShortsVideoRules.itemIndex(page: 14, count: 15), 14)
        XCTAssertEqual(ShortsVideoRules.itemIndex(page: 15, count: 15), 0, "마지막 다음은 첫 편")
        XCTAssertEqual(ShortsVideoRules.itemIndex(page: -1, count: 15), 14)
        XCTAssertEqual(ShortsVideoRules.itemIndex(page: 3, count: 0), 0)
        XCTAssertTrue(ShortsVideoRules.wraps(page: 15, count: 15))
        XCTAssertFalse(ShortsVideoRules.wraps(page: 14, count: 15))
        XCTAssertFalse(ShortsVideoRules.wraps(page: 1, count: 1))
        XCTAssertEqual(ShortsVideoRules.next(14, count: 15), 0, "다음 편 미리 준비 — 마지막이면 첫 편")
        XCTAssertEqual(ShortsVideoRules.next(0, count: 1), 0)
        XCTAssertEqual(ShortsVideoRules.next(2, count: 15), 3)
    }

    // MARK: 문구·공유

    func testCopyMatchesContract() {
        let it = ShortsVideoItem(id: "jn3-16", verseId: 45318, ref: "요한복음 3:16", hook: "하나님은 나를, 얼마나 사랑하실까요?", videoUrl: "\(host)jn3-16.mp4")
        XCTAssertEqual(ShortsVideoCopy.word, "말씀")
        XCTAssertEqual(ShortsVideoCopy.video, "영상")
        XCTAssertEqual(ShortsVideoCopy.pill, "▶ 영상 해설")
        XCTAssertEqual(ShortsVideoCopy.failed, "영상을 불러오지 못했어요")
        XCTAssertEqual(ShortsVideoCopy.retry, "다시 시도")
        XCTAssertEqual(ShortsVideoCopy.pageDescription(it), "영상 쇼츠, 요한복음 3:16. 하나님은 나를, 얼마나 사랑하실까요?")
        XCTAssertEqual(ShortsVideoCopy.likeDescription(liked: true, count: 3), "좋아요 3개, 누름")
        XCTAssertEqual(ShortsVideoCopy.likeDescription(liked: false, count: nil), "좋아요")
    }

    func testShareTextSameAsWordShorts() {
        let it = ShortsVideoItem(id: "is9-6", verseId: 45318, ref: "이사야 9:6", videoUrl: "\(host)is9-6.mp4")
        let word = ShortsItem(verseId: 45318, bookId: 23, chapter: 9, verse: 6, ref: "이사야 9:6", text: "본문")
        XCTAssertEqual(ShortsVideoCopy.shareText(it, origin: "https://play.example", userCode: "AB12CD34"),
                       ShortsCopy.shareText(word, origin: "https://play.example", userCode: "AB12CD34"), "말씀 공유와 같은 글")
        XCTAssertFalse(ShortsVideoCopy.shareText(it, origin: "o", userCode: nil).contains(".mp4"), "영상 파일은 보내지 않는다")
        let none = ShortsVideoItem(id: "x", verseId: nil, ref: "요한복음 3:16", videoUrl: "\(host)x.mp4")
        XCTAssertEqual(ShortsVideoCopy.shareText(none, origin: "https://play.example", userCode: nil), "요한복음 3:16 — 성경 퀴즈 노트\nhttps://play.example")
        let req = BqShareRequest.shortsVideo(it, origin: "https://play.example", userCode: nil)
        XCTAssertEqual(req.story, .verse(45318))
    }

    // MARK: 좋아요

    func testLikeOptimisticThenServerValueAndRevert() async {
        let replies = Box<[ApiResult]>([ok(#"{"liked":true,"likeCount":5}"#), http(500)])
        let sent = Box<[Bool]>([])
        let feed = list([entry("a", verseId: "7")])
        let net = ShortsNet(get: { _ in feed }, like: { _, on in
            await MainActor.run { () -> ApiResult in sent.value.append(on); return replies.value.removeFirst() }
        })
        let m = ShortsVideoModel(net: net, loggedIn: { true })
        await m.open()
        XCTAssertEqual(m.likeState(7, known: nil), ShortsVideoModel.LikeState(liked: false, count: nil))
        let known = ShortsItem(verseId: 7, bookId: 1, chapter: 1, verse: 7, ref: "r", text: "t", likeCount: 4, liked: false)
        XCTAssertEqual(m.likeState(7, known: known), ShortsVideoModel.LikeState(liked: false, count: 4), "말씀 피드가 아는 값을 쓴다")
        let r = await m.toggleLike(7, known: known)
        XCTAssertEqual(r, ShortsVideoModel.LikeState(liked: true, count: 5))
        XCTAssertEqual(m.likeState(7, known: known), ShortsVideoModel.LikeState(liked: true, count: 5))
        let r2 = await m.toggleLike(7, known: known)
        XCTAssertNil(r2)
        XCTAssertEqual(m.likeState(7, known: known), ShortsVideoModel.LikeState(liked: true, count: 5), "실패하면 되돌린다")
        XCTAssertNotNil(m.notice)
        XCTAssertEqual(sent.value, [true, false])
        m.forget(known: [7])
        XCTAssertEqual(m.likeState(7, known: known), ShortsVideoModel.LikeState(liked: false, count: 4), "말씀 쪽 상태가 이긴다")
    }

    func testGuestLikeShowsLoginWithoutRequest() async {
        let sent = Box(0)
        let net = ShortsNet(get: { _ in .network(message: "x") }, like: { _, _ in await MainActor.run { sent.value += 1 }; return .network(message: "x") })
        let m = ShortsVideoModel(net: net, loggedIn: { false })
        let r = await m.toggleLike(7, known: nil)
        XCTAssertNil(r)
        XCTAssertTrue(m.loginPrompt)
        XCTAssertEqual(sent.value, 0)
    }

    func testWordFeedReceivesVideoLike() async {
        let feed = ok(#"{"dateKst":"2026-12-13","items":[{"verseId":7,"bookId":1,"chapter":1,"verse":7,"ref":"r","text":"t","likeCount":4,"liked":false}],"nextCursor":null}"#)
        let net = ShortsNet(get: { _ in feed }, like: { _, _ in .network(message: "x") })
        let words = ShortsModel(net: net, audio: .silent, loggedIn: { true })
        await words.open()
        words.applyLike(7, liked: true, count: 5)
        XCTAssertEqual(words.items.first?.liked, true)
        XCTAssertEqual(words.items.first?.likeCount, 5)
        XCTAssertEqual(words.likedNow, [7])
        words.applyLike(99, liked: true, count: 1)
        XCTAssertEqual(words.items.count, 1, "피드에 없는 절은 그대로")
    }
}
