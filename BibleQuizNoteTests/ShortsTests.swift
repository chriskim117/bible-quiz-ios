import XCTest
@testable import BibleQuizNote

/// 말씀 쇼츠 — 안드로이드 ShortsTest.kt 의 핵심 사례를 옮겼다(피드 이어 받기·좋아요 되돌리기·끝 카드·글자 맞춤·배경 번호·공유 문구·퀴즈 경로·코치마크).
@MainActor
final class ShortsTests: XCTestCase {
    /// 가짜 서버 — 경로마다 차례로 답한다(마지막 답은 계속 쓴다)
    final class FakeNet {
        var replies: [String: [ApiResult]] = [:]
        var requests: [(method: String, path: String)] = []
        var likeDelay: UInt64 = 0

        func reply(_ path: String, _ r: ApiResult...) { replies[path] = r }

        private func take(_ path: String) -> ApiResult {
            guard var list = replies[path], !list.isEmpty else { return .network(message: NetworkMessages.offline) }
            let r = list.removeFirst()
            replies[path] = list.isEmpty ? [r] : list
            return r
        }

        var feedRequests: [String] { requests.filter { $0.path.hasPrefix("/api/shorts/feed") }.map(\.path) }
        var likeRequests: [(method: String, path: String)] { requests.filter { $0.path.hasSuffix("/like") } }

        var net: ShortsNet {
            ShortsNet(
                get: { path in
                    await MainActor.run { self.requests.append(("GET", path)) }
                    return await MainActor.run { self.take(path) }
                },
                like: { id, on in
                    let path = "/api/verses/\(id)/like"
                    await MainActor.run { self.requests.append((on ? "POST" : "DELETE", path)) }
                    let delay = await MainActor.run { self.likeDelay }
                    if delay > 0 { try? await Task.sleep(nanoseconds: delay) }
                    return await MainActor.run { self.take((on ? "POST " : "DELETE ") + path) }
                })
        }
    }

    private func ok(_ json: String) -> ApiResult { .ok(status: 200, data: Data(json.utf8)) }
    private func http(_ status: Int, code: String? = nil, error: String? = nil) -> ApiResult {
        .http(status: status, error: ApiError(error: error, code: code))
    }

    private func feed(_ ids: [Int], _ next: String?, likes: Int = 0, liked: Bool = false, source: String = "curated") -> ApiResult {
        let items = ids.map { id in
            #"{"verseId":\#(id),"bookId":23,"bookName":"이사야","chapter":9,"verse":\#(id),"verseEnd":\#(id),"ref":"이사야 9:\#(id)","text":"본문 \#(id)","translation":"NKRV","source":"\#(source)","likeCount":\#(likes),"liked":\#(liked),"noteCount":0}"#
        }.joined(separator: ",")
        let n = next.map { "\"\($0)\"" } ?? "null"
        return ok(#"{"dateKst":"2026-11-30","items":[\#(items)],"nextCursor":\#(n)}"#)
    }

    private func likeReply(_ liked: Bool, _ count: Int) -> ApiResult { ok(#"{"liked":\#(liked),"likeCount":\#(count)}"#) }

    private func model(_ f: FakeNet, start: Int? = nil, loggedIn: Bool? = true, audio: ShortsAudio = .silent) -> ShortsModel {
        ShortsModel(net: f.net, audio: audio, start: start, loggedIn: { loggedIn })
    }

    // MARK: 피드

    func testFeedDecodesWithDefaults() throws {
        let data = Data(#"{"items":[{"verseId":1,"bookId":43,"chapter":3,"verse":16,"ref":"요한복음 3:16","text":"하나님이 세상을"}]}"#.utf8)
        let f = try XCTUnwrap(ApiClient.decode(ShortsFeed.self, data))
        XCTAssertEqual(f.dateKst, "")
        XCTAssertNil(f.nextCursor)
        let it = try XCTUnwrap(f.items.first)
        XCTAssertEqual(it.source, "fallback")
        XCTAssertEqual(it.likeCount, 0)
        XCTAssertFalse(it.liked)
        XCTAssertNil(it.verseEnd)
        XCTAssertNil(ApiClient.decode(ShortsFeed.self, Data(#"{"items":[{"verseId":"x"}]}"#.utf8)), "모양이 다르면 읽지 않는다")
    }

    func testFeedPrefetchesThreeBeforeTheEndAndEndsWithTheDonePage() async {
        let f = FakeNet()
        f.reply("/api/shorts/feed?start=45318", feed(Array(1...10), "c1"))
        f.reply("/api/shorts/feed?cursor=c1", feed([11, 12, 3], nil))
        let m = model(f, start: 45318)
        await m.open()
        XCTAssertEqual(m.items.count, 10)
        XCTAssertEqual(f.feedRequests, ["/api/shorts/feed?start=45318"])
        await m.onPageIndex(5)
        XCTAssertEqual(f.feedRequests.count, 1, "끝에서 4장 남았을 때는 아직")
        await m.onPageIndex(6)
        XCTAssertEqual(f.feedRequests, ["/api/shorts/feed?start=45318", "/api/shorts/feed?cursor=c1"], "cursor 가 있으면 start 를 싣지 않는다")
        XCTAssertEqual(m.items.map(\.verseId), Array(1...12), "이미 받은 절(3)은 거른다")
        XCTAssertNil(m.nextCursor)
        XCTAssertTrue(m.ended)
        XCTAssertEqual(m.pageCount, 14, "10절 뒤 끝 카드 한 장 + 맨 끝 한 장")
        await m.onPageIndex(12)
        XCTAssertEqual(f.feedRequests.count, 2)
    }

    func testNextBatchFailureKeepsWhatWasSeenAndRetries() async {
        let f = FakeNet()
        f.reply("/api/shorts/feed", feed([1, 2, 3, 4], "c1"))
        f.reply("/api/shorts/feed?cursor=c1", .network(message: NetworkMessages.offline), feed([5], nil))
        let m = model(f)
        await m.open()
        XCTAssertEqual(m.items.count, 4)
        XCTAssertEqual(m.moreError, NetworkMessages.offline)
        XCTAssertEqual(m.pageCount, 5, "다시 시도 한 장")
        XCTAssertFalse(m.ended)
        await m.retryMore()
        XCTAssertEqual(m.items.map(\.verseId), [1, 2, 3, 4, 5])
        XCTAssertTrue(m.ended)
    }

    func testShortsOffShowsTheRestScreenAndOtherFailuresShowRetry() async {
        let f = FakeNet()
        f.reply("/api/shorts/feed", http(503, code: "shorts_off", error: "점검 중"))
        let m = model(f)
        await m.open()
        XCTAssertTrue(m.off)
        XCTAssertNil(m.error)
        XCTAssertFalse(m.loaded)

        f.reply("/api/shorts/feed", http(503, code: "shorts_unavailable", error: "말씀 쇼츠를 잠시 불러올 수 없어요"))
        await m.retry()
        XCTAssertFalse(m.off)
        XCTAssertEqual(m.error, "말씀 쇼츠를 잠시 불러올 수 없어요")

        f.reply("/api/shorts/feed", .network(message: NetworkMessages.offline))
        await m.retry()
        XCTAssertEqual(m.error, NetworkMessages.offline)

        f.reply("/api/shorts/feed", feed([1], nil))
        await m.retry()
        XCTAssertTrue(m.loaded)
        XCTAssertNil(m.error)
        XCTAssertEqual(m.items.count, 1)
    }

    func testBadCursorWhileScrollingRestartsFromTheFirstBatch() async {
        let f = FakeNet()
        f.reply("/api/shorts/feed", feed([1, 2, 3], "c1"), feed([1, 2, 3, 4, 5], nil))
        f.reply("/api/shorts/feed?cursor=c1", http(400, code: "bad_cursor"))
        let m = model(f)
        await m.open()
        XCTAssertEqual(f.feedRequests, ["/api/shorts/feed", "/api/shorts/feed?cursor=c1", "/api/shorts/feed"])
        XCTAssertEqual(m.items.count, 5)
        XCTAssertNil(m.moreError)
    }

    func testFeedPathEncodesTheCursor() {
        XCTAssertEqual(ShortsCopy.feedPath(cursor: nil, start: nil), "/api/shorts/feed")
        XCTAssertEqual(ShortsCopy.feedPath(cursor: nil, start: 7), "/api/shorts/feed?start=7")
        XCTAssertEqual(ShortsCopy.feedPath(cursor: "eyJk_-", start: 7), "/api/shorts/feed?cursor=eyJk_-")
        XCTAssertEqual(ShortsCopy.feedPath(cursor: "a+b=", start: nil), "/api/shorts/feed?cursor=a%2Bb%3D")
    }

    // MARK: 좋아요

    func testLikeIsOptimisticThenTakesTheServerCountAndIgnoresRepeatedTaps() async {
        let f = FakeNet()
        f.reply("/api/shorts/feed", feed([7, 8], nil, likes: 12))
        f.reply("POST /api/verses/7/like", likeReply(true, 15))
        f.reply("DELETE /api/verses/7/like", likeReply(false, 14))
        f.likeDelay = 150_000_000
        let m = model(f)
        await m.open()
        let t = Task { await m.toggleLike(7) }
        for _ in 0..<200 where !m.liking.contains(7) { await Task.yield() }
        XCTAssertTrue(m.liking.contains(7))
        XCTAssertTrue(m.items[0].liked)
        XCTAssertEqual(m.items[0].likeCount, 13, "누른 즉시 +1")
        await m.toggleLike(7) // 진행 중 연타는 무시
        await t.value
        XCTAssertEqual(m.items[0].likeCount, 15, "서버 수를 받는다")
        XCTAssertTrue(m.items[0].liked)
        XCTAssertEqual(f.likeRequests.count, 1)
        XCTAssertEqual(f.likeRequests.first?.method, "POST")
        XCTAssertEqual(m.likedNow, [7])

        f.likeDelay = 0
        await m.toggleLike(7)
        XCTAssertEqual(m.items[0].likeCount, 14)
        XCTAssertFalse(m.items[0].liked)
        XCTAssertEqual(f.likeRequests.last?.method, "DELETE")
        XCTAssertEqual(m.items[1].likeCount, 12, "다른 절은 그대로")
        XCTAssertEqual(m.likedNow, [])
    }

    func testFailedLikeRevertsAndExplains() async {
        let f = FakeNet()
        f.reply("/api/shorts/feed", feed([7], nil, likes: 3))
        let m = model(f)
        await m.open()

        f.reply("POST /api/verses/7/like", http(429, code: "rate_limited"))
        await m.toggleLike(7)
        XCTAssertFalse(m.items[0].liked, "되돌린다")
        XCTAssertEqual(m.items[0].likeCount, 3)
        XCTAssertEqual(m.notice, ShortsCopy.likeLimit)

        f.reply("POST /api/verses/7/like", .network(message: NetworkMessages.offline))
        await m.toggleLike(7)
        XCTAssertEqual(m.notice, ShortsCopy.likeOffline)

        f.reply("POST /api/verses/7/like", http(503, code: "like_unavailable", error: "좋아요를 잠시 쉬고 있어요"))
        await m.toggleLike(7)
        XCTAssertEqual(m.notice, "좋아요를 잠시 쉬고 있어요")

        f.reply("POST /api/verses/7/like", ok(#"{"ok":true}"#))
        await m.toggleLike(7)
        XCTAssertEqual(m.notice, ShortsCopy.likeFailed, "모양이 다른 200 도 실패로")
        XCTAssertFalse(m.items[0].liked)
        XCTAssertEqual(m.items[0].likeCount, 3)
        XCTAssertTrue(m.liking.isEmpty)
    }

    func testGuestGetsTheLoginPromptAndNoRequest() async {
        let f = FakeNet()
        f.reply("/api/shorts/feed", feed([7], nil, likes: 12))
        let m = model(f, loggedIn: false)
        await m.open()
        await m.toggleLike(7)
        XCTAssertTrue(m.loginPrompt)
        XCTAssertFalse(m.items[0].liked)
        XCTAssertTrue(f.likeRequests.isEmpty)
        XCTAssertEqual(ShortsCopy.login, "로그인하면 마음에 닿은 말씀에 좋아요를 남길 수 있어요.")
        m.dismissNotice()
        XCTAssertFalse(m.loginPrompt)
    }

    func testUnknownLoginStateTriesAndA401RevertsToTheLoginPrompt() async {
        let f = FakeNet()
        f.reply("/api/shorts/feed", feed([7], nil, likes: 12))
        f.reply("POST /api/verses/7/like", http(401, code: "login_required"))
        let m = model(f, loggedIn: nil)
        await m.open()
        await m.toggleLike(7)
        XCTAssertTrue(m.loginPrompt)
        XCTAssertFalse(m.items[0].liked)
        XCTAssertEqual(m.items[0].likeCount, 12)
        await m.toggleLike(7)
        XCTAssertEqual(f.likeRequests.count, 1, "401 뒤에는 묻지 않고 안내만")
    }

    func testDoubleTapLikesButNeverUnlikes() async {
        let f = FakeNet()
        f.reply("/api/shorts/feed", feed([7], nil, likes: 1))
        f.reply("POST /api/verses/7/like", likeReply(true, 2))
        let m = model(f)
        await m.open()
        var work: (() async -> Void)?
        XCTAssertTrue(m.likeByDoubleTap(7) { work = $0 })
        await work?()
        XCTAssertTrue(m.items[0].liked)
        XCTAssertEqual(m.likedNow, [7])
        let before = f.likeRequests.count
        work = nil
        XCTAssertTrue(m.likeByDoubleTap(7) { work = $0 }, "이미 누른 절도 하트는 피운다")
        XCTAssertNil(work, "취소 요청은 보내지 않는다")
        XCTAssertEqual(f.likeRequests.count, before)
        XCTAssertTrue(m.items[0].liked)

        let guest = model(f, loggedIn: false)
        await guest.open()
        XCTAssertFalse(guest.likeByDoubleTap(7) { _ in XCTFail("손님은 보내지 않는다") })
        XCTAssertTrue(guest.loginPrompt)
    }

    func testNoteCountIsReadAgainAfterTheSheet() async {
        let f = FakeNet()
        f.reply("/api/shorts/feed", feed([7], nil))
        f.reply("/api/notes?verseId=7&page=0", ok(#"{"total":3,"notes":[]}"#))
        let m = model(f)
        await m.open()
        await m.refreshNoteCount(7)
        XCTAssertEqual(m.items[0].noteCount, 3)
    }

    // MARK: 듣기

    func testAudioPlaysOnlyOnTapAndStopsOnPageTurn() async {
        let f = FakeNet()
        f.reply("/api/shorts/feed", feed([7, 8], nil))
        var played: [Int] = []
        var current: Int?
        var stops = 0
        let audio = ShortsAudio(current: { current }, play: { id, _ in played.append(id); current = id }, stop: { stops += 1; current = nil })
        let m = model(f, audio: audio)
        await m.open()
        XCTAssertTrue(played.isEmpty, "자동 재생 없음")
        m.toggleAudio(7)
        XCTAssertEqual(played, [7])
        XCTAssertTrue(m.isPlaying(7))
        await m.onPageIndex(1)
        XCTAssertFalse(m.isPlaying(7))
        XCTAssertEqual(stops, 1)
        XCTAssertNil(m.audioVerse)
        XCTAssertTrue(TTSPath.bible(7).contains("source=bible"), "성경 탭과 같은 낭독 경로")
    }

    // MARK: 장 배열·끝 카드

    func testSummaryCardSitsAfterTodaysTenAndCountsReadAndLiked() async {
        let pages = ShortsPages(items: 14, tail: true)
        XCTAssertEqual(pages.count, 16)
        XCTAssertEqual(pages.kind(9), .item(9))
        XCTAssertEqual(pages.kind(10), .summary)
        XCTAssertEqual(pages.kind(11), .item(10))
        XCTAssertEqual(pages.kind(15), .tail)
        XCTAssertEqual(pages.pageOf(item: 10), 11)
        XCTAssertEqual(pages.pageOf(item: 3), 3)
        XCTAssertNil(ShortsPages(items: 10, tail: true).summaryAt)
        XCTAssertEqual(ShortsPages(items: 10, tail: true).count, 11)
        XCTAssertEqual(ShortsPages(items: 0, tail: true).count, 0)

        let f = FakeNet()
        f.reply("/api/shorts/feed", feed(Array(1...14), nil))
        f.reply("POST /api/verses/2/like", likeReply(true, 1))
        f.reply("POST /api/verses/3/like", likeReply(true, 1))
        let m = model(f)
        await m.open()
        await m.onPageIndex(1); await m.toggleLike(2)
        await m.onPageIndex(2); await m.toggleLike(3)
        await m.onPageIndex(7)
        await m.onPageIndex(10) // 끝 카드 — 구절 자리는 그대로
        XCTAssertEqual(m.page, 7)
        await m.onPageIndex(11)
        XCTAssertEqual(m.items[m.page].verseId, 11)
        XCTAssertEqual(m.seen, [1, 2, 3, 8, 11])
        XCTAssertEqual(m.likedNow, [2, 3])
        XCTAssertEqual(ShortsCopy.summary(read: 4, liked: 2), "오늘 4절을 읽었어요 · 마음에 담은 구절 2")
        XCTAssertEqual(ShortsCopy.progress(4), "오늘의 말씀 4/10")
    }

    // MARK: 겉모습

    func testVerseFontShrinksWithLength() {
        XCTAssertEqual(ShortsLook.fontPt(10), 30)
        XCTAssertEqual(ShortsLook.fontPt(40), 30)
        XCTAssertEqual(ShortsLook.fontPt(100), 26, accuracy: 0.01)
        XCTAssertEqual(ShortsLook.fontPt(160), 22)
        XCTAssertEqual(ShortsLook.fontPt(400), 22)
        let sizes = stride(from: 0, through: 300, by: 10).map { ShortsLook.fontPt($0) }
        XCTAssertTrue(zip(sizes, sizes.dropFirst()).allSatisfy { $1 <= $0 })
    }

    func testFitPicksTheLargestSizeThatFits() {
        XCTAssertEqual(ShortsLook.fitPt(30) { $0 <= 24 }, 24)
        XCTAssertEqual(ShortsLook.fitPt(30) { _ in true }, 30)
        XCTAssertEqual(ShortsLook.fitPt(30) { _ in false }, ShortsLook.fitMinPt, "아무것도 안 들어가면 바닥")
        XCTAssertEqual(ShortsLook.fitPt(8) { _ in true }, ShortsLook.fitMinPt)
        XCTAssertEqual(ShortsLook.fitPt(22) { $0 <= 17.3 }, 17, "눈금 사이 기준 → 그 아래 첫 눈금")
        var n = 0
        _ = ShortsLook.fitPt(30) { n += 1; return $0 <= 12 }
        XCTAssertLessThanOrEqual(n, 8, "이분 탐색(40 눈금 → 8회 안쪽)")
        XCTAssertEqual(ShortsLook.fitMinPt, 10)
        XCTAssertEqual(ShortsLook.fitStepPt, 0.5)
    }

    /// 실제 글꼴 측정 — 맞춤 크기에서 본문이 칸 안에 들고, 짧은 절은 줄이지 않는다
    func testFittedVerseReallyFitsTheBox() {
        let long = String(repeating: "여호와는 나의 목자시니 내게 부족함이 없으리로다 ", count: 12)
        let w: CGFloat = 260, h: CGFloat = 300
        let pt = ShortsFittedVerse.size(long, width: w, height: h)
        XCTAssertLessThan(pt, ShortsLook.fontPt(long.count))
        XCTAssertGreaterThanOrEqual(pt, ShortsLook.fitMinPt)
        XCTAssertLessThanOrEqual(ShortsLook.textHeight(long, pt: pt, width: w), h)
        if pt > ShortsLook.fitMinPt {
            XCTAssertGreaterThan(ShortsLook.textHeight(long, pt: pt + ShortsLook.fitStepPt, width: w), h - 2, "한 눈금 크면 넘친다")
        }
        let short = "예수께서 우셨더라"
        let base = UIFontMetrics(forTextStyle: .title2).scaledValue(for: ShortsLook.fontPt(short.count))
        XCTAssertEqual(ShortsFittedVerse.size(short, width: 300, height: 600), base)
        XCTAssertNotNil(UIFont(name: ShortsLook.verseFontName, size: 20), "본문 글꼴(고운돋움)이 앱에 실렸다")
    }

    func testHighContrastDropsTheBackgroundAndTheScrimKeepsTextReadable() {
        XCTAssertTrue(ShortsLook.useBackground(highContrast: false, reduceTransparency: false, hasImages: true))
        XCTAssertFalse(ShortsLook.useBackground(highContrast: true, reduceTransparency: false, hasImages: true), "대비 높이기")
        XCTAssertFalse(ShortsLook.useBackground(highContrast: false, reduceTransparency: true, hasImages: true), "투명도 줄이기")
        XCTAssertFalse(ShortsLook.useBackground(highContrast: false, reduceTransparency: false, hasImages: false), "그림이 없으면 단색")
        XCTAssertEqual(ShortsLook.textTop, 0)
        XCTAssertEqual(ShortsLook.scrim.first?.at, 0)
        XCTAssertTrue(ShortsLook.scrim.allSatisfy { $0.alpha >= ShortsLook.textZoneAlpha })
        XCTAssertGreaterThanOrEqual(ShortsLook.textZoneAlpha, 0.55)
        XCTAssertGreaterThanOrEqual(ShortsLook.whiteTextContrastOverWorstCase(ShortsLook.textZoneAlpha), 4.5)
        XCTAssertGreaterThanOrEqual(ShortsLook.whiteTextContrastOverWorstCase(ShortsLook.buttonAlpha), 4.5, "단추 원도")
    }

    func testSameVerseAlwaysGetsTheSameBackground() {
        let names = (0..<30).map { "n\($0)" }
        XCTAssertEqual(ShortsBackgrounds.name(forVerse: 45318, names: names), "n\(45318 % 30)")
        XCTAssertNil(ShortsBackgrounds.name(forVerse: 7, names: []))
        XCTAssertEqual(ShortsBackgrounds.names.count, 30)
        XCTAssertEqual(Set(ShortsBackgrounds.names).count, 30)
        XCTAssertEqual(ShortsBackgrounds.name(forVerse: 30), "shorts_bg_01", "verseId % 30 번째(0부터)")
        XCTAssertEqual(ShortsBackgrounds.name(forVerse: 29), "shorts_bg_30")
        XCTAssertEqual(ShortsBackgrounds.name(forVerse: 45318), "shorts_bg_\(String(format: "%02d", 45318 % 30 + 1))")
        // 에셋 카탈로그에 30장이 다 실렸다
        for n in ShortsBackgrounds.names { XCTAssertNotNil(UIImage(named: n), n) }
        XCTAssertTrue(ShortsBackgrounds.available)
    }

    // MARK: 문구·경로

    func testShareTextQuizRouteAndLabels() throws {
        let it = ShortsItem(verseId: 18, bookId: 23, bookName: "이사야", chapter: 9, verse: 18, ref: "이사야 9:18", text: "본문 18", likeCount: 12, liked: true)
        let real = ShortsItem(verseId: 45318, bookId: 23, chapter: 9, verse: 6, ref: "이사야 9:6", text: "본문")
        XCTAssertEqual(ShortsCopy.shareText(real, origin: "https://play.example", userCode: "AB12CD34"), "이사야 9:6 — 성경 퀴즈 노트\nhttps://play.example/v/yyu-AB12CD34")
        XCTAssertFalse(ShortsCopy.shareText(it, origin: "o", userCode: nil).contains(it.text), "본문은 넣지 않는다")
        XCTAssertEqual(ShortsCopy.memorize, "퀴즈로 풀어보기")
        XCTAssertEqual(ShortsCopy.memorizePath(3), "/?mode=quiz&verse=3")
        XCTAssertEqual(AppRoute.of(ShortsCopy.memorizePath(3)), .quiz(.picked(verseId: 3, recite: false)), "그 구절 빈칸 퀴즈(고른 절, 안드로이드와 같다)")
        XCTAssertEqual(ShortsCopy.memorizeEntry(3), .picked(verseId: 3, recite: false))
        XCTAssertEqual(AppRoute.of("/shorts"), .shorts(start: nil))
        XCTAssertEqual(AppRoute.of(ShortsCopy.startPath(45318)), .shorts(start: 45318))
        XCTAssertEqual(AppRoute.of("/shorts?start=../x"), .shorts(start: nil))
        XCTAssertEqual(AppRoute.of("/shorts?start=1234567"), .shorts(start: nil))
        XCTAssertEqual(ShortsCopy.likeDescription(12, liked: true), "좋아요 12개, 누름")
        XCTAssertEqual(ShortsCopy.likeDescription(0, liked: false), "좋아요 0개")
        XCTAssertEqual(ShortsCopy.pageDescription(it), "이사야 9:18, 본문 18, 좋아요 12개, 누름")
        XCTAssertEqual(ShortsCopy.sourceLabel("curated"), "오늘의 말씀")
        XCTAssertEqual(ShortsCopy.sourceLabel("start"), "고른 구절")
        XCTAssertNil(ShortsCopy.sourceLabel("fallback"))
        XCTAssertEqual(ShortsCopy.coverTitle, "말씀 쇼츠 보기")
        XCTAssertEqual(ShortsCopy.coverBadge, "재미있는 성경이야기") // 12-18 시안 C — 안드로이드 COVER_BADGE 와 같은 글자
        XCTAssertEqual(ShortsCopy.coverText, "짧은 영상과 말씀 구절을 쇼츠로 만나 보세요")
        XCTAssertEqual(ShortsCopy.close, "쇼츠 닫기")
    }

    func testCoachMarkIsAppOnlyAndShownOnce() {
        XCTAssertFalse(Onboarding.Hint.allCases.contains { $0.id == ShortsCoachMark.id }, "공용 안내 목록 밖")
        XCTAssertFalse(Onboarding.seedWrites(introSeen: true) { _ in false }.contains(ShortsCoachMark.id), "기존 사용자 seed 에도 들지 않는다")
        XCTAssertEqual(ShortsCoachMark.key, Onboarding.storeKey(ShortsCoachMark.id))
        XCTAssertFalse(ShortsCoachMark.shouldShow(introSeen: false, seen: false, showing: false), "환영 안내 전에는 없다")
        XCTAssertTrue(ShortsCoachMark.shouldShow(introSeen: true, seen: false, showing: false))
        XCTAssertTrue(ShortsCoachMark.shouldShow(introSeen: true, seen: true, showing: true), "이번 방문 동안은 남는다")
        XCTAssertFalse(ShortsCoachMark.shouldShow(introSeen: true, seen: true, showing: false), "다음 방문에는 안 뜬다")

        let name = "shorts-coach-\(UUID().uuidString)"
        let d = UserDefaults(suiteName: name)!
        d.removePersistentDomain(forName: name)
        XCTAssertFalse(ShortsCoachMark.takeTurn(introSeen: false, defaults: d))
        XCTAssertTrue(ShortsCoachMark.takeTurn(introSeen: true, defaults: d))
        XCTAssertFalse(ShortsCoachMark.takeTurn(introSeen: true, defaults: d), "한 번만")
        // 「앱 사용법 다시 보기」가 초기화한다
        Onboarding(defaults: d).resetAll()
        XCTAssertFalse(d.bool(forKey: ShortsCoachMark.key))
    }

    func testCoverUsesTheFirstVerseAndIsRememberedOrHiddenWhenOff() async {
        let f = FakeNet()
        ShortsCover.remember(nil)
        f.reply("/api/shorts/feed", feed([31, 32], "c1"))
        let first = await ShortsCover.load(net: f.net)
        XCTAssertEqual(first, .cover(.init(verseId: 31, ref: "이사야 9:31", text: "본문 31", count: 2)))
        let n = f.feedRequests.count
        _ = await ShortsCover.load(net: f.net)
        XCTAssertEqual(f.feedRequests.count, n, "기억한 동안은 다시 묻지 않는다")
        XCTAssertNil(ShortsCover.fresh(now: Date().addingTimeInterval(ShortsCover.ttl + 1)))

        ShortsCover.remember(nil)
        f.reply("/api/shorts/feed", http(503, code: "shorts_off"))
        let off = await ShortsCover.load(net: f.net)
        XCTAssertEqual(off, .off)
        f.reply("/api/shorts/feed", feed([], nil))
        let empty = await ShortsCover.load(net: f.net)
        XCTAssertEqual(empty, .empty)
        f.reply("/api/shorts/feed", .network(message: NetworkMessages.offline))
        let failed = await ShortsCover.load(net: f.net)
        XCTAssertEqual(failed, .failed)
        ShortsCover.remember(nil)
    }

    func testHomeOrderMatchesAndroid() {
        // 안드로이드 HomeScreen — 머리줄 → 계정 줄 → 쇼츠 → 퀴즈 → 진입 줄…배너. iOS 에만 있던 오늘의 말씀 칸은 뺐다(2026-12-09)
        XCTAssertEqual(HomeSection.order, [.account, .newYearWord, .shorts, .eventCard, .quiz, .due, .course, .journey, .seasons, .deeper, .banner])
        XCTAssertEqual(HomeSection.top, [.account, .newYearWord, .shorts, .eventCard],
                       "퀴즈 위 — 신년 말씀 배너는 쇼츠 바로 위, 받지 않은 이벤트 카드는 쇼츠 바로 아래(12-15)")
        XCTAssertEqual(HomeSection.bottom, [.due, .course, .journey, .seasons, .deeper, .banner], "퀴즈 아래")
    }
}

/// 앱 표지 머리말(2026-11-30) — 서버 lib/acquisition.ts 의 꼴 「ios/<판>」
final class ClientTagTests: XCTestCase {
    func testClientTagShape() {
        XCTAssertEqual(ApiClient.clientHeader, "x-bq-client")
        XCTAssertEqual(ApiClient.clientTag(version: "1.0.0"), "ios/1.0.0")
    }
}

/// 12-19 「iOS 는 안드와 같게」 — 말씀·영상 쇼츠 모양·로그인 뒤 돌아오기(안드로이드 Shorts.kt·ShortsVideoFeed.kt·ShortsModels.kt)
final class ShortsAndroidLookTests: XCTestCase {
    /// 「로그인하기」 — /login?next=/shorts?start=절, 앱 경로 해석기가 next 를 그대로 돌려준다(LoginNext)
    func testLoginPathReturnsToVerse() {
        XCTAssertEqual(ShortsCopy.loginPath(31102), "/login?next=%2Fshorts%3Fstart%3D31102")
        XCTAssertEqual(CommonRoute(path: ShortsCopy.loginPath(31102)), .login(deleted: false, next: "/shorts?start=31102"))
        XCTAssertEqual(LoginNext.safe(ShortsCopy.startPath(31102)), "/shorts?start=31102")
    }

    /// 「더 보기」 그림은 가운데 말줄임표 ⋯(U+22EF) — 말씀·영상 쇼츠 같다
    func testMoreGlyphIsMidlineEllipsis() {
        XCTAssertEqual(ShortsCopy.moreGlyph, "⋯")
        XCTAssertEqual(ShortsCopy.moreGlyph.unicodeScalars.map(\.value), [0x22EF])
        XCTAssertNotEqual(ShortsCopy.moreGlyph, "…")
    }

    /// 안드로이드 수치 — 단추·알약·전환·소리 바탕 0.55, ✕ 0.35, 맨 위 칸 48, 위 겹침막 120, 영상 아래 겹침막 200·0.55, 주 알약 글자 333C2E
    func testLookConstantsMatchAndroid() {
        XCTAssertEqual(ShortsLook.buttonAlpha, 0.55)
        XCTAssertEqual(ShortsLook.closeAlpha, 0.35)
        XCTAssertEqual(ShortsLook.topControl, 48)
        XCTAssertEqual(ShortsLook.topScrimHeight, 120)
        XCTAssertEqual(ShortsLook.videoBottomScrimHeight, 200)
        XCTAssertEqual(ShortsLook.videoBottomScrimAlpha, 0.55)
        XCTAssertEqual(ShortsLook.primaryPillInk, 0x333C2E)
        XCTAssertEqual(ShortsLook.topScrim.map { $0.alpha }, [0.45, 0])
    }
}
