import StoreKit
import UIKit

/// 앱 안 평점 요청(App Store, 2026-12-15 사용자 지시) — 안드로이드 nativeui/ReviewPrompt.kt 와 같은 규칙.
/// 퀴즈를 맞힌 결과에서만 부른다. 앞 질문·단추는 두지 않는다(Apple HIG: 시스템 요청만, 별점 유도 금지).
/// 창을 실제로 띄울지는 iOS 가 정한다(365일에 3번) — 「요청했다」만 센다.
enum ReviewPromptRule {
    static let minCorrect = 5
    static let minAge: TimeInterval = 3 * 24 * 60 * 60
    static let gap: TimeInterval = 120 * 24 * 60 * 60
    static let maxAsks = 3

    static func shouldAsk(now: Date, firstSeen: Date, correct: Int, lastAsked: Date?, asked: Int) -> Bool {
        correct >= minCorrect
            && now.timeIntervalSince(firstSeen) >= minAge
            && asked < maxAsks
            && (lastAsked.map { now.timeIntervalSince($0) >= gap } ?? true)
    }
}

@MainActor
enum ReviewPrompt {
    private static let kFirst = "bq.review.firstSeen"
    private static let kCorrect = "bq.review.correctCount"
    private static let kLast = "bq.review.lastAsked"
    private static let kAsked = "bq.review.askedCount"
    /// 결과 화면을 먼저 읽게 둔다
    static let delay: UInt64 = 1_500_000_000

    /// 정답 한 번을 센다. 요청할 때가 되었으면 「요청했다」로 적고 true.
    static func recordCorrect(now: Date = Date(), defaults: UserDefaults = .standard, allowed: Bool = true) -> Bool {
        let first: Date
        if let f = defaults.object(forKey: kFirst) as? Date { first = f } else { first = now; defaults.set(now, forKey: kFirst) }
        let correct = defaults.integer(forKey: kCorrect) + 1
        let last = defaults.object(forKey: kLast) as? Date
        let asked = defaults.integer(forKey: kAsked)
        let ask = allowed && ReviewPromptRule.shouldAsk(now: now, firstSeen: first, correct: correct, lastAsked: last, asked: asked)
        defaults.set(correct, forKey: kCorrect)
        if ask { defaults.set(now, forKey: kLast); defaults.set(asked + 1, forKey: kAsked) }
        return ask
    }

    /// 맞힌 채점 뒤에 부른다 — 때가 되면 잠깐 뒤 시스템 평점 창을 요청한다.
    static func afterCorrect() {
        guard recordCorrect(allowed: AppSwitches.shared.isOn("reviewPrompt")) else { return }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: delay)
            guard let scene = UIApplication.shared.connectedScenes
                .first(where: { $0.activationState == .foregroundActive }) as? UIWindowScene else { return }
            AppStore.requestReview(in: scene)
        }
    }
}
