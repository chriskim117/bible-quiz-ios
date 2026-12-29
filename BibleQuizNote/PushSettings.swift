import SwiftUI
import UIKit
import UserNotifications

// 알림 설정 — 안드로이드 nativeui/PushSettings.kt(PushController·PushRefresh)와 SettingsScreen.kt 의 PushToggleNative 를 옮겼다.
// 서버: GET/POST /api/push/native(머리글 x-bq-push-endpoint 로 이 기기 기준 판정), 해제는 DELETE /api/push {endpoint:"apns:<hex>"}.

/// GET /api/push/native 응답. 모르는 필드는 무시한다.
struct PushServerState: Decodable, Equatable {
    var enabled: Bool = false
    var subscribed: Bool = false
    var state: String = "unconfigured"

    enum CodingKeys: String, CodingKey { case enabled, subscribed, state }
    init(enabled: Bool = false, subscribed: Bool = false, state: String = "unconfigured") {
        self.enabled = enabled; self.subscribed = subscribed; self.state = state
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? false
        subscribed = try c.decodeIfPresent(Bool.self, forKey: .subscribed) ?? false
        state = try c.decodeIfPresent(String.self, forKey: .state) ?? "unconfigured"
    }
}

/// DELETE /api/push 응답 — removed 가 없는 옛 서버는 지운 것으로 본다.
struct PushRemoved: Decodable { var ok: Bool?; var removed: Int? }

/// 휴대폰 쪽 알림 권한. iOS 는 채널이 없고, 아직 묻지 않음(notDetermined)이 따로 있다.
enum PushPermission: Equatable {
    case notAsked, allowed, denied
    init(_ status: UNAuthorizationStatus) {
        switch status {
        case .authorized, .provisional, .ephemeral: self = .allowed
        case .notDetermined: self = .notAsked
        default: self = .denied
        }
    }
}

struct PushUi: Equatable {
    var server: PushServerState?
    var busy = false
    var notice: String?
    var failed = false
    var loading = false
    var permission: PushPermission = .notAsked
}

/// 화면 문장 — 안드로이드 PushController.companion 과 같은 말(순수 함수라 시험에서 부른다).
enum PushCopy {
    static let permission = "휴대폰 알림 설정에서 알림을 허용한 뒤 다시 눌러주세요."
    static let failure = "알림 설정에 실패했어요. 잠시 후 다시 시도해주세요."
    static let offHere = "이 기기의 알림을 껐어요. 같은 계정의 다른 기기 알림은 그대로예요."
    static let noneHere = "이 기기에 등록된 알림이 없어요. 다른 기기의 알림은 그 기기에서 꺼 주세요."
    static let registered = "이 기기의 알림을 등록했어요."
    static let intro = "물 줄 말씀이 생기면 알려드려요. 오늘의 퀴즈도 이 알림으로 전해져요. 받을 시간은 계정에 저장돼요. 알림 권한은 휴대폰마다 따로 허용해야 해요."

    static func message(_ ui: PushUi) -> String {
        if ui.loading { return "알림을 받을 수 있는지 확인하는 중이에요." }
        if ui.failed { return "알림 상태를 불러오지 못했어요. 연결을 확인하고 다시 시도해 주세요." }
        guard let server = ui.server else { return "알림을 받을 수 있는지 확인하는 중이에요." }
        if !server.enabled { return bqCopy("알림 기능이 아직 서버에 준비되지 않았어요. 준비되면 이 자리에서 켤 수 있어요.") }
        if ui.permission == .denied { return "휴대폰에서 알림이 차단되어 이 기기로 받을 수 없어요." }
        if server.subscribed { return "알림이 켜져 있어요. 물 줄 때가 되면 이 기기로 알려드려요." }
        return "알림을 켜면 물 줄 때가 되었을 때 알려드려요."
    }

    static func deviceLine(_ p: PushPermission) -> String {
        switch p {
        case .allowed: return "휴대폰에서 알림을 허용하고 있어요."
        case .denied: return "휴대폰에서 앱 알림을 차단하고 있어요."
        case .notAsked: return "단추를 누르면 휴대폰이 알림 허용을 물어봐요."
        }
    }
}

/// 이 기기의 켜짐 설정·마지막 토큰(안드로이드 PushSupport.enabled·prefs "last_token").
enum PushPrefs {
    private static let enabledKey = "push.enabled"
    private static let tokenKey = "push.lastToken"
    private static let autoAskedKey = "push.autoAsked"
    static var enabled: Bool {
        get { UserDefaults.standard.bool(forKey: enabledKey) }
        // 사용자가 직접 켜거나 끈 기기는 첫 실행 자동 켜기(PushFirstRun) 대상이 아니다 — 끈 사람을 다시 묻지 않는다
        set { UserDefaults.standard.set(newValue, forKey: enabledKey); autoAsked = true }
    }
    /// 첫 실행 자동 켜기(2026-12-08)를 이미 시도했거나 직접 켜고 끈 적이 있다(안드로이드 PushSupport.autoAsked)
    static var autoAsked: Bool {
        get { UserDefaults.standard.bool(forKey: autoAskedKey) }
        set { UserDefaults.standard.set(newValue, forKey: autoAskedKey) }
    }
    static var lastToken: String? {
        get { UserDefaults.standard.string(forKey: tokenKey) }
        set { UserDefaults.standard.set(newValue, forKey: tokenKey) }
    }
    static var knownEndpoint: String? { lastToken.map(PushToken.endpoint) }
}

/// 머리글이 필요한 GET·DELETE 는 ApiClient 에 없어서 같은 쿠키 저장소·같은 머리글로 여기서 보낸다.
enum PushApi {
    static let endpointHeader = "x-bq-push-endpoint"

    private static let session: URLSession = {
        let config = URLSessionConfiguration.default
        config.httpCookieStorage = HTTPCookieStorage.shared
        config.httpShouldSetCookies = true
        config.httpCookieAcceptPolicy = .always
        config.timeoutIntervalForRequest = 20
        // 사용자별 응답만 오가는 통로 — 늘 새로 받고(정책) 디스크에도 남기지 않는다(urlCache=nil, 2026-12-01 Api.swift 와 같은 규칙)
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.urlCache = nil
        return URLSession(configuration: config)
    }()

    static func state(endpoint: String?) async -> PushServerState? {
        var req = ApiClient.shared.request("/api/push/native", method: "GET")
        if let endpoint { req.setValue(endpoint, forHTTPHeaderField: endpointHeader) }
        guard case .ok(_, let data) = await send(req) else { return nil }
        return ApiClient.decode(PushServerState.self, data)
    }

    static func register(hex: String) async -> Bool {
        if case .ok = await ApiClient.shared.postJSON("/api/push/native", ["token": hex, "platform": "ios"]) { return true }
        return false
    }

    /// 이 기기 주소 하나만 지운다. 주소를 모르면 null 을 보낸다(서버가 아무것도 안 지운다 — 빈 본문은 세션 전체라 쓰지 않는다).
    static func unregister(endpoint: String?) async -> ApiResult {
        var req = ApiClient.shared.request("/api/push", method: "DELETE")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let value: Any = endpoint ?? NSNull()
        req.httpBody = try? JSONSerialization.data(withJSONObject: ["endpoint": value])
        return await send(req)
    }

    private static func send(_ req: URLRequest) async -> ApiResult {
        await ApiClient.shared.ensureSession()
        do {
            let (data, response) = try await session.data(for: req)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            if (200..<300).contains(status) { return .ok(status: status, data: data) }
            return .http(status: status, error: ApiClient.decode(ApiError.self, data))
        } catch {
            return .network(message: NetworkMessages.of(error))
        }
    }
}

/// 토큰을 기다리는 쪽들 — 저마다 번호를 두어, 앞 요청의 시간 초과가 뒤 요청을 nil 로 끝내지 않게 한다(R3 P2-5). 순수 값이라 시험에서 부른다.
struct PushTokenWaiters {
    private var next = 0
    private var items: [Int: (String?) -> Void] = [:]

    var isEmpty: Bool { items.isEmpty }
    var count: Int { items.count }

    mutating func add(_ resume: @escaping (String?) -> Void) -> Int {
        next += 1
        items[next] = resume
        return next
    }

    /// 그 번호 하나만 시간 초과로 끝낸다 — 이미 끝났으면 아무것도 안 한다
    mutating func expire(_ id: Int) {
        items.removeValue(forKey: id)?(nil)
    }

    /// 토큰이 왔다(또는 등록 실패) — 기다리던 모두에게
    mutating func resolveAll(_ value: String?) {
        let list = items
        items = [:]
        for id in list.keys.sorted() { list[id]?(value) }
    }
}

/// APNs 토큰 받기 — registerForRemoteNotifications 의 결과는 AppDelegate 로 온다. 기다리는 쪽이 없으면(앱 시작 갱신) 바로 서버에 다시 등록한다.
@MainActor
final class PushRegistration {
    static let shared = PushRegistration()
    private var waiting = PushTokenWaiters()

    func requestToken(timeout: UInt64 = 15_000_000_000) async -> String? {
        await withCheckedContinuation { (c: CheckedContinuation<String?, Never>) in
            let id = waiting.add { c.resume(returning: $0) }
            UIApplication.shared.registerForRemoteNotifications()
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: timeout)
                self.waiting.expire(id)
            }
        }
    }

    func didRegister(_ token: Data) {
        let hex = PushToken.hex(token)
        PushPrefs.lastToken = hex
        if waiting.isEmpty {
            // 앱 시작 때 갱신(PushRefresh) — 토큰은 바뀔 수 있고 같은 토큰이면 서버가 갱신만 한다
            if PushPrefs.enabled { Task { _ = await PushApi.register(hex: hex) } }
        } else {
            waiting.resolveAll(hex)
        }
    }

    func didFail() { waiting.resolveAll(nil) }
}

/// 앱 시작 때 한 번 — 켜 둔 기기는 토큰을 다시 등록하고, 휴대폰에서 권한을 끈 기기는 이 기기 주소를 서버에서 지운다(PushRefresh.run 과 같은 판단).
enum PushRefresh {
    @MainActor
    static func onLaunch() async {
        guard PushPrefs.enabled else { return }
        let status = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
        switch PushPermission(status) {
        case .allowed: UIApplication.shared.registerForRemoteNotifications() // 결과는 PushRegistration.didRegister 가 서버로
        case .denied: if let endpoint = PushPrefs.knownEndpoint { _ = await PushApi.unregister(endpoint: endpoint) }
        case .notAsked: break
        }
    }
}

/// 알림 기본 켜짐(2026-12-08 사용자 지시, 안드로이드 PushFirstRun 과 같은 규칙) — 설정을 만지지 않은 기기도 오늘의 퀴즈를 받게,
/// 첫 실행에 **한 번만** 알림 권한을 묻고 허용되면 이 기기를 등록한다. 시각은 서버가 09:00~20:45 사이로 나눈다(lib/notify/default-time.ts).
/// 거절·이미 직접 켜거나 끈 기기는 다시 묻지 않는다. 이미 허용된 기기(다른 경로로 허용)는 창 없이 등록만 한다.
enum PushFirstRun {
    /// 순수 판정(시험용)
    static func shouldAsk(asked: Bool, enabled: Bool) -> Bool { !asked && !enabled }

    /// promise — 사전 안내에서 「좋아요」를 누른 약속. 등록에 성공하면 그 시각을 저장한다(직접 고른 시각이 있으면 서버가 덮지 않는다)
    @MainActor
    static func onLaunch(promise: PushPrime.Promise? = nil) async {
        guard shouldAsk(asked: PushPrefs.autoAsked, enabled: PushPrefs.enabled) else { return }
        PushPrefs.autoAsked = true
        let center = UNUserNotificationCenter.current()
        var status = PushPermission(await center.notificationSettings().authorizationStatus)
        if status == .notAsked {
            _ = try? await center.requestAuthorization(options: [.alert, .badge, .sound])
            status = PushPermission(await center.notificationSettings().authorizationStatus)
        }
        guard status == .allowed, let token = await PushRegistration.shared.requestToken() else { return }
        guard await PushApi.register(hex: token) else { return }
        PushPrefs.enabled = true
        if let promise { _ = await ApiClient.shared.putJSON("/api/notify/daily-quiz", promise.body) }
    }
}

/// 계정 등록은 이 휴대폰이 알림을 받을 수 있다는 증거가 아니다 — 서버 상태와 기기 권한을 함께 본다.
@MainActor
final class PushController: ObservableObject {
    @Published private(set) var ui = PushUi()
    private var revision = 0

    func refreshPermission() async {
        let status = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
        ui.permission = PushPermission(status)
        if ui.permission != .denied && ui.notice == PushCopy.permission { ui.notice = nil }
    }

    func load() async {
        await refreshPermission()
        if ui.busy { return }
        revision += 1
        let request = revision
        ui.loading = true; ui.failed = false
        let server = await PushApi.state(endpoint: PushPrefs.knownEndpoint)
        if request == revision { ui.server = server; ui.loading = false; ui.failed = server == nil }
    }

    func turnOn() async {
        await refreshPermission()
        if ui.busy { return }
        guard ui.server?.enabled == true, !ui.failed else { return }
        if ui.permission == .denied { ui.notice = PushCopy.permission; return }
        revision += 1
        ui.busy = true; ui.loading = false; ui.notice = nil
        defer { ui.busy = false }
        if ui.permission == .notAsked {
            let granted = (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .badge, .sound])) ?? false
            await refreshPermission()
            if !granted || ui.permission != .allowed { ui.notice = PushCopy.permission; return }
        }
        let token = await PushRegistration.shared.requestToken()
        // 토큰을 받는 사이 권한이 꺼졌을 수 있다
        await refreshPermission()
        if ui.permission != .allowed { ui.notice = PushCopy.permission; return }
        var ok = false
        if let token { ok = await PushApi.register(hex: token) }
        if ok {
            PushPrefs.enabled = true
            ui.server?.subscribed = true; ui.server?.state = "subscribed"
        }
        ui.notice = ok ? PushCopy.registered : PushCopy.failure
    }

    func turnOff() async {
        guard !ui.busy, !ui.failed, ui.server?.subscribed == true else { return }
        revision += 1
        ui.busy = true; ui.loading = false; ui.notice = nil
        var recheck = false
        let r = await PushApi.unregister(endpoint: PushPrefs.knownEndpoint)
        var removed: Int?
        var success = false
        if case .ok(_, let data) = r { success = true; removed = ApiClient.decode(PushRemoved.self, data)?.removed }
        let gone = success && (removed ?? 1) > 0
        if success { PushPrefs.enabled = false }
        if gone { revision += 1 } // 해제 전에 나간 조회가 늦게 와도 구독을 되살리지 못하게
        ui.notice = !success ? PushCopy.failure : (gone ? PushCopy.offHere : PushCopy.noneHere)
        if gone { ui.server?.subscribed = false; ui.server?.state = "ready" }
        recheck = success && !gone
        ui.busy = false
        // 아무것도 안 지웠으면 짐작하지 말고 서버 상태를 다시 읽는다
        if recheck { await load() }
    }
}

/// 알림 설정 화면 — 안드로이드 설정의 「알림과 오늘의 퀴즈」 카드: 기기 알림 켜기·끄기(PushToggleNative) 아래 구분선,
/// 오늘의 퀴즈 시각(DailyQuizSetting)·알림 종류(NotifyKindsSetting) — 뒤 둘은 NotifySettings.swift.
/// 안드로이드처럼 서버 알림이 준비 안 됨(unconfigured)·휴대폰 권한 꺼짐이어도 뒤 둘은 늘 보인다(계정에 저장되는 설정이라).
/// 받을 수단이 없으면 오늘의 퀴즈 칸이 pushReady=false 로 「먼저 허용해 주세요」를 띄운다.
struct PushSettingsView: View {
    @StateObject private var push = PushController()
    @StateObject private var daily = DailyQuizController()
    @StateObject private var kinds = NotifyKindsController()
    /// 서버 설정 둘은 30초 안에 돌아오면 다시 읽지 않는다(안드로이드 OnReturn(ReturnGap.BROWSE_MS))
    @State private var settingsLoadedAt: Date?
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 10) {
                    Text("알림")
                        .font(Bq.display(20)).foregroundStyle(Bq.title)
                        .accessibilityAddTraits(.isHeader)
                    Text(PushCopy.intro).foregroundStyle(Bq.muted)
                    toggle
                    Divider()
                    DailyQuizSettingView(c: daily)
                    NotifyKindsSettingView(c: kinds)
                }
                .bqCard()
            }
            .padding(16)
        }
        .background(Bq.page.ignoresSafeArea())
        .navigationTitle("알림")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            async let p: Void = push.load()
            async let s: Void = loadSettings()
            _ = await (p, s)
        }
        // 권한은 시스템 설정에서 바뀌어 돌아오므로 앞으로 올 때마다 다시 본다. 서버 설정 둘은 30초 안 복귀면 건너뛴다
        .onChange(of: scenePhase) { phase in
            guard phase == .active else { return }
            Task { await push.load() }
            if let at = settingsLoadedAt, Date().timeIntervalSince(at) < 30 { return }
            Task { await loadSettings() }
        }
        // 이 화면에서 알림을 켜거나 끄면 「받을 수단이 있는지」(pushReady)가 바뀐다 — 오늘의 퀴즈만 다시 읽는다
        .onChange(of: push.ui.server?.subscribed) { _ in
            Task { await daily.load() }
        }
    }

    private func loadSettings() async {
        settingsLoadedAt = Date()
        async let d: Void = daily.load()
        async let k: Void = kinds.load()
        _ = await (d, k)
    }

    /// 기기 알림 켜기·끄기 — 골든벨 참여 카드와 같은 묶음(PushToggleSection)
    private var toggle: some View { PushToggleSection(push: push) }
}

/// 기기 알림 켜기·끄기 묶음 — 안드로이드 SettingsScreen.kt PushToggleNative. 설정 화면과 골든벨 참여 카드(PushToggleStandalone)가 같이 쓴다.
/// 줄 여럿을 그대로 내놓는다 — 부르는 쪽이 세로로 쌓는다
struct PushToggleSection: View {
    @ObservedObject var push: PushController

    var body: some View {
        let s = push.ui
        Text(PushCopy.message(s))
            .foregroundStyle(Bq.muted).multilineTextAlignment(.center).frame(maxWidth: .infinity)
        Text(PushCopy.deviceLine(s.permission))
            .foregroundStyle(Bq.muted).multilineTextAlignment(.center).frame(maxWidth: .infinity)
        if s.permission == .denied {
            Button("휴대폰 알림 설정 열기") {
                if let url = URL(string: UIApplication.openNotificationSettingsURLString) { UIApplication.shared.open(url) }
            }
            .buttonStyle(SecondaryButtonStyle())
        }
        if s.failed {
            Button("알림 상태 다시 확인") { Task { await push.load() } }
                .buttonStyle(SecondaryButtonStyle())
                .disabled(s.loading || s.busy)
        }
        if s.server?.enabled == true && !s.failed {
            Button(s.busy ? "설정 중…" : "🔔 이 기기로 알림 받기") { Task { await push.turnOn() } }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(s.busy || s.loading)
                .accessibilityLabel("물 줄 때 알림")
        }
        if s.server?.subscribed == true && !s.failed {
            Text("이 기기에서만 꺼져요. 같은 계정의 다른 기기 알림은 그 기기에서 꺼 주세요.")
                .foregroundStyle(Bq.muted).multilineTextAlignment(.center).frame(maxWidth: .infinity)
            Button("이 기기 알림 끄기") { Task { await push.turnOff() } }
                .buttonStyle(SecondaryButtonStyle())
                .disabled(s.busy || s.loading)
        }
        if let notice = s.notice {
            Text(notice)
                .foregroundStyle(Bq.amberFg).multilineTextAlignment(.center).frame(maxWidth: .infinity)
        }
    }
}

/// 알림 켜기 단추 하나 — 설정 밖(골든벨 참여 카드)에서 쓴다. 안드로이드 PushToggleStandalone: 열 때·앱으로 돌아올 때 상태를 다시 읽는다
struct PushToggleStandalone: View {
    @StateObject private var push = PushController()
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            PushToggleSection(push: push)
        }
        .task { await push.load() }
        .onChange(of: scenePhase) { phase in
            if phase == .active { Task { await push.load() } }
        }
    }
}
