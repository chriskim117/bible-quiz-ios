import CryptoKit
import Foundation

/// 낭독·배경음악 디스크 캐시(2026-12-03) — 한 번 들은 절·곡은 다시 들을 때 네트워크 0(/api/tts 302 도, R2 내려받기도 없다).
/// 오프라인에서도 들은 것은 다시 들린다. 안드로이드 NarrationCache.kt(tts-media 100MB)·BgmCache(bgm-media 40MB)와 같은 한도·키·지우기 규칙.
///
/// - 키: /api/tts 는 「경로+쿼리」(호스트 무관 — verseId·v·source). 음성·판이 바뀌면 v= 가 바뀌어 새 키가 된다(ttsURLVersion).
///   302 뒤 R2 주소를 키로 잡으면 302 호출을 못 줄인다. 그 밖(배경음악 /api/bgm/track?f=)은 주소 그대로 — 곡 파일명이 곧 곡이라 불변.
/// - 파일 이름: 키의 SHA-256 16진 64자 + 확장자. 주소를 자르지 않는다(자르면 다른 절이 같은 파일을 쓴다).
/// - 지우기: 한도를 넘으면 오래 안 들은 것(수정 시각 = 마지막으로 꺼낸 시각)부터. 시간 만료는 없다(안드로이드 LeastRecentlyUsedCacheEvictor 와 같다).
///   재생이 실패하면 그 항목만 지운다(깨진 저장본이 다음 재생을 막지 않게, 안드로이드 NativeAudioEngine.forget).
/// - 로그아웃·탈퇴 때 지우지 않는다 — 안드로이드도 지우지 않는다. 누구에게나 같은 공개 음원이다(서버 /api/tts gated=false, R2 immutable).
///   계정별 저장본(CommentaryStore·ScreenSnapshotStore)과 다르다.
/// - 자리: Caches 아래 전용 폴더(백업 제외, 시스템이 비워도 다시 받으면 된다). 공개 응답 URLCache(bq-public-http)와 폴더·경로가 겹치지 않는다.
final class MediaDiskCache: @unchecked Sendable {
    /// 절 하나 mp3 약 50~150KB — 100MB 면 수백~천 절(안드로이드 NarrationCache.MAX_BYTES)
    static let narrationMaxBytes: Int64 = 100 * 1024 * 1024
    /// 지금 10곡 약 25MB(안드로이드 BgmCache.MAX_BYTES)
    static let bgmMaxBytes: Int64 = 40 * 1024 * 1024
    /// AVPlayer 가 파일 확장자로 형식을 안다 — 재생할 수 있는 것만 저장한다(ogg 는 못 튼다)
    static let extensions = ["mp3", "m4a", "aac", "wav"]

    static let narration = MediaDiskCache(directory: cachesDirectory("tts-media"), maxBytes: narrationMaxBytes)
    static let bgm = MediaDiskCache(directory: cachesDirectory("bgm-media"), maxBytes: bgmMaxBytes)

    static func cachesDirectory(_ name: String) -> URL? {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?.appendingPathComponent(name, isDirectory: true)
    }

    let directory: URL?
    let maxBytes: Int64
    private let lock = NSLock()
    private let now: () -> Date

    init(directory: URL?, maxBytes: Int64, now: @escaping () -> Date = { Date() }) {
        self.directory = directory
        self.maxBytes = maxBytes
        self.now = now
    }

    // MARK: 키

    /// 낭독 캐시 키 — /api/tts 는 경로+쿼리(호스트 무관), 그 밖은 주소 그대로(안드로이드 NarrationCache.keyOf).
    /// 쿼리 순서를 바꾸지 않는다 — 앱이 만드는 주소(TTSPath)는 늘 같은 순서다.
    static func narrationKey(_ url: URL) -> String {
        guard let c = URLComponents(url: url, resolvingAgainstBaseURL: false), c.percentEncodedPath == "/api/tts" else { return url.absoluteString }
        return "tts:" + c.percentEncodedPath + (c.percentEncodedQuery.map { "?" + $0 } ?? "")
    }

    /// 배경음악 캐시 키 — 주소 그대로(안드로이드 기본 키 = 요청 주소)
    static func bgmKey(_ url: URL) -> String { url.absoluteString }

    /// 저장 파일 이름 — 키 전체의 해시. 자르지 않는다
    static func fileName(key: String, ext: String) -> String {
        SHA256.hash(data: Data(key.utf8)).map { String(format: "%02x", $0) }.joined() + "." + ext
    }

    /// 응답에서 저장 확장자를 고른다 — 최종 주소의 확장자, 없으면 MIME. 재생할 수 없는 형식은 nil(저장하지 않는다)
    static func fileExtension(finalURL: URL?, mimeType: String?) -> String? {
        if let ext = finalURL?.pathExtension.lowercased(), extensions.contains(ext) { return ext }
        switch (mimeType ?? "").lowercased() {
        case "audio/mpeg", "audio/mp3", "audio/mpeg3": return "mp3"
        case "audio/mp4", "audio/x-m4a", "audio/m4a": return "m4a"
        case "audio/aac", "audio/aacp": return "aac"
        case "audio/wav", "audio/x-wav", "audio/wave", "audio/vnd.wave": return "wav"
        default: return nil
        }
    }

    // MARK: 꺼내기·넣기·지우기

    private func candidates(_ key: String) -> [URL] {
        guard let dir = directory else { return [] }
        return Self.extensions.map { dir.appendingPathComponent(Self.fileName(key: key, ext: $0)) }
    }

    /// 저장본 — 있으면 마지막으로 꺼낸 시각을 지금으로(오래 안 들은 것부터 지우는 순서)
    func lookup(_ key: String) -> URL? {
        lock.lock(); defer { lock.unlock() }
        let fm = FileManager.default
        for f in candidates(key) {
            guard let size = (try? fm.attributesOfItem(atPath: f.path))?[.size] as? NSNumber else { continue }
            if size.int64Value <= 0 { try? fm.removeItem(at: f); continue }
            try? fm.setAttributes([.modificationDate: now()], ofItemAtPath: f.path)
            return f
        }
        return nil
    }

    /// 내려받은 임시 파일을 옮겨 넣는다. 한도의 절반을 넘는 한 파일은 넣지 않는다(다른 것을 다 밀어내지 않게)
    @discardableResult
    func store(_ key: String, from temp: URL, ext: String) -> URL? {
        guard Self.extensions.contains(ext), let dir = directory else { return nil }
        let fm = FileManager.default
        guard let size = (try? fm.attributesOfItem(atPath: temp.path))?[.size] as? NSNumber,
              size.int64Value > 0, size.int64Value <= maxBytes / 2 else { return nil }
        lock.lock(); defer { lock.unlock() }
        do {
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
            for old in candidates(key) { try? fm.removeItem(at: old) }
            let dest = dir.appendingPathComponent(Self.fileName(key: key, ext: ext))
            try fm.moveItem(at: temp, to: dest)
            try? fm.setAttributes([.modificationDate: now()], ofItemAtPath: dest.path)
            trim(keep: dest)
            return dest
        } catch {
            return nil
        }
    }

    func remove(_ key: String) {
        lock.lock(); defer { lock.unlock() }
        for f in candidates(key) { try? FileManager.default.removeItem(at: f) }
    }

    func clear() {
        lock.lock(); defer { lock.unlock() }
        if let dir = directory { try? FileManager.default.removeItem(at: dir) }
    }

    /// 저장된 바이트 합(시험·설정 표시용)
    func totalBytes() -> Int64 {
        lock.lock(); defer { lock.unlock() }
        return entries().reduce(0) { $0 + $1.size }
    }

    private func entries() -> [(url: URL, size: Int64, modified: Date)] {
        guard let dir = directory,
              let all = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey]) else { return [] }
        return all.compactMap { f in
            guard Self.extensions.contains(f.pathExtension.lowercased()),
                  let v = try? f.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey]) else { return nil }
            return (f, Int64(v.fileSize ?? 0), v.contentModificationDate ?? .distantPast)
        }
    }

    /// 한도를 넘으면 오래 안 들은 것부터 지운다 — 방금 넣은 파일은 남긴다
    private func trim(keep: URL) {
        var list = entries()
        var total = list.reduce(0) { $0 + $1.size }
        guard total > maxBytes else { return }
        list.sort { $0.modified < $1.modified }
        for e in list where total > maxBytes && e.url.lastPathComponent != keep.lastPathComponent {
            try? FileManager.default.removeItem(at: e.url)
            total -= e.size
        }
    }
}

/// 낭독·배경음악을 통째로 내려받아 캐시에 넣는다. 받는 동안 같은 키를 두 번 받지 않는다.
/// 안드로이드 NativeAudioNetwork 와 같은 길: 앱 출처에서 시작하고, 넘겨 주기(302)는 공개 음원 호스트의 /tts·/bgm 경로만 따라간다.
/// 쿠키는 앱 출처에만 실린다(HTTPCookieStorage 가 호스트로 가른다) — R2 로는 쿠키·인증 머리말이 가지 않는다.
/// 공개 응답 캐시(ApiClient.publicCache)와 겹치지 않게 URLCache 는 쓰지 않는다(urlCache=nil) — 저장은 이 캐시 하나다.
final class MediaFetcher: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    static let shared = MediaFetcher(origin: ApiClient.shared.origin)

    // 저장 위치는 scripts/tts-reported-upload.mjs·안드로이드 NativeAudioNetwork.PUBLIC_AUDIO_HOST 와 같다
    static let publicAudioHost = "pub-9e0a60e76e0f4db58969d82db49419fb.r2.dev"

    let origin: URL
    private let lock = NSLock()
    private var inflight: [String: Task<URL?, Never>] = [:]
    private var session: URLSession!

    init(origin: URL) {
        self.origin = origin
        super.init()
        let config = URLSessionConfiguration.default
        config.httpCookieStorage = HTTPCookieStorage.shared
        config.httpShouldSetCookies = true
        config.httpCookieAcceptPolicy = .never
        config.urlCache = nil
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.timeoutIntervalForRequest = 20
        config.timeoutIntervalForResource = 180
        session = URLSession(configuration: config, delegate: self, delegateQueue: nil)
    }

    static func sameOrigin(_ url: URL, _ origin: URL) -> Bool {
        url.scheme?.lowercased() == origin.scheme?.lowercased() && url.host?.lowercased() == origin.host?.lowercased() && url.port == origin.port
    }

    /// 우리 도메인 한 단계 하위 주소(audio.biblequiznote.com 등) — 음원 호스트를 옮길 때를 위해 미리 받는다(안드로이드 OWN_SUBDOMAIN)
    static func isPublicAudioHost(_ host: String) -> Bool {
        host == publicAudioHost ||
            host.range(of: #"^[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?\.biblequiznote\.com$"#, options: .regularExpression) != nil
    }

    /// 따라가도 되는 주소 — 안드로이드 NativeAudioNetwork.allows 와 같은 규칙
    static func allows(_ url: URL, origin: URL) -> Bool {
        if url.user != nil || url.password != nil { return false }
        if sameOrigin(url, origin) { return true }
        guard url.scheme == "https", url.port == nil || url.port == 443, let host = url.host, isPublicAudioHost(host) else { return false }
        let path = URLComponents(url: url, resolvingAgainstBaseURL: false)?.percentEncodedPath ?? ""
        return path.range(of: #"^/tts/[A-Za-z0-9_-]+/(?:v[0-9a-f]{12}(?:-r[0-9]{8})?/)?[0-9]+/[0-9]+/[0-9]+\.(?:mp3|wav|ogg)$"#, options: .regularExpression) != nil ||
            path.range(of: #"^/bgm/[A-Za-z0-9_.-]+\.mp3$"#, options: .regularExpression) != nil
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        guard let next = request.url, Self.allows(next, origin: origin) else { completionHandler(nil); return }
        var req = request
        if !Self.sameOrigin(next, origin) {
            req.setValue(nil, forHTTPHeaderField: "Authorization")
            req.setValue(nil, forHTTPHeaderField: "Proxy-Authorization")
            req.setValue(nil, forHTTPHeaderField: "Cookie")
        }
        completionHandler(req)
    }

    /// 받아서 캐시에 넣고 그 파일 주소를 준다. 실패하면 nil — 부르는 쪽은 예전처럼 네트워크 주소로 튼다.
    func fetch(_ url: URL, key: String, into cache: MediaDiskCache) async -> URL? {
        if let hit = cache.lookup(key) { return hit }
        guard Self.sameOrigin(url, origin) else { return nil }
        let task = running(key) {
            Task.detached { [weak self] () -> URL? in
                guard let self else { return nil }
                return await self.download(url, key: key, into: cache)
            }
        }
        let result = await task.value
        finished(key)
        return result
    }

    /// 같은 키를 받는 중이면 그 일을, 아니면 새 일을(잠금은 동기 함수 안에서만 — async 문맥에서 NSLock 을 직접 잡지 않는다)
    private func running(_ key: String, make: () -> Task<URL?, Never>) -> Task<URL?, Never> {
        lock.lock(); defer { lock.unlock() }
        if let t = inflight[key] { return t }
        let t = make()
        inflight[key] = t
        return t
    }

    private func finished(_ key: String) {
        lock.lock(); defer { lock.unlock() }
        inflight[key] = nil
    }

    /// 다음 절을 미리 받아 둔다(결과는 버린다)
    func prefetch(_ url: URL, key: String, into cache: MediaDiskCache) {
        Task.detached { [weak self] in _ = await self?.fetch(url, key: key, into: cache) }
    }

    private func download(_ url: URL, key: String, into cache: MediaDiskCache) async -> URL? {
        var req = URLRequest(url: url)
        req.setValue("audio/*", forHTTPHeaderField: "Accept")
        guard let result = try? await session.download(for: req) else { return nil }
        let (temp, response) = result
        defer { try? FileManager.default.removeItem(at: temp) }
        guard let http = response as? HTTPURLResponse, http.statusCode == 200,
              let ext = MediaDiskCache.fileExtension(finalURL: http.url, mimeType: http.mimeType) else { return nil }
        return cache.store(key, from: temp, ext: ext)
    }
}
