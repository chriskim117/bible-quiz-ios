import SwiftUI
import UIKit

// 결제 내역(/settings/billing) — 안드로이드 NativeBillingScreen.kt(149-338)·NativeBilling.kt(NativeBillingViewModel)를 옮겼다(2026-12-19).
// 카드 넷: 지금 구독 · 주문(영수증 보기·환불 신청·쪽 넘김) · 환불 신청(신청·처리 내역·거둬들이기·쪽 넘김) · 해지와 환불.
// 서버 API 는 안드로이드가 부르는 것 그대로다:
//   GET /api/subscription · GET /api/native/billing/orders?page= · GET /api/refunds?page= · GET /api/refunds/eligibility?orderId=
//   POST /api/refunds · POST /api/refunds/withdraw · DELETE /api/subscription · DELETE /api/subscription/payment-method
//   GET·POST /api/payment/orders/{id}/receipt
// 2026-12-19 사용자 결정(B2: 안드와 같게)으로 넣었다 — 12-09 에 App Store 3.1.1 을 이유로 뺀 것은 사용자 결정이 아니었다.
// 영수증 「인쇄 · PDF 저장」은 iOS 인쇄 창(UIPrintInteractionController)으로 — 인쇄 미리보기의 공유에서 PDF 로 저장할 수 있다.

// MARK: - 서버 응답

struct BillingTestNotice: Decodable, Equatable {
    var badge: String
    var note: String
}

struct BillingOrder: Decodable, Equatable, Identifiable {
    var id: String
    var merchantUid: String
    var label: String
    var amount: Int
    var status: String
    var provider: String
    var createdAt: String
    var testNotice: BillingTestNotice?
    /// 서버가 정한 회원용 상태 한 줄 — 없으면(옛 서버) status 로 정한다
    var statusLabel: String?
}

/// 404 는 「목록 없음」이 아니라 「목록을 못 받음」이다(안드로이드 BillingOrders 와 같다)
struct BillingOrders: Decodable, Equatable {
    var page: Int
    var pageCount: Int
    var total: Int
    var rows: [BillingOrder]
}

struct BillingRefund: Decodable, Equatable, Identifiable {
    var id: String
    var orderId: String
    var merchantUid: String
    var status: String
    var reason: String
    var createdAt: String
    var updatedAt: String
    var approvedAmount: Int?
    var adminReason: String?
    var completedAt: String?
}

struct BillingRefunds: Decodable, Equatable {
    var page: Int
    var pageCount: Int
    var items: [BillingRefund]
    var openOrderIds: [String]
}

struct BillingRefundInfo: Decodable, Equatable {
    var eligible: Bool
    var explanation: String?
    var estimatedAmount: Int?
    var code: String?
}

struct BillingEligibility: Decodable, Equatable {
    var orderId: String
    var refund: BillingRefundInfo
}

struct BillingBusiness: Decodable, Equatable {
    var name: String
    var representative: String
    var registrationNumber: String
    var mailOrderNumber: String
    var address: String
    var contact: String
    var phone: String
}

struct BillingReceipt: Decodable, Equatable {
    var orderId: String
    var merchantUid: String
    var productLabel: String
    var amount: Int
    var currency: String
    var paidAt: String?
    var servicePeriodStart: String?
    var servicePeriodEnd: String?
    var business: BillingBusiness
    var testNotice: BillingTestNotice?
    var productKind: String?
    var refundPolicyKey: String?
    var giftDays: Int?
    var deliveryNote: String?
    var canResend: Bool?
    var taxNote: String?
}

// MARK: - 문장 — 안드로이드 BillingText·BillingCancelCopy 글자 그대로

enum BillingText {
    static func money(_ amount: Int) -> String {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.locale = Locale(identifier: "ko_KR")
        return "₩" + (f.string(from: NSNumber(value: amount)) ?? String(amount))
    }
    static func date(_ raw: String?) -> String { AccountSubscriptionCopy.date(raw) }
    static let statusLabels = ["paid": "결제 완료", "pending": "결제 확인 중", "failed": "결제 실패", "canceled": "결제 취소", "refunded": "환불 완료"]
    static func status(_ s: String) -> String { statusLabels[s] ?? "결제 상태 확인 필요" }
    static let refundLabels = [
        "requested": "신청 접수 · 검토 대기", "processing": "환불 처리 중", "review_required": "확인 중 · 아직 완료되지 않았어요",
        "completed": "환불 완료", "rejected": "신청 거절 · 사유를 확인해 주세요", "canceled": "신청 취소",
    ]
    static func refundStatus(_ s: String) -> String { refundLabels[s] ?? "처리 상태 확인 필요" }
    static func period(_ r: BillingReceipt) -> String {
        if r.productKind == "gift_pass" || r.refundPolicyKey == "gift_pass" {
            return "선물권 기간: " + (r.giftDays.map { "\($0)일 · " } ?? "") + "받는 사람이 등록할 때 시작"
        }
        return "이용기간: \(date(r.servicePeriodStart)) ~ \(date(r.servicePeriodEnd))"
    }

    /// 주문 한 줄 아래의 「₩6,900 · 2026년 12월 1일 · 결제 완료」
    static func orderLine(_ o: BillingOrder) -> String {
        "\(money(o.amount)) · \(date(o.createdAt)) · \(o.statusLabel ?? status(o.status))"
    }

    /// 영수증 보기 단추가 서는 주문
    static func hasReceipt(_ o: BillingOrder) -> Bool { ["paid", "refunded", "canceled"].contains(o.status) }
    /// 웹 결제(포트원)로 낸 돈이 있는 결제 완료 주문 — 환불 신청 대상(스토어 결제는 스토어 환불 절차)
    static func refundable(_ o: BillingOrder) -> Bool { o.status == "paid" && o.provider == "portone" && o.amount > 0 }

    static let ownOnly = AccountSubscriptionCopy.ownOnly
    static let loginNeeded = "로그인이 필요해요. 구매한 계정으로 로그인해 주세요."
    static let loginToView = "결제 내역은 로그인 후 볼 수 있어요."
    static let noSubscription = "진행 중인 구독이 없어요."
    static let noOrders = "아직 결제한 내역이 없어요."
    static let openRefund = "환불 신청 처리 중 · 신청·처리 내역에서 확인해 주세요."
    static let refundIntro = "환불은 구매한 계정에서 신청해 주세요. 관리자가 구매·사용 내역을 확인한 뒤 원 결제수단으로 처리합니다."
    static let noRefundChoice = "새로 신청할 웹 결제 주문이 없어요. 스토어에서 결제한 상품은 해당 스토어의 환불 절차를 따르고, 그 밖의 경우는 고객지원에 문의해 주세요."
    static let refundHow = "주문에서 「환불 신청」을 누르면 환불 가능 여부를 확인하고 신청할 수 있어요."
    static let noRefunds = "접수한 환불 신청이 없어요."
    static let reviewStarted = "검토가 시작돼 신청을 취소할 수 없어요. 변경이 필요하면 고객지원에 알려 주세요."
    static let withdrawAsk = "이 환불 신청을 거둬들일까요? 검토가 시작되기 전에만 가능해요."
    static let withdrawn = "신청을 거둬들였어요. 같은 주문으로 다시 신청하실 수 있어요."
    static let deleteMethodAsk = "등록된 결제수단을 지울까요? 다시 자동 결제를 시작하려면 결제수단을 새로 등록해야 해요."
    static let methodDeleted = "등록된 결제수단을 지웠어요."
    static let methodRegistered = "결제수단이 등록되어 있어요."
    static let resendAsk = "영수증을 등록된 수신처로 다시 보낼까요?"
    static func stopAsk(_ end: String?) -> String { "자동 결제를 끌까요? \(date(end))까지는 그대로 쓸 수 있어요." }
    static let reasonLabel = "환불 신청 사유"
    static let reasonPlaceholder = "3자 이상 적어 주세요. 카드번호·비밀번호는 적지 마세요."
    static let unusedLabel = "이 주문으로 제공된 유료 기능을 아직 이용하지 않았어요. (해당하는 경우만 선택)"
    static let formNote = "신청만으로 환불이 완료되거나 이용권이 즉시 종료되지는 않아요. 환불 승인 시 해당 구매분의 남은 혜택이 종료됩니다. 사용 여부와 금액은 구매·사용 내역 확인 후 안내합니다."
    static let notEligible = "이 주문은 환불을 신청할 수 없어요. 문의가 있으면 고객지원으로 알려 주세요."
    static func estimate(_ n: Int) -> String { "예상 환불 금액: \(money(n)) · 확정 금액이 아닙니다." }
    static func approved(_ item: BillingRefund) -> String? {
        guard let n = item.approvedAmount else { return nil }
        return "\(item.status == "completed" ? "환불 금액" : "승인 금액 (완료 여부는 처리 상태를 확인해 주세요)"): \(money(n))"
    }
    static func submitted(_ id: String) -> String { "환불 신청이 접수됐어요. 신청 번호: \(id). 아직 환불 완료는 아니에요." }
    static let printFailed = "인쇄 화면을 열지 못했어요. 다시 시도해 주세요."
    static let resent = "영수증을 다시 보냈어요."

    /// 사유는 3~1000자(앞뒤 공백 뺀 길이)
    static func reasonValid(_ reason: String) -> Bool { (3...1000).contains(reason.trimmingCharacters(in: .whitespacesAndNewlines).count) }
    /// 쪽 정보가 말이 되는가 — 아니면 받은 목록을 버린다
    static func pageValid(page: Int, count: Int) -> Bool { count >= 1 && page >= 0 && page < count }
}

/// 「해지와 환불」 칸 문장(안드로이드 BillingCancelCopy) — 출처별로 가른다. 결제를 팔지 않거나 App Store 로 파는 iOS 사정만 다르다:
/// 안드로이드의 토스페이먼츠(ALT_SELL)·Google Play 판매(PLAY_SELL) 문장 자리에 App Store 판매 문장(appleSell)이 온다
enum BillingCancelCopy {
    static let webRenew1 = "· 해지하면 자동 결제만 멈추고, 이미 낸 기간까지는 그대로 쓰실 수 있어요."
    static let webRenew2 = "· 자동 결제는 위 ‘지금 구독’ 칸의 ‘자동 결제 끄기’ 로 언제든 끌 수 있어요."
    static let appleSell = "· 구독은 ‘내 이용권’ 화면에서 시작할 수 있어요. 결제와 해지는 App Store 에서 하고, 환불은 Apple 에 요청해요."
    static let notSold = "· 이 앱에서는 구매를 제공하지 않아요. 이용권이 있는 계정으로 로그인하면 같은 혜택을 이용할 수 있어요."
    static let nothingToCancel = "· 지금 이용권은 자동으로 갱신되지 않아서 따로 해지하실 것이 없어요."
    static let playRefund = "· Google Play 로 결제한 구독의 환불은 Google Play 에 요청해 주세요."
    static let appleRefund = "· App Store 로 결제한 구독의 환불은 Apple(reportaproblem.apple.com)에 요청해 주세요."
    static let refundTail = "· 환불 신청과 처리 결과는 위의 환불 신청·처리 내역에서 확인해 주세요."

    static func lines(source: String?, status: String?, hasPaymentMethod: Bool?, appleIap: Bool) -> [String] {
        var out: [String] = []
        if source == "play" {
            out.append("· " + (status == "canceled" ? "Google Play 정기 결제를 해지했어요. \(AccountSubscriptionCopy.playCanceledNote)" : AccountSubscriptionCopy.playRenewingNote))
            out.append(playRefund)
        } else if source == "apple" {
            out.append("· " + AccountSubscriptionCopy.appleManage)
            out.append(appleRefund)
        } else if status == nil {
            out.append(appleIap ? appleSell : notSold)
        } else if hasPaymentMethod == true {
            out.append(webRenew1); out.append(webRenew2)
        } else {
            out.append(nothingToCancel)
        }
        out.append(refundTail)
        return out
    }
}

/// 영수증 인쇄 본문 — 안드로이드 ReceiptPrintContent.paragraphs 와 같은 순서·글자. 인쇄는 결제·발송 요청을 하지 않는다
enum ReceiptPrintContent {
    static func paragraphs(_ r: BillingReceipt) -> [String] {
        var out = ["성경 퀴즈 노트 영수증"]
        if let t = r.testNotice { out.append("\(t.badge)\n\(t.note)") }
        out.append(r.productLabel)
        out.append("결제 금액: \(BillingText.money(r.amount)) (\(r.currency))")
        out.append("결제일: \(BillingText.date(r.paidAt))\n주문번호: \(r.merchantUid)")
        out.append(BillingText.period(r))
        if let d = r.deliveryNote, !d.trimmingCharacters(in: .whitespaces).isEmpty { out.append(d) }
        if let t = r.taxNote, !t.trimmingCharacters(in: .whitespaces).isEmpty { out.append(t) }
        let b = r.business
        out.append("사업자: \(b.name)\n대표: \(b.representative)\n사업자등록번호: \(b.registrationNumber)\n통신판매업: \(b.mailOrderNumber)\n주소: \(b.address)\n문의: \(b.contact)\n전화: \(b.phone)")
        return out
    }
    static func text(_ r: BillingReceipt) -> String { paragraphs(r).joined(separator: "\n\n") }

    /// iOS 인쇄 창 — 열었으면 true. 미리보기의 공유 단추로 PDF 저장도 된다
    @MainActor
    static func print(_ r: BillingReceipt) -> Bool {
        guard UIPrintInteractionController.isPrintingAvailable else { return false }
        let info = UIPrintInfo(dictionary: nil)
        info.outputType = .general
        info.jobName = "성경 퀴즈 노트 영수증 \(r.merchantUid)"
        let formatter = UISimpleTextPrintFormatter(text: text(r))
        formatter.perPageContentInsets = UIEdgeInsets(top: 48, left: 48, bottom: 48, right: 48)
        let controller = UIPrintInteractionController.shared
        controller.printInfo = info
        controller.printFormatter = formatter
        return controller.present(animated: true, completionHandler: nil)
    }
}

/// 같은 내용으로 다시 보내면 같은 신청 번호를 쓴다 — 서버가 중복 신청을 하나로 본다(안드로이드 RefundTicket). 변경 요청은 스스로 다시 보내지 않는다
final class RefundTicket {
    private var previous: (String, String, Bool)?
    private var requestId: String?

    func body(orderId: String, reason: String, unused: Bool) -> [String: Any] {
        let value = (orderId, reason.trimmingCharacters(in: .whitespacesAndNewlines), unused)
        if previous == nil || previous! != value || requestId == nil {
            previous = value
            requestId = UUID().uuidString.lowercased()
        }
        return ["requestId": requestId!, "orderId": value.0, "reason": value.1, "noUsageConfirmed": value.2]
    }
    func clear() { previous = nil; requestId = nil }
}

// MARK: - 상태

@MainActor
final class BillingHistoryModel: ObservableObject {
    @Published private(set) var loading = true
    @Published private(set) var busy = false
    @Published private(set) var subscription: AccountSubscriptionReply?
    @Published private(set) var subscriptionError: String?
    @Published private(set) var orders: BillingOrders?
    @Published private(set) var ordersError: String?
    @Published private(set) var refunds: BillingRefunds?
    @Published private(set) var refundsError: String?
    @Published private(set) var message: String?
    // 환불 신청 창
    @Published private(set) var selected: BillingOrder?
    @Published private(set) var eligibility: BillingRefundInfo?
    @Published private(set) var eligibilityError: String?
    @Published private(set) var eligibilityLoading = false
    @Published private(set) var reason = ""
    @Published private(set) var unused = false
    // 영수증 창
    @Published private(set) var receipt: BillingReceipt?
    @Published private(set) var receiptOpen = false
    @Published private(set) var receiptError: String?

    private let api: ApiClient
    private let ticket = RefundTicket()
    private var stamp = 0
    private var orderPage = 0
    private var refundPage = 0

    init(api: ApiClient = .shared) { self.api = api }

    var loggedIn: Bool { subscription?.loggedIn == true }
    /// 기간 끝·재시도 남음 — 이용 중 구독이 없고 그릴 수 있을 때만(안드로이드 BillingSubscription.lapsed)
    var lapsed: AccountSubscriptionReply.Lapsed? {
        guard let s = subscription, s.subscription == nil, let l = s.lapsedRetry, l.usable else { return nil }
        return l
    }
    var openOrderIds: Set<String> { Set(refunds?.openOrderIds ?? []) }
    /// 새로 환불 신청할 수 있는 주문(웹 결제·결제 완료·아직 신청 없음)
    var refundChoices: [BillingOrder] { (orders?.rows ?? []).filter { BillingText.refundable($0) && !openOrderIds.contains($0.id) } }

    // MARK: 응답 해석

    /// GET /api/subscription — loggedIn 칸이 있어야 하고, 구독이 있으면 이름·상태가 있어야 받는다(안드로이드 BillingSubscription·BillingPlan)
    nonisolated static func parseSubscription(_ data: Data) -> AccountSubscriptionReply? {
        guard let r = ApiClient.decode(AccountSubscriptionReply.self, data), r.loggedIn != nil else { return nil }
        if let s = r.subscription {
            guard !(s.label ?? "").isEmpty, !(s.status ?? "").isEmpty, s.autoRenew != nil else { return nil }
        }
        return r
    }
    nonisolated static func parseOrders(_ data: Data) -> BillingOrders? {
        guard let o = ApiClient.decode(BillingOrders.self, data), BillingText.pageValid(page: o.page, count: o.pageCount), o.total >= 0 else { return nil }
        return o
    }
    nonisolated static func parseRefunds(_ data: Data) -> BillingRefunds? {
        guard let r = ApiClient.decode(BillingRefunds.self, data), BillingText.pageValid(page: r.page, count: r.pageCount) else { return nil }
        return r
    }
    /// 401 이면 로그인 안내, 아니면 서버 문장, 없으면 [fallback]
    nonisolated static func error(_ r: ApiResult, _ fallback: String) -> String {
        if case .http(401, _) = r { return BillingText.loginNeeded }
        return CommonApi.message(r, fallback)
    }
    /// 변경 요청의 성공 — 2xx 이고 본문이 {"ok":true}
    nonisolated static func ok(_ r: ApiResult) -> Bool {
        guard case .ok(_, let data) = r, let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return false }
        return obj["ok"] as? Bool == true
    }
    nonisolated static func enc(_ s: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return s.addingPercentEncoding(withAllowedCharacters: allowed) ?? s
    }
    private func data(_ r: ApiResult) -> Data? { if case .ok(_, let d) = r { return d }; return nil }

    /// 로그인이 풀렸으면 다른 계정의 내역을 남기지 않는다
    private func sessionExpired(_ r: ApiResult) -> Bool {
        guard case .http(401, _) = r else { return false }
        stamp += 1
        ticket.clear()
        subscription = AccountSubscriptionReply(loggedIn: false)
        subscriptionError = nil
        orders = nil; refunds = nil; ordersError = nil; refundsError = nil
        selected = nil; eligibilityLoading = false
        receipt = nil; receiptOpen = false; receiptError = nil
        message = BillingText.loginNeeded
        loading = false; busy = false
        return true
    }

    // MARK: 읽기

    /// 처음부터 다시 읽는다(「내역 새로고침」·쪽 넘김). 하는 일이 있으면 무시한다 — 계정이 바뀌었을 때만 [force] 로 하던 일을 버리고 읽는다
    func load(orderPage: Int? = nil, refundPage: Int? = nil, force: Bool = false) async {
        guard force || !busy else { return }
        if force {
            // 다른 계정의 신청 번호·쪽을 이어 쓰지 않는다
            ticket.clear()
            self.orderPage = 0
            self.refundPage = 0
        }
        if let orderPage { self.orderPage = max(0, orderPage) }
        if let refundPage { self.refundPage = max(0, refundPage) }
        stamp += 1
        let mine = stamp
        message = nil; subscriptionError = nil; selected = nil; receiptOpen = false
        busy = true
        await reload(mine)
        if mine == stamp { busy = false }
    }

    private func reload(_ mine: Int) async {
        loading = true
        subscription = nil; orders = nil; refunds = nil; receipt = nil
        let res = await api.get("/api/subscription")
        guard mine == stamp else { return }
        let sub: AccountSubscriptionReply?
        if case .http(401, _) = res { sub = AccountSubscriptionReply(loggedIn: false) } else { sub = data(res).flatMap(Self.parseSubscription) }
        guard sub?.loggedIn == true else {
            loading = false
            subscription = sub
            subscriptionError = sub == nil ? Self.error(res, "이용권을 불러오지 못했어요. 다시 시도해 주세요.") : nil
            orders = nil; refunds = nil; ordersError = nil; refundsError = nil; selected = nil
            return
        }
        let api = self.api
        let op = orderPage, rp = refundPage
        async let o = api.get("/api/native/billing/orders?page=\(op)")
        async let r = api.get("/api/refunds?page=\(rp)")
        let (ordersRes, refundsRes) = await (o, r)
        guard mine == stamp else { return }
        if sessionExpired(ordersRes) || sessionExpired(refundsRes) { return }
        let parsedOrders = data(ordersRes).flatMap(Self.parseOrders)
        let parsedRefunds = data(refundsRes).flatMap(Self.parseRefunds)
        if let p = parsedOrders?.page { orderPage = p }
        if let p = parsedRefunds?.page { refundPage = p }
        loading = false
        subscription = sub
        subscriptionError = nil
        orders = parsedOrders
        refunds = parsedRefunds
        ordersError = parsedOrders == nil ? Self.error(ordersRes, "결제 내역을 불러오지 못했어요. 다시 시도하거나 고객지원에 문의해 주세요.") : nil
        refundsError = parsedRefunds == nil ? Self.error(refundsRes, "환불 신청 내역을 불러오지 못했어요. 다시 시도해 주세요.") : nil
    }

    // MARK: 환불 신청

    func canApply(_ o: BillingOrder) -> Bool {
        !loading && !busy && !eligibilityLoading && loggedIn && refunds != nil && BillingText.refundable(o) && !openOrderIds.contains(o.id)
    }

    func select(_ o: BillingOrder) async {
        guard canApply(o) else { return }
        selected = o; eligibility = nil; eligibilityError = nil; eligibilityLoading = true; reason = ""; unused = false; message = nil
        let mine = stamp
        let r = await api.get("/api/refunds/eligibility?orderId=" + Self.enc(o.id))
        guard mine == stamp else { return }
        if sessionExpired(r) { return }
        let parsed = data(r).flatMap { ApiClient.decode(BillingEligibility.self, $0) }.flatMap { $0.orderId == o.id ? $0 : nil }
        var unavailable = false
        if case .http(let status, _) = r, status == 401 || status == 404 { unavailable = true }
        eligibilityLoading = false
        if unavailable { selected = nil }
        eligibility = parsed?.refund
        eligibilityError = parsed == nil ? Self.error(r, "환불 가능 여부를 확인하지 못했어요. 신청하면 서버에서 다시 확인합니다.") : nil
    }

    func setReason(_ v: String) { if !busy { reason = String(v.prefix(1000)) } }
    func setUnused(_ v: Bool) { if !busy { unused = v } }
    func closeForm() { if !busy && !eligibilityLoading { selected = nil } }

    var canSubmit: Bool {
        guard let o = selected else { return false }
        return canApply(o) && eligibility?.eligible != false && BillingText.reasonValid(reason)
    }

    func submit() async {
        guard canSubmit, let o = selected else { return }
        let body = ticket.body(orderId: o.id, reason: reason, unused: unused)
        busy = true; message = nil
        let mine = stamp
        let res = await api.postJSON("/api/refunds", body)
        guard mine == stamp else { return }
        if sessionExpired(res) { return }
        var id: String?
        if case .ok(_, let d) = res { id = (try? JSONSerialization.jsonObject(with: d) as? [String: Any])?["id"] as? String }
        if Self.ok(res), let id, !id.isEmpty {
            ticket.clear()
            selected = nil; reason = ""; unused = false
            message = BillingText.submitted(id)
            refundPage = 0
            await reload(mine)
        } else {
            message = Self.error(res, "신청 결과를 확인하지 못했어요. 먼저 내역을 새로고침해 주세요. 같은 내용으로 다시 신청하면 동일한 신청 번호를 사용합니다.")
        }
        if mine == stamp { busy = false }
    }

    func withdraw(_ id: String) async {
        guard !busy, !loading, refunds?.items.contains(where: { $0.id == id && $0.status == "requested" }) == true else { return }
        await mutate("/api/refunds/withdraw", ["requestId": id], delete: false, success: BillingText.withdrawn)
    }

    // MARK: 자동 결제·결제수단

    func stopRenewal() async {
        let isLapsed = lapsed != nil
        guard subscription?.subscription?.autoRenew == true || isLapsed else { return }
        await mutate("/api/subscription", [:], delete: true, success: isLapsed ? AccountSubscriptionCopy.lapsedStopped : AccountSubscriptionCopy.stopped)
    }

    func deleteMethod() async {
        guard let s = subscription?.subscription, s.autoRenew != true, s.status != "active", s.hasPaymentMethod == true else { return }
        await mutate("/api/subscription/payment-method", [:], delete: true, success: BillingText.methodDeleted)
    }

    private func mutate(_ path: String, _ body: [String: Any], delete: Bool, success: String) async {
        guard !busy, !loading, loggedIn else { return }
        busy = true; message = nil
        let mine = stamp
        let res: ApiResult
        if delete { res = await CommonApi.deleteJSON(path, body, api: api) } else { res = await api.postJSON(path, body) }
        guard mine == stamp else { return }
        if sessionExpired(res) { return }
        message = Self.ok(res) ? success : Self.error(res, "처리 결과를 확인하지 못했어요. 최신 내역을 확인해 주세요.")
        await reload(mine)
        if mine == stamp { busy = false }
    }

    // MARK: 영수증

    func openReceipt(_ o: BillingOrder) async {
        guard !busy, !loading, BillingText.hasReceipt(o) else { return }
        busy = true; receipt = nil; receiptOpen = true; receiptError = nil; message = nil
        let mine = stamp
        let res = await api.get(Self.receiptPath(o.id))
        guard mine == stamp else { return }
        if sessionExpired(res) { return }
        let parsed = data(res).flatMap { ApiClient.decode(BillingReceipt.self, $0) }.flatMap { $0.orderId == o.id ? $0 : nil }
        receipt = parsed
        receiptError = parsed == nil ? Self.error(res, "영수증을 불러오지 못했어요. 잠시 후 다시 시도해 주세요.") : nil
        busy = false
    }

    func closeReceipt() { if !busy { receiptOpen = false; receipt = nil; receiptError = nil } }

    func resendReceipt() async {
        guard let r = receipt, r.canResend == true, !busy else { return }
        busy = true; receiptError = nil
        let mine = stamp
        let res = await api.postJSON(Self.receiptPath(r.orderId), [:])
        guard mine == stamp else { return }
        if sessionExpired(res) { return }
        receiptError = Self.ok(res) ? BillingText.resent : Self.error(res, "지금은 보내지 못했어요. 잠시 후 다시 시도해 주세요.")
        let read = await api.get(Self.receiptPath(r.orderId))
        guard mine == stamp else { return }
        if sessionExpired(read) { return }
        let refreshed = data(read).flatMap { ApiClient.decode(BillingReceipt.self, $0) }.flatMap { $0.orderId == r.orderId ? $0 : nil }
        receipt = refreshed
        if refreshed == nil { receiptError = "최신 영수증을 확인하지 못했어요. 영수증을 다시 열어 주세요." }
        busy = false
    }

    nonisolated static func receiptPath(_ id: String) -> String { "/api/payment/orders/" + enc(id) + "/receipt" }
}

// MARK: - 화면

/// 확인 창 하나 — 문장과 확인했을 때 할 일
private struct BillingAsk: Identifiable {
    let id = UUID()
    let text: String
    let action: () -> Void
}

struct BillingHistoryView: View {
    /// /settings/billing#refunds 로 왔다 — 환불 칸으로 내려간다
    var startAtRefunds = false
    @StateObject private var model = BillingHistoryModel()
    @ObservedObject private var auth = AuthModel.shared
    @ObservedObject private var subscribe = SubscribeAvailability.shared
    @State private var ask: BillingAsk?
    @State private var scrolledToRefunds = false

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text("결제 내역").font(Bq.display(22, relativeTo: .title)).foregroundStyle(Bq.title)
                        .accessibilityAddTraits(.isHeader)
                    if let m = model.message { notice(m) }
                    if let e = model.subscriptionError { notice(e) }
                    // 조회에 실패하면 카드들이 그려지지 않는다 — 다시 시도할 길을 오류 바로 아래에
                    if !model.loading && model.subscription == nil {
                        Button("내역 새로고침") { Task { await model.load() } }
                            .buttonStyle(SecondaryButtonStyle()).disabled(model.busy)
                    }
                    if !model.loading && model.subscription?.loggedIn == false {
                        VStack(spacing: 4) {
                            Text(BillingText.loginToView).font(.body).foregroundStyle(Bq.muted)
                            NavigationLink(value: CommonRoute.login(deleted: false, next: "/settings/billing")) {
                                Text("로그인하러 가기").font(.body).foregroundStyle(Bq.accentStrong).underline()
                            }
                            .accessibilityIdentifier("billing.login")
                        }
                        .frame(maxWidth: .infinity)
                    }
                    if model.loading && model.subscription == nil {
                        Text("조회 중…").font(.body).foregroundStyle(Bq.muted)
                    }
                    if model.loggedIn {
                        currentCard
                        ordersCard
                        refundsCard.id("refunds")
                        cancelCard
                    }
                }
                .padding(.horizontal, 20).padding(.vertical, 24)
            }
            .onChange(of: model.refunds != nil) { ready in
                guard ready, startAtRefunds, !scrolledToRefunds else { return }
                scrolledToRefunds = true
                withAnimation { proxy.scrollTo("refunds", anchor: .top) }
            }
        }
        .background(Bq.page.ignoresSafeArea())
        .navigationTitle("결제 내역")
        .navigationBarTitleDisplayMode(.inline)
        // 사람이 바뀌면(로그인·로그아웃) 처음부터 — 다른 계정의 내역을 남기지 않는다
        .task(id: auth.user?.userCode ?? "guest") { await model.load(force: true) }
        .refreshable { await model.load() }
        .alert("확인해 주세요", isPresented: Binding(get: { ask != nil }, set: { if !$0 { ask = nil } }), presenting: ask) { a in
            Button("확인") { a.action() }
            Button("취소", role: .cancel) {}
        } message: { a in
            Text(a.text)
        }
        .sheet(isPresented: Binding(get: { model.selected != nil }, set: { if !$0 { model.closeForm() } })) {
            RefundFormSheet(model: model)
        }
        .sheet(isPresented: Binding(get: { model.receiptOpen }, set: { if !$0 { model.closeReceipt() } })) {
            ReceiptSheet(model: model)
        }
    }

    // MARK: 카드

    private var currentCard: some View {
        let sub = model.subscription?.subscription
        return VStack(alignment: .leading, spacing: 8) {
            heading("지금 구독")
            if sub == nil, let l = model.lapsed {
                // 이용 중으로 그리지 않는다 — 서버 안내 그대로 + 자동 결제 끄기(안드로이드 2026-11-20 알림 공백 P1)
                Text(l.label ?? "").font(.body).foregroundStyle(Bq.title)
                box(l.notice?.body ?? "", fg: Bq.bad)
                actionButton("자동 결제 끄기", enabled: !model.busy) {
                    ask = BillingAsk(text: AccountSubscriptionCopy.lapsedStopAsk(l)) { Task { await model.stopRenewal() } }
                }
            } else if sub == nil, let h = model.subscription?.hold {
                // Google Play 보류·일시중지 — 서버 문장(아이폰에서는 Google Play 관리 화면을 열 수 없어 단추는 두지 않는다)
                Text(h.message ?? "").font(.body).foregroundStyle(Bq.body)
            } else if let s = sub {
                Text(s.label ?? "").font(.body).foregroundStyle(Bq.title)
                if s.source == "play" {
                    let retrying = s.status == "past_due"
                    let renews = s.status != "canceled"
                    term(retrying ? "결제 재시도 마감" : renews ? "Google Play 갱신일" : "이용 가능한 마지막 날", BillingText.date(s.currentPeriodEnd))
                    Text(retrying ? AccountSubscriptionCopy.playRetrying : renews ? AccountSubscriptionCopy.playRenewingNote : "Google Play 정기 결제를 해지했어요. \(AccountSubscriptionCopy.playCanceledNote)")
                        .font(.body).foregroundStyle(Bq.muted)
                    if let d = s.deferredChange?.message, !d.isEmpty { Text(d).font(.body).foregroundStyle(Bq.body) }
                    Text(BillingText.ownOnly).font(.body).foregroundStyle(Bq.muted)
                } else if s.source == "apple" {
                    let retrying = s.status == "past_due"
                    let renews = s.status != "canceled"
                    term(retrying ? "결제 재시도 마감" : renews ? "App Store 갱신일" : "이용 가능한 마지막 날", BillingText.date(s.currentPeriodEnd))
                    Text(retrying ? AccountSubscriptionCopy.appleRetrying : AccountSubscriptionCopy.appleManage).font(.body).foregroundStyle(Bq.muted)
                    Text(BillingText.ownOnly).font(.body).foregroundStyle(Bq.muted)
                } else {
                    let on = s.autoRenew == true
                    term(on ? "다음 결제일" : "이용 가능한 마지막 날", BillingText.date(s.currentPeriodEnd))
                    if on, let amount = s.nextChargeAmount { term("청구 금액", BillingText.money(amount)) }
                    if let m = s.paymentMethodSummary { term("결제수단", m) }
                    if s.hasPaymentMethod == true && s.paymentMethodSummary == nil {
                        Text(BillingText.methodRegistered).font(.body).foregroundStyle(Bq.muted)
                    }
                    if let n = s.notice {
                        Text(n.title ?? "").font(.body).foregroundStyle(Bq.body)
                        Text(n.body ?? "").font(.body).foregroundStyle(Bq.body)
                    }
                    Text(BillingText.ownOnly).font(.body).foregroundStyle(Bq.muted)
                    if on {
                        actionButton("자동 결제 끄기", enabled: !model.busy) {
                            ask = BillingAsk(text: BillingText.stopAsk(s.currentPeriodEnd)) { Task { await model.stopRenewal() } }
                        }
                    }
                    if !on && s.status != "active" && s.hasPaymentMethod == true {
                        actionButton("결제수단 삭제", enabled: !model.busy) {
                            ask = BillingAsk(text: BillingText.deleteMethodAsk) { Task { await model.deleteMethod() } }
                        }
                    }
                }
            } else {
                Text(BillingText.noSubscription).font(.body).foregroundStyle(Bq.muted)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .bqCard()
        .accessibilityIdentifier("billing.current")
    }

    private var ordersCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            heading("주문")
            if let e = model.ordersError { notice(e) }
            if let orders = model.orders {
                if orders.rows.isEmpty { Text(BillingText.noOrders).font(.body).foregroundStyle(Bq.muted) }
                ForEach(Array(orders.rows.enumerated()), id: \.element.id) { index, order in
                    if index > 0 { Divider() }
                    orderRow(order)
                }
                pager(page: orders.page, count: orders.pageCount, label: "결제") { n in Task { await model.load(orderPage: n) } }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .bqCard()
        .accessibilityIdentifier("billing.orders")
    }

    private func orderRow(_ order: BillingOrder) -> some View {
        let open = model.openOrderIds.contains(order.id)
        return VStack(alignment: .leading, spacing: 6) {
            if let t = order.testNotice { notice("\(t.badge) · \(t.note)") }
            Text(order.label).font(.body).foregroundStyle(Bq.title)
            Text(BillingText.orderLine(order)).font(.body).foregroundStyle(Bq.muted)
            Text(order.merchantUid).font(.body.monospaced()).foregroundStyle(Bq.body).textSelection(.enabled)
            if open { Text(BillingText.openRefund).font(.body).foregroundStyle(Bq.muted) }
            HStack(spacing: 8) {
                if BillingText.hasReceipt(order) {
                    actionButton("영수증 보기", enabled: !model.busy) { Task { await model.openReceipt(order) } }
                }
                if !open && BillingText.refundable(order) {
                    actionButton("환불 신청", enabled: model.canApply(order)) { Task { await model.select(order) } }
                }
            }
        }
        .padding(.vertical, 10)
    }

    private var refundsCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("환불 신청").font(.body.weight(.bold)).foregroundStyle(Bq.title).accessibilityAddTraits(.isHeader)
                Spacer()
                actionButton(model.loading ? "조회 중…" : "내역 새로고침", enabled: !model.busy) { Task { await model.load() } }
            }
            Text(BillingText.refundIntro).font(.body).foregroundStyle(Bq.body)
            NavigationLink(value: CommonRoute.legal(document: "refund-policy", anchor: nil)) {
                Text("환불 정책 보기").font(.body).foregroundStyle(Bq.accentStrong).underline()
            }
            if let e = model.refundsError { notice(e) }
            if model.orders != nil && model.refundChoices.isEmpty {
                Text(BillingText.noRefundChoice).font(.body).foregroundStyle(Bq.muted)
                NavigationLink(value: CommonRoute.support) {
                    Text("고객지원").font(.body).foregroundStyle(Bq.muted).underline()
                }
            }
            if !model.refundChoices.isEmpty { Text(BillingText.refundHow).font(.body).foregroundStyle(Bq.muted) }
            Divider()
            Text("신청·처리 내역").font(.body.weight(.bold)).foregroundStyle(Bq.title).accessibilityAddTraits(.isHeader)
            if let refunds = model.refunds {
                if refunds.items.isEmpty { Text(BillingText.noRefunds).font(.body).foregroundStyle(Bq.muted) }
                ForEach(refunds.items) { item in refundRow(item) }
                pager(page: refunds.page, count: refunds.pageCount, label: "신청") { n in Task { await model.load(refundPage: n) } }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .bqCard()
        .accessibilityIdentifier("billing.refunds")
    }

    private func refundRow(_ item: BillingRefund) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(BillingText.refundStatus(item.status)).font(.body.weight(.bold)).foregroundStyle(Bq.title)
            VStack(alignment: .leading, spacing: 2) {
                Text("주문 \(item.merchantUid)").font(.body.monospaced()).foregroundStyle(Bq.body)
                Text("신청 \(item.id)").font(.body).foregroundStyle(Bq.muted)
            }
            .textSelection(.enabled)
            Text("접수 \(BillingText.date(item.createdAt)) · 갱신 \(BillingText.date(item.updatedAt))").font(.body).foregroundStyle(Bq.muted)
            Text("신청 사유: \(item.reason)").font(.body).foregroundStyle(Bq.body)
            if let a = BillingText.approved(item) { Text(a).font(.body.weight(.bold)).foregroundStyle(Bq.body) }
            if let a = item.adminReason { Text("관리자 안내: \(a)").font(.body).foregroundStyle(Bq.body) }
            if let c = item.completedAt { Text("완료 \(BillingText.date(c))").font(.body).foregroundStyle(Bq.body) }
            if item.status == "requested" {
                actionButton("신청 취소(거둬들이기)", enabled: !model.busy) {
                    ask = BillingAsk(text: BillingText.withdrawAsk) { Task { await model.withdraw(item.id) } }
                }
            }
            if ["processing", "review_required"].contains(item.status) {
                Text(BillingText.reviewStarted).font(.body).foregroundStyle(Bq.muted)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Bq.line, lineWidth: 1))
    }

    private var cancelCard: some View {
        let s = model.subscription?.subscription
        return VStack(alignment: .leading, spacing: 8) {
            heading("해지와 환불")
            ForEach(BillingCancelCopy.lines(source: s?.source, status: s?.status, hasPaymentMethod: s?.hasPaymentMethod, appleIap: subscribe.available), id: \.self) { line in
                Text(line).font(.body).foregroundStyle(Bq.body)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .bqCard()
    }

    // MARK: 조각

    private func heading(_ text: String) -> some View {
        Text(text).font(Bq.display(17, relativeTo: .headline)).foregroundStyle(Bq.title).accessibilityAddTraits(.isHeader)
    }

    private func term(_ label: String, _ value: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text(label).foregroundStyle(Bq.muted)
            Text(value).bold().foregroundStyle(Bq.body)
        }
        .font(.body)
        .accessibilityElement(children: .combine)
    }

    private func notice(_ text: String) -> some View {
        Text(text).font(.body).foregroundStyle(Bq.body).accessibilityAddTraits(.updatesFrequently)
    }

    private func box(_ text: String, fg: Color) -> some View {
        Text(text).font(.body).foregroundStyle(fg)
            .padding(.horizontal, 14).padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(fg.opacity(0.08), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func actionButton(_ title: String, enabled: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.body).foregroundStyle(Bq.body)
                .padding(.horizontal, 12).frame(minHeight: 44)
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Bq.line, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.5)
    }

    @ViewBuilder
    private func pager(page: Int, count: Int, label: String, go: @escaping (Int) -> Void) -> some View {
        if count > 1 {
            HStack {
                Button("이전 \(label)") { go(page - 1) }.disabled(model.busy || page <= 0)
                Spacer()
                Text("\(page + 1) / \(count)").font(.body).foregroundStyle(Bq.muted)
                Spacer()
                Button("다음 \(label)") { go(page + 1) }.disabled(model.busy || page + 1 >= count)
            }
            .font(.body)
            .foregroundStyle(Bq.accentStrong)
            .frame(minHeight: 44)
        }
    }
}

/// 환불 신청 창 — 안드로이드 AlertDialog「환불 신청」과 같은 내용(가능 여부·예상 금액·사유·미사용 확인·안내)
private struct RefundFormSheet: View {
    @ObservedObject var model: BillingHistoryModel

    var body: some View {
        NavigationStack {
            Form {
                if let order = model.selected {
                    Section {
                        Text("\(order.label) · \(BillingText.money(order.amount))\n\(order.merchantUid)").font(.body).textSelection(.enabled)
                        if model.eligibilityLoading { Text("환불 가능 여부를 확인하고 있어요…").font(.body).foregroundStyle(Bq.muted) }
                        if let e = model.eligibilityError { Text(e).font(.body) }
                        if let x = model.eligibility?.explanation { Text(x).font(.body) }
                        if let n = model.eligibility?.estimatedAmount { Text(BillingText.estimate(n)).font(.body) }
                    }
                    if model.eligibility?.eligible == false {
                        Section { Text(BillingText.notEligible).font(.body) }
                    } else {
                        Section(BillingText.reasonLabel) {
                            TextField(BillingText.reasonPlaceholder, text: Binding(get: { model.reason }, set: { model.setReason($0) }), axis: .vertical)
                                .lineLimit(3...8)
                                .disabled(model.busy)
                                .accessibilityLabel(BillingText.reasonLabel)
                        }
                        Section {
                            Toggle(isOn: Binding(get: { model.unused }, set: { model.setUnused($0) })) {
                                Text(BillingText.unusedLabel).font(.body)
                            }
                            .disabled(model.busy)
                            Text(BillingText.formNote).font(.footnote).foregroundStyle(Bq.muted)
                        }
                    }
                    if let m = model.message { Section { Text(m).font(.body) } }
                }
            }
            .navigationTitle("환불 신청")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("닫기") { model.closeForm() }.disabled(model.busy || model.eligibilityLoading)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(model.busy ? "접수 중…" : "환불 신청 접수") { Task { await model.submit() } }
                        .disabled(!model.canSubmit)
                }
            }
        }
        .interactiveDismissDisabled(model.busy || model.eligibilityLoading)
    }
}

/// 영수증 창 — 안드로이드 AlertDialog「영수증」: 상품·금액·결제일·주문번호·이용기간·사업자 정보·환불 정책·다시 보내기·인쇄
private struct ReceiptSheet: View {
    @ObservedObject var model: BillingHistoryModel
    @State private var printError: String?
    @State private var showPolicy = false
    /// 「영수증 다시 보내기」 확인 창 — 시트 위에서 띄운다(아래 화면의 alert 는 시트가 떠 있으면 보이지 않는다)
    @State private var askResend = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if model.busy && model.receipt == nil { Text("불러오는 중…").font(.body).foregroundStyle(Bq.muted) }
                    if let e = model.receiptError { Text(e).font(.body).foregroundStyle(Bq.body) }
                    if let e = printError { Text(e).font(.body).foregroundStyle(Bq.body) }
                    if let r = model.receipt {
                        ForEach(Array(ReceiptPrintContent.paragraphs(r).dropFirst().enumerated()), id: \.offset) { _, p in
                            Text(p).font(.body).foregroundStyle(Bq.body)
                        }
                        .textSelection(.enabled)
                        Button("환불 정책 보기") { showPolicy = true }
                            .font(.body).foregroundStyle(Bq.accentStrong).underline()
                            .disabled(model.busy)
                        if r.canResend == true {
                            Button("영수증 다시 보내기") { askResend = true }
                            .buttonStyle(SecondaryButtonStyle())
                            .disabled(model.busy)
                        }
                        Button("인쇄 · PDF 저장") {
                            printError = ReceiptPrintContent.print(r) ? nil : BillingText.printFailed
                        }
                        .buttonStyle(SecondaryButtonStyle())
                        .disabled(model.busy)
                        .accessibilityIdentifier("billing.receipt.print")
                        ShareLink(item: ReceiptPrintContent.text(r)) {
                            Text("영수증 내용 공유").font(.body).foregroundStyle(Bq.accentStrong).underline()
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(20)
            }
            .background(Bq.page.ignoresSafeArea())
            .navigationTitle("영수증")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("닫기") { model.closeReceipt() }.disabled(model.busy)
                }
            }
            .alert("확인해 주세요", isPresented: $askResend) {
                Button("확인") { Task { await model.resendReceipt() } }
                Button("취소", role: .cancel) {}
            } message: {
                Text(BillingText.resendAsk)
            }
            .sheet(isPresented: $showPolicy) {
                NavigationStack {
                    HelpLegalView(document: "refund-policy", anchor: nil)
                        .toolbar { ToolbarItem(placement: .cancellationAction) { Button("닫기") { showPolicy = false } } }
                }
            }
        }
        .interactiveDismissDisabled(model.busy)
    }
}
