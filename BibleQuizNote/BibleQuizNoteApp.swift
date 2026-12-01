import SwiftUI
import WidgetKit

@main
struct BibleQuizNoteApp: App {
    /// 푸시 토큰·알림 누름·App Store 거래 감시(AppDelegate.swift)
    @UIApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    init() {
        // 첫 요청 전에 세션 쿠키를 Keychain 에서 되살린다(SessionCookieVault, SEC-20261128 ④). ApiClient.shared 가 시작을 맡는다.
        _ = ApiClient.shared
    }

    var body: some Scene {
        WindowGroup {
            RootView()
        }
    }
}

/// 하단 탭 — 안드로이드 BottomBar.kt 와 같은 순서(정원 · 모임 · 홈 · 성경 · 설정). 퀴즈는 홈에서 띄운다.
enum AppTab: String, Hashable {
    case garden, group, home, bible, settings
}

/// 말씀 쇼츠 한 번 열기 — 들어온 곳(홈 카드·성경 구절·링크)마다 새로
struct ShortsLaunch: Identifiable, Equatable {
    let id = UUID()
    var start: Int?
}

/// 홈에서 띄우는 퀴즈 한 판. entry 가 없으면 오늘의 문제.
struct QuizLaunch: Identifiable, Equatable {
    let id = UUID()
    var entry: QuizEntry?
}

/// 앱 안 경로(푸시·링크·다른 탭의 단추)를 탭과 화면으로 — 안드로이드 NativeRoutes 의 갈래를 줄였다.
enum AppRoute: Equatable {
    case tab(AppTab)
    case quiz(QuizEntry?)
    case bible(String)
    /// 말씀 쇼츠(전체 화면) — start 가 있으면 그 절부터(성경 탭 「쇼츠로 보기」)
    case shorts(start: Int?)

    static func of(_ path: String) -> AppRoute {
        let comps = URLComponents(string: path)
        let p = comps?.path ?? path
        let q = Dictionary((comps?.queryItems ?? []).map { ($0.name, $0.value ?? "") }, uniquingKeysWith: { a, _ in a })
        if p == "/" || p.isEmpty {
            if let v = q["verse"].flatMap(Int.init) ?? q["retry"].flatMap(Int.init) { return .quiz(.of(verseId: v, recite: q["mode"] == "recite")) }
            return .tab(.home)
        }
        if p == "/quiz" || p.hasPrefix("/quiz/") || p.hasPrefix("/recite") { return .quiz(nil) }
        if p == "/bible" || p.hasPrefix("/bible/") { return .bible(path) }
        if p == "/shorts" { return .shorts(start: ShortsCopy.start(fromQuery: q["start"])) }
        for g in ["/group", "/goldenbell", "/join", "/gift"] where p == g || p.hasPrefix(g + "/") { return .tab(.group) }
        for s in ["/settings", "/login", "/account", "/help", "/support", "/terms", "/privacy", "/licenses", "/refund-policy"]
            where p == s || p.hasPrefix(s + "/") { return .tab(.settings) }
        // 정원·여정·초원·서재·인증서·랭킹·기록·절기
        return .tab(.garden)
    }
}

struct RootView: View {
    /// 시뮬레이터 화면 캡처(CI)가 탭을 고를 수 있게 — `-startTab quiz` 같은 실행 인자. 평소에는 홈.
    /// 옛 값 quiz 는 홈 위에 퀴즈를 띄우고, stats 는 정원으로 간다.
    private static let startArg = UserDefaults.standard.string(forKey: "startTab")
    @State private var tab: AppTab = {
        switch startArg {
        case "quiz", "shorts", nil: return .home
        case "stats": return .garden
        case let raw?: return AppTab(rawValue: raw) ?? .home
        }
    }()
    @State private var quiz: QuizLaunch? = startArg == "quiz" ? QuizLaunch(entry: nil) : nil
    @State private var bibleIncoming: String?
    @State private var shorts: ShortsLaunch? = startArg == "shorts" ? ShortsLaunch() : nil
    @AppStorage("textScale") private var textScaleRaw = TextScale.normal.rawValue
    @ObservedObject private var push = PushRouter.shared

    var body: some View {
        TabView(selection: $tab) {
            GardenView(openQuiz: { quiz = QuizLaunch() }, openLogin: { tab = .settings }, openBible: { tab = .bible })
                .tabItem { Label("정원", systemImage: "leaf") }
                .tag(AppTab.garden)
            GroupHomeView(go: { open($0) })
                .tabItem { Label("모임", systemImage: "person.2") }
                .tag(AppTab.group)
            HomeView(openQuiz: { quiz = QuizLaunch() },
                     openBible: { tab = .bible },
                     openDue: { tab = .garden },
                     openAccount: { tab = .settings },
                     openChapter: { b, c in open("/bible/\(b)/\(c)") },
                     openShorts: { shorts = ShortsLaunch() })
                .tabItem { Label("홈", systemImage: "house") }
                .tag(AppTab.home)
            BibleBooksView(openPath: { open($0) }, incoming: $bibleIncoming)
                .tabItem { Label("성경", systemImage: "book") }
                .tag(AppTab.bible)
            SettingsView(openHome: { tab = .home })
                .tabItem { Label("설정", systemImage: "gearshape") }
                .tag(AppTab.settings)
        }
        .tint(Bq.accent)
        .environment(\.textScale, TextScale(rawValue: textScaleRaw) ?? .normal)
        .bqGlobalBanners(openLogin: { tab = .settings }, go: { open($0) })
        .bqAppearance()
        .overlay(alignment: .bottomTrailing) {
            BgmFloatingButton().padding(.trailing, 16).padding(.bottom, 64)
        }
        // 말씀 쇼츠 — 전체 화면 전용(하단 메뉴·음악 단추 없음). ✕·왼쪽 끝 밀기로 들어오기 전 화면으로
        .fullScreenCover(item: $shorts) { launch in
            ShortsView(start: launch.start, close: { shorts = nil }, openLogin: { shorts = nil; tab = .settings })
                .environment(\.textScale, TextScale(rawValue: textScaleRaw) ?? .normal)
        }
        .fullScreenCover(item: $quiz) { launch in
            NavigationStack {
                QuizView(entry: launch.entry, embedded: true)
                    .toolbar { ToolbarItem(placement: .cancellationAction) { Button("닫기") { quiz = nil } } }
            }
            .environment(\.textScale, TextScale(rawValue: textScaleRaw) ?? .normal)
        }
        .onOpenURL { raw in
            // 카카오톡 「앱에서 열기」(kakao{키}://kakaolink?path=…) — 허용된 공유 화면이면 앱 호스트 주소로 바꿔 아래 길을 그대로 탄다.
            // 키가 비었거나 허용 밖 경로면 아무것도 하지 않는다(그냥 앱이 열린 것)
            let url: URL
            if KakaoLinkIn.isKakaoLink(raw, appKey: BqShareConfig.kakaoKey) {
                guard let p = KakaoLinkIn.path(from: raw, appKey: BqShareConfig.kakaoKey),
                      let u = URL(string: ApiClient.shared.origin.absoluteString + p) else { return }
                url = u
            } else {
                url = raw
            }
            if handleInviteURL(url) { tab = .group; return }
            if let p = BibleDeepLink.path(from: url) { open(p) }
        }
        .onReceive(push.$pendingPath) { path in
            guard path != nil, let p = push.consume() else { return }
            open(p)
        }
        .task { WidgetCenter.shared.reloadAllTimelines() }
    }

    /// 다른 화면이 넘긴 앱 경로를 연다. 모임 화면의 "/" 는 「퀴즈로 돌아가기」다.
    private func open(_ path: String) {
        switch AppRoute.of(path) {
        case .tab(let t):
            if path == "/" && tab == .group { quiz = QuizLaunch(); return }
            tab = t
        case .quiz(let entry):
            quiz = QuizLaunch(entry: entry)
        case .bible(let p):
            tab = .bible
            bibleIncoming = p
        case .shorts(let start):
            quiz = nil
            shorts = ShortsLaunch(start: start)
        }
    }
}

private struct TextScaleKey: EnvironmentKey {
    static let defaultValue: TextScale = .normal
}

extension EnvironmentValues {
    var textScale: TextScale {
        get { self[TextScaleKey.self] }
        set { self[TextScaleKey.self] = newValue }
    }
}
