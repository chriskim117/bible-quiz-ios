import SwiftUI

// 바깥에서 들어온 길(유니버설 링크·카카오톡 「앱에서 열기」·푸시 알림 누름)의 iOS 몫 — 안드로이드 NativeRoutes.kt·NativeRouterActivity.kt.
// RootView.open() 이 탭을 고르고, 정원·설정 탭 안의 하위 화면은 이 우편함으로 넘긴다(모임 탭의 InviteLinks 와 같은 방식).
// 계정 복구(/recover#token=…)·초대 코드(/?ref=…) 규칙도 여기 둔다(AppLinkTests 가 잠근다).

/// 정원·설정 탭 스택에 쌓을 경로를 넘기는 우편함 — 탭이 아직 안 그려졌어도 그려지면 받는다.
@MainActor
final class AppLinkInbox: ObservableObject {
    static let shared = AppLinkInbox()
    /// 정원 탭 스택에 쌓을 경로 — GardenRouter.action 이 화면으로 바꾼다
    @Published var garden: String?
    /// 설정 탭 스택에 쌓을 경로 — CommonRoute(도움말·고객지원·문의 내역·약관). 아니면 설정 첫 화면
    @Published var settings: String?
    /// 「함께」 탭 스택에 쌓을 경로(/together/…) — 판정이 true 인 회원에게만 쓰인다(TogetherRoute)
    @Published var together: String?
}

/// 초대 링크(/?ref=CODE) — 웹 InviteCatcher·안드로이드 HomeViewModel.claimInvite 와 같은 조건(앞뒤 공백을 떼고 3~12자).
enum InviteRef {
    static func code(from path: String) -> String? {
        guard let comps = URLComponents(string: path), comps.path == "/" || comps.path.isEmpty else { return nil }
        let raw = (comps.queryItems ?? []).first { $0.name == "ref" }?.value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return (3...12).contains(raw.count) ? raw : nil
    }

    /// POST /api/invite/claim — 처음 온 방문자면 welcomed=true. 실패는 조용히(화면은 그대로)
    static func claim(_ code: String, api: ApiClient = .shared) async -> Bool {
        await claimReply(code, api: api)?.welcomed == true
    }

    /// claim 응답 전체 — 환영 안내에 초대 선물(reward)을 덧붙일 때
    static func claimReply(_ code: String, api: ApiClient = .shared) async -> InviteClaimReply? {
        guard case .ok(_, let d) = await api.postJSON("/api/invite/claim", ["code": code]) else { return nil }
        return ApiClient.decode(InviteClaimReply.self, d)
    }

    static let welcomeTitle = "친구의 초대로 오셨네요 🐑"
    static let welcomeBody = "로그인하면 그 친구의 초장에 양 한 마리가 자라요."
    /// 홈 상자 글 — 안드로이드 HomeTopSection 의 BqNotice(TalentCopy.withInviteGift("친구의 초대로 오셨네요 🐑\n로그인하면 …", reward)).
    /// 예전 iOS 는 전역 alert 였다(2026-12-19 안드로이드처럼 홈 안 상자로)
    static func homeNotice(reward: Int?) -> String {
        TalentCopy.withInviteGift(welcomeTitle + "\n" + welcomeBody, reward: reward)
    }
}

/// 계정 복구 링크 한 번 — 토큰은 이 값(메모리)에만 있고 저장하지 않는다(안드로이드 RecoveryTokens 와 같은 뜻).
struct RecoveryLaunch: Identifiable, Equatable {
    let id = UUID()
    /// 형식이 맞는 토큰. 없으면 「유효한 복구 링크로 다시 접속해 주세요」만 보인다
    var token: String?
}

/// 계정 복구(https://…/recover#token=…) — 서버 app/recover/page.tsx 는 해시의 token 을 읽어 POST /api/auth/token {token, confirm:true}.
enum RecoveryLink {
    static func valid(_ token: String?) -> Bool {
        guard let token else { return false }
        return token.range(of: #"^[A-Za-z0-9_-]{43}$"#, options: .regularExpression) != nil
    }

    /// 복구 주소면 그 실행 값(토큰이 틀리면 token=nil), 아니면 nil. 앱 호스트·본 사이트 https 와 biblequiznote://open/recover 만 받는다
    static func parse(_ url: URL) -> RecoveryLaunch? {
        let ours: Bool
        if url.scheme == BibleDeepLink.scheme { ours = url.host == "open" }
        else { ours = url.scheme == "https" && InviteLink.hosts.contains(url.host?.lowercased() ?? "") }
        var path = url.path
        while path.count > 1 && path.hasSuffix("/") { path.removeLast() }
        guard ours, path == "/recover" else { return nil }
        return RecoveryLaunch(token: token(fragment: url.fragment))
    }

    /// 해시(token=…&…)에서 토큰 하나 — 두 번 오거나 형식이 다르면 nil
    static func token(fragment: String?) -> String? {
        guard let fragment, !fragment.isEmpty, fragment.count <= 1000 else { return nil }
        var comps = URLComponents()
        comps.percentEncodedQuery = fragment
        let values = (comps.queryItems ?? []).filter { $0.name == "token" }.compactMap(\.value)
        guard values.count == 1, valid(values[0]) else { return nil }
        return values[0]
    }

    enum Outcome: Equatable {
        case recovered
        /// terminal 이면 같은 토큰으로 다시 시도하지 않는다(400·409·410 — 안드로이드 AccountEntryApi.recover)
        case failed(String, terminal: Bool)
    }

    static func outcome(_ r: ApiResult) -> Outcome {
        switch r {
        case .ok(_, let d):
            if (try? JSONSerialization.jsonObject(with: d) as? [String: Any])?["ok"] as? Bool == true { return .recovered }
            return .failed("복구할 수 없습니다. 고객지원에 문의해 주세요.", terminal: false)
        case .http(let status, let e):
            let text = e?.error.flatMap { $0.isEmpty ? nil : $0 } ?? "복구할 수 없습니다. 고객지원에 문의해 주세요."
            return .failed(text, terminal: [400, 409, 410].contains(status))
        case .network:
            return .failed("연결을 확인한 뒤 다시 시도해 주세요.", terminal: false)
        }
    }
}

/// 내 계정 복구 — 웹 app/recover/page.tsx·안드로이드 RecoveryEntryScreen 과 같은 문장.
struct AccountRecoverView: View {
    /// 복구됐다 — 설정 탭(계정 칸)으로
    var done: () -> Void
    /// 「고객지원」 — 설정 탭의 고객지원 화면으로
    var openSupport: () -> Void
    var close: () -> Void
    @State private var token: String?
    @State private var busy = false
    @State private var message: String?

    init(token: String?, done: @escaping () -> Void, openSupport: @escaping () -> Void, close: @escaping () -> Void) {
        _token = State(initialValue: RecoveryLink.valid(token) ? token : nil)
        self.done = done
        self.openSupport = openSupport
        self.close = close
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("본인 확인 후 발급받은 링크로 계정에 로그인합니다. 기존 기기의 로그인은 종료됩니다.").foregroundStyle(Bq.body)
                    Text("링크는 발급 후 15분 동안 한 번만 사용할 수 있습니다. 다른 사람에게 전달하지 마세요.").foregroundStyle(Bq.body)
                    if token == nil { Text("유효한 복구 링크로 다시 접속해 주세요.").foregroundStyle(Bq.muted) }
                    if let message {
                        Text(message).foregroundStyle(Bq.bad).accessibilityAddTraits(.updatesFrequently)
                    }
                    if token != nil {
                        Button(busy ? "확인 중…" : "확인하고 내 계정 복구") { Task { await confirm() } }
                            .buttonStyle(PrimaryButtonStyle())
                            .disabled(busy)
                            .accessibilityIdentifier("recover.confirm")
                    }
                    Button("고객지원") { openSupport() }.buttonStyle(SecondaryButtonStyle())
                }
                .padding(16)
            }
            .background(Bq.page.ignoresSafeArea())
            .navigationTitle("내 계정 복구")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("닫기") { token = nil; close() } } }
        }
        .bqAppearance()
    }

    private func confirm() async {
        guard let current = token, !busy else { return }
        busy = true
        message = nil
        let r = await ApiClient.shared.postJSON("/api/auth/token", ["token": current, "confirm": true])
        switch RecoveryLink.outcome(r) {
        case .recovered:
            token = nil
            await AuthModel.shared.refresh()
            busy = false
            done()
        case .failed(let text, let terminal):
            if terminal { token = nil }
            message = text
            busy = false
        }
    }
}
