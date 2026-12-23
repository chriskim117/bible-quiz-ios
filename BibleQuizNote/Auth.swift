import AuthenticationServices
import CryptoKit
import SwiftUI

/// GET /api/auth/me 의 필요한 부분(안드로이드 Me·MeUser, 웹 app/account/account-shared.tsx MeResponse)
struct MeResponse: Decodable, Equatable {
    struct User: Decodable, Equatable {
        var nickname: String?
        /// 닉네임을 이미 정했는가 — false 면 계정 칸에서 한 번 정한다(AccountExtras NicknameSetterView)
        var nicknameLocked: Bool?
        /// 정하지 않으면 이 시각(ISO, UTC)에 지금 이름으로 확정된다 — 확정했으면 null(서버 lib/auth/nickname-lock ④, NicknamePrompt 본문의 기한)
        var nicknameAutoLockAt: String?
        var userCode: String?
        var plan: String?
        var providers: Providers?
        /// Apple 로그인 회원이고 서버가 Apple 토큰을 철회할 수 있다 — 탈퇴 직전 Apple 확인 창을 한 번 더 띄운다(심사 5.1.1(v), 2026-12-10). 옛 서버엔 없다
        var appleRevoke: Bool?
    }
    struct Providers: Decodable, Equatable {
        var kakao: Bool?
        var google: Bool?
        var apple: Bool?
    }
    var revoked: Bool?
    var user: User?
    var providers: Providers?
    var deletion: [String]?
    var blockNotice: [String: String]?
    /// 최근 로그인이 반복됐다(안드로이드 계정 화면 경고와 같은 자리)
    var loginSwitchWarning: Bool?
}

/// 로그인 결과 경로(/api/auth/app/redeem·/api/auth/app/apple 의 {path})를 사용자 문장으로.
/// 쿼리 이름은 서버 lib/auth/service.ts 의 계약(login=ok·moved=N·restored=1, error=…)을 따른다.
enum LoginOutcome {
    static func message(for path: String) -> (ok: Bool, text: String) {
        let comps = URLComponents(string: "https://x" + (path.hasPrefix("/") ? path : "/" + path))
        let q = Dictionary((comps?.queryItems ?? []).map { ($0.name, $0.value ?? "") }, uniquingKeysWith: { a, _ in a })
        if let error = q["error"] { return (false, errorText(error)) }
        // 탈퇴 취소 — 안드로이드 LoginLanding.RESTORED 와 같은 글(홈 상자도 같은 줄을 쓴다)
        if q["restored"] == "1" { return (true, LoginLanding.restoredLine) }
        // 옮긴 문제 기록 수(moved=N)는 보이지 않는다(2026-12-14 사용자 결정)
        return (true, "로그인했어요.")
    }

    /// 서버 오류 코드 → 문장. 안드로이드 LoginText.ERROR_MESSAGES(웹 account-shared.tsx)와 같은 표 하나 — AccountLink.errorMessages 를 같이 쓴다.
    /// 「cancelled」는 서버 코드가 아니라 이 기기에서 창을 닫은 경우(ASWebAuthenticationSession·카카오톡·Apple)라 여기서만 둔다
    static let cancelledText = "로그인을 취소했어요."
    static func errorText(_ code: String) -> String {
        if code == "cancelled" { return cancelledText }
        return AccountLink.error(code)
    }
}

/// PKCE — 안드로이드 NativeAuthFlow 와 같다: verifier 는 앱만 갖고, challenge(S256)만 브라우저로 나간다.
enum PKCE {
    static func verifier() -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        return Data(bytes).base64URL
    }
    static func challenge(_ verifier: String) -> String {
        Data(SHA256.hash(data: Data(verifier.utf8))).base64URL
    }
    static func sha256Hex(_ s: String) -> String {
        SHA256.hash(data: Data(s.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}

extension Data {
    var base64URL: String {
        base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }
}

/// 앱 로그인 challenge 등록 — POST /api/auth/app/challenge {challenge}(app/api/auth/app/challenge/route.ts, 60초·한 번, 세션에 묶인다).
/// 교환(/api/auth/app/redeem)도 같은 ApiClient 세션이라 서버가 세션을 대조할 수 있다. 플랫폼 제한은 없다(안드로이드와 같은 경로).
enum AppChallenge {
    static let path = "/api/auth/app/challenge"

    static func valid(_ challenge: String) -> Bool {
        challenge.range(of: #"^[A-Za-z0-9_-]{43}$"#, options: .regularExpression) != nil
    }

    /// 등록됐으면 true. 형식이 틀리면 부르지 않는다. timeout 안에 답이 없으면 false(로그인은 그대로 연다)
    static func register(_ challenge: String, api: ApiClient, timeoutNanos: UInt64 = 5_000_000_000) async -> Bool {
        guard valid(challenge) else { return false }
        return await withTaskGroup(of: Bool?.self) { group in
            group.addTask {
                if case .ok = await api.postJSON(Self.path, ["challenge": challenge]) { return true }
                return false
            }
            group.addTask {
                try? await Task.sleep(nanoseconds: timeoutNanos)
                return nil
            }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first ?? false
        }
    }
}

/// 로그인 콜백 주소 com.biblequiznote.app://auth?code=… 에서 봉인 코드를 꺼낸다(서버 lib/auth/app-handoff.ts APP_RETURN_URL).
enum AuthCallback {
    static let scheme = "com.biblequiznote.app"
    enum Result: Equatable { case code(String), error(String), unrelated }

    static func parse(_ url: URL) -> Result {
        guard url.scheme == scheme, url.host == "auth", url.path.isEmpty || url.path == "/" else { return .unrelated }
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        if let e = items.first(where: { $0.name == "error" })?.value { return .error(e) }
        guard let code = items.first(where: { $0.name == "code" })?.value,
              code.count <= 2048, code.allSatisfy({ $0.isLetter && $0.isASCII || $0.isNumber || $0 == "-" || $0 == "_" }) else { return .error("oauth_failed") }
        return .code(code)
    }
}

@MainActor
final class AuthModel: ObservableObject {
    static let shared = AuthModel()

    @Published private(set) var me: MeResponse?
    @Published private(set) var busy: String?
    @Published var message: String?
    @Published var loaded = false

    /// 로그인 수단이 열렸는가 — **Apple 이 켜져 있을 때만** 카카오·구글도 보인다(심사 지침 4.8: 다른 소셜 로그인을 두면 Apple 로그인도 함께).
    var loginAvailable: Bool {
        #if DEBUG
        // 시뮬레이터 화면 시험 전용(-previewLoginButtons YES) — 운영 서버가 Apple 로그인을 켜기 전에 단추 배치를 본다. 출시 빌드에는 없다.
        if UserDefaults.standard.bool(forKey: "previewLoginButtons") { return true }
        #endif
        return me?.providers?.apple == true
    }
    var user: MeResponse.User? { me?.user }

    /// 로그인 화면의 카카오·구글 단추가 열렸는가 — Apple 로그인이 켜졌고(심사 지침 4.8) 서버가 그 수단을 켰을 때(안드로이드 me.providers)
    func providerReady(_ provider: String) -> Bool {
        #if DEBUG
        if UserDefaults.standard.bool(forKey: "previewLoginButtons") { return true }
        #endif
        return LoginCopy.ready(loginAvailable: loginAvailable, server: provider == "kakao" ? me?.providers?.kakao : me?.providers?.google)
    }

    private let api: ApiClient
    private var webSession: ASWebAuthenticationSession?
    private var anchorProvider: AnchorProvider?
    /// 시작한 로그인 화면 하나의 verifier — 앱이 죽으면 버린다(다시 누르면 새로 만든다).
    private var pendingVerifier: String?
    private var pendingAppleNonce: String?

    /// 로그인 시작 주소의 출처 — 본 사이트. 앱 호스트로 시작해도 서버가 본 사이트로 돌려보낸다(lib/auth/app-handoff appLoginBounceUrl).
    let loginOrigin = URL(string: "https://biblequiznote.com")!

    private var sessionObserver: NSObjectProtocol?

    init(api: ApiClient = .shared) {
        self.api = api
        // Keychain 을 늦게 읽어 세션 쿠키가 바뀌었다(SessionCookieVault, R3 P2-1) — 누가 로그인했는지 다시 읽는다
        sessionObserver = NotificationCenter.default.addObserver(forName: SessionCookieVault.sessionReplaced, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in await self?.refresh() }
        }
    }

    /// 로그아웃·탈퇴가 서버에서 끝났으면 다시 읽기 전에 사람부터 비운다 — 이어지는 /api/auth/me 가 실패해도 옛 사람으로 남지 않게(R3 P2-6).
    /// 연결된 수단 표시는 남긴다(로그인 화면이 쓴다)
    nonisolated static func signedOut(_ me: MeResponse?) -> MeResponse? {
        guard var m = me else { return nil }
        m.user = nil
        m.deletion = nil
        m.loginSwitchWarning = nil
        return m
    }

    /// 진행 중인 /api/auth/me — 화면 진입이 겹치면 한 번만 보낸다(12-15 반응 시간)
    private var inflight: Task<Void, Never>?
    /// 보낸 순서 — 먼저 나간 응답이 늦게 와도 뒤에 나간 응답을 덮지 않는다
    private var refreshSeq = 0

    /// 누가 로그인했는가를 다시 읽는다.
    /// [shared] = 화면 진입처럼 읽기만 하는 부름 — 이미 나간 요청이 있으면 그 답을 같이 기다린다.
    /// 로그인·닉네임 확정처럼 무언가를 바꾼 뒤의 부름은 기본값(false)으로 늘 새로 묻는다 — 바꾸기 전에 나간 답을 받지 않게.
    func refresh(shared: Bool = false) async {
        if shared, let running = inflight { await running.value; return }
        refreshSeq += 1
        let my = refreshSeq
        let task = Task { [api] in
            let result = await api.get("/api/auth/me")
            guard my == self.refreshSeq else { return }
            if case .ok(_, let data) = result, let me = ApiClient.decode(MeResponse.self, data) {
                let wasSignedIn = self.me?.user != nil
                self.me = me
                // 로그인 전·세션 만료(401)로 보류된 App Store 거래를 로그인 직후 다시 보낸다(2026-12-13 결제 검수 P2) — 다음 앱 실행까지 기다리지 않게
                if !wasSignedIn && me.user != nil { StoreTransactions.resendUnfinished() }
            }
            self.loaded = true
        }
        inflight = task
        await task.value
        if my == refreshSeq {
            inflight = nil
        } else if let newer = inflight {
            // 그 사이 새 요청이 나갔다 — 내 답은 버렸으니 새 답까지 기다린다(부른 쪽은 끝나면 최신 상태를 본다)
            await newer.value
        }
    }

    // MARK: 카카오·구글 — 브라우저(ASWebAuthenticationSession)로 공급자 로그인 → 봉인 코드 → 앱 호스트에서 교환

    func start(provider: String) {
        guard busy == nil, ["kakao", "google"].contains(provider) else { return }
        kakaoFallback = false
        if provider == "kakao" {
            busy = "kakao"
            message = nil
            Task { @MainActor in await startKakao() }
            return
        }
        startWeb(provider: provider)
    }

    // MARK: 카카오톡 앱 로그인(2026-12-07, KakaoTalkLogin.swift) — 키·서버 스위치·카카오톡이 다 있을 때만, 아니면 위 브라우저 길

    private func startKakao() async {
        let key = BqShareConfig.kakaoKey
        var serverOn = false
        if !key.isEmpty {
            await FeatureFlags.shared.refresh()
            serverOn = KakaoTalkLogin.serverOn(FeatureFlags.shared.flags)
        }
        guard KakaoTalkLogin.shouldUse(keyPresent: !key.isEmpty, serverOn: serverOn,
                                       talkInstalled: KakaoTalkLoginBridge.talkInstalled(key: key)) else {
            return startWeb(provider: "kakao")
        }
        switch await KakaoTalkLoginBridge.login(key: key) {
        case .cancelled:
            busy = nil; message = LoginOutcome.errorText("cancelled")
        case .failed:
            fallBackToBrowser(reason: KakaoTalkLoginBridge.lastFailure ?? "unknown")
        case .token(let token):
            let r = await api.postJSON(KakaoTalkLogin.path, KakaoTalkLogin.body(token, next: nil))
            if KakaoTalkLogin.afterServer(r) == .browser { return fallBackToBrowser(reason: { if case .http(let s, _) = r { return "server_\(s)" }; return "server_network" }()) }
            await finishExchange(r)
        }
    }

    /// 카카오톡 로그인을 했는데 실패해 브라우저로 물러남(2026-12-19) — 아무 말 없이 물러나면 같은 실패가 기록도 안내도 없이 되풀이됐다.
    /// ① 사유(SDK 오류 종류 이름·server_503 — 토큰·개인정보 없음)를 오류 모음(/api/client-error)에 한 줄 남기고
    /// ② 브라우저 로그인이 막혔을 때 볼 안내(iCloud 비공개 릴레이·VPN)를 로그인 화면에 붙인다.
    private var kakaoFallback = false
    private func fallBackToBrowser(reason: String) {
        kakaoFallback = true
        let report = KakaoTalkLogin.fallbackReport(reason: reason)
        let api = self.api
        Task { _ = await api.postJSON("/api/client-error", report) }
        startWeb(provider: "kakao")
        message = KakaoTalkLogin.fallbackNotice
    }

    /// 브라우저 로그인 실패 문장 — 카카오톡에서 물러난 로그인이면 비공개 릴레이·VPN 안내를 덧붙인다
    private func webFailText(_ code: String) -> String {
        let t = LoginOutcome.errorText(code)
        return kakaoFallback ? t + "\n" + KakaoTalkLogin.relayHint : t
    }

    /// 브라우저 로그인 시작 — busy 는 부른 쪽이 이미 잡았거나 여기서 잡는다
    private func startWeb(provider: String) {
        let verifier = PKCE.verifier()
        pendingVerifier = verifier
        let challenge = PKCE.challenge(verifier)
        var comps = URLComponents(url: loginOrigin.appendingPathComponent("api/auth/\(provider)"), resolvingAgainstBaseURL: false)!
        comps.queryItems = [URLQueryItem(name: "app_challenge", value: challenge)]
        busy = provider
        message = nil
        let url = comps.url!
        // 브라우저를 열기 전에 이 앱 세션(bq_session)으로 challenge 를 등록한다(SEC-20261128 ③, 서버 lib/auth/app-challenge.ts·안드로이드 NativeAuthFlow.register).
        // 결과를 기다린 뒤 연다. 실패·시간 초과(5초)여도 로그인을 막지 않는다 — 강제 여부는 서버 스위치(APP_CHALLENGE_REQUIRED)가 정한다.
        Task { @MainActor in
            _ = await AppChallenge.register(challenge, api: api)
            guard busy == provider, pendingVerifier == verifier else { return }
            openWeb(url)
        }
    }

    private func openWeb(_ startUrl: URL) {
        let session = ASWebAuthenticationSession(url: startUrl, callbackURLScheme: AuthCallback.scheme) { [weak self] url, error in
            Task { @MainActor in await self?.finishWeb(url: url, error: error) }
        }
        let anchor = AnchorProvider(UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first ?? ASPresentationAnchor())
        anchorProvider = anchor
        session.presentationContextProvider = anchor
        // 공급자 로그인 화면이 Safari 의 기존 쿠키를 쓰지 않게 — 기기에 남은 다른 사람의 구글 로그인으로 들어가지 않는다.
        session.prefersEphemeralWebBrowserSession = true
        webSession = session
        if !session.start() { busy = nil; message = LoginOutcome.errorText("oauth_failed") }
    }

    private func finishWeb(url: URL?, error: Error?) async {
        defer { webSession = nil }
        let verifier = pendingVerifier
        pendingVerifier = nil
        if let e = error as? ASWebAuthenticationSessionError, e.code == .canceledLogin {
            busy = nil; message = webFailText("cancelled"); return
        }
        guard let url, let verifier else { busy = nil; message = webFailText("oauth_failed"); return }
        switch AuthCallback.parse(url) {
        case .code(let code):
            await exchange("/api/auth/app/redeem", ["code": code, "verifier": verifier])
        case .error(let e):
            busy = nil; message = webFailText(e)
        case .unrelated:
            busy = nil; message = webFailText("oauth_failed")
        }
    }

    // MARK: Apple — 앱이 받은 신원 토큰을 서버가 검증(lib/auth/apple.ts)

    /// 서버가 발급한 nonce 원문(POST /api/auth/app/apple/nonce, 보안 점검 SEC-20261128 S4) — 이 기기 세션에 묶였고 10분·한 번이다.
    /// SignInWithAppleButton 의 onRequest 는 동기라 그 안에서 서버를 부를 수 없다 — 로그인 칸이 보일 때(.task)와 시도가 끝날 때마다 미리 받아 둔다.
    /// 화면이 지켜본다 — 없거나 낡았으면 Apple 단추를 잠근다(Face ID 까지 마친 뒤 실패하지 않게, R3 P2-4)
    @Published private(set) var serverAppleNonce: String?
    private var appleNonceAt: Date?
    /// 서버 nonce 는 10분 — 1분 여유를 두고 9분이 지나면 새로 받는다
    nonisolated static let appleNonceMaxAge: TimeInterval = 9 * 60

    nonisolated static func appleNonceUsable(_ nonce: String?, fetchedAt: Date?, now: Date) -> Bool {
        guard nonce != nil, let at = fetchedAt else { return false }
        let age = now.timeIntervalSince(at)
        return age >= 0 && age < appleNonceMaxAge
    }

    /// Apple 단추를 눌러도 되는가 — 쓸 수 있는 서버 nonce 가 있다
    var appleReady: Bool { Self.appleNonceUsable(serverAppleNonce, fetchedAt: appleNonceAt, now: Date()) }

    func fetchAppleNonce() async {
        if case .ok(_, let data) = await api.postJSON("/api/auth/app/apple/nonce", [:]),
           let n = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["nonce"] as? String,
           n.count >= 16, n.count <= 128 {
            appleNonceAt = Date()
            serverAppleNonce = n
        } else {
            appleNonceAt = nil
            serverAppleNonce = nil
        }
    }

    /// 로그인 칸이 보이는 동안 — 없거나 9분이 지난 nonce 를 30초마다 확인해 새로 받는다(화면이 사라지면 .task 가 취소한다)
    func keepAppleNonceFresh() async {
        while !Task.isCancelled {
            if !appleReady { await fetchAppleNonce() }
            try? await Task.sleep(nanoseconds: 30_000_000_000)
        }
    }

    /// SignInWithAppleButton 의 요청 설정 — 이메일·이름을 청하지 않는다(서버도 읽지 않는다), nonce 는 서버가 준 원문의 해시만 Apple 로.
    /// 서버 nonce 가 아직 없으면 nonce 를 비워 두고, finishApple 이 서버로 보내지 않고 실패로 끝낸다(앱이 고른 nonce 는 서버가 받지 않는다).
    func prepareApple(_ request: ASAuthorizationAppleIDRequest) {
        let nonce = appleReady ? serverAppleNonce : nil
        serverAppleNonce = nil // 한 번만 — 다음 시도는 새로 받는다
        appleNonceAt = nil
        pendingAppleNonce = nonce
        request.requestedScopes = []
        if let nonce { request.nonce = PKCE.sha256Hex(nonce) }
        message = nil
    }

    func finishApple(_ result: Result<ASAuthorization, Error>) async {
        let nonce = pendingAppleNonce
        pendingAppleNonce = nil
        defer { Task { await self.fetchAppleNonce() } }
        switch result {
        case .failure(let error):
            if let e = error as? ASAuthorizationError, e.code == .canceled { message = LoginOutcome.errorText("cancelled") }
            else { message = LoginOutcome.errorText("oauth_failed") }
        case .success(let auth):
            guard let credential = auth.credential as? ASAuthorizationAppleIDCredential,
                  let tokenData = credential.identityToken, let token = String(data: tokenData, encoding: .utf8), let nonce else {
                message = LoginOutcome.errorText("oauth_failed"); return
            }
            busy = "apple"
            await exchange("/api/auth/app/apple", ["identityToken": token, "nonce": nonce])
        }
    }

    private func exchange(_ path: String, _ body: [String: Any]) async {
        busy = busy ?? "login"
        await finishExchange(await api.postJSON(path, body))
    }

    /// 로그인 교환의 답({path})을 문장으로 바꾸고 계정 상태를 다시 읽는다 — redeem·apple·kakao 가 같이 쓴다
    private func finishExchange(_ r: ApiResult) async {
        var okPath: String?
        switch r {
        case .ok(_, let data):
            let p = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["path"] as? String ?? "/"
            okPath = p
            message = LoginOutcome.message(for: p).text
        case .http(_, let err):
            message = LoginOutcome.message(for: err?.path ?? "/login?error=oauth_failed").text
        case .network(let m):
            message = m
        }
        await refresh()
        // 홈의 「{닉}님, 로그인했어요 🌿」 상자(안드로이드 HomeTopSection) — 로그인이 확인됐을 때만(HomeLanding.swift)
        if let p = okPath { HomeLandingModel.shared.noteLogin(path: p, signedIn: me?.user != nil) }
        busy = nil
    }

    // MARK: 로그아웃·탈퇴 (안드로이드 AccountViewModel.logout·withdraw)

    /// 성공하면 true — 내 계정 화면이 안드로이드처럼 첫 화면(/)으로 보낸다
    @discardableResult
    func logout() async -> Bool {
        guard busy == nil else { return false }
        busy = "logout"
        let r = await api.postJSON("/api/auth/logout", [:])
        message = Self.outcome(r, what: "로그아웃") ?? "로그아웃했어요."
        // 계정별 해설 저장본은 로그아웃 즉시 지운다(CommentaryStore — 주인이 바뀌면 다음 접근에서도 지운다)
        var ok = false
        if case .ok = r { ok = true; me = Self.signedOut(me); CommentaryStore.shared.clear(); ScreenSnapshotStore.shared.clear() }
        await refresh()
        busy = nil
        return ok
    }

    /// 탈퇴 — 30일 유예. 그 사이 다시 로그인하면 되살아난다(서버 lib/auth/service.ts restored).
    func withdraw(reasons: [String], detail: String) async -> Bool {
        guard busy == nil else { return false }
        busy = "delete"
        var body: [String: Any] = ["reasons": reasons]
        body["detail"] = detail.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? NSNull() : String(detail.prefix(500))
        // Apple 로그인 회원 — Apple 확인 창에서 일회용 코드를 받아 함께 보내면 서버가 Apple 연결(토큰)을 끊는다(심사 5.1.1(v)).
        // 사람이 창을 닫거나 실패해도 탈퇴는 그대로 진행한다(탈퇴 안내가 설정에서 지우는 길을 말한다).
        if me?.user?.appleRevoke == true {
            let reauth = AppleReauth() // 창이 떠 있는 동안 대리자를 붙잡아 둔다(컨트롤러는 대리자를 약하게 쥔다)
            if case .code(let code) = await reauth.runForCode() { body["appleAuthorizationCode"] = code }
            withExtendedLifetime(reauth) {}
        }
        let r = await api.postJSON("/api/auth/delete", body)
        let failure = Self.outcome(r, what: "탈퇴")
        if failure == nil { me = Self.signedOut(me); CommentaryStore.shared.clear(); ScreenSnapshotStore.shared.clear() }
        message = failure ?? "탈퇴를 신청했어요. 30일 안에 다시 로그인하면 계정을 되살릴 수 있어요."
        await refresh()
        busy = nil
        return failure == nil
    }

    /// lib/auth/account-actions.ts interpretAccountAction 과 같은 문장. 성공이면 nil.
    nonisolated static func outcome(_ r: ApiResult, what: String) -> String? {
        switch r {
        case .ok: return nil
        case .http(let status, _) where status == 401 || status == 403: return "로그인이 풀렸어요. 다시 로그인한 뒤 시도해 주세요."
        case .http(let status, _) where status == 429: return "요청이 잦아요. 잠시 뒤에 다시 시도해 주세요."
        case .http(let status, _) where (400..<500).contains(status):
            return "\(what)하지 못했어요. 계정은 그대로예요. 지금은 처리할 수 없는 요청이에요. 계속 같은 화면이 보이면 고객지원으로 알려 주세요."
        default:
            return "\(what == "탈퇴" ? "탈퇴 요청을" : "로그아웃을") 마치지 못했어요. 요청 결과를 확인하지 못했어요. 처리됐을 수도 있으니 계정 상태를 확인해 주세요."
        }
    }

    nonisolated static let withdrawReasons: [(String, String)] = [
        ("not_using", "자주 쓰지 않게 됐어요"), ("content", "문제·본문이 기대와 달랐어요"), ("hard_to_use", "쓰기 불편했어요"),
        ("price", "가격·결제가 부담됐어요"), ("bugs", "오류가 자주 났어요"), ("privacy", "개인정보·계정이 걱정됐어요"),
        ("other_app", "다른 앱을 쓰게 됐어요"), ("other", "기타"),
    ]
    /// 안드로이드 ONE_DEVICE_NOTICE(웹 lib/constants)와 같은 첫 문장·끝 문장(2026-12-19 대조 A22). 가운데 「앱으로 로그인할 때 이 휴대폰
    /// 브라우저에 이미 로그인돼 있던 같은 계정은 함께 유지」는 넣지 않는다 — iOS 로그인 창은 임시 세션(prefersEphemeralWebBrowserSession)이라
    /// Safari 로그인과 쿠키를 나누지 않아 사실이 아니다(CommonBanners AuthLostText 주석과 같은 이유)
    nonisolated static let oneDeviceNotice = "한 계정은 한 기기에서 쓸 수 있어요. 다른 기기에서 새로 로그인하면 이전 기기는 로그아웃돼요."
}

/// 로그인 브라우저를 띄울 창 — 시작할 때(주 스레드) 정해 둔다.
final class AnchorProvider: NSObject, ASWebAuthenticationPresentationContextProviding {
    private let window: ASPresentationAnchor
    init(_ window: ASPresentationAnchor) { self.window = window }
    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor { window }
}
