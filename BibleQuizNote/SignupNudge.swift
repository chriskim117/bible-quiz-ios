import SwiftUI

/// 가입 다시 권하기(2026-12-23 사용자 결정, 1.2.3) — 안드로이드 SignupNudge.kt 와 같은 규칙.
/// 손님이 한 번이라도 맞혔고, (같은 날 세 문제 이상 풀었거나 처음 맞힌 다음 날 이후)이면 홈 위쪽에 한 장.
/// 「오늘은 그만」은 그날만 숨긴다 — 하루 한 번까지. 저장은 UserDefaults signupNudge.*(서버에 보내지 않는다).
@MainActor
final class SignupNudge: ObservableObject {
    static let shared = SignupNudge()
    static let title = "맞힌 기록을 지키려면 가입하세요"
    static let body = "지금 기록은 이 기기에만 있어요. 가입하면 계정에 옮겨져 휴대폰을 바꿔도 이어서 풀 수 있어요."
    static let cta = "가입하고 기록 지키기"
    static let later = "오늘은 그만"

    @Published private(set) var version = 0
    private let defaults: UserDefaults
    init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    nonisolated static func shouldShow(loggedIn: Bool, correct: Bool, gradedToday: Int, firstCorrectDay: String?, dismissedDay: String?, today: String) -> Bool {
        if loggedIn || !correct || dismissedDay == today { return false }
        let nextDay = firstCorrectDay.map { $0 < today } ?? false
        return gradedToday >= 3 || nextDay
    }

    nonisolated static func kstToday(_ now: Date = Date()) -> String {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian); f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "Asia/Seoul"); f.dateFormat = "yyyy-MM-dd"
        return f.string(from: now)
    }

    func record(isCorrect: Bool) {
        let t = Self.kstToday()
        let count = defaults.string(forKey: "signupNudge.day") == t ? defaults.integer(forKey: "signupNudge.count") + 1 : 1
        defaults.set(t, forKey: "signupNudge.day")
        defaults.set(count, forKey: "signupNudge.count")
        if isCorrect, defaults.string(forKey: "signupNudge.firstCorrect") == nil { defaults.set(t, forKey: "signupNudge.firstCorrect") }
        version += 1
    }

    func visible(loggedIn: Bool, correct: Bool) -> Bool {
        let t = Self.kstToday()
        let graded = defaults.string(forKey: "signupNudge.day") == t ? defaults.integer(forKey: "signupNudge.count") : 0
        return Self.shouldShow(loggedIn: loggedIn, correct: correct, gradedToday: graded,
                               firstCorrectDay: defaults.string(forKey: "signupNudge.firstCorrect"),
                               dismissedDay: defaults.string(forKey: "signupNudge.dismissed"), today: t)
    }

    func dismissToday() {
        defaults.set(Self.kstToday(), forKey: "signupNudge.dismissed")
        version += 1
    }
}

struct SignupNudgeCard: View {
    @ObservedObject var nudge: SignupNudge = .shared
    @ObservedObject var firstRun: FirstRun = .shared
    let loggedIn: Bool
    let signup: () -> Void

    var body: some View {
        let _ = nudge.version
        if nudge.visible(loggedIn: loggedIn, correct: firstRun.correct) {
            VStack(alignment: .leading, spacing: 6) {
                Text("🌱 \(SignupNudge.title)").font(.body.weight(.bold)).foregroundColor(Bq.accentStrong)
                Text(SignupNudge.body).font(.body).foregroundColor(Bq.body)
                HStack(spacing: 8) {
                    Button(SignupNudge.later) { nudge.dismissToday() }.buttonStyle(SecondaryButtonStyle())
                    Button(SignupNudge.cta, action: signup).buttonStyle(PrimaryButtonStyle())
                }
                .padding(.top, 6)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Bq.softPanel, in: RoundedRectangle(cornerRadius: 20))
            .accessibilityIdentifier("home.signupNudge")
        }
    }
}

/// 알림 사전 안내(2026-12-23, 1.2.3) — 안드로이드 PushPrime.kt 와 같은 문구. 「좋아요」일 때만 시스템 창을 연다.
enum PushPrime {
    /// 약속하는 시각(2026-12-26, 안드로이드 PushPrime.promise 와 같은 규칙) — 화면이 말한 그 시각을 저장한다.
    /// 조용한 시간(21시~9시)에는 보내지 않으므로 그때는 실제로 갈 시각을 말한다. 서버 계약: PUT /api/notify/daily-quiz promise
    struct Promise: Equatable {
        let hour: Int
        let minute: Int
        let tomorrow: Bool
        let title: String
        var body: [String: Any] { ["enabled": true, "hour": hour, "minute": minute, "promise": tomorrow ? "tomorrow" : "today"] }
    }

    /// 순수 판정(시험용) — 한국 시각 hour:minute 에 물을 때. 발송이 15분 칸이라 내림한다
    static func promise(hour: Int, minute: Int) -> Promise {
        if hour < 9 { return Promise(hour: 9, minute: 0, tomorrow: false, title: "오늘 아침 9시에 다음 말씀 문제를 보내 드릴까요?") }
        if hour >= 21 { return Promise(hour: 20, minute: 0, tomorrow: true, title: "내일 저녁 8시에 다음 말씀 문제를 보내 드릴까요?") }
        return Promise(hour: hour, minute: minute / 15 * 15, tomorrow: true, title: "내일 이 시간에 다음 말씀 문제를 보내 드릴까요?")
    }

    static func promiseNow(_ now: Date = Date()) -> Promise {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Asia/Seoul") ?? .current
        let c = cal.dateComponents([.hour, .minute], from: now)
        return promise(hour: c.hour ?? 9, minute: c.minute ?? 0)
    }
    static let body = "하루 한 번, 오늘처럼 짧은 문제 하나를 알림으로 보내 드려요. 시간은 설정에서 언제든 바꾸거나 끌 수 있어요."
    static let yes = "좋아요"
    static let later = "다음에"
    /// 카드를 보일 때인가 — 자동으로 물을 차례이고, 아직 시스템 창을 본 적이 없을 때(이미 허용된 기기는 창 없이 등록만 한다)
    static func shouldShow(asked: Bool, enabled: Bool, notAsked: Bool) -> Bool { PushFirstRun.shouldAsk(asked: asked, enabled: enabled) && notAsked }
}

/// 알림 사전 안내를 띄우는 자리는 앱 뿌리(RootView) 하나다(12-23 사용자 결정 「어느 탭에서든 바로 묻기」).
/// 홈이 「물을 차례」를 판정해 `show` 를 켜고, 어느 탭을 보고 있든 RootView 가 창을 띄운다 — 홈에 붙어 있으면 다른 탭에서는 뜨지 않는다.
@MainActor
final class PushPrimeGate: ObservableObject {
    static let shared = PushPrimeGate()
    @Published var show = false
    /// 창이 말한 약속 — 「좋아요」가 이 시각을 저장한다
    private(set) var promise = PushPrime.promiseNow()

    func open() {
        promise = PushPrime.promiseNow()
        show = true
    }
}
