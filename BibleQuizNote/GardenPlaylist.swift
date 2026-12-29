import Combine
import SwiftUI

// 내 정원 듣기 — 안드로이드 nativeui/Playlist.kt(PlaylistController)·GardenScreens.kt PlaylistCard, 웹 components/GardenPlaylist.tsx 와 같은 문장·순서.
// GET /api/garden/playlist?mode=due|order|fruits → {premium,total,limited,items:[{verseId,reference,text,stage}]}.
// 범위는 서버가 정한다 — 무료는 앞 3구절(FREE_GARDEN_PLAYLIST_PREVIEW)만 오고 limited=true, 구독은 전체. 앱은 늘리지 못한다.
// 재생은 퀴즈 경로 낭독(TTSPath.quiz, 속도 1.0)을 기존 낭독기(Narrator)로 이어 읽는다 — 새 재생기를 두지 않는다.
// 따라 읽기는 절 사이 10초 쉼(Narrator 의 따라 말할 시간), 끝나면 반복이 켜진 경우만 처음으로. 듣기만으로는 자라지 않는다.

struct PlaylistItem: Decodable, Equatable {
    let verseId: Int
    let reference: String
    var text: String = ""
    var stage: Int = 0

    private enum CodingKeys: String, CodingKey { case verseId, reference, text, stage }
    init(verseId: Int, reference: String, text: String = "", stage: Int = 0) {
        self.verseId = verseId; self.reference = reference; self.text = text; self.stage = stage
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        verseId = try c.decode(Int.self, forKey: .verseId)
        reference = try c.decode(String.self, forKey: .reference)
        text = try c.decodeIfPresent(String.self, forKey: .text) ?? ""
        stage = try c.decodeIfPresent(Int.self, forKey: .stage) ?? 0
    }
}

struct PlaylistReply: Decodable, Equatable {
    let premium: Bool
    let total: Int
    let limited: Bool
    let items: [PlaylistItem]
}

enum GardenPlaylist {
    static let modes: [(id: String, label: String)] = [("due", "물 줄 말씀"), ("order", "성경 순서"), ("fruits", "열매만")]
    static let modeIds: Set<String> = ["due", "order", "fruits"]
    /// lib/constants.ts FREE_GARDEN_PLAYLIST_PREVIEW
    static let freePreview = 3
    /// 웹 FOLLOW_GAP_MS 10000 (12-09 사용자: 3초는 짧다)
    static let followGapSeconds = 10
    static let title = "내 정원 듣기"

    // 문장 — 안드로이드 PlaylistCard 와 같다
    static func closedLabel(premium: Bool, planted: Int) -> String {
        premium ? "🎧 내 정원 듣기 — 처음부터 전체 \(planted)곡" : bqCopy("🎧 내 정원 듣기 — 무료 3구절")
    }
    static var limitedHead: String { bqCopy("무료는 3곡까지 미리 들을 수 있어요") }
    static let intro = "말씀을 들으며 기다려보세요. 듣기만으로 성장하지는 않아요. 물 줄 시간이 되면 복습에서 정답을 맞혀주세요. 배경 음악은 낭독과 함께 그대로 흘러요. 마지막 자리는 이 기기에 남고, 다른 계정과 섞이지 않아요."
    static let loadFailed = "들을 말씀을 불러오지 못했어요. 다시 불러와 주세요."
    static let loadingText = "들을 말씀을 불러오는 중…"
    static var empty: String { bqCopy("이 목록에 들을 말씀이 아직 없어요") }
    static let failed = "낭독을 재생하지 못했어요. 다시 시도하거나 다음 구절로 넘어갈 수 있어요."
    static func limitedFoot(total: Int) -> String { "무료는 3구절 맛보기예요. 심은 \(total)구절 전체 듣기는 구독 회원이 이용할 수 있어요." }
    static func resumed(_ i: Int, _ ref: String) -> String { "지난번 \(i + 1)번째 · \(ref)부터 이어서 틀었어요" }
    static func paused(_ i: Int, _ ref: String) -> String { "지난번 \(i + 1)번째 · \(ref)에서 멈췄어요" }
    static func status(_ word: String, count: Int, idx: Int, ref: String) -> String { "\(word) · 전체 \(count)곡 중 \(idx + 1)번째 · \(ref)" }
    /// 상태 낱말 — 안드로이드 PlaylistCard: 재생 중 · 불러오는 중(음원을 받는 동안) · 멈춤. 잠금 화면 일시 정지는 멈춤
    static func word(playing: Bool, paused: Bool, buffering: Bool) -> String {
        if paused { return "멈춤" }
        if buffering { return "불러오는 중" }
        return playing ? "재생 중" : "멈춤"
    }
    /// 가운데 큰 단추 글자 — 안드로이드와 같은 차례(멈춤 → 불러오는 중… → 이어 듣기 → 듣기)
    static func toggleLabel(playing: Bool, paused: Bool, buffering: Bool, canResume: Bool) -> String {
        if buffering && !paused { return "불러오는 중…" }
        if playing && !paused { return "⏸ 멈춤" }
        return canResume ? "▶ 이어 듣기" : "▶ 듣기"
    }

    static func path(mode: String) -> String { "/api/garden/playlist?mode=\(mode)" }

    /// 손님 세션을 먼저 굽고(문서 요청) 받는다 — 안드로이드 api.ensureSession() 과 같다
    static let liveFetch: (String) async -> Data? = { path in
        await ApiClient.shared.ensureSession()
        if case .ok(_, let d) = await ApiClient.shared.get(path) { return d }
        return nil
    }

    /// 응답 해석 — 네 키가 다 있고 모양이 맞을 때만(안드로이드 PlaylistController.load 의 검사와 같다). 아니면 nil(「다시 불러오기」)
    static func parse(_ data: Data) -> PlaylistReply? {
        guard let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              ["premium", "total", "limited", "items"].allSatisfy({ obj[$0] != nil }),
              let r = try? JSONDecoder().decode(PlaylistReply.self, from: data), valid(r) else { return nil }
        return r
    }

    static func valid(_ r: PlaylistReply) -> Bool {
        guard r.total >= r.items.count, Set(r.items.map(\.verseId)).count == r.items.count,
              r.items.allSatisfy({ $0.verseId > 0 && !$0.reference.trimmingCharacters(in: .whitespaces).isEmpty && (0...4).contains($0.stage) }) else { return false }
        return r.premium
            ? !r.limited && r.total == r.items.count
            : r.items.count == min(freePreview, r.total) && r.limited == (r.total > r.items.count)
    }

    /// i 번째부터 끝까지 읽을 차례(퀴즈 경로 낭독)
    static func queue(_ items: [PlaylistItem], from i: Int) -> [(id: Int, path: String)] {
        guard items.indices.contains(i) else { return [] }
        return items[i...].map { ($0.verseId, TTSPath.quiz($0.verseId)) }
    }

    /// 목록을 다 읽은 뒤 — 반복이 켜졌으면 처음(0), 아니면 멈춤(nil)
    static func afterEnd(count: Int, repeatOn: Bool) -> Int? { repeatOn && count > 0 ? 0 : nil }
}

/// 모드별 마지막 자리(웹 localStorage bq_playlist_resume, 안드로이드 SharedResumeStore) — 계정마다 따로.
struct PlaylistResumeStore {
    var read: (_ mode: String) -> Int?
    var write: (_ mode: String, _ verseId: Int) -> Void

    /// 주인 = 자격 쿠키 해시(CommentaryStore.owner). 자격이 없으면 읽지도 쓰지도 않는다 — 다른 계정과 섞이지 않는다.
    static let live: PlaylistResumeStore = {
        func key(_ mode: String) -> String? {
            guard GardenPlaylist.modeIds.contains(mode), let owner = CommentaryStore.owner(origin: ApiClient.shared.origin) else { return nil }
            return "playlist.resume.\(owner).\(mode)"
        }
        return PlaylistResumeStore(
            read: { mode in key(mode).flatMap { k in let v = UserDefaults.standard.integer(forKey: k); return v > 0 ? v : nil } },
            write: { mode, verseId in if verseId > 0, let k = key(mode) { UserDefaults.standard.set(verseId, forKey: k) } })
    }()
}

/// 재생 — 기존 낭독기(Narrator)에 묶는다. 시험은 가짜로 바꾼다
struct PlaylistAudio {
    var current: @MainActor () -> Int?
    var paused: @MainActor () -> Bool
    var play: @MainActor (_ verses: [(id: Int, path: String)], _ gapSeconds: Int) -> Void
    var setGap: @MainActor (_ seconds: Int) -> Void
    var resume: @MainActor () -> Void
    var stop: @MainActor () -> Void
    /// 음원을 받는 중인가(저장본이 없을 때) — 「불러오는 중」. 시험의 가짜는 늘 false
    var buffering: @MainActor () -> Bool = { false }

    static let live = PlaylistAudio(
        current: { Narrator.shared.current },
        paused: { Narrator.shared.paused },
        play: { verses, gap in Narrator.shared.play(verses: verses, title: GardenPlaylist.title, options: Narrator.Options(gapSeconds: gap)) },
        setGap: { Narrator.shared.setGap(seconds: $0) },
        resume: { Narrator.shared.resume() },
        stop: { Narrator.shared.stop() },
        buffering: { Narrator.shared.loading })
}

@MainActor
final class GardenPlaylistModel: ObservableObject {
    @Published private(set) var open = false
    @Published private(set) var mode = "due"
    @Published private(set) var loading = false
    @Published private(set) var error = false
    @Published private(set) var items: [PlaylistItem] = []
    @Published private(set) var limited = false
    @Published private(set) var total = 0
    @Published private(set) var idx = 0
    /// 이 목록이 낭독기를 잡고 읽는 중(따라 읽기 쉼 포함)
    @Published private(set) var playing = false
    @Published private(set) var failedIdx: Int?
    @Published private(set) var follow = true
    @Published private(set) var repeatOn = false
    /// 자리가 있었고 자동으로 틀지 않았다 — 「여기서 이어 듣기」
    @Published private(set) var resumeIdx: Int?
    /// 자리에서 자동으로 이어 틀었다 — 「처음부터 듣기」
    @Published private(set) var resumedIdx: Int?

    private let fetch: (String) async -> Data?
    private let audio: PlaylistAudio
    private let store: PlaylistResumeStore
    private let owner: () -> String?
    private var gen = 0
    private var actor: String?
    private var hidden = false
    private var reopen = false
    private var bag: Set<AnyCancellable> = []

    init(fetch: @escaping (String) async -> Data? = GardenPlaylist.liveFetch,
         audio: PlaylistAudio = .live, store: PlaylistResumeStore = .live,
         owner: @escaping () -> String? = { CommentaryStore.owner(origin: ApiClient.shared.origin) }) {
        self.fetch = fetch
        self.audio = audio
        self.store = store
        self.owner = owner
    }

    /// 낭독기의 상태 변화를 받는다 — @Published 는 값이 바뀌기 전에 알리므로, 낭독기가 한 차례를 다 마친 뒤에 읽도록 다음 차례로 미룬다
    func bind(_ narrator: Narrator) {
        guard bag.isEmpty else { return }
        narrator.$current.sink { [weak self] v in Task { @MainActor in self?.audioCurrent(v) } }.store(in: &bag)
        narrator.$finishedAt.sink { [weak self] v in Task { @MainActor in self?.audioFinished(v) } }.store(in: &bag)
        narrator.$failedVerse.sink { [weak self] v in Task { @MainActor in self?.audioFailed(v) } }.store(in: &bag)
        // 받는 중 ↔ 재생 중이 바뀌면 상태 줄·단추를 다시 그린다(값이 바뀐 뒤에 읽도록 다음 차례로)
        narrator.$loading.removeDuplicates().sink { [weak self] _ in Task { @MainActor in self?.objectWillChange.send() } }.store(in: &bag)
    }

    var current: PlaylistItem? { items.indices.contains(idx) ? items[idx] : nil }
    /// 잠금 화면에서 일시 정지했다
    var paused: Bool { playing && audio.paused() }
    /// 이 목록이 튼 낭독의 음원을 받는 중
    var buffering: Bool { playing && audio.buffering() }

    // MARK: 열고 닫기

    /// 닫힌 단추 — 열면서 바로 튼다(자리가 있으면 거기서)
    func openAndPlay() async {
        hidden = false
        open = true
        await load(mode, autoPlay: true)
    }

    func close() {
        stop()
        reopen = false
        resetList(open: false)
    }

    /// 화면을 떠났다 — 멈추고 접는다. 돌아오면 [resumeVisible] 이 다시 연다(틀지는 않는다)
    func hide() {
        if !hidden { reopen = open }
        hidden = true
        stop()
        resetList(open: false)
    }

    func resumeVisible() async {
        guard hidden else { return }
        hidden = false
        if reopen {
            open = true
            await load(mode, autoPlay: false)
        }
    }

    func setMode(_ m: String) async {
        guard !hidden, GardenPlaylist.modeIds.contains(m), m != mode else { return }
        stop()
        mode = m
        await load(m, autoPlay: false)
    }

    func toggleFollow() {
        follow.toggle()
        if playing { audio.setGap(follow ? GardenPlaylist.followGapSeconds : 0) }
    }

    func toggleRepeat() { repeatOn.toggle() }

    private func resetList(open o: Bool) {
        open = o
        loading = false
        error = false
        items = []
        limited = false
        total = 0
        idx = 0
        failedIdx = nil
        resumeIdx = nil
        resumedIdx = nil
    }

    // MARK: 불러오기

    func load(_ m: String, autoPlay: Bool) async {
        guard !hidden, open, GardenPlaylist.modeIds.contains(m) else { return }
        stop()
        gen += 1
        let ticket = gen
        mode = m
        resetList(open: true)
        loading = true
        let who = owner()
        actor = who
        let data = await fetch(GardenPlaylist.path(mode: m))
        guard ticket == gen, !hidden, open else { return }
        // 받는 사이 계정이 바뀌었다 — 그 목록은 다른 사람 것이다
        guard owner() == who, let r = data.flatMap(GardenPlaylist.parse) else {
            loading = false
            error = true
            return
        }
        let saved = store.read(m).flatMap { v in r.items.firstIndex { $0.verseId == v } }
        loading = false
        items = r.items
        limited = r.limited
        total = r.total
        idx = saved ?? 0
        resumeIdx = autoPlay ? nil : saved
        resumedIdx = autoPlay ? saved : nil
        if autoPlay && !r.items.isEmpty { playAt(saved ?? 0, keepResumed: true) }
    }

    // MARK: 재생

    func playAt(_ i: Int, keepResumed: Bool = false) {
        guard !loading, open, !hidden, items.indices.contains(i) else { return }
        if owner() != actor {
            // 계정이 바뀌었다 — 옛 목록을 읽지 않고 다시 받는다
            stop()
            Task { await load(mode, autoPlay: false) }
            return
        }
        gen += 1
        store.write(mode, items[i].verseId)
        idx = i
        failedIdx = nil
        resumeIdx = nil
        if !keepResumed { resumedIdx = nil }
        audio.play(GardenPlaylist.queue(items, from: i), follow ? GardenPlaylist.followGapSeconds : 0)
        playing = audio.current() != nil
    }

    /// 듣기/멈춤 — 안드로이드와 같다(멈추면 다음에 그 자리부터). 잠금 화면에서 일시 정지했으면 이어 읽는다
    func toggle() {
        if paused { audio.resume(); objectWillChange.send(); return }
        if playing { stop() } else { playAt(resumeIdx ?? idx) }
    }

    func next() { playAt(idx + 1) }
    func prev() { playAt(max(0, idx - 1)) }

    func stop() {
        let mine = playing
        playing = false
        if mine { audio.stop() }
    }

    // MARK: 낭독기 소식

    func audioCurrent(_ id: Int?) {
        guard playing, let id else { return }
        guard let i = items.firstIndex(where: { $0.verseId == id }) else {
            // 다른 화면이 낭독기를 가져갔다
            playing = false
            return
        }
        if i != idx { idx = i }
        store.write(mode, id)
    }

    /// 목록 끝까지 읽었다 — 반복이면 처음부터, 아니면 멈춤
    func audioFinished(_ id: Int?) {
        guard playing, let id, id == items.last?.verseId else { return }
        if let first = GardenPlaylist.afterEnd(count: items.count, repeatOn: repeatOn) {
            playAt(first)
        } else {
            playing = false
        }
    }

    func audioFailed(_ id: Int?) {
        guard playing, let id, let i = items.firstIndex(where: { $0.verseId == id }) else { return }
        playing = false
        idx = i
        failedIdx = i
    }
}

/// 정원 첫 화면의 「내 정원 듣기」 — 안드로이드 PlaylistCard 와 같은 자리(절기 카드 다음, 말씀 서재 앞)
struct GardenPlaylistCard: View {
    let premium: Bool
    let plantedCount: Int
    @StateObject private var model = GardenPlaylistModel()
    @ObservedObject private var narrator = Narrator.shared

    var body: some View {
        Group {
            if model.open { panel } else { closedButton }
        }
        .onAppear {
            model.bind(narrator)
            Task { await model.resumeVisible() }
        }
        .onDisappear { model.hide() }
    }

    // 웹 GardenPlaylist 닫힌 단추 — 진녹 그라데이션(#3c5136→#5f7d58) 굵은 흰 글자
    private var closedButton: some View {
        Button { Task { await model.openAndPlay() } } label: {
            Text(GardenPlaylist.closedLabel(premium: premium, planted: plantedCount))
                .font(.body.weight(.bold))
                .multilineTextAlignment(.center)
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, minHeight: 48)
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .background(LinearGradient(colors: [Bq.rgb(0x3C5136), Bq.rgb(0x5F7D58)], startPoint: .leading, endPoint: .trailing),
                            in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .shadow(color: Bq.rgb(0x3C5136).opacity(0.3), radius: 6, y: 3)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("garden.playlist.open")
    }

    private var panel: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("🎧 내 정원 듣기").font(.headline).foregroundStyle(Bq.title).accessibilityAddTraits(.isHeader)
                Spacer()
                Button("접기") { model.close() }.font(.subheadline)
            }
            if model.limited { Text(GardenPlaylist.limitedHead).font(.subheadline).foregroundStyle(Bq.body) }
            Text(GardenPlaylist.intro).font(.subheadline).foregroundStyle(Bq.muted)
            HStack(spacing: 6) {
                ForEach(GardenPlaylist.modes, id: \.id) { m in
                    chip(m.label, on: model.mode == m.id) { Task { await model.setMode(m.id) } }
                }
            }
            if model.error {
                Text(GardenPlaylist.loadFailed).foregroundStyle(Bq.body)
                Button("다시 불러오기") { Task { await model.load(model.mode, autoPlay: false) } }.buttonStyle(SecondaryButtonStyle())
            } else if model.loading {
                Text(GardenPlaylist.loadingText).foregroundStyle(Bq.muted)
            } else if model.items.isEmpty {
                Text(GardenPlaylist.empty).foregroundStyle(Bq.body)
            } else {
                player
            }
        }
        .bqCard()
    }

    @ViewBuilder private var player: some View {
        if let i = model.resumedIdx, model.items.indices.contains(i) {
            HStack {
                Text(GardenPlaylist.resumed(i, model.items[i].reference)).font(.subheadline)
                Spacer()
                Button("처음부터 듣기") { model.playAt(0) }.font(.subheadline)
            }
        }
        if let i = model.resumeIdx, model.items.indices.contains(i) {
            HStack {
                Text(GardenPlaylist.paused(i, model.items[i].reference)).font(.subheadline)
                Spacer()
                Button("여기서 이어 듣기") { model.playAt(i) }.font(.subheadline)
            }
        }
        let cur = model.current
        let word = GardenPlaylist.word(playing: model.playing, paused: model.paused, buffering: model.buffering)
        Text(GardenPlaylist.status(word, count: model.items.count, idx: model.idx, ref: cur?.reference ?? ""))
            .font(.subheadline).foregroundStyle(Bq.muted)
            .accessibilityAddTraits(.updatesFrequently)
        HStack(spacing: 8) {
            Button { model.prev() } label: { Text("⏮").frame(minWidth: 48, minHeight: 48) }
                .buttonStyle(SecondaryButtonStyle()).frame(width: 64)
                .accessibilityLabel("이전 구절")
            Button { model.toggle() } label: {
                Text(GardenPlaylist.toggleLabel(playing: model.playing, paused: model.paused, buffering: model.buffering, canResume: model.resumeIdx != nil))
            }
            .buttonStyle(PrimaryButtonStyle())
            .accessibilityIdentifier("garden.playlist.toggle")
            Button { model.next() } label: { Text("⏭").frame(minWidth: 48, minHeight: 48) }
                .buttonStyle(SecondaryButtonStyle()).frame(width: 64)
                .accessibilityLabel("다음 구절")
        }
        if let c = cur {
            Text("\(model.idx + 1)/\(model.items.count) · \(c.reference)").font(.subheadline.weight(.bold)).foregroundStyle(Bq.title)
            Text(c.text).font(Bq.display(17, relativeTo: .body)).foregroundStyle(Bq.body).lineSpacing(6)
        }
        if let i = model.failedIdx {
            Text(GardenPlaylist.failed).font(.subheadline).foregroundStyle(Bq.rgb(0xB45309))
            HStack {
                Button("이 구절 다시 듣기") { model.playAt(i) }.font(.subheadline)
                Button("다음 구절 듣기") { model.playAt(i + 1) }.font(.subheadline)
            }
        }
        HStack(spacing: 6) {
            chip("🗣 따라 읽기 10초", on: model.follow) { model.toggleFollow() }
            chip("🔁 반복", on: model.repeatOn) { model.toggleRepeat() }
        }
        if model.limited {
            // 웹 결제로 보내는 단추는 두지 않는다 — 앱 안 구독(StoreKit)이 켜졌을 때만 「구독하기」(SubscribeCta, 안드로이드 playlist)
            Text(GardenPlaylist.limitedFoot(total: model.total)).font(.subheadline).foregroundStyle(Bq.body)
            SubscribeCta(from: "playlist")
        }
    }

    private func chip(_ label: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label)
                .font(.subheadline)
                .foregroundStyle(on ? Bq.onAccent : Bq.body)
                .padding(.horizontal, 12)
                .frame(minHeight: 44)
                .background(on ? Bq.accent : Bq.card, in: Capsule())
                .overlay(Capsule().stroke(Bq.line, lineWidth: on ? 0 : 1))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}
