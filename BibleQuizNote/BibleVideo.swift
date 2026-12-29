import AVFoundation
import AVKit
import SwiftUI

/// lib/daily-video.ts DAILY_VIDEO — 안드로이드 DailyVideo 와 같은 값
enum BibleDailyVideo {
    static let id = "lost-sheep-v2"
    static let title = "잃은 양을 찾는 목자의 기쁨"
    static let passage = "누가복음 15장 4–7절"
    static let previewSeconds = 10.0
    static let poster = "/daily-video/lost-sheep-poster.webp"
    static var playPath: String { "/api/daily-video/play?episode=\(id)" }

    /// 받은 영상이 미리보기 길이면(비구독) 끝났을 때 안내를 보인다
    static func isPreview(seconds: Double) -> Bool { seconds > 0 && seconds <= previewSeconds + 0.2 }
}

/// 오늘의 3분 해설 동영상 — 서버가 구독 여부로 전체/10초 미리보기를 준다(/api/daily-video/play, 세션 쿠키 필요).
/// 앱은 판매하지 않는다 — 미리보기가 끝나도 구독 단추·링크 없이 사실만 말한다.
@MainActor
final class BibleVideoModel: ObservableObject {
    enum Phase { case idle, loading, playing, paused, ended, error }
    /// 준비·재생 중에는 배경 음악을 쉬게 한다(안드로이드 NativeVideoCard Bgm.hold, R1-02) — 단계가 바뀔 때마다 맞춘다
    @Published var phase: Phase = .idle { didSet { syncHold() } }
    private var holding = false
    @Published var preview = false
    @Published var duration = 0.0
    private(set) var player: AVPlayer?
    private var endObserver: NSObjectProtocol?
    private var statusObservation: NSKeyValueObservation?
    private var rateObservation: NSKeyValueObservation?

    func play() async {
        // 무음 스위치에서도 영상 소리가 나게 — 세션 범주를 영상 재생으로(R1-07). 낭독·배경 음악을 먼저 틀었는지와 무관하게 같게 동작한다
        activateSession()
        if let p = player, phase == .paused { p.play(); phase = .playing; return }
        stop()
        phase = .loading
        await ApiClient.shared.ensureSession()
        let origin = ApiClient.shared.origin
        guard let url = URL(string: origin.absoluteString + BibleDailyVideo.playPath) else { phase = .error; return }
        let cookies = HTTPCookieStorage.shared.cookies(for: origin) ?? []
        let asset = AVURLAsset(url: url, options: [AVURLAssetHTTPCookiesKey: cookies])
        let item = AVPlayerItem(asset: asset)
        let p = AVPlayer(playerItem: item)
        player = p
        statusObservation = item.observe(\.status, options: [.new]) { [weak self] item, _ in
            let status = item.status
            let seconds = item.duration.seconds
            Task { @MainActor in
                guard let self else { return }
                if status == .failed { self.phase = .error }
                if status == .readyToPlay, seconds.isFinite {
                    self.duration = seconds
                    self.preview = BibleDailyVideo.isPreview(seconds: seconds)
                }
            }
        }
        rateObservation = p.observe(\.timeControlStatus, options: [.new]) { [weak self] player, _ in
            let s = player.timeControlStatus
            Task { @MainActor in
                guard let self, self.phase != .ended, self.phase != .error else { return }
                if s == .playing { self.phase = .playing } else if s == .paused, self.phase == .playing { self.phase = .paused }
            }
        }
        endObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.phase = .ended }
        }
        p.play()
    }

    private func activateSession() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .moviePlayback)
        try? session.setActive(true)
    }

    private func syncHold() {
        let want = AudioSessionRules.videoHoldsBgm(phase)
        guard want != holding else { return }
        holding = want
        AudioUsers.videoActive = want
        Bgm.shared.hold(AudioSessionRules.videoHoldOwner, want)
    }

    func pause() {
        player?.pause()
        if phase == .playing { phase = .paused }
    }

    func stop() {
        player?.pause()
        player = nil
        statusObservation = nil
        rateObservation = nil
        if let o = endObserver { NotificationCenter.default.removeObserver(o) }
        endObserver = nil
        if phase != .error { phase = .idle }
    }
}

struct BibleDailyVideoCard: View {
    /// 옆 칸에 나란히 둘 바로가기(성경 탭의 「상황과 주제로 말씀 찾기」) — 없으면 영상 칸만 한 줄을 쓴다
    var companion: BibleQuickTile? = nil
    @StateObject private var model = BibleVideoModel()
    @State private var open = false
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // 확정안 — 색 원 아이콘 + 굵은 제목의 2칸 타일. 누르면 아래에 영상 칸이 펼쳐진다(예전과 같은 동작)
            HStack(alignment: .top, spacing: 12) {
                Button {
                    open.toggle()
                    if !open { model.stop() }
                } label: {
                    BibleQuickTileLabel(icon: open ? "chevron.down" : "play.fill", tone: .bloom, title: "오늘의 3분 해설 동영상")
                }
                .buttonStyle(.plain)
                .accessibilityValue(open ? "펼쳐짐" : "접힘")
                if let c = companion {
                    Button(action: c.action) {
                        BibleQuickTileLabel(icon: c.icon, tone: c.tone, title: c.title)
                    }
                    .buttonStyle(.plain)
                }
            }
            if open {
                VStack(alignment: .leading, spacing: 8) { details }
                    .bqCard()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onDisappear { model.stop() }
        .onChange(of: scenePhase) { p in if p != .active { model.pause() } }
    }

    @ViewBuilder private var details: some View {
        ZStack {
            Color.black
            if let p = model.player, model.phase != .idle {
                VideoPlayer(player: p)
            } else {
                // 채우기 그림은 칸보다 큰 크기를 알릴 수 있다 — 칸은 빈 색이 잡고 그림은 얹어 자른다(12-26 초장 화면 넘침과 같은 꼴)
                Color.clear
                    .overlay {
                        AsyncImage(url: URL(string: ApiClient.shared.origin.absoluteString + BibleDailyVideo.poster)) { img in
                            img.resizable().scaledToFill()
                        } placeholder: { Color.black }
                    }
                    .clipped()
                Button { Task { await model.play() } } label: {
                    Image(systemName: "play.fill").font(.title).foregroundStyle(.white)
                        .frame(width: 64, height: 64).background(Color.white.opacity(0.25), in: Circle())
                }
                .accessibilityLabel("오늘의 3분 해설 동영상 재생")
            }
        }
        .aspectRatio(16.0 / 9.0, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .accessibilityLabel("\(BibleDailyVideo.title) 해설 영상")
        Text(statusText).font(.subheadline).foregroundStyle(Bq.body)
        Text("성경 말씀의 이해를 돕기 위해 AI로 생성한 영상과 음성입니다.").font(.footnote).foregroundStyle(Bq.muted)
        Text(BibleDailyVideo.title).font(.body.weight(.bold)).foregroundStyle(Bq.title)
        Text("\(BibleDailyVideo.passage) · 3분").foregroundStyle(Bq.body)
        if model.duration == 0 || model.preview {
            Text(bqCopy("비구독 회원은 10초 미리보기 · 구독 회원은 전체 재생")).font(.footnote).foregroundStyle(Bq.muted)
        }
        if model.phase == .ended && model.preview {
            Text(bqCopy("10초 미리보기가 끝났어요. 전체 재생은 구독 회원에게 열려 있어요.")).foregroundStyle(Bq.body)
            SubscribeCta(from: "daily_bible_video")
        }
        if model.phase == .ended || model.phase == .error {
            Button(model.phase == .error ? "영상 다시 시도" : (model.preview ? "미리보기 다시 보기" : "영상 다시 보기")) {
                model.stop()
                model.phase = .idle
                Task { await model.play() }
            }
            .buttonStyle(SecondaryButtonStyle())
        }
    }

    private var statusText: String {
        switch model.phase {
        case .loading: return "영상을 불러오는 중이에요."
        case .playing: return "영상 재생 중"
        case .paused: return "영상 일시정지됨"
        case .error: return "영상을 불러오지 못했어요. 다시 시도해 주세요."
        case .ended: return "영상 재생 완료"
        case .idle: return "재생 버튼을 누르면 영상을 불러와요."
        }
    }
}

/// 성경 탭 2칸 타일의 한 칸(영상 칸 옆) — 아이콘·색·제목·누를 때
struct BibleQuickTile {
    let icon: String
    let tone: BqTone
    let title: String
    let action: () -> Void
}

/// 2칸 타일 모양 — 색 원 아이콘 위, 굵은 제목 아래(확정안 성경 탭)
struct BibleQuickTileLabel: View {
    let icon: String
    let tone: BqTone
    let title: String

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            BqIconCircle(systemName: icon, tone: tone)
            Text(title)
                .font(.body.weight(.bold))
                .foregroundStyle(Bq.title)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(14)
        .frame(maxWidth: .infinity, minHeight: 108, alignment: .topLeading)
        .background(Bq.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(Bq.line.opacity(0.6), lineWidth: 1))
        .contentShape(Rectangle())
    }
}
