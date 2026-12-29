import AuthenticationServices
import SwiftUI

/// 「내 계정」 화면(AccountScreen)의 칸들 — 안드로이드 Account.kt AccountScreen 과 같은 순서(2026-12-09 G3):
/// 회원 정보 → 출석·달란트 → 구독(「구독 관리」) → 내 구독 → 이번 주 암송 브리핑 → (내 선물권 → 보관함 「2027 나의 말씀」) → 결제와 문의 → 나의 묵상·기도 기록 → 내 활동 → 로그아웃·탈퇴.
/// 손님의 로그인 단추는 따로 된 로그인 화면(LoginView, 안드로이드 Login.kt)이 맡는다(2026-12-09 분리).
/// 「🎟️ 선물권·초대권 코드」 입구(→ 내 이용권의 등록 칸)·결제 내역·영수증·환불 입구도 안드로이드와 같다(2026-12-19 사용자 결정 — 12-06·12-09 에
/// App Store 3.1.1 을 이유로 뺐던 것은 사용자 결정이 아니었다).
struct AccountSection: View {
    @ObservedObject var auth: AuthModel
    /// 앱 경로로 옮겨 가기(RootView.open) — 묵상 기록·내 기록·초장 바로가기·로그아웃 뒤 첫 화면. nil 이면 바로가기를 그리지 않는다
    var go: ((String) -> Void)? = nil
    /// 탈퇴 신청이 끝났을 때 — 내 계정 화면이 로그인 화면의 30일 복구 안내로 바꾼다(안드로이드 go("/login?deleted=1"))
    var onWithdrawn: () -> Void = {}
    /// 조원 카드에서 왔을 때 공개 스위치 줄을 잠깐 강조(AccountView.focusPrivacy)
    var highlightPrivacy = false
    @State private var showWithdraw = false
    /// 닉네임·출석·구독·브리핑·수단 연결·공개 설정·문의 답변 수(AccountExtras.swift — 안드로이드 Account.kt 와 같은 API·문장)
    @StateObject private var extras = AccountExtrasModel()
    @ObservedObject private var subscribe = SubscribeAvailability.shared
    @State private var nicknameAsk: String?
    /// 「이 이름 그대로 쓰기」 확인 창 — 지금 이름
    @State private var keepAsk: String?
    @State private var linkAsk: String?
    /// 「자동 결제 끄기」 확인 창 — 문장
    @State private var stopAsk: String?

    var body: some View {
        // Group 에 붙인 수식어는 안의 칸마다 붙는다 — 불러오기·확인 창은 계정 칸 하나에만 붙인다
        Group {
            accountSectionWithEffects
            if let me = auth.me, me.user != nil { memberSections(me) }
        }
    }

    private var accountSectionWithEffects: some View {
        accountSection
        // 사람이 바뀌면(로그인·로그아웃) 다시 읽는다
        .task(id: auth.user?.userCode ?? "guest") {
            await extras.load(loggedIn: auth.user != nil)
        }
        .confirmationDialog(NicknamePromptCopy.confirmSetTitle(nicknameAsk ?? ""), isPresented: Binding(get: { nicknameAsk != nil }, set: { if !$0 { nicknameAsk = nil } }),
                            titleVisibility: .visible) {
            Button(NicknamePromptCopy.confirmSetButton) {
                if let name = nicknameAsk { Task { await extras.setNickname(name, auth: auth) } }
                nicknameAsk = nil
            }
            Button(NicknamePromptCopy.retry, role: .cancel) { nicknameAsk = nil }
        } message: {
            Text(NicknamePromptCopy.confirmNote)
        }
        .confirmationDialog(NicknamePromptCopy.confirmKeepTitle(keepAsk ?? ""), isPresented: Binding(get: { keepAsk != nil }, set: { if !$0 { keepAsk = nil } }),
                            titleVisibility: .visible) {
            // 안드로이드 Account.kt — 확정 단추는 「이 이름 그대로 쓰기」(NicknameLockText.KEEP)
            Button(NicknamePromptCopy.keep) {
                if keepAsk != nil { Task { await extras.keepNickname(auth: auth) } }
                keepAsk = nil
            }
            Button(NicknamePromptCopy.retry, role: .cancel) { keepAsk = nil }
        } message: {
            Text(NicknamePromptCopy.confirmNote)
        }
        .confirmationDialog(AccountLink.confirmTitle, isPresented: Binding(get: { linkAsk != nil }, set: { if !$0 { linkAsk = nil } }),
                            titleVisibility: .visible) {
            Button("연결하기") {
                if let p = linkAsk { Task { await extras.startLink(p, auth: auth) } }
                linkAsk = nil
            }
            Button("취소", role: .cancel) { linkAsk = nil }
        } message: {
            Text(AccountLink.confirmText(for: auth.me))
        }
        .confirmationDialog(stopAsk ?? "", isPresented: Binding(get: { stopAsk != nil }, set: { if !$0 { stopAsk = nil } }),
                            titleVisibility: .visible) {
            Button(AccountSubscriptionCopy.stopLabel, role: .destructive) {
                if stopAsk != nil { Task { await extras.autoRenewOff() } }
                stopAsk = nil
            }
            Button(AccountSubscriptionCopy.stopDismiss, role: .cancel) { stopAsk = nil }
        }
    }

    /// 로그인한 사람의 칸 — 안드로이드 AccountScreen 의 2)~8)
    @ViewBuilder
    private func memberSections(_ me: MeResponse) -> some View {
        // 불러오기 실패 안내는 맨 위에 남긴다(달란트 칸은 12-23 사용자 지시로 「내 선물권」 아래로 옮겼다)
        if !extras.failed.isEmpty && extras.failed != ["briefing"] {
            Section {
                Text("일부 계정 정보를 불러오지 못했어요. 다시 확인해 주세요.").font(.footnote).foregroundStyle(Bq.amberFg)
                Button("계정 정보 다시 불러오기") { Task { await extras.load(loggedIn: true) } }
                    .accessibilityIdentifier("account.reload")
            }
        }
        // 3) 구독 줄 — 안드로이드 Account.kt 「구독」 카드: 플랜 문구 + 「구독 관리」, 구독이 없으면 앱 안 구독(StoreKit)이 켜졌을 때만 「구독하기」
        Section("구독") {
            let plan = AccountSubscriptionCopy.planLabel(userPlan: me.user?.plan, reply: extras.sub)
            Text(AccountSubscriptionCopy.planLine(plan)).font(.body.weight(.bold)).foregroundStyle(Bq.title)
                .accessibilityIdentifier("account.planLine")
            // 코드를 손에 든 사람의 입구(웹 data-redeem-entry) — 안드로이드처럼 내 이용권(/access)의 등록 칸으로
            NavigationLink(value: CommonRoute.subscription) {
                Text(AccountScreenCopy.redeemEntry).font(.body).foregroundStyle(Bq.accentStrong).underline()
            }
            .accessibilityIdentifier("account.redeemEntry")
            if plan != nil {
                // 안드로이드 「구독 관리」 — 결제 내역(/settings/billing)으로
                NavigationLink(value: CommonRoute.billing(refunds: false)) {
                    Text("구독 관리").font(.body.weight(.semibold)).foregroundStyle(Bq.accentStrong)
                }
                .accessibilityIdentifier("account.manageSubscription")
            } else if AccountSubscriptionCopy.offerSubscribe(extras.sub) {
                SubscribeCta(strong: true, wide: true) {
                    Task { await auth.refresh(); await extras.load(loggedIn: auth.user != nil) }
                }
            }
            // 선물권·초대권 등 받은 기간이 남아 구독 단추가 없는 이유와 「언제부터」(안드로이드 SubscribeCopy.waitUntil)
            if subscribe.available, let s = extras.sub?.subscription, AccountSubscriptionCopy.mustWait(s) {
                Text(StoreCopy.waitUntil(s.currentPeriodEnd)).font(.body).foregroundStyle(Bq.muted)
                    .accessibilityIdentifier("account.subscription.waitUntil")
            }
        }
        // 4) 내 구독 — 결제 정보가 브리핑보다 먼저
        AccountSubscriptionCard(model: extras) { stopAsk = $0 }
        // 5) 이번 주 암송 브리핑 — 접힌 한 줄, 펼치면 그때 불러온다
        Section { BriefingDisclosure(model: extras) }
        // 5-1) 내 선물권 — 웹에서 산 선물권 코드의 조회·전달만(안드로이드 MyGiftPassesCard, 사기·가격은 없다)
        MyGiftPassesSection()
        // 5-1b) 출석 · 달란트 — 12-23 사용자 지시로 「내 선물권」 아래(안드로이드 Account.kt 와 같은 순서)
        Section("출석 · 달란트") {
            if let t = extras.talents {
                AttendanceTalentsView(talents: t, busy: extras.busy, error: extras.attendNotice) {
                    Task { await extras.attend() }
                }
            } else if !extras.failed.contains("talents") {
                Text("불러오는 중…").font(.footnote).foregroundStyle(Bq.muted)
            }
        }
        // 5-2) 보관함 — 2027 나의 말씀(뽑은 사람만, 뽑기는 홈 배너에서만). 불러오기는 AccountView 가 들어올 때마다 한다
        NewYearWordLockerSection(model: NewYearWordModel.shared)
        // 6) 결제와 문의 — 문의 답변은 문의 내역으로 온다, 로그인 없이 되는 길은 고객지원.
        // 새 답변 수는 안드로이드 계정 화면 종(ReportsBell)의 빨간 점·「새 답변 N건」과 같은 값(GET /api/report/unread)
        Section {
            // 안드로이드 Account.kt 「결제와 문의」 — 결제 내역 · 영수증 / 환불 신청·처리 내역(/settings/billing#refunds)
            NavigationLink(value: CommonRoute.billing(refunds: false)) { Text(AccountScreenCopy.billingHistory).foregroundStyle(Bq.body) }
                .accessibilityIdentifier("account.billing")
            NavigationLink(value: CommonRoute.billing(refunds: true)) { Text(AccountScreenCopy.refunds).foregroundStyle(Bq.body) }
                .accessibilityIdentifier("account.refunds")
            NavigationLink(value: CommonRoute.reports) {
                HStack {
                    Text("내 문의 내역 보기").foregroundStyle(Bq.body)
                    Spacer()
                    if extras.unread > 0 {
                        Text("새 답변 \(extras.unread)건").font(.footnote.weight(.bold)).foregroundStyle(.white)
                            .padding(.horizontal, 8).padding(.vertical, 2)
                            .background(Color(red: 0.94, green: 0.27, blue: 0.27), in: Capsule())
                    }
                }
            }
            .accessibilityLabel(extras.unread > 0 ? "내 문의 내역 보기 — 새 답변 \(extras.unread)건" : "내 문의 내역 보기")
            .accessibilityIdentifier("account.reports")
            .onAppear { Task { await extras.refreshUnread() } }
            NavigationLink(value: CommonRoute.support) { Text(AccountScreenCopy.support).foregroundStyle(Bq.body) }
                .accessibilityIdentifier("account.support")
        } header: {
            Text(AccountScreenCopy.billingTitle)
        } footer: {
            Text(AccountScreenCopy.billingHint)
        }
        if let go {
            // 안드로이드 Account.kt — 「나의 묵상·기도 기록」(JournalEntryLink)은 따로 한 줄
            Section {
                AccountShortcutRow(title: AccountShortcuts.journal.title, id: "account.journal") { go(AccountShortcuts.journal.path) }
            }
        }
        // 7) 내 활동 — 내 기록·초장·다른 로그인 수단 연결·조원에게 보일 것
        Section {
            if let go {
                AccountShortcutRow(title: AccountShortcuts.stats.title, id: "account.stats") { go(AccountShortcuts.stats.path) }
                AccountShortcutRow(title: AccountShortcuts.meadow.title, id: "account.meadow") { go(AccountShortcuts.meadow.path) }
            }
            ProviderLinkRows(me: me, busy: extras.busy == "link") { provider in
                if extras.busy == nil { linkAsk = provider }
            }
            LastActiveToggle(model: extras)
                .id(AccountPrivacyFocus.rowId)
                .listRowBackground(highlightPrivacy ? Bq.accent.opacity(0.18) : nil)
        } header: {
            Text(AccountScreenCopy.activityTitle)
        } footer: {
            Text(AccountScreenCopy.activityHint)
        }
        // 8) 로그아웃·탈퇴 — 맨 아래(안드로이드 LeaveSection)
        Section {
            Button {
                Task { if await auth.logout() { go?("/") } }
            } label: {
                Text(auth.busy == "logout" ? "로그아웃 중…" : "로그아웃").foregroundStyle(Bq.body).frame(maxWidth: .infinity)
            }
            .disabled(auth.busy != nil)
            .accessibilityIdentifier("account.logout")
            ForEach(WithdrawCopy.lines(me.deletion), id: \.self) { line in
                Text(line).font(.body).foregroundStyle(Bq.muted).multilineTextAlignment(.center).frame(maxWidth: .infinity)
            }
            Button { showWithdraw = true } label: {
                Text(WithdrawCopy.entry).font(.body).foregroundStyle(Bq.muted).underline().frame(maxWidth: .infinity)
            }
            .disabled(auth.busy != nil)
            .accessibilityIdentifier("account.withdraw")
        } header: {
            Text(AccountScreenCopy.leaveTitle)
        } footer: {
            Text(AccountScreenCopy.leaveHint)
        }
    }

    private var accountSection: some View {
        Section("계정") {
            if let user = auth.user {
                if auth.me?.loginSwitchWarning == true {
                    Text("최근 로그인이 반복됐습니다. 본인이 아니라면 연결된 카카오·구글 계정의 보안을 확인하고 고객지원에 문의해 주세요.")
                        .font(.footnote).foregroundStyle(Bq.amberFg)
                }
                if let m = auth.message {
                    Text(m).font(.footnote).foregroundStyle(Bq.accentStrong).accessibilityIdentifier("account.message")
                }
                if let m = extras.notice {
                    Text(m).font(.footnote).foregroundStyle(Bq.accentStrong).accessibilityIdentifier("account.extras.message")
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(user.nickname ?? "닉네임을 정해주세요").font(.headline).foregroundStyle(Bq.title)
                    // 안드로이드 — 「내 코드 ABC  ·  베이직 월간 구독 중 🌿」 / 「…  ·  무료 이용 중」
                    Text(AccountSubscriptionCopy.memberLine(userCode: user.userCode,
                                                            planLabel: AccountSubscriptionCopy.planLabel(userPlan: user.plan, reply: extras.sub)))
                        .font(.footnote).foregroundStyle(Bq.muted).textSelection(.enabled)
                        .accessibilityIdentifier("account.memberLine")
                }
                .accessibilityElement(children: .combine)
                if user.nicknameLocked == false {
                    NicknameSetterView(busy: extras.busy == "nickname") { name in
                        if extras.busy == nil { nicknameAsk = name }
                    }
                    if let current = user.nickname, !current.isEmpty {
                        Button(NicknamePromptCopy.keep) { if extras.busy == nil { keepAsk = current } }
                            .disabled(extras.busy != nil)
                            .accessibilityIdentifier("account.nickname.keep")
                    }
                } else if user.nicknameLocked == true {
                    Text("닉네임은 한 번 정하면 바꿀 수 없어요.").font(.footnote).foregroundStyle(Bq.muted)
                }
                // 로그인한 사람에게도 — 안드로이드 Account.kt ONE_DEVICE_NOTICE 자리(닉네임 칸 아래)
                Text(AuthModel.oneDeviceNotice).font(.footnote).foregroundStyle(Bq.muted)
                    .accessibilityIdentifier("account.oneDevice")
            } else {
                // 손님 — 이 칸은 내 계정 화면에서만 쓰이고, 손님에게는 그 화면이 로그인 화면(LoginView)을 그린다. 불러오는 동안의 자리
                Text("로그인 상태를 확인하고 있어요.").font(.footnote).foregroundStyle(Bq.muted)
                if let m = auth.message {
                    Text(m).font(.footnote).foregroundStyle(Bq.accentStrong).accessibilityIdentifier("account.message")
                }
            }
        }
        .sheet(isPresented: $showWithdraw) { WithdrawView(auth: auth, onDone: onWithdrawn) }
    }
}

/// 내 계정 화면의 칸 이름·안내 — 안드로이드 Account.kt Fold 의 제목·힌트 글자 그대로
enum AccountScreenCopy {
    static let billingTitle = "결제와 문의"
    static let billingHint = "결제 내역·영수증·문의 내역·고객지원"
    static let billingHistory = "결제 내역 · 영수증"
    static let refunds = "환불 신청·처리 내역"
    /// 「구독」 칸의 코드 입구 — 안드로이드 Account.kt BqTextLink 글자 그대로
    static var redeemEntry: String { bqCopy("🎟️ 선물권·초대권 코드가 있으세요?") }
    static let support = "고객지원 · 복구 · 삭제 요청"
    static let activityTitle = "내 활동"
    static let activityHint = "내 기록·초장·로그인 수단 연결·조원에게 보일 것"
    static let leaveTitle = "로그아웃·탈퇴"
    static let leaveHint = "탈퇴하면 어떻게 되는지 함께 적어 뒀어요"
}

/// 탈퇴 문구·확인 낱말 — 안드로이드 Account.kt LeaveSection·BqConfirmDialog(requireText) 와 같은 글자
enum WithdrawCopy {
    static let defaultLines = ["탈퇴하면 모든 기기에서 로그아웃되고, 30일이 지나면 계정이 삭제돼요."]
    /// 「로그아웃·탈퇴」 칸의 탈퇴 입구(안드로이드 LeaveSection BqTextLink)
    static let entry = "계정 탈퇴"
    static let reasonsTitle = "떠나시는 이유를 알려 주세요 (여러 개 가능)"
    static let detailLabel = "더 하고 싶은 말이 있다면 (선택)"
    static let detailPlaceholder = "불편했던 점이나 바라는 점을 적어 주시면 다음 분들을 위해 쓰겠습니다."
    static let detailLimit = 500
    static let confirmTitle = "계정을 탈퇴할까요?"
    static let confirmTail = "30일이 지나면 주기적으로 실행되는 삭제 작업이 계정·구독·나눔을 지워요. 그 뒤로는 되살릴 수 없어요."
    /// 웹 WITHDRAW_CONFIRM_WORD — 이 낱말을 직접 입력해야 확정 단추가 열린다
    static let confirmWord = "탈퇴"
    static func lines(_ deletion: [String]?) -> [String] { deletion ?? defaultLines }
    static func confirmMessage(_ deletion: [String]?) -> String { lines(deletion).joined(separator: "\n") + "\n\n" + confirmTail }
    static func ready(typed: String) -> Bool { typed.trimmingCharacters(in: .whitespacesAndNewlines) == confirmWord }
    static func counter(_ detail: String) -> String { "\(detail.count)/\(detailLimit)" }
}

/// 회원탈퇴 — 안드로이드 LeaveSection: 서버 안내 문장(deletion) → 이유(여러 개)·더 하고 싶은 말(0/500) → 「그만두기」/「탈퇴하기」
/// → 확인 단계(「탈퇴」를 직접 입력해야 「탈퇴하기」가 열린다) → POST /api/auth/delete.
struct WithdrawView: View {
    @ObservedObject var auth: AuthModel
    /// 탈퇴 신청이 받아들여진 뒤(시트를 닫은 다음) — 로그인 화면의 30일 복구 안내로
    var onDone: () -> Void = {}
    @Environment(\.dismiss) private var dismiss
    @State private var picked: Set<String> = []
    @State private var detail = ""
    @State private var confirm = false
    @State private var typed = ""

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ForEach(WithdrawCopy.lines(auth.me?.deletion), id: \.self) { line in
                        Text(line).font(.body).foregroundStyle(Bq.muted)
                    }
                }
                if confirm { confirmSection } else { formSections }
            }
            .navigationTitle("회원탈퇴")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("닫기") { dismiss() } } }
        }
    }

    @ViewBuilder private var formSections: some View {
        Section(WithdrawCopy.reasonsTitle) {
            ForEach(AuthModel.withdrawReasons, id: \.0) { key, label in
                Button {
                    if picked.contains(key) { picked.remove(key) } else { picked.insert(key) }
                } label: {
                    HStack {
                        Image(systemName: picked.contains(key) ? "checkmark.square.fill" : "square")
                            .foregroundStyle(picked.contains(key) ? Bq.accent : Bq.muted)
                            .accessibilityHidden(true)
                        Text(label).foregroundStyle(Bq.body)
                        Spacer()
                    }
                }
                .accessibilityAddTraits(picked.contains(key) ? .isSelected : [])
            }
        }
        Section {
            VStack(alignment: .leading, spacing: 4) {
                Text(WithdrawCopy.detailLabel).font(.body).foregroundStyle(Bq.muted)
                TextField(WithdrawCopy.detailPlaceholder, text: Binding(get: { detail }, set: { detail = String($0.prefix(WithdrawCopy.detailLimit)) }), axis: .vertical)
                    .lineLimit(3...6)
                    .accessibilityLabel(WithdrawCopy.detailLabel)
                Text(WithdrawCopy.counter(detail)).font(.caption).foregroundStyle(Bq.muted)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
        Section {
            HStack(spacing: 8) {
                Button { dismiss() } label: { Text("그만두기").frame(maxWidth: .infinity) }
                    .buttonStyle(SecondaryButtonStyle())
                    .disabled(auth.busy != nil)
                Button { typed = ""; confirm = true } label: {
                    Text(auth.busy == "delete" ? "처리 중…" : "탈퇴하기").foregroundStyle(Bq.bad).frame(maxWidth: .infinity)
                }
                .buttonStyle(SecondaryButtonStyle())
                .disabled(auth.busy != nil)
                .accessibilityIdentifier("withdraw.start")
            }
        }
    }

    @ViewBuilder private var confirmSection: some View {
        Section {
            VStack(alignment: .leading, spacing: 8) {
                Text(WithdrawCopy.confirmTitle).font(.title3.weight(.bold)).foregroundStyle(Bq.title)
                    .accessibilityAddTraits(.isHeader)
                Text(WithdrawCopy.confirmMessage(auth.me?.deletion)).font(.body).foregroundStyle(Bq.body)
                (Text("확인하려면 ") + Text(WithdrawCopy.confirmWord).bold() + Text("를 입력해 주세요"))
                    .font(.body).foregroundColor(Bq.muted).padding(.top, 8)
                TextField("", text: $typed)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .padding(.horizontal, 12).frame(minHeight: 44)
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(Bq.line, lineWidth: 1))
                    .accessibilityLabel("확인 낱말 입력")
                    .accessibilityIdentifier("withdraw.confirmWord")
            }
        }
        Section {
            HStack(spacing: 8) {
                // 안드로이드 BqConfirmDialog(danger) 순서 — 확정은 왼쪽 보조(amber), 「그만둘게요」는 오른쪽 기본
                Button {
                    Task {
                        let keys = AuthModel.withdrawReasons.map(\.0).filter { picked.contains($0) }
                        if await auth.withdraw(reasons: keys, detail: detail) { dismiss(); onDone() }
                    }
                } label: {
                    Text(auth.busy == "delete" ? "처리 중…" : "탈퇴하기").foregroundStyle(Bq.amberFg).frame(maxWidth: .infinity)
                }
                .buttonStyle(SecondaryButtonStyle())
                .disabled(auth.busy != nil || !WithdrawCopy.ready(typed: typed))
                .opacity(WithdrawCopy.ready(typed: typed) ? 1 : 0.5)
                .accessibilityIdentifier("withdraw.confirm")
                Button { confirm = false; typed = "" } label: { Text("그만둘게요").frame(maxWidth: .infinity) }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(auth.busy != nil)
            }
        }
    }
}

/// 계정 칸의 바로가기 — 안드로이드 Account.kt 의 글자·경로 그대로. 경로는 RootView.open 이 정원 탭 화면으로 연다.
enum AccountShortcuts {
    static let journal = (title: "나의 묵상·기도 기록", path: "/account/journal")
    static let stats = (title: "내 기록 보기", path: "/stats")
    static var meadow: (title: String, path: String) { (title: bqCopy("🐑 선한 목자의 초장 — 친구 초대하기"), path: "/meadow") }
    static var all: [(title: String, path: String)] { [journal, stats, meadow] }
}

struct AccountShortcutRow: View {
    let title: String
    let id: String
    let action: () -> Void
    /// 확정안 — 줄 앞 색 원 선 아이콘(제목 앞 이모지가 있으면 그 자리를 아이콘으로). 묵상·기록=말씀, 초장=새순
    private var icon: (String, BqTone, String) {
        if let sp = BqEmojiIcon.split(title) { return (sp.symbol, sp.tone, sp.text) }
        switch id {
        case "account.journal": return ("book", .word, title)
        case "account.stats": return ("chart.bar", .word, title)
        default: return ("", .word, title)
        }
    }

    var body: some View {
        let ic = icon
        Button(action: action) {
            HStack(spacing: 12) {
                if !ic.0.isEmpty { BqIconCircle(systemName: ic.0, tone: ic.1, size: 34) }
                Text(ic.2).foregroundStyle(Bq.body)
                Spacer(minLength: 8)
                GoPill()
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(GoRowButtonStyle())
        .accessibilityIdentifier(id)
    }
}
