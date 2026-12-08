import AuthenticationServices
import SwiftUI

/// 「내 계정」 화면(AccountScreen)의 칸들 — 로그인한 회원 정보·출석·구독·내 활동·로그아웃·탈퇴.
/// 손님의 로그인 단추는 따로 된 로그인 화면(LoginView, 안드로이드 Login.kt)이 맡는다(2026-12-09 분리).
struct AccountSection: View {
    @ObservedObject var auth: AuthModel
    /// 앱 경로로 옮겨 가기(RootView.open) — 묵상 기록·내 기록·초장 바로가기. nil 이면 바로가기를 그리지 않는다
    var go: ((String) -> Void)? = nil
    /// 탈퇴 신청이 끝났을 때 — 내 계정 화면이 로그인 화면의 30일 복구 안내로 바꾼다(안드로이드 go("/login?deleted=1"))
    var onWithdrawn: () -> Void = {}
    @State private var showWithdraw = false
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
            } else {
                // 안드로이드 Account.kt 「구독 관리」 — iOS 는 내 이용권(App Store 구독) 화면으로
                NavigationLink(value: CommonRoute.subscription) {
                    Text("구독 관리").font(.body.weight(.semibold)).foregroundStyle(Bq.accentStrong)
                }
                .accessibilityIdentifier("account.manageSubscription")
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
            } else {
                // 손님 — 이 칸은 내 계정 화면에서만 쓰이고, 손님에게는 그 화면이 로그인 화면(LoginView)을 그린다. 불러오는 동안의 자리
                Text("로그인 상태를 확인하고 있어요.").font(.footnote).foregroundStyle(Bq.muted)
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
        .sheet(isPresented: $showWithdraw) { WithdrawView(auth: auth, onDone: onWithdrawn) }
    }

    private func providerNames(_ p: MeResponse.Providers?) -> String {
        var names: [String] = []
        if p?.apple == true { names.append("Apple") }
        if p?.kakao == true { names.append("카카오") }
        if p?.google == true { names.append("구글") }
        return names.isEmpty ? "-" : names.joined(separator: " · ")
    }

}

/// 탈퇴 문구·확인 낱말 — 안드로이드 Account.kt LeaveSection·BqConfirmDialog(requireText) 와 같은 글자
enum WithdrawCopy {
    static let defaultLines = ["탈퇴하면 모든 기기에서 로그아웃되고, 30일이 지나면 계정이 삭제돼요."]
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
