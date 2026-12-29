import SwiftUI

/// 공통 화면(도움말·고객지원·문의 내역·약관류)의 경로 — 안드로이드 NativeRoutes.kt 의 같은 경로를 iOS 화면에 대응시킨다.
/// 웹 경로 문자열(서버 응답·약관 본문 안의 링크)을 그대로 받아 이 화면들로 연다. 여기 없는 경로는 nil — 부른 쪽이 처리한다.
enum CommonRoute: Hashable {
    case help
    case support
    case reports
    /// 약관류 — native-legal.json 의 문서 이름(terms·privacy·refund-policy·licenses·OFL-…·offline-help·offline-policies)
    case legal(document: String, anchor: String?)
    /// 결제 심사용 로그인(안드로이드 NativeRoutes "/review-login" → reviewlogin). 서버가 문을 닫으면 화면이 닫힘 안내를 보인다
    case reviewLogin
    /// 오프라인 착륙(안드로이드 NativeRoutes "/offline" → offline) — 「연결 없이도 읽을 수 있어요」
    case offline
    /// 내 이용권(App Store 구독·코드 등록) — /premium·/access·/products 가 여기로 온다(안드로이드 NativeRoutes 의 access).
    case subscription
    /// 결제 내역 — 지금 구독·주문·영수증·환불 신청·처리 내역(안드로이드 NativeBillingScreen, /settings/billing). refunds 면 환불 칸부터(#refunds).
    /// 2026-12-19 사용자 결정으로 iOS 에도 넣었다(12-09 의 App Store 3.1.1 제외는 사용자 결정이 아니었다)
    case billing(refunds: Bool)
    /// 내 계정(안드로이드 Account.kt /account) — 손님이면 로그인 화면을 대신 그린다
    case account
    /// 내 계정, 「조원에게 마지막 접속일 보이기」 스위치로 바로 내려가 잠깐 강조(/account?focus=privacy — 조원 카드 「내 정보 공개 설정」, 12-14)
    case accountPrivacy
    /// 로그인(안드로이드 Login.kt /login) — deleted: 탈퇴 직후(/login?deleted=1)면 30일 복구 안내. 로그인돼 있으면 내 계정을 그린다
    /// next — 로그인을 마치면 열 앱 안 경로(안드로이드 LoginScreen 의 next). 안전한 경로만(LoginNext.safe)
    case login(deleted: Bool, next: String? = nil)

    static let legalDocuments: Set<String> = ["terms", "privacy", "refund-policy", "licenses"]

    init?(path raw: String) {
        // 해시(#refunds)는 약관 안 자리로만 쓴다
        let parts = raw.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
        let path = parts[0].split(separator: "?", maxSplits: 1).first.map(String.init) ?? ""
        let anchor = parts.count > 1 && !parts[1].isEmpty ? parts[1] : nil
        switch path {
        case "/help": self = .help
        case "/support": self = .support
        case "/settings/reports": self = .reports
        case "/review-login": self = .reviewLogin
        case "/offline": self = .offline
        case "/premium", "/access", "/products": self = .subscription
        case "/settings/billing": self = .billing(refunds: anchor == "refunds")
        case "/account":
            let query = parts[0].split(separator: "?", maxSplits: 1).dropFirst().first.map(String.init) ?? ""
            let items = URLComponents(string: "?" + query)?.queryItems ?? []
            self = items.contains { $0.name == "focus" && $0.value == "privacy" } ? .accountPrivacy : .account
        case "/login":
            let query = parts[0].split(separator: "?", maxSplits: 1).dropFirst().first.map(String.init) ?? ""
            let items = URLComponents(string: "?" + query)?.queryItems ?? []
            self = .login(deleted: items.contains { $0.name == "deleted" && $0.value == "1" },
                          next: LoginNext.safe(items.first { $0.name == "next" }?.value))
        case "/offline/help.html": self = .legal(document: "offline-help", anchor: anchor)
        case "/offline/policies.html": self = .legal(document: "offline-policies", anchor: anchor)
        case "/licenses/OFL-NotoSansKR.txt", "/licenses/OFL-GowunDodum.txt":
            self = .legal(document: String(path.split(separator: "/").last!), anchor: nil)
        default:
            let doc = String(path.dropFirst())
            guard path.hasPrefix("/"), Self.legalDocuments.contains(doc) else { return nil }
            self = .legal(document: doc, anchor: anchor)
        }
    }

    /// 앱 안 경로인가(`/x`, `//` 아님) — 공지·도움말 링크가 앱 밖으로 새지 않게(안드로이드 HelpText.clean)
    static func isInternal(_ href: String) -> Bool { href.hasPrefix("/") && !href.hasPrefix("//") }
}

/// 화면 안에서 웹 경로로 이동하라는 요청 — 각 탭의 NavigationStack 이 받아 공통 화면을 쌓는다.
/// 기본값은 아무것도 하지 않는다(받는 스택이 없는 곳에서 눌러도 깨지지 않게).
struct BqGoAction {
    let run: (String) -> Void
    func callAsFunction(_ path: String) { run(path) }
}

private struct BqGoKey: EnvironmentKey {
    static let defaultValue = BqGoAction { _ in }
}

extension EnvironmentValues {
    var bqGo: BqGoAction {
        get { self[BqGoKey.self] }
        set { self[BqGoKey.self] = newValue }
    }
}

extension View {
    /// NavigationStack 안쪽 뿌리 뷰에 붙인다 — 공통 화면 목적지를 등록한다
    func commonDestinations() -> some View {
        navigationDestination(for: CommonRoute.self) { route in
            CommonDestinationView(route: route)
        }
    }
}

struct CommonDestinationView: View {
    let route: CommonRoute
    var body: some View {
        switch route {
        case .help: HelpView()
        case .support: SupportView()
        case .reports: SupportReportsView()
        case .legal(let doc, let anchor):
            if InAppRules.legalPaths.contains("/" + doc) {
                HelpLegalView(document: doc, anchor: anchor).bqSwitch("legal").environment(\.bqWebPath, "/" + doc)
            } else {
                HelpLegalView(document: doc, anchor: anchor)
            }
        case .reviewLogin: ReviewLoginView()
        case .offline: OfflineLandingView()
        case .subscription: SubscriptionView().navigationTitle("내 이용권")
        case .billing(let refunds): BillingHistoryView(startAtRefunds: refunds)
        case .account: AccountScreen()
        case .accountPrivacy: AccountScreen(focusPrivacy: true)
        case .login(let deleted, let next): AccountScreen(deleted: deleted, next: next)
        }
    }
}

/// 한국 날짜 표기 — 안드로이드 KoreanDate(GroupUi.kt)와 같다. 서버 ISO 시각(…Z)을 한국 시간으로.
enum CommonDate {
    private static let kst = TimeZone(identifier: "Asia/Seoul")!

    static func parse(_ iso: String) -> Date? {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = f.date(from: iso) { return d }
        f.formatOptions = [.withInternetDateTime]
        return f.date(from: iso)
    }

    private static func format(_ date: Date, _ pattern: String) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "ko_KR")
        f.timeZone = kst
        f.dateFormat = pattern
        return f.string(from: date)
    }

    /// 「2026년 9월 1일」. 날짜만 온 값(YYYY-MM-DD)은 그 날짜 그대로.
    static func label(_ value: String) -> String {
        if value.range(of: #"^\d{4}-\d{2}-\d{2}$"#, options: .regularExpression) != nil {
            let p = value.split(separator: "-").compactMap { Int($0) }
            return p.count == 3 ? "\(p[0])년 \(p[1])월 \(p[2])일" : ""
        }
        return parse(value).map { format($0, "yyyy년 M월 d일") } ?? ""
    }

    /// 「9월 27일」
    static func monthDay(_ iso: String) -> String { parse(iso).map { format($0, "M월 d일") } ?? "" }

    /// 한국 날짜(YYYY-MM-DD)
    static func kstDay(_ date: Date = Date()) -> String { format(date, "yyyy-MM-dd") }
}

/// ApiClient 에 없는 DELETE 본문 요청(게스트 기록 삭제). 같은 쿠키 저장소(HTTPCookieStorage.shared)와 Origin 을 쓴다.
enum CommonApi {
    static func deleteJSON(_ path: String, _ body: [String: Any], api: ApiClient = .shared) async -> ApiResult {
        await api.ensureSession()
        var req = api.request(path, method: "DELETE")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try? JSONSerialization.data(withJSONObject: body)
        do {
            let (data, response) = try await URLSession.shared.data(for: req)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            if (200..<300).contains(status) { return .ok(status: status, data: data) }
            return .http(status: status, error: try? JSONDecoder().decode(ApiError.self, from: data))
        } catch {
            return .network(message: NetworkMessages.of(error))
        }
    }

    /// 서버 오류 문장이 있으면 그것을, 없으면 [fallback]
    static func message(_ result: ApiResult, _ fallback: String) -> String {
        switch result {
        case .http(_, let e): return e?.error?.isEmpty == false ? e!.error! : fallback
        case .network(let m): return m
        case .ok: return fallback
        }
    }

    static func appVersion() -> String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    }
}

/// 로그인 뒤 돌아갈 경로(12-18 iOS 동등 검수) — 안드로이드는 서버(lib/auth/next-path)가 검증해 돌려보내고,
/// iOS 는 로그인을 앱 안에서 끝내므로 앱이 연다. 앱 안 경로만: 「/」로 시작, 다른 호스트(//·/\\)·로그인 자신·API 는 거른다
enum LoginNext {
    static func safe(_ raw: String?) -> String? {
        guard let raw, !raw.isEmpty, raw.count <= 300, raw.hasPrefix("/"), !raw.hasPrefix("//"), !raw.hasPrefix("/\\") else { return nil }
        let path = raw.split(separator: "?", maxSplits: 1, omittingEmptySubsequences: false).first.map(String.init) ?? raw
        if path == "/login" || path.hasPrefix("/login/") || path.hasPrefix("/api/") || path == "/" { return nil }
        return raw
    }
}
