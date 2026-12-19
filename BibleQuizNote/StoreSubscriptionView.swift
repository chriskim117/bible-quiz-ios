import SwiftUI

/// 「내 이용권」 — 안드로이드 NativeAccessScreen(이용권 상태·구독 혜택·구독하기·선물권·초대권 코드 등록·아래 링크 넷)에
/// App Store 구독의 「지금 구독」 카드(구독 관리)를 더한 화면. 결제 내역·영수증·환불은 따로 된 화면(BillingHistoryView, /settings/billing).
/// 구매는 서버 /api/features 의 appleIap 이 켜졌을 때만 연다. 꺼져 있으면 「구매를 제공하지 않습니다」 한 줄(웹 결제 주소·링크 없음).
/// 코드 등록 칸·결제 내역 입구는 2026-12-19 사용자 결정으로 되살렸다(12-06 의 App Store 3.1.1 제외는 사용자 결정이 아니었다).
/// 「지금 로그인한 계정」 글자 — 안드로이드 NativeBilling.kt AccessAccount 와 같은 모양. iOS 는 Apple 로그인도 있어 수단에 Apple 을 더한다
enum AccessAccount {
    static func name(nickname: String?, userCode: String?) -> String {
        let code = userCode?.trimmingCharacters(in: .whitespaces) ?? ""
        return (nickname ?? "닉네임 없음") + (code.isEmpty ? "" : " · 내 코드 \(code)")
    }
    static func providers(_ p: MeResponse.Providers?) -> String {
        var names: [String] = []
        if p?.kakao == true { names.append("카카오") }
        if p?.google == true { names.append("구글") }
        if p?.apple == true { names.append("Apple") }
        return "로그인 수단: " + (names.isEmpty ? "확인할 수 없음" : names.joined(separator: "·"))
    }
}

struct SubscriptionView: View {
    @StateObject private var store = StoreCheckout()
    /// 약관·방침은 앱에 든 원문(native-legal.json)으로 연다 — 웹을 열면 사이트 메뉴로 웹 결제 화면까지 갈 수 있다(App Store 3.1.1, 2026-12-10)
    @State private var legal: LegalSheet?
    @State private var loginOpen = false
    @ObservedObject private var auth = AuthModel.shared
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text("내 이용권")
                    .font(Bq.display(24)).foregroundStyle(Bq.title)
                    .accessibilityAddTraits(.isHeader)
                OnboardingHint("access")
                Text(store.iapOn ? StoreCopy.note : StoreCopy.noSale).foregroundStyle(Bq.body)
                accountBox
                statusLine
                if let sub = store.status?.subscription { currentCard(sub) }
                // Play 보류·일시중지면 새로 사지 않게 가격 카드를 숨긴다(안드로이드 NativeAccessScreen — 서버 prepare 도 막는다)
                if store.iapOn && !store.loading && store.statusError == nil && store.status?.subscription == nil && store.status?.hold == nil {
                    // 재시도 중이면 새로 사지 않게 — 결제 수단을 고치면 같은 구독이 이어진다(2026-12-16 앱 QA P2-4). 서버도 막는다
                    if let retry = store.status?.appleRetrying {
                        retryCard(retry.message)
                    } else if store.status?.lapsedRetry != nil {
                        Text(StoreCopy.lapsedRetry).foregroundStyle(Bq.body)
                    } else {
                        buyCard
                    }
                }
                if store.iapOn {
                    Button(store.busy ? StoreCopy.restoreBusy : StoreCopy.restore) { Task { await store.restore() } }
                        .buttonStyle(SecondaryButtonStyle())
                        .disabled(store.busy)
                }
                if let notice = store.notice {
                    Text(notice).foregroundStyle(Bq.body)
                        .accessibilityAddTraits(.updatesFrequently)
                }
                if store.iapOn { terms }
                // 받은 코드를 넣는 칸(웹 id=redeem, 안드로이드 「🎟️ 선물권·초대권 코드 등록」) — 등록하면 이용권을 다시 읽는다
                GardenRedeemFields { Task { await store.load() } }
                accessLinks
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 32)
        }
        .background(Bq.page.ignoresSafeArea())
        .navigationTitle("내 이용권")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $legal) { doc in
            NavigationStack {
                HelpLegalView(document: doc.id, anchor: nil)
                    .toolbar { ToolbarItem(placement: .cancellationAction) { Button("닫기") { legal = nil } } }
            }
        }
        .task {
            async let s: Void = store.load()
            async let a: Void = auth.refresh(shared: true)
            _ = await (s, a)
        }
        .refreshable { await store.load() }
    }

    /// 지금 어느 계정인지 먼저 — 이용권은 계정에 붙는다(안드로이드 NativeBillingScreen 「지금 로그인한 계정」, 웹 data-access-account).
    /// 이용권 조회가 로그인 상태라고 답했고 /api/auth/me 의 본인 값이 있을 때만
    @ViewBuilder private var accountBox: some View {
        if store.status?.loggedIn == true, let u = auth.user {
            VStack(alignment: .leading, spacing: 2) {
                Text("지금 로그인한 계정").font(.body.weight(.bold)).foregroundStyle(Bq.body)
                Text(AccessAccount.name(nickname: u.nickname, userCode: u.userCode)).font(.body).foregroundStyle(Bq.body)
                Text(AccessAccount.providers(u.providers ?? auth.me?.providers)).font(.body).foregroundStyle(Bq.muted)
            }
            .padding(.horizontal, 16).padding(.vertical, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Bq.softPanel, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("access.account")
        }
    }

    @ViewBuilder private var statusLine: some View {
        if store.loading && store.status == nil {
            Text("이용권을 확인하고 있어요…").foregroundStyle(Bq.muted)
        } else if let error = store.statusError {
            VStack(alignment: .leading, spacing: 8) {
                Text(error).foregroundStyle(Bq.body)
                Button("다시 확인하기") { Task { await store.load() } }
                    .foregroundStyle(Bq.accent)
            }
        } else if store.status?.subscription == nil && store.status?.lapsedRetry != nil {
            Text(StoreCopy.lapsedAccess).foregroundStyle(Bq.body)
        } else if let hold = store.status?.hold {
            // Play 보류·일시중지 — 구독 권유 대신 서버 문장(안드로이드는 Play 관리 단추를 더하지만 아이폰에서는 Google Play 를 열 수 없다)
            Text(hold.message ?? "").foregroundStyle(Bq.body).accessibilityIdentifier("store.playHold")
        } else if let sub = store.status?.subscription {
            VStack(alignment: .leading, spacing: 6) {
                Text("이용 만료일: \(StoreCopy.date(sub.currentPeriodEnd))").foregroundStyle(Bq.body)
                // 무료·선물 기간 뒤에 이어진 결제 기간(2026-12-08)
                if let u = sub.upcomingPaid {
                    Text(StoreCopy.upcoming(u)).foregroundStyle(Bq.body).accessibilityIdentifier("store.upcomingPaid")
                }
                // 받은 기간이 남아 구매 카드가 없다 — 이유와 「언제부터」(2026-12-08)
                if store.iapOn && StoreCopy.mustWait(sub) {
                    Text(StoreCopy.waitUntil(sub.currentPeriodEnd)).foregroundStyle(Bq.muted).accessibilityIdentifier("store.waitUntil")
                }
            }
        } else if store.status?.loggedIn == true {
            Text("현재 이용 중인 이용권이 없습니다. 구매할 때와 같은 로그인 수단인지 확인해 주세요.").foregroundStyle(Bq.body)
        } else {
            Text("로그인 후 이용권을 확인할 수 있어요.").foregroundStyle(Bq.body)
        }
    }

    /// 안드로이드 NativeAccessScreen 맨 아래 밑줄 링크 넷 — 로그인·결제 내역·고객지원은 쌓고, 퀴즈는 홈으로
    private var accessLinks: some View {
        VStack(alignment: .leading, spacing: 20) {
            ForEach(StoreCopy.accessLinks, id: \.1) { label, path in
                if let route = CommonRoute(path: path) {
                    NavigationLink(value: route) {
                        Text(label).font(.body).foregroundStyle(Bq.accentStrong).underline()
                    }
                } else {
                    Button { dismiss(); PushRouter.shared.open(url: path) } label: {
                        Text(label).font(.body).foregroundStyle(Bq.accentStrong).underline()
                    }
                }
            }
        }
        .frame(minHeight: 44)
        .accessibilityIdentifier("access.links")
    }

    /// App Store 결제 재시도 중(혜택 닫힘) — 서버 문장 + 구독 관리(2026-12-16 앱 QA P2-4)
    private func retryCard(_ message: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(message).foregroundStyle(Bq.body)
            Button(StoreCopy.manageLabel) { Task { await store.manage() } }
                .buttonStyle(SecondaryButtonStyle())
        }
    }

    /// 지금 구독 — App Store 로 산 구독이면 갱신일과 구독 관리 단추(PlayManage 대응).
    private func currentCard(_ sub: StoreSubscriptionStatus.Plan) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("지금 구독").font(.headline).foregroundStyle(Bq.title).accessibilityAddTraits(.isHeader)
            Text(sub.label ?? "구독").foregroundStyle(Bq.title)
            if store.status?.isApple == true {
                let renews = sub.status != "canceled"
                // 결제 유예(past_due) — 날짜는 갱신일이 아니라 유예 마감이다(2026-12-16 앱 QA P2-3)
                let retrying = sub.status == "past_due"
                term(retrying ? "결제 재시도 마감" : renews ? "App Store 갱신일" : "이용 가능한 마지막 날", StoreCopy.date(sub.currentPeriodEnd))
                Text(retrying ? AccountSubscriptionCopy.appleRetrying : renews ? StoreCopy.renewingNote : "App Store 구독을 해지했어요. \(StoreCopy.canceledNote)")
                    .foregroundStyle(Bq.muted)
                Text(StoreCopy.ownOnly).foregroundStyle(Bq.muted)
                Button(StoreCopy.manageLabel) { Task { await store.manage() } }
                    .buttonStyle(SecondaryButtonStyle())
            } else {
                term(sub.autoRenew == true ? "다음 결제일" : "이용 가능한 마지막 날", StoreCopy.date(sub.currentPeriodEnd))
                Text(StoreCopy.ownOnly).foregroundStyle(Bq.muted)
            }
        }
        .bqCard()
    }

    /// 구독 중이 아닌 사람에게만 — 무엇이 열리는지 먼저, 그다음 기간 고르기.
    private var buyCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("구독하면 열리는 것").font(.headline).foregroundStyle(Bq.title).accessibilityAddTraits(.isHeader)
            ForEach(StoreCopy.benefits, id: \.self) { Text("· \($0)").foregroundStyle(Bq.body) }
            if store.status?.loggedIn != true {
                Text(StoreCopy.payLogin).foregroundStyle(Bq.muted).padding(.top, 6)
                // 손님이 막다른 길에 서지 않게 — 그 자리에서 로그인하고 돌아오면 상품을 다시 읽는다(2026-12-06)
                Button("로그인하기") { loginOpen = true }
                    .buttonStyle(PrimaryButtonStyle())
                    .accessibilityIdentifier("store.login")
                    .sheet(isPresented: $loginOpen, onDismiss: { Task { await store.load() } }) { StoreLoginSheet() }
            } else if store.options.isEmpty {
                Text(store.loading ? "구독 상품을 불러오는 중…" : StoreCopy.noProducts).foregroundStyle(Bq.muted).padding(.top, 6)
            } else {
                Text(StoreCopy.pick).font(.headline).foregroundStyle(Bq.title).padding(.top, 6)
                Text(StoreCopy.pickNote).foregroundStyle(Bq.muted)
                ForEach(store.options) { option in
                    Button {
                        Task { await store.purchase(option) }
                    } label: {
                        VStack(spacing: 2) {
                            Text(store.busy ? StoreCopy.busy : option.label)
                            if let note = option.note, !store.busy { Text(note).font(.footnote.bold()) }
                        }
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(store.busy)
                }
            }
        }
        .bqCard()
    }

    /// 자동 갱신 안내와 약관·개인정보 처리방침(App Store 심사 3.1.2). 앱 호스트 문서만 연다.
    private var terms: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(StoreCopy.renewalTerms).font(.footnote).foregroundStyle(Bq.muted)
            HStack(spacing: 16) {
                Button("이용약관") { legal = LegalSheet(id: "terms") }
                Button("개인정보처리방침") { legal = LegalSheet(id: "privacy") }
            }
            .font(.footnote)
            .foregroundStyle(Bq.accent)
        }
    }

    private func term(_ label: String, _ value: String) -> some View {
        HStack(spacing: 12) {
            Text(label).foregroundStyle(Bq.muted)
            Text(value).bold().foregroundStyle(Bq.body)
        }
    }

}

/// 구독 화면에서 여는 약관 문서 하나(native-legal.json 의 이름)
struct LegalSheet: Identifiable { let id: String }

/// 구독 화면의 로그인 시트 — 모임 화면 GroupLoginSheet 와 같은 구성(계정 칸 하나), 로그인되면 닫힌다
private struct StoreLoginSheet: View {
    @ObservedObject private var auth = AuthModel.shared
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            // 따로 된 로그인 화면(안드로이드 Login.kt) — 「게스트로 시작하기」·「돌아가기」는 시트를 닫는다
            LoginView(leave: { dismiss() })
                .commonDestinations()
                .navigationTitle("로그인")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("닫기") { dismiss() } } }
                .task { await auth.refresh(shared: true) }
                .onChange(of: auth.user?.nickname) { n in if n != nil { dismiss() } }
        }
    }
}
