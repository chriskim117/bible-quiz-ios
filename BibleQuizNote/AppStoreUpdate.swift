import SwiftUI
import UIKit

// 새 버전 즉시 업데이트(12-10 사용자: 백그라운드에 두었다가 다시 켜면 바로 업데이트) — 안드 AppUpdates(IMMEDIATE)와 같은 뜻.
// iOS 앱은 스스로 설치할 수 없다. 실행·복귀(scenePhase active) 때 App Store 공개 버전을 묻고, 지금 버전보다 크면
// 닫을 수 없는 전체 화면 덮개로 App Store 의 이 앱 화면을 연다.
//
// 심사 위험(App Store 2.1·4.2): 심사 중인 빌드는 스토어 공개 버전보다 **높으므로** 덮개가 뜨지 않는다(storeIsNewer false).
// 조회 실패·결과 없음(첫 출시 전·지역 미판매)도 아무것도 하지 않는다 — 덮개는 확실히 새 판이 공개됐을 때만.

enum AppStoreVersion {
    /// 점으로 나눈 숫자 비교 — "1.1.32" > "1.1.31", "1.2" > "1.1.9", "1.1" == "1.1.0". 숫자가 아닌 조각은 0
    static func isNewer(_ store: String, than current: String) -> Bool {
        let a = parts(store), b = parts(current)
        for i in 0..<max(a.count, b.count) {
            let x = i < a.count ? a[i] : 0, y = i < b.count ? b[i] : 0
            if x != y { return x > y }
        }
        return false
    }

    static func parts(_ v: String) -> [Int] {
        v.trimmingCharacters(in: .whitespaces).split(separator: ".").map { Int($0.prefix { $0.isNumber }) ?? 0 }
    }

    static func lookupURL(bundleId: String) -> URL? {
        var c = URLComponents(string: "https://itunes.apple.com/lookup")
        c?.queryItems = [URLQueryItem(name: "bundleId", value: bundleId), URLQueryItem(name: "country", value: "kr")]
        return c?.url
    }

    struct Lookup: Decodable {
        struct Item: Decodable { var version: String?; var trackViewUrl: String?; var trackId: Int? }
        var resultCount: Int?
        var results: [Item]?
    }

    /// 조회 결과에서 열 주소 — trackViewUrl 이 있으면 그것, 없으면 itms-apps 주소. 새 판이 아니면 nil
    static func updateURL(_ lookup: Lookup, current: String) -> URL? {
        guard let item = lookup.results?.first, let v = item.version, isNewer(v, than: current) else { return nil }
        if let s = item.trackViewUrl, let u = URL(string: s) { return u }
        if let id = item.trackId { return URL(string: "itms-apps://itunes.apple.com/app/id\(id)") }
        return nil
    }
}

@MainActor
final class AppStoreUpdate: ObservableObject {
    static let shared = AppStoreUpdate()
    /// 열 App Store 주소 — 있으면 덮개를 띄운다
    @Published private(set) var storeURL: URL?
    private var checkedAt: Date = .distantPast
    private var checking = false
    /// 10분 안 재조회는 건너뛴다(복귀가 잦아도 조회는 드물게)
    static let interval: TimeInterval = 10 * 60

    /// UI 시험·스크린샷 실행(-startTab 인자)에서는 묻지 않는다 — 스토어에 더 높은 판이 있으면 덮개가 시험 화면을 가린다
    nonisolated static func suppressed(arguments: [String] = ProcessInfo.processInfo.arguments) -> Bool { arguments.contains("-startTab") }

    func check() async {
        if Self.suppressed() || checking || storeURL != nil { return }
        if Date().timeIntervalSince(checkedAt) < Self.interval { return }
        guard let bundleId = Bundle.main.bundleIdentifier, let url = AppStoreVersion.lookupURL(bundleId: bundleId) else { return }
        checking = true
        defer { checking = false }
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)
        req.httpMethod = "GET"
        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              (resp as? HTTPURLResponse)?.statusCode == 200,
              let lookup = try? JSONDecoder().decode(AppStoreVersion.Lookup.self, from: data) else { return }
        checkedAt = Date()
        let current = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
        storeURL = AppStoreVersion.updateURL(lookup, current: current)
    }
}

/// 닫기 없는 덮개 — 안드 IMMEDIATE 업데이트 화면과 같은 뜻
struct AppStoreUpdateCover: View {
    let url: URL
    var body: some View {
        ZStack {
            Bq.page.ignoresSafeArea()
            VStack(spacing: 16) {
                JesusPrayingIcon(size: 96)
                Text("새 버전이 나왔어요").font(Bq.display(22, relativeTo: .title2)).bold().foregroundStyle(Bq.title)
                Text("업데이트하고 계속해 주세요").foregroundStyle(Bq.muted)
                Button("업데이트") { UIApplication.shared.open(url) }
                    .buttonStyle(PrimaryButtonStyle())
                    .accessibilityIdentifier("appUpdate.open")
            }
            .padding(32)
        }
        .accessibilityElement(children: .contain)
    }
}

/// 앱 맨 바깥 — 실행·복귀 때 확인하고, 새 판이면 모든 화면 위에 덮개
struct AppStoreUpdateGate<Content: View>: View {
    @ViewBuilder var content: () -> Content
    @ObservedObject private var update = AppStoreUpdate.shared
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ZStack {
            content()
            if let url = update.storeURL { AppStoreUpdateCover(url: url).transition(.opacity).zIndex(10) }
        }
        .task(id: scenePhase == .active) { if scenePhase == .active { await update.check() } }
    }
}
