import Foundation
import StoreKit
import UIKit

// 앱 안 결제(StoreKit 2 자동 갱신 구독) — 안드로이드 PlayBilling.kt(PlayCheckout)·SubscribeCta.kt(SubscribeCopy)·PlayManage.kt 를 옮겼다.
// 순서: 로그인 확인 → 서버 계정 토큰(appAccountToken) → App Store 상품(가격은 Apple 이 보인다) → 구매(.appAccountToken)
//       → 서명된 거래(JWS)를 서버로 → 서버가 Apple 에 다시 확인하고 이용권을 준다 → 서버가 ok 를 준 뒤에만 finish().
// 서버가 확인하지 못한 거래는 finish 하지 않는다 — 다음 실행 때 Transaction.unfinished·updates 로 다시 보낸다.
// 앱 안에서 웹 결제로 가는 링크·문장은 두지 않는다(App Store 심사 3.1.1).

enum StoreProducts {
    static let monthly = "basic_monthly"
    static let yearly = "basic_yearly"
    static let all = [monthly, yearly]
}

/// 화면 문장 — 안드로이드 SubscribeCopy 의 Play 문장을 App Store 로 바꾼 것.
enum StoreCopy {
    static let label = "구독하기"
    static let busy = "결제 준비 중…"
    static let network = "연결이 불안정해요. 잠시 후 다시 시도해 주세요."
    static let payLogin = "로그인한 뒤에 구독할 수 있어요."
    static let payClosed = "지금은 앱에서 결제할 수 없어요. 잠시 후 다시 시도해 주세요."
    static let done = "결제가 끝났어요. 구독 기능이 열렸어요."
    static let note = "앱에서 바로 구독할 수 있어요. 결제와 해지는 App Store 에서 해요."
    static let noSale = "이 앱에서는 구매를 제공하지 않습니다. 이용권이 있는 계정으로 로그인하면 같은 혜택을 이용할 수 있어요."
    static let pick = "구독 기간을 골라 주세요"
    static let pickNote = "기간이 끝나면 같은 가격으로 자동 갱신돼요. 언제든 App Store 에서 해지할 수 있고, 해지해도 남은 기간은 그대로 써요."
    /// 기간 끝난 자동결제가 재시도 중 — 구매 카드 대신(2026-12-16 앱 QA P2-4). 계정 화면에 「자동 결제 끄기」가 있다
    static let lapsedRetry = "자동결제가 결제에 실패해 다시 시도하고 있어 구독 기능이 잠겨 있어요. 계정 화면에서 그 자동결제를 확인하거나 끌 수 있어요."
    /// 「내 이용권」 머리의 재시도 잠김 안내 — 안드로이드 BillingCancelCopy.LAPSED_ACCESS 와 글자까지 같다(아래 「기존 결제 내역 확인」을 가리킨다)
    static let lapsedAccess = "결제가 안 돼 구독 기능이 잠겨 있어요. 아래 ‘기존 결제 내역 확인’에서 다시 시도 일정을 보고 자동 결제를 끌 수 있어요."
    /// 「내 이용권」 아래 링크 넷 — 안드로이드 NativeAccessScreen 글자·경로 그대로
    static let accessLinks: [(String, String)] = [
        ("로그인 · 연결된 계정 확인", "/login"),
        ("기존 결제 내역 확인", "/settings/billing"),
        ("결제 오류 · 계정 복구 · 삭제 문의", "/support"),
        ("퀴즈로 돌아가기", "/"),
    ]

    /// 구매 오류 → 사람이 읽을 말(2026-12-16 앱 QA P2-8) — 연결 오류까지 「결제할 수 없어요」로 보이던 것
    static func purchaseError(_ error: Error) -> String {
        if let e = error as? StoreKitError {
            if case .networkError = e { return network }
            if case .notAvailableInStorefront = e { return unavailable }
        }
        if let e = error as? Product.PurchaseError, case .purchaseNotAllowed = e { return unavailable }
        if error is URLError { return network }
        return payClosed
    }
    /// 서버가 거래를 확인했지만 지금 쓸 수 있는 구독이 없다(만료·환불된 옛 거래) — 「결제할 수 없어요」로 보이지 않게(R3 P2-3)
    static let inactive = "App Store 구매 기록은 확인했지만 지금 이용 중인 구독은 없어요."
    /// 이 Apple ID 가 이미 다른 회원 계정으로 구독 중(2026-12-16 결제 검수 #3) — 사면 그 구독의 변경 예약이 되거나 다른 회원에게 붙을 수 있다
    static let otherAccount = "이 Apple ID 는 다른 계정으로 구독 중이에요. 구독할 때 로그인했던 계정으로 로그인하거나, 아이폰 설정 › Apple 계정 › 구독에서 확인해 주세요."
    static let pending = "결제가 확인되면 구독이 열려요. 결제를 마친 뒤 앱을 다시 열어 주세요."
    static let verifyLater = "결제는 됐어요. 구독을 확인하는 중이에요 — 잠시 후 앱을 다시 열면 열려요."
    static let noProducts = "구독 상품을 불러오지 못했어요. 잠시 후 다시 시도해 주세요."
    static let unavailable = "이 기기에서는 App Store 결제를 쓸 수 없어요. 기기 설정의 콘텐츠 및 개인정보 보호 제한을 확인해 주세요."
    static let restore = "구매 복원"
    static let restoreBusy = "복원 중…"
    static let restored = "App Store 구독을 확인했어요. 구독 기능이 열렸어요."
    static let restoreNone = "이 Apple ID 로 복원할 구독이 없어요."
    static let manageLabel = "App Store 에서 구독 관리"
    static let renewingNote = "해지·결제수단 변경은 App Store 에서 해요. 해지해도 남은 기간은 그대로 쓰실 수 있어요."
    static let canceledNote = "끝나기 전에는 App Store 구독 관리에서 다시 구독하면 이어져요."
    static let manageFailed = "구독 관리 화면을 열지 못했어요. 기기 설정 › Apple ID › 구독에서도 볼 수 있어요."
    static let ownOnly = "구독은 내 계정에만 적용돼요. 모임 조원에게는 따로 적용되지 않아요."
    /// App Store 자동 갱신 구독 안내(심사 3.1.2) — 기간·가격은 위 선택지가, 약관·방침은 아래 링크가 보인다.
    static let renewalTerms = "구독은 기간이 끝나기 24시간 전까지 해지하지 않으면 같은 기간·가격으로 자동 갱신돼요. 결제는 구매를 확인할 때 Apple ID 계정으로 청구되고, 해지는 App Store 계정 설정에서 언제든 할 수 있어요."
    /// 「내 이용권」에 보이는 구독 혜택 — 안드로이드 SubscribeCopy.BENEFITS 와 같다.
    static let benefits = [
        "새 퀴즈·다시 풀기 한도가 크게 늘어요",
        "해설 카드와 말씀 서재 코스",
        "모임 나눔 쓰기·암송 부탁·절 맡기·골든벨 열기",
        "정원 듣기·해설 동영상 전체 재생, 말씀 선물 무제한",
        "달란트 적립과 초장·정원 꾸미기",
    ]

    /// 「베이직 월간 · ₩6,900/월」 — 가격은 Apple 이 준 글자 그대로.
    static func optionLabel(name: String, displayPrice: String, unit: Product.SubscriptionPeriod.Unit?) -> String {
        let per: String
        switch unit {
        case .month?: per = "/월"
        case .year?: per = "/년"
        default: per = ""
        }
        return "\(name) · \(displayPrice)\(per)"
    }

    /// 연간 줄의 둘째 줄 — 「월 ₩4,083 꼴 · 월간보다 41% 저렴」(안드로이드 PlayCheckout.yearlyNote 와 같은 셈). 원화가 아니거나 싸지 않으면 nil.
    static func yearlyNote(monthly: Decimal, yearly: Decimal, currency: String) -> String? {
        guard monthly > 0, yearly > 0, currency == "KRW" else { return nil }
        let m = NSDecimalNumber(decimal: monthly).doubleValue
        let y = NSDecimalNumber(decimal: yearly).doubleValue
        let pct = Int((1.0 - y / (m * 12.0)) * 100 + 0.5)
        guard pct > 0 else { return nil }
        let perMonth = Int(y / 12.0) // 안드로이드: 정수 나눗셈(내림)
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.locale = Locale(identifier: "ko_KR")
        let money = "₩" + (f.string(from: NSNumber(value: perMonth)) ?? String(perMonth))
        return "월 \(money) 꼴 · 월간보다 \(pct)% 저렴"
    }

    /// 받은 기간(선물권·초대권·오픈 이벤트 등)이 남아 구매를 막을 때 카드 자리의 글(2026-12-08) — 서버 PERIOD_REMAINING 과 같은 규칙.
    /// 다른 결제 수단(웹)은 말하지 않는다(App Store 3.1.1). 「언제부터」만 말한다.
    static func waitUntil(_ end: String?) -> String {
        "받은 이용 기간이 \(date(end))까지 남아 있어요. 기간이 겹쳐 사라지지 않도록 앱 구독은 그날이 지난 뒤에 할 수 있어요."
    }

    /// 결제했지만 아직 시작 전인 기간 한 줄(서버 upcomingPaid)
    static func upcoming(_ u: StoreSubscriptionStatus.Upcoming) -> String {
        "\(date(u.startsAt))부터 \(u.label) 기간이 이어져요 (\(date(u.endsAt))까지)"
    }

    /// 구매 카드 대신 기다림 안내를 그릴 구독인가 — 자동결제·스토어 구독이 아니고 기간이 남았다
    static func mustWait(_ p: StoreSubscriptionStatus.Plan) -> Bool {
        p.currentPeriodEnd != nil && p.autoRenew != true && p.hasPaymentMethod != true
            && p.source != "play" && p.source != "apple" && p.provider != "apple"
    }

    /// ISO 시각 → 「2026년 12월 27일」(한국 시간).
    static func date(_ iso: String?) -> String {
        guard let iso, let d = parseISO(iso) else { return "-" }
        let f = DateFormatter()
        f.locale = Locale(identifier: "ko_KR")
        f.timeZone = TimeZone(identifier: "Asia/Seoul")
        f.dateFormat = "yyyy년 M월 d일"
        return f.string(from: d)
    }

    static func parseISO(_ s: String) -> Date? {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = f.date(from: s) { return d }
        f.formatOptions = [.withInternetDateTime]
        return f.date(from: s)
    }
}

// MARK: 서버 응답

/// GET /api/features — 이 파일은 appleIap 하나만 읽는다(플래그 공통 코드는 따로 만들어지는 중).
struct StoreFeatures: Decodable {
    var appleIap: Bool?
}

/// GET /api/payment/apple/account-token
struct StoreAccountToken: Decodable {
    var appAccountToken: String?
    var uuid: UUID? { appAccountToken.flatMap(UUID.init(uuidString:)) }
}

/// POST /api/payment/apple/transactions → {ok, active, plan, expiresAt} 또는 {error, code}
struct StoreTransactionResult: Decodable, Equatable {
    var ok: Bool?
    var active: Bool?
    var plan: String?
    var expiresAt: String?
    var error: String?
    var code: String?
}

/// GET /api/subscription — 화면에 필요한 칸만. 모르는 필드는 무시한다.
struct StoreSubscriptionStatus: Decodable, Equatable {
    var loggedIn: Bool?
    var subscription: Plan?
    var lapsedRetry: Lapsed?
    /// App Store 결제 재시도(혜택 닫힘, 2026-12-16 앱 QA P2-4) — 있으면 가격 카드 대신 서버 문장 + 구독 관리
    var appleRetrying: Notice?
    /// Google Play 보류·일시중지(안드로이드 PlayHoldInfo) — 있으면 가격 카드 대신 서버 문장(다른 스토어에서 새로 사면 두 번 청구된다)
    var playHold: AccountSubscriptionReply.PlayHold?

    /// 그릴 수 있는 보류 — 이용 중 구독이 없고 서버 문장이 있을 때만(안드로이드 BillingSubscription.hold)
    var hold: AccountSubscriptionReply.PlayHold? {
        guard subscription == nil, let h = playHold, !(h.message ?? "").trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
        return h
    }

    struct Notice: Decodable, Equatable {
        var message: String
    }

    struct Plan: Decodable, Equatable {
        var label: String?
        var status: String?
        var autoRenew: Bool?
        var currentPeriodEnd: String?
        var source: String?
        var plan: String?
        var provider: String?
        /// 자동결제 수단이 붙어 있는가 — 없고 기간이 남았으면 구매를 막는다(서버 PERIOD_REMAINING)
        var hasPaymentMethod: Bool?
        /// 결제했지만 아직 시작 전인 기간(2026-12-08) — 무료·선물 기간 뒤에 이어진 결제 기간. 옛 서버에는 없다
        var upcomingPaid: Upcoming?
    }

    struct Upcoming: Decodable, Equatable {
        var startsAt: String
        var endsAt: String
        var label: String
    }

    struct Lapsed: Decodable, Equatable {
        var label: String?
    }

    /// 앱 안 결제(App Store)로 산 구독인가 — 서버가 출처를 apple 로 적는다.
    var isApple: Bool {
        guard let s = subscription else { return false }
        return s.source == "apple" || s.provider == "apple"
    }
}

/// 서버 확인 결과 — 안드로이드 PlayCheckout.Verified 와 같은 갈래.
/// finish 는 **서버가 그 거래를 보고 판정한 답**일 때만 한다(R3 P1-1, 2026-12-09). 로그인 풀림(401)·스위치 꺼짐(404)·
/// 2xx 인데 해석 못 함(캡티브 포털 HTML)·code 없는 4xx·모르는 code 는 거래를 남겨 다음 실행(Transaction.unfinished)에 다시 보낸다.
enum StoreVerified: Equatable {
    case opened
    /// 거래는 확인됐지만 지금 혜택이 없다(만료·환불된 옛 거래)
    case inactive
    /// 서버가 거래 자체를 거절했다(서명·번들·환경·상품·가족 공유·다른 계정) — finish 한다
    case refused(String)
    /// 지금은 판정을 받지 못했다 — 문장은 보이되 finish 하지 않는다(로그인 풀림·결제 스위치 꺼짐·모르는 거절)
    case retained(String)
    /// 연결·Apple 일시 오류 — finish 하지 않고 다음에 다시 보낸다
    case later

    /// 거래 자체에 대한 서버 판정 code — 서버 lib/payment/apple-billing-service.ts AppleVerifyCode 중 다시 보내도 답이 같은 것.
    /// SUBSCRIPTION_MISMATCH(409, 「고객지원으로 문의」)·BAD_REQUEST 는 넣지 않는다 — 고쳐지면 다음 실행에 붙도록 남긴다.
    static let finalCodes: Set<String> = [
        "BAD_SIGNATURE", "BUNDLE_MISMATCH", "ENVIRONMENT_MISMATCH", "UNKNOWN_PRODUCT", "NOT_SUBSCRIPTION",
        "FAMILY_SHARED", "ACCOUNT_MISMATCH", "TRANSACTION_OWNED_BY_OTHER",
    ]

    var finishes: Bool {
        switch self {
        case .opened, .inactive, .refused: return true
        case .retained, .later: return false
        }
    }

    var message: String {
        switch self {
        case .opened: return StoreCopy.done
        case .inactive: return StoreCopy.inactive
        case .refused(let m), .retained(let m): return m
        case .later: return StoreCopy.verifyLater
        }
    }

    /// 서버 답 → 갈래(순수 함수라 시험에서 부른다).
    static func from(_ r: ApiResult) -> StoreVerified {
        switch r {
        case .ok(_, let data):
            // 2xx 인데 우리 서버의 답으로 읽히지 않는다(프록시·캡티브 포털) — 판정이 아니다
            guard let body = ApiClient.decode(StoreTransactionResult.self, data), body.ok == true else { return .later }
            return body.active == true ? .opened : .inactive
        case .http(let status, let error):
            if status == 429 || status >= 500 { return .later }
            if status == 401 { return .retained(StoreCopy.payLogin) }
            if let code = error?.code, finalCodes.contains(code) {
                return .refused(error?.error?.isEmpty == false ? error!.error! : StoreCopy.payClosed)
            }
            return .retained(error?.error?.isEmpty == false && status != 404 ? error!.error! : StoreCopy.payClosed)
        case .network:
            return .later
        }
    }
}

enum StoreApi {
    /// 앱 안 결제를 열어도 되는가 — 서버가 정한다. 못 읽으면 닫힌 것으로 본다.
    static func appleIapEnabled() async -> Bool {
        guard case .ok(_, let data) = await ApiClient.shared.get("/api/features") else { return false }
        return ApiClient.decode(StoreFeatures.self, data)?.appleIap == true
    }

    static func subscription() async -> Result<StoreSubscriptionStatus, StoreError> {
        switch await ApiClient.shared.get("/api/subscription") {
        case .ok(_, let data):
            if let s = ApiClient.decode(StoreSubscriptionStatus.self, data) { return .success(s) }
            return .failure(.message("이용권 정보를 읽지 못했어요. 잠시 후 다시 시도해 주세요."))
        case .http(let status, _):
            if status == 401 { return .success(StoreSubscriptionStatus(loggedIn: false)) }
            return .failure(.message("이용권 정보를 불러오지 못했어요. 잠시 후 다시 시도해 주세요."))
        case .network(let m):
            return .failure(.message(m))
        }
    }

    static func accountToken() async -> Result<UUID, StoreError> {
        switch await ApiClient.shared.get("/api/payment/apple/account-token") {
        case .ok(_, let data):
            if let u = ApiClient.decode(StoreAccountToken.self, data)?.uuid { return .success(u) }
            return .failure(.message(StoreCopy.payClosed))
        case .http(let status, let error):
            if status == 401 { return .failure(.login) }
            return .failure(.message(status == 409 ? (error?.error ?? StoreCopy.payClosed) : StoreCopy.payClosed))
        case .network:
            return .failure(.message(StoreCopy.network))
        }
    }

    static func send(jws: String) async -> StoreVerified {
        StoreVerified.from(await ApiClient.shared.postJSON("/api/payment/apple/transactions", ["signedTransaction": jws]))
    }
}

enum StoreError: Error, Equatable {
    case login
    case message(String)
    var text: String {
        switch self {
        case .login: return StoreCopy.payLogin
        case .message(let m): return m
        }
    }
}

// MARK: 거래 처리

/// 서명된 거래 하나를 서버에 확인받고, 확인되면 finish 한다. 구매·복원·updates·unfinished 가 모두 이 길을 쓴다.
enum StoreTransactions {
    static func handle(_ result: VerificationResult<Transaction>) async -> StoreVerified {
        let transaction: Transaction
        switch result {
        case .verified(let t): transaction = t
        case .unverified(let t, _): transaction = t // 서버가 JWS 를 다시 검증한다 — 앱 쪽 판정에 기대지 않는다
        }
        let outcome = await StoreApi.send(jws: result.jwsRepresentation)
        if outcome.finishes { await transaction.finish() }
        return outcome
    }

    /// 앱 시작 때 — 끝내지 못한 거래를 다시 보내고, 이후 들어오는 거래(갱신·다른 기기 구매·Ask to Buy 승인)를 지켜본다.
    private static var listener: Task<Void, Never>?
    private static var unfinished: Task<Void, Never>?

    @MainActor
    static func startListening() {
        guard listener == nil else { return }
        // 갱신·Ask to Buy 승인은 앱 시작 즉시 듣는다(Apple 권고) — 미완료 거래 처리(요청당 최대 20초)가 끝날 때까지 기다리지 않는다(R3 P2-2)
        listener = Task.detached(priority: .background) {
            for await result in Transaction.updates {
                _ = await handle(result)
            }
        }
        unfinished = Task.detached(priority: .background) {
            for await result in Transaction.unfinished {
                _ = await handle(result)
            }
        }
    }

    /// 로그인 직후 — 끝내지 못한 거래를 한 번 더 보낸다. 같은 거래를 두 번 보내도 서버 반영은 멱등이다
    private static var resend: Task<Void, Never>?

    @MainActor
    static func resendUnfinished() {
        guard resend == nil else { return }
        resend = Task.detached(priority: .background) {
            for await result in Transaction.unfinished {
                _ = await handle(result)
            }
            await MainActor.run { resend = nil }
        }
    }
}

/// 상품 하나 — 고르기 칸.
struct StoreOption: Identifiable {
    let product: Product
    let label: String
    var note: String?
    var id: String { product.id }
}

/// 구매 전 확인(2026-12-16 결제 검수 #3) — 순수 함수라 시험이 읽는다.
enum StorePurchaseGuard {
    /// 이 기기 Apple ID 의 살아 있는 우리 구독 중 하나라도 **다른** 회원의 appAccountToken 이 달려 있으면 true.
    /// 표지가 없는 구독(App Store 구독 화면에서 바로 산 것)은 누구 것인지 몰라 막지 않는다 — 서버가 줄기 주인으로 가른다.
    static func ownedByOtherAccount(entitled: [UUID?], mine: UUID) -> Bool {
        entitled.contains { tok in
            guard let tok else { return false }
            return tok != mine
        }
    }
}

@MainActor
final class StoreCheckout: ObservableObject {
    @Published private(set) var loading = true
    @Published private(set) var busy = false
    @Published private(set) var iapOn = false
    @Published private(set) var status: StoreSubscriptionStatus?
    @Published private(set) var statusError: String?
    @Published private(set) var options: [StoreOption] = []
    @Published var notice: String?

    func load() async {
        loading = true
        statusError = nil
        async let on = StoreApi.appleIapEnabled()
        async let sub = StoreApi.subscription()
        iapOn = await on
        switch await sub {
        case .success(let s): status = s
        case .failure(let e): statusError = e.text; status = nil
        }
        #if DEBUG
        // 구독 심사 정보 스크린숏 전용(-previewStoreBuy YES) — 시뮬레이터에서 로그인한 비구독자의 구매 카드를 로컬 StoreKit 상품으로 띄운다. 출시 빌드에는 없다.
        if UserDefaults.standard.bool(forKey: "previewStoreBuy") {
            iapOn = true
            status = StoreSubscriptionStatus(loggedIn: true)
            statusError = nil
        }
        #endif
        if iapOn && options.isEmpty { await loadProducts() }
        loading = false
    }

    private func loadProducts() async {
        guard let products = try? await Product.products(for: StoreProducts.all), !products.isEmpty else { return }
        var list = StoreProducts.all.compactMap { id in products.first { $0.id == id } }.map { p in
            StoreOption(product: p, label: StoreCopy.optionLabel(name: p.displayName, displayPrice: p.displayPrice, unit: p.subscription?.subscriptionPeriod.unit))
        }
        if let m = list.first(where: { $0.id == StoreProducts.monthly }), let yi = list.firstIndex(where: { $0.id == StoreProducts.yearly }) {
            let y = list[yi].product
            if m.product.priceFormatStyle.currencyCode == y.priceFormatStyle.currencyCode {
                list[yi].note = StoreCopy.yearlyNote(monthly: m.product.price, yearly: y.price, currency: y.priceFormatStyle.currencyCode)
            }
        }
        options = list
    }

    /// 「구독하기」 — 결과는 notice 에 한 줄로.
    func purchase(_ option: StoreOption) async {
        guard !busy else { return }
        busy = true; notice = nil
        defer { busy = false }
        guard AppStore.canMakePayments else { notice = StoreCopy.unavailable; return }
        let token: UUID
        switch await StoreApi.accountToken() {
        case .success(let u): token = u
        case .failure(let e): notice = e.text; return
        }
        // 이 Apple ID 에 우리 상품 구독이 살아 있는데 다른 회원의 표지가 달려 있으면 사지 않는다(2026-12-16 결제 검수 #3).
        // 서버 account-token 은 이 회원의 구독만 보므로 통과한다 — 같은 상품이면 Apple 이 「이미 구독 중」, 다른 기간이면 변경 예약이 된다.
        var entitledTokens: [UUID?] = []
        for await result in Transaction.currentEntitlements {
            if case .verified(let t) = result, StoreProducts.all.contains(t.productID), t.revocationDate == nil {
                entitledTokens.append(t.appAccountToken)
            }
        }
        if StorePurchaseGuard.ownedByOtherAccount(entitled: entitledTokens, mine: token) {
            notice = StoreCopy.otherAccount
            return
        }
        do {
            let result = try await option.product.purchase(options: [.appAccountToken(token)])
            switch result {
            case .success(let verification):
                let outcome = await StoreTransactions.handle(verification)
                notice = outcome.message
                if outcome == .opened { await load() }
            case .pending:
                notice = StoreCopy.pending
            case .userCancelled:
                notice = nil
            @unknown default:
                notice = nil
            }
        } catch {
            notice = StoreCopy.purchaseError(error)
        }
    }

    /// 「구매 복원」 — App Store 와 동기화한 뒤 지금 권리가 있는 거래를 서버로 다시 보낸다.
    func restore() async {
        guard !busy else { return }
        busy = true; notice = nil
        defer { busy = false }
        do { try await AppStore.sync() } catch {
            // 사람이 Apple ID 로그인을 닫았거나 연결이 없다 — 가진 거래로라도 다시 본다
        }
        var outcomes: [StoreVerified] = []
        for await result in Transaction.currentEntitlements {
            if case .verified(let t) = result, !StoreProducts.all.contains(t.productID) { continue }
            outcomes.append(await StoreTransactions.handle(result))
        }
        if outcomes.isEmpty { notice = StoreCopy.restoreNone; return }
        if outcomes.contains(.opened) { notice = StoreCopy.restored; await load(); return }
        // 만료된 옛 거래만 있다 — 「복원할 구독이 없어요」(R3 P2-3)
        if outcomes.allSatisfy({ $0 == .inactive }) { notice = StoreCopy.restoreNone; return }
        notice = outcomes.first { $0 != .inactive }?.message
    }

    /// App Store 의 구독 관리(시스템 화면).
    func manage() async {
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else {
            notice = StoreCopy.manageFailed; return
        }
        do { try await AppStore.showManageSubscriptions(in: scene) } catch { notice = StoreCopy.manageFailed }
        await load()
    }
}
