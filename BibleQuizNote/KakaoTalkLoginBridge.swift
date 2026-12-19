import UIKit
import KakaoSDKCommon
import KakaoSDKAuth
import KakaoSDKUser

// 카카오 SDK(2.30.0) 의 로그인 몫 — 규칙은 KakaoTalkLogin.swift. SwiftUI 를 들이지 않는다(SDK 이름과 겹친다, KakaoShareBridge 와 같은 이유).

/// 카카오 SDK 초기화 — 공유·로그인이 같이 쓴다. 키가 비면 SDK 를 깨우지 않는다(안드로이드 KakaoSdkInit).
@MainActor
enum KakaoSdkSetup {
    private(set) static var initializedKey: String?

    static func ensure(_ key: String) -> Bool {
        guard !key.isEmpty else { return false }
        if initializedKey != key {
            KakaoSDK.initSDK(appKey: key)
            // 카카오 토큰을 기기에 남기지 않는다 — SDK 기본 저장소(UserDefaults) 대신 아무것도 담지 않는 저장소
            Auth.shared.setTokenManager(NoStoreTokenManager())
            initializedKey = key
        }
        return true
    }

    /// SDK 가 로그인 뒤 토큰을 넣는 자리. 받아도 버린다 — 앱은 토큰을 서버에 한 번 보낼 뿐 SDK 로 카카오 API 를 부르지 않는다
    final class NoStoreTokenManager: TokenManagable {
        func setToken(_ token: OAuthToken?) {}
        func getToken() -> OAuthToken? { nil }
        func deleteToken() {}
    }
}

@MainActor
enum KakaoTalkLoginBridge {
    /// 카카오톡 로그인 확인 주소 — SDK UserApi.isKakaoTalkLoginAvailable() 과 같은 값(kakaokompassauth://authorize).
    /// 2.30.0 에서 그 함수가 폐기 예고(deprecated)라 같은 확인을 여기서 한다. LSApplicationQueriesSchemes 에 kakaokompassauth 가 있어야 참이 나온다.
    nonisolated static let talkAuthProbe = "kakaokompassauth://authorize"

    private static var pending: CheckedContinuation<KakaoTalkLogin.Outcome, Never>?
    /// 마지막 실패의 종류 이름(예: client_NotSupported·auth_Misconfigured·no_token) — 기록용, 토큰·메시지 원문은 담지 않는다
    private(set) static var lastFailure: String?
    /// 카카오톡에서 돌아오는 주소(kakao{키}://oauth)를 받았는가 — 받았으면 SDK 가 토큰을 교환하는 중이라 기다린다
    private static var redirected = false
    private static var leftApp = false
    /// 시도 번호 — 앞 시도의 대기 타이머가 다음 시도를 끝내지 않게
    private static var attempt = 0
    private static var observers: [NSObjectProtocol] = []

    /// 키가 있고 카카오톡으로 로그인할 수 있는가
    static func talkInstalled(key: String) -> Bool {
        guard !key.isEmpty, let probe = URL(string: talkAuthProbe) else { return false }
        return UIApplication.shared.canOpenURL(probe)
    }

    static func login(key: String) async -> KakaoTalkLogin.Outcome {
        guard pending == nil, KakaoSdkSetup.ensure(key) else { return .failed }
        return await withCheckedContinuation { (cont: CheckedContinuation<KakaoTalkLogin.Outcome, Never>) in
            pending = cont
            attempt += 1
            redirected = false
            leftApp = false
            watchReturn()
            let mine = attempt
            lastFailure = nil
            UserApi.shared.loginWithKakaoTalk { token, error in
                // 토큰은 이 클로저와 finish 사이에서만 산다 — 기록하지 않는다
                let access = token?.accessToken
                let failure = error.map(classify)
                let code = error.map(failureCode) ?? (access == nil ? "no_token" : nil)
                Task { @MainActor in
                    if attempt == mine { lastFailure = code; finish(KakaoTalkLogin.outcome(accessToken: access, failure: failure)) }
                }
            }
        }
    }

    /// onOpenURL 의 맨 앞 — 카카오톡 로그인에서 돌아온 주소면 SDK 에 넘기고 true. 키가 없거나 SDK 를 깨운 적이 없으면 보지 않는다
    /// (SDK 의 redirectUri() 는 초기화 전에 부르면 멈춘다).
    static func handleOpenUrl(_ url: URL) -> Bool {
        guard KakaoSdkSetup.initializedKey != nil, url.host == "oauth", AuthApi.isKakaoTalkLoginUrl(url) else { return false }
        if pending != nil { redirected = true }
        return AuthController.handleOpenUrl(url: url)
    }

    /// SDK 오류의 종류 이름만 — 「client_…」「auth_…」「api_…」. 원문 메시지는 값이 섞일 수 있어 쓰지 않는다
    nonisolated static func failureCode(_ error: Error) -> String {
        guard let e = error as? SdkError else { return "non_sdk" }
        if e.isClientFailed { return "client_\(e.getClientError().reason)" }
        if e.isAuthFailed { return "auth_\(e.getAuthError().reason)" }
        if e.isApiFailed { return "api_\(e.getApiError().reason)" }
        return "sdk_other"
    }

    nonisolated static func classify(_ error: Error) -> KakaoTalkLogin.SdkFailure {
        guard let e = error as? SdkError else { return .other }
        if e.isClientFailed, e.getClientError().reason == .Cancelled { return .cancelled }
        if e.isAuthFailed, e.getAuthError().reason == .AccessDenied { return .accessDenied }
        return .other
    }

    private static func finish(_ outcome: KakaoTalkLogin.Outcome) {
        guard let cont = pending else { return }
        pending = nil
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
        cont.resume(returning: outcome)
    }

    /// 카카오톡으로 갔다가 돌아오는 주소 없이 앱으로 돌아오면(카카오톡을 그냥 닫음·앱 전환) SDK 콜백이 오지 않는다.
    /// 그때는 잠시 기다린 뒤 취소로 끝낸다 — 단추가 「확인하고 있어요…」에 멈춰 있지 않게.
    private static func watchReturn() {
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { _ in
            Task { @MainActor in leftApp = true }
        })
        observers.append(center.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { _ in
            Task { @MainActor in
                guard leftApp, pending != nil else { return }
                let mine = attempt
                try? await Task.sleep(nanoseconds: 2_500_000_000)
                if attempt == mine, pending != nil, !redirected { finish(.cancelled) }
            }
        })
    }
}
