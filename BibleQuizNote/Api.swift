import Foundation

/// 서버 응답을 화면이 다루기 좋은 세 갈래로 나눈다(안드로이드 ApiResult 와 같은 뜻).
enum ApiResult {
    case ok(status: Int, data: Data)
    /// 서버가 답했지만 2xx 가 아니다. 본문이 JSON 이면 오류 문장({error, code})을 담는다.
    case http(status: Int, error: ApiError?)
    case network(message: String)
}

struct ApiError: Decodable, Equatable {
    var error: String?
    var code: String?
    /** 로그인 교환 실패의 돌아갈 경로(/login?error=…) */
    var path: String?
}

/// 네트워크 실패를 사용자 문장으로. 답이 늦은 것과 연결이 없는 것은 다른 일이다(안드로이드 NetworkMessages).
enum NetworkMessages {
    static let offline = "인터넷에 연결되어 있지 않아요. 연결을 확인하고 다시 시도해 주세요."
    static let slow = "서버 응답이 늦어지고 있어요. 잠시 후 다시 시도해 주세요."

    static func of(_ error: Error) -> String {
        if let e = error as? URLError, e.code == .timedOut { return slow }
        return offline
    }
}

/// 앱 호스트(play.biblequiznote.com) API 호출. 안드로이드 ApiClient 와 같은 조건을 맞춘다:
/// - Origin 을 앱 호스트로 — 같은 출처 검사(lib/same-origin.ts)를 거는 POST 가 있다
/// - JSON 본문은 application/json
/// - 게스트 세션 쿠키(bq_session)는 문서 요청에서만 구워진다(proxy.ts) → 없으면 /offline 문서를 먼저 받는다
/// - 쿠키는 HTTPCookieStorage.shared 에 세션 쿠키로만 두고 만료·값은 Keychain 에 둔다(SessionCookieVault) — 앱을 다시 열어도 같은 손님이다
final class ApiClient {
    static let sessionCookie = "bq_session"

    let origin: URL
    private let session: URLSession
    private let userAgent: String
    /// 앱 표지 머리말 값 — 서버 lib/acquisition.ts platformOf 가 이것만 믿는다(UA 로 앱을 가리지 않는다, 2026-11-30)
    private let clientTag: String
    static let clientHeader = "x-bq-client"
    static func clientTag(version: String) -> String { "ios/\(version)" }
    private let warmPath: String?
    private let warmLock = NSLock()

    static let shared: ApiClient = {
        let raw = Bundle.main.object(forInfoDictionaryKey: "BQApiOrigin") as? String ?? "https://play.biblequiznote.com"
        let origin = URL(string: raw)!
        // 세션 쿠키는 Keychain 에서 되살리고 쿠키 파일에는 남기지 않는다(SessionCookieVault, SEC-20261128 ④)
        SessionCookieVault.shared.start(origin: origin)
        return ApiClient(origin: origin)
    }()

    init(origin: URL, session: URLSession? = nil, warmPath: String? = "/offline") {
        self.origin = origin
        let config = URLSessionConfiguration.default
        config.httpCookieStorage = HTTPCookieStorage.shared
        config.httpShouldSetCookies = true
        config.httpCookieAcceptPolicy = .always
        config.timeoutIntervalForRequest = 20
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        self.session = session ?? URLSession(configuration: config)
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
        self.userAgent = "BibleQuizNote-iOS/\(version)"
        self.clientTag = ApiClient.clientTag(version: version)
        self.warmPath = warmPath
    }

    private var hasSession: Bool {
        (HTTPCookieStorage.shared.cookies(for: origin) ?? []).contains { $0.name == Self.sessionCookie }
    }

    /// 쿠키가 없으면 문서 하나를 받아 세션을 굽는다. 실패는 조용히 — 본 요청이 제 오류를 낸다.
    func ensureSession() async {
        guard let path = warmPath, !hasSession else { return }
        var req = URLRequest(url: origin.appendingPathComponent(String(path.dropFirst())))
        req.setValue("text/html", forHTTPHeaderField: "Accept")
        req.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        req.setValue(clientTag, forHTTPHeaderField: ApiClient.clientHeader)
        _ = try? await session.data(for: req)
    }

    func get(_ path: String) async -> ApiResult {
        await send(request(path, method: "GET"))
    }

    func postJSON(_ path: String, _ body: [String: Any]) async -> ApiResult {
        var req = request(path, method: "POST")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try? JSONSerialization.data(withJSONObject: body)
        return await send(req)
    }

    func request(_ path: String, method: String) -> URLRequest {
        precondition(path.hasPrefix("/") && !path.hasPrefix("//"), "앱 호스트 경로만 부른다: \(path)")
        let url = URL(string: origin.absoluteString + path)!
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.setValue(origin.absoluteString, forHTTPHeaderField: "Origin")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        req.setValue(clientTag, forHTTPHeaderField: ApiClient.clientHeader)
        return req
    }

    private func send(_ req: URLRequest) async -> ApiResult {
        await ensureSession()
        do {
            let (data, response) = try await session.data(for: req)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            if (200..<300).contains(status) { return .ok(status: status, data: data) }
            return .http(status: status, error: try? JSONDecoder().decode(ApiError.self, from: data))
        } catch {
            return .network(message: NetworkMessages.of(error))
        }
    }

    static func decode<T: Decodable>(_ type: T.Type, _ data: Data) -> T? {
        try? JSONDecoder().decode(type, from: data)
    }
}
