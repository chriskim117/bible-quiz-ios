import Foundation

/// 카카오톡 앱 로그인(iOS, 2026-12-07) — 안드로이드 KakaoTalkLogin.kt 와 같은 규칙. 설계 docs/mobile/KAKAO-TALK-LOGIN-20261206.md.
///
/// 브라우저 로그인 대신 카카오톡 → 앱으로 바로 돌아온다. 받은 액세스 토큰은 서버(POST /api/auth/app/kakao)에 한 번 보내고
/// 어디에도 저장·기록하지 않는다(SDK 토큰 저장소도 쓰지 않는다 — KakaoSdkSetup.NoStoreTokenManager).
/// 키가 없거나·서버 스위치(/api/features kakaoAppLogin)가 꺼졌거나·카카오톡이 없으면 지금의 브라우저 로그인으로 간다.
/// 카카오톡에서 취소하면 로그인 화면으로 돌아온다(브라우저로 넘기지 않는다). SDK 오류·서버 503 은 브라우저로 물러난다.
/// 이 파일은 순수 규칙만 둔다(KakaoTalkLoginTests 가 잠근다). SDK 호출은 KakaoTalkLoginBridge.swift.
enum KakaoTalkLogin {
    static let path = "/api/auth/app/kakao"
    static let featureName = "kakaoAppLogin"

    /// 카카오가 준 액세스 토큰 — 문자열화·dump 어디에도 값이 드러나지 않는다(안드로이드 Outcome.Token.toString 과 같은 뜻)
    struct Token: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
        let value: String
        var description: String { "Token(redacted)" }
        var debugDescription: String { description }
        var customMirror: Mirror { Mirror(self, children: [], displayStyle: .struct) }
    }

    enum Outcome: Equatable, CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
        case token(Token)
        case cancelled
        case failed

        static func == (a: Outcome, b: Outcome) -> Bool {
            switch (a, b) {
            case (.token(let x), .token(let y)): return x.value == y.value
            case (.cancelled, .cancelled), (.failed, .failed): return true
            default: return false
            }
        }
        var description: String {
            switch self {
            case .token: return "token(redacted)"
            case .cancelled: return "cancelled"
            case .failed: return "failed"
            }
        }
        var debugDescription: String { description }
        var customMirror: Mirror { Mirror(self, children: [], displayStyle: .enum) }
    }

    /// SDK 오류를 SDK 형 없이 옮긴 것 — 브리지가 SdkError 를 이 셋으로 나눈다
    enum SdkFailure: Equatable {
        /// 사용자가 카카오톡에서 취소(ClientFailed.Cancelled)
        case cancelled
        /// 동의 화면에서 거절(AuthFailed.AccessDenied) — 취소와 같이 로그인 화면으로
        case accessDenied
        /// 그 밖(카카오톡 실행 실패·토큰 교환 실패 등) → 브라우저로
        case other
    }

    /// 카카오톡 로그인을 써도 되는가 — 키·서버 스위치·카카오톡 설치 셋 다 참이어야 한다
    static func shouldUse(keyPresent: Bool, serverOn: Bool, talkInstalled: Bool) -> Bool {
        keyPresent && serverOn && talkInstalled
    }

    /// /api/features 의 kakaoAppLogin — 진짜 true 만 켜짐. 없으면(옛 서버)·문자열 "true"·숫자 1 은 꺼짐(FeatureFlags.parse 가 Bool 형만 받는다)
    static func serverOn(_ flags: [String: Bool]) -> Bool { flags[featureName] == true }
    static func serverOn(featuresJSON data: Data?) -> Bool {
        guard let data, let flags = FeatureFlags.parse(data) else { return false }
        return serverOn(flags)
    }

    /// SDK 콜백(토큰·오류)을 결과 하나로. 토큰이 비면 실패다
    static func outcome(accessToken: String?, failure: SdkFailure?) -> Outcome {
        if let failure {
            switch failure {
            case .cancelled, .accessDenied: return .cancelled
            case .other: return .failed
            }
        }
        guard let t = accessToken?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty else { return .failed }
        return .token(Token(value: t))
    }

    /// 서버로 보낼 본문 — next 는 앱 안 경로만(서버도 safeNextPath 로 한 번 더 거른다)
    static func body(_ token: Token, next: String?) -> [String: Any] {
        var b: [String: Any] = ["accessToken": token.value]
        if let next, next.hasPrefix("/"), !next.hasPrefix("//"), !next.hasPrefix("/\\") { b["next"] = next }
        return b
    }

    /// 카카오톡 로그인 실패 → 브라우저로 물러날 때 로그인 화면에 보이는 말(2026-12-19)
    static let fallbackNotice = "카카오톡 로그인이 되지 않아 브라우저로 이어서 로그인해요. " + relayHint
    /// 브라우저 카카오 로그인이 「접속 정보를 확인해 주세요」로 막히는 경우 — 카카오는 브라우저와 카카오톡의 접속 주소가 다르면 막는다
    static let relayHint = "「접속 정보를 확인해 주세요」가 나오면 iCloud 비공개 릴레이나 VPN 을 끄고 다시 시도해 주세요."

    /// 오류 모음(/api/client-error)에 남길 본문 — 사유는 영문·숫자·밑줄만, 60자까지(토큰·계정 정보가 끼지 않게)
    static func fallbackReport(reason: String) -> [String: Any] {
        ["message": "kakao_talk_login_fallback:" + sanitize(reason), "path": "/login", "clientHint": "ios-kakao-talk"]
    }
    static func sanitize(_ raw: String) -> String {
        var out = ""
        for u in raw.unicodeScalars where (u.isASCII && CharacterSet.alphanumerics.contains(u)) || u == "_" { out.unicodeScalars.append(u) }
        let s = String(out.prefix(60))
        return s.isEmpty ? "unknown" : s
    }

    /// 서버 답을 받은 뒤 — 성공과 409(차단·전환 한도, 브라우저로 가도 같은 결과)만 답의 path 로 끝내고,
    /// 토큰 거절(400: 키·앱 ID 어긋남 등)·403·429·서버 오류·네트워크는 브라우저 로그인으로 이어 간다(12-23, 안드로이드 browserAfter 와 같다)
    enum AfterServer: Equatable { case browser, finish }
    static func afterServer(_ r: ApiResult) -> AfterServer {
        switch r {
        case .ok: return .finish
        case .http(let status, _): return status == 409 ? .finish : .browser
        default: return .browser
        }
    }
}
