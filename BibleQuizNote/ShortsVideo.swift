import AVFoundation
import SwiftUI
import UIKit

// 영상 쇼츠 — 말씀 쇼츠 화면 안의 「영상」 피드(2026-12-13 사용자 결정). 계약: docs/SHORTS-VIDEO-CONTRACT-20261213.md §2·§3.
// 안드로이드와 같은 글자·같은 동작. GET /api/shorts/videos(손님도) 를 화면을 열 때 한 번 받아 items 가 1개 이상일 때만 「말씀 | 영상」 전환을 보인다.
// 503(shorts_video_off·shorts_video_unavailable)·404(옛 서버)·빈 목록·받기 실패는 모두 전환을 숨긴다(오류 화면 없음).
// 영상·포스터는 공개 R2(https, MediaFetcher.publicAudioHost)의 불변 파일 — 서명·쿠키 없이 받은 주소를 그대로 쓴다(ATS 기본 허용).

/// 서버 응답의 한 편 — { id, verseId, ref, hook, seconds, width, height, videoUrl, posterUrl }
struct ShortsVideoItem: Decodable, Equatable, Identifiable {
    var id: String
    /// 서비스 역본의 절 id — 없으면 nil(그때 좋아요·「영상 해설」 연결만 뺀다)
    var verseId: Int?
    var ref: String
    var hook: String = ""
    var seconds: Double = 0
    var width: Int = 1080
    var height: Int = 1920
    var videoUrl: String
    var posterUrl: String = ""

    init(id: String, verseId: Int?, ref: String, hook: String = "", seconds: Double = 0, width: Int = 1080, height: Int = 1920,
         videoUrl: String, posterUrl: String = "") {
        self.id = id; self.verseId = verseId; self.ref = ref; self.hook = hook; self.seconds = seconds
        self.width = width; self.height = height; self.videoUrl = videoUrl; self.posterUrl = posterUrl
    }

    private enum K: String, CodingKey { case id, verseId, ref, hook, seconds, width, height, videoUrl, posterUrl }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: K.self)
        id = try c.decode(String.self, forKey: .id)
        verseId = try c.decodeIfPresent(Int.self, forKey: .verseId)
        ref = try c.decodeIfPresent(String.self, forKey: .ref) ?? ""
        hook = try c.decodeIfPresent(String.self, forKey: .hook) ?? ""
        seconds = try c.decodeIfPresent(Double.self, forKey: .seconds) ?? 0
        width = try c.decodeIfPresent(Int.self, forKey: .width) ?? 1080
        height = try c.decodeIfPresent(Int.self, forKey: .height) ?? 1920
        videoUrl = try c.decode(String.self, forKey: .videoUrl)
        posterUrl = try c.decodeIfPresent(String.self, forKey: .posterUrl) ?? ""
    }
}

struct ShortsVideoList: Decodable, Equatable {
    var dateKst: String = ""
    var items: [ShortsVideoItem] = []

    init(dateKst: String = "", items: [ShortsVideoItem] = []) { self.dateKst = dateKst; self.items = items }

    private enum K: String, CodingKey { case dateKst, items }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: K.self)
        dateKst = try c.decodeIfPresent(String.self, forKey: .dateKst) ?? ""
        // 한 편이 깨져도 나머지는 보이게 — 한 편씩 풀고 못 푼 것은 버린다
        var out: [ShortsVideoItem] = []
        if var list = try? c.nestedUnkeyedContainer(forKey: .items) {
            while !list.isAtEnd {
                if let item = try? list.decode(ShortsVideoItem.self) {
                    out.append(item)
                } else if (try? list.decode(ShortsVideoSkip.self)) == nil {
                    break
                }
            }
        }
        items = out
    }
}

/// 못 푼 한 편을 건너뛰는 자리 — 무엇이든 받는다
private struct ShortsVideoSkip: Decodable { init(from decoder: Decoder) throws {} }

/// 쇼츠 화면의 두 갈래 — 기본은 말씀
enum ShortsMode: String { case word, video }

/// 안드로이드와 같은 글자(계약 §3)
enum ShortsVideoCopy {
    static let word = "말씀"
    static let video = "영상"
    static let switchLabel = "쇼츠 종류"
    static let failed = "영상을 불러오지 못했어요"
    static let retry = "다시 시도"
    /// 말씀 카드 단추 줄(「🎬 해설 보기」 옆)
    static let pill = "▶ 영상 해설"
    static let pillLabel = "영상 해설 보기"
    static let play = "재생"
    static let pause = "일시정지"
    static let share = "공유하기"
    static let nextVideo = "다음 영상"

    /// 쪽 설명 「영상 쇼츠, {ref}. {hook}」
    static func pageDescription(_ item: ShortsVideoItem) -> String { "영상 쇼츠, \(item.ref). \(item.hook)" }

    static func likeDescription(liked: Bool, count: Int?) -> String {
        if let count { return ShortsCopy.likeDescription(count, liked: liked) }
        return "좋아요" + (liked ? ", 누름" : "")
    }

    /// 공유 주소 — 말씀 공유와 같은 /v/{절-내 코드}. 절이 없으면 앱 첫 화면
    static func shareURL(_ item: ShortsVideoItem, origin: String, userCode: String?) -> String {
        guard let v = item.verseId else { return origin }
        return ShortLink.verseURL(origin: origin, verseId: v, userCode: userCode)
    }

    /// 공유 글 — 말씀 쇼츠와 같은 모양(구절 위치 + 링크). 영상 파일은 보내지 않는다
    static func shareText(_ item: ShortsVideoItem, origin: String, userCode: String?) -> String {
        "\(item.ref) — 성경 퀴즈 노트\n\(shareURL(item, origin: origin, userCode: userCode))"
    }
}

/// 순수 규칙 — ShortsVideoTests 가 잠근다
enum ShortsVideoRules {
    static let path = "/api/shorts/videos"

    /// 받은 결과 → 보여 줄 목록. 실패·꺼짐·빈 목록은 [] (= 전환을 숨긴다). 같은 id 는 첫 것만, https 주소가 아닌 편은 뺀다
    static func items(_ r: ApiResult) -> [ShortsVideoItem] {
        guard case .ok(_, let data) = r, let list = ApiClient.decode(ShortsVideoList.self, data) else { return [] }
        var known = Set<String>()
        return list.items.filter { item in
            guard let url = URL(string: item.videoUrl), url.scheme?.lowercased() == "https", url.host != nil else { return false }
            return known.insert(item.id).inserted
        }
    }

    /// 넘김 장 수 — 2편 이상이면 끝에 「첫 편」 한 장을 더 둔다(거기 닿으면 소리 없이 0 으로 옮겨 무한 순환). 1편이면 넘김 없음
    static func pageCount(_ count: Int) -> Int { count > 1 ? count + 1 : count }

    /// 장 번호 → 영상 위치
    static func itemIndex(page: Int, count: Int) -> Int { count > 0 ? ((page % count) + count) % count : 0 }

    /// 끝의 「첫 편」 장인가 — 여기 자리 잡으면 0 으로 옮긴다
    static func wraps(page: Int, count: Int) -> Bool { count > 1 && page == count }

    /// 미리 준비할 다음 편 — 마지막 다음은 첫 편
    static func next(_ index: Int, count: Int) -> Int { count > 0 ? (index + 1) % count : 0 }

    /// 그 절의 영상 위치 — 말씀 카드 「▶ 영상 해설」
    static func index(of verseId: Int, in items: [ShortsVideoItem]) -> Int? { items.firstIndex { $0.verseId == verseId } }
}

/// 영상 목록·좋아요 — 목록은 화면을 열 때 한 번. 좋아요는 말씀 쇼츠와 같은 API(POST/DELETE /api/verses/:id/like)
@MainActor
final class ShortsVideoModel: ObservableObject {
    struct LikeState: Equatable { var liked: Bool; var count: Int? }

    @Published private(set) var items: [ShortsVideoItem] = []
    @Published private(set) var loaded = false
    /// 영상 쪽에서 누른 좋아요 — 말씀 피드에 없는 절도 여기 남는다
    @Published private(set) var likes: [Int: LikeState] = [:]
    @Published private(set) var liking: Set<Int> = []
    @Published private(set) var notice: String?
    @Published private(set) var loginPrompt = false

    private let net: ShortsNet
    private let loggedInSource: @MainActor () -> Bool?
    private var loggedInKnown: Bool?
    private var loading = false

    init(net: ShortsNet = .live, loggedIn: @escaping @MainActor () -> Bool? = { nil }) {
        self.net = net
        self.loggedInSource = loggedIn
    }

    var available: Bool { !items.isEmpty }

    func open() async {
        guard !loaded, !loading else { return }
        loading = true
        let r = await net.get(ShortsVideoRules.path)
        items = ShortsVideoRules.items(r)
        loaded = true
        loading = false
    }

    func index(of verseId: Int) -> Int? { ShortsVideoRules.index(of: verseId, in: items) }
    func has(_ verseId: Int) -> Bool { index(of: verseId) != nil }

    /// 좋아요 상태 — 영상 쪽에서 누른 것 → 말씀 피드가 아는 것 → 모름(안 누름·수 없음)
    func likeState(_ verseId: Int, known: ShortsItem?) -> LikeState {
        if let s = likes[verseId] { return s }
        if let k = known { return LikeState(liked: k.liked, count: k.likeCount) }
        return LikeState(liked: false, count: nil)
    }

    /// 말씀 피드가 아는 절의 기록은 지운다 — 말씀 쪽에서 바꾼 상태가 이기도록(「영상」으로 바꿀 때 부른다)
    func forget(known: Set<Int>) {
        for k in Array(likes.keys) where known.contains(k) { likes[k] = nil }
    }

    /// 낙관적 갱신 → 실패하면 되돌린다. 성공하면 서버 값을 돌려준다(말씀 피드에도 반영하라고)
    func toggleLike(_ verseId: Int, known: ShortsItem?) async -> LikeState? {
        guard !liking.contains(verseId) else { return nil }
        if (loggedInKnown ?? loggedInSource()) == false { loginPrompt = true; notice = nil; return nil }
        let before = likeState(verseId, known: known)
        let want = !before.liked
        liking.insert(verseId); notice = nil; loginPrompt = false
        likes[verseId] = LikeState(liked: want, count: before.count.map { max(0, $0 + (want ? 1 : -1)) })
        let r = await net.like(verseId, want)
        liking.remove(verseId)
        if case .ok(_, let data) = r, let reply = ApiClient.decode(ShortsLikeReply.self, data),
           let liked = reply.liked, let count = reply.likeCount, count >= 0 {
            loggedInKnown = true
            let s = LikeState(liked: liked, count: count)
            likes[verseId] = s
            return s
        }
        likes[verseId] = before
        switch r {
        case .http(401, _): loggedInKnown = false; loginPrompt = true
        case .http(429, _): notice = ShortsCopy.likeLimit
        case .network: notice = ShortsCopy.likeOffline
        default: notice = CommonApi.message(r, ShortsCopy.likeFailed)
        }
        return nil
    }

    func dismissNotice() { notice = nil; loginPrompt = false }
}

/// 진행 막대 값 — 0.1초마다 바뀌므로 막대만 이것을 본다(쪽 전체를 다시 그리지 않게)
@MainActor
final class ShortsVideoProgress: ObservableObject {
    @Published var value: Double = 0
}

/// 재생기 — 지금 편과 다음 한 편만 AVPlayer 를 들고 있다(다음 편은 멈춘 채 버퍼). 끝나면 처음부터(무한 반복).
/// 재생 중에는 배경 음악을 쉬게 하고(Bgm.hold) 말씀 쇼츠 듣기를 멈춘다. 화면을 떠나면 모두 놓는다.
@MainActor
final class ShortsVideoPlayback: ObservableObject {
    struct PageState: Equatable { var started = false; var failed = false }

    static let holdOwner = "shortsVideo"

    @Published private(set) var players: [Int: AVPlayer] = [:]
    @Published private(set) var states: [Int: PageState] = [:]
    @Published private(set) var current: Int?
    /// 사용자가 눌러 멈췄다 — 다른 편으로 넘기면 풀린다
    @Published private(set) var paused = false
    let progress = ShortsVideoProgress()

    private final class Entry {
        let token = UUID()
        let player: AVPlayer
        var status: NSKeyValueObservation?
        var end: NSObjectProtocol?
        var time: Any?
        init(player: AVPlayer) { self.player = player }
    }

    private let items: [ShortsVideoItem]
    private let onStart: @MainActor () -> Void
    private var entries: [Int: Entry] = [:]
    /// 앱이 뒤로 갔다
    private var suspended = false
    private var holding = false

    init(items: [ShortsVideoItem], onStart: @escaping @MainActor () -> Void) {
        self.items = items
        self.onStart = onStart
    }

    func state(_ k: Int) -> PageState { states[k] ?? PageState() }

    /// 그 편이 자리 잡았다 — 앞 편은 멈추고 처음으로, 이 편은 소리 켜고 재생, 다음 편은 미리 준비
    func focus(_ k: Int) {
        guard items.indices.contains(k) else { return }
        let nxt = ShortsVideoRules.next(k, count: items.count)
        for i in Array(entries.keys) where i != k && i != nxt { release(i) }
        if current != k {
            if let c = current, let e = entries[c] {
                e.player.pause()
                e.player.seek(to: .zero)
            }
            current = k
            paused = false
            progress.value = 0
        }
        if entries[k] == nil { makeEntry(k) }
        if nxt != k, entries[nxt] == nil { makeEntry(nxt) }
        play()
    }

    /// 화면 누름 — 일시정지/재생
    func togglePause() {
        guard let c = current, let e = entries[c] else { return }
        paused.toggle()
        if paused { e.player.pause(); syncHold() } else { play() }
    }

    func suspend() {
        suspended = true
        if let c = current { entries[c]?.player.pause() }
        syncHold()
    }

    func resume() {
        guard suspended else { return }
        suspended = false
        play()
    }

    func retry(_ k: Int) {
        release(k)
        guard current == k else { return }
        makeEntry(k)
        play()
    }

    /// 화면을 떠났다 — 모두 놓는다
    func stopAll() {
        for i in Array(entries.keys) { release(i) }
        current = nil
        paused = false
        syncHold()
    }

    private func play() {
        guard let c = current, !paused, !suspended, let e = entries[c], state(c).failed == false else { syncHold(); return }
        onStart()
        activateSession()
        e.player.play()
        syncHold()
    }

    private func makeEntry(_ k: Int) {
        guard let url = URL(string: items[k].videoUrl) else {
            states[k] = PageState(started: false, failed: true)
            return
        }
        let item = AVPlayerItem(url: url)
        // 다음 편이 넘길 때 끊기지 않을 만큼만 미리 받는다
        item.preferredForwardBufferDuration = 5
        let p = AVPlayer(playerItem: item)
        p.actionAtItemEnd = .none
        p.isMuted = false
        let e = Entry(player: p)
        let token = e.token
        e.status = item.observe(\.status, options: [.new]) { [weak self] item, _ in
            let failed = item.status == .failed
            Task { @MainActor in
                guard failed, let self, self.entries[k]?.token == token else { return }
                self.fail(k)
            }
        }
        e.end = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.looped(k, token) }
        }
        e.time = p.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.1, preferredTimescale: 600), queue: .main) { [weak self] time in
            let t = time.seconds
            Task { @MainActor in self?.tick(k, token, t) }
        }
        entries[k] = e
        players[k] = p
        states[k] = PageState()
    }

    private func release(_ k: Int) {
        guard let e = entries[k] else { states[k] = nil; return }
        e.player.pause()
        if let t = e.time { e.player.removeTimeObserver(t) }
        if let o = e.end { NotificationCenter.default.removeObserver(o) }
        e.status = nil
        e.player.replaceCurrentItem(with: nil)
        entries[k] = nil
        players[k] = nil
        states[k] = nil
    }

    private func fail(_ k: Int) {
        var s = state(k)
        s.failed = true
        states[k] = s
        entries[k]?.player.pause()
        syncHold()
    }

    /// 끝 → 처음부터 다시
    private func looped(_ k: Int, _ token: UUID) {
        guard let e = entries[k], e.token == token else { return }
        e.player.seek(to: .zero)
        if current == k, !paused, !suspended { e.player.play() } else { e.player.pause() }
    }

    private func tick(_ k: Int, _ token: UUID, _ t: Double) {
        guard let e = entries[k], e.token == token, t.isFinite else { return }
        if t > 0.05, !state(k).started {
            var s = state(k)
            s.started = true
            states[k] = s
        }
        guard current == k else { return }
        let d = e.player.currentItem?.duration.seconds ?? 0
        let total = d.isFinite && d > 0 ? d : items[k].seconds
        progress.value = total > 0 ? min(1, max(0, t / total)) : 0
    }

    /// 무음 스위치에서도 소리가 나게 — 해설 영상(BibleVideoModel)과 같은 세션 범주
    private func activateSession() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .moviePlayback)
        try? session.setActive(true)
    }

    /// 재생 중에만 배경 음악을 쉬게 한다
    private func syncHold() {
        let want: Bool = {
            guard let c = current, !paused, !suspended, entries[c] != nil else { return false }
            return !state(c).failed
        }()
        guard want != holding else { return }
        holding = want
        AudioUsers.videoActive = want
        Bgm.shared.hold(Self.holdOwner, want)
    }
}

/// AVPlayerLayer — 9:16 화면을 채운다(넘치는 쪽은 자른다). 조작 단추는 없다
struct ShortsVideoSurface: UIViewRepresentable {
    let player: AVPlayer?

    func makeUIView(context: Context) -> PlayerView {
        let v = PlayerView()
        v.backgroundColor = .clear
        v.playerLayer.videoGravity = .resizeAspectFill
        v.playerLayer.player = player
        v.isUserInteractionEnabled = false
        return v
    }

    func updateUIView(_ v: PlayerView, context: Context) {
        if v.playerLayer.player !== player { v.playerLayer.player = player }
    }

    final class PlayerView: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
        var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
    }
}

/// 맨 위 가운데 「말씀 | 영상」 전환
struct ShortsModeSwitch: View {
    @Binding var mode: ShortsMode
    let onBg: Bool

    var body: some View {
        HStack(spacing: 2) {
            segment(.word, ShortsVideoCopy.word)
            segment(.video, ShortsVideoCopy.video)
        }
        .padding(3)
        .background(onBg ? Color.black.opacity(0.35) : Bq.softPanel, in: Capsule())
        .accessibilityElement(children: .contain)
        .accessibilityLabel(ShortsVideoCopy.switchLabel)
    }

    private func segment(_ m: ShortsMode, _ title: String) -> some View {
        let on = mode == m
        let ink: Color = onBg ? (on ? Bq.rgb(0x2C3627) : .white) : (on ? Bq.onAccent : Bq.body)
        let fill: Color = on ? (onBg ? Color.white.opacity(0.92) : Bq.accent) : .clear
        return Button { mode = m } label: {
            Text(title).font(.body.weight(.bold))
                .foregroundStyle(ink)
                .padding(.horizontal, 18)
                .frame(minHeight: 38)
                .background(fill, in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier("shorts.mode.\(m.rawValue)")
    }
}

/// 전환이 있을 때의 맨 위 줄 — ✕ 는 지금 자리(왼쪽), 전환은 가운데. 둘이 겹치지 않는다
struct ShortsHeader: View {
    let onBg: Bool
    @Binding var mode: ShortsMode
    let close: () -> Void

    var body: some View {
        ZStack {
            HStack {
                ShortsCloseButton(onBg: onBg, action: close)
                Spacer(minLength: 0)
            }
            ShortsModeSwitch(mode: $mode, onBg: onBg)
        }
        .padding(.leading, 8).padding(.trailing, 16).padding(.top, 8)
    }
}

/// 「영상」 피드 — 세로 전체 화면 넘김(말씀 피드와 같은 ShortsPager). 한 쪽 = 영상 한 편, 마지막 다음은 첫 편
struct ShortsVideoFeedView: View {
    @ObservedObject var videos: ShortsVideoModel
    @ObservedObject var words: ShortsModel
    @Binding var mode: ShortsMode
    let close: () -> Void
    let openLogin: () -> Void
    let onIndex: (Int) -> Void

    @StateObject private var playback: ShortsVideoPlayback
    @State private var pageIndex: Int
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// [items] 는 videos.items 를 부르는 쪽(body)이 넘긴다 — 목록은 화면을 열 때 한 번 받고 바뀌지 않는다
    init(videos: ShortsVideoModel, items: [ShortsVideoItem], words: ShortsModel, mode: Binding<ShortsMode>, start: Int,
         close: @escaping () -> Void, openLogin: @escaping () -> Void, onIndex: @escaping (Int) -> Void) {
        self.videos = videos
        self.words = words
        _mode = mode
        self.close = close
        self.openLogin = openLogin
        self.onIndex = onIndex
        let w = words
        _playback = StateObject(wrappedValue: ShortsVideoPlayback(items: items, onStart: {
            // 말씀 쇼츠 「듣기」·다른 낭독은 영상이 도는 동안 멈춘다(오디오 포커스)
            w.stopAudio()
            if Narrator.shared.current != nil { Narrator.shared.stop() }
        }))
        let n = items.count
        _pageIndex = State(initialValue: n > 0 ? min(max(start, 0), n - 1) : 0)
    }

    private var count: Int { videos.items.count }
    private var currentItem: Int { ShortsVideoRules.itemIndex(page: pageIndex, count: count) }

    var body: some View {
        GeometryReader { outer in
            let insets = outer.safeAreaInsets
            ZStack(alignment: .top) {
                Color.black.ignoresSafeArea()
                ShortsPager(count: ShortsVideoRules.pageCount(count), index: $pageIndex, animate: !reduceMotion, onEdgeBack: close,
                            next: { step(+1) }, previous: { step(-1) }) { i in
                    page(ShortsVideoRules.itemIndex(page: i, count: count), insets: insets)
                }
                .ignoresSafeArea()
                ShortsHeader(onBg: true, mode: $mode, close: close)
            }
        }
        .onAppear { playback.focus(currentItem); onIndex(currentItem) }
        .onChange(of: pageIndex) { i in
            let k = ShortsVideoRules.itemIndex(page: i, count: count)
            playback.focus(k)
            onIndex(k)
            videos.dismissNotice()
            if ShortsVideoRules.wraps(page: i, count: count) {
                // 끝의 「첫 편」 장 — 넘김 애니메이션이 끝난 뒤 소리 없이 0 으로(같은 재생기를 그대로 쓴다)
                Task { @MainActor in
                    try? await Task.sleep(nanoseconds: 450_000_000)
                    guard pageIndex == i else { return }
                    var t = Transaction()
                    t.disablesAnimations = true
                    withTransaction(t) { pageIndex = 0 }
                }
            }
        }
        .onChange(of: scenePhase) { p in
            if p == .active { playback.resume() } else { playback.suspend() }
        }
        .onDisappear { playback.stopAll() }
    }

    private func step(_ d: Int) {
        let target = min(max(pageIndex + d, 0), max(ShortsVideoRules.pageCount(count) - 1, 0))
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.28)) { pageIndex = target }
    }

    @ViewBuilder private func page(_ k: Int, insets: EdgeInsets) -> some View {
        if videos.items.indices.contains(k) {
            ShortsVideoPageView(item: videos.items[k], index: k, current: k == currentItem, playback: playback, progress: playback.progress,
                                videos: videos, words: words, insets: insets, origin: ApiClient.shared.origin.absoluteString,
                                openLogin: openLogin, next: { step(+1) })
        }
    }
}

/// 영상 한 편 한 쪽
private struct ShortsVideoPageView: View {
    let item: ShortsVideoItem
    let index: Int
    let current: Bool
    @ObservedObject var playback: ShortsVideoPlayback
    let progress: ShortsVideoProgress
    @ObservedObject var videos: ShortsVideoModel
    @ObservedObject var words: ShortsModel
    let insets: EdgeInsets
    let origin: String
    let openLogin: () -> Void
    let next: () -> Void

    var body: some View {
        let state = playback.state(index)
        let pausedNow = current && playback.paused
        ZStack(alignment: .bottomLeading) {
            Color.black
            ShortsVideoSurface(player: playback.players[index])
                .accessibilityHidden(true)
            // 첫 프레임 전·실패한 쪽에는 포스터
            if !state.started || state.failed {
                GeometryReader { g in
                    AsyncImage(url: URL(string: item.posterUrl)) { img in
                        img.resizable().scaledToFill()
                    } placeholder: { Color.black }
                    .frame(width: g.size.width, height: g.size.height)
                    .clipped()
                }
                .accessibilityHidden(true)
            }
            // 누르면 일시정지/재생 — 쪽 설명도 여기 단다
            Color.black.opacity(0.001)
                .contentShape(Rectangle())
                .onTapGesture { if current, !state.failed { playback.togglePause() } }
                .accessibilityElement()
                .accessibilityLabel(ShortsVideoCopy.pageDescription(item))
                .accessibilityValue(pausedNow ? ShortsVideoCopy.pause : "")
                .accessibilityAddTraits(.startsMediaSession)
                .accessibilityAction(named: pausedNow ? ShortsVideoCopy.play : ShortsVideoCopy.pause) { if current { playback.togglePause() } }
                .accessibilityAction(named: ShortsVideoCopy.nextVideo, next)
            if pausedNow && !state.failed {
                Text("▶").font(.system(size: 44, weight: .bold)).foregroundStyle(.white)
                    .frame(width: 88, height: 88)
                    .background(Color.black.opacity(0.45), in: Circle())
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            if state.failed {
                VStack(spacing: 12) {
                    Text(ShortsVideoCopy.failed).font(.body.weight(.semibold)).foregroundStyle(.white)
                        .multilineTextAlignment(.center)
                    Button(ShortsVideoCopy.retry) { playback.retry(index) }
                        .buttonStyle(PrimaryButtonStyle()).frame(maxWidth: 200)
                        .accessibilityIdentifier("shorts.video.retry")
                }
                .padding(20)
                .background(Color.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 16))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            HStack(alignment: .bottom, spacing: 8) {
                VStack(alignment: .leading, spacing: 8) {
                    if current { notes }
                    Text(item.ref).font(.body.weight(.bold)).foregroundStyle(.white)
                        .lineLimit(1)
                        .shadow(color: .black.opacity(0.6), radius: 3)
                        .accessibilityHidden(true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                sideButtons
            }
            .padding(EdgeInsets(top: 0, leading: 20, bottom: insets.bottom + 20, trailing: 12))
            if current {
                ShortsVideoProgressBar(progress: progress)
                    .padding(.bottom, insets.bottom)
            }
        }
    }

    @ViewBuilder private var notes: some View {
        if videos.loginPrompt {
            VStack(alignment: .leading, spacing: 8) {
                Text(ShortsCopy.login).font(.body).foregroundStyle(.white)
                Button("로그인하기") { videos.dismissNotice(); openLogin() }
                    .buttonStyle(PrimaryButtonStyle()).frame(maxWidth: 200)
            }
        }
        if let n = videos.notice { Text(n).font(.body).foregroundStyle(Bq.rgb(0xFDE68A)) }
    }

    private var sideButtons: some View {
        VStack(spacing: 14) {
            if let v = item.verseId {
                let known = words.items.first { $0.verseId == v }
                let s = videos.likeState(v, known: known)
                ShortsSideButton(glyph: s.liked ? "♥" : "♡", label: s.count.map { "\($0)" } ?? "좋아요",
                                 description: ShortsVideoCopy.likeDescription(liked: s.liked, count: s.count), onBg: true, highlight: s.liked) {
                    Task {
                        if let r = await videos.toggleLike(v, known: known), let count = r.count {
                            await words.applyLike(v, liked: r.liked, count: count)
                        }
                    }
                }
                .accessibilityIdentifier("shorts.video.like")
            }
            BqShareButton(request: .shortsVideo(item, origin: origin, userCode: AuthModel.shared.user?.userCode)) {
                ShortsSideButtonLabel(glyph: "↗", label: "공유", onBg: true, highlight: false)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(ShortsVideoCopy.share)
        }
    }
}

/// 맨 아래 얇은 진행 막대
private struct ShortsVideoProgressBar: View {
    @ObservedObject var progress: ShortsVideoProgress

    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Rectangle().fill(Color.white.opacity(0.25))
                Rectangle().fill(Color.white.opacity(0.9)).frame(width: g.size.width * CGFloat(progress.value))
            }
        }
        .frame(height: 3)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
