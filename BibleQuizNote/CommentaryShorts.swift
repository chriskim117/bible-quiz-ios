import AVFoundation
import SwiftUI
import UIKit

// 해설 쇼츠 — 말씀 쇼츠 카드의 「🎬 해설 보기」. 계약: ~/bible-quiz-artifacts/2026-12-09/commentary-shorts/CONTRACT.md
// GET /api/shorts/commentary?verseId= 의 lines(1~4문장)를 그대로 쓴다. 배경 그림(그 쇼츠 카드와 같은 그림) + 한 문장씩 큰 자막 + 음성.
// 음성: 서버 audioUrl 이 있으면 그 파일(글자 수 비례로 자막을 넘긴다), 없거나 못 열면 기기 음성(AVSpeechSynthesizer), 그것도 없으면 글만.
// 무료는 하루 1편 — 402 면 같은 문장 + 앱 안 구독 단추(SubscribeCta). 바깥 결제 링크는 두지 않는다(App Store 3.1.1).

/// 서버 응답 — { verseId, reference, lines, audioUrl, fullHref, remainingFree }
struct CommentaryShort: Decodable, Equatable {
    var verseId: Int
    var reference: String = ""
    var lines: [String] = []
    var audioUrl: String? = nil
    var fullHref: String = ""
    /// 무료면 오늘 남은 편수(0 또는 1), 구독자는 nil
    var remainingFree: Int? = nil

    init(verseId: Int, reference: String = "", lines: [String] = [], audioUrl: String? = nil, fullHref: String = "", remainingFree: Int? = nil) {
        self.verseId = verseId
        self.reference = reference
        self.lines = lines
        self.audioUrl = audioUrl
        self.fullHref = fullHref
        self.remainingFree = remainingFree
    }

    private enum K: String, CodingKey { case verseId, reference, lines, audioUrl, fullHref, remainingFree }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: K.self)
        verseId = try c.decode(Int.self, forKey: .verseId)
        reference = try c.decodeIfPresent(String.self, forKey: .reference) ?? ""
        let raw = try c.decodeIfPresent([String].self, forKey: .lines) ?? []
        lines = CommentaryShortsRules.clean(raw)
        audioUrl = try c.decodeIfPresent(String.self, forKey: .audioUrl)
        fullHref = try c.decodeIfPresent(String.self, forKey: .fullHref) ?? ""
        remainingFree = try c.decodeIfPresent(Int.self, forKey: .remainingFree)
    }
}

/// 웹·안드로이드와 같은 글자
enum CommentaryShortsCopy {
    static let button = "🎬 해설 보기"
    static let buttonLabel = "해설 쇼츠 보기"
    static let missing = "이 말씀의 해설은 아직 준비 중이에요"
    static let limit = "오늘 무료 해설 쇼츠는 다 봤어요. 구독하면 언제든 볼 수 있어요."
    static let freeUsed = "오늘 무료 해설 쇼츠를 봤어요 · 구독하면 언제든 볼 수 있어요"
    static let full = "해설 전문 보기"
    static let replay = "다시 보기"
    static let close = "해설 쇼츠 닫기"
    static let pause = "일시정지"
    static let play = "재생"
    static let retry = "다시 시도"
    static let failed = "해설을 불러오지 못했어요. 잠시 후 다시 시도해 주세요."
    static let loading = "해설을 준비하고 있어요"
    static let ended = "해설을 다 봤어요"
    static let fullTitle = "말씀 더 깊이"
    /// SubscribeCta 의 자리 이름(SubscribeGate.from 모양)
    static let subscribeFrom = "commentary_shorts"

    static func step(_ index: Int, _ count: Int) -> String { "\(index + 1)/\(count)" }
    static func stepLabel(_ index: Int, _ count: Int) -> String { "\(count)문장 중 \(index + 1)번째" }
}

/// 순수 규칙 — 시험이 잠근다
enum CommentaryShortsRules {
    static let minLineSeconds = 2.5
    /// 기기 음성도 없을 때 긴 문장은 글자당 이만큼 더 띄운다
    static let silentSecondsPerChar = 0.15
    /// 음성 파일이 이 안에 준비되지 않으면 기기 음성으로
    static let audioReadyTimeout = 10.0
    /// 배경 그림 확대 — 10초에 1.0 → 1.08
    static let zoomSeconds = 10.0
    static let zoomTo: CGFloat = 1.08
    /// 배경 음악 hold 이름표
    static let holdOwner = "commentaryShorts"

    static func path(_ verseId: Int) -> String { "/api/shorts/commentary?verseId=\(verseId)" }

    /// 빈 문장만 뺀다 — 자르기·나누기는 서버가 한다(클라이언트는 lines 를 그대로 쓴다)
    static func clean(_ raw: [String]) -> [String] {
        let trimmed = raw.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        return trimmed.filter { !$0.isEmpty }
    }

    enum Outcome: Equatable {
        case ready(CommentaryShort)
        case limit(String)
        case missing
        case failed(String)
    }

    static func outcome(_ r: ApiResult) -> Outcome {
        switch r {
        case .ok(_, let data):
            guard let s = ApiClient.decode(CommentaryShort.self, data), !s.lines.isEmpty else { return .failed(CommentaryShortsCopy.failed) }
            return .ready(s)
        case .http(402, let e):
            let text = e?.error ?? ""
            return .limit(text.isEmpty ? CommentaryShortsCopy.limit : text)
        case .http(404, _):
            return .missing
        default:
            return .failed(CommonApi.message(r, CommentaryShortsCopy.failed))
        }
    }

    /// 음성 길이를 문장 글자 수 비례로 나눈 각 문장의 끝 시각(초)
    static func boundaries(_ lines: [String], total: Double) -> [Double] {
        let counts: [Double] = lines.map { Double(max($0.count, 1)) }
        let sum = counts.reduce(0, +)
        guard total > 0, sum > 0 else { return [] }
        var acc = 0.0
        var out: [Double] = []
        for c in counts {
            acc += c
            out.append(total * acc / sum)
        }
        return out
    }

    /// 재생 위치 t 에서 보일 문장
    static func lineIndex(at t: Double, boundaries: [Double]) -> Int {
        guard !boundaries.isEmpty else { return 0 }
        for (i, b) in boundaries.enumerated() where t < b { return i }
        return boundaries.count - 1
    }

    /// 음성이 하나도 없을 때 한 문장을 띄워 두는 시간 — 최소 2.5초
    static func silentSeconds(_ line: String) -> Double {
        max(minLineSeconds, Double(line.count) * silentSecondsPerChar)
    }

    /// 음성 길이를 모를 때(스트림 등) 쓸 전체 길이 — 글만 읽을 때의 합
    static func estimatedTotal(_ lines: [String]) -> Double {
        lines.map { silentSeconds($0) }.reduce(0, +)
    }

    /// audioUrl — 절대 http(s) 는 그대로, "/" 로 시작하면 앱 호스트에 붙인다. 그 밖은 nil(기기 음성)
    static func audioURL(_ raw: String?, origin: URL) -> URL? {
        guard let raw else { return nil }
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("https://") || s.hasPrefix("http://") { return URL(string: s) }
        if s.hasPrefix("/") && !s.hasPrefix("//") {
            var base = origin.absoluteString
            if base.hasSuffix("/") { base.removeLast() }
            return URL(string: base + s)
        }
        return nil
    }

    static func hasKoreanVoice() -> Bool {
        let voices = AVSpeechSynthesisVoice.speechVoices().map {
            QuizNarrationRules.VoiceChoice(identifier: $0.identifier, language: $0.language, quality: $0.quality.rawValue)
        }
        return QuizNarrationRules.koreanVoice(voices) != nil
    }
}

/// 음성 파일 재생 알림
struct CommentaryAudioEvents {
    var ready: @MainActor (_ seconds: Double) -> Void
    var time: @MainActor (_ seconds: Double) -> Void
    var ended: @MainActor () -> Void
    var failed: @MainActor () -> Void
}

/// 바깥 세상 — 시험은 가짜로 바꾼다
struct CommentaryShortsDeps {
    var get: (String) async -> ApiResult
    var origin: @MainActor () -> URL
    var hasDeviceVoice: @MainActor () -> Bool
    /// 한 문장을 기기 음성으로 — done(true)=끝까지 읽음, done(false)=못 읽음
    var speak: @MainActor (_ text: String, _ done: @escaping @MainActor (Bool) -> Void) -> Void
    var stopSpeech: @MainActor () -> Void
    var playFile: @MainActor (_ url: URL, _ events: CommentaryAudioEvents) -> Void
    var pauseFile: @MainActor () -> Void
    var resumeFile: @MainActor () -> Void
    var stopFile: @MainActor () -> Void
    /// seconds 뒤에 fire — 돌려준 함수를 부르면 취소
    var after: @MainActor (_ seconds: Double, _ fire: @escaping @MainActor () -> Void) -> () -> Void
    var hold: @MainActor (Bool) -> Void
    var announce: @MainActor (String) -> Void

    @MainActor static func live() -> CommentaryShortsDeps {
        let player = CommentaryFilePlayer()
        let speech = QuizDeviceSpeech()
        return CommentaryShortsDeps(
            get: { await ApiClient.shared.get($0) },
            origin: { ApiClient.shared.origin },
            hasDeviceVoice: { CommentaryShortsRules.hasKoreanVoice() },
            speak: { text, done in
                speech.speak(text, onStart: {}, onEnd: { r in done(r == .ended) })
            },
            stopSpeech: { speech.stop() },
            playFile: { url, events in player.play(url, events) },
            pauseFile: { player.pause() },
            resumeFile: { player.resume() },
            stopFile: { player.stop() },
            after: { seconds, fire in
                let nanos = UInt64(max(seconds, 0) * 1_000_000_000)
                let task = Task { @MainActor in
                    try? await Task.sleep(nanoseconds: nanos)
                    if !Task.isCancelled { fire() }
                }
                return { task.cancel() }
            },
            hold: { on in Bgm.shared.hold(CommentaryShortsRules.holdOwner, on) },
            announce: { text in
                guard UIAccessibility.isVoiceOverRunning else { return }
                UIAccessibility.post(notification: .announcement, argument: text)
            })
    }
}

/// 저장된 해설 음성 한 편 — AVPlayer. 무음 스위치에서도 들리게 세션을 재생 범주로
@MainActor
final class CommentaryFilePlayer {
    private var player: AVPlayer?
    private var timeObserver: Any?
    private var statusObservation: NSKeyValueObservation?
    private var observers: [NSObjectProtocol] = []

    func play(_ url: URL, _ events: CommentaryAudioEvents) {
        stop()
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .spokenAudio)
        try? session.setActive(true)
        let item = AVPlayerItem(url: url)
        let p = AVPlayer(playerItem: item)
        player = p
        statusObservation = item.observe(\.status, options: [.new]) { item, _ in
            let status = item.status
            let seconds = item.duration.seconds
            Task { @MainActor in
                if status == .failed { events.failed() }
                if status == .readyToPlay { events.ready(seconds.isFinite ? seconds : 0) }
            }
        }
        let every = CMTime(seconds: 0.25, preferredTimescale: 600)
        timeObserver = p.addPeriodicTimeObserver(forInterval: every, queue: .main) { t in
            let s = t.seconds
            Task { @MainActor in events.time(s) }
        }
        let nc = NotificationCenter.default
        observers.append(nc.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main) { _ in
            Task { @MainActor in events.ended() }
        })
        observers.append(nc.addObserver(forName: .AVPlayerItemFailedToPlayToEndTime, object: item, queue: .main) { _ in
            Task { @MainActor in events.failed() }
        })
        p.play()
    }

    func pause() { player?.pause() }
    func resume() { player?.play() }

    func stop() {
        if let o = timeObserver { player?.removeTimeObserver(o) }
        timeObserver = nil
        player?.pause()
        player = nil
        statusObservation = nil
        for o in observers { NotificationCenter.default.removeObserver(o) }
        observers = []
    }
}

/// 해설 쇼츠 한 편의 흐름 — 받기 → 재생(파일·기기 음성·글만) → 끝 화면
@MainActor
final class CommentaryShortsModel: ObservableObject {
    enum Phase: Equatable { case loading, playing, ended, limit(String), missing, failed(String) }
    enum Voice: Equatable { case none, file, device, silent }

    @Published private(set) var phase: Phase = .loading
    @Published private(set) var short: CommentaryShort?
    @Published private(set) var index = 0
    @Published private(set) var paused = false
    @Published private(set) var voice: Voice = .none

    let verseId: Int
    private let deps: CommentaryShortsDeps
    private var ticket = 0
    private var cancelTimer: (() -> Void)?
    private var minPassed = false
    private var spoken = false
    private var boundaries: [Double] = []
    private var deviceBroken = false
    private var holding = false
    private var fetching = false
    private var closed = false

    /// 기본값은 본문에서 — 기본 인자 식은 격리 없는 문맥에서 평가돼 @MainActor live() 를 부를 수 없다(CI)
    init(verseId: Int, deps: CommentaryShortsDeps? = nil) {
        self.verseId = verseId
        self.deps = deps ?? .live()
    }

    var lines: [String] { short?.lines ?? [] }
    var line: String { lines.indices.contains(index) ? lines[index] : "" }
    /// 무료 이용자인가(서버 remainingFree 가 숫자) — 끝 화면 안내
    var freeUser: Bool { short?.remainingFree != nil }

    func open() async {
        guard phase == .loading, short == nil, !fetching, !closed else { return }
        fetching = true
        let r = await deps.get(CommentaryShortsRules.path(verseId))
        fetching = false
        guard !closed else { return }
        switch CommentaryShortsRules.outcome(r) {
        case .ready(let s):
            short = s
            begin()
        case .limit(let m): phase = .limit(m)
        case .missing: phase = .missing
        case .failed(let m): phase = .failed(m)
        }
    }

    func retry() async {
        guard case .failed = phase else { return }
        phase = .loading
        await open()
    }

    /// 처음부터 — 「다시 보기」(같은 편이라 서버에 다시 묻지 않는다)
    func replay() {
        guard short != nil, !closed else { return }
        begin()
    }

    private func begin() {
        stopVoice()
        index = 0
        paused = false
        deviceBroken = false
        phase = .playing
        setHold(true)
        announceLine()
        if let url = CommentaryShortsRules.audioURL(short?.audioUrl, origin: deps.origin()) {
            startFile(url)
        } else {
            startLine(0)
        }
    }

    // MARK: 음성 파일 — 길이를 글자 수 비례로 나눠 자막을 넘긴다

    private func startFile(_ url: URL) {
        ticket += 1
        let t = ticket
        voice = .file
        boundaries = []
        let events = CommentaryAudioEvents(
            ready: { [weak self] d in self?.fileReady(d, t) },
            time: { [weak self] s in self?.fileTime(s, t) },
            ended: { [weak self] in self?.fileEnded(t) },
            failed: { [weak self] in self?.fileFailed(t) })
        deps.playFile(url, events)
        schedule(CommentaryShortsRules.audioReadyTimeout, t) { [weak self] in self?.fileFailed(t) }
    }

    private func fileReady(_ seconds: Double, _ t: Int) {
        guard t == ticket, voice == .file, boundaries.isEmpty else { return }
        cancel()
        let total = seconds > 0 ? seconds : CommentaryShortsRules.estimatedTotal(lines)
        boundaries = CommentaryShortsRules.boundaries(lines, total: total)
    }

    private func fileTime(_ seconds: Double, _ t: Int) {
        guard t == ticket, voice == .file, phase == .playing, !boundaries.isEmpty else { return }
        let i = CommentaryShortsRules.lineIndex(at: seconds, boundaries: boundaries)
        guard i > index else { return }
        index = i
        announceLine()
    }

    private func fileEnded(_ t: Int) {
        guard t == ticket, voice == .file else { return }
        deps.stopFile()
        if index + 1 < lines.count {
            // 파일이 먼저 끝났다 — 남은 문장은 글로만 넘긴다
            deviceBroken = true
            index += 1
            announceLine()
            startLine(index)
        } else {
            finish()
        }
    }

    /// 파일을 못 열었다 — 지금 문장부터 기기 음성으로
    private func fileFailed(_ t: Int) {
        guard t == ticket, voice == .file else { return }
        deps.stopFile()
        startLine(index)
    }

    // MARK: 기기 음성 — 문장마다 읽고 끝나면 다음(최소 2.5초). 음성이 없으면 글만

    private func startLine(_ i: Int) {
        ticket += 1
        let t = ticket
        index = i
        minPassed = false
        let text = line
        if !deviceBroken && deps.hasDeviceVoice() {
            voice = .device
            spoken = false
            schedule(CommentaryShortsRules.minLineSeconds, t) { [weak self] in self?.minElapsed(t) }
            deps.speak(text) { [weak self] ok in self?.speechDone(ok, t) }
        } else {
            voice = .silent
            spoken = true
            schedule(CommentaryShortsRules.silentSeconds(text), t) { [weak self] in self?.minElapsed(t) }
        }
    }

    private func minElapsed(_ t: Int) {
        guard t == ticket else { return }
        minPassed = true
        next(t)
    }

    private func speechDone(_ ok: Bool, _ t: Int) {
        guard t == ticket else { return }
        if !ok {
            // 기기 음성이 실패했다 — 이 문장부터는 글만(소리 없이도 넘어간다)
            deviceBroken = true
            startLine(index)
            return
        }
        spoken = true
        next(t)
    }

    private func next(_ t: Int) {
        guard t == ticket, phase == .playing, !paused, minPassed, spoken else { return }
        if index + 1 < lines.count {
            startLine(index + 1)
            announceLine()
        } else {
            finish()
        }
    }

    private func finish() {
        stopVoice()
        phase = .ended
        deps.announce(CommentaryShortsCopy.ended)
    }

    // MARK: 일시정지·닫기

    func togglePause() { paused ? resume() : pause() }

    func pause() {
        guard phase == .playing, !paused else { return }
        paused = true
        if voice == .file {
            cancel()
            deps.pauseFile()
        } else {
            ticket += 1
            cancel()
            deps.stopSpeech()
        }
    }

    func resume() {
        guard phase == .playing, paused else { return }
        paused = false
        if voice == .file {
            deps.resumeFile()
            if boundaries.isEmpty {
                let t = ticket
                schedule(CommentaryShortsRules.audioReadyTimeout, t) { [weak self] in self?.fileFailed(t) }
            }
        } else {
            // 문장 처음부터 다시 읽는다
            startLine(index)
        }
    }

    /// 화면을 닫는다 — 소리를 멈추고 배경 음악을 놓는다
    func close() {
        closed = true
        stopVoice()
        setHold(false)
    }

    private func stopVoice() {
        ticket += 1
        cancel()
        deps.stopSpeech()
        deps.stopFile()
        voice = .none
    }

    private func schedule(_ seconds: Double, _ t: Int, _ fire: @escaping @MainActor () -> Void) {
        cancel()
        cancelTimer = deps.after(seconds) { [weak self] in
            guard let self, self.ticket == t else { return }
            fire()
        }
    }

    private func cancel() {
        cancelTimer?()
        cancelTimer = nil
    }

    private func setHold(_ on: Bool) {
        guard holding != on else { return }
        holding = on
        deps.hold(on)
    }

    private func announceLine() {
        let text = line
        if !text.isEmpty { deps.announce(text) }
    }
}

/// 띄울 해설 쇼츠 — 쇼츠 카드에서 넘긴다
struct CommentaryShortsLaunch: Identifiable, Equatable {
    let verseId: Int
    let reference: String
    /// 그 쇼츠 카드와 같은 그림(에셋 이름). nil 이면 짙은 단색
    let background: String?
    var id: Int { verseId }
}

/// 전체 화면 플레이어 — 배경 그림 천천히 확대 · 어두운 막 · 가운데 큰 흰 자막 · 아래 점과 「1/4」 · ✕ · 일시정지/재생
struct CommentaryShortsView: View {
    let launch: CommentaryShortsLaunch
    let close: () -> Void

    @StateObject private var model: CommentaryShortsModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var zoom: CGFloat = 1
    @State private var fullOpen = false

    init(launch: CommentaryShortsLaunch, close: @escaping () -> Void) {
        self.launch = launch
        self.close = close
        _model = StateObject(wrappedValue: CommentaryShortsModel(verseId: launch.verseId))
    }

    var body: some View {
        ZStack {
            backdrop
            content
            VStack {
                topBar
                Spacer(minLength: 0)
            }
        }
        .task { await model.open() }
        .onAppear(perform: startZoom)
        .onDisappear { model.close() }
        .onChange(of: scenePhase) { p in
            if p != .active { model.pause() }
        }
        .sheet(isPresented: $fullOpen) { fullSheet }
        .accessibilityAction(.escape) { done() }
    }

    private func done() {
        model.close()
        close()
    }

    private func startZoom() {
        guard !reduceMotion else { return }
        withAnimation(.linear(duration: CommentaryShortsRules.zoomSeconds)) {
            zoom = CommentaryShortsRules.zoomTo
        }
    }

    @ViewBuilder private var backdrop: some View {
        GeometryReader { g in
            if let name = launch.background {
                Image(name)
                    .resizable()
                    .scaledToFill()
                    .frame(width: g.size.width, height: g.size.height)
                    .scaleEffect(zoom)
                    .clipped()
            } else {
                Bq.rgb(0x1F2A1C)
            }
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
        Color.black.opacity(0.55)
            .ignoresSafeArea()
            .accessibilityHidden(true)
    }

    private var topBar: some View {
        HStack {
            Button(action: done) {
                Text("✕")
                    .font(.body.weight(.bold))
                    .foregroundStyle(Color.white)
                    .frame(width: 44, height: 44)
                    .background(Color.black.opacity(0.35), in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(CommentaryShortsCopy.close)
            .accessibilityIdentifier("commentary-shorts.close")
            Spacer(minLength: 0)
            if !launch.reference.isEmpty {
                Text(launch.reference)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Color.white.opacity(0.92))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 4)
                    .background(Color.white.opacity(0.22), in: Capsule())
            }
        }
        .padding(.leading, 8)
        .padding(.trailing, 16)
        .padding(.top, 8)
    }

    @ViewBuilder private var content: some View {
        switch model.phase {
        case .loading:
            VStack(spacing: 12) {
                ProgressView().tint(.white)
                Text(CommentaryShortsCopy.loading).font(.body).foregroundStyle(Color.white.opacity(0.9))
            }
        case .playing:
            player
        case .ended:
            endScreen
        case .limit(let message):
            notice(message) {
                SubscribeCta(from: CommentaryShortsCopy.subscribeFrom, strong: true)
            }
        case .missing:
            notice(CommentaryShortsCopy.missing) { EmptyView() }
        case .failed(let message):
            notice(message) {
                Button(CommentaryShortsCopy.retry) { Task { await model.retry() } }
                    .buttonStyle(PrimaryButtonStyle())
                    .frame(maxWidth: 280)
            }
        }
    }

    private var player: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 72)
            caption
            Spacer(minLength: 24)
            dots
            pauseButton
                .padding(.top, 16)
                .padding(.bottom, 24)
        }
    }

    private var caption: some View {
        Text(model.line)
            .font(Bq.display(28, relativeTo: .title))
            .foregroundStyle(Color.white)
            .multilineTextAlignment(.center)
            .lineSpacing(8)
            .minimumScaleFactor(0.6)
            .padding(.horizontal, 28)
            .frame(maxWidth: .infinity)
            .id(model.index)
            .transition(.opacity)
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.3), value: model.index)
            .accessibilityAddTraits(.updatesFrequently)
            .accessibilityIdentifier("commentary-shorts.caption")
    }

    private var dots: some View {
        let count = model.lines.count
        let current = model.index
        return HStack(spacing: 8) {
            HStack(spacing: 6) {
                ForEach(0..<count, id: \.self) { i in
                    Circle()
                        .fill(Color.white.opacity(i == current ? 0.95 : 0.35))
                        .frame(width: 8, height: 8)
                }
            }
            Text(CommentaryShortsCopy.step(current, count))
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Color.white.opacity(0.92))
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(CommentaryShortsCopy.stepLabel(current, count))
    }

    private var pauseButton: some View {
        let label = model.paused ? CommentaryShortsCopy.play : CommentaryShortsCopy.pause
        let glyph = model.paused ? "play.fill" : "pause.fill"
        return Button { model.togglePause() } label: {
            Image(systemName: glyph)
                .font(.title2)
                .foregroundStyle(Color.white)
                .frame(width: 56, height: 56)
                .background(Color.white.opacity(0.25), in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityIdentifier("commentary-shorts.pause")
    }

    private var endScreen: some View {
        VStack(spacing: 12) {
            Text(CommentaryShortsCopy.ended)
                .font(Bq.display(22, relativeTo: .title2))
                .foregroundStyle(Color.white)
                .accessibilityAddTraits(.isHeader)
            Button(CommentaryShortsCopy.full) { fullOpen = true }
                .buttonStyle(PrimaryButtonStyle())
                .frame(maxWidth: 280)
                .accessibilityIdentifier("commentary-shorts.full")
            Button(CommentaryShortsCopy.replay) { model.replay() }
                .buttonStyle(SecondaryButtonStyle())
                .frame(maxWidth: 280)
                .accessibilityIdentifier("commentary-shorts.replay")
            if model.freeUser {
                Text(CommentaryShortsCopy.freeUsed)
                    .font(.body)
                    .foregroundStyle(Color.white.opacity(0.9))
                    .multilineTextAlignment(.center)
                    .padding(.top, 8)
                // 앱 안 구독 화면(StoreKit)만 — App Store 결제가 꺼져 있으면 단추가 없다
                SubscribeCta(from: CommentaryShortsCopy.subscribeFrom)
            }
        }
        .padding(24)
    }

    private func notice<Action: View>(_ text: String, @ViewBuilder action: () -> Action) -> some View {
        VStack(spacing: 12) {
            Text(text)
                .font(.title3.weight(.semibold))
                .foregroundStyle(Color.white)
                .multilineTextAlignment(.center)
            action()
            Button(CommentaryShortsCopy.close, action: done)
                .buttonStyle(SecondaryButtonStyle())
                .frame(maxWidth: 280)
        }
        .padding(24)
    }

    private var fullSheet: some View {
        NavigationStack {
            ScrollView {
                DeeperCardView(verseId: launch.verseId)
                    .padding(16)
            }
            .navigationTitle(CommentaryShortsCopy.fullTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("닫기") { fullOpen = false }
                }
            }
        }
    }
}
