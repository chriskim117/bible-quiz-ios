import SwiftUI

// 받은 구독 선물권 보기·등록 — 안드로이드 GiftPass.kt·GiftPassAccess.kt(/gift-pass/{code}?ref=), NativeRedeem.kt(코드 등록 칸).
// 조회 GET /api/gift-pass/{code}(공개, 구매자는 닉네임뿐), 등록 POST /api/redeem, 초대권 POST /api/invite-pass/redeem.
// 판매하지 않는 앱이라 구매 화면·가격·결제 링크·구독 안내 링크는 두지 않는다(받은 것을 쓰는 일만).

struct GiftPassBuyer: Decodable, Equatable { var userCode: String? = nil; var nickname: String? = nil }
struct GiftPassInfo: Decodable, Equatable {
    let days: Int
    var planLabel: String? = nil
    var purchaser: GiftPassBuyer? = nil
    var status: String? = nil
    var expiresAt: String? = nil
}
struct RedeemReply: Decodable, Equatable {
    var ok: Bool? = nil
    var days: Int? = nil
    var plan: String? = nil
    var endsAt: String? = nil
    var code: String? = nil
    var error: String? = nil
    var canConfirmSelf: Bool? = nil
    /** 자동결제 중이라 함께 민 다음 청구일(ISO) — 있을 때만 */
    var nextChargeAt: String? = nil
    var label: String? = nil
}

enum GiftPassText {
    /** lib/payment/pass-code.ts normalizePassCode — A-Z0-9 만 남겨 12자면 4-4-4, 아니면 원문(trim) */
    static func normalize(_ raw: String) -> String {
        let clean = String(raw.uppercased().filter { ("A"..."Z").contains($0) || ("0"..."9").contains($0) })
        guard clean.count == 12 else { return raw.trimmingCharacters(in: .whitespacesAndNewlines) }
        let a = clean.prefix(4), b = clean.dropFirst(4).prefix(4), c = clean.dropFirst(8)
        return "\(a)-\(b)-\(c)"
    }
    static func valid(_ code: String) -> Bool { code.range(of: "^[A-Z0-9]{4}-[A-Z0-9]{4}-[A-Z0-9]{4}$", options: .regularExpression) != nil }
    static var messages: [String: String] { [
        "REDEEMED": "이미 등록된 선물권이에요.",
        "REVOKED": "환불·취소된 선물권이라 등록할 수 없어요.",
        "EXPIRED": "등록 기한이 지난 선물권이에요.",
        "NOT_FOUND": bqCopy("선물권을 찾지 못했어요. 링크를 다시 확인해 주세요."),
    ] }
    static func statusText(_ s: String?) -> String {
        s == "redeemed" ? messages["REDEEMED"]! : s == "revoked" ? messages["REVOKED"]! : messages["EXPIRED"]!
    }
    /** lib/payment/types.ts PLANS 의 label — 선물권 등록 결과(basic_*)만 */
    static let planLabels = ["basic_monthly": "베이직 월간", "basic_yearly": "베이직 연간"]
    static func claimed(_ r: RedeemReply) -> String {
        "\(planLabels[r.plan ?? ""] ?? (r.plan ?? "")) \(r.days ?? 0)일이 더해져 \(GardenDate.label(r.endsAt ?? ""))까지 이용할 수 있어요.\(RedeemText.nextChargeLine(r.nextChargeAt))"
    }
    static func title(_ v: GiftPassInfo) -> String { "\(v.purchaser?.nickname ?? "누군가")님이\n말씀 더 깊이 \(v.days)일 구독을 선물했어요" }
    static func subtitle(_ v: GiftPassInfo) -> String {
        "\(v.planLabel ?? "") · \(v.days)일" + ((v.status ?? "available") == "available" ? (v.expiresAt.map { " · \(GardenDate.label($0))까지 등록" } ?? "") : "")
    }
}

enum RedeemText {
    /** 웹 INVITE_ERRORS + INVITE_ERRORS_CONSUMPTION(소비 전용) */
    static var inviteErrors: [String: String] { [
        "LOGIN_REQUIRED": bqCopy("초대권 등록은 로그인한 뒤에 할 수 있어요."),
        "CODE_INVALID": "코드 모양이 달라요. 받은 코드를 그대로 붙여 넣어 주세요(영문·숫자 12자).",
        "NOT_FOUND": "없는 코드예요. 코드를 준 곳에 다시 확인해 주세요.",
        "REDEEMED": "이미 사용된 코드예요. 다른 코드가 있으면 그걸 넣어 주세요.",
        "REVOKED": "회수된 코드예요. 코드를 준 곳에 문의해 주세요.",
        "EXPIRED": "등록 기한이 지난 코드예요. 새 코드를 받아 주세요.",
        "INVITE_ALREADY_USED": bqCopy("이미 초대권을 사용한 계정이에요. 초대권은 계정당 한 장이에요."),
        "RATE_LIMITED": "시도가 잦아요. 잠시 후 다시 시도해 주세요.",
    ] }
    /// 「내 이용권」 등록 카드 제목·선물권 설명·초대권 제목 — 안드로이드 NativeBillingScreen·NativeRedeem.kt 글자 그대로
    static let heading = "🎟️ 선물권·초대권 코드 등록"
    static var giftHelp: String { bqCopy("선물받은 구독 선물권 코드를 넣으면 구독 기간이 더해져요.") }
    static var inviteHeading: String { bqCopy("🎫 초대권 코드") }
    static let giftLogin = "선물권 등록은 로그인 후 할 수 있어요"
    static var giftFallback: String { bqCopy("선물권을 등록하지 못했어요. 잠시 후 다시 시도해 주세요.") }
    static var inviteFallback: String { bqCopy("초대권을 등록하지 못했어요. 잠시 후 다시 시도해 주세요.") }
    static var disconnected: String { bqCopy("연결이 끊겨 등록을 확인하지 못했어요. 구독 상태를 확인한 뒤 다시 시도해 주세요.") }
    /** 웹 onChange — toUpperCase().slice(0, 14) */
    static func input(_ raw: String) -> String { String(raw.uppercased().prefix(14)) }
    static func giftOk(_ days: Int?, _ next: String?) -> String { "선물권이 등록됐어요! \(days ?? 0)일의 구독이 더해졌어요 🌿\(nextChargeLine(next))" }
    static func inviteOk(label: String?, days: Int?, endsAt: String?, next: String?) -> String {
        let until = endsAt.map { GardenDate.label($0) }.flatMap { $0.isEmpty ? nil : $0 }
        let d = (days != nil && days != 0) ? " \(days!)일" : ""
        return "\(label ?? "초대권")이 등록됐어요 🌿\(d)\(until.map { " · \($0)까지 이용" } ?? ""). 과금은 없어요.\(nextChargeLine(next))"
    }
    /** 자동결제 중이라 청구일도 함께 밀렸으면 새 날짜를 한 줄 — 사실만, 결제 화면으로 이끄는 단추·링크는 없다 */
    static func nextChargeLine(_ next: String?) -> String {
        guard let next else { return "" }
        let label = GardenDate.label(next)
        return label.isEmpty ? "" : " 자동결제 중이라 다음 결제일도 \(label)로 바뀌었어요."
    }
}

@MainActor
final class GiftPassModel: ObservableObject {
    let code: String
    let ref: String?
    @Published var info: GiftPassInfo?
    @Published var missing = false
    @Published var failed = false
    @Published var busy = false
    @Published var claimed: RedeemReply?
    @Published var selfAsk = false
    @Published var error: String?
    private var inviteTried = false

    init(rawCode: String, ref: String?) {
        code = GiftPassText.normalize(rawCode)
        self.ref = ref
    }

    func load() async {
        info = nil; missing = false; failed = false; error = nil; selfAsk = false
        guard GiftPassText.valid(code) else { missing = true; return }
        if !inviteTried, let invite = ref?.trimmingCharacters(in: .whitespaces), (3...12).contains(invite.count) {
            inviteTried = true
            _ = await ApiClient.shared.postJSON("/api/invite/claim", ["code": invite])
        }
        let r = await GardenNet.get("/api/gift-pass/" + GardenNet.enc(code))
        if let r, r.ok, let v = r.decode(GiftPassInfo.self), v.days > 0, !(v.planLabel ?? "").isEmpty,
           ["available", "redeemed", "revoked", "expired"].contains(v.status ?? "available") {
            info = v
        } else if r?.status == 404 {
            missing = true
        } else {
            failed = true
        }
    }

    /// 등록 — 로그인이 필요하면 true 를 돌려준다(화면이 로그인으로 보낸다)
    func redeem(confirmSelf: Bool) async -> Bool {
        guard let v = info, !busy, claimed == nil, (v.status ?? "available") == "available" else { return false }
        busy = true; error = nil
        var body: [String: Any] = ["code": code]
        if confirmSelf { body["confirmSelf"] = true }
        let r = await GardenNet.post("/api/redeem", body)
        busy = false
        let d = r?.decode(RedeemReply.self)
        let validSuccess = d.map { $0.ok == true && ($0.days ?? 0) > 0 && !($0.plan ?? "").isEmpty && GardenDate.date($0.endsAt ?? "") != nil } ?? false
        guard let r else { info = nil; failed = true; error = "등록 결과를 확인하지 못했어요. 다시 조회해 주세요."; return false }
        if r.ok && validSuccess { claimed = d; selfAsk = false; return false }
        if r.status == 401 { selfAsk = false; return true }
        if r.status == 409 && d?.code == "SELF_REDEEM" && d?.canConfirmSelf == true { selfAsk = true; return false }
        // 연결이 끊기거나 성공 본문이 이상하면 이미 등록됐을 수 있다 — 다시 조회하기 전에 또 쓰지 않는다
        if r.ok || r.status >= 500 { info = nil; failed = true; error = "등록 결과를 확인하지 못했어요. 다시 조회해 주세요."; return false }
        if let c = d?.code, ["REDEEMED", "REVOKED", "EXPIRED"].contains(c) {
            info?.status = c.lowercased(); selfAsk = false; return false
        }
        error = d?.code.flatMap { GiftPassText.messages[$0] } ?? d?.error ?? "등록하지 못했어요. 잠시 후 다시 시도해 주세요."
        return false
    }
}

struct GardenGiftPassView: View {
    @StateObject private var model: GiftPassModel
    @Environment(\.gardenGo) private var go

    init(rawCode: String, ref: String?) { _model = StateObject(wrappedValue: GiftPassModel(rawCode: rawCode, ref: ref)) }

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                if model.missing {
                    Text("🍂").font(.system(size: 36))
                    Text(GiftPassText.messages["NOT_FOUND"]!).font(.body).foregroundStyle(Bq.accentStrong).multilineTextAlignment(.center)
                    GardenTextLink(title: "성경 퀴즈 노트로 가기") { go("/") }
                } else if model.failed {
                    Text(model.error ?? bqCopy("선물권을 불러오지 못했어요.")).font(.body).foregroundStyle(Bq.accentStrong).multilineTextAlignment(.center)
                    Button("다시 시도") { Task { await model.load() } }.buttonStyle(SecondaryButtonStyle())
                } else if let v = model.info {
                    card(v)
                    Text("퀴즈도, 해설도, 우리 조와 나누는 것도 — 말씀 습관에 필요한 걸 넉넉하게.").font(.footnote).foregroundStyle(Bq.muted).multilineTextAlignment(.center)
                } else {
                    JesusLoadingView()
                }
            }
            .frame(maxWidth: 448)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 16).padding(.vertical, 40)
        }
        .background(Bq.page.ignoresSafeArea())
        .navigationTitle("선물권")
        .navigationBarTitleDisplayMode(.inline)
        .task { await model.load() }
    }

    private func card(_ v: GiftPassInfo) -> some View {
        VStack(spacing: 0) {
            Text("🎁").font(.system(size: 36))
            Text(GiftPassText.title(v)).font(.title3.weight(.bold)).foregroundStyle(Bq.title).multilineTextAlignment(.center).padding(.top, 12)
                .accessibilityAddTraits(.isHeader)
            Text(GiftPassText.subtitle(v)).font(.body).foregroundStyle(Bq.accentStrong).multilineTextAlignment(.center).padding(.top, 8)
            claimBox(v).padding(.top, 20)
        }
        .padding(8)
        .frame(maxWidth: .infinity)
        .bqCard()
    }

    @ViewBuilder private func claimBox(_ v: GiftPassInfo) -> some View {
        if let c = model.claimed {
            VStack(spacing: 4) {
                Text("선물을 받았어요 🌿").font(.body.weight(.bold)).foregroundStyle(Bq.title)
                Text(GiftPassText.claimed(c)).font(.body).foregroundStyle(Bq.accentStrong).multilineTextAlignment(.center)
                Button("말씀 더 깊이 시작하기") { go("/") }.buttonStyle(PrimaryButtonStyle()).padding(.top, 12)
            }
            .padding(16)
            .frame(maxWidth: .infinity)
            .background(Bq.softPanel, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        } else if (v.status ?? "available") != "available" {
            Text(GiftPassText.statusText(v.status)).font(.body).foregroundColor(Bq.amberFg).multilineTextAlignment(.center)
                .padding(16).frame(maxWidth: .infinity)
                .background(Bq.amberBg, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        } else {
            VStack(spacing: 8) {
                Button(model.busy ? "등록하는 중…" : "선물 받기") { claim(confirmSelf: false) }.buttonStyle(PrimaryButtonStyle()).disabled(model.busy)
                Text("로그인한 계정에 최대 \(v.days)일 구독이 더해져요(결제일부터 1년까지). 로그인이 없으면 먼저 로그인으로 안내해요.")
                    .font(.footnote).foregroundStyle(Bq.muted).multilineTextAlignment(.center)
                if model.selfAsk {
                    VStack(spacing: 8) {
                        Text("이 선물권은 회원님이 구매한 거예요. 받는 분이 등록하도록 링크를 전해 주세요.").font(.body)
                        Text("직접 쓰시려면 아래를 한 번 더 눌러 주세요 — 코드는 한 번만 쓸 수 있어요.").font(.body)
                        HStack(spacing: 8) {
                            Button(model.busy ? "등록 중…" : "그래도 내 계정에 등록하기") { claim(confirmSelf: true) }.buttonStyle(PrimaryButtonStyle()).disabled(model.busy)
                            Button("그만두기") { model.selfAsk = false; model.error = nil }.buttonStyle(SecondaryButtonStyle()).disabled(model.busy)
                        }
                    }
                    .multilineTextAlignment(.center)
                    .foregroundColor(Bq.amberFg)
                    .padding(12)
                    .background(Bq.amberBg, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                if let e = model.error {
                    Text(e).font(.body).foregroundColor(Bq.amberFg).multilineTextAlignment(.center)
                        .padding(.horizontal, 12).padding(.vertical, 8).frame(maxWidth: .infinity)
                        .background(Bq.amberBg, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
            }
        }
    }

    private func claim(confirmSelf: Bool) {
        Task {
            if await model.redeem(confirmSelf: confirmSelf) { go("/login") }
        }
    }
}

// MARK: - 코드 등록 칸(「내 이용권」 화면 — 안드로이드 NativeAccessScreen 의 RedeemCodeFields 자리, 2026-12-19 되살림)

@MainActor
final class RedeemModel: ObservableObject {
    @Published var giftCode = ""
    @Published var giftMessage: String?
    @Published var giftBusy = false
    @Published var inviteCode = ""
    @Published var inviteMessage: (text: String, ok: Bool)?
    @Published var inviteBusy = false

    var canGift: Bool { !giftBusy && giftCode.trimmingCharacters(in: .whitespaces).count >= 6 }
    var canInvite: Bool { !inviteBusy && inviteCode.trimmingCharacters(in: .whitespaces).count >= 6 }

    /// 등록이 끝나면 — 이용권이 바뀌었으니 부른 화면이 다시 읽는다(안드로이드 RedeemController.onRedeemed)
    var onRedeemed: () -> Void = {}

    func redeemGift() async {
        guard canGift else { return }
        giftBusy = true; giftMessage = nil
        let r = await GardenNet.post("/api/redeem", ["code": giftCode])
        giftBusy = false
        guard let r, let d = r.decode(RedeemReply.self) else { giftMessage = RedeemText.disconnected; return }
        if !r.ok {
            giftMessage = d.code == "LOGIN_REQUIRED" ? RedeemText.giftLogin : (d.error ?? RedeemText.giftFallback)
        } else {
            giftCode = ""
            giftMessage = RedeemText.giftOk(d.days, d.nextChargeAt)
            onRedeemed()
        }
    }

    func redeemInvite() async {
        guard canInvite else { return }
        let code = inviteCode.trimmingCharacters(in: .whitespaces)
        inviteBusy = true; inviteMessage = nil
        let r = await GardenNet.post("/api/invite-pass/redeem", ["code": code])
        inviteBusy = false
        guard let r else { inviteMessage = (RedeemText.disconnected, false); return }
        let d = r.decode(RedeemReply.self) ?? RedeemReply()
        if r.ok && d.ok != false {
            inviteCode = ""
            inviteMessage = (RedeemText.inviteOk(label: d.label, days: d.days, endsAt: d.endsAt, next: d.nextChargeAt), true)
            onRedeemed()
        } else {
            inviteMessage = (RedeemText.inviteErrors[d.code ?? ""] ?? d.error ?? RedeemText.inviteFallback, false)
        }
    }
}

/// 웹 RedeemCodeFields — 선물권·초대권 코드 등록 카드(안드로이드 NativeBillingScreen 「🎟️ 선물권·초대권 코드 등록」 + NativeRedeem.kt RedeemCodeFields).
/// 가격·구매 단추·결제 링크는 두지 않는다. 등록이 끝나면 [onRedeemed] 로 부른 화면이 이용권을 다시 읽는다.
struct GardenRedeemFields: View {
    var onRedeemed: () -> Void = {}
    @StateObject private var model = RedeemModel()

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(RedeemText.heading).font(GardenStyle.h2).foregroundStyle(Bq.accentStrong).accessibilityAddTraits(.isHeader)
            Text(RedeemText.giftHelp).font(.body).foregroundStyle(Bq.muted)
            HStack(spacing: 8) {
                codeField("선물권 코드", text: Binding(get: { model.giftCode }, set: { if !model.giftBusy { model.giftCode = RedeemText.input($0) } }))
                Button("등록") { Task { await model.redeemGift() } }.buttonStyle(SecondaryButtonStyle()).frame(width: 88).disabled(!model.canGift)
            }
            if let m = model.giftMessage {
                Text(m).font(.body).foregroundStyle(Bq.accentStrong).padding(.horizontal, 12).padding(.vertical, 8)
                    .frame(maxWidth: .infinity, alignment: .leading).background(Bq.softPanel, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .accessibilityAddTraits(.updatesFrequently)
            }
            Divider().padding(.top, 10)
            Text(RedeemText.inviteHeading).font(GardenStyle.h2).foregroundStyle(Bq.accentStrong).accessibilityAddTraits(.isHeader)
                .padding(.top, 6)
            (Text(bqCopy("교회·운영자에게 받은 초대권 코드를 넣으면 체험 기간이 열려요. ")) + Text("과금이 없고 결제창도 열리지 않아요.").bold() + Text(bqCopy(" 초대권은 계정당 한 장이에요.")))
                .font(.body).foregroundColor(Bq.muted)
            HStack(spacing: 8) {
                codeField("초대권 코드", text: Binding(get: { model.inviteCode }, set: { if !model.inviteBusy { model.inviteCode = RedeemText.input($0); model.inviteMessage = nil } }))
                Button(model.inviteBusy ? "등록 중…" : "등록") { Task { await model.redeemInvite() } }.buttonStyle(SecondaryButtonStyle()).frame(width: 88).disabled(!model.canInvite)
            }
            if let m = model.inviteMessage {
                Text(m.text).font(.body).foregroundColor(m.ok ? Bq.accentStrong : Bq.amberFg).padding(.horizontal, 12).padding(.vertical, 8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(m.ok ? Bq.softPanel : Bq.amberBg, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .accessibilityAddTraits(.updatesFrequently)
            }
        }
        .bqCard()
        .accessibilityIdentifier("access.redeem")
        .onAppear { model.onRedeemed = onRedeemed }
    }

    private func codeField(_ label: String, text: Binding<String>) -> some View {
        TextField("XXXX-XXXX-XXXX", text: text)
            .font(.body.monospaced())
            .multilineTextAlignment(.center)
            .textInputAutocapitalization(.characters)
            .autocorrectionDisabled()
            .frame(minHeight: 44)
            .padding(.horizontal, 12)
            .background(Bq.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Bq.line, lineWidth: 1))
            .accessibilityLabel(label)
    }
}
