import XCTest
@testable import BibleQuizNote

/// 내 정원 듣기 — 응답 해석(서버 app/api/garden/playlist/route.ts 계약)과 재생 순서. 안드로이드 PlaylistTest 와 같은 흐름.
@MainActor
final class GardenPlaylistTests: XCTestCase {
    private func data(_ s: String) -> Data { s.data(using: .utf8)! }

    private let freeDue = """
    {"premium":false,"total":5,"limited":true,"items":[{"verseId":11,"reference":"창 1:1","text":"태초에","stage":1},{"verseId":12,"reference":"창 1:2"},{"verseId":13,"reference":"창 1:3"}]}
    """

    // MARK: 응답 해석

    func testParsesFreePreviewAndPremiumReplies() {
        let free = GardenPlaylist.parse(data(freeDue))
        XCTAssertEqual(free?.items.map(\.verseId), [11, 12, 13])
        XCTAssertEqual(free?.limited, true)
        XCTAssertEqual(free?.items.first?.text, "태초에")
        XCTAssertEqual(free?.items.last?.text, "", "text 가 없어도 읽는다")

        let premium = GardenPlaylist.parse(data("""
        {"premium":true,"total":4,"limited":false,"items":[{"verseId":1,"reference":"창 1:1","stage":4},{"verseId":2,"reference":"창 1:2"},{"verseId":3,"reference":"창 1:3"},{"verseId":4,"reference":"창 1:4"}]}
        """))
        XCTAssertEqual(premium?.items.count, 4, "구독은 전체")

        let small = GardenPlaylist.parse(data(#"{"premium":false,"total":2,"limited":false,"items":[{"verseId":1,"reference":"a"},{"verseId":2,"reference":"b"}]}"#))
        XCTAssertEqual(small?.items.count, 2, "무료라도 3구절 이하면 전부·limited=false")
        XCTAssertNotNil(GardenPlaylist.parse(data(#"{"premium":false,"total":0,"limited":false,"items":[]}"#)))
    }

    func testRejectsMalformedOrInconsistentReplies() {
        // 손님 세션이 없을 때 서버는 {items:[],limited:false} 만 준다 — 네 키가 없으면 버린다
        XCTAssertNil(GardenPlaylist.parse(data(#"{"items":[],"limited":false}"#)))
        // 무료인데 3구절을 넘게 줬다 — 앱이 범위를 넓히지 않는다
        XCTAssertNil(GardenPlaylist.parse(data(#"{"premium":false,"total":4,"limited":true,"items":[{"verseId":1,"reference":"a"},{"verseId":2,"reference":"b"},{"verseId":3,"reference":"c"},{"verseId":4,"reference":"d"}]}"#)))
        // limited 가 total 과 맞지 않는다
        XCTAssertNil(GardenPlaylist.parse(data(#"{"premium":false,"total":5,"limited":false,"items":[{"verseId":1,"reference":"a"},{"verseId":2,"reference":"b"},{"verseId":3,"reference":"c"}]}"#)))
        // 구독인데 잘렸다
        XCTAssertNil(GardenPlaylist.parse(data(#"{"premium":true,"total":3,"limited":true,"items":[{"verseId":1,"reference":"a"}]}"#)))
        // 같은 절 두 번·빈 표기·단계 범위 밖
        XCTAssertNil(GardenPlaylist.parse(data(#"{"premium":true,"total":2,"limited":false,"items":[{"verseId":1,"reference":"a"},{"verseId":1,"reference":"a"}]}"#)))
        XCTAssertNil(GardenPlaylist.parse(data(#"{"premium":true,"total":1,"limited":false,"items":[{"verseId":1,"reference":" "}]}"#)))
        XCTAssertNil(GardenPlaylist.parse(data(#"{"premium":true,"total":1,"limited":false,"items":[{"verseId":1,"reference":"a","stage":5}]}"#)))
        XCTAssertNil(GardenPlaylist.parse(data("not json")))
    }

    func testQueueUsesQuizNarrationPathAndLabels() {
        let items = [PlaylistItem(verseId: 11, reference: "a"), PlaylistItem(verseId: 12, reference: "b"), PlaylistItem(verseId: 13, reference: "c")]
        let q = GardenPlaylist.queue(items, from: 1)
        XCTAssertEqual(q.map(\.id), [12, 13])
        XCTAssertEqual(q.first?.path, "/api/tts?verseId=12&v=\(ttsURLVersion)")
        XCTAssertTrue(GardenPlaylist.queue(items, from: 3).isEmpty)
        XCTAssertEqual(GardenPlaylist.afterEnd(count: 3, repeatOn: true), 0)
        XCTAssertNil(GardenPlaylist.afterEnd(count: 3, repeatOn: false))
        XCTAssertEqual(GardenPlaylist.path(mode: "fruits"), "/api/garden/playlist?mode=fruits")
        XCTAssertEqual(GardenPlaylist.closedLabel(premium: true, planted: 7), "🎧 내 정원 듣기 — 처음부터 전체 7곡")
        XCTAssertEqual(GardenPlaylist.closedLabel(premium: false, planted: 7), "🎧 내 정원 듣기 — 무료 3구절")
        XCTAssertEqual(GardenPlaylist.limitedFoot(total: 5), "무료는 3구절 맛보기예요. 심은 5구절 전체 듣기는 구독 회원이 이용할 수 있어요.")
    }

    // MARK: 재생 순서

    private final class FakeAudio {
        var current: Int?
        var plays: [(ids: [Int], gap: Int)] = []
        var paths: [String] = []
        var gaps: [Int] = []
        var stops = 0
        var loading = false
    }

    private func make(owner: @escaping () -> String? = { "me" }, saved: [String: Int] = [:]) -> (GardenPlaylistModel, FakeAudio, Box) {
        let fake = FakeAudio()
        let box = Box(saved)
        let audio = PlaylistAudio(
            current: { fake.current },
            paused: { false },
            play: { verses, gap in fake.plays.append((verses.map(\.id), gap)); fake.paths += verses.map(\.path); fake.current = verses.first?.id },
            setGap: { fake.gaps.append($0) },
            resume: {},
            stop: { fake.stops += 1; fake.current = nil },
            buffering: { fake.loading })
        let store = PlaylistResumeStore(read: { box.saved[$0] }, write: { box.saved[$0] = $1 })
        let body = freeDue
        let model = GardenPlaylistModel(fetch: { path in
            box.fetched.append(path)
            return path == "/api/garden/playlist?mode=due" ? body.data(using: .utf8) : #"{"premium":false,"total":0,"limited":false,"items":[]}"#.data(using: .utf8)
        }, audio: audio, store: store, owner: owner)
        return (model, fake, box)
    }

    private final class Box {
        var saved: [String: Int]
        var fetched: [String] = []
        init(_ s: [String: Int]) { saved = s }
    }

    /// A20 — 음원을 받는 동안 「불러오는 중」(안드로이드 GardenScreens PlaylistCard: 재생 중 · 불러오는 중 · 멈춤)
    func testBufferingShowsLoadingWordAndButton() async {
        XCTAssertEqual(GardenPlaylist.word(playing: true, paused: false, buffering: false), "재생 중")
        XCTAssertEqual(GardenPlaylist.word(playing: true, paused: false, buffering: true), "불러오는 중")
        XCTAssertEqual(GardenPlaylist.word(playing: true, paused: true, buffering: false), "멈춤")
        XCTAssertEqual(GardenPlaylist.word(playing: false, paused: false, buffering: false), "멈춤")
        XCTAssertEqual(GardenPlaylist.toggleLabel(playing: true, paused: false, buffering: true, canResume: false), "불러오는 중…")
        XCTAssertEqual(GardenPlaylist.toggleLabel(playing: true, paused: false, buffering: false, canResume: false), "⏸ 멈춤")
        XCTAssertEqual(GardenPlaylist.toggleLabel(playing: false, paused: false, buffering: false, canResume: true), "▶ 이어 듣기")
        XCTAssertEqual(GardenPlaylist.toggleLabel(playing: false, paused: false, buffering: false, canResume: false), "▶ 듣기")

        let (m, fake, _) = make()
        await m.openAndPlay()
        XCTAssertTrue(m.playing)
        XCTAssertFalse(m.buffering)
        fake.loading = true
        XCTAssertTrue(m.buffering, "이 목록이 튼 낭독의 음원을 받는 중")
        m.stop()
        XCTAssertFalse(m.buffering, "멈춘 뒤에는 받는 중으로 보이지 않는다")
    }

    func testOpensFromSavedPlaceWalksTheListThenStops() async {
        let (m, fake, box) = make(saved: ["due": 12])
        await m.openAndPlay()
        XCTAssertEqual(box.fetched, ["/api/garden/playlist?mode=due"])
        XCTAssertTrue(m.playing)
        XCTAssertEqual(m.idx, 1)
        XCTAssertEqual(m.resumedIdx, 1, "자리에서 이어 틀었다고 알린다")
        XCTAssertEqual(fake.plays.first?.ids, [12, 13], "그 자리부터 끝까지 한 차례로 낭독기에 넘긴다")
        XCTAssertEqual(fake.plays.first?.gap, 10, "따라 읽기 기본 켜짐 — 절 사이 10초")
        XCTAssertTrue(m.limited)

        m.audioCurrent(13)
        XCTAssertEqual(m.idx, 2)
        XCTAssertEqual(box.saved["due"], 13, "지금 읽는 절을 자리로 남긴다")
        m.audioCurrent(nil)
        m.audioFinished(13)
        XCTAssertFalse(m.playing, "반복이 꺼져 있으면 끝에서 멈춘다")
        XCTAssertEqual(fake.plays.count, 1)
    }

    func testRepeatWrapsToStartAndFailureOffersRetry() async {
        let (m, fake, _) = make()
        await m.openAndPlay()
        XCTAssertEqual(fake.plays.last?.ids, [11, 12, 13])
        m.toggleRepeat()
        m.playAt(2)
        XCTAssertEqual(fake.plays.last?.ids, [13])
        m.audioFinished(13)
        XCTAssertEqual(fake.plays.last?.ids, [11, 12, 13], "반복이면 처음부터 다시")
        XCTAssertEqual(m.idx, 0)
        m.audioFailed(11)
        XCTAssertEqual(m.failedIdx, 0)
        XCTAssertFalse(m.playing)
        m.next()
        XCTAssertEqual(fake.plays.last?.ids, [12, 13])
        XCTAssertNil(m.failedIdx)
        m.prev()
        XCTAssertEqual(fake.plays.last?.ids, [11, 12, 13])
    }

    func testFollowToggleChangesGapWhilePlayingAndToggleStops() async {
        let (m, fake, _) = make()
        await m.openAndPlay()
        m.toggleFollow()
        XCTAssertEqual(fake.gaps, [0], "읽는 중이면 다음 절부터 쉼이 바뀐다")
        m.toggle()
        XCTAssertFalse(m.playing)
        XCTAssertEqual(fake.stops, 1)
        m.toggle()
        XCTAssertEqual(fake.plays.last?.gap, 0)
        XCTAssertEqual(fake.plays.last?.ids, [11, 12, 13])
    }

    func testOtherScreenTakingTheNarratorReleasesThePlaylist() async {
        let (m, _, box) = make()
        await m.openAndPlay()
        m.audioCurrent(999)
        XCTAssertFalse(m.playing)
        m.audioFinished(13)
        XCTAssertFalse(m.playing, "놓은 뒤의 끝 소식으로 다시 틀지 않는다")
        XCTAssertEqual(box.saved["due"], 11)
    }

    func testModeSwitchStopsAndShowsEmptyListAndHideReopensWithoutPlaying() async {
        let (m, fake, box) = make()
        await m.openAndPlay()
        await m.setMode("fruits")
        XCTAssertEqual(fake.stops, 1)
        XCTAssertFalse(m.playing)
        XCTAssertTrue(m.items.isEmpty)
        XCTAssertEqual(box.fetched.last, "/api/garden/playlist?mode=fruits")
        await m.setMode("bogus")
        XCTAssertEqual(m.mode, "fruits", "모르는 모드는 무시")

        m.hide()
        XCTAssertFalse(m.open)
        await m.resumeVisible()
        XCTAssertTrue(m.open)
        XCTAssertEqual(m.mode, "fruits")
        XCTAssertEqual(fake.plays.count, 1, "돌아와도 저절로 틀지 않는다")
    }

    func testResumeOfferedWithoutAutoplayAndAccountChangeDropsReply() async {
        let (m, fake, _) = make(saved: ["due": 13])
        await m.openAndPlay()
        m.close()
        await m.openAndPlay()
        XCTAssertEqual(m.idx, 2)
        m.toggle() // 멈춤
        await m.load("due", autoPlay: false)
        XCTAssertEqual(m.resumeIdx, 2, "자리가 있으면 「여기서 이어 듣기」")
        XCTAssertNil(m.resumedIdx)
        let before = fake.plays.count
        m.toggle()
        XCTAssertEqual(fake.plays.count, before + 1)
        XCTAssertEqual(fake.plays.last?.ids, [13])

        var who = "a"
        let (m2, _, _) = make(owner: { defer { who = "b" }; return who })
        await m2.openAndPlay()
        XCTAssertTrue(m2.error, "받는 사이 계정이 바뀌면 그 목록을 쓰지 않는다")
        XCTAssertTrue(m2.items.isEmpty)
    }
}
