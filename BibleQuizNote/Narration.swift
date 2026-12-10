import AVFoundation
import MediaPlayer
import SwiftUI

/// 서버 lib/tts-url.ts 의 TTS_URL_VERSION — 서버는 읽지 않는 캐시 키. vitest(lib/tts-url.ios.test.ts)가 두 값이 같은지 잠근다.
let ttsURLVersion = "hyunsu-9bd76e71a362f615-r20260924"

enum TTSPath {
    /// 퀴즈·암송 결과의 낭독 — 안드로이드 TTS 경로와 같다(source 없음)
    static func quiz(_ verseId: Int) -> String { "/api/tts?verseId=\(verseId)&v=\(ttsURLVersion)" }
    /// 성경 읽기 낭독 — 저장된 음원만 준다(요청 때 합성하지 않는다, app/api/tts)
    static func bible(_ verseId: Int) -> String { "/api/tts?verseId=\(verseId)&v=\(ttsURLVersion)&source=bible" }
}

/// 구절 낭독기. /api/tts 는 공개 음원 주소로 넘겨 준다(302).
/// 한 번 들은 절은 기기에 저장해 두고(MediaDiskCache.narration, 100MB) 다음부터 파일로 튼다 — 네트워크 0, 오프라인에서도 들린다
/// (안드로이드 NarrationCache 2026-12-01). 저장본이 없으면 통째로 받아 저장한 뒤 튼다. 받기에 실패하면 예전처럼 주소로 바로 튼다.
/// 여러 절을 차례로(성경 한 장) 읽을 수 있고, 잠금 화면·제어 센터에서 멈추고 다시 들을 수 있다.
/// 성경 듣기 학습(FEATURE_LISTENING)의 한 절 반복·따라 말할 시간·취침 타이머도 여기서 한다(안드로이드 BibleViewModel.listen 과 같은 순서).
@MainActor
final class Narrator: ObservableObject {
    static let shared = Narrator()

    /// 듣기 설정 — 반복은 1~10, 따라 말할 시간은 0~30초(웹 clamp 와 같다). 속도는 성경 0.9(lib/tts.ts BIBLE_SPEED_FACTOR)
    struct Options: Equatable {
        var repeats = 1
        var gapSeconds = 0
        var speed: Float = 1
    }

    @Published private(set) var current: Int?
    @Published private(set) var playing = false
    /// 저장본이 없어 음원을 받는 중인가 — 초대 받은 말씀의 「불러오기 취소」(안드로이드 Invites.kt loadingAudio)
    @Published private(set) var loading = false
    /// 따라 말할 시간(절 사이 쉼) 중인가
    @Published private(set) var inGap = false
    @Published private(set) var round = 0
    @Published private(set) var repeats = 1
    /// 마지막으로 소리가 난 절 — 「읽기가 어색해요」 는 이 절에만 보인다(웹 heard)
    @Published private(set) var heard: Int?
    /// 끝까지 다 읽은 묶음의 마지막 절(장 끝 안내용). 새로 읽기 시작하면 지운다
    @Published private(set) var finishedAt: Int?
    /// 실패한 절
    @Published private(set) var failedVerse: Int?
    /// 한 묶음이 어떻게 끝났는가 — 퀴즈 결과 낭독(QuizNarration)이 실패 때 기기 음성으로 넘어가려고 받는다(안드로이드 QuizNarrationController)
    enum Ending: Equatable { case finished, failed, interrupted }
    /// 지금 묶음을 건 쪽의 끝 알림 — 한 번만 부르고 비운다. 다른 묶음이 시작되거나 멈추면 interrupted
    private var onEnd: ((Ending) -> Void)?
    @Published var error: String?
    /// 취침 타이머 — 이 시각이 지나면 멈춘다
    @Published private(set) var sleepAt: Date?
    @Published private(set) var sleepMinutes = 0
    /// 취침 타이머로 멈춘 절(안내용)
    @Published private(set) var sleptAt: Int?

    private var queue: [(id: Int, path: String)] = []
    private var options = Options()
    private var title = ""
    private let player = AVPlayer()
    private var endObserver: NSObjectProtocol?
    private var failObserver: NSObjectProtocol?
    private var leaveObserver: NSObjectProtocol?
    private var gapTask: Task<Void, Never>?
    private var sleepTask: Task<Void, Never>?
    /// 절을 고를 때마다 올린다 — 받기가 늦게 끝나도 이미 넘어간 절을 다시 틀지 않는다
    private var loadToken = 0
    /// 지금 항목이 저장본에서 왔으면 그 키 — 재생이 실패하면 이 저장본만 지운다(안드로이드 NativeAudioEngine.forget)
    private var cachedKey: String?
    private var itemStatus: NSKeyValueObservation?

    private init() {
        endObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: nil, queue: .main) { [weak self] note in
            let item = note.object as? AVPlayerItem
            Task { @MainActor in
                guard let self, item == nil || item === self.player.currentItem else { return }
                self.itemEnded()
            }
        }
        failObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemFailedToPlayToEndTime, object: nil, queue: .main) { [weak self] note in
            let item = note.object as? AVPlayerItem
            Task { @MainActor in
                guard let self, item == nil || item === self.player.currentItem else { return }
                self.fail()
            }
        }
        // 「앱을 떠나면 소리 멈추기」(설정, 기본 켜짐) — 켜져 있으면 앱이 뒤로 갈 때 낭독을 멈춘다(안드로이드 BibleScreens ON_STOP)
        leaveObserver = NotificationCenter.default.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.busy, SoundPrefs.stopOnLeave else { return }
                self.stop()
            }
        }
        let center = MPRemoteCommandCenter.shared()
        center.playCommand.addTarget { [weak self] _ in Task { @MainActor in self?.resume() }; return .success }
        center.pauseCommand.addTarget { [weak self] _ in Task { @MainActor in self?.pause() }; return .success }
        center.nextTrackCommand.addTarget { [weak self] _ in Task { @MainActor in self?.skip() }; return .success }
    }

    var busy: Bool { current != nil }

    func play(verses: [(id: Int, path: String)], title: String, options: Options = Options(), onEnd: ((Ending) -> Void)? = nil) {
        guard !verses.isEmpty else { onEnd?(.failed); return }
        if sleepDue() { sleepDone(); onEnd?(.interrupted); return }
        stopPlayback()
        self.onEnd = onEnd
        self.options = Options(repeats: min(max(options.repeats, 1), 10), gapSeconds: min(max(options.gapSeconds, 0), 30), speed: options.speed)
        repeats = self.options.repeats
        queue = verses
        self.title = title
        error = nil
        failedVerse = nil
        finishedAt = nil
        sleptAt = nil
        round = 1
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio)
        try? AVAudioSession.sharedInstance().setActive(true)
        startHead()
    }

    func toggle() { playing ? pause() : resume() }

    /// 읽는 도중 절 사이 쉼만 바꾼다 — 정원 듣기의 「따라 읽기 10초」가 다음 절부터 바로 듣게(안드로이드 PlaylistController 는 끝날 때마다 follow 를 읽는다)
    func setGap(seconds: Int) {
        options.gapSeconds = min(max(seconds, 0), 30)
    }

    /// 잠금 화면 「일시 정지」로 멈춰 있는가(따라 말할 시간은 멈춤이 아니다)
    var paused: Bool { current != nil && !playing && !inGap }

    func pause() {
        player.pause()
        playing = false
        updateNowPlaying()
    }

    func resume() {
        guard current != nil, !inGap else { return }
        player.playImmediately(atRate: options.speed)
        playing = true
        updateNowPlaying()
    }

    func stop() {
        let wasNarrating = current != nil || loading
        stopPlayback()
        // 낭독과 무관한 자리(다음 문제·장 이동 등)에서도 불린다 — 낭독이 쓰던 세션이고 배경 음악·영상이 쓰고 있지 않을 때만 끈다(R1-01)
        if wasNarrating { MPNowPlayingInfoCenter.default().nowPlayingInfo = nil }
        if AudioSessionRules.mayDeactivate(wasNarrating: wasNarrating, bgm: Bgm.shared.phase, videoActive: AudioUsers.videoActive) {
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
    }

    /// 끝 알림을 꺼내 비운다 — 두 번 부르지 않게
    private func takeOnEnd() -> ((Ending) -> Void)? {
        let cb = onEnd
        onEnd = nil
        return cb
    }

    private func stopPlayback() {
        // 묶음을 건 쪽에 「끊겼다」고 알린다(멈춤·다른 묶음 시작·취침 타이머). 끝남·실패는 부르는 쪽이 먼저 꺼내 간다
        takeOnEnd()?(.interrupted)
        gapTask?.cancel()
        gapTask = nil
        loadToken += 1
        itemStatus = nil
        cachedKey = nil
        player.pause()
        player.replaceCurrentItem(with: nil)
        queue = []
        current = nil
        playing = false
        loading = false
        inGap = false
        round = 0
    }

    // MARK: 취침 타이머 — 벽시계 기준. 시각이 되면 멈추고 알린다

    func setSleep(minutes: Int, now: Date = Date()) {
        sleepTask?.cancel()
        sleepMinutes = minutes
        sleepAt = minutes > 0 ? now.addingTimeInterval(TimeInterval(minutes * 60)) : nil
        guard let at = sleepAt else { return }
        sleepTask = Task { [weak self] in
            let wait = at.timeIntervalSinceNow
            if wait > 0 { try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000)) }
            if Task.isCancelled { return }
            self?.sleepDone()
        }
    }

    private func sleepDue() -> Bool { sleepAt.map { Date() >= $0 } ?? false }

    private func sleepDone() {
        guard let at = sleepAt, Date() >= at else { return }
        let verse = current
        stop()
        sleepAt = nil
        sleepMinutes = 0
        sleptAt = verse
    }

    // MARK: 차례

    private func startHead() {
        guard let head = queue.first, let url = URL(string: ApiClient.shared.origin.absoluteString + head.path) else { stop(); return }
        current = head.id
        inGap = false
        loadToken += 1
        let token = loadToken
        playing = true
        heard = head.id
        updateNowPlaying()
        let key = MediaDiskCache.narrationKey(url)
        prefetchNext()
        if let file = MediaDiskCache.narration.lookup(key) {
            loading = false
            setItem(file, cachedKey: key)
            return
        }
        loading = true
        // 저장본이 없다 — 앞 항목을 비우고(옛 절이 이어 들리지 않게) 받는다
        itemStatus = nil
        player.replaceCurrentItem(with: nil)
        Task { [weak self] in
            let file = await MediaFetcher.shared.fetch(url, key: key, into: .narration)
            guard let self, token == self.loadToken, self.current == head.id else { return }
            self.loading = false
            self.setItem(file ?? url, cachedKey: file == nil ? nil : key)
        }
    }

    private func setItem(_ url: URL, cachedKey: String?) {
        self.cachedKey = cachedKey
        let item = AVPlayerItem(url: url)
        item.audioTimePitchAlgorithm = .spectral
        // 깨진 저장본은 끝남/실패 알림 없이 status 만 failed 가 된다 — 그것도 실패로 본다
        itemStatus = item.observe(\.status) { [weak self] item, _ in
            guard item.status == .failed else { return }
            Task { @MainActor in
                guard let self, item === self.player.currentItem else { return }
                self.fail()
            }
        }
        player.replaceCurrentItem(with: item)
        // 받는 동안 사용자가 멈췄으면 항목만 걸어 두고 소리는 내지 않는다
        if playing { player.playImmediately(atRate: options.speed) }
    }

    /// 다음 절을 미리 받아 둔다 — 장을 처음 들을 때 절 사이가 받기 시간만큼 벌어지지 않게(한 절만)
    private func prefetchNext() {
        guard queue.count > 1, let url = URL(string: ApiClient.shared.origin.absoluteString + queue[1].path) else { return }
        MediaFetcher.shared.prefetch(url, key: MediaDiskCache.narrationKey(url), into: .narration)
    }

    /// 한 번 다 읽었다 — 반복이 남았으면 같은 절을, 아니면 다음 절. 따라 말할 시간이 있으면 쉬고 간다
    private func itemEnded() {
        guard !queue.isEmpty else { return }
        if sleepDue() { sleepDone(); return }
        let gap = options.gapSeconds
        if gap > 0 {
            inGap = true
            playing = false
            gapTask?.cancel()
            gapTask = Task { [weak self] in
                try? await Task.sleep(nanoseconds: UInt64(gap) * 1_000_000_000)
                if Task.isCancelled { return }
                self?.proceed()
            }
        } else {
            proceed()
        }
    }

    private func proceed() {
        guard !queue.isEmpty else { return }
        if sleepDue() { sleepDone(); return }
        if round < options.repeats {
            round += 1
            startHead()
            return
        }
        advance()
    }

    private func advance() {
        guard !queue.isEmpty else { return }
        let done = queue.removeFirst()
        round = 1
        if queue.isEmpty {
            let cb = takeOnEnd()
            stop()
            finishedAt = done.id
            cb?(.finished)
        } else {
            startHead()
        }
    }

    /// 잠금 화면 「다음」 — 반복을 건너뛰고 다음 절로
    private func skip() {
        gapTask?.cancel()
        round = options.repeats
        advance()
    }

    private func fail() {
        if let key = cachedKey { MediaDiskCache.narration.remove(key) }
        let cb = takeOnEnd()
        let verse = current
        stop()
        failedVerse = verse
        error = "음성을 불러오지 못했어요. 연결을 확인하고 다시 들어 보세요."
        cb?(.failed)
    }

    private func updateNowPlaying() {
        MPNowPlayingInfoCenter.default().nowPlayingInfo = [
            MPMediaItemPropertyTitle: title,
            MPMediaItemPropertyArtist: "성경 퀴즈 노트",
            MPNowPlayingInfoPropertyPlaybackRate: playing ? Double(options.speed) : 0.0,
        ]
    }
}

/// 한 구절 듣기 단추의 글자 — 안드로이드 QuizScreen ListenButton(구절 카드·결과가 같이 쓴다) 글자 그대로
enum ListenLabel {
    static func text(loading: Bool, playing: Bool, failed: Bool) -> String {
        if loading { return "불러오는 중… (누르면 멈춤)" }
        if playing { return "⏹ 멈추기" }
        if failed { return "음성을 불러오지 못했어요 · 다시 듣기" }
        return "🔊 말씀 듣기"
    }
}

/// 한 구절 듣기 단추(구절 카드) — 누를 때만 재생(소리는 기본 꺼짐). 읽는 중·받는 중에 누르면 멈춘다(일시정지가 아니다, 안드로이드 ListenButton)
struct ListenButton: View {
    let verseId: Int
    let title: String
    @ObservedObject private var narrator = Narrator.shared

    var body: some View {
        let mine = narrator.current == verseId
        Button {
            if mine { narrator.stop() } else { narrator.play(verses: [(verseId, TTSPath.quiz(verseId))], title: title) }
        } label: {
            Text(ListenLabel.text(loading: mine && narrator.loading, playing: mine && !narrator.loading,
                                  failed: !mine && narrator.failedVerse == verseId))
        }
        .buttonStyle(SecondaryButtonStyle())
        .accessibilityIdentifier("listen.verse")
    }
}
