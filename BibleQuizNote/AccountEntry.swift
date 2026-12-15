import SwiftUI

// 결제 심사용 로그인(/review-login)과 오프라인 착륙(/offline) — 안드로이드 NativeAccountEntry.kt(AccountEntryApi·ReviewEntryViewModel)·
// NativeAccountEntryScreen.kt(ReviewEntryScreen·NativeOfflineScreen)·LoginAccess.kt(문이 열렸을 때만 로그인 칸에 링크)를 옮겼다.
// 서버: app/api/auth/review/route.ts — GET 은 열렸으면 {open:true}, 닫혔으면 404(경로가 없는 것과 같다). POST {id,password} → {path}.
// 로그인 뒤 세션 쿠키는 ApiClient 가 쓰는 HTTPCookieStorage.shared 에 구워지고 SessionCookieVault 가 Keychain 으로 옮긴다 —
// 카카오·구글·Apple 로그인 교환(AuthModel.exchange)과 같은 길이다. 아이디·비밀번호는 저장하지 않는다.

enum ReviewLoginCopy {
    static let link = "결제 심사용 로그인"
    static let title = "결제 심사용 로그인"
    static let intro = "결제대행사 사이트 심사를 위한 로그인이에요. 일반 이용자는 첫 화면에서 카카오·구글 로그인 또는 게스트로 시작해 주세요."
    static let checking = "확인하고 있어요…"
    static let closed = "이 로그인은 지금 열려 있지 않아요. 심사 기간에만 열어 둡니다."
    static let unknown = "지금 확인할 수 없어요. 잠시 뒤에 새로 고쳐 주세요."
    static let recheck = "다시 확인"
    static let idLabel = "아이디"
    static let passwordLabel = "비밀번호"
    static let submit = "로그인"
    static let busy = "로그인하는 중…"
    static let home = "첫 화면으로"
    static let tooMany = "시도가 너무 많아요. 잠시 뒤에 다시 해 주세요."
    static let notOpen = "이 로그인은 지금 열려 있지 않아요."
    static let network = "연결에 실패했어요. 잠시 뒤에 다시 해 주세요."
    static let rejected = "아이디 또는 비밀번호를 확인해 주세요."
}

enum ReviewDoor: Equatable { case checking, open, closed, unknown }

enum ReviewLoginResult: Equatable {
    case open(path: String)
    /// terminal = 문이 닫혔다(404) — 폼을 거두고 닫힘 안내로
    case error(String, terminal: Bool)
}

enum ReviewLogin {
    static let path = "/api/auth/review"

    /// GET 답 → 문 상태(안드로이드 AccountEntryApi.reviewDoor). 200 이면 열림, 404 면 닫힘, 그 밖은 모른다
    static func door(_ r: ApiResult) -> ReviewDoor {
        switch r {
        case .ok: return .open
        case .http(let status, _): return status == 404 ? .closed : .unknown
        case .network: return .unknown
        }
    }

    /// 로그인 칸에 링크를 보일까 — 본문이 {open:true} 일 때만(안드로이드 LoginAccess: open 필드를 읽는다)
    static func linkVisible(_ r: ApiResult) -> Bool {
        guard case .ok(_, let data) = r,
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return false }
        return obj["open"] as? Bool == true
    }

    /// POST 답 → 결과(안드로이드 AccountEntryApi.review 와 같은 문장·갈래). path 는 앱 안 경로(`/x`, `//` 아님)만 받는다
    static func outcome(_ r: ApiResult) -> ReviewLoginResult {
        if case .ok(_, let data) = r,
           let p = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["path"] as? String,
           CommonRoute.isInternal(p) {
            return .open(path: p)
        }
        switch r {
        case .http(429, _): return .error(ReviewLoginCopy.tooMany, terminal: false)
        case .http(404, _): return .error(ReviewLoginCopy.notOpen, terminal: true)
        case .network: return .error(ReviewLoginCopy.network, terminal: false)
        case .http(_, let e): return .error(e?.error?.isEmpty == false ? e!.error! : ReviewLoginCopy.rejected, terminal: false)
        case .ok: return .error(ReviewLoginCopy.rejected, terminal: false)
        }
    }

    /// 아이디는 앞뒤 공백을 떼고(안드로이드 id.trim()), 서버 한도(아이디 64·비밀번호 200)를 넘지 않게
    static func body(id: String, password: String) -> [String: Any] {
        ["id": String(id.trimmingCharacters(in: .whitespacesAndNewlines).prefix(64)), "password": String(password.prefix(200))]
    }

    static func canSubmit(door: ReviewDoor, busy: Bool, id: String, password: String) -> Bool {
        door == .open && !busy && !id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !password.isEmpty
    }

    static func doorOpen(api: ApiClient = .shared) async -> Bool {
        linkVisible(await api.get(path))
    }
}

@MainActor
final class ReviewLoginModel: ObservableObject {
    @Published private(set) var door: ReviewDoor = .checking
    @Published private(set) var busy = false
    @Published private(set) var error: String?
    private let api: ApiClient

    init(api: ApiClient = .shared) { self.api = api }

    func checkDoor() async {
        guard !busy else { return }
        busy = true; error = nil; door = .checking
        door = ReviewLogin.door(await api.get(ReviewLogin.path))
        busy = false
    }

    /// 성공이면 돌아갈 경로. 로그인 상태(AuthModel)와 안내 문장은 다른 로그인처럼 갱신한다
    func submit(id: String, password: String, auth: AuthModel) async -> String? {
        guard ReviewLogin.canSubmit(door: door, busy: busy, id: id, password: password) else { return nil }
        busy = true; error = nil
        defer { busy = false }
        switch ReviewLogin.outcome(await api.postJSON(ReviewLogin.path, ReviewLogin.body(id: id, password: password))) {
        case .open(let path):
            auth.message = LoginOutcome.message(for: path).text
            await auth.refresh()
            return path
        case .error(let m, let terminal):
            error = m
            if terminal { door = .closed }
            return nil
        }
    }
}

/// /review-login — 안드로이드 ReviewEntryScreen. 아이디·비밀번호는 화면 상태로만 둔다(저장·복원하지 않는다)
struct ReviewLoginView: View {
    @StateObject private var model = ReviewLoginModel()
    @ObservedObject var auth: AuthModel = .shared
    @Environment(\.bqGo) private var bqGo
    @State private var id = ""
    @State private var password = ""

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text(ReviewLoginCopy.title).font(.title3.bold()).foregroundStyle(Bq.body).accessibilityAddTraits(.isHeader)
                Text(ReviewLoginCopy.intro).foregroundStyle(Bq.body)
                switch model.door {
                case .checking:
                    Text(ReviewLoginCopy.checking).foregroundStyle(Bq.body).accessibilityAddTraits(.updatesFrequently)
                case .closed:
                    Text(ReviewLoginCopy.closed).foregroundStyle(Bq.body).accessibilityIdentifier("review.closed")
                case .unknown:
                    Text(ReviewLoginCopy.unknown).foregroundStyle(Bq.body)
                    Button(ReviewLoginCopy.recheck) { Task { await model.checkDoor() } }
                        .buttonStyle(SecondaryButtonStyle()).disabled(model.busy)
                case .open:
                    field(ReviewLoginCopy.idLabel) {
                        TextField(ReviewLoginCopy.idLabel, text: $id)
                            .textInputAutocapitalization(.never).autocorrectionDisabled().textContentType(.username)
                            .onChange(of: id) { v in if v.count > 64 { id = String(v.prefix(64)) } }
                    }
                    field(ReviewLoginCopy.passwordLabel) {
                        SecureField(ReviewLoginCopy.passwordLabel, text: $password).textContentType(.password)
                            .onChange(of: password) { v in if v.count > 200 { password = String(v.prefix(200)) } }
                    }
                    Button(model.busy ? ReviewLoginCopy.busy : ReviewLoginCopy.submit) {
                        let (i, p) = (id, password)
                        password = ""
                        Task {
                            if await model.submit(id: i, password: p, auth: auth) != nil { bqGo("/settings") }
                        }
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(!ReviewLogin.canSubmit(door: model.door, busy: model.busy, id: id, password: password))
                    .accessibilityIdentifier("review.submit")
                }
                if let e = model.error { Text(e).foregroundStyle(Bq.body).accessibilityAddTraits(.updatesFrequently) }
                Button { bqGo("/") } label: {
                    HStack(spacing: 12) {
                        Text(ReviewLoginCopy.home).foregroundStyle(Bq.accent)
                        Spacer(minLength: 0)
                        GoPill()
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(GoRowButtonStyle())
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 48)
        }
        .background(Bq.page.ignoresSafeArea())
        .navigationTitle(ReviewLoginCopy.title)
        .navigationBarTitleDisplayMode(.inline)
        .task { await model.checkDoor() }
    }

    private func field<Content: View>(_ label: String, @ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label).font(.subheadline).foregroundStyle(Bq.muted)
            content()
                .padding(.horizontal, 12).frame(minHeight: 48)
                .background(Bq.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Bq.line, lineWidth: 1))
                .disabled(model.busy)
        }
    }
}

enum OfflineCopy {
    static let title = "지금은 오프라인이에요"
    static let body = "퀴즈를 내고 채점하려면 인터넷 연결이 필요해요.\n연결된 뒤 다시 열어 주세요."
    static let retry = "다시 시도"
    static let readable = "연결 없이도 읽을 수 있어요"
    static let help = "앱 사용 정보"
    static let policies = "약관·정책 안내"
    static let helpPath = "/offline/help.html"
    static let policiesPath = "/offline/policies.html"
}

/// /offline — 안드로이드 NativeOfflineScreen(웹 app/offline). 「다시 시도」는 첫 화면으로, 아래 두 링크는 앱에 든 문서(native-legal.json)라 연결 없이 열린다
struct OfflineLandingView: View {
    @Environment(\.bqGo) private var bqGo

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                Image(systemName: "wifi.slash").font(.system(size: 44)).foregroundStyle(Bq.accent).accessibilityHidden(true)
                Text(OfflineCopy.title).font(Bq.display(24, relativeTo: .title2)).foregroundStyle(Bq.title)
                    .multilineTextAlignment(.center).accessibilityAddTraits(.isHeader)
                Text(OfflineCopy.body).foregroundStyle(Bq.muted).multilineTextAlignment(.center)
                Button(OfflineCopy.retry) { bqGo("/") }.buttonStyle(PrimaryButtonStyle()).frame(maxWidth: 240)
                    .accessibilityIdentifier("offline.retry")
                Text(OfflineCopy.readable).font(.footnote).foregroundStyle(Bq.muted)
                HStack(spacing: 20) {
                    NavigationLink(OfflineCopy.help, value: CommonRoute.legal(document: "offline-help", anchor: nil))
                    NavigationLink(OfflineCopy.policies, value: CommonRoute.legal(document: "offline-policies", anchor: nil))
                }
                .font(.body).foregroundStyle(Bq.accent)
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 24)
            .padding(.vertical, 48)
        }
        .background(Bq.page.ignoresSafeArea())
        .navigationTitle(OfflineCopy.title)
        .navigationBarTitleDisplayMode(.inline)
    }
}
