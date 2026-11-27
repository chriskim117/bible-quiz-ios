import SwiftUI

@main
struct BibleQuizNoteApp: App {
    var body: some Scene {
        WindowGroup {
            RootView()
        }
    }
}

enum AppTab: String, Hashable {
    case home, quiz, bible, garden, stats, settings
}

struct RootView: View {
    /// 시뮬레이터 화면 캡처(CI)가 탭을 고를 수 있게 — `-startTab quiz` 같은 실행 인자. 평소에는 홈.
    @State private var tab: AppTab = {
        if let raw = UserDefaults.standard.string(forKey: "startTab"), let t = AppTab(rawValue: raw) { return t == .stats ? .garden : t }
        return .home
    }()
    @AppStorage("textScale") private var textScaleRaw = TextScale.normal.rawValue

    var body: some View {
        TabView(selection: $tab) {
            HomeView(openQuiz: { tab = .quiz }, openBible: { tab = .bible })
                .tabItem { Label("홈", systemImage: "house") }
                .tag(AppTab.home)
            QuizView()
                .tabItem { Label("퀴즈", systemImage: "square.and.pencil") }
                .tag(AppTab.quiz)
            BibleBooksView()
                .tabItem { Label("성경", systemImage: "book") }
                .tag(AppTab.bible)
            GardenView(openQuiz: { tab = .quiz })
                .tabItem { Label("정원", systemImage: "leaf") }
                .tag(AppTab.garden)
            SettingsView()
                .tabItem { Label("설정", systemImage: "gearshape") }
                .tag(AppTab.settings)
        }
        .tint(Bq.accent)
        .environment(\.textScale, TextScale(rawValue: textScaleRaw) ?? .normal)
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
