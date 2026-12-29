import SwiftUI

/// 앱 운영 스위치(2026-12-29, docs/SERVER-DRIVEN-APP-PLAN-20261229.md 1단계 · 서버 lib/app-switches.ts · 안드로이드 AppSwitches.kt 와 같은 규칙).
/// 서버(GET /api/app-switches)가 「끄는 규칙」 목록을 주고, 내 플랫폼·판에 맞는지는 앱이 판정한다.
///
/// - **규칙이 없거나 모르는 것이면 켜짐이다.** 못 읽으면(오프라인·5xx·깨진 응답) 마지막으로 읽은 목록을 그대로 쓴다 — 기기에도 남긴다.
///   새 기능을 여는 FeatureFlags 는 반대로 못 읽으면 꺼짐이다. 둘을 섞지 않는다.
/// - 홈·퀴즈·로그인·결제·도움말에는 문을 달지 않는다.
enum AppSwitchRules {
    struct Rule: Equatable { let key: String; let platform: String; let min: String?; let max: String?; let message: String? }

    static func isVersion(_ v: String) -> Bool {
        v.range(of: #"^[0-9]{1,4}(\.[0-9]{1,4}){0,3}$"#, options: .regularExpression) != nil
    }

    static func match(_ rules: [Rule], key: String, platform: String, version: String) -> Rule? {
        guard isVersion(version) else { return nil }
        return rules.first { r in
            guard r.key == key, r.platform == platform else { return false }
            if let m = r.min { guard isVersion(m), !AppStoreVersion.isNewer(m, than: version) else { return false } }
            if let m = r.max { guard isVersion(m), !AppStoreVersion.isNewer(version, than: m) else { return false } }
            return true
        }
    }

    /// 「웹으로」 돌릴 수 있는 기능(열쇠)과 그 탭·화면의 웹 주소 — 약속 §3. 여기 없는 열쇠의 web 줄은 버린다
    static let webPaths: [String: String] = [
        "garden": "/garden", "group": "/group", "bible": "/bible", "ranking": "/ranking", "cert": "/cert", "journey": "/journey",
        "journal": "/account/journal", "library": "/library", "meadow": "/meadow", "goldenbell": "/goldenbell",
        "legal": "/terms",
    ]

    /// 응답의 web 목록(2026-12-29) — 옛 서버에는 없다. 없거나 모양이 틀리면 빈 것이다
    static func parseWeb(_ data: Data) -> [Rule] {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [] }
        return rules(obj["web"]).filter { webPaths[$0.key] != nil }
    }

    private static func rules(_ raw: Any?) -> [Rule] {
        ((raw as? [Any]) ?? []).compactMap { e in
            guard let o = e as? [String: Any], let key = o["key"] as? String, let platform = o["platform"] as? String else { return nil }
            return Rule(key: key, platform: platform, min: o["minVersion"] as? String, max: o["maxVersion"] as? String, message: o["message"] as? String)
        }
    }

    /// 응답 → 규칙. 모양이 틀리면 nil(마지막 목록을 지킨다), 틀린 줄은 그 줄만 버린다
    static func parse(_ data: Data) -> [Rule]? {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any], obj["rules"] is [Any] else { return nil }
        return rules(obj["rules"])
    }
}

@MainActor
final class AppSwitches: ObservableObject {
    static let shared = AppSwitches()
    static let path = "/api/app-switches"
    static let ttl: TimeInterval = 60
    static let storeKey = "appSwitches.body"

    @Published private(set) var rules: [AppSwitchRules.Rule]
    /// 「웹으로」 돌린 것
    @Published private(set) var web: [AppSwitchRules.Rule]
    private let api: ApiClient
    private let store: UserDefaults
    private let version: String
    private var readAt: Date?
    private var inflight: Task<Void, Never>?

    init(api: ApiClient = .shared, store: UserDefaults = .standard, version: String = CommonApi.appVersion()) {
        self.api = api
        self.store = store
        self.version = version
        // 지난번에 읽은 목록으로 시작한다 — 꺼 둔 기능이 앱을 켤 때마다 잠깐 보이지 않게
        let saved = store.data(forKey: Self.storeKey)
        rules = saved.flatMap(AppSwitchRules.parse) ?? []
        web = saved.map(AppSwitchRules.parseWeb) ?? []
    }

    func off(_ key: String) -> AppSwitchRules.Rule? { AppSwitchRules.match(rules, key: key, platform: "ios", version: version) }
    func isOn(_ key: String) -> Bool { off(key) == nil }
    /// 앱 화면 대신 웹 화면으로 — 끈 것이 이긴다
    func isWeb(_ key: String) -> Bool {
        isOn(key) && AppSwitchRules.match(web, key: key, platform: "ios", version: version) != nil
    }

    /// 60초 안에 읽었으면 건너뛴다. 실패는 기억하지 않는다 — 다음 기회에 다시 묻는다
    func refresh() async {
        if let at = readAt, Date().timeIntervalSince(at) < Self.ttl { return }
        if let running = inflight { await running.value; return }
        let task = Task { [api] in
            if case .ok(_, let data) = await api.get(Self.path) { self.accept(data) }
        }
        inflight = task
        await task.value
        inflight = nil
    }

    /// 앞에 있는 동안 계속 새로 읽는다. 화면이 물러나 작업이 멈추면 잠이 깨지며 끝난다 — 기다리는 화면은 없다(목록은 늘 마지막 값)
    func keepFresh() async {
        while true {
            // 홈 카드(AppHome)·문구(AppCopy)도 같은 주기로 함께 읽는다(12-29) — 하나가 실패해도 나머지는 그대로다
            let home = AppHome.shared, copy = AppCopy.shared
            let preview = TogetherPreview.shared.appHome
            async let s: Void = refresh()
            async let h: Void = home.refresh(preview: preview)
            async let c: Void = copy.refresh()
            _ = await (s, h, c)
            do { try await Task.sleep(nanoseconds: UInt64((Self.ttl + 1) * 1_000_000_000)) } catch { return }
        }
    }

    /// 읽은 응답을 적용한다. 모양이 틀리면 아무것도 바꾸지 않는다
    func accept(_ data: Data) {
        guard let next = AppSwitchRules.parse(data) else { return }
        readAt = Date()
        let listened = isOn("narration"), played = isOn("bgm")
        if next != rules { rules = next }
        // 듣는 중에 껐으면 바로 멈춘다(배경 음악은 다시 켜면 이어진다)
        if self === AppSwitches.shared {
            if listened, !isOn("narration") { Narrator.shared.stop() }
            if played != isOn("bgm") { Bgm.shared.sync() }
        }
        let nextWeb = AppSwitchRules.parseWeb(data)
        if nextWeb != web { web = nextWeb }
        store.set(data, forKey: Self.storeKey)
    }
}

/// 꺼졌으면 내용 대신 쉬는 화면(또는 아무것도 없음), 「웹으로」면 내용 대신 웹 화면(InAppWeb.swift)
struct AppSwitchGate: ViewModifier {
    let key: String
    /// true 면 카드·단추 — 자리째 사라진다. false 면 화면 — 쉬는 화면을 보인다
    let hides: Bool
    /// true 면 화면 안의 한 칸 — 그 자리에 안내 한 줄만 남긴다
    let note: Bool
    @ObservedObject private var switches = AppSwitches.shared
    @Environment(\.bqWebPath) private var webPath
    @Environment(\.bqNativeHere) private var nativeHere

    init(key: String, hides: Bool, note: Bool = false) { self.key = key; self.hides = hides; self.note = note }

    @ViewBuilder
    func body(content: Content) -> some View {
        if let rule = switches.off(key) {
            if note {
                Text(rule.message ?? RestingView.title + ". " + RestingView.defaultMessage)
                    .font(.body).foregroundStyle(Bq.muted).fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("appSwitch.note")
            } else if !hides { RestingView(message: rule.message) }
        } else if !hides, !nativeHere, switches.isWeb(key), let path = webPath ?? AppSwitchRules.webPaths[key] {
            // 카드·단추는 그대로 둔다 — 누르면 여는 쪽(RootView.open)이 웹으로 연다
            InAppWebScreen(path: path, close: AppTab(rawValue: key) == nil ? nil : { PushRouter.shared.open(url: "/") }).id(path)
        } else {
            // 「이 탭은 지금 네이티브로」는 그 탭의 문 하나에만 듣는다 — 안쪽 화면의 문은 제 스위치를 따른다
            content.environment(\.bqNativeHere, false)
        }
    }
}

struct RestingView: View {
    static let title = "잠시 쉬고 있어요"
    static let defaultMessage = "곧 다시 열게요. 조금 뒤에 다시 들러 주세요."
    let message: String?
    var close: (() -> Void)? = nil

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                Text(Self.title).font(Bq.display(22, relativeTo: .title2)).bold().foregroundStyle(Bq.title).accessibilityAddTraits(.isHeader)
                Text(message ?? Self.defaultMessage).foregroundStyle(Bq.muted)
                if let close { Button("닫기", action: close).buttonStyle(PrimaryButtonStyle()).accessibilityIdentifier("appSwitch.close") }
            }
            .multilineTextAlignment(.center)
            .padding(24)
            .padding(.top, 80)
            .frame(maxWidth: .infinity)
        }
        .background(Bq.page.ignoresSafeArea())
        .accessibilityIdentifier("appSwitch.resting")
    }
}

extension View {
    /// 화면 — 꺼지면 「잠시 쉬고 있어요」
    func bqSwitch(_ key: String) -> some View { modifier(AppSwitchGate(key: key, hides: false)) }
    /// 카드·단추 — 꺼지면 사라진다
    func bqSwitchHidden(_ key: String) -> some View { modifier(AppSwitchGate(key: key, hides: true)) }
    /// 화면 안의 한 칸 — 꺼지면 안내 한 줄
    func bqSwitchNote(_ key: String) -> some View { modifier(AppSwitchGate(key: key, hides: true, note: true)) }
}
