import XCTest
@testable import BibleQuizNote

/// 결제 계약 — 서버 /api/features(appleIap)·/api/payment/apple/account-token·/api/payment/apple/transactions·/api/subscription.
final class StoreTests: XCTestCase {
    private func data(_ s: String) -> Data { s.data(using: .utf8)! }

    func testFeaturesReadsAppleIapOnly() throws {
        XCTAssertEqual(try JSONDecoder().decode(StoreFeatures.self, from: data(#"{"topics":true,"appleIap":true,"playBilling":false}"#)).appleIap, true)
        XCTAssertNil(try JSONDecoder().decode(StoreFeatures.self, from: data(#"{"topics":true}"#)).appleIap)
    }

    func testAccountTokenParsesUuid() throws {
        let t = try JSONDecoder().decode(StoreAccountToken.self, from: data(#"{"appAccountToken":"3F2504E0-4F89-41D3-9A0C-0305E82C3301"}"#))
        XCTAssertEqual(t.uuid, UUID(uuidString: "3f2504e0-4f89-41d3-9a0c-0305e82c3301"))
        XCTAssertNil(try JSONDecoder().decode(StoreAccountToken.self, from: data(#"{"appAccountToken":"nope"}"#)).uuid)
    }

    func testTransactionResultDecodes() throws {
        let ok = try JSONDecoder().decode(StoreTransactionResult.self, from: data(#"{"ok":true,"active":true,"plan":"yearly","expiresAt":"2027-11-27T00:00:00.000Z","extra":1}"#))
        XCTAssertEqual(ok.plan, "yearly")
        XCTAssertEqual(ok.active, true)
        let err = try JSONDecoder().decode(StoreTransactionResult.self, from: data(#"{"error":"다른 계정의 구매예요","code":"ACCOUNT_MISMATCH"}"#))
        XCTAssertEqual(err.code, "ACCOUNT_MISMATCH")
    }

    func testVerifiedFromServerAnswers() {
        XCTAssertEqual(StoreVerified.from(.ok(status: 200, data: data(#"{"ok":true,"active":true,"plan":"monthly","expiresAt":"2026-12-27T00:00:00Z"}"#))), .opened)
        XCTAssertEqual(StoreVerified.from(.ok(status: 200, data: data(#"{"ok":true,"active":false}"#))), .inactive)
        XCTAssertEqual(StoreVerified.from(.http(status: 409, error: ApiError(error: "다른 계정의 구매예요", code: "ACCOUNT_MISMATCH"))), .refused("다른 계정의 구매예요"))
        XCTAssertEqual(StoreVerified.from(.http(status: 401, error: nil)), .refused(StoreCopy.payLogin))
        XCTAssertEqual(StoreVerified.from(.http(status: 503, error: nil)), .later)
        XCTAssertEqual(StoreVerified.from(.network(message: "x")), .later)
        // 서버가 확인하지 못한 거래만 finish 하지 않는다
        XCTAssertFalse(StoreVerified.later.finishes)
        XCTAssertTrue(StoreVerified.refused("x").finishes)
    }

    func testSubscriptionStatusDecodes() throws {
        let json = #"{"loggedIn":true,"lastOriginCode":"apple","subscription":{"plan":"basic_yearly","label":"베이직 연간","autoRenew":true,"status":"active","currentPeriodEnd":"2027-11-27T03:00:00.000Z","source":"apple","daysLeft":365,"hasPaymentMethod":false}}"#
        let s = try JSONDecoder().decode(StoreSubscriptionStatus.self, from: data(json))
        XCTAssertEqual(s.subscription?.label, "베이직 연간")
        XCTAssertTrue(s.isApple)
        XCTAssertEqual(StoreCopy.date(s.subscription?.currentPeriodEnd), "2027년 11월 27일")
        let guest = try JSONDecoder().decode(StoreSubscriptionStatus.self, from: data(#"{"loggedIn":false,"subscription":null}"#))
        XCTAssertNil(guest.subscription)
        XCTAssertFalse(guest.isApple)
    }

    func testYearlyNoteMatchesAndroid() {
        // 6,900 × 12 = 82,800 → 49,000 은 41% 저렴, 월 4,083 꼴(안드로이드 PlayCheckout.yearlyNote 와 같은 값)
        XCTAssertEqual(StoreCopy.yearlyNote(monthly: 6900, yearly: 49000, currency: "KRW"), "월 ₩4,083 꼴 · 월간보다 41% 저렴")
        XCTAssertNil(StoreCopy.yearlyNote(monthly: 6900, yearly: 49000, currency: "USD"))
        XCTAssertNil(StoreCopy.yearlyNote(monthly: 1000, yearly: 12000, currency: "KRW"))
    }

    func testOptionLabel() {
        XCTAssertEqual(StoreCopy.optionLabel(name: "베이직 월간", displayPrice: "₩6,900", unit: .month), "베이직 월간 · ₩6,900/월")
        XCTAssertEqual(StoreCopy.optionLabel(name: "베이직 연간", displayPrice: "₩49,000", unit: .year), "베이직 연간 · ₩49,000/년")
    }
}
