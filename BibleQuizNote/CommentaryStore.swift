import CryptoKit
import Foundation

/// 해설 단말 저장본(2026-12-01, 안드로이드 CommentaryStore.kt 와 같은 규칙) — 이미 연 절의 해설을 계정별로 남겨
/// 다시 열 때 POST /api/deeper/commentary 를 생략한다.
///
/// 과금 규칙을 건드리지 않는 근거(lib/db/write/commentary-generation.ts unlockCommentary): 한 번 연 절은 feature_unlocks 가
/// 남아 다시 POST 해도 'unlocked' 로 즉시 통과한다 — 달란트·하루 한도·맛보기를 쓰지 않는다. 처음 여는 절은 그대로 POST 가 해제한다.
/// 저장본은 서버가 이 자격에 내용을 돌려준 뒤에만 쓰고, 다시 열 때도 GET /api/deeper/status 가 unlocked·cached 일 때만 쓴다
/// (DeeperModel). 아니라고 답하면 지운다.
///
/// 주인([owner]) = 자격 쿠키(bq_auth·bq_session) 값의 해시. 로그아웃·계정 전환·세션 폐기로 값이 바뀌면 다음 접근에서 통째로 지운다.
/// 로그아웃·탈퇴 성공 때는 바로 지운다(Auth.swift). Caches 아래라 백업되지 않는다. 30일 지난 저장본은 쓰지 않는다.
final class CommentaryStore {
    static let shared = CommentaryStore(directory: FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
        .appendingPathComponent("commentary-saved", isDirectory: true))

    static let maxEntries = 500
    static let ttl: TimeInterval = 30 * 24 * 60 * 60

    private let dir: URL?
    private let lock = NSLock()
    private let now: () -> Date

    init(directory: URL?, now: @escaping () -> Date = { Date() }) {
        self.dir = directory
        self.now = now
    }

    /// 지금 자격의 주인 이름. 자격 쿠키가 없으면 nil(저장하지 않는다). 쿠키 값은 해시로만 쓴다.
    static func owner(origin: URL, cookies: HTTPCookieStorage = .shared) -> String? {
        let creds = (cookies.cookies(for: origin) ?? [])
            .filter { $0.name == "bq_auth" || $0.name == "bq_session" }
            .map { $0.name + "\u{0}" + $0.value }
            .sorted()
        guard !creds.isEmpty else { return nil }
        let input = "content\n" + origin.absoluteString + "\n" + creds.joined(separator: "\n")
        return SHA256.hash(data: Data(input.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    private func file(_ verseId: Int) -> URL? { dir?.appendingPathComponent("v\(verseId).json") }

    /// 주인이 바뀌었으면 비우고 새 주인을 적는다. 쓸 수 없으면 false
    private func claim(_ owner: String) -> Bool {
        guard let dir else { return false }
        let ownerFile = dir.appendingPathComponent("owner")
        if let current = try? String(contentsOf: ownerFile, encoding: .utf8), current == owner { return true }
        let fm = FileManager.default
        try? fm.removeItem(at: dir)
        do {
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
            try owner.write(to: ownerFile, atomically: true, encoding: .utf8)
            return true
        } catch {
            return false
        }
    }

    func get(owner: String, verseId: Int) -> DeeperCommentary? {
        lock.lock(); defer { lock.unlock() }
        guard verseId > 0, claim(owner), let f = file(verseId) else { return nil }
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: f.path),
              let modified = attrs[.modificationDate] as? Date else { return nil }
        if now().timeIntervalSince(modified) > Self.ttl { try? FileManager.default.removeItem(at: f); return nil }
        guard let data = try? Data(contentsOf: f), let c = try? JSONDecoder().decode(DeeperCommentary.self, from: data), c.valid else {
            try? FileManager.default.removeItem(at: f); return nil
        }
        return c
    }

    func put(owner: String, verseId: Int, content: DeeperCommentary) {
        lock.lock(); defer { lock.unlock() }
        guard verseId > 0, content.valid, claim(owner), let f = file(verseId), let data = try? JSONEncoder().encode(content) else { return }
        guard (try? data.write(to: f, options: .atomic)) != nil else { return }
        try? FileManager.default.setAttributes([.modificationDate: now()], ofItemAtPath: f.path)
        trim()
    }

    func remove(owner: String, verseId: Int) {
        lock.lock(); defer { lock.unlock() }
        guard let dir, let f = file(verseId),
              (try? String(contentsOf: dir.appendingPathComponent("owner"), encoding: .utf8)) == owner else { return }
        try? FileManager.default.removeItem(at: f)
    }

    /// 이 자격으로 연 해설이 하나라도 남았는가 — 홈 「말씀 더 깊이」 한 줄 링크(말씀 순환 1-7)
    func hasAny(owner: String) -> Bool {
        lock.lock(); defer { lock.unlock() }
        guard let dir, (try? String(contentsOf: dir.appendingPathComponent("owner"), encoding: .utf8)) == owner,
              let files = try? FileManager.default.contentsOfDirectory(atPath: dir.path) else { return false }
        return files.contains { $0.hasSuffix(".json") }
    }

    func clear() {
        lock.lock(); defer { lock.unlock() }
        if let dir { try? FileManager.default.removeItem(at: dir) }
    }

    /// 넘치면 오래 안 쓴 것부터 지운다
    private func trim() {
        guard let dir, let files = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.contentModificationDateKey]) else { return }
        let entries = files.filter { $0.pathExtension == "json" }
        guard entries.count > Self.maxEntries else { return }
        let dated = entries.map { url -> (URL, Date) in
            (url, (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast)
        }.sorted { $0.1 < $1.1 }
        dated.prefix(entries.count - Self.maxEntries).forEach { try? FileManager.default.removeItem(at: $0.0) }
    }
}
