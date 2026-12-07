import SwiftUI

/// 「내 이용권」 — 안드로이드 NativeAccessScreen(이용권 상태·구독 혜택·구독하기)과 NativeBillingScreen 의 「지금 구독」 카드(Play 구독 관리)를 합친 화면.
/// 구매는 서버 /api/features 의 appleIap 이 켜졌을 때만 연다. 꺼져 있으면 「구매를 제공하지 않습니다」 한 줄만(웹 결제 안내·링크 없음).
struct SubscriptionView: View {
    @StateObject private var store = StoreCheckout()
    @State private var web: WebPage?
    @State private var loginOpen = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text("내 이용권")
                    .font(Bq.display(24)).foregroundStyle(Bq.title)
                    .accessibilityAddTraits(.isHeader)
                OnboardingHint("access")
                Text(store.iapOn ? StoreCopy.note : StoreCopy.noSale).foregroundStyle(Bq.body)
                statusLine
                if let sub = store.status?.subscription { currentCard(sub) }
                if store.iapOn && !store.loading && store.statusError == nil && store.status?.subscription == nil {
                    buyCard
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
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 32)
        }
        .background(Bq.page.ignoresSafeArea())
        .navigationTitle("내 이용권")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $web) { SafariView(url: $0.url).ignoresSafeArea() }
        .task { await store.load() }
        .refreshable { await store.load() }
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
            Text("결제가 안 돼 구독 기능이 잠겨 있어요. 결제수단을 확인해 주세요.").foregroundStyle(Bq.body)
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

    /// 지금 구독 — App Store 로 산 구독이면 갱신일과 구독 관리 단추(PlayManage 대응).
    private func currentCard(_ sub: StoreSubscriptionStatus.Plan) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("지금 구독").font(.headline).foregroundStyle(Bq.title).accessibilityAddTraits(.isHeader)
            Text(sub.label ?? "구독").foregroundStyle(Bq.title)
            if store.status?.isApple == true {
                let renews = sub.status != "canceled"
                term(renews ? "App Store 갱신일" : "이용 가능한 마지막 날", StoreCopy.date(sub.currentPeriodEnd))
                Text(renews ? StoreCopy.renewingNote : "App Store 구독을 해지했어요. \(StoreCopy.canceledNote)")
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
                Button("이용약관") { open("/terms") }
                Button("개인정보처리방침") { open("/privacy") }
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

    private func open(_ path: String) {
        web = WebPage(url: URL(string: ApiClient.shared.origin.absoluteString + path)!)
    }
}

/// 구독 화면의 로그인 시트 — 모임 화면 GroupLoginSheet 와 같은 구성(계정 칸 하나), 로그인되면 닫힌다
private struct StoreLoginSheet: View {
    @ObservedObject private var auth = AuthModel.shared
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            List { AccountSection(auth: auth) }
                .navigationTitle("로그인")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("닫기") { dismiss() } } }
                .task { await auth.refresh() }
                .onChange(of: auth.user?.nickname) { n in if n != nil { dismiss() } }
        }
    }
}
