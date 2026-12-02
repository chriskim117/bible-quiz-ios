import Foundation

/// 화면의 마지막 서버 응답을 계정별로 단말에 둔다 — 먼저 보여 주고 곧바로 새로 받는다(2026-12-02, 모임 진입 지연).
/// 안드로이드 ScreenSnapshotStore.kt 와 같은 규칙. 저장본은 응답을 기다리는 동안 보일 그림일 뿐이고, 화면은 언제나 서버에 다시 묻는다.
/// 주인 = CommentaryStore.owner(자격 쿠키 해시) — 바뀌면 통째로 지운다. 로그아웃·탈퇴 때도 지운다(Auth.swift). Caches 아래라 백업되지 않는다.
final class ScreenSnapshotStore {
    static let shared = ScreenSnapshotStore(directory: FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
        .appendingPathComponent("screen-snapshots", isDirectory: true))

    static let maxEntries = 20
    static let maxBytes = 256 * 1024
    static let ttl: TimeInterval = 14 * 24 * 60 * 60

    private let dir: URL?
    private let lock = NSLock()
    private let now: () -> Date

    init(directory: URL?, now: @escaping () -> Date = { Date() }) {
        self.dir = directory
        self.now = now
    }

    private func file(_ key: String) -> URL? {
        let safe = String(key.filter { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }.prefix(80))
        return dir?.appendingPathComponent("s-\(safe).json")
    }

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

    func get(owner: String, key: String) -> Data? {
        lock.lock(); defer { lock.unlock() }
        guard claim(owner), let f = file(key),
              let attrs = try? FileManager.default.attributesOfItem(atPath: f.path),
              let modified = attrs[.modificationDate] as? Date else { return nil }
        if now().timeIntervalSince(modified) > Self.ttl { try? FileManager.default.removeItem(at: f); return nil }
        guard let data = try? Data(contentsOf: f), !data.isEmpty else { return nil }
        return data
    }

    func put(owner: String, key: String, data: Data) {
        lock.lock(); defer { lock.unlock() }
        guard data.count <= Self.maxBytes, claim(owner), let f = file(key) else { return }
        guard (try? data.write(to: f, options: .atomic)) != nil else { return }
        try? FileManager.default.setAttributes([.modificationDate: now()], ofItemAtPath: f.path)
        guard let dir, let all = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.contentModificationDateKey]) else { return }
        let entries = all.filter { $0.pathExtension == "json" }
        guard entries.count > Self.maxEntries else { return }
        let sorted = entries.sorted {
            let a = (try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            let b = (try? $1.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            return a < b
        }
        sorted.prefix(entries.count - Self.maxEntries).forEach { try? FileManager.default.removeItem(at: $0) }
    }

    func clear() {
        lock.lock(); defer { lock.unlock() }
        if let dir { try? FileManager.default.removeItem(at: dir) }
    }
}
