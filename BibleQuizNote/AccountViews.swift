import AuthenticationServices
import SwiftUI

/// 설정 탭의 계정 칸 — 손님이면 로그인 단추(Apple 이 켜졌을 때만 셋 다), 로그인했으면 회원 정보·로그아웃·탈퇴.
struct AccountSection: View {
    @ObservedObject var auth: AuthModel
    /// 앱 경로로 옮겨 가기(설정 탭이 RootView.open 으로 넘긴다) — 묵상 기록·내 기록·초장 바로가기. nil 이면 바로가기를 그리지 않는다(모임 탭의 로그인 시트)
    var go: ((String) -> Void)? = nil
    /// 결제 심사용 로그인 문이 열려 있는가(GET /api/auth/review) — 손님일 때만 묻는다(안드로이드 LoginAccess)
    @State private var reviewOpen = false
    @State private var showWithdraw = false
    @Environment(\.colorScheme) private var scheme
    /// 닉네임·출석·브리핑·수단 연결·공개 설정·문의 답변 수(AccountExtras.swift — 안드로이드 Account.kt 와 같은 API·문장)
    @StateObject private var extras = AccountExtrasModel()
    @State private var nicknameAsk: String?
    /// 「이 이름 그대로 쓰기」 확인 창 — 지금 이름
    @State private var keepAsk: String?
    @State private var linkAsk: String?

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
            reviewOpen = auth.user == nil ? await ReviewLogin.doorOpen() : false
        }
        .confirmationDialog("닉네임을 '\(nicknameAsk ?? "")' 로 정할까요?", isPresented: Binding(get: { nicknameAsk != nil }, set: { if !$0 { nicknameAsk = nil } }),
                            titleVisibility: .visible) {
            Button("이 닉네임으로 정하기") {
                if let name = nicknameAsk { Task { await extras.setNickname(name, auth: auth) } }
                nicknameAsk = nil
            }
            Button("다시 고를게요", role: .cancel) { nicknameAsk = nil }
        } message: {
            Text("한 번 정하면 다시는 바꿀 수 없어요.")
        }
        .confirmationDialog("닉네임을 '\(keepAsk ?? "")' 로 정할까요?", isPresented: Binding(get: { keepAsk != nil }, set: { if !$0 { keepAsk = nil } }),
                            titleVisibility: .visible) {
            Button("이 닉네임으로 정하기") {
                if keepAsk != nil { Task { await extras.keepNickname(auth: auth) } }
                keepAsk = nil
            }
            Button("다시 고를게요", role: .cancel) { keepAsk = nil }
        } message: {
            Text("한 번 정하면 다시는 바꿀 수 없어요.")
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
    }

    /// 로그인한 사람의 칸 — 출석·달란트, 내 활동(브리핑·로그인 수단 연결·조원에게 보일 것)
    @ViewBuilder
    private func memberSections(_ me: MeResponse) -> some View {
        Section("출석 · 달란트") {
            if let t = extras.talents {
                AttendanceTalentsView(talents: t, busy: extras.busy, error: extras.attendNotice) {
                    Task { await extras.attend() }
                }
            } else if !extras.failed.contains("talents") {
                Text("불러오는 중…").font(.footnote).foregroundStyle(Bq.muted)
            }
            if !extras.failed.isEmpty && extras.failed != ["briefing"] {
                Text("일부 계정 정보를 불러오지 못했어요. 다시 확인해 주세요.").font(.footnote).foregroundStyle(Bq.amberFg)
                Button("계정 정보 다시 불러오기") { Task { await extras.load(loggedIn: true) } }
                    .accessibilityIdentifier("account.reload")
            }
        }
        // 구독 줄 — 안드로이드 Account.kt 「구독」 카드. 구독이 없으면 앱 안 구독(StoreKit)이 켜졌을 때만 「구독하기」
        Section("구독") {
            Text(me.user?.plan != nil ? "구독 이용 중 🌿" : "무료로 이용 중이에요").font(.body.weight(.bold)).foregroundStyle(Bq.title)
            if me.user?.plan == nil {
                SubscribeCta(strong: true, wide: true) { Task { await auth.refresh() } }
            }
        }
        if let go {
            // 안드로이드 Account.kt — 「나의 묵상·기도 기록」(JournalEntryLink)과 「내 활동」의 내 기록·초장
            Section {
                AccountShortcutRow(title: AccountShortcuts.journal.title, id: "account.journal") { go(AccountShortcuts.journal.path) }
                AccountShortcutRow(title: AccountShortcuts.stats.title, id: "account.stats") { go(AccountShortcuts.stats.path) }
                AccountShortcutRow(title: AccountShortcuts.meadow.title, id: "account.meadow") { go(AccountShortcuts.meadow.path) }
            }
        }
        Section("내 활동") {
            BriefingDisclosure(model: extras)
            ProviderLinkRows(me: me, busy: extras.busy == "link") { provider in
                if extras.busy == nil { linkAsk = provider }
            }
            LastActiveToggle(model: extras)
        }
    }

    private var accountSection: some View {
        Section("계정") {
            if let user = auth.user {
                if auth.me?.loginSwitchWarning == true {
                    Text("최근 로그인이 반복됐습니다. 본인이 아니라면 연결된 카카오·구글 계정의 보안을 확인하고 고객지원에 문의해 주세요.")
                        .font(.footnote).foregroundStyle(Bq.amberFg)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(user.nickname ?? "닉네임을 정해주세요").font(.headline).foregroundStyle(Bq.title)
                    if let code = user.userCode {
                        Text("회원코드 \(code)").font(.footnote).foregroundStyle(Bq.muted).textSelection(.enabled)
                    }
                    Text("로그인 수단: \(providerNames(user.providers))").font(.footnote).foregroundStyle(Bq.muted)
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
                Button {
                    Task { await auth.logout() }
                } label: {
                    Text(auth.busy == "logout" ? "로그아웃 중…" : "로그아웃").foregroundStyle(Bq.body)
                }
                .disabled(auth.busy != nil)
                Button(role: .destructive) { showWithdraw = true } label: { Text("회원탈퇴") }
                    .disabled(auth.busy != nil)
                    .accessibilityIdentifier("account.withdraw")
            } else if auth.loginAvailable {
                VStack(alignment: .leading, spacing: 10) {
                    Text("로그인하면 푼 기록이 계정에 보관돼요.").font(.callout).foregroundStyle(Bq.body)
                    SignInWithAppleButton(.continue, onRequest: auth.prepareApple) { result in
                        Task { await auth.finishApple(result) }
                    }
                    .signInWithAppleButtonStyle(scheme == .dark ? .white : .black)
                    .frame(height: 48)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .disabled(auth.busy != nil)
                    .task { await auth.fetchAppleNonce() } // 서버 nonce 를 미리 받는다(onRequest 는 동기)
                    providerButton("카카오로 계속하기", provider: "kakao", bg: Bq.rgb(0xFEE500), fg: Bq.rgb(0x191919))
                    providerButton("구글로 계속하기", provider: "google", bg: Bq.card, fg: Bq.body, border: true)
                    Text("계속하면 이용약관과 개인정보처리방침에 동의하는 것으로 봐요. 이름·이메일은 받지 않아요.")
                        .font(.footnote).foregroundStyle(Bq.muted)
                    Text(AuthModel.oneDeviceNotice).font(.footnote).foregroundStyle(Bq.muted)
                }
                .padding(.vertical, 4)
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    Text("손님으로 이용 중").foregroundStyle(Bq.body)
                    Text(auth.loaded ? "기록은 이 기기에 묶여 있어요. 아이폰 로그인은 준비 중이에요." : "로그인 상태를 확인하고 있어요.")
                        .font(.footnote).foregroundStyle(Bq.muted)
                }
            }
            if auth.user == nil && reviewOpen {
                NavigationLink(value: CommonRoute.reviewLogin) {
                    Text(ReviewLoginCopy.link).font(.footnote).foregroundStyle(Bq.muted)
                }
                .accessibilityIdentifier("account.reviewLogin")
            }
            if let m = auth.message {
                Text(m).font(.footnote).foregroundStyle(Bq.accentStrong).accessibilityIdentifier("account.message")
            }
            if let m = extras.notice {
                Text(m).font(.footnote).foregroundStyle(Bq.accentStrong).accessibilityIdentifier("account.extras.message")
            }
            // 제보 답변은 문의 내역으로 온다(안드로이드 계정 화면의 「내 문의 내역 보기」), 로그인 없이 되는 길은 고객지원.
            // 새 답변 수는 안드로이드 계정 화면 종(ReportsBell)의 빨간 점·「새 답변 N건」과 같은 값(GET /api/report/unread)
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
            NavigationLink(value: CommonRoute.support) { Text("고객지원").foregroundStyle(Bq.body) }
        }
        .sheet(isPresented: $showWithdraw) { WithdrawView(auth: auth) }
    }

    private func providerNames(_ p: MeResponse.Providers?) -> String {
        var names: [String] = []
        if p?.apple == true { names.append("Apple") }
        if p?.kakao == true { names.append("카카오") }
        if p?.google == true { names.append("구글") }
        return names.isEmpty ? "-" : names.joined(separator: " · ")
    }

    private func providerButton(_ title: String, provider: String, bg: Color, fg: Color, border: Bool = false) -> some View {
        Button { auth.start(provider: provider) } label: {
            Text(auth.busy == provider ? "확인하고 있어요…" : title)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(fg)
                .frame(maxWidth: .infinity, minHeight: 48)
                .background(bg, in: RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(border ? Bq.line : .clear, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .disabled(auth.busy != nil)
    }
}

/// 회원탈퇴 — 이유(선택)·한 줄 의견 → 한 번 더 확인 → POST /api/auth/delete. 서버가 만든 안내 문장(deletion)을 그대로 보인다.
struct WithdrawView: View {
    @ObservedObject var auth: AuthModel
    @Environment(\.dismiss) private var dismiss
    @State private var picked: Set<String> = []
    @State private var detail = ""
    @State private var confirm = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text("탈퇴를 신청하면 30일 뒤 계정과 기록이 지워져요. 그 전에 다시 로그인하면 되살릴 수 있어요.")
                        .foregroundStyle(Bq.body)
                    ForEach(auth.me?.deletion ?? [], id: \.self) { line in
                        Text(line).font(.callout).foregroundStyle(Bq.amberFg)
                    }
                }
                Section("떠나시는 이유(선택)") {
                    ForEach(AuthModel.withdrawReasons, id: \.0) { key, label in
                        Button {
                            if picked.contains(key) { picked.remove(key) } else { picked.insert(key) }
                        } label: {
                            HStack {
                                Text(label).foregroundStyle(Bq.body)
                                Spacer()
                                if picked.contains(key) { Image(systemName: "checkmark").foregroundStyle(Bq.accent) }
                            }
                        }
                    }
                    TextField("더 하고 싶은 말(선택, 500자)", text: $detail, axis: .vertical)
                        .lineLimit(2...5)
                }
                Section {
                    Button(role: .destructive) { confirm = true } label: {
                        Text(auth.busy == "delete" ? "신청하고 있어요…" : "탈퇴 신청").frame(maxWidth: .infinity)
                    }
                    .disabled(auth.busy != nil)
                }
            }
            .navigationTitle("회원탈퇴")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("닫기") { dismiss() } } }
            .confirmationDialog("정말 탈퇴를 신청할까요?", isPresented: $confirm, titleVisibility: .visible) {
                Button("탈퇴 신청", role: .destructive) {
                    Task {
                        let keys = AuthModel.withdrawReasons.map(\.0).filter { picked.contains($0) }
                        if await auth.withdraw(reasons: keys, detail: detail) { dismiss() }
                    }
                }
                Button("취소", role: .cancel) {}
            }
        }
    }
}

/// 계정 칸의 바로가기 — 안드로이드 Account.kt 의 글자·경로 그대로. 경로는 RootView.open 이 정원 탭 화면으로 연다.
enum AccountShortcuts {
    static let journal = (title: "나의 묵상·기도 기록", path: "/account/journal")
    static let stats = (title: "내 기록 보기", path: "/stats")
    static let meadow = (title: "🐑 선한 목자의 초장 — 친구 초대하기", path: "/meadow")
    static let all = [journal, stats, meadow]
}

struct AccountShortcutRow: View {
    let title: String
    let id: String
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack {
                Text(title).foregroundStyle(Bq.body)
                Spacer()
                Image(systemName: "chevron.right").font(.footnote).foregroundStyle(Bq.muted).accessibilityHidden(true)
            }
        }
        .accessibilityIdentifier(id)
    }
}
