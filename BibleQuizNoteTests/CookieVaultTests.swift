import XCTest
@testable import BibleQuizNote

/// 세션 쿠키 보관 규칙(SEC-20261128 ④) — 저장소에는 세션 쿠키로만, 만료·값은 Keychain 기록으로(SessionCookieVault).
final class CookieVaultTests: XCTestCase {
    private let now = 1_800_000_000.0
    private func seen(_ name: String, _ value: String, expires: Double?) -> SeenCookie {
        SeenCookie(name: name, value: value, domain: "play.biblequiznote.com", path: "/", expires: expires, secure: true, httpOnly: true, sameSite: "lax")
    }
    private func record(_ name: String, _ value: String, expires: Double) -> VaultCookie {
        VaultCookie(name: name, value: value, domain: "play.biblequiznote.com", path: "/", expires: expires, secure: true, httpOnly: true, sameSite: "lax")
    }

    func testPersistentCookiesMoveToVaultAndBecomeSessionOnly() {
        let r = CookieVaultRules.reconcile(stored: [], current: [seen("bq_auth", "t1", expires: now + 3600), seen("bq_session", "s1", expires: now + 86400)], now: now)
        XCTAssertEqual(r.records, [record("bq_auth", "t1", expires: now + 3600), record("bq_session", "s1", expires: now + 86400)])
        XCTAssertEqual(r.convert, r.records)
        let props = CookieVaultRules.sessionProperties(r.records[0])
        XCTAssertNil(props[.expires]); XCTAssertNil(props[.maximumAge])
        XCTAssertEqual(props[.discard] as? String, "TRUE")
    }

    func testConvertedSessionCookieKeepsServerExpiryAndTakesNewValue() {
        let r = CookieVaultRules.reconcile(stored: [record("bq_session", "s1", expires: now + 100)], current: [seen("bq_session", "s2", expires: nil)], now: now)
        XCTAssertEqual(r.records, [record("bq_session", "s2", expires: now + 100)])
        XCTAssertTrue(r.convert.isEmpty)
    }

    func testServerDeletionAndExpiryRemoveRecords() {
        // 로그아웃(Max-Age=0)으로 저장소에서 빠졌다 → 기록에서도 뺀다
        XCTAssertTrue(CookieVaultRules.reconcile(stored: [record("bq_auth", "t1", expires: now + 100)], current: [], now: now).records.isEmpty)
        // 만료된 기록·만료된 쿠키는 남기지 않는다
        XCTAssertTrue(CookieVaultRules.reconcile(stored: [record("bq_auth", "t1", expires: now - 1)], current: [seen("bq_auth", "t1", expires: nil)], now: now).records.isEmpty)
        XCTAssertTrue(CookieVaultRules.reconcile(stored: [], current: [seen("bq_auth", "t1", expires: now - 1)], now: now).records.isEmpty)
        XCTAssertEqual(CookieVaultRules.restorable([record("a", "1", expires: now - 1), record("b", "2", expires: now + 1)], now: now).map(\.name), ["b"])
    }

    func testPlainSessionCookiesAreNotPersisted() {
        XCTAssertTrue(CookieVaultRules.reconcile(stored: [], current: [seen("bq_tmp", "x", expires: nil)], now: now).records.isEmpty)
    }

    func testOnlyOurHostCookies() {
        XCTAssertTrue(CookieVaultRules.belongs(domain: "play.biblequiznote.com", host: "play.biblequiznote.com"))
        XCTAssertTrue(CookieVaultRules.belongs(domain: ".biblequiznote.com", host: "play.biblequiznote.com"))
        XCTAssertFalse(CookieVaultRules.belongs(domain: "evil.com", host: "play.biblequiznote.com"))
        XCTAssertFalse(CookieVaultRules.belongs(domain: "biblequiznote.com.evil", host: "play.biblequiznote.com"))
        XCTAssertFalse(CookieVaultRules.belongs(domain: "", host: "play.biblequiznote.com"))
    }
}
