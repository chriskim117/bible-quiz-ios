import SwiftUI

// 내 계정의 「구독」·「내 구독」 칸 — 안드로이드 Account.kt 의 구독 줄(planLabel·「구독 관리」)과 SubscriptionSection(웹 components/SubscriptionCard
// + AutoRenewToggle)을 옮겼다(2026-12-09 G3 동등 적용). 서버 GET /api/subscription·DELETE /api/subscription.
// App Store 로 산 구독의 관리(갱신·해지)는 「내 이용권」(StoreSubscriptionView)이 맡는다 — 여기서는 상태만 말한다.
// 웹에서 산 자동결제(billing)는 안드로이드처럼 이 화면에서 「자동 결제 끄기」만 할 수 있다(켜기·결제수단 바꾸기는 없다 — 앱은 결제를 팔지 않는다).

/// GET /api/subscription — 계정 화면이 읽는 몫(안드로이드 SubscriptionReply·SubscriptionInfo·LapsedRetryInfo). 모르는 필드는 무시한다.
struct AccountSubscriptionReply: Decodable, Equatable {
    struct Notice: Decodable, Equatable {
        var kind: String?
        var title: String?
        var body: String?
        var daysLeft: Int?
    }

    struct Info: Decodable, Equatable {
        var label: String?
        var status: String?
        var autoRenew: Bool?
        var currentPeriodEnd: String?
        var daysLeft: Int?
        var hasPaymentMethod: Bool?
        var paymentMethodSummary: String?
        var notice: Notice?
        var canResume: Bool?
        var source: String?
        var nextChargeAt: String?
        /// 다음 청구 금액(원) — 결제 내역 「지금 구독」의 「청구 금액」(안드로이드 BillingPlan.nextChargeAmount)
        var nextChargeAmount: Int?
        /// 구독 구분(paid·gift·invite·open_event) — 무상 구분이면 만료 안내를 서버 문장으로
        var originCode: String?
        var plan: String?
        var upcomingPaid: StoreSubscriptionStatus.Upcoming?
        /// Google Play 구독의 기간 끝 바꾸기 예약(월간↔연간, 2026-12-16) — 서버 lib/payment/play-deferred-change. message 를 그대로 보인다
        var deferredChange: DeferredChange?
    }

    struct DeferredChange: Decodable, Equatable {
        var plan: String?
        var label: String?
        var startsAt: String?
        var message: String?
    }

    /// 기간은 끝났고 재시도가 남은 자동결제(서버 lib/payment/lapsed-retry) — subscription 은 null 로 온다
    struct Lapsed: Decodable, Equatable {
        var label: String?
        var status: String?
        var lapsed: Bool?
        var currentPeriodEnd: String?
        var nextChargeAt: String?
        var hasPaymentMethod: Bool?
        var paymentMethodSummary: String?
        var notice: Notice?

        /// 그릴 수 있는 값인가 — 표지·잠긴 날·안내 본문이 모두 있어야 한다(안드로이드 LapsedRetryInfo.usable)
        var usable: Bool {
            lapsed == true && !(label ?? "").trimmingCharacters(in: .whitespaces).isEmpty
                && !(notice?.body ?? "").trimmingCharacters(in: .whitespaces).isEmpty
                && CommonDate.parse(currentPeriodEnd ?? "") != nil
        }
    }

    /// Google Play 보류·일시중지(안드로이드 PlayHoldInfo, 2026-12-16) — 혜택은 닫혔지만 Google 이 되살릴 수 있다.
    /// 새로 사면 되살아난 옛 구독과 두 번 청구된다(서버 prepare 도 막는다) — 구독하기 대신 서버 문장을 보인다
    struct PlayHold: Decodable, Equatable {
        var state: String?
        var message: String?
    }

    var subscription: Info?
    var loggedIn: Bool?
    var lapsedRetry: Lapsed?
    /// 마지막 구독의 구분 — 구독이 없을 때 무상 체험이 끝났다고 말할지 고른다
    var lastOriginCode: String?
    var playHold: PlayHold?

    /// 그릴 수 있는 보류 — 이용 중 구독이 없고 서버 문장이 있을 때만(안드로이드 BillingSubscription.hold)
    var hold: PlayHold? {
        guard subscription == nil, let h = playHold, !(h.message ?? "").trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
        return h
    }

    /// 안드로이드 AccountViewModel.subscription — subscription·loggedIn 칸이 다 있고, 로그인했고, 구독이 있으면 이름·상태·끝날이
    /// 읽혀야 받는다. 재시도 정보는 구독이 없고 그릴 수 있을 때만 남긴다. 아니면 nil(「확인하지 못했어요」).
    static func parse(_ data: Data) -> AccountSubscriptionReply? {
        guard let raw = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              raw.keys.contains("subscription"), raw.keys.contains("loggedIn"),
              var r = ApiClient.decode(AccountSubscriptionReply.self, data), r.loggedIn == true else { return nil }
        if let s = r.subscription {
            guard !(s.label ?? "").trimmingCharacters(in: .whitespaces).isEmpty,
                  !(s.status ?? "").trimmingCharacters(in: .whitespaces).isEmpty,
                  CommonDate.parse(s.currentPeriodEnd ?? "") != nil else { return nil }
        }
        if r.subscription != nil || r.lapsedRetry?.usable != true { r.lapsedRetry = nil }
        return r
    }
}

/// 계정 화면 구독 칸의 문장 — 안드로이드 Account.kt SubscriptionCopy·SubscriptionSection 과 글자 그대로(시험이 잠근다)
enum AccountSubscriptionCopy {
    /// 무상 구분 — 서버 isComplimentaryOrigin 과 같은 둘
    static let complimentary: Set<String> = ["open_event", "invite"]
    static let appleSource = "결제와 해지는 아이폰의 App Store 에서 해요"
    static let appleManage = "App Store 구독은 아이폰의 설정 › Apple ID › 구독에서 관리해요. 해지해도 남은 기간은 그대로 쓰실 수 있어요."
    static let playRenewingNote = "해지·결제수단 변경은 Google Play 에서 해요. 해지해도 남은 기간은 그대로 쓰실 수 있어요."
    static let playCanceledNote = "끝나기 전에는 Google Play 에서 「정기 결제 재개」를 누르면 다시 이어져요."
    static let ownOnly = "구독은 내 계정에만 적용돼요. 모임 조원에게는 따로 적용되지 않아요."
    static var keepAfter: String { bqCopy("심은 말씀과 기록, 열매, 달란트는 그대로 남아요. 지워지지 않아요.") }
    static var offAfter: String { bqCopy("그날이 지나면 해설·듣기·나눔 쓰기만 멈춰요. 심은 말씀과 기록, 열매, 달란트는 그대로 남아요.") }
    static let stopAsk = "자동 결제를 끌까요? 만료일까지는 그대로 쓸 수 있어요."
    static let stopLabel = "자동 결제 끄기"
    static let stopDismiss = "그대로 둘게요"
    static let stopped = "자동 결제를 껐어요. 만료일까지 그대로 쓸 수 있어요."
    static let lapsedStopped = "자동 결제를 껐어요. 다시 결제를 시도하지 않아요."
    static let stopUnknown = "자동 결제 변경 결과를 확인하지 못했어요. 계정을 다시 확인해 주세요."
    static let recheckFailed = "변경 후 이용권을 확인하지 못했어요. 계정을 다시 확인해 주세요."

    /// 「2026년 12월 27일」(한국 날짜) — 못 읽으면 「-」(안드로이드 BillingText.date)
    static func date(_ raw: String?) -> String {
        let s = CommonDate.label(raw ?? "")
        return s.isEmpty ? "-" : s
    }

    /// 「오후 3:00」(한국 시각) — 안드로이드 PlayManage.clock(「a h:mm」, ko)
    static func clock(_ iso: String?) -> String {
        guard let d = CommonDate.parse(iso ?? "") else { return "" }
        let f = DateFormatter()
        f.locale = Locale(identifier: "ko_KR")
        f.timeZone = TimeZone(identifier: "Asia/Seoul")
        f.dateFormat = "a h:mm"
        return f.string(from: d)
    }

    static func appleLine(renews: Bool, end: String) -> String {
        renews ? "App Store 정기 결제 · \(end)에 App Store 가 갱신해요" : "App Store 정기 결제 해지됨 · \(end)까지 이용"
    }

    static func sourceLine(_ source: String?) -> String? {
        switch source {
        case "billing": return "자동결제로 이어지는 이용권"
        case "one_time": return "1회 결제라 자동으로 갱신되지 않아요"
        case "gift_pass": return "코드로 받은 기간이라 자동으로 갱신되지 않아요"
        case "promo": return "이벤트로 받은 기간이라 자동으로 갱신되지 않아요"
        case "play": return "결제와 해지는 Google Play 에서 해요"
        case "apple": return appleSource
        default: return nil
        }
    }

    /// 구독이 없는데 마지막 구분이 무상이면 — 서버 consumptionOnly 의 끝난 체험 문장(권유 단추 없음)
    static func trialOver(_ lastOriginCode: String?) -> (title: String, body: String)? {
        switch lastOriginCode {
        case "open_event": return ("체험이 끝났어요", bqCopy("오픈 이벤트로 열어 두었던 기능이 잠겼어요. 심은 말씀과 기록은 그대로 남아요."))
        case "invite": return ("체험이 끝났어요", bqCopy("초대권으로 열어 두었던 기능이 잠겼어요. 심은 말씀과 기록은 그대로 남아요."))
        default: return nil
        }
    }

    /// 무상 구분이고 서버 예고(제목)가 왔으면 서버 문장이 앱의 만료 안내를 대신한다
    static func serverNoticeWins(_ s: AccountSubscriptionReply.Info) -> Bool {
        complimentary.contains(s.originCode ?? "") && !(s.notice?.title ?? "").trimmingCharacters(in: .whitespaces).isEmpty
    }

    /// 끄기 확인 — 기간이 이미 끝났으니 「그때까지 그대로」를 약속하지 않는다(안드로이드 lapsedStopAsk)
    static func lapsedStopAsk(_ l: AccountSubscriptionReply.Lapsed) -> String {
        let retry = l.nextChargeAt.map { "\(date($0))의 재시도" } ?? "남은 재시도"
        return "자동 결제를 끌까요? \(retry)를 하지 않아요. 구독 기능은 \(date(l.currentPeriodEnd))부터 이미 잠겨 있어요."
    }

    /// 「구독」 칸의 이름 — 회원 정보에 플랜이 있으면 서버 표기(label), 못 읽었으면 「구독 상품」(안드로이드 planLabel)
    static func planLabel(userPlan: String?, reply: AccountSubscriptionReply?) -> String? {
        guard userPlan != nil else { return nil }
        let label = reply?.subscription?.label?.trimmingCharacters(in: .whitespaces) ?? ""
        return label.isEmpty ? "구독 상품" : label
    }

    /// 회원 칸 둘째 줄 — 「내 코드 ABC  ·  베이직 월간 구독 중 🌿」 / 「…  ·  무료 이용 중」
    static func memberLine(userCode: String?, planLabel: String?) -> String {
        "내 코드 \(userCode ?? "-")  ·  " + (planLabel.map { "\($0) 구독 중 🌿" } ?? "무료 이용 중")
    }

    /// 「구독」 칸 굵은 줄
    static func planLine(_ planLabel: String?) -> String { planLabel.map { "\($0) 이용 중" } ?? bqCopy("무료로 이용 중이에요") }

    // MARK: 이용 중 구독 한 건의 판단 — 안드로이드 SubscriptionSection 과 같은 순서

    static func hasAutoPay(_ s: AccountSubscriptionReply.Info) -> Bool {
        s.autoRenew == true || s.canResume == true || s.source == "billing"
    }
    static func playRenews(_ s: AccountSubscriptionReply.Info) -> Bool { s.source == "play" && s.status != "canceled" }
    static func appleRenews(_ s: AccountSubscriptionReply.Info) -> Bool { s.source == "apple" && s.status != "canceled" }
    static func viaKakao(_ s: AccountSubscriptionReply.Info) -> Bool { (s.paymentMethodSummary ?? "").contains("카카오페이") }

    /// 남은 날 — 스스로 갱신되는 구독(자동결제·Play·App Store)은 세지 않는다
    static func left(_ s: AccountSubscriptionReply.Info) -> Int? {
        (s.autoRenew == true || playRenews(s) || appleRenews(s)) ? nil : s.daysLeft
    }
    static func endingSoon(_ s: AccountSubscriptionReply.Info) -> Bool {
        guard let l = left(s) else { return false }
        return (0...7).contains(l) && !serverNoticeWins(s)
    }
    static func ended(_ s: AccountSubscriptionReply.Info) -> Bool {
        guard let l = left(s) else { return false }
        return l < 0 && !serverNoticeWins(s)
    }

    /// 카드 맨 위 굵은 줄 — 자동결제 여부와 날짜
    static func headline(_ s: AccountSubscriptionReply.Info) -> String {
        let end = date(s.currentPeriodEnd)
        if s.status == "past_due" && s.autoRenew == true { return "자동결제 켜짐 · 결제가 실패해 \(date(s.nextChargeAt ?? s.currentPeriodEnd))에 다시 시도해요" }
        if s.autoRenew == true { return "자동결제 켜짐 · \(end)에 같은 금액으로 결제 예정" }
        // 스토어 결제 유예(past_due) — 「갱신해요」가 아니라 결제가 실패해 다시 시도 중이다(2026-12-16 앱 QA P2-3, 안드로이드와 같은 줄)
        if s.source == "play" && s.status == "past_due" { return "Google Play 결제 실패 · \(end)까지 다시 시도해요 · 결제수단 확인" }
        if s.source == "apple" && s.status == "past_due" { return "App Store 결제 실패 · \(end)까지 다시 시도해요 · 결제 수단 확인" }
        if playRenews(s) { return "Google Play 정기 결제 · \(end)에 Google Play 가 갱신해요" }
        if s.source == "play" { return "Google Play 정기 결제 해지됨 · \(end)까지 이용" }
        if s.source == "apple" { return appleLine(renews: appleRenews(s), end: end) }
        return "\(hasAutoPay(s) ? "자동결제 꺼짐" : "자동결제 없음") · \(end)까지 이용"
    }

    /// 굵은 줄 아래 — 출처 + 「구독은 내 계정에만…」
    static func ownLine(_ s: AccountSubscriptionReply.Info) -> String {
        (sourceLine(s.source).map { "\($0) · " } ?? "") + ownOnly
    }

    /// App Store 결제 재시도 중 — lib/payment/already-subscribed.ts APPLE_RETRYING_MESSAGE 와 글자까지 같다(시험이 잠근다)
    static let appleRetrying = "App Store 결제가 되지 않아 Apple 이 다시 시도하고 있어요. 아이폰 설정 › Apple 계정 › 구독에서 결제 수단을 확인해 주세요."

    /// Google Play 결제 재시도 중 — 안드로이드 PlayManage.RETRYING_NOTE 와 글자까지 같다(시험이 잠근다)
    static let playRetrying = "결제가 되지 않아 Google Play 가 다시 시도하고 있어요. Google Play 에서 결제수단을 확인해 주세요. 그 전까지는 그대로 쓰실 수 있어요."

    /// 재시도 중(past_due) 빨간 상자
    static func pastDue(_ s: AccountSubscriptionReply.Info) -> String? {
        guard s.status == "past_due" else { return nil }
        // App Store 유예·재시도(2026-12-16 결제 검수 #4) — 고칠 곳은 카드가 아니라 App Store 결제 수단이다(서버 APPLE_RETRYING_MESSAGE 와 같은 말)
        if s.source == "apple" { return appleRetrying }
        // Google Play 유예 — 웹 카드 문장(「카드 상태를 확인」)이 나오던 것(2026-12-16 앱 QA P2-3). 안드로이드 PlayManage.RETRYING_NOTE 와 같은 글자
        if s.source == "play" { return playRetrying }
        let when = s.nextChargeAt.map { " · \(date($0))에 다시 시도해요" } ?? ""
        return "자동 결제가 실패했어요\(when). \(viaKakao(s) ? "카카오페이 잔액과 연결된 카드를" : "카드 상태(잔액·유효기간)를") 확인해 주세요."
    }

    /// 곧 끝남·끝남 앰버 상자의 첫 줄
    static func ending(_ s: AccountSubscriptionReply.Info) -> String? {
        let end = date(s.currentPeriodEnd)
        if ended(s) { return "구독이 \(end)에 끝났어요. 해설과 나눔 쓰기가 멈춰 있어요." }
        guard endingSoon(s), let l = left(s) else { return nil }
        if l == 0 { return "구독이 오늘 \(clock(s.currentPeriodEnd))에 끝나요. 그 뒤에는 해설과 나눔 쓰기가 멈춰요." }
        return "구독이 \(l)일 뒤 \(end)에 끝나요. 그 뒤에는 해설과 나눔 쓰기가 멈춰요."
    }

    /// 서버 예고 상자 — 위 만료 안내가 섰으면 그리지 않는다(같은 말이 쌓였다, 2026-11-24)
    static func serverNotice(_ s: AccountSubscriptionReply.Info) -> AccountSubscriptionReply.Notice? {
        guard let n = s.notice, !(n.title ?? "").trimmingCharacters(in: .whitespaces).isEmpty, !(endingSoon(s) || ended(s)) else { return nil }
        return n
    }

    /// 갱신 예고 — 자동결제이고 서버 예고가 없을 때만, 0~7일
    static func renewal(_ s: AccountSubscriptionReply.Info) -> String? {
        guard let d = s.daysLeft, (0...7).contains(d), s.autoRenew == true, (s.notice?.title ?? "").trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
        return (d == 0 ? "오늘 갱신돼요." : "\(d)일 뒤에 갱신돼요.") + " " + "\(viaKakao(s) ? "카카오페이가" : "카드가") 바뀌었다면 미리 확인해 주세요."
    }

    /// 표 — (이름, 값)
    static func rows(_ s: AccountSubscriptionReply.Info) -> [(String, String)] {
        var out: [(String, String)] = [("플랜", s.label ?? "")]
        let on = s.autoRenew == true
        if hasAutoPay(s) { out.append(("자동 결제", on ? "켜짐" : "꺼짐")) }
        out.append((on ? "다음 결제일" : "이용 만료일", date(on ? (s.nextChargeAt ?? s.currentPeriodEnd) : s.currentPeriodEnd)))
        if let u = s.upcomingPaid { out.append(("이어지는 기간", StoreCopy.upcoming(u))) }
        if s.paymentMethodSummary != nil || s.hasPaymentMethod == true {
            out.append((on ? "결제수단" : "등록된 결제수단", (s.paymentMethodSummary ?? "등록된 결제수단이 있어요") + (on ? "" : " (자동 결제는 꺼져 있어요)")))
        }
        return out
    }

    /// 맨 아래 자동결제 칸의 첫 문장(AutoRenewToggle) — App Store 는 관리 안내, Play 는 Play 안내, 자동결제 없음은 끝날
    static func toggleLine(_ s: AccountSubscriptionReply.Info) -> String {
        let end = date(s.currentPeriodEnd)
        if s.source == "apple" { return appleManage }
        if s.source == "play" {
            let line = playRenews(s)
                ? "Google Play 정기 결제 켜짐 · \(end)에 Google Play 가 갱신해요. \(playRenewingNote)"
                : "Google Play 정기 결제를 해지했어요. \(end)까지 쓰실 수 있어요. \(playCanceledNote)"
            // 기간 끝 바꾸기 예약이 있으면 서버 문장을 덧붙인다(안드로이드·웹과 같은 글자)
            guard let deferred = s.deferredChange?.message?.trimmingCharacters(in: .whitespaces), !deferred.isEmpty else { return line }
            return line + " " + deferred
        }
        if !hasAutoPay(s) { return "이 이용권은 자동으로 갱신되지 않아요. \(end)까지 쓰실 수 있어요." }
        if s.autoRenew == true { return "자동 결제 켜짐" + (s.paymentMethodSummary.map { " · \($0)" } ?? "") }
        return "자동 결제 꺼짐 · \(end)까지 혜택 그대로" + (s.paymentMethodSummary.map { " · \($0) 는 등록된 채 남아 있어요" } ?? "")
    }

    /// 「자동 결제 끄기」 단추가 서는가 — 웹 자동결제가 켜져 있을 때만(스토어 구독은 스토어에서)
    static func canStop(_ s: AccountSubscriptionReply.Info) -> Bool {
        s.source != "apple" && s.source != "play" && hasAutoPay(s) && s.autoRenew == true
    }

    /// 「구독하기」를 세울 자리인가 — 구독 정보를 읽었고, 이용 중 구독도 재시도 중 자동결제도 Play 보류·일시중지도 없을 때(안드로이드 Account.kt 650)
    static func offerSubscribe(_ reply: AccountSubscriptionReply?) -> Bool {
        guard let reply else { return false }
        return reply.subscription == nil && reply.lapsedRetry == nil && reply.playHold == nil
    }

    /// Play 보류·일시중지 카드의 굵은 줄 — 안드로이드 Account.kt SubscriptionSection 글자 그대로
    static func holdTitle(_ h: AccountSubscriptionReply.PlayHold) -> String {
        h.state == "paused" ? "Google Play 정기 결제 일시중지됨" : "Google Play 정기 결제 보류됨"
    }

    /// 받은 기간(선물권·초대권·오픈 이벤트)이 남아 구독 단추 대신 「언제부터」를 말할 구독인가(StoreCopy.mustWait 와 같은 규칙)
    static func mustWait(_ s: AccountSubscriptionReply.Info) -> Bool {
        s.currentPeriodEnd != nil && s.autoRenew != true && s.hasPaymentMethod != true && s.source != "play" && s.source != "apple"
    }

    /// 구독이 없을 때의 한 줄
    static func emptyLine(loaded: Bool, failed: Bool) -> String {
        if loaded { return bqCopy("지금은 구독 중이 아니에요.") }
        return failed ? bqCopy("구독 정보를 확인하지 못했어요.") : bqCopy("구독 정보를 불러오는 중…")
    }
}

/// 「내 구독」 칸 — 계정 목록(List) 안의 한 Section. 확인 창은 부르는 쪽(AccountSection)이 띄운다
struct AccountSubscriptionCard: View {
    @ObservedObject var model: AccountExtrasModel
    /// 「자동 결제 끄기」 — 확인 문장을 넘긴다
    let askStop: (String) -> Void

    var body: some View {
        Section {
            VStack(alignment: .leading, spacing: 10) {
                Text("내 구독").font(Bq.display(17, relativeTo: .headline)).foregroundStyle(Bq.title).accessibilityAddTraits(.isHeader)
                content
            }
            .padding(.vertical, 4)
            .accessibilityIdentifier("account.subscriptionCard")
        }
    }

    @ViewBuilder private var content: some View {
        let reply = model.sub
        if let s = reply?.subscription {
            active(s)
        } else if let l = reply?.lapsedRetry {
            Text(l.label ?? "").font(.body.weight(.bold)).foregroundStyle(Bq.title)
            box(l.notice?.body ?? "", fg: Bq.bad)
            Button(AccountSubscriptionCopy.stopLabel) { askStop(AccountSubscriptionCopy.lapsedStopAsk(l)) }
                .buttonStyle(SecondaryButtonStyle())
                .disabled(model.busy != nil)
                .accessibilityIdentifier("account.subscription.stop")
        } else if let h = reply?.hold {
            // 보류·일시중지 — 새로 사면 두 번 청구된다. 서버 문장 그대로(안드로이드는 Play 관리 단추를 더하지만 아이폰에서는 Google Play 를 열 수 없다)
            Text(AccountSubscriptionCopy.holdTitle(h)).font(.body.weight(.bold)).foregroundStyle(Bq.title)
            box(h.message ?? "", fg: Bq.amberFg)
                .accessibilityIdentifier("account.subscription.playHold")
        } else if let t = AccountSubscriptionCopy.trialOver(reply?.lastOriginCode) {
            Text(t.title).font(.body.weight(.bold)).foregroundStyle(Bq.title)
            Text(t.body).font(.body).foregroundStyle(Bq.muted)
        } else {
            Text(AccountSubscriptionCopy.emptyLine(loaded: reply != nil, failed: model.failed.contains("subscription")))
                .font(.body).foregroundStyle(Bq.muted)
        }
    }

    @ViewBuilder private func active(_ s: AccountSubscriptionReply.Info) -> some View {
        Text(AccountSubscriptionCopy.headline(s)).font(.body.weight(.bold)).foregroundStyle(Bq.title)
        Text(AccountSubscriptionCopy.ownLine(s)).font(.body).foregroundStyle(Bq.muted)
        if let p = AccountSubscriptionCopy.pastDue(s) { box(p, fg: Bq.bad) }
        if let e = AccountSubscriptionCopy.ending(s) { box(e + "\n" + AccountSubscriptionCopy.keepAfter, fg: Bq.amberFg) }
        if let n = AccountSubscriptionCopy.serverNotice(s) {
            VStack(alignment: .leading, spacing: 4) {
                Text(n.title ?? "").font(.headline)
                if let b = n.body, !b.isEmpty { Text(b).font(.body) }
            }
            .foregroundStyle(n.kind == "renewal" && (n.daysLeft ?? 0) > 1 ? Bq.accentStrong : ((n.daysLeft ?? 0) <= 0 && n.kind != "renewal" ? Bq.bad : Bq.amberFg))
            .padding(.horizontal, 14).padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Bq.softPanel, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        VStack(alignment: .leading, spacing: 8) {
            ForEach(AccountSubscriptionCopy.rows(s), id: \.0) { row in
                HStack(alignment: .top, spacing: 12) {
                    Text(row.0).foregroundStyle(Bq.muted).frame(width: 104, alignment: .leading)
                    Text(row.1).foregroundStyle(Bq.title).frame(maxWidth: .infinity, alignment: .leading)
                }
                .font(.body)
                .accessibilityElement(children: .combine)
            }
        }
        if let r = AccountSubscriptionCopy.renewal(s) { box(r, fg: Bq.amberFg) }
        Divider()
        Text(AccountSubscriptionCopy.toggleLine(s)).font(.body).foregroundStyle(Bq.muted)
        if s.source != "apple" && s.source != "play" && AccountSubscriptionCopy.hasAutoPay(s) && s.autoRenew != true {
            Text(AccountSubscriptionCopy.offAfter).font(.body).foregroundStyle(Bq.muted)
        }
        if AccountSubscriptionCopy.canStop(s) {
            Button(model.busy == "sub" ? "바꾸는 중…" : AccountSubscriptionCopy.stopLabel) { askStop(AccountSubscriptionCopy.stopAsk) }
                .buttonStyle(SecondaryButtonStyle())
                .disabled(model.busy != nil)
                .accessibilityIdentifier("account.subscription.stop")
        }
    }

    private func box(_ text: String, fg: Color) -> some View {
        Text(text).font(.body).foregroundStyle(fg)
            .padding(.horizontal, 14).padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(fg.opacity(0.08), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}
