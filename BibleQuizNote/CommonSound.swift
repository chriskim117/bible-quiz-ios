import AVFoundation
import SwiftUI
import UIKit

/// 이 기기의 소리 설정 — 안드로이드 SoundPrefs·SharedBiblePrefs, 웹 lib/sound-prefs 와 같은 뜻. **전부 기본 꺼짐.**
/// 화면에서는 `@AppStorage(SoundPrefs.sfxKey)` 처럼 같은 키를 쓴다(설정 스위치와 다른 곳의 단추가 같은 값을 본다).
enum SoundPrefs {
    /// 채점 뒤 구절 자동 낭독
    static let ttsKey = "sound.tts"
    /// 채점 효과음
    static let sfxKey = "sound.sfx"
    /// 찬송가 배경 음악
    static let bgmKey = "sound.bgm"
    /// 성경 화면에서 절을 누르면 읽어 주기
    /// 성경 화면의 스피커 단추(BibleViews·BiblePrefs.narrationOn)와 같은 저장값 — 두 단추가 한 값을 바꾼다
    static let bibleNarrationKey = "bible.narrationOn"

    static var tts: Bool { UserDefaults.standard.bool(forKey: ttsKey) }
    static var sfx: Bool { UserDefaults.standard.bool(forKey: sfxKey) }
    static var bgm: Bool { UserDefaults.standard.bool(forKey: bgmKey) }
    static var bibleNarration: Bool { UserDefaults.standard.bool(forKey: bibleNarrationKey) }
    /// 말씀 쇼츠 영상 소리(12-14 사용자) — 기본 꺼짐(음소거로 재생). 영상 위 🔇 단추와 설정 스위치가 이 값 하나를 함께 쓴다(안드로이드 SoundPrefs.shortsVideo)
    static let shortsVideoKey = "sound.shortsVideo"
    static var shortsVideo: Bool { UserDefaults.standard.bool(forKey: shortsVideoKey) }

    /// 앱을 떠나면(홈으로·화면 끄기) 낭독을 멈춘다 — 기본 켜짐(안드로이드 네이티브판은 늘 멈춘다, 웹 LeaveAudioRow 의 stopOnLeave)
    static let stopOnLeaveKey = "sound.stopOnLeave"
    /// 12-18 사용자 결정 — 안드로이드처럼 늘 켜짐(고를 수 없음). 예전에 끈 사람의 저장값은 읽지 않는다
    static var stopOnLeave: Bool { true }
    static let stopOnLeaveTitle = "앱을 떠나면 소리 멈추기"
    /// 켜짐 문장은 안드로이드·웹과 같다. 꺼짐 문장은 웹 LeaveAudioRow 의 것을 iOS 에 맞췄다(배경 음악은 늘 멈춘다)
    static func stopOnLeaveHint(_ on: Bool) -> String {
        on ? "홈으로 나가거나 화면을 끄면 낭독·배경 음악을 멈춰요" : "화면을 꺼도 낭독이 계속 들려요. 잠금 화면에서 멈출 수 있어요"
    }
}

/// 채점 효과음 — 안드로이드 Sfx(Sound.kt)·웹 lib/sfx.ts 가 오실레이터로 내는 소리를 같은 주파수·감쇠로 합성한다.
/// 정답: 딩(G5)·동(C6)·댕(E6)+여린 반짝임(C7), 배음 2배 0.35. 오답: 220→150Hz 미끄러짐 + 110→75Hz 0.4.
/// 설정의 「채점 효과음」이 꺼져 있으면 소리 내지 않는다 — 퀴즈 화면은 `Sfx.playCorrect()`/`Sfx.playWrong()` 만 부르면 된다.
enum Sfx {
    static let rate = 44100
    @MainActor private static var players: [AVAudioPlayer] = []

    /// 한 음 — 15ms 에 vol 까지 오르고, 30ms 뒤부터 시정수 dur*0.3 으로 사라진다(웹 bell)
    static func bell(_ out: inout [Float], hz: Double, at: Double, dur: Double, vol: Double) {
        for (mult, mix) in [(1.0, 1.0), (2.0, 0.35)] {
            let start = Int(at * Double(rate))
            let end = min(out.count, Int((at + dur + 0.3) * Double(rate)))
            guard start < end else { continue }
            for i in start..<end {
                let t = Double(i) / Double(rate) - at
                let env: Double
                if t < 0.015 { env = vol * mix * (t / 0.015) }
                else if t < 0.03 { env = vol * mix }
                else { env = vol * mix * exp(-(t - 0.03) / (dur * 0.3)) }
                out[i] += Float(env * sin(2 * .pi * hz * mult * t))
            }
        }
    }

    static func correct() -> [Float] {
        var out = [Float](repeating: 0, count: Int(1.6 * Double(rate)))
        let t = 0.02
        bell(&out, hz: 783.99, at: t, dur: 0.45, vol: 0.16)
        bell(&out, hz: 1046.5, at: t + 0.12, dur: 0.45, vol: 0.16)
        bell(&out, hz: 1318.5, at: t + 0.24, dur: 0.9, vol: 0.18)
        bell(&out, hz: 2093.0, at: t + 0.24, dur: 0.7, vol: 0.05)
        return out
    }

    static func wrong() -> [Float] {
        var out = [Float](repeating: 0, count: Int(0.55 * Double(rate)))
        var phase = 0.0, subPhase = 0.0
        for i in out.indices {
            let t = Double(i) / Double(rate) - 0.02
            if t < 0 || t > 0.5 { continue }
            let g = t < 0.012 ? 0.18 * t / 0.012 : (t < 0.05 ? 0.18 : 0.18 * exp(-(t - 0.05) / 0.12))
            let k = min(t, 0.28) / 0.28
            let hz = 220 * exp(log(150.0 / 220) * k)
            let subHz = 110 * exp(log(75.0 / 110) * k)
            phase += 2 * .pi * hz / Double(rate)
            subPhase += 2 * .pi * subHz / Double(rate)
            out[i] = Float(g * (sin(phase) + 0.4 * sin(subPhase)))
        }
        return out
    }

    /// 16비트 모노 WAV — AVAudioPlayer 가 메모리에서 바로 연다
    static func wav(_ samples: [Float]) -> Data {
        var data = Data()
        func le<T: FixedWidthInteger>(_ v: T) { withUnsafeBytes(of: v.littleEndian) { data.append(contentsOf: $0) } }
        let bytes = UInt32(samples.count * 2)
        data.append(contentsOf: Array("RIFF".utf8)); le(UInt32(36) + bytes)
        data.append(contentsOf: Array("WAVE".utf8))
        data.append(contentsOf: Array("fmt ".utf8)); le(UInt32(16)); le(UInt16(1)); le(UInt16(1))
        le(UInt32(rate)); le(UInt32(rate * 2)); le(UInt16(2)); le(UInt16(16))
        data.append(contentsOf: Array("data".utf8)); le(bytes)
        for s in samples { le(Int16(max(-1, min(1, s)) * Float(Int16.max))) }
        return data
    }

    @MainActor static func playCorrect() { if SoundPrefs.sfx { play(correct()) } }
    @MainActor static func playWrong() { if SoundPrefs.sfx { play(wrong()) } }

    @MainActor static func play(_ samples: [Float]) {
        guard let p = try? AVAudioPlayer(data: wav(samples)) else { return }
        players.removeAll { !$0.isPlaying }
        players.append(p)
        p.play()
    }
}

struct BgmTrack: Decodable, Equatable {
    let file: String
    var title: String?
    var gain: Double?
}

struct BgmList: Decodable { var tracks: [BgmTrack]? }

enum BgmPhase: Equatable { case off, loading, playing, paused, interrupted, error }

/// 공용 오디오 세션을 누가 쓰고 있는가 — 낭독·배경 음악·해설 영상이 한 세션(AVAudioSession.sharedInstance)을 같이 쓴다.
/// 낭독이 멈출 때 세션을 끄면(setActive(false)) 같은 앱의 배경 음악 I/O 도 멈추는데 Bgm 은 알림을 받지 못해 「재생 중」으로 남았다(R1-01).
/// 그래서 끄기는 「낭독이 실제로 쓰고 있었고, 배경 음악·영상이 쓰고 있지 않을 때」만 한다.
enum AudioSessionRules {
    /// 배경 음악이 세션을 쓰고 있다고 볼 단계 — 받는 중·재생 중
    static func bgmUsesSession(_ phase: BgmPhase) -> Bool { phase == .loading || phase == .playing }

    /// 낭독을 멈추며 세션을 꺼도 되는가
    static func mayDeactivate(wasNarrating: Bool, bgm: BgmPhase, videoActive: Bool) -> Bool {
        wasNarrating && !bgmUsesSession(bgm) && !videoActive
    }

    /// 해설 영상이 배경 음악을 쉬게 하는 단계 — 준비 중·재생 중(안드로이드 NativeVideoController 가 Bgm.hold 를 잡는 동안과 같다)
    static func videoHoldsBgm(_ phase: BibleVideoModel.Phase) -> Bool { phase == .loading || phase == .playing }

    /// 해설 영상의 Bgm.hold 이름표
    static let videoHoldOwner = "dailyVideo"
}

/// 지금 세션을 쓰는 영상이 있는가 — 해설 영상 모델이 켜고 끈다(낭독 정지가 영상 소리를 끊지 않게)
@MainActor
enum AudioUsers {
    static var videoActive = false
}

/// 찬송가 배경 음악 — 안드로이드 Bgm·BackgroundMusicController 와 같다: 곡을 섞어 한 곡씩 끝까지, 한 바퀴 돌면 다시 섞되 직전 곡과 잇지 않는다.
/// 음량 0.32 × 곡별 보정. **앱이 화면에 있을 때만** 튼다(백그라운드에서 멈춘다), 낭독 중에도 그대로 흐른다(09-26 결정).
/// 못 여는 곡은 건너뛰고, 전부 실패하면 사용자가 다시 재생을 누를 때까지 기다린다(재시도 반복 없음).
/// 한 번 들은 곡은 기기에 남겨 두고 다시 받지 않는다(MediaDiskCache.bgm 40MB, 안드로이드 BgmCache 2026-11-24) — 곡 주소는 파일명이 곧 곡이라 불변.
/// 저장본은 첫 곡을 틀 때 처음 만든다(배경 음악은 기본 꺼짐 — 켠 사람만 치른다).
@MainActor
final class Bgm: ObservableObject {
    static let shared = Bgm()
    static let volume = 0.32

    @Published private(set) var phase: BgmPhase = .off
    @Published private(set) var title: String?

    private let api: ApiClient
    private var tracks: [BgmTrack] = []
    private var order: [BgmTrack] = []
    private var index = 0
    private var failed: Set<String> = []
    private var current: BgmTrack?
    private var position: CMTime = .zero
    private var player: AVPlayer?
    private var statusObservation: NSKeyValueObservation?
    private var itemObservation: NSKeyValueObservation?
    private var observers: [NSObjectProtocol] = []
    /// 지금 곡에만 붙은 끝남·실패 알림 — 곡을 바꿀 때 뗀다
    private var itemObservers: [NSObjectProtocol] = []
    private var generation = 0
    private var foreground = true
    private var holds: Set<String> = []
    /// 지금 곡이 저장본에서 왔으면 그 키 — 그 곡이 실패하면 저장본만 지운다(다음엔 네트워크로 다시 받는다)
    private var cachedKey: String?

    init(api: ApiClient = .shared) {
        self.api = api
        let nc = NotificationCenter.default
        observers.append(nc.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.foreground = false; self?.sync() }
        })
        observers.append(nc.addObserver(forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.foreground = true; self?.sync() }
        })
        observers.append(nc.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] note in
            let began = (note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt) == AVAudioSession.InterruptionType.began.rawValue
            Task { @MainActor in if began { self?.interrupt() } }
        })
        observers.append(nc.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { [weak self] note in
            let unplugged = (note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt) == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue
            Task { @MainActor in if unplugged { self?.interrupt() } }
        })
    }

    /// 사용자가 켰고 운영 스위치로 끄지 않았다
    private var enabled: Bool { SoundPrefs.bgm && AppSwitches.shared.isOn("bgm") }
    private var wanted: Bool { enabled && foreground && holds.isEmpty }

    /// 영상처럼 배경 음악이 쉬어야 하는 동안 — 이름표마다 따로 잡고 놓는다
    func hold(_ owner: String, _ on: Bool) {
        if on { holds.insert(owner) } else { holds.remove(owner) }
        sync()
    }

    /// 설정이 바뀌거나 앱이 앞으로 오면 부른다. [userAction] 은 사용자가 켠 누름 — 막혀 있던 재생도 다시 시도한다.
    func sync(userAction: Bool = false) {
        if !enabled {
            stopPlayer(); current = nil; position = .zero; failed = []
            phase = .off; title = nil
            return
        }
        if phase == .off || userAction { failed = []; if phase != .playing && phase != .loading { phase = .paused } }
        if !wanted { pause(); return }
        if (phase == .interrupted || phase == .error) && !userAction { return }
        if phase == .loading || phase == .playing { return }
        start()
    }

    /// 설정 스위치·떠 있는 단추가 함께 쓰는 켜고 끄기
    func setEnabled(_ on: Bool) {
        UserDefaults.standard.set(on, forKey: SoundPrefs.bgmKey)
        sync(userAction: on)
    }

    nonisolated static func validFile(_ file: String) -> Bool {
        file.range(of: #"^[A-Za-z0-9_.-]+\.mp3$"#, options: .regularExpression) != nil
    }

    /// 다시 섞되 직전 곡(last)으로 시작하지 않는다
    nonisolated static func reshuffle(_ items: [BgmTrack], last: String?, shuffle: ([BgmTrack]) -> [BgmTrack] = { $0.shuffled() }) -> [BgmTrack] {
        var out = shuffle(items)
        if out.count > 1, out.first?.file == last { out = Array(out.dropFirst()) + [out[0]] }
        return out
    }

    private func start() {
        generation += 1
        let ticket = generation
        phase = .loading
        Task {
            if tracks.isEmpty {
                var fetched: [BgmTrack] = []
                if case .ok(_, let data) = await api.get("/api/bgm"), let list = ApiClient.decode(BgmList.self, data) { fetched = list.tracks ?? [] }
                guard ticket == generation, wanted else { return }
                var seenFiles = Set<String>()
                tracks = fetched.filter { Self.validFile($0.file) && seenFiles.insert($0.file).inserted }
            }
            guard ticket == generation, wanted else { return }
            if tracks.isEmpty { phase = .error; return }
            if current == nil {
                repeat {
                    if index >= order.count { order = Self.reshuffle(tracks, last: order.last?.file); index = 0 }
                    current = order[index]; index += 1
                } while failed.contains(current!.file) && failed.count < tracks.count
                position = .zero
            }
            guard let track = current else { return }
            load(track, ticket: ticket)
        }
    }

    private func load(_ track: BgmTrack, ticket: Int) {
        stopPlayer()
        let enc = track.file.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? track.file
        guard let url = URL(string: api.origin.absoluteString + "/api/bgm/track?f=" + enc) else { failTrack(track, ticket: ticket); return }
        let key = MediaDiskCache.bgmKey(url)
        if let file = MediaDiskCache.bgm.lookup(key) {
            attach(track, url: file, cachedKey: key, ticket: ticket)
            return
        }
        // 저장본이 없다 — 통째로 받아 저장한 뒤 그 파일을 튼다(실패하면 예전처럼 주소로). 받는 동안은 「준비 중」이다
        Task { [weak self] in
            let file = await MediaFetcher.shared.fetch(url, key: key, into: .bgm)
            guard let self, ticket == self.generation, self.wanted else { return }
            self.attach(track, url: file ?? url, cachedKey: file == nil ? nil : key, ticket: ticket)
        }
    }

    private func attach(_ track: BgmTrack, url: URL, cachedKey: String?, ticket: Int) {
        self.cachedKey = cachedKey
        // 낭독기(Narrator)도 .playback 을 쓴다 — 이미 그 범주면 낭독의 모드를 건드리지 않는다
        let session = AVAudioSession.sharedInstance()
        if session.category != .playback { try? session.setCategory(.playback) }
        try? session.setActive(true)
        let item = AVPlayerItem(url: url)
        let p = AVPlayer(playerItem: item)
        p.volume = Float(min(1, max(0, Self.volume * (track.gain ?? 1))))
        player = p
        itemObservation = item.observe(\.status) { [weak self] item, _ in
            let failedNow = item.status == .failed
            Task { @MainActor in if failedNow { self?.failTrack(track, ticket: ticket) } }
        }
        statusObservation = p.observe(\.timeControlStatus) { [weak self] p, _ in
            let playing = p.timeControlStatus == .playing
            Task { @MainActor in
                guard let self, ticket == self.generation, self.wanted, playing else { return }
                self.phase = .playing
                self.title = track.title
            }
        }
        itemObservers.append(NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main) { [weak self] _ in
            Task { @MainActor in
                guard let self, ticket == self.generation, self.wanted else { return }
                self.generation += 1; self.stopPlayer(); self.current = nil; self.position = .zero; self.failed = []; self.phase = .paused
                self.start()
            }
        })
        itemObservers.append(NotificationCenter.default.addObserver(forName: .AVPlayerItemFailedToPlayToEndTime, object: item, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.failTrack(track, ticket: ticket) }
        })
        if position != .zero { p.seek(to: position) }
        p.play()
    }

    private func failTrack(_ track: BgmTrack, ticket: Int) {
        guard ticket == generation, wanted else { return }
        generation += 1
        if let key = cachedKey { MediaDiskCache.bgm.remove(key) }
        stopPlayer(); current = nil; position = .zero
        failed.insert(track.file)
        if failed.count >= tracks.count { phase = .error } else { phase = .paused; start() }
    }

    private func pause() {
        generation += 1
        if phase == .playing, let p = player { position = p.currentTime() }
        stopPlayer()
        if phase != .interrupted && phase != .error { phase = enabled ? .paused : .off }
    }

    func interrupt() {
        guard enabled, phase == .playing || phase == .loading else { return }
        pause()
        phase = .interrupted
    }

    private func stopPlayer() {
        player?.pause()
        statusObservation = nil
        itemObservation = nil
        itemObservers.forEach { NotificationCenter.default.removeObserver($0) }
        itemObservers = []
        player = nil
        cachedKey = nil
    }

    /// 설정 화면의 한 줄 상태(안드로이드 SettingsScreen 소리 칸과 같은 문장)
    var note: String? {
        switch phase {
        case .loading: return "배경 음악을 준비하고 있어요."
        case .playing: return title.map { "재생 중 · \($0)" }
        case .paused: return holds.isEmpty ? nil : "배경 음악이 잠시 쉬고 있어요."
        case .interrupted: return "다른 소리나 오디오 출력 변경으로 배경 음악을 멈췄어요."
        case .error: return "배경 음악을 불러오지 못했어요. 연결을 확인하고 다시 재생해 주세요."
        case .off: return nil
        }
    }
}

/// 떠 있는 배경 음악 단추(안드로이드 BgmFloatingButton) — 48 원형, 켜져 있으면 왼쪽에 「♪ 곡 이름」 알약.
/// 설정의 「찬송가 배경 음악」 스위치와 같은 저장값을 바꾼다. 큰 글자에서는 알약을 숨긴다.
/// 배경 음악이 꺼져 있으면 그리지 않는다(2026-12-24 사용자 지시) — 켜는 길은 설정 › 소리 「배경 음악」 스위치(BgmFloating.visible).
struct BgmFloatingButton: View {
    @ObservedObject private var bgm = Bgm.shared
    @AppStorage(SoundPrefs.bgmKey) private var on = false
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        // 빈 ZStack 도 화면에 남아 .task(저장값과 재생 맞추기)는 단추가 숨어 있어도 돈다
        ZStack {
            if BgmFloating.visible(enabled: on, phase: bgm.phase) { button }
        }
        .task { bgm.sync() }
    }

    private var button: some View {
        HStack(spacing: 8) {
            if on, bgm.phase == .playing, let t = bgm.title, typeSize < .accessibility1 {
                Text("♪ \(t)")
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(Bq.accentStrong)
                    .lineLimit(1)
                    .frame(maxWidth: 200)
                    .padding(.horizontal, 12).padding(.vertical, 6)
                    .background(Bq.card.opacity(0.85), in: Capsule())
                    .allowsHitTesting(false)
            }
            Button {
                bgm.setEnabled(!on)
            } label: {
                Image(systemName: on ? "speaker.wave.2.fill" : "music.note")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(on ? Bq.onAccent : Bq.accent)
                    .frame(width: 48, height: 48)
                    .background(on ? Bq.accent : Bq.card, in: Circle())
                    .shadow(color: Color.black.opacity(0.15), radius: 6, y: 2)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(on ? "배경 음악 끄기" : "배경 음악 켜기")
            .accessibilityIdentifier("bgm.toggle")
        }
    }
}

/// 떠 있는 음악 단추를 그리는가 — 순수 판정(시험용).
/// 배경 음악을 켰으면(재생 중·준비 중·영상 보는 동안 쉬는 중·끊김·오류 모두) 보이고, 꺼져 있으면 숨긴다.
/// 저장값은 꺼졌는데 소리가 아직 나는 틈(재생 중·준비 중)에는 끌 길이 남도록 보인다.
enum BgmFloating {
    static func visible(enabled: Bool, phase: BgmPhase) -> Bool {
        enabled || phase == .playing || phase == .loading
    }
}
