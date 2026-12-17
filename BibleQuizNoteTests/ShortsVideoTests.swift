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

    /// 12-14: 영상 공유는 그 영상으로(/shorts?video=) — 구절 짧은 주소(/v/)는 홈 퀴즈로 갔다. 안드로이드 ShortsVideoCopy.shareUrl 과 같다
    func testShareLinkOpensThatVideo() {
        let it = ShortsVideoItem(id: "is9-6", verseId: 45318, ref: "이사야 9:6", videoUrl: "\(host)is9-6.mp4")
        XCTAssertEqual(ShortsVideoCopy.shareText(it, origin: "https://play.example", userCode: "AB12CD34"),
                       "이사야 9:6 — 성경 퀴즈 노트\nhttps://play.example/shorts?video=is9-6&ref=AB12CD34")
        XCTAssertFalse(ShortsVideoCopy.shareText(it, origin: "o", userCode: nil).contains(".mp4"), "영상 파일은 보내지 않는다")
        let none = ShortsVideoItem(id: "x", verseId: nil, ref: "요한복음 3:16", videoUrl: "\(host)x.mp4")
        XCTAssertEqual(ShortsVideoCopy.shareURL(none, origin: "https://play.example", userCode: "bad code!"), "https://play.example/shorts?video=x")
        XCTAssertEqual(AppRoute.of("/shorts?video=is40-31&ref=MD8CUBU8"), .shorts(start: nil, video: "is40-31"))
        XCTAssertEqual(AppRoute.of("/shorts?video=../etc"), .shorts(start: nil, video: nil))
        XCTAssertEqual(AppRoute.of("/shorts"), .shorts(start: nil))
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

    // MARK: 첫 상태(12-14 사용자 신고 — 「좋아요」만 보이다 누르면 2·3·4 로 튀었다)

    func testServerInitialStateShowsRealCountAndLikeAddsOne() async {
        let withState = entry("a", verseId: "7").dropLast() + #","likeCount":3,"liked":false,"noteCount":2}"#
        let notes = ok(#"{"notes":[],"total":5}"#)
        let feed = list([String(withState), entry("b", verseId: "8")])
        let net = ShortsNet(get: { path in path.hasPrefix("/api/notes") ? notes : feed }, like: { _, _ in
            await MainActor.run { () -> ApiResult in .ok(status: 200, data: Data(#"{"liked":true,"likeCount":4}"#.utf8)) }
        })
        let m = ShortsVideoModel(net: net, loggedIn: { true })
        await m.open()
        XCTAssertEqual(m.likeState(7, known: nil), ShortsVideoModel.LikeState(liked: false, count: 3))
        XCTAssertEqual(m.noteCount(7, known: nil), 2)
        XCTAssertEqual(m.likeState(8, known: nil), ShortsVideoModel.LikeState(liked: false, count: nil), "옛 서버 모양은 그대로 「모름」")
        XCTAssertNil(m.noteCount(8, known: nil))
        let r = await m.toggleLike(7, known: nil)
        XCTAssertEqual(r, ShortsVideoModel.LikeState(liked: true, count: 4))
        await m.refreshNoteCount(7)
        XCTAssertEqual(m.noteCount(7, known: nil), 5)
        XCTAssertEqual(ShortsVideoCopy.notesLabel(nil), "나눔")
        XCTAssertEqual(ShortsVideoCopy.notesLabel(2), "2")
    }

    // MARK: 무료 하루 3편(12-14)

    private func withAccess(_ entries: [String], watched: [String], unlimited: Bool = false) -> ApiResult {
        let w = watched.map { "\"\($0)\"" }.joined(separator: ",")
        return ok(#"{"dateKst":"2026-12-14","items":[\#(entries.joined(separator: ","))],"access":{"unlimited":\#(unlimited),"freePerDay":3,"watched":[\#(w)],"remaining":1,"limitText":"오늘 무료 영상 3편을 다 봤어요. 구독하면 언제든 볼 수 있어요."}}"#)
    }

    func testFreeUserThreeVideosThenLocked() async {
        let list = withAccess([entry("a"), entry("b"), entry("c"), entry("d")], watched: ["a", "b"])
        let posts = Box<[String]>([])
        var net = ShortsNet(get: { _ in list }, like: { _, _ in .network(message: "x") })
        net.post = { _, body in
            await MainActor.run { () -> ApiResult in
                posts.value.append(body["id"] ?? "")
                return .ok(status: 200, data: Data(#"{"unlimited":false,"watched":["a","b","c"],"remaining":0}"#.utf8))
            }
        }
        let m = ShortsVideoModel(net: net, loggedIn: { nil })
        await m.open()
        XCTAssertEqual(m.freeLeft, 1)
        XCTAssertFalse(m.locked("d"))
        await m.claim("a")
        XCTAssertEqual(posts.value, [], "이미 본 영상은 세지 않는다")
        await m.claim("c")
        XCTAssertEqual(posts.value, ["c"])
        XCTAssertEqual(m.freeLeft, 0)
        XCTAssertTrue(m.locked("d"))
        XCTAssertFalse(m.locked("a"))
        await m.claim("d")
        XCTAssertEqual(posts.value, ["c"], "잠긴 영상은 부르지 않는다")
    }

    func testRefused402LocksWithServerText() async {
        let list = withAccess([entry("a"), entry("x")], watched: ["a"])
        var net = ShortsNet(get: { _ in list }, like: { _, _ in .network(message: "x") })
        net.post = { _, _ in .http(status: 402, error: ApiError(error: "서버 문장", code: "SHORTS_VIDEO_LIMIT")) }
        let m = ShortsVideoModel(net: net, loggedIn: { nil })
        await m.open()
        await m.claim("x")
        XCTAssertTrue(m.locked("x"))
        XCTAssertEqual(m.access?.limitText, "서버 문장")
    }

    func testSubscriberAndOldServerNeverLock() async {
        let posts = Box<[String]>([])
        var subNet = ShortsNet(get: { [self] _ in withAccess([entry("d")], watched: ["a", "b", "c"], unlimited: true) }, like: { _, _ in .network(message: "x") })
        subNet.post = { _, body in
            await MainActor.run { () -> ApiResult in
                posts.value.append(body["id"] ?? "")
                return .ok(status: 200, data: Data(#"{"unlimited":true,"watched":[],"remaining":null}"#.utf8))
            }
        }
        let sub = ShortsVideoModel(net: subNet, loggedIn: { true })
        await sub.open()
        XCTAssertFalse(sub.locked("d"))
        XCTAssertNil(sub.freeLeft)
        // 12-17: 구독자는 세지 않고 본 기록만 한 번 남긴다(「1회전씩」 순서)
        await sub.claim("d")
        await sub.claim("d")
        XCTAssertEqual(posts.value, ["d"])
        XCTAssertFalse(sub.locked("d"))
        let old = ShortsVideoModel(net: ShortsNet(get: { [self] _ in list([entry("d")]) }, like: { _, _ in .network(message: "x") }), loggedIn: { true })
        await old.open()
        XCTAssertNil(old.access)
        XCTAssertFalse(old.locked("d"))
    }

    // MARK: 공유받은 영상(12-14) — 비회원은 가입부터, 회원은 그 편부터

    @MainActor
    func testSharedVideoGuestIsAskedToSignUpThenUnblockedAfterLogin() async {
        final class Box { var v: Bool? = false }
        let box = Box()
        let m = ShortsVideoModel(net: ShortsNet(get: { [self] _ in withAccess([entry("a"), entry("c")], watched: []) }, like: { _, _ in .network(message: "x") }),
                                 loggedIn: { box.v }, sharedVideo: "c")
        await m.open()
        XCTAssertEqual(m.sharedIndex, 1)
        XCTAssertEqual(m.signupVideo, "c")
        XCTAssertTrue(m.blocked("c"))
        XCTAssertFalse(m.blocked("a"), "다른 영상은 손님 몫(하루 3편) 그대로")
        box.v = true
        m.syncSignup()
        XCTAssertNil(m.signupVideo)
        XCTAssertFalse(m.blocked("c"))
    }

    @MainActor
    func testSharedVideoMemberAndUnknownIdNeverAsk() async {
        let net = ShortsNet(get: { [self] _ in withAccess([entry("a")], watched: [], unlimited: true) }, like: { _, _ in .network(message: "x") })
        let member = ShortsVideoModel(net: net, loggedIn: { true }, sharedVideo: "a")
        await member.open()
        XCTAssertNil(member.signupVideo)
        let unknown = ShortsVideoModel(net: net, loggedIn: { false }, sharedVideo: "zz")
        await unknown.open()
        XCTAssertNil(unknown.signupVideo)
        XCTAssertNil(unknown.sharedIndex)
    }

    @MainActor
    func testPendingLinkIsTakenOnceAndExpires() {
        ShortsPendingLink.set("/shorts?video=a")
        XCTAssertEqual(ShortsPendingLink.take(), "/shorts?video=a")
        XCTAssertNil(ShortsPendingLink.take())
        ShortsPendingLink.set("/shorts?video=a")
        XCTAssertNil(ShortsPendingLink.take(now: Date().addingTimeInterval(601)))
    }

    // MARK: 회전 순서(12-14) — 새 영상 먼저, 나머지 섞기, 한 회전 안 중복 없음

    private func vid(_ id: String, _ added: String, _ fresh: Bool) -> ShortsVideoItem {
        ShortsVideoItem(id: id, verseId: nil, ref: id, videoUrl: "\(host)\(id).mp4", addedAt: added, fresh: fresh)
    }

    /// 영상 소리 — 기본 음소거, 단추가 설정과 같은 저장값을 바꾼다(12-14 사용자)
    @MainActor
    func testVideoStartsMutedAndToggleSharesSettingValue() {
        let d = UserDefaults.standard
        let saved = d.object(forKey: SoundPrefs.shortsVideoKey)
        defer { if let saved { d.set(saved, forKey: SoundPrefs.shortsVideoKey) } else { d.removeObject(forKey: SoundPrefs.shortsVideoKey) } }
        d.removeObject(forKey: SoundPrefs.shortsVideoKey)
        XCTAssertFalse(SoundPrefs.shortsVideo, "영상 쇼츠 소리 기본값은 꺼짐")
        let playback = ShortsVideoPlayback(items: [], onStart: {})
        XCTAssertTrue(playback.muted, "처음 열면 음소거")
        playback.toggleMute()
        XCTAssertFalse(playback.muted)
        XCTAssertTrue(SoundPrefs.shortsVideo, "단추가 설정 스위치와 같은 값을 켠다")
        XCTAssertFalse(ShortsVideoPlayback(items: [], onStart: {}).muted, "다음에 열면 고른 값 그대로")
        playback.toggleMute()
        XCTAssertFalse(SoundPrefs.shortsVideo)
        XCTAssertEqual(ShortsVideoCopy.muteGlyph(true), "🔇")
        XCTAssertEqual(ShortsVideoCopy.muteLabel(true), "소리 켜기")
        XCTAssertEqual(ShortsVideoCopy.muteLabel(false), "소리 끄기")
    }

    func testEveryLapShowsAllOnceFreshFirst() {
        let items = [vid("o1", "2026-12-01", false), vid("n1", "2026-12-10", true), vid("o2", "2026-12-01", false),
                     vid("n2", "2026-12-12", true), vid("o3", "2026-12-01", false), vid("o4", "2026-12-01", false)]
        let order = ShortsVideoOrder(items: items, seed: 42)
        var rests = Set<[Int]>()
        for lap in 0..<30 {
            let ids = (0..<items.count).map { items[order.item(page: $0, lap: lap)].id }
            XCTAssertEqual(Set(ids).count, items.count, "한 회전 안 중복 없음")
            XCTAssertEqual(Array(ids.prefix(2)), ["n2", "n1"], "새 영상이 최신순으로 먼저")
            rests.insert(Array(order.order(lap).dropFirst(2)))
        }
        XCTAssertGreaterThan(rests.count, 1, "나머지는 회전마다 섞인다")
    }

    func testNoFreshShuffleNoRepeatAtLapBoundaryAndWrapPage() {
        let items = (1...5).map { vid("x\($0)", "2026-12-13", false) }
        for seed in UInt64(0)..<200 {
            let order = ShortsVideoOrder(items: items, seed: seed)
            for lap in 0..<20 {
                XCTAssertEqual(Set(order.order(lap)).count, 5)
                XCTAssertNotEqual(order.order(lap)[4], order.order(lap + 1)[0], "회전 경계에 같은 영상이 붙지 않는다")
                XCTAssertEqual(order.item(page: 5, lap: lap), order.item(page: 0, lap: lap + 1), "끝의 「첫 편」 장은 다음 회전의 첫 편")
                XCTAssertEqual(order.next(page: 4, lap: lap), order.order(lap + 1)[0])
            }
        }
        let a = ShortsVideoOrder(items: items, seed: 1), b = ShortsVideoOrder(items: items, seed: 2)
        XCTAssertTrue((0..<10).contains { a.order($0) != b.order($0) }, "씨앗이 다르면 순서가 다르다")
        for i in items.indices { XCTAssertEqual(a.item(page: a.page(of: i), lap: 0), i) }
    }
}

