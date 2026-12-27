import AVFoundation
import SwiftUI

// 퀴즈 화면의 부속 — 안드로이드 1.1.31 과 같은 규칙(NativeRoutes.kt QuizEntry.parse · QuizViewModel Scope · QuizScreen Result ·
// ReciteDrafts.kt · ResultCards.kt AskToListenCard · NativeQuizListen.kt · Copyright.kt). 문장은 안드로이드·웹과 한 글자까지 같게 둔다.

// MARK: - 퀴즈 진입(알림·모임 목표) — NativeRoutes.kt QUIZ_KEYS · QuizEntry.parse, 웹 lib/daily-quiz-entry.ts

extension QuizEntry {
    /// 안드로이드 QuizEntry.DAILY_ERROR · 웹 dailyQuizEntry 의 오류 문장
    static let dailyError = "오늘의 퀴즈 링크를 확인하지 못했어요. 받은 알림을 다시 열어 주세요."

    /// 첫 화면(`/`)에서 이 열쇠 중 하나라도 있으면 퀴즈 진입이다(안드로이드 NativeRoutes.QUIZ_KEYS).
    /// from·back 은 들어온 곳 표시, new 는 오늘의 퀴즈 알림이 붙이는 날짜다.
    static let routeKeys: Set<String> = ["retry", "verse", "mode", "goalBook", "goalChapter", "dailyQuiz", "new", "from", "back"]

    /// 모임 「목표 장에서 풀어 물주기」가 여는 경로(안드로이드 Group.kt ForestSection)
    static func goalPath(bookId: Int, chapter: Int) -> String { "/?goalBook=\(bookId)&goalChapter=\(chapter)" }

    /// 쿼리로 첫 문제를 고른다. 퀴즈 진입이지만 첫 문제를 집지 않으면(모드만·new 만) nil — 평소 출제.
    /// 오늘의 퀴즈(dailyQuiz)는 다른 진입과 섞이거나 모양이 틀리면 다시 풀기로 바꾸지 않고 오류로 알린다.
    static func parse(_ items: [URLQueryItem]) -> QuizEntry? {
        func first(_ key: String) -> String? { items.first(where: { $0.name == key }).map { $0.value ?? "" } }
        func pos(_ key: String) -> Int? {
            guard let raw = first(key), let n = Int(raw), n > 0, n <= Int(Int32.max) else { return nil }
            return n
        }
        let mode = first("mode")
        let dailies = items.filter { $0.name == "dailyQuiz" }
        if !dailies.isEmpty {
            let raw = dailies[0].value ?? ""
            let conflict = ["retry", "verse", "goalBook", "goalChapter"].contains { !(first($0) ?? "").isEmpty }
                || (!(mode ?? "").isEmpty && mode != "quiz")
            guard dailies.count == 1, !conflict, raw.range(of: #"^\d+$"#, options: .regularExpression) != nil,
                  let id = Int(raw), id >= 1, id <= Int(Int32.max) else { return .invalid(message: dailyError) }
            return .daily(verseId: id)
        }
        // 다시 풀기(?retry=, 오답 노트·정원 복습)가 고른 절(?verse=, 새 문제 한도)보다 먼저다(웹 QuizClient·안드로이드 QuizEntry 와 같다)
        if let v = pos("retry") { return .of(verseId: v, recite: mode == "recite") }
        if let v = pos("verse") { return .picked(verseId: v, recite: mode == "recite") }
        if let b = pos("goalBook"), let c = pos("goalChapter") { return .goal(bookId: b, chapter: c) }
        return nil
    }

    /// 입구가 모드를 정하는가(다시 풀기·암송하기). 오늘의 퀴즈·모임 목표는 첫 문제만 집고 그다음은 평소 출제라 모드·범위를 고를 수 있다
    var fixesMode: Bool {
        switch self {
        case .retry, .recite, .picked: return true
        case .daily, .goal, .invalid: return false
        }
    }
}

// MARK: - 출제 범위 — 안드로이드 QuizViewModel Scope · QuizScreen Controls

enum QuizScope: Equatable, Hashable {
    case all
    /// "OT" 구약 · "NT" 신약
    case testament(String)
    case book(id: Int, name: String)

    var label: String {
        switch self {
        case .all: return "전체 성경"
        case .testament(let code): return code == "OT" ? "구약" : "신약"
        case .book(_, let name): return name
        }
    }

    static let booksFailedNotice = "책 목록을 불러오지 못했어요. 전체 성경으로는 풀 수 있어요."
    static let booksRetry = "책 목록 다시 불러오기"
}

enum QuizRequest {
    /// POST /api/quiz 본문 — 안드로이드 QuizViewModel.next 와 같은 갈래. 진입(첫 문제)이 범위보다 먼저다.
    /// resume 은 처음 열 때·진입 없이·빈칸 퀴즈일 때만(직전에 받고 안 푼 문제를 돌려받는다).
    static func body(mode: String, entry: QuizEntry?, scope: QuizScope, resume: Bool) -> [String: Any] {
        var body: [String: Any] = ["mode": mode]
        switch entry {
        case .daily(let id)?: body["dailyVerseId"] = id
        case .retry(let id)?, .recite(let id)?: body["verseId"] = id
        case .picked(let id, _)?: body["pickedVerseId"] = id
        case .goal(let b, let c)?:
            body["bookIds"] = [b]
            body["chapter"] = c
        case .invalid?, nil:
            switch scope {
            case .all: break
            case .testament(let code): body["testament"] = code
            case .book(let id, _): body["bookIds"] = [id]
            }
        }
        if resume && entry == nil && mode == "quiz" { body["resume"] = true }
        return body
    }
}

// MARK: - 결과 문구 — 안드로이드 QuizScreen Result · gardenLine

enum QuizResultCopy {
    /// lib/constants.ts TALENT_NOTICE_FREE
    static let talentNoticeFree = TalentCopy.noticeFree

    static func score(_ score: Int) -> String { "\(score)/100" }

    /// 「+N 달란트 적립 · 보유 N」 또는 「보유 달란트 N」과 무료 안내. 모을 수 없고(무료) 가진 것도 0 이면 nil —
    /// 첫 정답 화면에 「보유 달란트 0」이 먼저 보였다(2026-11-24, 웹 QuizClient 와 같다)
    static func talents(_ t: Talents?) -> (badge: String, notice: String?)? {
        let earned = t?.earned ?? 0
        let balance = t?.balance ?? 0
        if t?.canEarn == false && balance == 0 { return nil }
        let badge = earned > 0 ? "+\(earned) 달란트 적립 · 보유 \(grouped(balance))" : "보유 달란트 \(grouped(balance))"
        return (badge, t?.canEarn == false ? talentNoticeFree : nil)
    }

    /// 세 자리마다 쉼표(안드로이드 "%,d")
    static func grouped(_ n: Int) -> String {
        let digits = String(abs(n))
        var out = ""
        for (i, ch) in digits.enumerated() {
            if i > 0 && (digits.count - i) % 3 == 0 { out.append(",") }
            out.append(ch)
        }
        return (n < 0 ? "-" : "") + out
    }

    /// 웹 결과 화면의 정원 문장과 같다(QuizClient). 이벤트가 없으면 nil
    static func gardenLine(_ g: GradeGarden?) -> (text: String, path: String)? {
        switch g?.event {
        case "planted": return ("🌱 이 말씀이 정원에 심겼어요 · 내일 물 주러 오세요", "/garden")
        case "grown":
            let stage = g?.stage ?? 0
            if stage >= Garden.maxStage { return ("🍎 믿음의 나무에 열매 하나가 맺혔어요! 보러 가기", "/garden#faith-tree") }
            let label = Garden.stageLabels.indices.contains(stage) ? Garden.stageLabels[stage] : ""
            return ("🌿 말씀이 자랐어요 — \(label)", "/garden")
        case "watered": return ("💧 복습했어요 · 정원에서 다음 물주기 시각 확인하기", "/garden")
        case "replant": return ("🌧 성장 단계는 그대로예요 · 정원에서 다시 복습해 보세요", "/garden")
        default: return nil
        }
    }

    /// 「내가 쓴 말씀」은 암송이고 만점이 아닐 때만(안드로이드 Result)
    static func showsTyped(recite: Bool, score: Int, typed: String?) -> Bool {
        recite && score < 100 && !(typed ?? "").isEmpty
    }
}

// MARK: - 결과 화면 자동 낭독 — 안드로이드 NativeQuizListen

enum QuizListen {
    /// 자동 낭독은 정답 900ms·오답 400ms 뒤(웹 VerseAudio)
    static func autoDelayMs(correct: Bool) -> Int { correct ? 900 : 400 }
    static func toggleLabel(on: Bool) -> String { on ? "자동 낭독 끄기" : "자동 낭독 켜기" }
}

/// 결과 낭독의 상태와 글자 — 안드로이드 QuizNarrationController·NativeQuizListen 글자 그대로.
/// 준비된 음원(/api/tts)을 먼저 틀고, 못 받으면 이 기기에 설치된 한국어 음성으로 읽는다(결과 화면만, 성경·정원 낭독은 하지 않는다).
enum QuizNarrationRules {
    enum Phase: Equatable { case idle, loading, playing }
    enum Outcome: Equatable { case none, ended, stopped, failed, unavailable }

    /// 단추 글자 — 받는 중·읽는 중에 누르면 멈춘다
    static func buttonLabel(phase: Phase, deviceVoice: Bool, outcome: Outcome) -> String {
        switch phase {
        case .loading: return deviceVoice ? "기기 음성을 준비하는 중… (누르면 멈춤)" : "불러오는 중… (누르면 멈춤)"
        case .playing: return deviceVoice ? "기기 음성으로 낭독 중 · 멈추기" : "⏹ 멈추기"
        case .idle: return outcome == .failed || outcome == .unavailable ? "다시 듣기" : "🔊 말씀 듣기"
        }
    }

    /// 단추 아래 한 줄 — 멈춰 있을 때만(읽는 동안은 비운다)
    static func message(phase: Phase, outcome: Outcome, deviceVoice: Bool) -> String? {
        guard phase == .idle else { return nil }
        switch outcome {
        case .none: return nil
        case .ended: return deviceVoice ? "낭독을 마쳤어요. 준비된 음성을 받지 못해 이 기기의 음성으로 읽었어요." : "낭독을 마쳤어요."
        case .stopped: return "낭독을 멈췄어요."
        case .unavailable: return "음원을 받지 못했고 설치된 한국어 기기 음성을 찾지 못했어요. 기기의 음성 출력 설정에서 한국어 음성을 확인해 주세요."
        case .failed: return "음원과 기기 음성으로 낭독하지 못했어요. 다시 시도해 주세요."
        }
    }

    /// 지금 단계 — 기기 음성이면 그쪽 단계, 아니면 공용 낭독기(Narrator)가 이 절을 받는 중인지·읽는 중인지
    static func phase(deviceVoice: Bool, devicePhase: Phase, remoteActive: Bool, narratorCurrent: Int?, narratorLoading: Bool, verseId: Int) -> Phase {
        if deviceVoice { return devicePhase }
        guard remoteActive, narratorCurrent == verseId else { return .idle }
        return narratorLoading ? .loading : .playing
    }

    /// 기기 음성 고르기 — 한국어만, ko-KR 먼저, 품질 높은 것, 이름 순(안드로이드 koreanDeviceVoice). 내려받기·네트워크 합성은 요청하지 않는다
    struct VoiceChoice: Equatable {
        let identifier: String
        let language: String
        let quality: Int
    }

    static func koreanVoice(_ voices: [VoiceChoice]) -> VoiceChoice? {
        voices
            .filter { $0.language.lowercased().hasPrefix("ko") }
            .sorted { a, b in
                let ak = a.language == "ko-KR", bk = b.language == "ko-KR"
                if ak != bk { return ak }
                if a.quality != b.quality { return a.quality > b.quality }
                return a.identifier < b.identifier
            }
            .first
    }
}

/// 이 기기의 한국어 음성으로 한 번 읽기 — 안드로이드 NativeDeviceSpeech(속도 0.85·높이 0.8, 10초 안에 시작하지 못하면 실패)
final class QuizDeviceSpeech: NSObject, AVSpeechSynthesizerDelegate {
    enum Result { case ended, failed, unavailable, interrupted }

    private let synth = AVSpeechSynthesizer()
    private var generation = 0
    private var current: AVSpeechUtterance?
    private var onStart: (() -> Void)?
    private var onEnd: ((Result) -> Void)?
    private var timeout: DispatchWorkItem?

    override init() {
        super.init()
        synth.delegate = self
    }

    func speak(_ text: String, onStart: @escaping () -> Void, onEnd: @escaping (Result) -> Void) {
        stop()
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { onEnd(.failed); return }
        let voices = AVSpeechSynthesisVoice.speechVoices().map {
            QuizNarrationRules.VoiceChoice(identifier: $0.identifier, language: $0.language, quality: $0.quality.rawValue)
        }
        guard let pick = QuizNarrationRules.koreanVoice(voices), let voice = AVSpeechSynthesisVoice(identifier: pick.identifier) else {
            onEnd(.unavailable); return
        }
        generation += 1
        let ticket = generation
        self.onStart = onStart
        self.onEnd = onEnd
        let u = AVSpeechUtterance(string: trimmed)
        u.voice = voice
        u.rate = AVSpeechUtteranceDefaultSpeechRate * 0.85
        u.pitchMultiplier = 0.8
        current = u
        let t = DispatchWorkItem { [weak self] in
            guard let self, ticket == self.generation else { return }
            self.finish(.failed)
        }
        timeout = t
        DispatchQueue.main.asyncAfter(deadline: .now() + 10, execute: t)
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio)
        try? AVAudioSession.sharedInstance().setActive(true)
        synth.speak(u)
    }

    /// 멈춘다 — 알림은 보내지 않는다(부르는 쪽이 이미 상태를 바꿨다)
    func stop() {
        generation += 1
        timeout?.cancel(); timeout = nil
        onStart = nil
        onEnd = nil
        current = nil
        if synth.isSpeaking { synth.stopSpeaking(at: .immediate) }
    }

    private func finish(_ r: Result) {
        let cb = onEnd
        stop()
        cb?(r)
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didStart utterance: AVSpeechUtterance) {
        DispatchQueue.main.async { [weak self] in
            guard let self, utterance === self.current else { return }
            self.timeout?.cancel(); self.timeout = nil
            let cb = self.onStart
            self.onStart = nil
            cb?()
        }
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        DispatchQueue.main.async { [weak self] in
            guard let self, utterance === self.current else { return }
            self.finish(.ended)
        }
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        DispatchQueue.main.async { [weak self] in
            guard let self, utterance === self.current else { return }
            self.finish(.interrupted)
        }
    }
}

/// 결과 낭독 한 판 — 안드로이드 QuizNarrationController. 음원이 실패하면 기기 음성으로 넘어간다
@MainActor
final class QuizNarration: ObservableObject {
    typealias Phase = QuizNarrationRules.Phase
    typealias Outcome = QuizNarrationRules.Outcome

    @Published private(set) var outcome: Outcome = .none
    @Published private(set) var deviceVoice = false
    @Published private(set) var devicePhase: Phase = .idle
    @Published private(set) var remoteActive = false

    private let speech = QuizDeviceSpeech()
    private var generation = 0
    /// 한 판이 끝났을 때(다 읽음·실패·바깥에서 끊김) 한 번 알린다 — 문제 화면의 「소리로 듣기」가 단추 상태를 여기에 맞춘다.
    /// 화면의 onChange 로 outcome 을 지켜보면 같은 값으로 되돌아오는 경우(실패 → 다시 듣기 → 곧바로 실패)를 놓친다. 말없이 멈출 때는 부르지 않는다
    var onOutcome: (@MainActor (Outcome) -> Void)?

    func phase(narrator: Narrator, verseId: Int) -> Phase {
        QuizNarrationRules.phase(deviceVoice: deviceVoice, devicePhase: devicePhase, remoteActive: remoteActive,
                                 narratorCurrent: narrator.current, narratorLoading: narrator.loading, verseId: verseId)
    }

    /// path: 서버가 준 음원 경로(문제 화면 「소리로 듣기」의 audioUrl). 주지 않으면 결과 낭독 경로(TTSPath.quiz)
    func play(verseId: Int, text: String, title: String, path: String? = nil) {
        stop(announce: false)
        generation += 1
        let ticket = generation
        remoteActive = true
        Narrator.shared.play(verses: [(verseId, path ?? TTSPath.quiz(verseId))], title: title) { [weak self] ending in
            guard let self, ticket == self.generation else { return }
            switch ending {
            case .finished: self.finish(.ended)
            case .failed: self.fallback(text)
            case .interrupted: self.stop(announce: true)
            }
        }
    }

    private func fallback(_ text: String) {
        generation += 1
        let ticket = generation
        remoteActive = false
        deviceVoice = true
        devicePhase = .loading
        outcome = .none
        speech.speak(text, onStart: { [weak self] in
            guard let self, ticket == self.generation else { return }
            self.devicePhase = .playing
        }, onEnd: { [weak self] r in
            guard let self, ticket == self.generation else { return }
            switch r {
            case .ended: self.finish(.ended)
            case .failed: self.finish(.failed)
            case .unavailable: self.finish(.unavailable)
            case .interrupted: self.stop(announce: true)
            }
        })
    }

    private func finish(_ o: Outcome) {
        generation += 1
        speech.stop()
        remoteActive = false
        devicePhase = .idle
        outcome = o
        onOutcome?(o)
    }

    /// 멈춘다 — announce 면 「낭독을 멈췄어요.」, 아니면 아무 말 없이(화면을 떠날 때·새로 틀 때)
    func stop(announce: Bool = true) {
        generation += 1
        speech.stop()
        if remoteActive { Narrator.shared.stop() }
        remoteActive = false
        deviceVoice = false
        devicePhase = .idle
        outcome = announce ? .stopped : .none
        if announce { onOutcome?(.stopped) }
    }
}

/// 결과 화면의 「말씀 듣기」와 자동 낭독 스위치 — 스위치는 설정의 「채점 뒤 자동 낭독」(sound.tts)과 같은 값이다.
/// 자동 낭독은 이 화면이 맡는다(정답 900ms·오답 400ms 뒤, 안드로이드 NativeQuizListen). 화면을 떠나면 말없이 멈춘다
struct QuizListenControls: View {
    let verseId: Int
    let title: String
    let text: String
    let correct: Bool
    @AppStorage(SoundPrefs.ttsKey) private var automatic = false
    @StateObject private var narration = QuizNarration()
    @ObservedObject private var narrator = Narrator.shared
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        let phase = narration.phase(narrator: narrator, verseId: verseId)
        VStack(spacing: 4) {
            Button(QuizNarrationRules.buttonLabel(phase: phase, deviceVoice: narration.deviceVoice, outcome: narration.outcome)) {
                if phase == .idle { narration.play(verseId: verseId, text: text, title: title) } else { narration.stop() }
            }
            .buttonStyle(SecondaryButtonStyle())
            .accessibilityIdentifier("listen.verse")
            Button(QuizListen.toggleLabel(on: automatic)) {
                automatic.toggle()
                if !automatic { narration.stop() }
            }
            .font(.callout)
            .foregroundStyle(Bq.accentStrong)
            .frame(minHeight: 44)
            .accessibilityIdentifier("quiz.autoListen")
            if let m = QuizNarrationRules.message(phase: phase, outcome: narration.outcome, deviceVoice: narration.deviceVoice) {
                Text(m).font(.callout).foregroundStyle(Bq.body).multilineTextAlignment(.center)
                    .accessibilityIdentifier("listen.message")
            }
        }
        .frame(maxWidth: .infinity)
        .task(id: verseId) {
            try? await Task.sleep(nanoseconds: UInt64(QuizListen.autoDelayMs(correct: correct)) * 1_000_000)
            guard !Task.isCancelled, automatic, scenePhase == .active,
                  narration.phase(narrator: narrator, verseId: verseId) == .idle, narration.outcome == .none else { return }
            narration.play(verseId: verseId, text: text, title: title)
        }
        .onDisappear { narration.stop(announce: false) }
        .onChange(of: scenePhase) { p in if p == .background { narration.stop() } }
    }
}

// MARK: - 빈칸 퀴즈 「소리로 듣기」(2026-12-26, 시안 「나안 — 누르기 전에 미리 알림」)
// 어려워하는 사람에게 그 절의 낭독을 들려준다 — 같은 날 밤부터 횟수 제한 없이 다시 들을 수 있다(사용자 지시).
// 듣고 맞히면 달란트는 절반(처음 들을 때 한 번 정해지고 다시 들어도 더 줄지 않는다) — 서버 lib/hints.ts · POST /api/quiz/listen.
// 문구는 웹·안드로이드와 한 글자도 다르지 않아야 한다.

enum QuizListenAidRules {
    /// idle 듣기 전 · requesting 서버에 「들음」을 적는 중 · playing 낭독 중 · done 들음(다시 들을 수 있다) · retry 소리가 나기 전에 실패(다시 들을 수 있다)
    enum Phase: Equatable { case idle, requesting, playing, done, retry }

    static let requestFail = "소리를 준비하지 못했어요. 잠시 후 다시 눌러 주세요."
    static let halfNotice = "소리를 듣고 정답을 맞히면 달란트는 절반으로 줄어요."
    static let resultLine = "소리로 듣고 맞혀서 절반만 모였어요"
    /// 서버 409 — 이미 채점된 문제(조용히 넘긴다)
    static let alreadyGraded = "ALREADY_GRADED"
    /// 서버가 reduced 를 빠뜨렸을 때만 쓰는 값 — lib/constants.ts HINT_TALENT_REDUCED
    static let fallbackReduced = 5

    /// 문제를 받았을 때의 상태 — 이어 받은 문제에서 이미 들었으면 처음부터 「다시 듣기」
    static func initial(_ aid: ListenAid) -> Phase { aid.used == true ? .done : .idle }

    static func buttonLabel(_ phase: Phase) -> String {
        switch phase {
        case .idle: return "🔊 소리로 듣기"
        case .requesting, .playing: return "🔊 듣는 중…"
        case .done, .retry: return "🔊 다시 듣기"
        }
    }

    /// 누를 수 있는가 — 듣는 중만 아니면 몇 번이든(들은 뒤에도), 채점 중에는 아니다
    static func enabled(_ phase: Phase, submitting: Bool) -> Bool {
        !submitting && phase != .requesting && phase != .playing
    }

    /// 누르기 전에 미리 알리는 한 줄 — 달란트가 모이는 사람(half)에게만 절반을 말한다
    static func hint(half: Bool, reduced: Int?) -> String {
        half ? "어려우면 들어 보세요 · 듣고 맞히면 달란트는 절반(+\(reduced ?? fallbackReduced))" : "어려우면 말씀을 소리로 들어 보세요"
    }

    /// 단추 아래 한 줄(웹 QuizListenAid 와 같은 순서) — 절반 안내 상자가 보이면 없다. 서버 요청이 실패했으면 그 문구,
    /// 미리 알림은 한 번도 듣지 않았을 때만
    static func line(heard: Bool, half: Bool, reduced: Int?, note: String?) -> String? {
        if showsHalfNotice(heard: heard, half: half) { return nil }
        if let note { return note }
        return heard ? nil : hint(half: half, reduced: reduced)
    }

    /// 호박색 안내 상자 — 한 번이라도 들었고 달란트가 절반이 되는 사람에게만. 다시 듣는 중·다시 듣기 실패에도 남는다
    static func showsHalfNotice(heard: Bool, half: Bool) -> Bool { heard && half }

    /// 낭독 한 판이 끝난 뒤의 단추 상태(done·retry 모두 「다시 듣기」로 누를 수 있다). 끝까지 들었으면 done, 음원도 기기 음성도 실패했으면 retry,
    /// 바깥에서 끊겼으면(다른 낭독·취침 타이머·앱이 뒤로) 소리가 났었는지로 가른다. 바꿀 것이 없으면 nil
    static func after(outcome: QuizNarrationRules.Outcome, sounded: Bool) -> Phase? {
        switch outcome {
        case .none: return nil
        case .ended: return .done
        case .failed, .unavailable: return .retry
        case .stopped: return sounded ? .done : .retry
        }
    }

    /// 틀 음원 경로 — 서버가 준 audioUrl(/api/tts?…&source=quiz-listen)을 쓰고, 기기 저장본이 음성 판이 바뀔 때 함께 바뀌게 v= 를 붙인다
    /// (서버는 v 를 읽지 않는다, Narration.swift ttsURLVersion). 모양이 다르면 결과 낭독 경로로
    static func audioPath(audioUrl: String?, verseId: Int) -> String {
        guard let u = audioUrl, u.hasPrefix("/api/tts?"), !u.contains(" "), !u.contains("#") else { return TTSPath.quiz(verseId) }
        return u.contains("&v=") || u.contains("?v=") ? u : u + "&v=" + ttsURLVersion
    }

    /// 결과 화면의 한 줄 — 듣고 풀었고, 달란트를 받는 사람이고, 정답일 때만
    static func showsResultLine(_ grade: Grade) -> Bool {
        grade.listened == true && grade.isCorrect && grade.talents?.canEarn == true
    }
}

/// 문제 화면이 들고 있는 「소리로 듣기」 상태 — 서버가 준 값과 지금 단추 단계
struct QuizListenAidState: Equatable {
    var aid: ListenAid
    var phase: QuizListenAidRules.Phase
    /// 서버 요청 실패 문구(안내 줄 자리에 보인다)
    var note: String? = nil
    /// 한 번이라도 들었는가(서버가 used 로 준 문제 포함) — 다시 듣는 중·다시 듣기 실패에도 절반 안내는 남고, 「듣기 전」으로 돌아가지 않는다
    var heard: Bool = false

    var half: Bool { aid.half == true }
}

/// 서버가 「들음」을 적고 돌려준 들려줄 절(POST /api/quiz/listen)
struct QuizListenPlay: Equatable {
    let verseId: Int
    let path: String
    /// 음원을 못 받았을 때 기기 음성으로 읽을 본문
    let text: String
}

struct QuizListenReply: Decodable, Equatable {
    let verseId: Int
    var audioUrl: String? = nil
    var text: String? = nil
    var listen: ListenAid? = nil
}

/// 「제출하기」 바로 아래의 「소리로 듣기」 — 서버가 listen 을 준 빈칸 문제에서만 그려진다(QuizModel.listen 이 nil 이면 아무것도 없다).
/// 설정의 소리 스위치와 무관하게 튼다 — 사용자가 직접 누른 것이다(결과 「말씀 듣기」와 같다). 낭독기도 그쪽과 같은 QuizNarration.
struct QuizListenAid: View {
    @ObservedObject var model: QuizModel
    let title: String
    let submitting: Bool
    @StateObject private var narration = QuizNarration()
    @ObservedObject private var narrator = Narrator.shared
    @Environment(\.scenePhase) private var scenePhase
    /// 지금 틀고 있는 절 — 문제 응답에는 절 번호가 없어 듣기 응답에서 받는다
    @State private var verseId: Int?

    var body: some View {
        if let l = model.listen {
            let sound: QuizNarrationRules.Phase = verseId.map { narration.phase(narrator: narrator, verseId: $0) } ?? .idle
            let enabled = QuizListenAidRules.enabled(l.phase, submitting: submitting)
            // 폭 관문 — 단추·안내·상자 모두 받은 폭 안에서 줄을 바꾼다(가로 스택·고정 폭 없음, 글자 「아주 크게」에서도)
            VStack(spacing: 8) {
                Button { tap() } label: {
                    Text(QuizListenAidRules.buttonLabel(l.phase))
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .buttonStyle(SecondaryButtonStyle())
                .opacity(enabled ? 1 : 0.6)
                .disabled(!enabled)
                .accessibilityIdentifier("quiz.listen")
                if let line = QuizListenAidRules.line(heard: l.heard, half: l.half, reduced: l.aid.reduced, note: l.note) {
                    Text(line)
                        .font(.footnote)
                        .foregroundStyle(l.note != nil ? Bq.amberFg : Bq.muted)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity)
                        .accessibilityIdentifier("quiz.listen.hint")
                }
                if QuizListenAidRules.showsHalfNotice(heard: l.heard, half: l.half) {
                    Text(QuizListenAidRules.halfNotice)
                        .font(.callout)
                        .foregroundStyle(Bq.amberFg)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)
                        .background(Bq.amberBg, in: RoundedRectangle(cornerRadius: 12))
                        .accessibilityIdentifier("quiz.listen.half")
                }
            }
            .frame(maxWidth: .infinity)
            // 소리가 실제로 나기 시작했는지 — 끊겼을 때 들음(done)과 시작 못 함(retry)을 가른다
            .onChange(of: sound) { p in if p == .playing { model.markListenSounded() } }
            // 제출하거나 앱이 뒤로 가거나 화면이 사라지면(다음 문제·다른 탭) 멈춘다
            .onChange(of: submitting) { s in if s { halt() } }
            .onChange(of: scenePhase) { p in if p == .background { halt() } }
            .onDisappear { halt() }
        }
    }

    @MainActor private func tap() {
        let m = model
        let label = title
        Task { @MainActor in
            guard let play = await m.requestListen() else { return }
            verseId = play.verseId
            narration.onOutcome = { [weak m] o in m?.listenEnded(o) }
            narration.play(verseId: play.verseId, text: play.text, title: label, path: play.path)
        }
    }

    /// 말없이 멈추고 단추 상태를 맞춘다 — 낭독기는 끝 알림을 보내지 않으므로 모델에 직접 알린다
    @MainActor private func halt() {
        narration.stop(announce: false)
        model.listenInterrupted()
    }
}

// MARK: - 출제 취소 — 홈 .task 가 취소되면 결과를 오류로 보이지 않고 다음 등장 때 다시(R1-03)

enum QuizCancel {
    /// 이 요청을 「취소됨」으로 볼지 — 작업이 취소됐고 문제를 받지 못했으면(연결 오류 모양·429 재시도 중단).
    /// 문제를 받았으면(.ok) 그대로 쓴다 — 받은 문제를 버리지 않는다. 다시 받을 때는 resume 이라 같은 문제가 돌아온다
    static func isCancelled(_ taskCancelled: Bool, _ result: ApiResult) -> Bool {
        guard taskCancelled else { return false }
        if case .ok = result { return false }
        return true
    }
}

/// 취소로 끝난 첫 출제를 다시 걸지 — 그 출제가 도는 동안 화면이 다시 나타나 start() 를 불렀을 때만(화면이 그냥 사라진 것이면 다시 걸지 않는다)
enum QuizRestart {
    static func afterCancel(wanted: Bool) -> Bool { wanted }
}

// MARK: - 문제 카드 빈칸·보기 — 안드로이드 QuizScreen Question(웹 QuizClient): 조사는 보기 안에, 문장에는 구두점만

enum QuizBlankText {
    /// 빈칸 번호의 조사 꼬리(quiz.blanks[no].suffix) — 없으면 ""
    static func suffix(_ quiz: Quiz, _ no: Int) -> String {
        guard let b = quiz.blanks, b.indices.contains(no) else { return "" }
        return b[no].suffix ?? ""
    }
    /// 빈칸 칸의 글자 — 고르면 「고른 답+받침에 맞춘 조사」, 아니면 「빈칸 N」
    static func hole(chosen: String?, no: Int, suffix: String) -> String {
        guard let c = chosen else { return "빈칸 \(no + 1)" }
        return CertJosa.with(c, suffix)
    }
    /// 빈칸 뒤 문장에 남길 구두점 — 본문의 꼬리(조사+구두점)에서 구두점만
    static func punct(_ tail: String) -> String { CertJosa.split(tail).punct }
    /// 보기 단추의 글자 — 보기에 조사를 붙여 보인다(고른 값은 조사 없는 보기 그대로 보낸다)
    static func choice(_ option: String, suffix: String) -> String { CertJosa.with(option, suffix) }
}

/// 문제 위 참조 배지 — 안드로이드 ReferenceBadge(웹 rounded-full bg-sage-100 「📖 구절」, 제목으로 읽힌다)
enum QuizReference {
    static func badge(_ label: String) -> String { "📖 \(label)" }
}

struct QuizReferenceBadge: View {
    let label: String
    var body: some View {
        Text(QuizReference.badge(label))
            .font(.callout.weight(.bold))
            .foregroundStyle(Bq.accentStrong)
            .padding(.horizontal, 14).padding(.vertical, 8)
            .background(Bq.softPanel, in: Capsule())
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("quiz.reference")
    }
}

// MARK: - 오늘의 진행 — 안드로이드 QuizScreen TodayProgress: 점 7개(지금 것은 길게) + 「오늘 N번째 문제」

enum QuizTodayProgress {
    static let dots = 7
    static func label(_ todayCount: Int) -> String { "오늘 \(todayCount)번째 문제" }
    /// 점의 진하기 — 지금 것 1, 지난 것 0.7, 남은 것 0.25
    static func opacity(index i: Int, todayCount: Int) -> Double {
        let upto = min(todayCount, dots)
        if i == upto - 1 { return 1 }
        return i < upto ? 0.7 : 0.25
    }
    static func isCurrent(index i: Int, todayCount: Int) -> Bool { i == min(todayCount, dots) - 1 }
}

struct QuizTodayProgressView: View {
    let todayCount: Int
    var body: some View {
        HStack(spacing: 6) {
            ForEach(0..<QuizTodayProgress.dots, id: \.self) { i in
                Capsule()
                    .fill(Bq.accent.opacity(QuizTodayProgress.opacity(index: i, todayCount: todayCount)))
                    .frame(width: QuizTodayProgress.isCurrent(index: i, todayCount: todayCount) ? 24 : 6, height: 6)
            }
            Spacer(minLength: 0)
            Text(QuizTodayProgress.label(todayCount)).font(.callout.weight(.medium)).foregroundStyle(Bq.muted)
        }
        .padding(.horizontal, 4)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(QuizTodayProgress.label(todayCount))
        .accessibilityIdentifier("quiz.todayProgress")
    }
}

/// 문제를 불러오는 동안의 자리 — 안드로이드 LoadingSkeleton(배지 하나·본문 두 줄·단추 하나의 옅은 막대), 읽기 도구에는 「문제 불러오는 중」
struct QuizLoadingSkeleton: View {
    static let accessibilityText = "문제 불러오는 중"
    /// 오래 걸릴 때 예수님 그림 아래 문장 — 안드로이드 QuizScreen JesusLoading("문제를 준비하고 있어요")
    static let message = "문제를 준비하고 있어요"
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // 오래 걸리면 기도하시는 예수님(12-10 사용자, 0.35초 뒤에 나타난다 — JesusLoading.swift)
            JesusLoadingView(message: Self.message, minHeight: 0)
            Capsule().fill(Bq.softPanel).frame(width: 128, height: 28)
            RoundedRectangle(cornerRadius: 8).fill(Bq.line.opacity(0.7)).frame(height: 24)
            GeometryReader { g in
                RoundedRectangle(cornerRadius: 8).fill(Bq.line.opacity(0.7)).frame(width: g.size.width * 0.75, height: 24)
            }
            .frame(height: 24)
            Capsule().fill(Bq.softPanel).frame(height: 48).padding(.top, 12)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .bqCard()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Self.accessibilityText)
        .accessibilityIdentifier("quiz.loading")
    }
}

// MARK: - 고지 — 안드로이드 Copyright.kt QuizFooter

extension Copyright {
    /// 낭독 음원은 자동 생성 — 퀴즈 바닥과 본문 화면 고지(안드로이드 CopyrightFooter·QuizFooter)
    static let narration = "낭독은 자동 생성된 음성입니다"
}

/// 웹 QuizClient 바닥 — 「역본 · 출판사」, 「낭독은 자동 생성된 음성입니다」, 이용약관 · 개인정보처리방침(안드로이드 QuizFooter).
/// 약정 지정 문구 전문은 읽기 이름으로 둔다(CopyrightFooter 와 같다). 약관은 앱 안 문서(native-legal.json, HelpLegalView)로 연다 — 웹으로 보내지 않는다.
struct QuizFooter: View {
    /// 이용약관(terms)·개인정보처리방침(privacy) — CommonRoute.legalDocuments 의 이름
    static let links: [(label: String, document: String)] = [("이용약관", "terms"), ("개인정보처리방침", "privacy")]
    @State private var legal: LegalDoc?

    struct LegalDoc: Identifiable { let document: String; var id: String { document } }

    private func legalButton(_ link: (label: String, document: String)) -> some View {
        Button(link.label) { legal = LegalDoc(document: link.document) }
            .foregroundStyle(Bq.muted)
            .frame(minHeight: 44)
            .accessibilityIdentifier("quiz.legal.\(link.document)")
    }

    var body: some View {
        VStack(spacing: 4) {
            Text(Copyright.short).accessibilityLabel(Copyright.notice)
            Text(Copyright.narration).accessibilityIdentifier("quiz.narrationNotice")
            HStack(spacing: 6) {
                legalButton(Self.links[0])
                Text("·")
                legalButton(Self.links[1])
            }
        }
        .font(.footnote)
        .foregroundStyle(Bq.muted)
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(.top, 8)
        .sheet(item: $legal) { doc in
            NavigationStack {
                HelpLegalView(document: doc.document)
                    .toolbar { ToolbarItem(placement: .cancellationAction) { Button("닫기") { legal = nil } } }
            }
        }
    }
}

// MARK: - 암송 임시 저장 — 안드로이드 ReciteDrafts.kt · 웹 lib/recitation-draft.ts

/// 키는 「사람|구절」(로그인이면 u:<userCode>, 아니면 guest), 본문 판(verseRevision)이 같을 때만 저절로 채우고
/// 다르거나 모르면 묻는다. 7일이 지나면 버리고, 최신 20개·4,000자까지만 둔다. 이 기기에만 있다.
final class ReciteDrafts {
    struct Stored: Codable, Equatable {
        let text: String
        /// 저장 시각(밀리초)
        let at: Int64
        var rev: String? = nil
    }

    enum Load: Equatable {
        case none
        case found(text: String, at: Int64)
        case stale(text: String, at: Int64, changed: Bool)
    }

    struct Verse: Equatable {
        let bookId: Int
        let chapter: Int
        let verse: Int
        var verseEnd: Int? = nil
        var revision: String? = nil
    }

    static let maxDrafts = 20
    static let maxChars = 4000
    static let ttlMs: Int64 = 7 * 24 * 60 * 60 * 1000
    static let futureSkewMs: Int64 = 5 * 60 * 1000
    static let defaultsKey = "recite.drafts"

    static let shared = ReciteDrafts()

    private let read: () -> String?
    private let write: (String) -> Void
    private let now: () -> Int64

    init(defaults: UserDefaults = .standard, key: String = ReciteDrafts.defaultsKey,
         now: @escaping () -> Int64 = { Int64(Date().timeIntervalSince1970 * 1000) }) {
        read = { defaults.string(forKey: key) }
        write = { defaults.set($0, forKey: key) }
        self.now = now
    }

    /// 안드로이드 String.length 와 같게 UTF-16 단위로 센다
    static func length(_ text: String) -> Int { text.utf16.count }

    func save(user: String?, verse v: Verse, text: String) {
        if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { discard(user: user, verse: v); return }
        if Self.length(text) > Self.maxChars { return }
        var next = prune(readAll())
        next[key(user, v)] = Stored(text: text, at: now(), rev: v.revision)
        writeAll(prune(next))
    }

    func load(user: String?, verse v: Verse) -> Load {
        let all = readAll()
        let pruned = prune(all)
        if pruned.count != all.count { writeAll(pruned) }
        guard let d = pruned[key(user, v)] else { return .none }
        if let rev = v.revision, let saved = d.rev, saved == rev { return .found(text: d.text, at: d.at) }
        return .stale(text: d.text, at: d.at, changed: v.revision != nil && d.rev != nil)
    }

    func discard(user: String?, verse v: Verse) {
        var all = readAll()
        if all.removeValue(forKey: key(user, v)) != nil { writeAll(all) }
    }

    /// 저장 시각을 「3분 전」 같은 말로 — 이 저장소의 시계로 잰다
    func age(_ at: Int64) -> String { Self.describeAge(at: at, now: now()) }

    /// 저장된 개수(시험용)
    var count: Int { readAll().count }

    private func key(_ user: String?, _ v: Verse) -> String {
        let end = (v.verseEnd != nil && v.verseEnd != v.verse) ? "-\(v.verseEnd!)" : ""
        return (user.map { "u:\($0)" } ?? "guest") + "|\(v.bookId):\(v.chapter):\(v.verse)\(end)"
    }

    private func prune(_ all: [String: Stored]) -> [String: Stored] {
        let t = now()
        let kept = all.filter { t - $0.value.at < Self.ttlMs }
            .sorted { $0.value.at > $1.value.at }
            .prefix(Self.maxDrafts)
        return Dictionary(uniqueKeysWithValues: kept.map { ($0.key, $0.value) })
    }

    private func readAll() -> [String: Stored] {
        guard let raw = read(), let data = raw.data(using: .utf8),
              let all = try? JSONDecoder().decode([String: Stored].self, from: data) else { return [:] }
        let t = now()
        return all.filter { Self.length($0.value.text) <= Self.maxChars && $0.value.at > 0 && $0.value.at <= t + Self.futureSkewMs }
    }

    private func writeAll(_ all: [String: Stored]) {
        guard let data = try? JSONEncoder().encode(all), let s = String(data: data, encoding: .utf8) else { return }
        write(s)
    }

    /// lib/recitation-draft.ts describeAge
    static func describeAge(at: Int64, now: Int64) -> String {
        let min = max(0, now - at) / 60000
        if min < 1 { return "방금 전" }
        if min < 60 { return "\(min)분 전" }
        if min < 60 * 24 { return "\(min / 60)시간 전" }
        return "\(min / 60 / 24)일 전"
    }
}

/// 쓰다 만 암송 — 본문 판이 같으면 채우고(restored), 다르거나 모르면 묻는다(offer)
/// 암송 초안의 주인 — /api/auth/me 가 답했으면 안다(손님이면 user nil), 답하지 못했으면 모른다(R1-05)
enum ReciteDraftOwner {
    struct Who: Equatable { let known: Bool; let user: String? }

    static func resolve(_ r: ApiResult) -> Who {
        guard case .ok(_, let data) = r, let me = ApiClient.decode(MeResponse.self, data) else { return Who(known: false, user: nil) }
        return Who(known: true, user: me.user?.userCode)
    }

    /// 새로 쓰기 시작하면 닫을 안내인가 — 제안(offer)만. 불러온 안내(restored)는 「지우고 새로 쓰기」가 남아야 한다
    static func closesOffer(_ d: DraftNotice?) -> Bool {
        if case .offer? = d { return true }
        return false
    }
}

enum DraftNotice: Equatable {
    case restored(age: String)
    case offer(text: String, age: String, stale: Bool)

    var message: String {
        switch self {
        case .restored(let age): return "\(age)에 쓰다 만 내용을 불러왔어요. 이 기기에만 저장돼요."
        case .offer(_, let age, let stale):
            return stale ? "\(age)에 쓰던 내용이 있는데, 그 사이 말씀 본문이 바뀌었어요." : "\(age)에 쓰던 내용이 있어요."
        }
    }

    static let discardLabel = "지우고 새로 쓰기"
}

extension Quiz {
    var draftVerse: ReciteDrafts.Verse {
        ReciteDrafts.Verse(bookId: reference.bookId, chapter: reference.chapter, verse: reference.verse,
                           verseEnd: reference.verseEnd, revision: verseRevision)
    }
}

// MARK: - 암송 결과 「우리 조에 들어봐 달라고 하기」 — 안드로이드 ResultCards.kt AskToListenCard · ResultCardModels.kt AskController

struct RecitationAccess: Equatable {
    var group = false
    var premium = false
    var asked = false
}

struct AskNotified: Decodable, Equatable {
    var sent = 0
    var noPush = 0
    var total = 0

    init(sent: Int = 0, noPush: Int = 0, total: Int = 0) { self.sent = sent; self.noPush = noPush; self.total = total }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        sent = try c.decodeIfPresent(Int.self, forKey: .sent) ?? 0
        noPush = try c.decodeIfPresent(Int.self, forKey: .noPush) ?? 0
        total = try c.decodeIfPresent(Int.self, forKey: .total) ?? 0
    }

    private enum CodingKeys: String, CodingKey { case sent, noPush, total }
}

private struct AskReply: Decodable { var notified: AskNotified? }

struct AskState: Equatable {
    var access: RecitationAccess?
    var accessFailed = false
    var sending = false
    var checking = false
    var asked = false
    var notified: AskNotified?
    var notice: String?
}

enum AskRules {
    static let checkingLine = "암송 부탁 상태를 확인하고 있어요…"
    static let accessFailedLine = "암송 부탁 상태를 확인하지 못했어요."
    static let recheck = "다시 확인"
    static let feedbackLink = "모임에서 받은 피드백 확인하기"
    static let joinFirst = "먼저 모임에 참여해 주세요 · 모임 만들기·참여하기"
    static let premiumOnly = "부탁하기는 구독 회원 기능이에요 · 다른 조원 암송 들어주기는 무료예요"
    static let receiptUnknown = "부탁 접수 상태를 확인하지 못했어요. 다시 확인해 주세요."
    static let notReceived = "부탁이 접수되지 않았어요. 다시 시도해 주세요."
    static let askFailed = "부탁하지 못했어요"

    static func path(attemptId: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-_.*")
        return "/api/recitation?attemptId=" + (attemptId.addingPercentEncoding(withAllowedCharacters: allowed) ?? attemptId)
    }

    /// 응답이 셋(group·premium·asked)을 모두 참/거짓으로 주지 않으면 nil — 불완전한 응답으로는 쓰기가 저장되지 않았다고 단정할 수 없다
    static func access(from data: Data) -> RecitationAccess? {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        func bool(_ key: String) -> Bool? {
            guard let n = obj[key] as? NSNumber, CFGetTypeID(n) == CFBooleanGetTypeID() else { return nil }
            return n.boolValue
        }
        guard let g = bool("group"), let p = bool("premium"), let a = bool("asked") else { return nil }
        return RecitationAccess(group: g, premium: p, asked: a)
    }

    static func askButtonLabel(_ s: AskState) -> String {
        s.checking ? "부탁 상태 확인 중…" : s.sending ? "부탁하는 중…" : "우리 조에 들어봐 달라고 하기"
    }

    static func askedLine(_ n: AskNotified?) -> String {
        guard let n, n.total > 0 else { return "우리 조에 부탁했어요." }
        return "우리 조에 부탁했어요. 조원 \(n.total)명 중 \(n.sent)명에게 알렸어요" + (n.noPush > 0 ? " · \(n.noPush)명은 알림을 켜지 않았어요" : "") + "."
    }

    static func canAsk(_ s: AskState) -> Bool {
        !(s.sending || s.checking || s.accessFailed || s.asked || s.access?.asked == true) && s.access?.group == true && s.access?.premium == true
    }

    /// 부탁 POST 의 결과가 모호한가(네트워크·409·5xx) — 다시 보내지 않고 접수 여부를 읽어 확인한다
    static func ambiguous(_ r: ApiResult) -> Bool {
        switch r {
        case .ok: return false
        case .network: return true
        case .http(let status, _): return status == 409 || status >= 500 || (200..<300).contains(status)
        }
    }

    /// 다시 읽은 접수 상태로 안내 — 모름이면 확인 요청, 접수됐으면 없음, 아니면 다시 시도
    static func noticeAfterRecheck(_ access: RecitationAccess?) -> String? {
        guard let access else { return receiptUnknown }
        return access.asked ? nil : notReceived
    }
}

@MainActor
final class AskToListenModel: ObservableObject {
    @Published private(set) var state = AskState()
    private let api: ApiClient
    private let attemptId: String

    init(attemptId: String, api: ApiClient = .shared) {
        self.attemptId = attemptId
        self.api = api
    }

    private func readAccess(loggedOutIsEmpty: Bool = true) async -> RecitationAccess? {
        let r = await api.get(AskRules.path(attemptId: attemptId))
        switch r {
        case .http(401, _) where loggedOutIsEmpty: return RecitationAccess()
        case .ok(_, let data): return AskRules.access(from: data)
        default: return nil
        }
    }

    func load() async {
        guard !state.sending, !state.checking else { return }
        state.checking = true
        state.accessFailed = false
        let access = await readAccess()
        state.access = access
        state.accessFailed = access == nil
        state.checking = false
        state.asked = state.asked || access?.asked == true
        if access != nil { state.notice = nil }
    }

    func ask() async {
        guard AskRules.canAsk(state) else { return }
        state.sending = true
        state.notice = nil
        let r = await api.postJSON("/api/recitation", ["attemptId": attemptId])
        if case .ok(_, let data) = r {
            state.sending = false
            state.asked = true
            state.notified = ApiClient.decode(AskReply.self, data)?.notified
            return
        }
        if AskRules.ambiguous(r) {
            // 모호한 쓰기는 다시 보내지 않는다 — 접수 여부를 읽는 동안 단추는 바쁜 채로 둔다
            let access = await readAccess(loggedOutIsEmpty: false)
            state.sending = false
            if let access { state.access = access }
            state.accessFailed = access == nil
            state.asked = state.asked || access?.asked == true
            state.notice = AskRules.noticeAfterRecheck(access)
            return
        }
        state.sending = false
        if case .http(_, let err) = r, let m = err?.error, !m.isEmpty { state.notice = m } else { state.notice = AskRules.askFailed }
    }
}

/// 암송 결과 아래 — 부탁은 구독 회원·조원만, 들어주기는 누구나(모임 화면). 웹 QuizClient AskToListen 과 같다.
struct AskToListenCard: View {
    @StateObject private var model: AskToListenModel
    let open: (String) -> Void

    init(attemptId: String, open: @escaping (String) -> Void) {
        _model = StateObject(wrappedValue: AskToListenModel(attemptId: attemptId))
        self.open = open
    }

    var body: some View {
        let s = model.state
        VStack(alignment: .leading, spacing: 6) {
            if s.accessFailed {
                HStack {
                    Text(s.notice ?? AskRules.accessFailedLine).frame(maxWidth: .infinity, alignment: .leading)
                    Button(AskRules.recheck) { Task { await model.load() } }
                        .disabled(s.checking || s.sending)
                }
            } else if let a = s.access {
                if s.asked || a.asked {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(AskRules.askedLine(s.notified))
                        Button { open("/group?tab=listen") } label: {
                            HStack(spacing: 12) {
                                Text(AskRules.feedbackLink).foregroundStyle(Bq.accentStrong).multilineTextAlignment(.leading)
                                Spacer(minLength: 0)
                                GoPill()
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(GoRowButtonStyle())
                        .accessibilityIdentifier("quiz.ask.feedback")
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Bq.softPanel, in: RoundedRectangle(cornerRadius: 16))
                } else {
                    Button(AskRules.askButtonLabel(s)) { Task { await model.ask() } }
                        .buttonStyle(SecondaryButtonStyle())
                        .disabled(!AskRules.canAsk(s))
                        .accessibilityIdentifier("quiz.ask")
                    if !a.group {
                        Button { open("/group") } label: {
                            HStack(spacing: 12) {
                                Text(AskRules.joinFirst).foregroundStyle(Bq.accentStrong).multilineTextAlignment(.leading)
                                Spacer(minLength: 0)
                                GoPill()
                            }
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(GoRowButtonStyle())
                    }
                    if a.group && !a.premium {
                        // 무료 회원 — 무료로 할 수 있는 일(다른 조원 암송 들어주기)로 보낸다
                        Button(AskRules.premiumOnly) { open("/group?tab=listen") }.foregroundStyle(Bq.accentStrong)
                        SubscribeCta(from: "recitation")
                    }
                    if let n = s.notice { Text(n).foregroundStyle(Bq.amberFg) }
                }
            } else {
                Text(AskRules.checkingLine).foregroundStyle(Bq.muted)
            }
        }
        .font(.callout)
        .task { await model.load() }
    }
}

extension GroupText {
    /// 모임 숲의 이번 주 목표 단추(안드로이드 Group.kt ForestSection)
    static let goalQuizLabel = "목표 장에서 풀어 물주기"
}

// MARK: - 암송 힌트 409 — 안드로이드 QuizViewModel.hint · 서버 app/api/quiz/hint

enum ReciteHintRules {
    static let limitCode = "HINT_LIMIT"
    static let retryCode = "RETRY"

    /// 409 의 갈래 — 한도면 닫고 한도 문장, RETRY 면 열어 둔 채 「다시 한 번」, 그 밖(ALREADY_GRADED)은 닫고 「이미 채점한 문제예요.」
    static func conflict(error: String?, limit: Int) -> (closed: Bool, note: String) {
        switch error {
        case limitCode?: return (true, "힌트는 여기까지예요(\(limit)회). 남은 부분은 기억을 더듬어 써 보세요.")
        case retryCode?: return (false, "다시 한 번 눌러 주세요.")
        default: return (true, "이미 채점한 문제예요.")
        }
    }

    /// 힌트 단추 — 안드로이드 ReciteInput 과 같은 문장
    static func buttonLabel(busy: Bool, count: Int, limit: Int) -> String {
        busy ? "힌트 받는 중…" : "다음 어절 힌트 · 한도는 어절 절반 (\(count)/\(limit > 0 ? String(limit) : "?"))"
    }
}

// MARK: - 한도 화면 — 안드로이드 QuizScreen Limit · QUIZ_LIMIT_SUBSCRIBE

enum QuizLimitCopy {
    /// lib/constants.ts PAID_DAILY_QUIZ_LIMIT
    static let paidDailyLimit = 50
    /// 무료 한도에 닿은 사람에게만, 앱 안 결제가 켜졌을 때만(SubscribeCta 가 스스로 숨는다)
    static let subscribeLine = "구독하면 하루 \(paidDailyLimit)구절까지 풀 수 있어요."
    static let gardenAction = "그동안 심은 말씀 정원 둘러보기"
    /// 안드로이드 Limit 의 글자 링크 — 첫 화면(/)으로
    static let detailsLink = "오늘 남은 횟수 자세히 보기"
    static let detailsPath = "/"

    /// 플랜이 없으면 무료(안드로이드 HomeViewModel free = user?.plan.isNullOrEmpty(), 손님도 무료)
    static func isFree(plan: String?) -> Bool { (plan ?? "").isEmpty }

    static func showsSubscribe(free: Bool?, available: Bool) -> Bool { free == true && available }
}

// MARK: - 답 비교 줄 — 안드로이드 QuizScreen answerLine · Josa.kt(iOS 는 CertJosa 가 같은 규칙)

enum QuizAnswerLine {
    /// 「빈칸 1: 고른 답 → 정답」. 맞힌 빈칸은 「✓ 고른 답」. 고른 답·정답에 빈칸 뒤 조사를 받침에 맞춰 붙인다
    static func line(_ i: Int, _ b: GradedBlank) -> String {
        let suffix = b.suffix ?? ""
        let mine = b.userAnswer ?? ""
        let chosen = mine.isEmpty ? "(고르지 않음)" : CertJosa.with(mine, suffix)
        return "빈칸 \(i + 1): " + (b.correct ? "✓ \(chosen)" : "\(chosen) → \(CertJosa.with(b.stem, suffix))")
    }

    /// 답 비교는 만점이 아닐 때만(웹과 같다)
    static func shows(_ g: Grade) -> Bool { !g.isCorrect || g.score < 100 }
}

// MARK: - 채점 표시 — 안드로이드 QuizScreen GradeMark(웹 GradeMark)

/// 빨간 동그라미(정답)·X(오답)를 0.45초 동안 긋는다. 동작 줄이기를 켜면 다 그은 채로 둔다
/// (안드로이드는 시스템 「애니메이션 삭제」면 Compose 가 바로 끝 값으로 그린다 — 같은 결과).
/// 크기 80, −6° 기울기, 96 칸 기준 좌표(원: 중심 48·지름 68·시작 −80°, X: 26→70 두 획), 획 굵기 7·둥근 끝.
enum GradeMarkRule {
    static let duration: Double = 0.45
    static let red: UInt32 = 0xE0432F
    static let size: CGFloat = 80
    static let tilt: Double = -6
    static let startAngle: Double = -80

    /// 처음 그릴 진행도 — 동작 줄이기면 다 그은 채(1), 아니면 0 에서 긋는다
    static func initialProgress(reduceMotion: Bool) -> CGFloat { reduceMotion ? 1 : 0 }

    /// X 의 두 획 진행도 — 첫 획은 진행 0~0.71 동안, 둘째 획은 0.4~1 동안(안드로이드 a = p×1.4, b = (p−0.4)/0.6)
    static func strokes(_ p: CGFloat) -> (first: CGFloat, second: CGFloat) {
        (min(p * 1.4, 1), min(max((p - 0.4) / 0.6, 0), 1))
    }
}

/// 진행도(0…1)만큼 그은 동그라미 또는 X
struct GradeMarkShape: Shape {
    var correct: Bool
    var progress: CGFloat

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func path(in rect: CGRect) -> Path {
        var path = Path()
        guard progress > 0 else { return path }
        let u = rect.width / 96
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: rect.minX + x * u, y: rect.minY + y * u) }
        if correct {
            // 화면 좌표(아래로 +y)에서 clockwise: false 가 눈에 보이는 시계 방향이다(안드로이드 drawArc 의 양의 sweep 과 같은 방향)
            path.addArc(center: pt(48, 48), radius: 34 * u,
                        startAngle: .degrees(GradeMarkRule.startAngle),
                        endAngle: .degrees(GradeMarkRule.startAngle + 360 * Double(min(progress, 1))),
                        clockwise: false)
        } else {
            let s = GradeMarkRule.strokes(progress)
            path.move(to: pt(26, 26))
            path.addLine(to: pt(26 + 44 * s.first, 26 + 44 * s.first))
            if s.second > 0 {
                path.move(to: pt(70, 26))
                path.addLine(to: pt(70 - 44 * s.second, 26 + 44 * s.second))
            }
        }
        return path
    }
}

/// 결과 판정 위의 채점 표시 — 장식이라 읽기 도구에는 숨긴다(판정 글자가 같은 말을 한다)
struct GradeMarkView: View {
    let correct: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var progress: CGFloat = 0

    var body: some View {
        GradeMarkShape(correct: correct, progress: progress)
            .stroke(Bq.rgb(GradeMarkRule.red), style: StrokeStyle(lineWidth: 7 * GradeMarkRule.size / 96, lineCap: .round, lineJoin: .round))
            .frame(width: GradeMarkRule.size, height: GradeMarkRule.size)
            .rotationEffect(.degrees(GradeMarkRule.tilt))
            .accessibilityHidden(true)
            .accessibilityIdentifier("quiz.gradeMark")
            .onAppear {
                progress = GradeMarkRule.initialProgress(reduceMotion: reduceMotion)
                guard progress < 1 else { return }
                withAnimation(.easeInOut(duration: GradeMarkRule.duration)) { progress = 1 }
            }
    }
}
