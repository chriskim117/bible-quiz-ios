import Foundation

// 앱 문구 바꾸기(2026-12-29, 약속 docs/SERVER-DRIVEN-APP-CONTRACT.md §5 · 서버 lib/app-copy.ts · 안드로이드 AppCopy.kt 와 같은 규칙).
// 바꿀 수 있는 글을 bqCopy("원문") 으로 감싼다 — 서버가 준 글이 있으면 그것, 없으면 원문. 화면은 다음에 그릴 때 새 글을 쓴다.
// 괄호 안에는 문자열 리터럴 하나만 둔다(끼움 글 금지) — 바꿀 수 있는 글 목록을 scripts/build-app-copy-catalog.mjs 가 소스에서 뽑는다.
// 결제·약관·개인정보 글과, 비교에 쓰는 글은 감싸지 않는다.

func bqCopy(_ source: String) -> String { AppCopyBook.shared.text(source) }

enum AppCopyRules {
    struct Book: Equatable {
        var copy: [String: String] = [:]
        var numbers: [String: Int] = [:]
    }

    /// 자리표 이름 묶음 — `{n}` 꼴
    static func slots(_ s: String) -> [String] {
        guard let re = try? NSRegularExpression(pattern: #"\{([A-Za-z][A-Za-z0-9]*)\}"#) else { return [] }
        let ns = s as NSString
        return re.matches(in: s, range: NSRange(location: 0, length: ns.length)).map { ns.substring(with: $0.range(at: 1)) }.sorted()
    }

    /// 1~300자이고 자리표가 원문과 같은가(길이는 서버와 같은 셈 — UTF-16)
    static func accepts(source: String, text: String) -> Bool {
        (1...300).contains(text.utf16.count) && !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && slots(source) == slots(text)
    }

    /// 응답 → 글·숫자. 모양이 틀리면 nil(마지막 것을 지킨다), 틀린 글·숫자는 그것만 버린다
    static func parse(_ data: Data) -> Book? {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let copy = obj["copy"] as? [String: Any] else { return nil }
        var book = Book()
        for (source, raw) in copy {
            if let text = raw as? String, accepts(source: source, text: text) { book.copy[source] = text }
        }
        for (name, raw) in (obj["numbers"] as? [String: Any]) ?? [:] {
            if let n = AppHomeRules.integer(raw), n > 0 { book.numbers[name] = n }
        }
        return book
    }
}

/// 지금 쓰는 글 — 어느 스레드에서 물어도 되게 잠금으로 지킨다(문구는 화면 밖의 순수 함수에서도 부른다)
final class AppCopyBook: @unchecked Sendable {
    static let shared = AppCopyBook(store: .standard)
    static let storeKey = "appCopy.body"

    private let lock = NSLock()
    private let store: UserDefaults
    private var book: AppCopyRules.Book

    init(store: UserDefaults) {
        self.store = store
        book = AppCopy.unitTesting && store === UserDefaults.standard ? AppCopyRules.Book()
            : store.data(forKey: Self.storeKey).flatMap(AppCopyRules.parse) ?? AppCopyRules.Book()
    }

    func text(_ source: String) -> String {
        lock.lock()
        defer { lock.unlock() }
        return book.copy[source] ?? source
    }

    func number(_ name: String) -> Int? {
        lock.lock()
        defer { lock.unlock() }
        return book.numbers[name]
    }

    /// 읽은 응답을 적용하고 기기에 남긴다. 모양이 틀리면 false — 아무것도 바꾸지 않는다
    @discardableResult
    func accept(_ data: Data) -> Bool {
        guard let next = AppCopyRules.parse(data) else { return false }
        lock.lock()
        book = next
        lock.unlock()
        store.set(data, forKey: Self.storeKey)
        return true
    }
}

@MainActor
final class AppCopy {
    static let shared = AppCopy()
    static let path = "/api/app-copy"
    /// 단위 시험 중인가 — 시험은 앱에 든 원문을 잰다. 운영에서 바꾼 글이 섞이면 시험이 까닭 없이 떨어진다
    nonisolated static let unitTesting = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil

    private let api: ApiClient
    private var readAt: Date?
    private var inflight: Task<Void, Never>?

    init(api: ApiClient = .shared) { self.api = api }

    /// AppSwitches.refresh 와 같은 규칙 — 60초 안에 읽었으면 건너뛰고, 실패는 기억하지 않는다
    func refresh() async {
        if Self.unitTesting { return }
        if let at = readAt, Date().timeIntervalSince(at) < AppSwitches.ttl { return }
        if let running = inflight { await running.value; return }
        let task = Task { [api] in
            if case .ok(_, let data) = await api.get(Self.path), AppCopyBook.shared.accept(data) { self.readAt = Date() }
        }
        inflight = task
        await task.value
        inflight = nil
    }
}
