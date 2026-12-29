import SwiftUI
import UIKit
import WebKit

// 앱 안 웹 화면(2026-12-29, 약속 docs/SERVER-DRIVEN-APP-CONTRACT.md §1·§2 · 서버 lib/in-app.ts · 안드로이드 InAppWeb.kt 와 같은 규칙).
// 앱에 없는 새 화면과 「웹으로」 돌린 기능을 앱 호스트의 웹으로 연다. JS 다리는 없다 — 웹은 주소로만 앱에 말한다.
// 위: 순수 규칙(InAppWebTests 가 잠근다) · 가운데: 모델 · 아래: 화면.

// MARK: - 순수 규칙

enum InAppRules {
    enum Decision: String { case native, web, reject }

    /// 웹 화면으로 열지 않는 경로(그 아래 포함) — 결제·로그인·계정·운영(애플 3.1.1). 서버 IN_APP_BLOCKED 와 같은 목록
    static let blocked = ["/api", "/auth", "/login", "/review-login", "/recover", "/premium", "/products", "/app-pay", "/admin", "/access",
                          "/_next", "/account", "/settings/billing", "/gift", "/gift-pass"]
    static let allowed = ["/account/journal"]

    /// ? · # 앞. 글자가 아니라 바이트로 자른다 — 뒤에 결합 문자가 붙으면 Swift 는 「?」를 못 알아본다
    static func bare(_ path: String) -> String {
        String(decoding: path.utf8.prefix { $0 != 0x3F && $0 != 0x23 }, as: UTF8.self)
    }

    /// 우리 사이트 안의 경로인가 — `//`·역슬래시·제어 문자·점 구간은 받지 않는다. 퍼센트로 감춘 것도 풀어서 본다
    static func isInternal(_ path: String) -> Bool {
        let raw = Array(bare(path).utf8)
        guard raw.first == 0x2F, raw.count < 2 || raw[1] != 0x2F else { return false }
        guard let decoded = bare(path).removingPercentEncoding else { return false }
        let bytes = Array(decoded.utf8)
        if bytes.contains(where: { $0 == 0x5C || $0 <= 0x20 || $0 == 0x7F || $0 == 0x25 }) { return false }
        if zip(bytes, bytes.dropFirst()).contains(where: { $0 == 0x2F && $1 == 0x2F }) { return false }
        let dot: [UInt8] = [0x2E], dots: [UInt8] = [0x2E, 0x2E]
        return !bytes.split(separator: 0x2F).contains { Array($0) == dot || Array($0) == dots }
    }

    static func isBlocked(_ path: String) -> Bool {
        let p = (bare(path).removingPercentEncoding ?? bare(path)).lowercased()
        return !allowed.contains { under(p, $0) } && blocked.contains { under(p, $0) }
    }

    private static func under(_ path: String, _ base: String) -> Bool {
        let p = Array(path.utf8), b = Array(base.utf8)
        return p.starts(with: b) && (p.count == b.count || p[b.count] == 0x2F)
    }

    /// §2 판정. native = 앱에 그 화면이 있는가, web = 그 기능이 「웹으로」 돌려져 있는가
    static func decide(_ path: String, native: Bool, web: Bool) -> Decision {
        guard isInternal(path) else { return .reject }
        if isBlocked(path) { return native ? .native : .reject }
        if native { return web ? .web : .native }
        return .web
    }

    // MARK: 어느 화면·탭의 것인가

    static let legalPaths: Set<String> = ["/terms", "/privacy", "/refund-policy"]

    /// 경로가 닿는 앱 화면 — screen 은 그 화면의 스위치, tab 은 담는 탭의 스위치
    struct Place: Equatable {
        var native: Bool
        var screen: String? = nil
        var tab: String? = nil

        /// 「웹으로」 돌려져 있는가 — 화면의 스위치가 먼저고, 끈 것이 이긴다(끄면 앱의 「잠시 쉬고 있어요」를 보인다)
        func isWeb(off: (String) -> Bool, web: (String) -> Bool) -> Bool {
            if let s = screen {
                if off(s) { return false }
                if web(s) { return true }
            }
            guard let t = tab, !off(t) else { return false }
            return web(t)
        }
    }

    static func place(_ path: String, together: Bool) -> Place {
        guard AppRoute.native(path) != nil else { return Place(native: false) }
        // 약관을 고친 뒤 옛 판에서는 앱에 든 사본 대신 웹의 최신본을 연다(스위치 legal — 끄기는 없다)
        if legalPaths.contains(bare(path)) { return Place(native: true, screen: "legal") }
        switch AppRoute.resolve(path, together: together) {
        case .bible: return Place(native: true, tab: "bible")
        case .group:
            let p = bare(path)
            return Place(native: true, screen: p == "/goldenbell" || p.hasPrefix("/goldenbell/") ? "goldenbell" : nil, tab: "group")
        case .garden(let p):
            guard case .push(let screen) = GardenRouter.action(p) else { return Place(native: true, tab: "garden") }
            return Place(native: true, screen: screen.switchKey, tab: "garden")
        case .tab(.garden):
            // 판정이 꺼진 사람의 /together·/help-settings 도 정원으로 떨어지지만 정원의 것은 아니다
            let p = bare(path)
            return Place(native: true, tab: p.hasPrefix("/garden") || p.hasPrefix("/seasons") ? "garden" : nil)
        default: return Place(native: true)
        }
    }

    // MARK: 꼬리표·쿠키

    /// 약속 §1 — ` BQInApp/1 (ios; 1.2.12; light; normal)`. 웹은 이것으로 메뉴를 숨기고 밝기·글자 크기를 맞춘다
    static func userAgentTag(version: String, dark: Bool, scale: String) -> String {
        "BQInApp/1 (ios; \(version); \(dark ? "dark" : "light"); \(scale))"
    }

    static let cookieNames: Set<String> = ["bq_auth", "bq_session"]

    /// 앱의 쿠키 가운데 웹 화면에 심을 두 개 — 앱 호스트에만 가도록 새로 만든다(다른 속성·다른 쿠키는 옮기지 않는다)
    static func webCookies(from cookies: [HTTPCookie], origin: URL) -> [HTTPCookie] {
        guard let host = origin.host else { return [] }
        return cookies.filter { cookieNames.contains($0.name) }.compactMap { c in
            var p: [HTTPCookiePropertyKey: Any] = [.name: c.name, .value: c.value, .domain: host, .path: "/",
                                                   HTTPCookiePropertyKey("HttpOnly"): "TRUE", .sameSitePolicy: HTTPCookieStringPolicy.sameSiteLax.rawValue]
            if origin.scheme?.lowercased() == "https" { p[.secure] = "TRUE" }
            return HTTPCookie(properties: p)
        }
    }

    // MARK: 이동 판정

    static func isOurs(_ url: URL, origin: URL) -> Bool {
        func port(_ u: URL) -> Int { u.port ?? (u.scheme?.lowercased() == "http" ? 80 : 443) }
        guard let s = url.scheme?.lowercased(), let h = url.host?.lowercased(), url.user == nil, url.password == nil else { return false }
        return s == origin.scheme?.lowercased() && h == origin.host?.lowercased() && port(url) == port(origin)
    }

    /// 우리 주소 → 앱 경로(쿼리·해시까지)
    static func path(of url: URL) -> String {
        guard let c = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return "/" }
        return (c.percentEncodedPath.isEmpty ? "/" : c.percentEncodedPath)
            + (c.percentEncodedQuery.map { "?" + $0 } ?? "") + (c.percentEncodedFragment.map { "#" + $0 } ?? "")
    }

    /// 앱 경로 → 앱 호스트 주소. 한글이 그대로 든 경로는 iOS 16 에서 주소가 되지 않아 감싸서 만든다
    static func url(_ path: String, origin: URL) -> URL? {
        let raw = origin.absoluteString + path
        return URL(string: raw)
            ?? raw.addingPercentEncoding(withAllowedCharacters: .urlFragmentAllowed.union(CharacterSet(charactersIn: "%#"))).flatMap { URL(string: $0) }
    }

    enum Target { case main, sub, newWindow }
    enum Move: Equatable {
        case allow, cancel, close
        case browser(URL)
        /// 우리 주소 — §2 로 다시 판정한다
        case inside(String)
    }

    /// ours: 지금 주 프레임이 앱 호스트인가(닫기 신호는 그때만 듣는다)
    static func move(_ url: URL?, target: Target, origin: URL, ours: Bool) -> Move {
        guard let url, let scheme = url.scheme?.lowercased() else { return .cancel }
        // 안쪽 틀(영상·지도)은 주 프레임 규칙을 받지 않는다. 앱을 여는 스킴은 버린다
        if target == .sub { return ["http", "https", "about", "data", "blob"].contains(scheme) ? .allow : .cancel }
        if scheme == "bqinapp" { return ours && url.host?.lowercased() == "close" ? .close : .cancel }
        if isOurs(url, origin: origin) { return .inside(path(of: url)) }
        return scheme == "https" ? .browser(url) : .cancel
    }

    // MARK: 오류 알림(약속 §6)

    /// 오류 모음에 남길 본문 — 경로(쿼리·해시 없이)와 이유 낱말만
    static func report(path: String, reason: String) -> [String: Any] {
        ["message": "ios_inapp_web_" + KakaoTalkLogin.sanitize(reason), "path": String(bare(path).prefix(200)), "clientHint": "ios-inapp-web"]
    }
}

extension GardenPath {
    /// 이 화면을 끄고 돌리는 스위치 — GardenDestination 의 bqSwitch 와 같은 열쇠
    var switchKey: String? {
        switch self {
        case .ranking: return "ranking"
        case .meadow, .decorShare: return "meadow"
        case .library, .course, .trial: return "library"
        case .cert: return "cert"
        case .journey: return "journey"
        case .journal: return "journal"
        case .season, .advent: return "seasons"
        case .list, .stats, .giftPass, .chapter: return nil
        }
    }

    /// 「웹으로」 돌렸을 때 열 정확한 웹 주소. 돌릴 수 없는 화면은 nil
    var webPath: String? {
        func q(_ base: String, _ name: String, _ v: String?) -> String { v.map { base + "?" + name + "=" + GardenNet.enc($0) } ?? base }
        switch self {
        case .ranking: return "/ranking"
        case .meadow: return "/meadow"
        case .decorShare(let token): return "/decor-share/" + GardenNet.enc(token)
        case .library(let shelf): return q("/library", "shelf", shelf)
        case .course(let id): return "/library/" + GardenNet.enc(id)
        case .trial: return "/library/trial"
        case .cert: return "/cert"
        case .journey(let id): return q("/journey", "id", id)
        case .journal(let verseId): return q("/account/journal", "verseId", verseId.map(String.init))
        case .season, .advent, .list, .stats, .giftPass, .chapter: return nil
        }
    }
}

/// 지금 스위치 값으로 하는 판정 — 앱의 경로 열기(RootView.open)와 웹 화면이 같은 함수를 쓴다(서로 떠넘기지 않게)
@MainActor
enum InAppJudge {
    static func decision(_ path: String) -> InAppRules.Decision {
        let switches = AppSwitches.shared
        let place = InAppRules.place(path, together: TogetherPreview.shared.together)
        return InAppRules.decide(path, native: place.native, web: place.isWeb(off: { switches.off($0) != nil }, web: { switches.isWeb($0) }))
    }

    /// 네이티브로 열 경로인데 담는 탭이 「웹으로」 돌려져 있으면 그 탭 — 탭을 잠깐 네이티브로 그려야 그 화면이 보인다(받은 선물권 등)
    static func nativeTab(_ path: String) -> AppTab? {
        guard let t = InAppRules.place(path, together: TogetherPreview.shared.together).tab, AppSwitches.shared.isWeb(t) else { return nil }
        return AppTab(rawValue: t)
    }
}

// MARK: - 모델

@MainActor
final class InAppWebModel: NSObject, ObservableObject, WKNavigationDelegate {
    enum Phase: Equatable { case loading, shown, failed }

    @Published private(set) var phase: Phase = .loading
    @Published private(set) var webView: WKWebView?
    @Published private(set) var title = ""
    @Published private(set) var canGoBack = false

    /// 「닫기」·bqinapp://close — 화면이 넣어 준다
    var onClose: () -> Void = {}
    /// 쌓인 화면이면 true — 탭 첫 화면으로 보낼 때 자기부터 걷는다
    var stacked = false

    private let home: String
    private let api: ApiClient
    /// 다시 시도·되살리기가 열 경로 — 마지막으로 허락한 주 프레임 이동
    private var wanted: String
    /// begin 마다 하나씩 는다 — 늦게 온 옛 일을 버린다
    private var run = 0
    private var committed = false
    private var needsReload = false
    private var crashes = 0
    private var bouncedAt: Date?
    /// 불러올 때의 꼬리표·쿠키 — 로그인이나 밝기·글자 크기가 바뀌었으면 돌아왔을 때 새로 연다. 메모리에만 둔다
    private var signature: String?
    private var observers: [NSKeyValueObservation] = []

    init(path: String, api: ApiClient = .shared) {
        home = path
        wanted = path
        self.api = api
        super.init()
        // 첫 불러오기는 화면의 .task 가 아니라 모델이 띄운다 — 화면이 잠깐 내려가도 멈추지 않게(IOS-RELEASE-GATE 「화면 수명」)
        begin(path)
    }

    func begin(_ path: String) {
        clear()
        run += 1
        wanted = path
        committed = false
        needsReload = false
        bouncedAt = nil
        signature = nil
        title = ""
        phase = .loading
        // 막은 경로는 부른 쪽이 이미 걸렀다 — 여기서 한 번 더 본다
        guard InAppRules.isInternal(path), !InAppRules.isBlocked(path) else { fail("blocked"); return }
        let mine = run
        Task { await load(path, mine) }
        // 답이 아예 안 오면 끝없이 도는 대신 「다시 시도」를 보인다
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: 25_000_000_000)
            guard let self, self.run == mine, self.phase == .loading else { return }
            self.fail("timeout")
        }
    }

    private func load(_ path: String, _ mine: Int) async {
        await api.ensureSession()
        guard mine == run else { return }
        guard let url = InAppRules.url(path, origin: api.origin) else { fail("url"); return }
        let tag = Self.tag()
        let cookies = appCookies()
        signature = Self.signature(tag, cookies)

        let config = WKWebViewConfiguration()
        // 앱의 쿠키 보관과 섞지 않는다 — 이 화면이 사라지면 함께 사라지는 저장소
        let store = WKWebsiteDataStore.nonPersistent()
        config.websiteDataStore = store
        config.allowsInlineMediaPlayback = true
        // 이 값을 넣으면 기본 꼬리(Mobile/…)가 빠진다 — 휴대폰 웹으로 보이게 함께 적는다
        config.applicationNameForUserAgent = "Mobile/15E148 " + tag
        let view = WKWebView(frame: .zero, configuration: config)
        view.navigationDelegate = self
        view.allowsBackForwardNavigationGestures = true
        view.allowsLinkPreview = false
        view.isOpaque = false
        view.backgroundColor = .clear
        observe(view)
        webView = view
        for c in cookies {
            await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
                store.httpCookieStore.setCookie(c) { done.resume() }
            }
        }
        guard mine == run else { return }
        view.load(URLRequest(url: url))
    }

    private func appCookies() -> [HTTPCookie] {
        InAppRules.webCookies(from: HTTPCookieStorage.shared.cookies(for: api.origin) ?? [], origin: api.origin)
    }

    private static func tag() -> String {
        let d = UserDefaults.standard
        let dark: Bool
        switch AppTheme.scheme(d.string(forKey: AppTheme.key) ?? AppTheme.system) {
        case .some(.dark): dark = true
        case .some(.light): dark = false
        default: dark = UIScreen.main.traitCollection.userInterfaceStyle == .dark
        }
        return InAppRules.userAgentTag(version: CommonApi.appVersion(), dark: dark, scale: TextScale.resolve(d.string(forKey: TextScale.storageKey)).rawValue)
    }

    private static func signature(_ tag: String, _ cookies: [HTTPCookie]) -> String {
        tag + "|" + cookies.map { $0.name + "=" + $0.value }.sorted().joined(separator: ";")
    }

    private func observe(_ view: WKWebView) {
        observers = [
            // 한 쪽 안에서 주소만 바뀌는 이동(history.pushState)은 아래 decidePolicyFor 를 지나지 않는다 — 주소를 지켜본다
            view.observe(\.url, options: [.new]) { [weak self] v, _ in _ = Task { @MainActor [weak self] in self?.urlChanged(v) } },
            view.observe(\.title, options: [.new]) { [weak self] v, _ in _ = Task { @MainActor [weak self] in self?.pageChanged(v) } },
            view.observe(\.canGoBack, options: [.new]) { [weak self] v, _ in _ = Task { @MainActor [weak self] in self?.pageChanged(v) } },
        ]
    }

    private func pageChanged(_ view: WKWebView) {
        guard view === webView else { return }
        title = (view.title ?? "").replacingOccurrences(of: " — 성경 퀴즈 노트", with: "")
        canGoBack = view.canGoBack
    }

    private func urlChanged(_ view: WKWebView) {
        guard view === webView, committed, let url = view.url, InAppRules.isOurs(url, origin: api.origin) else { return }
        let path = InAppRules.path(of: url)
        let decision = InAppJudge.decision(path)
        if decision == .web { wanted = path; return }
        // 돌아간 쪽이 곧바로 또 보내면 맴돈다 — 그만두고 「다시 시도」를 보인다
        if view.canGoBack, bouncedAt.map({ Date().timeIntervalSince($0) > 2 }) ?? true {
            bouncedAt = Date()
            view.goBack()
        } else {
            strand()
        }
        if decision == .native { openNative(path) }
    }

    /// 보여 줄 웹 쪽이 남아 있지 않다 — 돌아오면 처음 주소를 새로 연다
    private func strand() {
        needsReload = true
        wanted = home
        phase = .failed
    }

    private func openNative(_ path: String) {
        // 정원·모임 첫 화면으로 가는 길은 이 화면을 걷어야 보인다(탭만 고르면 위에 그대로 덮여 있다)
        let root = ["/garden", "/group"].contains(InAppRules.bare(path))
        guard stacked, root else { PushRouter.shared.open(url: path); return }
        onClose()
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 400_000_000)
            PushRouter.shared.open(url: path)
        }
    }

    // MARK: 화면이 부르는 것

    func appeared() {
        crashes = 0
        if needsReload { begin(wanted); return }
        if let s = signature, s != Self.signature(Self.tag(), appCookies()) { begin(wanted) }
    }

    func retry() { crashes = 0; begin(wanted) }

    /// 웹 이력이 있으면 웹에서 뒤로, 없으면 닫기
    func back() {
        if let v = webView, v.canGoBack, phase == .shown { v.goBack() } else { onClose() }
    }

    /// 심은 쿠키와 받은 자료를 지운다(약속 §1)
    func clear() {
        observers = []
        guard let v = webView else { return }
        v.stopLoading()
        v.navigationDelegate = nil
        v.configuration.websiteDataStore.removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: .distantPast) {}
        webView = nil
        canGoBack = false
    }

    /// 이동 판정(async) 안에서 바로 부르면 기다리는 쪽(async open)이 골라진다 — 따로 뺀다
    private func openBrowser(_ url: URL) { UIApplication.shared.open(url) }

    private func fail(_ reason: String) {
        phase = .failed
        let body = InAppRules.report(path: wanted, reason: reason)
        Task { [api] in _ = await api.postJSON("/api/client-error", body) }
    }

    // MARK: WKNavigationDelegate

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction) async -> WKNavigationActionPolicy {
        guard webView === self.webView else { return .cancel }
        let target: InAppRules.Target
        if let frame = navigationAction.targetFrame { target = frame.isMainFrame ? .main : .sub } else { target = .newWindow }
        let ours = webView.url.map { InAppRules.isOurs($0, origin: api.origin) } ?? false
        switch InAppRules.move(navigationAction.request.url, target: target, origin: api.origin, ours: ours) {
        case .allow: return .allow
        case .cancel:
            if target == .main, !committed { fail("scheme"); needsReload = true }
            return .cancel
        case .close:
            onClose()
            return .cancel
        case .browser(let url):
            // 누르지 않았는데 웹이 스스로 밖으로 보내는 이동은 버린다 — 보던 화면에서 Safari·App Store 로 튕겨 나가지 않게(12-29 CI: /hello)
            if committed, target == .main, navigationAction.navigationType == .other { return .cancel }
            openBrowser(url)
            // 처음부터 밖으로 보내는 주소면 빈 화면을 남기지 않는다
            if !committed { needsReload = true; onClose() }
            return .cancel
        case .inside(let path):
            if !committed, path == wanted { return .allow }
            switch InAppJudge.decision(path) {
            case .web:
                if target == .newWindow { webView.load(navigationAction.request); return .cancel }
                wanted = path
                return .allow
            case .native:
                if !committed { strand() }
                openNative(path)
                return .cancel
            case .reject:
                if !committed { fail("blocked"); needsReload = true }
                return .cancel
            }
        }
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationResponse: WKNavigationResponse) async -> WKNavigationResponsePolicy {
        guard webView === self.webView, navigationResponse.isForMainFrame else { return .allow }
        if let http = navigationResponse.response as? HTTPURLResponse, http.statusCode >= 500 {
            fail("http_\(http.statusCode)")
            return .cancel
        }
        return navigationResponse.canShowMIMEType ? .allow : .cancel
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        guard webView === self.webView else { return }
        committed = true
        phase = .shown
        pageChanged(webView)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { failed(webView, error) }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { failed(webView, error) }

    private func failed(_ view: WKWebView, _ error: Error) {
        let e = error as NSError
        // 우리가 멈춘 이동(-999 취소 · WebKit 102 정책으로 멈춤)은 실패가 아니다
        guard view === webView, e.code != NSURLErrorCancelled, !(e.domain == "WebKitErrorDomain" && e.code == 102) else { return }
        fail("net_\(abs(e.code))")
    }

    /// 웹 처리기가 죽었다(기억 부족 등) — 흰 화면으로 남으므로 다시 불러온다. 거듭 죽으면 「다시 시도」로
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        guard webView === self.webView else { return }
        crashes += 1
        if crashes <= 2 { begin(wanted) } else { needsReload = true; fail("process_gone") }
    }
}

// MARK: - 화면

struct InAppWebView: UIViewRepresentable {
    let view: WKWebView
    func makeUIView(context: Context) -> WKWebView { view }
    func updateUIView(_ view: WKWebView, context: Context) {}
}

/// 한 번 열기 — RootView 의 전체 화면
struct InAppWebLaunch: Identifiable, Equatable {
    let id = UUID()
    let path: String
}

/// 제목 줄(뒤로·제목·「닫기」)과 웹. close 를 넘기지 않으면 쌓인 화면이다 — 닫기는 앞 화면으로
struct InAppWebScreen: View {
    static let failTitle = "화면을 불러오지 못했어요"
    private let close: (() -> Void)?
    @StateObject private var model: InAppWebModel
    @Environment(\.dismiss) private var dismiss

    init(path: String, close: (() -> Void)? = nil) {
        self.close = close
        _model = StateObject(wrappedValue: InAppWebModel(path: path))
    }

    var body: some View {
        VStack(spacing: 0) {
            bar
            Divider().overlay(Bq.line)
            ZStack {
                if let v = model.webView {
                    // 받는 동안에도 화면에 붙여 둔다 — 떨어져 있는 웹 화면은 iOS 가 늦추거나 멈출 수 있다
                    InAppWebView(view: v).id(ObjectIdentifier(v))
                        .opacity(model.phase == .shown ? 1 : 0)
                        .accessibilityHidden(model.phase != .shown)
                }
                if model.phase == .loading {
                    ProgressView("불러오는 중…").foregroundStyle(Bq.muted).accessibilityIdentifier("inAppWeb.loading")
                }
                if model.phase == .failed { failure }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(Bq.page.ignoresSafeArea())
        // 쌓인 화면에서는 위 줄이 내비게이션 바를 대신한다
        .toolbar(.hidden, for: .navigationBar)
        .onAppear {
            model.stacked = close == nil
            model.onClose = close ?? { dismiss() }
            model.appeared()
        }
    }

    private var bar: some View {
        HStack(spacing: 8) {
            if model.canGoBack {
                Button { model.back() } label: {
                    Image(systemName: "chevron.left").font(.body.weight(.semibold)).frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .accessibilityLabel("뒤로")
                .accessibilityIdentifier("inAppWeb.back")
            }
            Text(model.title.isEmpty ? "성경 퀴즈 노트" : model.title)
                .font(.body.weight(.semibold)).foregroundStyle(Bq.title).lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("inAppWeb.title")
            Button("닫기") { model.onClose() }
                .font(.body.weight(.semibold))
                .frame(minWidth: 44, minHeight: 44)
                .accessibilityIdentifier("inAppWeb.close")
        }
        .foregroundStyle(Bq.accentStrong)
        .padding(.horizontal, 12)
    }

    private var failure: some View {
        VStack(spacing: 12) {
            Text(Self.failTitle).font(Bq.display(20, relativeTo: .title3)).foregroundStyle(Bq.title)
            Button("다시 시도") { model.retry() }.buttonStyle(PrimaryButtonStyle()).frame(maxWidth: 240)
                .accessibilityIdentifier("inAppWeb.retry")
        }
        .multilineTextAlignment(.center)
        .padding(24)
    }
}

/// RootView 에 붙는 전체 화면 — 「닫기」로 들어오기 전 화면으로. (RootView 의 긴 body 에 더하지 않으려고 뺐다)
struct InAppWebCover: ViewModifier {
    @Binding var launch: InAppWebLaunch?
    @AppStorage(TextScale.storageKey) private var textScaleRaw = TextScale.normal.rawValue
    @ObservedObject private var preview = TogetherPreview.shared

    func body(content: Content) -> some View {
        content
            .fullScreenCover(item: $launch) { l in
                InAppWebScreen(path: l.path, close: { launch = nil })
                    .environment(\.textScale, TextScale.resolve(textScaleRaw))
                    .bqAppearance()
            }
            // 홈 카드 「미리 보기」 회원으로 바뀌면 바로 다시 읽는다(평소에는 AppSwitches.keepFresh 의 주기)
            .onReceive(preview.$appHome.removeDuplicates()) { on in
                Task { await AppHome.shared.refresh(preview: on) }
            }
    }
}

// MARK: - 스위치 문에 넘기는 값

private struct BqWebPathKey: EnvironmentKey { static let defaultValue: String? = nil }
private struct BqNativeHereKey: EnvironmentKey { static let defaultValue = false }

extension EnvironmentValues {
    /// 「웹으로」 돌린 화면의 정확한 주소(코스 하나·초대 코드). 없으면 탭의 주소
    var bqWebPath: String? {
        get { self[BqWebPathKey.self] }
        set { self[BqWebPathKey.self] = newValue }
    }
    /// 이 탭을 지금은 네이티브로 그린다 — 웹으로 열 수 없는 화면(받은 선물권)이 이 탭 안에 있을 때
    var bqNativeHere: Bool {
        get { self[BqNativeHereKey.self] }
        set { self[BqNativeHereKey.self] = newValue }
    }
}

/// 이미 떠 있는 덮개(시트·전체 화면)가 내려간 뒤에 다음 것을 올린다 — 겹치면 나중 것이 아예 안 뜬다
@MainActor
enum BqCovers {
    static var busy: Bool {
        let windows = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows)
        return windows.first(where: \.isKeyWindow)?.rootViewController?.presentedViewController != nil
    }

    static func whenClear(_ run: @escaping @MainActor () -> Void) {
        Task { @MainActor in
            for _ in 0..<25 {
                try? await Task.sleep(nanoseconds: 100_000_000)
                if !busy { break }
            }
            run()
        }
    }
}
