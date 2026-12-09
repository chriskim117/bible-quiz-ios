import Foundation
import Security
import UIKit

/// 로그인·손님 세션 쿠키(bq_auth·bq_session 등)를 쿠키 파일(Library/Cookies — 기기 백업에 실린다)이 아니라
/// Keychain(kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly — 이 기기에서만, 백업·이전으로 옮겨지지 않는다)에 둔다(SEC-20261128 ④).
///
/// 방법: HTTPCookieStorage.shared 에는 만료 없는 세션 쿠키로만 둔다(세션 쿠키는 디스크에 쓰이지 않는다). 서버가 준 만료와 값은
/// Keychain 에 두고 앱을 열 때 되살린다. 쿠키가 바뀔 때마다(NSHTTPCookieManagerCookiesChanged) 다시 맞추므로
/// ApiClient·GroupApi·GardenNet·PushSettings 처럼 HTTPCookieStorage.shared 를 쓰는 모든 요청이 그대로 같은 세션을 쓴다.
/// 덧붙여 Library/Cookies 폴더를 백업에서 뺀다(이전 판이 남긴 파일·전환 순간의 잔여분).
/// 위젯(TodayVerseWidget)은 쿠키를 쓰지 않아 접근 그룹을 두지 않는다.
struct VaultCookie: Codable, Equatable {
    var name: String
    var value: String
    var domain: String
    var path: String
    /// 서버가 준 만료(1970 기준 초)
    var expires: Double
    var secure: Bool
    var httpOnly: Bool
    var sameSite: String?

    var key: String { "\(name)|\(domain)|\(path)" }
}

/// 저장소에서 읽은 쿠키 한 개(만료가 없으면 세션 쿠키). 순수 규칙 시험용으로 HTTPCookie 와 떼어 둔다.
struct SeenCookie: Equatable {
    var name: String
    var value: String
    var domain: String
    var path: String
    var expires: Double?
    var secure: Bool
    var httpOnly: Bool
    var sameSite: String?

    var key: String { "\(name)|\(domain)|\(path)" }
}

enum CookieVaultRules {
    /// 우리 호스트의 쿠키인가 — 도메인이 그 호스트이거나 그 상위(".biblequiznote.com")
    static func belongs(domain: String, host: String) -> Bool {
        let d = domain.hasPrefix(".") ? String(domain.dropFirst()) : domain
        return !d.isEmpty && (host == d || host.hasSuffix("." + d))
    }

    /// 지금 저장소의 쿠키와 Keychain 기록을 맞춘다. 돌려주는 것: 새 기록, 세션 쿠키로 바꿔 넣을 것.
    /// - 만료가 있는 쿠키(서버가 방금 구웠다·옛 판이 디스크에 남겼다): 기록에 넣고 저장소에서는 세션 쿠키로 바꾼다
    /// - 세션 쿠키인데 기록에 있다(우리가 바꿔 넣었다): 기록의 만료를 지키고 값·속성은 저장소 것으로
    /// - 기록에 있는데 저장소에 없다: 서버가 지웠다(Max-Age=0·로그아웃) → 기록에서 뺀다
    /// - 만료가 지났다 → 뺀다. 원래부터 세션 쿠키인 것은 기록하지 않는다(앱을 닫으면 사라지는 것이 맞다)
    static func reconcile(stored: [VaultCookie], current: [SeenCookie], now: Double) -> (records: [VaultCookie], convert: [VaultCookie]) {
        let old = Dictionary(stored.map { ($0.key, $0) }, uniquingKeysWith: { a, _ in a })
        var records: [VaultCookie] = []
        var convert: [VaultCookie] = []
        for c in current {
            if let exp = c.expires {
                guard exp > now else { continue }
                let r = VaultCookie(name: c.name, value: c.value, domain: c.domain, path: c.path, expires: exp, secure: c.secure, httpOnly: c.httpOnly, sameSite: c.sameSite)
                records.append(r)
                convert.append(r)
            } else if var r = old[c.key], r.expires > now {
                r.value = c.value; r.secure = c.secure; r.httpOnly = c.httpOnly; r.sameSite = c.sameSite
                records.append(r)
            }
        }
        return (records, convert)
    }

    /// 앱을 열 때 되살릴 것 — 만료 전인 기록만
    static func restorable(_ stored: [VaultCookie], now: Double) -> [VaultCookie] {
        stored.filter { $0.expires > now }
    }

    /// Keychain 을 늦게 읽었을 때(첫 잠금 해제 전에 앱이 떴다, R3 P2-1) 저장소에 덮어쓸 기록 — 같은 이름의 쿠키가 그 사이 새로 생겼어도
    /// 기록이 이긴다(로그인·쌓인 손님 기록은 기록 쪽에 있다). 그 사이 생긴 다른 이름의 쿠키는 건드리지 않는다(돌려주는 목록에 없다).
    /// 돌려주는 것 중 지금 값과 다른 것이 있으면 세션이 바뀐 것이다 — 부르는 쪽이 화면 상태를 다시 읽게 알린다.
    static func lateRestore(stored: [VaultCookie], current: [SeenCookie], now: Double) -> (restore: [VaultCookie], replaced: Bool) {
        let live = restorable(stored, now: now)
        let byKey = Dictionary(current.map { ($0.key, $0.value) }, uniquingKeysWith: { a, _ in a })
        let replaced = live.contains { r in byKey[r.key].map { $0 != r.value } ?? false }
        return (live, replaced)
    }

    /// 저장소에 넣을 세션 쿠키 속성(만료 없음 → 디스크에 쓰이지 않는다)
    static func sessionProperties(_ r: VaultCookie) -> [HTTPCookiePropertyKey: Any] {
        var p: [HTTPCookiePropertyKey: Any] = [.name: r.name, .value: r.value, .domain: r.domain, .path: r.path, .discard: "TRUE"]
        if r.secure { p[.secure] = "TRUE" }
        if r.httpOnly { p[HTTPCookiePropertyKey("HttpOnly")] = "TRUE" }
        if let s = r.sameSite { p[.sameSitePolicy] = s }
        return p
    }
}

final class SessionCookieVault {
    static let shared = SessionCookieVault()

    private let service = "com.biblequiznote.app.session-cookies"
    private let queue = DispatchQueue(label: "com.biblequiznote.cookie-vault")
    private let storage = HTTPCookieStorage.shared
    private var host: String = ""
    private var started = false
    /// Keychain 을 읽었다(첫 잠금 해제 전에는 못 읽는다). 읽기 전에는 기록을 덮어쓰지 않는다 — 비어 보여도 지우면 안 된다
    private var loaded = false
    private var stored: [VaultCookie] = []
    private var observer: NSObjectProtocol?
    private var unlockObserver: NSObjectProtocol?

    /// 첫 요청 전에 부른다(BibleQuizNoteApp.init·ApiClient.shared). 여러 번 불러도 한 번만 돈다.
    func start(origin: URL) {
        let first: Bool = queue.sync {
            guard !started else { return false }
            started = true
            host = origin.host ?? ""
            excludeCookieFileFromBackup()
            loadAndRestore()
            reconcile()
            return true
        }
        guard first else { return }
        observer = NotificationCenter.default.addObserver(forName: .NSHTTPCookieManagerCookiesChanged, object: storage, queue: nil) { [weak self] _ in
            self?.queue.async { self?.reconcile() }
        }
        // 첫 잠금 해제 전에 떴으면 Keychain 을 못 읽었다 — 풀리는 순간 바로 되살린다(쿠키가 바뀔 때까지 기다리지 않는다, R3 P2-1)
        unlockObserver = NotificationCenter.default.addObserver(forName: UIApplication.protectedDataDidBecomeAvailableNotification, object: nil, queue: nil) { [weak self] _ in
            self?.queue.async { self?.reconcile() }
        }
    }

    /// 늦게 되살린 기록이 그 사이 생긴 세션을 바꿨다 — 계정 상태를 다시 읽는다(AuthModel 이 구독한다)
    static let sessionReplaced = Notification.Name("bq.sessionCookieReplaced")

    // MARK: 저장소 ↔ Keychain (queue 안에서만)

    private func loadAndRestore() {
        guard let records = readKeychain() else { return }
        let late = started && !loaded && !(storage.cookies ?? []).filter { CookieVaultRules.belongs(domain: $0.domain, host: host) }.isEmpty
        loaded = true
        stored = records
        let now = Date().timeIntervalSince1970
        let current = (storage.cookies ?? []).filter { CookieVaultRules.belongs(domain: $0.domain, host: host) }
            .map { SeenCookie(name: $0.name, value: $0.value, domain: $0.domain, path: $0.path, expires: nil, secure: $0.isSecure, httpOnly: $0.isHTTPOnly, sameSite: nil) }
        let plan = CookieVaultRules.lateRestore(stored: records, current: current, now: now)
        for r in plan.restore {
            if let c = HTTPCookie(properties: CookieVaultRules.sessionProperties(r)) { storage.setCookie(c) }
        }
        if late && plan.replaced {
            DispatchQueue.main.async { NotificationCenter.default.post(name: SessionCookieVault.sessionReplaced, object: nil) }
        }
    }

    private func reconcile() {
        if !loaded { loadAndRestore() }
        guard loaded, !host.isEmpty else { return }
        let ours = (storage.cookies ?? []).filter { CookieVaultRules.belongs(domain: $0.domain, host: host) }
        let seen = ours.map { c in
            SeenCookie(name: c.name, value: c.value, domain: c.domain, path: c.path,
                       expires: c.isSessionOnly ? nil : c.expiresDate?.timeIntervalSince1970,
                       secure: c.isSecure, httpOnly: c.isHTTPOnly, sameSite: c.sameSitePolicy?.rawValue)
        }
        let result = CookieVaultRules.reconcile(stored: stored, current: seen, now: Date().timeIntervalSince1970)
        if result.records != stored {
            // 쓰기에 실패하면 디스크 쿠키로 바꾸지 않는다 — 세션을 잃지 않는 쪽을 고른다
            guard writeKeychain(result.records) else { return }
            stored = result.records
        }
        for r in result.convert {
            if let c = HTTPCookie(properties: CookieVaultRules.sessionProperties(r)) { storage.setCookie(c) }
        }
    }

    private func excludeCookieFileFromBackup() {
        guard var dir = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask).first?.appendingPathComponent("Cookies", isDirectory: true) else { return }
        if !FileManager.default.fileExists(atPath: dir.path) {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? dir.setResourceValues(values)
    }

    // MARK: Keychain

    private var baseQuery: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: host]
    }

    /// 기록. 없으면 빈 배열, 읽을 수 없으면(잠금 해제 전 등) nil
    private func readKeychain() -> [VaultCookie]? {
        var q = baseQuery
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: CFTypeRef?
        let status = SecItemCopyMatching(q as CFDictionary, &out)
        if status == errSecItemNotFound { return [] }
        guard status == errSecSuccess, let data = out as? Data else { return nil }
        return (try? JSONDecoder().decode([VaultCookie].self, from: data)) ?? []
    }

    private func writeKeychain(_ records: [VaultCookie]) -> Bool {
        if records.isEmpty {
            let status = SecItemDelete(baseQuery as CFDictionary)
            return status == errSecSuccess || status == errSecItemNotFound
        }
        guard let data = try? JSONEncoder().encode(records) else { return false }
        let attrs: [String: Any] = [kSecValueData as String: data, kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]
        let status = SecItemUpdate(baseQuery as CFDictionary, attrs as CFDictionary)
        if status == errSecSuccess { return true }
        guard status == errSecItemNotFound else { return false }
        var add = baseQuery
        add.merge(attrs) { _, new in new }
        return SecItemAdd(add as CFDictionary, nil) == errSecSuccess
    }
}
