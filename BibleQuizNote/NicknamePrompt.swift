import SwiftUI
import UIKit

// 닉네임 확정 창(2026-12-01 사용자 결정) — 서버 lib/auth/nickname-lock.ts 의 규칙·문장을 옮긴다.
// ① 로그인한 회원이 아직 정하지 않았으면(nicknameLocked=false) 그 기기·그 계정에 처음 한 번 띄운다(HomeView — 환영 안내 뒤, 홈 팝업 앞).
// ② 이름이 남는 글(POST /api/notes·/api/group/comments·/api/group/qt/answer)이 409 NICKNAME_REQUIRED 를 받으면 같은 창을 띄우고,
//    정하면 쓰던 글을 그대로 다시 보낸다(NicknameGate.send). 「나중에」면 글은 입력칸에 두고 서버 안내 문장만 보인다.
// ③ 결제는 막지 않는다 — 이 창은 결제 흐름 어디에도 끼지 않는다.

/// 서버 lib/auth/nickname-lock.ts 의 문장 — 글자 그대로(시험이 대조한다)
enum NicknamePromptCopy {
    static let title = "닉네임을 정해 주세요"
    static let keep = "이 이름 그대로 쓰기"
    static let set = "이 이름으로 정하기"
    static let later = "나중에"
    /// 확인 창 — 안드로이드 NicknameLockText.confirmSet·confirmKeep 의 제목 줄과 둘째 줄, 단추 이름
    static func confirmSetTitle(_ name: String) -> String { "닉네임을 '\(name)' 로 정할까요?" }
    static func confirmKeepTitle(_ name: String) -> String { "닉네임을 '\(name)' 그대로 쓸까요?" }
    static let confirmNote = "한 번 정하면 다시는 바꿀 수 없어요."
    static let confirmSetButton = "이 닉네임으로 정하기"
    static let retry = "다시 고를게요"
    /// 새 이름 입력칸의 읽기 이름(안드로이드 contentDescription)
    static let fieldLabel = "새 닉네임"
    static let requiredCode = "NICKNAME_REQUIRED"
    static let requiredMessage = "글을 남기기 전에 닉네임을 먼저 정해 주세요. 한 번 정하면 바꿀 수 없어요."

    /// nicknamePromptBody(current, autoLockAt) — 기한은 한국 날짜 「12월 8일」
    static func body(current: String, autoLockAt: Date?) -> String {
        let base = "지금 이름은 「\(current)」예요. 나눔과 모임 글에 이 이름이 남고, 한 번 정하면 바꿀 수 없어요."
        guard let autoLockAt else { return base }
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Asia/Seoul")!
        let c = cal.dateComponents([.month, .day], from: autoLockAt)
        return "\(base) \(c.month ?? 0)월 \(c.day ?? 0)일까지 정하지 않으면 지금 이름으로 정해져요."
    }

    /// /api/auth/me 의 nicknameAutoLockAt(Date.toISOString — 밀리초 붙은 UTC). 못 읽으면 nil(기한 문장을 뺀다)
    static func parseDate(_ iso: String?) -> Date? {
        guard let iso, !iso.isEmpty else { return nil }
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = f.date(from: iso) { return d }
        f.formatOptions = [.withInternetDateTime]
        return f.date(from: iso)
    }
}

/// 처음 한 번 규칙과 요청 모양 — 순수 함수(단위 시험)
enum NicknamePromptRules {
    static func seenKey(_ userCode: String) -> String { "nicknamePrompt.seen.\(userCode)" }

    /// 앱스토어 스크린숏(-onboarded YES)·CI 화면 캡처(-startTab)·시험 실행에서는 띄우지 않는다
    static func suppressed(arguments: [String] = ProcessInfo.processInfo.arguments,
                           environment: [String: String] = ProcessInfo.processInfo.environment) -> Bool {
        arguments.contains("-onboarded") || arguments.contains("-startTab") || environment["XCTestConfigurationFilePath"] != nil
    }

    /// ① 처음 한 번 — 로그인했고(회원코드가 있고) 아직 안 정했고 이 기기에서 이 계정에 아직 안 띄웠을 때만. 손님은 user 가 없다
    static func shouldOffer(_ user: MeResponse.User?, seen: (String) -> Bool, suppressed: Bool) -> Bool {
        guard !suppressed, let user, user.nicknameLocked == false, let code = user.userCode, !code.isEmpty else { return false }
        return !seen(code)
    }

    static func keepBody() -> [String: Any] { ["keep": true] }

    /// 확인 창 제목·단추 — 그대로 쓰기와 새 이름 정하기를 가른다(안드로이드 confirmKeep·confirmSet)
    static func confirmTitle(_ ask: NicknamePromptSheet.Ask?) -> String {
        switch ask {
        case .keep(let n)?: return NicknamePromptCopy.confirmKeepTitle(n)
        case .set(let n)?: return NicknamePromptCopy.confirmSetTitle(n)
        case nil: return ""
        }
    }
    static func confirmButton(_ ask: NicknamePromptSheet.Ask?) -> String {
        if case .keep? = ask { return NicknamePromptCopy.keep }
        return NicknamePromptCopy.confirmSetButton
    }
    static func setBody(_ raw: String) -> [String: Any] { ["nickname": Nickname.normalize(raw)] }

    /// 확정 응답 — 잠겼고(keep 은 지금 이름, set 은 보낸 이름과 같을 때) 성공
    static func confirmed(_ data: Data, sent: String?) -> Bool {
        guard let r = ApiClient.decode(NicknameReply.self, data), r.nicknameLocked else { return false }
        return sent == nil || r.nickname == sent
    }
}

/// ② 409 NICKNAME_REQUIRED — 창을 띄우고, 정했으면 같은 요청을 한 번 더 보낸다
@MainActor
enum NicknameGate {
    static func isRequired(status: Int?, code: String?) -> Bool { status == 409 && code == NicknamePromptCopy.requiredCode }
    static func isRequired(_ r: ApiResult) -> Bool {
        if case .http(let status, let err) = r { return isRequired(status: status, code: err?.code) }
        return false
    }
    static func isRequired(_ r: GardenRaw?) -> Bool { isRequired(status: r?.status, code: r?.error?.code) }

    /// 보낸 결과가 409 NICKNAME_REQUIRED 면 확정 창 → 정했으면 같은 몸통으로 다시 보낸 결과, 「나중에」면 처음 결과(서버 안내 문장)
    static func send<R>(prompt: NicknamePromptModel? = nil, _ required: (R) -> Bool, _ op: () async -> R) async -> R {
        let first = await op()
        guard required(first) else { return first }
        let model = prompt ?? NicknamePromptModel.shared
        guard await model.ask(.required) else { return first }
        return await op()
    }

    static func send(prompt: NicknamePromptModel? = nil, _ op: () async -> ApiResult) async -> ApiResult {
        await send(prompt: prompt, { (r: ApiResult) in isRequired(r) }, op)
    }
}

@MainActor
final class NicknamePromptModel: ObservableObject {
    static let shared = NicknamePromptModel()

    enum Reason: Equatable { case first, required }

    @Published private(set) var reason: Reason?
    @Published private(set) var busy = false
    @Published var error: String?
    var isPresented: Bool { reason != nil }

    private var continuation: CheckedContinuation<Bool, Never>?
    private let post: (String, [String: Any]) async -> ApiResult
    private let currentUser: @MainActor () -> MeResponse.User?
    private let refresh: @MainActor () async -> Void
    private let defaults: UserDefaults
    /// 화면을 올리고 내리는 쪽 — 시험은 바꿔 끼운다
    var present: @MainActor (NicknamePromptModel) -> Void = { NicknamePromptPresenter.present($0) }
    var dismiss: @MainActor () -> Void = { NicknamePromptPresenter.dismiss() }

    init(post: @escaping (String, [String: Any]) async -> ApiResult = { await ApiClient.shared.postJSON($0, $1) },
         user: @escaping @MainActor () -> MeResponse.User? = { AuthModel.shared.user },
         refresh: @escaping @MainActor () async -> Void = { await AuthModel.shared.refresh() },
         defaults: UserDefaults = .standard) {
        self.post = post
        self.currentUser = user
        self.refresh = refresh
        self.defaults = defaults
    }

    var user: MeResponse.User? { currentUser() }

    func seen(_ userCode: String) -> Bool { defaults.bool(forKey: NicknamePromptRules.seenKey(userCode)) }

    /// ① 홈이 부른다 — 처음 한 번만
    func offerFirstIfNeeded(suppressed: Bool = NicknamePromptRules.suppressed()) {
        guard !isPresented, NicknamePromptRules.shouldOffer(user, seen: seen, suppressed: suppressed) else { return }
        Task { _ = await ask(.first) }
    }

    /// 창을 띄우고 결과를 기다린다 — 정했으면 true. 이미 떠 있으면 false(겹치지 않는다)
    func ask(_ why: Reason) async -> Bool {
        guard !isPresented else { return false }
        // 409 는 「아직 안 정했다」는 서버의 말 — 계정 정보(지금 이름·기한)를 새로 읽어 본문을 맞춘다
        if why == .required { await refresh() }
        guard let u = user, u.nicknameLocked != true else { return why == .required && user?.nicknameLocked == true }
        if let code = u.userCode, !code.isEmpty { defaults.set(true, forKey: NicknamePromptRules.seenKey(code)) }
        reason = why; error = nil; busy = false
        return await withCheckedContinuation { (c: CheckedContinuation<Bool, Never>) in
            continuation = c
            present(self)
        }
    }

    func keep() async { await submit(NicknamePromptRules.keepBody(), sent: nil) }

    func set(_ raw: String) async {
        guard Nickname.validate(raw) == nil else { return }
        await submit(NicknamePromptRules.setBody(raw), sent: Nickname.normalize(raw))
    }

    func later() { finish(false) }

    private func submit(_ body: [String: Any], sent: String?) async {
        guard isPresented, !busy else { return }
        busy = true; error = nil
        let r = await post("/api/auth/nickname", body)
        busy = false
        if case .ok(_, let data) = r, NicknamePromptRules.confirmed(data, sent: sent) {
            await refresh()
            finish(true)
            return
        }
        if case .http(409, let err) = r, err?.code == "LOCKED" {
            // 이미 정해졌다(다른 기기·7일 자동 확정) — 글은 다시 보내면 된다
            await refresh()
            finish(true)
            return
        }
        error = CommonApi.message(r, "닉네임을 정하지 못했어요. 잠시 후 다시 시도해 주세요.")
    }

    private func finish(_ locked: Bool) {
        guard isPresented else { return }
        reason = nil; busy = false
        dismiss()
        let c = continuation
        continuation = nil
        c?.resume(returning: locked)
    }

    /// 사용자가 시트를 끌어 내렸다 — 「나중에」와 같다
    func dismissedByUser() {
        guard isPresented else { return }
        reason = nil; busy = false
        let c = continuation
        continuation = nil
        c?.resume(returning: false)
    }
}

/// 맨 위 화면 위에 시트로 — 어느 탭·어느 시트 안에서 409 를 받아도 같은 창이 뜬다
@MainActor
enum NicknamePromptPresenter {
    private static weak var host: UIViewController?
    private static weak var model: NicknamePromptModel?
    private static let delegate = Delegate()

    final class Delegate: NSObject, UIAdaptivePresentationControllerDelegate {
        func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
            Task { @MainActor in NicknamePromptPresenter.model?.dismissedByUser() }
        }
    }

    static func present(_ model: NicknamePromptModel) {
        let window = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first
        guard var top = window?.rootViewController else { model.later(); return }
        while let next = top.presentedViewController, !next.isBeingDismissed { top = next }
        let vc = UIHostingController(rootView: NicknamePromptSheet(model: model).bqAppearance())
        vc.modalPresentationStyle = .pageSheet
        if let sheet = vc.sheetPresentationController {
            sheet.detents = [.medium(), .large()]
            sheet.prefersGrabberVisible = true
        }
        vc.presentationController?.delegate = delegate
        host = vc
        self.model = model
        top.present(vc, animated: true)
    }

    static func dismiss() {
        host?.dismiss(animated: true)
        host = nil
    }
}

struct NicknamePromptSheet: View {
    @ObservedObject var model: NicknamePromptModel
    @State private var name = ""
    @State private var ask: Ask?

    enum Ask: Identifiable, Equatable {
        case keep(String), set(String)
        var id: String { switch self { case .keep(let n): return "keep:\(n)"; case .set(let n): return "set:\(n)" } }
        var name: String { switch self { case .keep(let n), .set(let n): return n } }
    }

    var body: some View {
        let current = model.user?.nickname ?? ""
        let invalid = name.isEmpty ? nil : Nickname.validate(name)
        let ready = !model.busy && !name.isEmpty && invalid == nil
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text(NicknamePromptCopy.title).font(.title3.weight(.bold)).foregroundStyle(Bq.title)
                    .accessibilityAddTraits(.isHeader)
                // 409 로 열렸으면 왜 떴는지 먼저(안드로이드 NicknamePrompt.Reason.REQUIRED)
                if model.reason == .required {
                    Text(NicknamePromptCopy.requiredMessage).font(.callout.weight(.bold)).foregroundStyle(Bq.body)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("nicknamePrompt.required")
                }
                Text(NicknamePromptCopy.body(current: current, autoLockAt: NicknamePromptCopy.parseDate(model.user?.nicknameAutoLockAt)))
                    .font(.callout).foregroundStyle(Bq.body)
                    .fixedSize(horizontal: false, vertical: true)
                if !current.isEmpty {
                    Button(NicknamePromptCopy.keep) { ask = .keep(current) }
                        .buttonStyle(PrimaryButtonStyle())
                        .disabled(model.busy)
                        .accessibilityIdentifier("nicknamePrompt.keep")
                }
                VStack(alignment: .leading, spacing: 8) {
                    TextField("예: 새벽이슬", text: $name)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .padding(.horizontal, 12).frame(minHeight: 44)
                        .background(Bq.card, in: RoundedRectangle(cornerRadius: 12))
                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Bq.line, lineWidth: 1))
                        .disabled(model.busy)
                        .onChange(of: name) { v in if v.count > 36 { name = String(v.prefix(36)) } }
                        .accessibilityLabel(NicknamePromptCopy.fieldLabel)
                        .accessibilityIdentifier("nicknamePrompt.field")
                    Text("2~12글자, 한글·영문·숫자와 띄어쓰기만 쓸 수 있어요. 이름·전화번호 같은 개인정보는 넣지 말아주세요.")
                        .font(.footnote).foregroundStyle(Bq.muted)
                    if let invalid { Text(invalid).font(.footnote).foregroundStyle(Bq.amberFg) }
                    Button(model.busy ? "정하는 중…" : NicknamePromptCopy.set) { ask = .set(Nickname.normalize(name)) }
                        .buttonStyle(SecondaryButtonStyle())
                        .disabled(!ready)
                        .accessibilityIdentifier("nicknamePrompt.set")
                }
                if let e = model.error {
                    Text(e).font(.footnote).foregroundStyle(Bq.bad).accessibilityIdentifier("nicknamePrompt.error")
                }
                Button(NicknamePromptCopy.later) { model.later() }
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .foregroundStyle(Bq.muted)
                    .disabled(model.busy)
                    .accessibilityIdentifier("nicknamePrompt.later")
            }
            .padding(20)
        }
        .background(Bq.page.ignoresSafeArea())
        // 계정 칸과 같은 확인 창 — 되돌릴 수 없는 결정이다
        .confirmationDialog(NicknamePromptRules.confirmTitle(ask), isPresented: Binding(get: { ask != nil }, set: { if !$0 { ask = nil } }),
                            titleVisibility: .visible) {
            // 안드로이드 NicknameLock — 그대로 쓰기의 확정 단추는 「이 이름 그대로 쓰기」, 새 이름은 「이 닉네임으로 정하기」
            Button(NicknamePromptRules.confirmButton(ask)) {
                if let a = ask {
                    Task {
                        switch a {
                        case .keep: await model.keep()
                        case .set(let n): await model.set(n)
                        }
                    }
                }
                ask = nil
            }
            Button(NicknamePromptCopy.retry, role: .cancel) { ask = nil }
        } message: {
            Text(NicknamePromptCopy.confirmNote)
        }
    }
}
