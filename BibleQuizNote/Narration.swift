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

/// 구절 낭독기. /api/tts 는 공개 음원 주소로 넘겨 준다(302) — AVPlayer 가 그대로 따라간다.
/// 여러 절을 차례로(성경 한 장) 읽을 수 있고, 잠금 화면·제어 센터에서 멈추고 다시 들을 수 있다.
@MainActor
final class Narrator: ObservableObject {
    static let shared = Narrator()

    @Published private(set) var current: Int?
    @Published private(set) var playing = false
    @Published var error: String?

    private var queue: [(id: Int, path: String)] = []
    private var title = ""
    private let player = AVPlayer()
    private var endObserver: NSObjectProtocol?
    private var failObserver: NSObjectProtocol?

    private init() {
        endObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.advance() }
        }
        failObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemFailedToPlayToEndTime, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.fail() }
        }
        let center = MPRemoteCommandCenter.shared()
        center.playCommand.addTarget { [weak self] _ in Task { @MainActor in self?.resume() }; return .success }
        center.pauseCommand.addTarget { [weak self] _ in Task { @MainActor in self?.pause() }; return .success }
        center.nextTrackCommand.addTarget { [weak self] _ in Task { @MainActor in self?.advance() }; return .success }
    }

    func play(verses: [(id: Int, path: String)], title: String) {
        guard !verses.isEmpty else { return }
        queue = verses
        self.title = title
        error = nil
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio)
        try? AVAudioSession.sharedInstance().setActive(true)
        startHead()
    }

    func toggle() { playing ? pause() : resume() }

    func pause() {
        player.pause()
        playing = false
        updateNowPlaying()
    }

    func resume() {
        guard current != nil else { return }
        player.play()
        playing = true
        updateNowPlaying()
    }

    func stop() {
        player.pause()
        player.replaceCurrentItem(with: nil)
        queue = []
        current = nil
        playing = false
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    private func startHead() {
        guard let head = queue.first, let url = URL(string: ApiClient.shared.origin.absoluteString + head.path) else { stop(); return }
        current = head.id
        player.replaceCurrentItem(with: AVPlayerItem(url: url))
        player.play()
        playing = true
        updateNowPlaying()
    }

    private func advance() {
        guard !queue.isEmpty else { return }
        queue.removeFirst()
        if queue.isEmpty { stop() } else { startHead() }
    }

    private func fail() {
        error = "낭독을 불러오지 못했어요. 잠시 후 다시 들어 주세요."
        stop()
    }

    private func updateNowPlaying() {
        MPNowPlayingInfoCenter.default().nowPlayingInfo = [
            MPMediaItemPropertyTitle: title,
            MPMediaItemPropertyArtist: "성경 퀴즈 노트",
            MPNowPlayingInfoPropertyPlaybackRate: playing ? 1.0 : 0.0,
        ]
    }
}

/// 한 구절 듣기 단추(퀴즈·암송 결과)
struct ListenButton: View {
    let verseId: Int
    let title: String
    @ObservedObject private var narrator = Narrator.shared

    var body: some View {
        let mine = narrator.current == verseId
        Button {
            if mine { narrator.toggle() } else { narrator.play(verses: [(verseId, TTSPath.quiz(verseId))], title: title) }
        } label: {
            Label(mine && narrator.playing ? "멈추기" : "낭독 듣기", systemImage: mine && narrator.playing ? "pause.fill" : "speaker.wave.2.fill")
        }
        .buttonStyle(SecondaryButtonStyle())
        .accessibilityIdentifier("listen.verse")
    }
}
