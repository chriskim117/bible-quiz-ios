import XCTest
@testable import BibleQuizNote

/// 단말 저장(2026-12-01) — 공개 응답만 캐시 경로로, 해설 저장본은 주인이 바뀌면 비운다
final class ContentCacheTests: XCTestCase {
    func testOnlyPublicServerResponsesUseTheCachedSession() {
        XCTAssertTrue(ApiClient.publicCacheable("/api/bible/books"))
        XCTAssertTrue(ApiClient.publicCacheable("/api/bible/43/3"))
        XCTAssertTrue(ApiClient.publicCacheable("/api/books"))
        XCTAssertTrue(ApiClient.publicCacheable("/api/help"))
        XCTAssertFalse(ApiClient.publicCacheable("/api/bible/parallel?editionId=1&bookId=1&chapter=1"))
        XCTAssertFalse(ApiClient.publicCacheable("/api/bible/43/3?editionId=2"))
        XCTAssertFalse(ApiClient.publicCacheable("/api/seasons"), "private, max-age=300 — public 이 아니다(날짜로 바뀐다)")
        XCTAssertFalse(ApiClient.publicCacheable("/api/auth/me"))
        XCTAssertFalse(ApiClient.publicCacheable("/api/deeper/status?verseId=1"))
    }

    private func tempDir() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("commentary-\(UUID().uuidString)", isDirectory: true)
    }
    private let sample = DeeperCommentary(background: "배경", keywords: [], meditation: "묵상", prayer: "기도")

    func testSavedCopyBelongsToOneOwner() {
        let store = CommentaryStore(directory: tempDir())
        store.put(owner: "A", verseId: 7, content: sample)
        XCTAssertEqual(store.get(owner: "A", verseId: 7), sample)
        XCTAssertNil(store.get(owner: "B", verseId: 7), "다른 자격은 못 본다")
        XCTAssertNil(store.get(owner: "A", verseId: 7), "주인이 바뀌면 통째로 비운다")
    }

    func testRemoveClearAndExpiry() {
        var now = Date(timeIntervalSince1970: 1_000_000_000)
        let store = CommentaryStore(directory: tempDir(), now: { now })
        store.put(owner: "A", verseId: 7, content: sample)
        store.remove(owner: "A", verseId: 7)
        XCTAssertNil(store.get(owner: "A", verseId: 7))
        store.put(owner: "A", verseId: 8, content: sample)
        store.clear()
        XCTAssertNil(store.get(owner: "A", verseId: 8))
        store.put(owner: "A", verseId: 9, content: sample)
        now = now.addingTimeInterval(CommentaryStore.ttl + 1)
        XCTAssertNil(store.get(owner: "A", verseId: 9))
    }
}
