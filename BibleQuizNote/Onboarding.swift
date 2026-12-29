import SwiftUI

/// 첫 화면·메뉴 첫 진입 안내 — 안드로이드 Onboarding.kt 와 같은 규칙(docs/ONBOARDING-DESIGN-20261022.md).
/// - 환영 안내(홈의 첫 방문 판)를 닫기 전에는 아무 카드도 없다
/// - 한 화면에 한 장(priority 낮은 것 먼저)
/// - **한 번 보이면 이 기기에서 다시 안 뜬다**(2026-11-25) — 「알겠어요」를 누르지 않고 떠나도
/// 저장은 UserDefaults `onboarding.<id>`(안드로이드 SharedPreferences onboarding/<id>, 웹 localStorage bq_hint_<id> 와 같은 id).
@MainActor
final class Onboarding: ObservableObject {
    /// [since] 는 seed 세대(웹 hint-ids.json since)
    enum Hint: String, CaseIterable {
        case gardenFirst = "garden.first"
        case bibleFirst = "bible.first"
        case groupFirst = "group.first"
        case goldenbellGuide = "goldenbell.guide"
        case quizRecite = "quiz.recite"
        case quizFirstResult = "quiz.firstResult"
        case groupStart = "group.start"
        case journeyFirst = "journey.first"
        case meadowFirst = "meadow.first"
        case journalFirst = "journal.first"
        case qtFirst = "qt.first"
        case topicsFirst = "topics.first"
        case marksFirst = "marks.first"
        case planFirst = "plan.first"
        case parallelFirst = "parallel.first"
        case statsFirst = "stats.first"
        case libraryFirst = "library.first"
        case meetingFirst = "meeting.first"
        case rankingFirst = "ranking.first"
        case certFirst = "cert.first"
        case accessFirst = "access.first"
        case settingsFirst = "settings.first"

        var id: String { rawValue }
        /// 같은 화면의 카드끼리 한 장만 — 화면 이름
        var screen: String {
            switch self {
            case .quizRecite, .quizFirstResult: return "home"
            case .groupStart: return "group"
            default: return String(rawValue.split(separator: ".").first!)
            }
        }
        var priority: Int {
            switch self {
            case .quizFirstResult, .groupStart: return 1
            default: return 0
            }
        }
        var tabFirst: Bool { !(self == .quizRecite || self == .quizFirstResult) }
        var since: Int {
            switch self {
            case .gardenFirst, .bibleFirst, .groupFirst, .goldenbellGuide, .quizRecite, .quizFirstResult: return 1
            case .settingsFirst: return 3
            default: return 2
            }
        }

        /// 「메뉴키」로 찾는다 — id(`journey.first`)를 먼저, 아니면 화면 이름(`journey`)의 첫 카드
        static func forKey(_ key: String) -> Hint? {
            if let h = Hint(rawValue: key) { return h }
            return allCases.filter { $0.screen == key && $0.tabFirst }.min { $0.priority < $1.priority }
        }
    }

    static let shared = Onboarding()
    static let introKey = "onboarded"

    @Published private(set) var introSeen: Bool
    @Published private(set) var seen: Set<String>
    @Published private(set) var active: [Hint] = []
    /// 이번 방문에 떠 있는 카드 — 처음 보일 때 본 것으로 적고, 화면을 떠날 때까지만 남는다
    @Published private(set) var showing: Set<Hint> = []

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        Self.migrateLegacy(defaults)
        let intro = defaults.bool(forKey: Self.introKey)
        for key in Self.seedWrites(introSeen: intro, done: { defaults.bool(forKey: Self.storeKey($0)) }) {
            defaults.set(true, forKey: Self.storeKey(key))
        }
        introSeen = intro
        seen = Set(Hint.allCases.map(\.id).filter { defaults.bool(forKey: Self.storeKey($0)) })
    }

    static func storeKey(_ id: String) -> String { "onboarding.\(id)" }

    /// 공용 저장으로 합치기 전 화면마다 따로 쓰던 키(모임 GroupHintCard 의 `hint.<id>`, 골든벨 `hint.goldenbell.guide`, 정원 펼침 `onb.gardenFirst.seen`)
    static let legacyKeys: [(old: String, hint: Hint)] = [
        ("hint.group.first", .groupFirst),
        ("hint.group.start", .groupStart),
        ("hint.meeting.first", .meetingFirst),
        ("hint.goldenbell.guide", .goldenbellGuide),
        ("onb.gardenFirst.seen", .gardenFirst),
    ]

    /// 옛 키에 「본 것」이 남은 기기는 공용 저장에도 본 것으로 적는다 — 한 번 본 안내가 다시 뜨지 않게. 옛 키는 지운다(「앱 사용법 다시 보기」 뒤에 되살아나지 않게).
    static func migrateLegacy(_ defaults: UserDefaults) {
        for (old, h) in legacyKeys where defaults.object(forKey: old) != nil {
            if defaults.bool(forKey: old) { defaults.set(true, forKey: storeKey(h.id)) }
            defaults.removeObject(forKey: old)
        }
    }

    // MARK: 순수 규칙 (안드로이드와 같은 판정 — OnboardingTests 가 잠근다)

    static func seedKey(_ gen: Int) -> String { gen == 1 ? "seeded" : "seeded.\(gen)" }
    static var generations: [Int] { Array(Set(Hint.allCases.map(\.since))).sorted() }

    /// 끝내지 않은 세대마다, 환영 안내를 이미 본 사람이면 그 세대의 탭 안내를 본 것으로 적는다. 돌려준 키를 true 로 쓴다.
    static func seedWrites(introSeen: Bool, done: (String) -> Bool) -> [String] {
        generations.filter { !done(seedKey($0)) }.flatMap { gen -> [String] in
            [seedKey(gen)] + (introSeen ? Hint.allCases.filter { $0.tabFirst && $0.since == gen }.map(\.id) : [])
        }
    }

    /// 같은 화면에 먼저 보일 카드가 떠 있으면(아직 안 봤거나 이번 방문에 떠 있으면) 이 카드는 기다린다(웹 seed.ts shouldShowHint)
    static func shouldShow(_ h: Hint, introSeen: Bool, seen: (Hint) -> Bool, active: [Hint], showing: Set<Hint>) -> Bool {
        guard introSeen else { return false }
        if showing.contains(h) { return true }
        if seen(h) { return false }
        return !active.contains { $0 != h && $0.screen == h.screen && $0.priority < h.priority && (showing.contains($0) || !seen($0)) }
    }

    // MARK: 상태

    func isSeen(_ h: Hint) -> Bool { seen.contains(h.id) }

    func show(_ h: Hint) -> Bool {
        Self.shouldShow(h, introSeen: introSeen, seen: isSeen, active: active, showing: showing)
    }

    func register(_ h: Hint) { if !active.contains(h) { active.append(h) } }
    func unregister(_ h: Hint) { active.removeAll { $0 == h }; showing.remove(h) }

    /// 처음 보인 순간 — 「알겠어요」 없이 떠나도 다음 방문에 다시 뜨지 않게 바로 적는다
    func markShown(_ h: Hint) {
        guard !showing.contains(h) else { return }
        showing.insert(h)
        defaults.set(true, forKey: Self.storeKey(h.id))
        seen.insert(h.id)
    }

    func dismiss(_ h: Hint) {
        defaults.set(true, forKey: Self.storeKey(h.id))
        seen.insert(h.id)
        showing.remove(h)
    }

    func dismissIntro() {
        defaults.set(true, forKey: Self.introKey)
        introSeen = true
    }

    /// 설정 「앱 사용법 다시 보기」 — 환영 안내와 모든 카드를 처음 상태로
    func resetAll() {
        for h in Hint.allCases { defaults.removeObject(forKey: Self.storeKey(h.id)) }
        // 앱 전용 안내(공용 목록 밖) — 말씀 쇼츠 코치마크
        defaults.removeObject(forKey: ShortsCoachMark.key)
        for g in Self.generations { defaults.set(true, forKey: Self.storeKey(Self.seedKey(g))) }
        defaults.set(false, forKey: Self.introKey)
        seen = []
        showing = []
        introSeen = false
    }
}

/// 안내 카드 — 화면을 덮지 않고 흐름 안에 끼운다(안드로이드 BqHintCard). 옅은 세이지 면, 제목 굵게·본문, 「알겠어요」 + 선택 행동 하나.
struct OnboardingCardView: View {
    let icon: String
    let title: String
    let text: String
    var action: (label: String, run: () -> Void)? = nil
    let onDismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("\(icon)  \(title)")
                .font(.body.weight(.semibold))
                .foregroundStyle(Bq.title)
                .accessibilityAddTraits(.isHeader)
            Text(text).font(.body).foregroundStyle(Bq.body)
            HStack(spacing: 8) {
                if let action {
                    Button(action.label) { action.run(); onDismiss() }
                        .buttonStyle(PrimaryButtonStyle())
                }
                Button("알겠어요", action: onDismiss)
                    .buttonStyle(SecondaryButtonStyle())
                    .accessibilityIdentifier("hint.dismiss")
            }
            .padding(.top, 4)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Bq.softPanel, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Bq.line, lineWidth: 1))
    }
}

/// 메뉴 첫 진입 카드 한 장 — 문구는 OnboardingCopy. [present] 가 거짓이면(조건 미충족) 등록하지 않는다.
struct OnboardingHint: View {
    let hint: Onboarding.Hint?
    var present: Bool = true
    var action: (label: String, run: () -> Void)? = nil
    @ObservedObject private var store = Onboarding.shared

    init(_ key: String, present: Bool = true, action: (label: String, run: () -> Void)? = nil) {
        self.hint = Onboarding.Hint.forKey(key)
        self.present = present
        self.action = action
    }

    var body: some View {
        // 카드가 없을 때도 등록·해제가 돌도록 늘 있는 빈 칸을 둔다
        VStack(alignment: .leading, spacing: 0) {
            Color.clear.frame(height: 0)
                .onAppear { if let h = hint, present { store.register(h) } }
                .onDisappear { if let h = hint { store.unregister(h) } }
                .onChange(of: present) { now in
                    guard let h = hint else { return }
                    if now { store.register(h) } else { store.unregister(h) }
                }
            if let h = hint, present, store.show(h), let copy = OnboardingCopy.text(for: h) {
                OnboardingCardView(icon: copy.icon, title: copy.title, text: copy.body, action: action) { store.dismiss(h) }
                    .onAppear { store.markShown(h) }
                    .transition(.opacity)
            }
        }
    }
}

/// 카드 대신 화면 안의 펼침 설명(정원 「정원은 이렇게 자라요」·골든벨 「이렇게 진행돼요」)을 첫 진입 안내로 쓸 때 — 안드로이드 `rememberHint` 가 돌려주는 Bool.
/// 같은 규칙(등록·한 화면 한 장·처음 보인 순간 기록·떠나면 이번 방문 표시를 지운다)을 따른다.
struct FirstVisitGate<Content: View>: View {
    let hint: Onboarding.Hint
    var present: Bool = true
    @ViewBuilder let content: (Bool) -> Content
    @ObservedObject private var store = Onboarding.shared

    init(_ hint: Onboarding.Hint, present: Bool = true, @ViewBuilder content: @escaping (Bool) -> Content) {
        self.hint = hint
        self.present = present
        self.content = content
    }

    var body: some View {
        let visible = present && store.show(hint)
        content(visible)
            .onAppear {
                guard present else { return }
                store.register(hint)
                if store.show(hint) { store.markShown(hint) }
            }
            .onDisappear { store.unregister(hint) }
            .onChange(of: present) { now in
                if now { store.register(hint) } else { store.unregister(hint) }
            }
            .onChange(of: visible) { now in if now { store.markShown(hint) } }
    }
}

extension View {
    /// `.firstVisitHint("journey")` — 이 뷰 위에 그 메뉴의 첫 진입 안내 카드를 한 번 띄운다(화면 이름이나 카드 id)
    func firstVisitHint(_ key: String, present: Bool = true) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            OnboardingHint(key, present: present)
            self
        }
    }
}

/// 홈의 첫 방문 안내(안드로이드 HomeScreen OnboardingIntro) — 닫으면 다시 뜨지 않는다. 바깥을 눌러도 닫힌다.
/// 2026-12-01 말씀 순환: 세 줄 대신 「한 구절이 자라는 길」 8단계(LoopCopy, 웹 lib/loop-copy.ts LOOP_STEPS) + 무료 한도 한 줄 + 시작 단추.
struct OnboardingIntroView: View {
    /// 무료인가 — 모르는 동안(nil)은 숫자를 말하지 않는다
    let free: Bool?
    let onDismiss: () -> Void

    /// 앱에 든 값. 서버가 알려 준 값이 있으면 그것을 보인다(AppCopy — GET /api/app-copy numbers.freeDailyQuiz)
    static let builtInFreeLimit = 10
    static var freeLimit: Int { AppCopyBook.shared.number("freeDailyQuiz") ?? builtInFreeLimit }
    static let paidLimit = 50

    static func limitLine(_ free: Bool?) -> String? {
        free.map { LoopCopy.onboardingLimit(free: $0, freeLimit: freeLimit, paidLimit: paidLimit) }
    }

    private var introContent: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(LoopCopy.onboardingTitle)
                .font(Bq.display(20, relativeTo: .title3))
                .foregroundStyle(Bq.title)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .accessibilityAddTraits(.isHeader)
            Text(LoopCopy.onboardingLead).font(.body.weight(.semibold)).foregroundStyle(Bq.accentStrong)
                .frame(maxWidth: .infinity)
            // 두 칸 4줄 격자 — 칸마다 「아이콘 번호. 제목」 + 짧은 설명 한 줄. 한 줄 문장 여덟 개는 아이폰 SE 에서 7·8번째 줄이 잘렸다(12-01 CI 캡처)
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12, alignment: .topLeading), GridItem(.flexible(), alignment: .topLeading)], alignment: .leading, spacing: 10) {
                ForEach(Array(LoopCopy.steps.enumerated()), id: \.offset) { i, step in
                    HStack(alignment: .top, spacing: 8) {
                        Text(step.icon)
                        VStack(alignment: .leading, spacing: 0) {
                            Text("\(i + 1). \(step.title)").bold().foregroundStyle(Bq.body)
                            Text(step.body).foregroundStyle(Bq.muted)
                        }
                    }
                    .font(.body)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityElement(children: .combine)
                }
            }
            if let limit = Self.limitLine(free) {
                Text(limit).font(.callout).foregroundStyle(Bq.muted).padding(.top, 4)
            }
        }
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            Color.black.opacity(0.4).ignoresSafeArea()
                .onTapGesture(perform: onDismiss)
                .accessibilityHidden(true)
            VStack(spacing: 0) {
                // 내용이 들어가면 스크롤 없이 내용 높이만큼, 넘치면(큰 글자) 440 까지 스크롤 — 고정 440 이면 짧은 내용 아래가 비었다(12-01 CI 캡처)
                ViewThatFits(in: .vertical) {
                    introContent
                    ScrollView { introContent }.frame(maxHeight: 440)
                }
                Button(LoopCopy.onboardingCta, action: onDismiss)
                    .buttonStyle(PrimaryButtonStyle())
                    .padding(.top, 16)
                    .accessibilityIdentifier("onboarding.intro.start")
            }
            .padding(24)
            .frame(maxWidth: 384)
            .background(Bq.card, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
            .padding(16)
            .accessibilityElement(children: .contain)
            .accessibilityLabel("첫 방문 안내")
        }
    }
}
