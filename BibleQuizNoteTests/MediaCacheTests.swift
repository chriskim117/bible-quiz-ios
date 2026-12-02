import XCTest
@testable import BibleQuizNote

/// 낭독·배경음악 디스크 캐시(2026-12-03) — 안드로이드 NarrationCache·BgmCache 와 같은 한도·키·지우기 규칙
final class MediaCacheTests: XCTestCase {
    private func tempDir() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("media-\(UUID().uuidString)", isDirectory: true)
    }

    private func blob(_ bytes: Int) -> URL {
        let f = FileManager.default.temporaryDirectory.appendingPathComponent("blob-\(UUID().uuidString)")
        try! Data(repeating: 7, count: bytes).write(to: f)
        return f
    }

    func testLimitsMatchAndroid() {
        XCTAssertEqual(MediaDiskCache.narrationMaxBytes, 100 * 1024 * 1024, "안드로이드 NarrationCache.MAX_BYTES")
        XCTAssertEqual(MediaDiskCache.bgmMaxBytes, 40 * 1024 * 1024, "안드로이드 BgmCache.MAX_BYTES")
        XCTAssertEqual(MediaDiskCache.narration.directory?.lastPathComponent, "tts-media")
        XCTAssertEqual(MediaDiskCache.bgm.directory?.lastPathComponent, "bgm-media")
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first!
        XCTAssertEqual(MediaDiskCache.narration.directory?.deletingLastPathComponent().standardizedFileURL, caches.standardizedFileURL, "백업 제외 Caches 아래")
        XCTAssertNotEqual(MediaDiskCache.narration.directory?.lastPathComponent, "bq-public-http", "공개 응답 URLCache 와 폴더를 나눈다")
    }

    func testNarrationKeyIsPathAndQueryIgnoringHost() {
        let a = URL(string: "https://play.biblequiznote.com" + TTSPath.bible(31085))!
        let b = URL(string: "https://biblequiznote.com" + TTSPath.bible(31085))!
        XCTAssertEqual(MediaDiskCache.narrationKey(a), "tts:/api/tts?verseId=31085&v=\(ttsURLVersion)&source=bible")
        XCTAssertEqual(MediaDiskCache.narrationKey(a), MediaDiskCache.narrationKey(b), "호스트가 달라도 같은 절")
        let quiz = URL(string: "https://play.biblequiznote.com" + TTSPath.quiz(31085))!
        XCTAssertNotEqual(MediaDiskCache.narrationKey(quiz), MediaDiskCache.narrationKey(a), "성경 낭독과 퀴즈 낭독은 다른 키")
        let other = URL(string: "https://play.biblequiznote.com/api/bgm/track?f=a.mp3")!
        XCTAssertEqual(MediaDiskCache.narrationKey(other), other.absoluteString, "/api/tts 가 아니면 주소 그대로")
        XCTAssertEqual(MediaDiskCache.bgmKey(other), other.absoluteString)
    }

    func testVoiceVersionChangeMakesNewKey() {
        let now = URL(string: "https://play.biblequiznote.com/api/tts?verseId=1&v=a")!
        let next = URL(string: "https://play.biblequiznote.com/api/tts?verseId=1&v=b")!
        XCTAssertNotEqual(MediaDiskCache.narrationKey(now), MediaDiskCache.narrationKey(next))
    }

    func testFileNameIsFullHashNotSlice() {
        let base = String(repeating: "x", count: 300)
        let a = MediaDiskCache.fileName(key: base + "1", ext: "mp3")
        let b = MediaDiskCache.fileName(key: base + "2", ext: "mp3")
        XCTAssertNotEqual(a, b, "끝만 다른 긴 키도 다른 파일")
        XCTAssertEqual(a.count, 64 + 4)
        XCTAssertTrue(a.range(of: #"^[0-9a-f]{64}\.mp3$"#, options: .regularExpression) != nil)
        XCTAssertFalse(MediaDiskCache.fileName(key: "tts:/api/tts?verseId=1|x", ext: "mp3").contains("|"), "키 문자가 경로에 새지 않는다")
    }

    func testExtensionFromFinalURLOrMime() {
        XCTAssertEqual(MediaDiskCache.fileExtension(finalURL: URL(string: "https://r2.example/tts/a/1/1/1.mp3"), mimeType: nil), "mp3")
        XCTAssertEqual(MediaDiskCache.fileExtension(finalURL: URL(string: "https://play.biblequiznote.com/api/bgm/track?f=a.mp3"), mimeType: "audio/mpeg"), "mp3")
        XCTAssertEqual(MediaDiskCache.fileExtension(finalURL: URL(string: "https://x/a.wav"), mimeType: nil), "wav")
        XCTAssertNil(MediaDiskCache.fileExtension(finalURL: URL(string: "https://x/a.ogg"), mimeType: "audio/ogg"), "AVPlayer 가 못 트는 형식은 저장하지 않는다")
        XCTAssertNil(MediaDiskCache.fileExtension(finalURL: URL(string: "https://x/api/tts"), mimeType: "text/html"), "오류 문서는 저장하지 않는다")
    }

    func testStoreLookupRemoveAndClear() {
        let cache = MediaDiskCache(directory: tempDir(), maxBytes: 1000)
        XCTAssertNil(cache.lookup("k"))
        let saved = cache.store("k", from: blob(100), ext: "mp3")
        XCTAssertNotNil(saved)
        XCTAssertEqual(cache.lookup("k"), saved)
        XCTAssertEqual(try? Data(contentsOf: saved!).count, 100)
        XCTAssertEqual(cache.totalBytes(), 100)
        cache.remove("k")
        XCTAssertNil(cache.lookup("k"), "재생이 실패한 저장본은 지운다")
        cache.store("j", from: blob(10), ext: "mp3")
        cache.clear()
        XCTAssertNil(cache.lookup("j"))
    }

    func testRejectsEmptyOversizeAndUnplayable() {
        let cache = MediaDiskCache(directory: tempDir(), maxBytes: 1000)
        XCTAssertNil(cache.store("empty", from: blob(0), ext: "mp3"))
        XCTAssertNil(cache.store("big", from: blob(501), ext: "mp3"), "한도의 절반을 넘는 한 파일은 넣지 않는다")
        XCTAssertNil(cache.store("ogg", from: blob(10), ext: "ogg"))
        XCTAssertNotNil(cache.store("ok", from: blob(500), ext: "mp3"))
    }

    func testEvictsLeastRecentlyUsedOverLimit() {
        var now = Date(timeIntervalSince1970: 1_000_000_000)
        let cache = MediaDiskCache(directory: tempDir(), maxBytes: 100, now: { now })
        cache.store("a", from: blob(40), ext: "mp3"); now += 10
        cache.store("b", from: blob(40), ext: "mp3"); now += 10
        XCTAssertNotNil(cache.lookup("a"), "a 를 다시 들었다 — 이제 b 가 가장 오래 안 들은 것"); now += 10
        cache.store("c", from: blob(40), ext: "mp3")
        XCTAssertNil(cache.lookup("b"), "한도를 넘으면 오래 안 들은 것부터")
        XCTAssertNotNil(cache.lookup("a"))
        XCTAssertNotNil(cache.lookup("c"), "방금 넣은 것은 남긴다")
        XCTAssertLessThanOrEqual(cache.totalBytes(), 100)
    }

    func testNoTimeExpiryLikeAndroid() {
        var now = Date(timeIntervalSince1970: 1_000_000_000)
        let cache = MediaDiskCache(directory: tempDir(), maxBytes: 1000, now: { now })
        cache.store("a", from: blob(10), ext: "mp3")
        now += 365 * 24 * 60 * 60
        XCTAssertNotNil(cache.lookup("a"), "공개·불변 음원 — 시간으로 만료하지 않고 한도로만 지운다")
    }

    func testRestoreReplacesOtherExtension() {
        let cache = MediaDiskCache(directory: tempDir(), maxBytes: 1000)
        cache.store("k", from: blob(10), ext: "wav")
        let mp3 = cache.store("k", from: blob(20), ext: "mp3")
        XCTAssertEqual(cache.lookup("k"), mp3)
        XCTAssertEqual(cache.totalBytes(), 20, "같은 키의 옛 파일은 남기지 않는다")
    }

    func testRedirectPolicyMatchesAndroidAudioNetwork() {
        let origin = URL(string: "https://play.biblequiznote.com")!
        let r2 = "https://" + MediaFetcher.publicAudioHost
        func ok(_ s: String) -> Bool { MediaFetcher.allows(URL(string: s)!, origin: origin) }
        XCTAssertTrue(ok("https://play.biblequiznote.com/api/tts?verseId=1"))
        XCTAssertTrue(ok(r2 + "/tts/hyunsu/v9bd76e71a362/43/3/16.mp3"))
        XCTAssertTrue(ok(r2 + "/tts/hyunsu/v9bd76e71a362-r20260924/43/3/16.mp3"))
        XCTAssertTrue(ok(r2 + "/tts/hyunsu/43/3/16.mp3"))
        XCTAssertTrue(ok(r2 + "/bgm/hymn_01.mp3"))
        XCTAssertTrue(ok("https://audio.biblequiznote.com/bgm/a.mp3"), "우리 도메인 한 단계 하위 주소")
        XCTAssertFalse(ok("https://a.b.biblequiznote.com/bgm/a.mp3"), "두 단계는 안 된다")
        XCTAssertFalse(ok("http://" + MediaFetcher.publicAudioHost + "/bgm/a.mp3"), "https 만")
        XCTAssertFalse(ok(r2 + ":8443/bgm/a.mp3"))
        XCTAssertFalse(ok("https://evil.example/bgm/a.mp3"))
        XCTAssertFalse(ok(r2 + "/video/a.mp4"), "/tts·/bgm 경로만")
        XCTAssertFalse(ok("https://u:p@" + MediaFetcher.publicAudioHost + "/bgm/a.mp3"), "자격이 붙은 주소는 안 된다")
        XCTAssertFalse(ok("https://u:p@play.biblequiznote.com/api/tts"))
    }

    func testFetchRefusesNonAppOriginStart() async {
        let fetcher = MediaFetcher(origin: URL(string: "https://play.biblequiznote.com")!)
        let cache = MediaDiskCache(directory: tempDir(), maxBytes: 1000)
        let got = await fetcher.fetch(URL(string: "https://" + MediaFetcher.publicAudioHost + "/bgm/a.mp3")!, key: "x", into: cache)
        XCTAssertNil(got, "앱 출처에서 시작하지 않은 받기는 하지 않는다")
    }

    func testFetchReturnsStoredCopyWithoutNetwork() async {
        let fetcher = MediaFetcher(origin: URL(string: "https://invalid.invalid")!)
        let cache = MediaDiskCache(directory: tempDir(), maxBytes: 1000)
        let saved = cache.store("k", from: blob(10), ext: "mp3")
        let got = await fetcher.fetch(URL(string: "https://invalid.invalid/api/tts?verseId=1")!, key: "k", into: cache)
        XCTAssertEqual(got, saved, "저장본이 있으면 네트워크 없이 그 파일")
    }
}
