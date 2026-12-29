import AuthenticationServices
import SwiftUI

// 내 계정(/account)·로그인(/login) — 안드로이드 Account.kt AccountScreen·Login.kt LoginScreen 처럼 따로 된 화면(2026-12-09).
// 설정에는 「내 계정」 진입 줄만 두고, 홈 계정 줄은 로그인했으면 /account, 아니면 /login 으로 온다.
// 두 경로 모두 같은 문(AccountScreen)으로 들어와 로그인 여부로 그릴 화면을 고른다 — 안드로이드도 손님이 /account 에 오면 /login 으로 보낸다.

/// 로그인 화면 문구 — 안드로이드 Login.kt 글자 그대로
enum LoginCopy {
    /// Apple 단추가 서버 nonce 를 기다리는 동안
    static let applePreparing = "Apple 로그인을 준비하고 있어요."
    static let title = "로그인"
    static let checking = "로그인 정보를 확인하고 있어요…"
    static let loadFailed = "로그인 정보를 불러오지 못했어요."
    static let retry = "다시 시도"
    static let revoked = "로그인이 만료되었거나 다른 기기에서 새로 로그인해 이 기기의 로그인이 끊겼어요. 한 계정은 한 기기에서 쓸 수 있어요. 다시 로그인해 주세요."
    static let guestSoon = "카카오·구글 로그인은 곧 열려요 · 지금은 게스트로 시작할 수 있어요."
    static let guestStart = "게스트로 시작하기"
    static let guestNote = "게스트 기록은 이 기기에 남고, 로그인이 열리면 계정으로 옮겨 드려요."
    static var privacyLines: String { bqCopy("이름도 이메일도 프로필도 받지 않아요.\n로그인 연결 정보와 서비스 이용 기록을 저장해요.\n로그인하면 지금까지 푼 기록과 달란트가 계정에 안전하게 보관돼요.") }
    static let back = "돌아가기"
    static let support = "로그인할 수 없나요? 계정 복구 · 삭제 · 결제 문의"
    /// 약관 동의 문장 — (글자, 누르면 갈 경로). 링크 글자에는 공백을 붙이지 않는다
    static let consent: [(String, String?)] = [
        ("로그인하면 ", nil), ("이용약관", "/terms"), ("에 동의하고 ", nil), ("개인정보처리방침", "/privacy"), ("을 확인한 것으로 봅니다.", nil),
    ]
    /// 탈퇴 직후(/login?deleted=1) — 굵은 가운데 줄을 나눠 둔다
    static let deletedHead = "탈퇴 요청이 접수됐어요.\n"
    static let deletedBold = "30일 안에 같은 카카오·구글 계정으로 다시 로그인하면"
    static let deletedTail = " 기록과 달란트가 그대로 돌아와요.\n이용권은 원래 만료일 그대로예요. 유예 기간에도 남은 기간은 줄어들어요.\n30일 안에 다시 로그인해 복구해 주세요. 이후에는 삭제가 진행되어 복구를 보장할 수 없어요."

    /// 「카카오로 시작하기」 — 정보를 받았는데 열리지 않았으면 「 (준비 중)」(받기 전에는 붙이지 않는다)
    static func providerLabel(_ name: String, loaded: Bool, ready: Bool) -> String {
        "\(name)로 시작하기" + (loaded && !ready ? " (준비 중)" : "")
    }
    /// 단추가 열렸는가 — iOS 는 Apple 로그인이 켜졌을 때만 다른 수단을 연다(심사 지침 4.8)
    static func ready(loginAvailable: Bool, server: Bool?) -> Bool { loginAvailable && server == true }
    /// 게스트 상자 — 정보를 받았고 카카오·구글 모두 닫혔을 때
    static func showGuestPanel(loaded: Bool, kakao: Bool, google: Bool) -> Bool { loaded && !kakao && !google }

    /// 이용 제한으로 로그인이 막혔을 때 고정 문구 아래 두 줄(기간·사유) — 안드로이드 Login.kt BlockNoticeBox(웹 data-block-notice).
    /// 막힘(error=blocked)을 알린 직후이고 서버 /api/auth/me 의 blockNotice 에 period·reason 이 다 있을 때만
    static func blockLines(message: String?, notice: [String: String]?) -> (period: String, reason: String)? {
        guard message == LoginOutcome.errorText("blocked"),
              let period = notice?["period"], let reason = notice?["reason"],
              !period.trimmingCharacters(in: .whitespaces).isEmpty, !reason.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
        return (period, reason)
    }
}

/// 「내 계정」·「로그인」의 문 — 로그인했으면 내 계정, 아니면 로그인 화면. deleted 는 탈퇴 직후의 30일 복구 안내
struct AccountScreen: View {
    var deleted = false
    /// 조원 카드 「내 정보 공개 설정」에서 왔다 — 공개 스위치로 내려가 잠깐 강조
    var focusPrivacy = false
    @ObservedObject private var auth = AuthModel.shared
    /// 로그인을 마치면 열 경로(/login?next=) — 묵상 기록·코스 체험에서 로그인하러 왔을 때 그 화면으로 돌아간다
    var next: String? = nil
    /// 이 화면에서 탈퇴를 마쳤다 — 로그인 화면에 복구 안내를 띄운다
    @State private var withdrawn = false

    var body: some View {
        Group {
            if auth.user != nil {
                AccountView(auth: auth, focusPrivacy: focusPrivacy, onWithdrawn: { withdrawn = true })
            } else {
                LoginView(deleted: deleted || withdrawn)
            }
        }
        .task { await auth.refresh(shared: true) }
        // 로그인 전 → 후로 바뀐 순간 한 번만(이미 로그인된 채 열렸으면 계정 화면 그대로)
        .onChange(of: auth.user != nil) { loggedIn in
            if loggedIn, let next { PushRouter.shared.open(url: next) }
        }
    }
}

/// 내 계정 — 안드로이드 AccountScreen: 제목 「내 계정」·설명·문의 내역 종 → 회원 정보 → 출석 → 구독(「구독 관리」) → 내 활동 → 로그아웃·탈퇴 → 「퀴즈로 돌아가기」
struct AccountView: View {
    @ObservedObject var auth: AuthModel
    var focusPrivacy = false
    var onWithdrawn: () -> Void = {}
    /// 공개 스위치 줄을 잠깐 강조하는 중(focusPrivacy 로 열렸을 때 약 2초)
    @State private var highlightPrivacy = false

    var body: some View {
        ScrollViewReader { proxy in
        List {
            Section {
                VStack(alignment: .leading, spacing: 4) {
                    Text("내 계정").font(Bq.display(24, relativeTo: .title)).foregroundStyle(Bq.title)
                        .accessibilityAddTraits(.isHeader)
                    Text("출석·구독·결제·문의를 한곳에서 봐요.").font(.body).foregroundStyle(Bq.muted)
                }
            }
            .listRowBackground(Color.clear)

            AccountSection(auth: auth, go: { PushRouter.shared.open(url: $0) }, onWithdrawn: onWithdrawn, highlightPrivacy: highlightPrivacy)

            // 사용자 차단(App Store 1.2) — 로그인했을 때만(설정 탭에도 같은 칸이 있다)
            BlockedUsersSection()

            // 서버가 더하는 메뉴 줄(AppHome) — 없으면 아무것도 그리지 않는다
            AppHomeMenuSection()

            Section {
                // 안드로이드 AccountScreen 맨 아래 — 「퀴즈로 돌아가기」
                // 어느 탭에서 열렸든 홈(안의 퀴즈)으로 — 탭 구조의 경로 열기(RootView.open)
                Button("퀴즈로 돌아가기") { PushRouter.shared.open(url: "/") }
                    .font(.body).foregroundStyle(Bq.muted).frame(maxWidth: .infinity)
                    .accessibilityIdentifier("account.backToQuiz")
            }
            .listRowBackground(Color.clear)
        }
        .scrollContentBackground(.hidden)
        .background(Bq.page.ignoresSafeArea())
        .navigationTitle("내 계정")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable {
            await auth.refresh()
            await NewYearWordModel.shared.load()
        }
        // 보관함 「2027 나의 말씀」 — 사용자 상태라 들어올 때마다(사람이 바뀌면 그때도) 다시 묻는다
        .task(id: auth.user?.userCode ?? "guest") {
            let nyw = NewYearWordModel.shared
            _ = nyw.userChanged(auth.user?.userCode)
            await nyw.load()
        }
        .task {
            guard focusPrivacy else { return }
            // 목록이 그려지고 공개 설정을 불러올 틈 — 바로 굴리면 아직 없는 줄을 찾는다
            try? await Task.sleep(nanoseconds: 600_000_000)
            withAnimation { proxy.scrollTo(AccountPrivacyFocus.rowId, anchor: .center) }
            withAnimation { highlightPrivacy = true }
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            withAnimation(.easeOut(duration: 0.6)) { highlightPrivacy = false }
        }
        }
    }
}

/// 조원 카드 「내 정보 공개 설정」 → 내 계정의 공개 스위치(안드로이드 Account.kt 와 같은 경로·이름)
enum AccountPrivacyFocus {
    static let path = "/account?focus=privacy"
    static let rowId = "account.privacy.row"
}

/// 로그인 — 안드로이드 LoginScreen: 로고·「로그인」 → 끊김·오류 안내 → (Apple) 카카오·구글 「…로 시작하기」 → 약관 동의 문장
/// → (수단이 다 닫혔으면) 게스트 상자 → 개인정보 세 줄 → (탈퇴 직후) 30일 복구 안내 → 돌아가기 · 「로그인할 수 없나요?」. 결제 심사용 로그인은 제목 길게 누르기(문이 열려 있을 때, 12-15).
/// Apple 로그인 단추는 iOS 전용(서버가 Apple 을 켰을 때만).
struct LoginView: View {
    var deleted = false
    /// 「게스트로 시작하기」·「돌아가기」 — 주지 않으면 첫 화면(/)으로. 시트에서 띄우면 시트를 닫는다
    var leave: (() -> Void)? = nil
    @ObservedObject private var auth = AuthModel.shared
    @Environment(\.colorScheme) private var scheme
    /// 결제 심사용 로그인 문이 열려 있는가(GET /api/auth/review) — 안드로이드 LoginAccess
    @State private var reviewOpen = false
    /// 제목을 길게 눌러 심사용 로그인으로 간다
    @State private var showReview = false

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                Image("BrandMark")
                    .resizable().scaledToFill()
                    .frame(width: 64, height: 64)
                    .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .shadow(color: Bq.rgb(0x5F7D58).opacity(0.25), radius: 6, y: 2)
                    .accessibilityHidden(true)
                // 심사원 입구(2026-12-15 사용자): 화면에 줄을 두지 않고 「로그인」 제목을 길게 누르면 연다 — 서버 문이 닫혀 있으면 아무 일도 없다.
                // 경로는 App Store 심사 메모·Play Console 「앱 액세스」에만 적는다(안드로이드 Login.kt 와 같다).
                Text(LoginCopy.title).font(Bq.display(24, relativeTo: .title)).foregroundStyle(Bq.title)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("login.title")
                    .onLongPressGesture { if reviewOpen { showReview = true } }
                if auth.me?.revoked == true && auth.message == nil { notice(LoginCopy.revoked) }
                if let m = auth.message { notice(m) }
                // 웹 data-block-notice — 고정 문구 아래 기간·사유 두 줄(왼쪽 정렬, 안드로이드 BlockNoticeBox)
                if let block = LoginCopy.blockLines(message: auth.message, notice: auth.me?.blockNotice) { blockBox(block) }
                buttons
                if deleted { deletedPanel }
                Button(LoginCopy.back) { leaveNow() }
                    .font(.body).foregroundStyle(Bq.muted).frame(minHeight: 44)
                    .padding(.top, 16)
                NavigationLink(value: CommonRoute.support) {
                    Text(LoginCopy.support).font(.body).foregroundStyle(Bq.accentStrong).underline().multilineTextAlignment(.center)
                }
                .accessibilityIdentifier("login.support")
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 24).padding(.vertical, 40)
        }
        .background(Bq.page.ignoresSafeArea())
        .navigationTitle(LoginCopy.title)
        .navigationBarTitleDisplayMode(.inline)
        .task { reviewOpen = await ReviewLogin.doorOpen() }
        .navigationDestination(isPresented: $showReview) { ReviewLoginView() }
    }

    private func leaveNow() { if let leave { leave() } else { PushRouter.shared.open(url: "/") } }

    @ViewBuilder private var buttons: some View {
        let loaded = auth.me != nil
        let kakao = auth.providerReady("kakao")
        let google = auth.providerReady("google")
        VStack(spacing: 12) {
            if auth.loaded && auth.me == nil {
                Text(LoginCopy.loadFailed).font(.body).multilineTextAlignment(.center)
                Button(LoginCopy.retry) { Task { await auth.refresh() } }.buttonStyle(SecondaryButtonStyle())
            } else if !loaded {
                Text(LoginCopy.checking).font(.body).multilineTextAlignment(.center)
            }
            if auth.loginAvailable {
                SignInWithAppleButton(.continue, onRequest: auth.prepareApple) { result in
                    Task { await auth.finishApple(result) }
                }
                .signInWithAppleButtonStyle(scheme == .dark ? .white : .black)
                .frame(height: 48)
                .clipShape(Capsule())
                // 서버 nonce 가 오기 전·낡은 뒤에는 잠근다 — 누르면 Face ID 까지 마친 뒤 실패했다(R3 P2-4)
                .disabled(auth.busy != nil || !auth.appleReady)
                .opacity(auth.appleReady ? 1 : 0.5)
                .task { await auth.keepAppleNonceFresh() } // 서버 nonce 를 미리 받고 9분마다 새로 받는다(onRequest 는 동기)
                if !auth.appleReady && auth.busy == nil {
                    Text(LoginCopy.applePreparing).font(.footnote).foregroundStyle(Bq.muted)
                        .accessibilityIdentifier("login.applePreparing")
                }
            }
            providerButton(LoginCopy.providerLabel("카카오", loaded: loaded, ready: kakao), provider: "kakao", ready: kakao,
                           bg: Bq.rgb(0xFEE500), fg: Bq.rgb(0x191919), border: false)
            providerButton(LoginCopy.providerLabel("구글", loaded: loaded, ready: google), provider: "google", ready: google,
                           bg: Bq.card, fg: Bq.title, border: true)
            consent
            if LoginCopy.showGuestPanel(loaded: loaded, kakao: kakao, google: google) {
                VStack(spacing: 8) {
                    Text(LoginCopy.guestSoon).font(.body).multilineTextAlignment(.center)
                    Button(LoginCopy.guestStart) { leaveNow() }.buttonStyle(PrimaryButtonStyle())
                        .accessibilityIdentifier("login.guest")
                    Text(LoginCopy.guestNote).font(.body).foregroundStyle(Bq.muted).multilineTextAlignment(.center)
                }
                .foregroundStyle(Bq.accentStrong)
                .padding(.horizontal, 16).padding(.vertical, 12)
                .background(Bq.softPanel, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .padding(.top, 4)
            }
            Text(LoginCopy.privacyLines).font(.footnote).foregroundStyle(Bq.muted).multilineTextAlignment(.center)
                .padding(.top, 8)
        }
        .foregroundStyle(Bq.body)
        .frame(maxWidth: 320)
    }

    private func providerButton(_ title: String, provider: String, ready: Bool, bg: Color, fg: Color, border: Bool) -> some View {
        Button { auth.start(provider: provider) } label: {
            Text(auth.busy == provider ? "확인하고 있어요…" : title)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(fg)
                .frame(maxWidth: .infinity, minHeight: 48)
                .background(bg, in: Capsule())
                .overlay(Capsule().stroke(border ? Bq.line : .clear, lineWidth: 1))
                .opacity(ready ? 1 : 0.5)
        }
        .buttonStyle(.plain)
        .disabled(!ready || auth.busy != nil)
    }

    /// 약관 동의 문장 — 링크 둘은 각자 누를 수 있는 글자(안드로이드처럼 조각을 흘려 놓는다)
    private var consent: some View {
        FlowLayout(spacing: 0, lineSpacing: 0) {
            ForEach(Array(LoginCopy.consent.enumerated()), id: \.offset) { _, part in
                if let href = part.1, let route = CommonRoute(path: href) {
                    NavigationLink(value: route) {
                        Text(part.0).font(.body).foregroundStyle(Bq.muted).underline()
                    }
                    .frame(minHeight: 44)
                } else {
                    Text(part.0).font(.body).foregroundStyle(Bq.muted).frame(minHeight: 44)
                }
            }
        }
    }

    private var deletedPanel: some View {
        (Text(LoginCopy.deletedHead) + Text(LoginCopy.deletedBold).bold() + Text(LoginCopy.deletedTail))
            .font(.footnote).foregroundColor(Bq.accentStrong).multilineTextAlignment(.center)
            .padding(.horizontal, 16).padding(.vertical, 12)
            .background(Bq.softPanel, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .frame(maxWidth: 320)
            .padding(.top, 16)
            .accessibilityIdentifier("login.deleted")
    }

    private func blockBox(_ block: (period: String, reason: String)) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(block.period).font(.body)
            Text(block.reason).font(.body)
        }
        .foregroundStyle(Bq.amberFg)
        .multilineTextAlignment(.leading)
        .padding(.horizontal, 16).padding(.vertical, 12)
        .frame(maxWidth: 320, alignment: .leading)
        .background(Bq.amberBg, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("login.blockNotice")
    }

    private func notice(_ text: String) -> some View {
        Text(text).font(.body).foregroundStyle(Bq.amberFg).multilineTextAlignment(.center)
            .padding(12).frame(maxWidth: 320)
            .background(Bq.amberFg.opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}
