import Foundation

/// 첫 실행 순서(2026-12-21 사용자 결정, 안드로이드 FirstRun.kt 와 같은 규칙) — 「문제 먼저 → 맞히면 가입·한 달 무료」.
///
/// 예전 첫 실행은 알림 권한 → 오픈 이벤트 전체 화면 → 8단계 환영 안내 → 첫 문제 순으로 창이 세 겹이었다(12-21 운영 DB: 새 기기 13대 중 답 3·로그인 시작 1).
/// 이제 이 기기가 **처음 답하기 전**에는 아무 창도 띄우지 않는다:
///  - 환영 안내: 자동으로 띄우지 않는다(2026-12-26) — 첫 답 때 본 것으로 적고, 설정 「앱 사용법 다시 보기」로만 뜬다.
///  - 오픈 이벤트 전체 화면·홈 팝업(손님): **처음 맞힌 뒤**(12-26 에 세 번째 답 뒤로 미뤘다가 12-27 사용자 결정으로 되돌림 — popupAfter). 회원은 예전처럼 바로.
///  - 알림 권한: 처음 맞힌 뒤, 다른 창(이벤트·환영 안내·팝업)이 모두 닫혔을 때 한 번(PushFirstRun 이 한 번만 묻는다).
///
/// 저장은 UserDefaults `firstRun.answered`·`firstRun.correct`. 이 판을 처음 받는 기존 사용자(환영 안내를 이미 봤거나 알림을 이미 물은 기기)는
/// 첫 실행을 지난 것으로 본다 — 업데이트했다고 이벤트 화면·알림 질문이 사라지거나 미뤄지지 않게.
@MainActor
final class FirstRun: ObservableObject {
    static let shared = FirstRun()
    static let answeredKey = "firstRun.answered"
    static let correctKey = "firstRun.correct"
    static let gradedKey = "firstRun.graded"
    /// 이벤트·홈 팝업은 이만큼 답한 뒤에
    nonisolated static let popupAfter = 1

    @Published private(set) var answered: Bool
    @Published private(set) var correct: Bool
    /// 채점받은 횟수 — popupAfter 까지만 센다
    @Published private(set) var graded: Int
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let legacy = defaults.bool(forKey: Onboarding.introKey) || defaults.bool(forKey: "push.autoAsked")
        let a = Self.initial(stored: Self.stored(defaults, Self.answeredKey), legacyUser: legacy)
        let c = Self.initial(stored: Self.stored(defaults, Self.correctKey), legacyUser: legacy)
        let g = Self.initialGraded(stored: defaults.object(forKey: Self.gradedKey) == nil ? nil : defaults.integer(forKey: Self.gradedKey), correct: c)
        answered = a; correct = c; graded = g
        defaults.set(g, forKey: Self.gradedKey)
        defaults.set(a, forKey: Self.answeredKey); defaults.set(c, forKey: Self.correctKey)
    }

    /// 저장값 읽기 — 없으면 nil. 실행 인자(-firstRun.answered YES, UI 시험)는 글자로 들어오므로 `as? Bool` 이 아니라 bool(forKey:) 로 읽는다
    nonisolated static func stored(_ defaults: UserDefaults, _ key: String) -> Bool? {
        defaults.object(forKey: key) == nil ? nil : defaults.bool(forKey: key)
    }

    /// 순수 판정(시험용) — 저장값이 없을 때 기존 사용자면 지난 것으로
    nonisolated static func initial(stored: Bool?, legacyUser: Bool) -> Bool { stored ?? legacyUser }
    /// 순수 판정(시험용) — 손님의 이벤트 전체 화면·팝업은 맞힌 적이 있고 popupAfter 번 답한 뒤에만(지금은 처음 맞힌 뒤). 회원은 그대로
    nonisolated static func popupAllowed(loggedIn: Bool, correct: Bool, graded: Int) -> Bool { loggedIn || (correct && graded >= popupAfter) }
    /// 순수 판정(시험용) — 횟수가 없는 저장(이 판 전부터 쓰던 기기)은 이미 맞혔으면 다 센 것으로
    nonisolated static func initialGraded(stored: Int?, correct: Bool) -> Int { stored ?? (correct ? popupAfter : 0) }
    /// 순수 판정(시험용) — 알림 권한을 지금 물어도 되는가
    nonisolated static func pushAskReady(correct: Bool, introSeen: Bool, overlayOpen: Bool) -> Bool { correct && introSeen && !overlayOpen }
    /// 순수 판정(시험용) — 퀴즈의 「빈칸 퀴즈·암송 모드」 전환과 출제 범위를 보이는가(2026-12-24 「홈 첫 화면 덜어내기」).
    /// 아직 한 번도 채점받지 않은 손님에게만 숨긴다. 회원·첫 채점 뒤에는 늘 보이고,
    /// 깊은 링크(절을 집어 들어온 진입 hasEntry, 암송 모드로 연 화면 recite)에서도 숨기지 않는다.
    nonisolated static func quizControlsVisible(loggedIn: Bool, answered: Bool, hasEntry: Bool, recite: Bool) -> Bool {
        loggedIn || answered || hasEntry || recite
    }

    /// 채점 결과를 받을 때마다 부른다 — 한 번 참이 되면 그대로
    func record(isCorrect: Bool) {
        if graded < Self.popupAfter { graded += 1; defaults.set(graded, forKey: Self.gradedKey) }
        if answered && (correct || !isCorrect) { return }
        answered = true
        if isCorrect { correct = true }
        defaults.set(true, forKey: Self.answeredKey); defaults.set(correct, forKey: Self.correctKey)
    }
}
