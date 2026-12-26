import Foundation

/// 서버 응답을 화면이 다루기 좋은 세 갈래로 나눈다(안드로이드 ApiResult 와 같은 뜻).
enum ApiResult {
    case ok(status: Int, data: Data)
    /// 서버가 답했지만 2xx 가 아니다. 본문이 JSON 이면 오류 문장({error, code})을 담는다.
    case http(status: Int, error: ApiError?)
    case network(message: String)
}

/// 버전 붙은 조회(2026-12-01, 안드로이드 VersionedGet 과 같다) — 폴링 응답의 ETag 를 다음 요청의 If-None-Match 로 보내고,
/// 같으면 서버가 304(본문 없음)를 준다. `.notModified` 면 부르는 쪽은 지금 상태를 그대로 둔다.
/// ApiResult 에 갈래를 더하지 않는다 — 그 switch 를 쓰는 곳 전부가 바뀐다.
enum VersionedGet {
    case fresh(ApiResult, etag: String?)
    case notModified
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
    /// 누구에게나 같은 공개 응답([publicCacheable]) 전용 — 쿠키 없이 보내고 서버 Cache-Control 대로 디스크에 둔다
    private let publicSession: URLSession
    private let userAgent: String
    /// 앱 표지 머리말 값 — 서버 lib/acquisition.ts platformOf 가 이것만 믿는다(UA 로 앱을 가리지 않는다, 2026-11-30)
    private let clientTag: String
    static let clientHeader = "x-bq-client"
    static func clientTag(version: String) -> String { "ios/\(version)" }
    private let warmPath: String?
    /// 지금 고른 모임 — 모든 요청에 x-bq-group 으로 싣는다(안드로이드 ApiClient.kt request() 의 GroupSelection.id, 2026-12-09 G2→G3).
    /// 퀴즈 암송(POST /api/recitation)·출석 같은 모임 밖 화면의 요청도 서버가 고른 모임으로 셈한다. 시험은 바꿔 끼운다
    var selectedGroup: () -> String? = { GroupSelection.id }
    /// 진행 중인 세션 굽기 하나를 모두가 나눠 기다린다(R3 P1-2) — 자물쇠는 Task 참조만 지키고 await 를 감싸지 않는다
    private let warmLock = NSLock()
    private var warming: Task<Void, Never>?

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
        // 사용자별 응답은 캐시를 읽지도(아래 정책) 쓰지도(urlCache=nil) 않는다 — 기본 URLCache.shared 는 private 응답
        // (예: 회원 스토리 카드 「private, max-age=300」 — 내 초대 코드가 든다)을 디스크에 남기고, 계정을 바꿔도 키(주소)가 같다(2026-12-01)
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.urlCache = nil
        self.session = session ?? URLSession(configuration: config)
        if let session {
            self.publicSession = session
        } else {
            let pub = URLSessionConfiguration.default
            // 공개 응답은 사람에 따라 다르지 않다 — 쿠키를 싣지도 받지도 않는다(캐시된 응답이 다른 계정에 가도 같은 내용)
            pub.httpCookieStorage = nil
            pub.httpShouldSetCookies = false
            pub.httpCookieAcceptPolicy = .never
            pub.timeoutIntervalForRequest = 20
            pub.requestCachePolicy = .useProtocolCachePolicy
            pub.urlCache = ApiClient.publicCache
            self.publicSession = URLSession(configuration: pub)
        }
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
        self.userAgent = "BibleQuizNote-iOS/\(version)"
        self.clientTag = ApiClient.clientTag(version: version)
        self.warmPath = warmPath
    }

    private var hasSession: Bool {
        (HTTPCookieStorage.shared.cookies(for: origin) ?? []).contains { $0.name == Self.sessionCookie }
    }

    /// 쿠키가 없으면 문서 하나를 받아 세션을 굽는다. 실패는 조용히 — 본 요청이 제 오류를 낸다.
    /// 첫 실행에는 여러 요청이 한꺼번에 오는데, 서버(proxy.ts)는 쿠키 없는 문서 요청마다 새 bq_session 을 굽는다 — 굽기를 하나만
    /// 띄우고 나머지는 그것을 기다린다(안드로이드 ApiClient.kt warmLock 과 같은 뜻). 끝난 뒤 쿠키가 생겼는지는 본 요청이 다시 본다.
    func ensureSession() async {
        guard let path = warmPath, !hasSession else { return }
        await warmTask(path).value
    }

    /// 지금 굽고 있으면 그 Task, 아니면 새로 띄운 Task — 동시에 불러도 하나다
    private func warmTask(_ path: String) -> Task<Void, Never> {
        warmLock.lock()
        defer { warmLock.unlock() }
        if let running = warming { return running }
        var req = URLRequest(url: origin.appendingPathComponent(String(path.dropFirst())))
        req.setValue("text/html", forHTTPHeaderField: "Accept")
        req.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        req.setValue(clientTag, forHTTPHeaderField: ApiClient.clientHeader)
        let session = self.session
        let warm = req
        let task = Task<Void, Never> { [weak self] in
            _ = try? await session.data(for: warm)
            self?.warmFinished()
        }
        warming = task
        return task
    }

    private func warmFinished() {
        warmLock.lock()
        warming = nil
        warmLock.unlock()
    }

    func get(_ path: String) async -> ApiResult {
        #if DEBUG
        // 화면 시험 전용 대역(-uiFixture member) — 출시 빌드에는 없다(UIFixture.swift)
        if let canned = UIFixture.get(path) { return .ok(status: 200, data: canned) }
        #endif
        if Self.publicCacheable(path) { return await sendPublic(request(path, method: "GET")) }
        return await send(request(path, method: "GET"))
    }

    /// 공개 응답 디스크 캐시 50MB(2026-12-01) — 성경 장·책 목록·도움말을 다시 열 때 서버 요청이 없다(서버가 준 max-age 동안).
    /// 앱 Caches 아래 전용 폴더라 백업되지 않고, 시스템이 비워도 다시 받으면 된다.
    static let publicCache: URLCache = {
        let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?.appendingPathComponent("bq-public-http", isDirectory: true)
        return URLCache(memoryCapacity: 4 * 1024 * 1024, diskCapacity: 50 * 1024 * 1024, directory: dir)
    }()

    /// 서버가 `public` Cache-Control 을 주는 GET 만(실측 2026-12-01: /api/bible/1/1·/api/bible/books·/api/books 「public, max-age=3600」,
    /// /api/help 「public, max-age=300」). 그 밖 경로(/api/seasons 「private, max-age=300」 — 날짜로 바뀌어 기기에서만, 사용자별 /api 「private, no-store」)는 여기 넣지 않는다.
    /// 대역(parallel)·쿼리 붙은 장은 private 이라 빠진다.
    static func publicCacheable(_ path: String) -> Bool {
        path == "/api/bible/books" || path == "/api/books" || path == "/api/help" ||
            path.range(of: #"^/api/bible/[0-9]{1,3}/[0-9]{1,3}$"#, options: .regularExpression) != nil
    }

    private func sendPublic(_ req: URLRequest) async -> ApiResult {
        do {
            let (data, response) = try await publicSession.data(for: req)
            let http = response as? HTTPURLResponse
            let status = http?.statusCode ?? 0
            // 서버가 public 이라고 하지 않은 응답은 남기지 않는다(경로 목록이 서버와 어긋나도 private 응답이 디스크에 머물지 않게)
            let control = (http?.value(forHTTPHeaderField: "Cache-Control") ?? "").lowercased()
            if !control.contains("public") || control.contains("no-store") || control.contains("private") {
                ApiClient.publicCache.removeCachedResponse(for: req)
            }
            if (200..<300).contains(status) { return .ok(status: status, data: data) }
            return .http(status: status, error: try? JSONDecoder().decode(ApiError.self, from: data))
        } catch {
            return .network(message: NetworkMessages.of(error))
        }
    }

    func postJSON(_ path: String, _ body: [String: Any]) async -> ApiResult {
        #if DEBUG
        // 화면 시험 전용 대역(-uiFixture member) — 출시 빌드에는 없다(UIFixture.swift)
        if let canned = UIFixture.post(path) { return .ok(status: 200, data: canned) }
        #endif
        return await sendJSON(path, method: "POST", body)
    }

    /// PUT — 알림 설정(/api/notify/daily-quiz·/api/notify/kinds) 저장. 안드로이드 ApiClient.putJson 과 같다.
    func putJSON(_ path: String, _ body: [String: Any]) async -> ApiResult {
        await sendJSON(path, method: "PUT", body)
    }

    private func sendJSON(_ path: String, method: String, _ body: [String: Any]) async -> ApiResult {
        var req = request(path, method: method)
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
        if let group = selectedGroup(), GroupSelection.valid(group) { req.setValue(group, forHTTPHeaderField: GroupSelection.header) }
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
