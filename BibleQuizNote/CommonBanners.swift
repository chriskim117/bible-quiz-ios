import Network
import SwiftUI

/// 모든 화면 위의 안내 셋 — 안드로이드 Banners.kt(웹 app/layout.tsx 의 OfflineBanner · AuthLostBanner · ServiceNoticeBanner).
/// 점검·장애 공지를 앱 사용자가 못 보는 일이 없게(안드로이드 09-30 발견). 붙이는 곳: 루트 뷰에 `.bqGlobalBanners()`.

struct ServiceNotice: Decodable, Equatable {
    let id: String
    var kind: String?
    var title: String?
    var body: String?
    var linkUrl: String?
}

struct ServiceNotices: Decodable { var notices: [ServiceNotice]? }

enum NoticeBanner {
    static let pollSeconds: UInt64 = 60
    static let dismissedKey = "notice.dismissed"

    struct Style: Equatable {
        let icon: String
        let head: String
        let bg: Color
        let fg: Color
        let alert: Bool
    }

    /// components/ServiceNoticeBanner STYLE
    static let styles: [String: Style] = [
        "maintenance_planned": Style(icon: "🛠️", head: "점검 안내", bg: Bq.dynamic(light: 0xEEF3EB, dark: 0x263322), fg: Bq.dynamic(light: 0x263322, dark: 0xEEF3EB), alert: false),
        "maintenance_now": Style(icon: "🚧", head: "점검 중", bg: Bq.amberBg, fg: Bq.amberFg, alert: false),
        "incident": Style(icon: "⚠️", head: "장애 안내", bg: Bq.dynamic(light: 0xFEF2F2, dark: 0x450A0A), fg: Bq.dynamic(light: 0x7F1D1D, dark: 0xFECACA), alert: true),
        "info": Style(icon: "ℹ️", head: "안내", bg: Bq.dynamic(light: 0xF5F5F4, dark: 0x292524), fg: Bq.body, alert: false),
    ]

    /// 웹 pickNotice — 첫 공지 하나, 제목 없으면 없음, 모르는 종류는 안내
    static func pick(_ r: ServiceNotices) -> ServiceNotice? {
        guard var n = r.notices?.first, let t = n.title, !t.isEmpty else { return nil }
        if styles[n.kind ?? ""] == nil { n.kind = "info" }
        let body = n.body?.trimmingCharacters(in: .whitespacesAndNewlines)
        n.body = body?.isEmpty == false ? body : nil
        if n.linkUrl?.isEmpty == true { n.linkUrl = nil }
        return n
    }

    static func long(_ n: ServiceNotice) -> Bool { (n.body?.count ?? 0) > 60 }
}

/// 닫은 공지 — **id 집합**으로 남긴다(안드로이드 NoticeDismissals, 2026-11-28 설계 §9-1). 예전에는 마지막 id 하나만 저장해서,
/// 새 공지를 닫으면 앞서 닫은 공지가 다시 떴다. 옛 판이 남긴 「notice.dismissed」 한 칸은 읽을 때 집합에 합친다. 오래된 것부터 cap 개 넘게는 버린다.
enum NoticeDismissals {
    static let cap = 50
    static let key = "notice.dismissedIds"
    static let legacyKey = NoticeBanner.dismissedKey

    static func read(_ raw: String?, legacy: String?) -> Set<String> {
        var s = BannerRules.readList(raw)
        if let l = legacy, !l.trimmingCharacters(in: .whitespaces).isEmpty { s.insert(l) }
        return s
    }

    /// 옛 한 칸을 앞에 세우고 새 id 를 끝에 더한 목록(줄바꿈으로 이음)
    static func add(_ raw: String?, legacy: String?, id: String) -> String {
        let old = (raw ?? "").split(separator: "\n").map(String.init).filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        var withLegacy = old
        if let l = legacy, !l.trimmingCharacters(in: .whitespaces).isEmpty, !old.contains(l) { withLegacy.insert(l, at: 0) }
        return BannerRules.addCapped(withLegacy.joined(separator: "\n"), id, cap: cap)
    }
}

/// 로그인이 풀렸다는 안내의 문장 — 안드로이드 AuthLostText 와 같다
enum AuthLostText {
    private static let keep = "이 화면의 입력은 지우지 않았어요. 로그인하기 전에 필요한 내용은 따로 옮겨 두세요."
    static func text(_ kind: String) -> String {
        switch kind {
        // 안드로이드와 같은 짜임(끊김 → ONE_DEVICE_NOTICE → 이어짐). 한 기기 문장은 iOS 상수(AuthModel.oneDeviceNotice) —
        // iOS 로그인 창은 임시 세션(prefersEphemeralWebBrowserSession)이라 안드로이드의 「브라우저 로그인은 함께 유지」가 맞지 않는다
        case "session-gone": return "이 기기의 로그인이 끊겼어요. 다른 기기에서 로그인했거나 로그인이 만료된 거예요. \(AuthModel.oneDeviceNotice) 다시 로그인하면 기록은 그대로 이어져요. \(keep)"
        case "still-signed-in": return "로그인 상태는 그대로예요. 잠깐의 오류였던 것 같아요."
        case "check-failed": return "로그인 상태를 확인하지 못했어요. 연결을 확인한 뒤 다시 눌러 주세요. \(keep)"
        case "checking": return "로그인 상태를 확인하고 있어요."
        default: return "로그인이 필요해요. \(keep)"
        }
    }

    /// /api/auth/me 응답 → 안내 종류. 로그인돼 있으면 still-signed-in, 끊긴 표시(revoked)면 session-gone
    static func kind(after me: MeResponse?) -> String {
        guard let me else { return "check-failed" }
        if me.user != nil { return "still-signed-in" }
        return me.revoked == true ? "session-gone" : "login-needed"
    }
}

/// 연결 상태 — NWPathMonitor
@MainActor
final class CommonConnectivity: ObservableObject {
    static let shared = CommonConnectivity()
    @Published private(set) var online = true
    private let monitor = NWPathMonitor()

    private init() {
        monitor.pathUpdateHandler = { [weak self] path in
            let ok = path.status == .satisfied
            Task { @MainActor in self?.online = ok }
        }
        monitor.start(queue: DispatchQueue(label: "bq.connectivity"))
    }
}

struct GlobalBanners: View {
    /// 「로그인하기」 — 로그인 화면(설정 탭의 계정 칸)으로 보내는 일은 부른 쪽이 정한다
    var openLogin: () -> Void = {}
    /// 공지 링크(앱 안 경로) — 기본은 공통 이동
    var go: ((String) -> Void)? = nil

    var body: some View {
        VStack(spacing: 0) {
            OfflineBanner()
            AuthLostBanner(openLogin: openLogin)
            ServiceNoticeBannerView(go: go)
        }
    }
}

struct OfflineBanner: View {
    @ObservedObject private var net = CommonConnectivity.shared
    var body: some View {
        if !net.online {
            Text("인터넷 연결이 끊겼어요. 이미 열어 둔 화면은 볼 수 있고, 새 문제·채점은 연결된 뒤에 이어집니다.")
                .font(.callout)
                .multilineTextAlignment(.center)
                .foregroundStyle(Bq.amberFg)
                .padding(.horizontal, 16).padding(.vertical, 10)
                .frame(maxWidth: .infinity)
                .background(Bq.amberBg)
                .accessibilityIdentifier("banner.offline")
        }
    }
}

/// 처음 한 번 — 다른 기기 로그인으로 끊긴 것(revoked)을 알린다. 확인 못 한 것을 끊긴 것으로 단정하지 않는다.
/// (안드로이드는 다른 요청의 401 도 받아 띄운다 — iOS ApiClient 에는 그 알림 고리가 아직 없다)
struct AuthLostBanner: View {
    var openLogin: () -> Void
    @State private var kind = "hidden"

    var body: some View {
        VStack(spacing: 0) {
            Color.clear.frame(height: 0).task {
                guard kind == "hidden" else { return }
                if case .ok(_, let data) = await ApiClient.shared.get("/api/auth/me"),
                   let me = ApiClient.decode(MeResponse.self, data), me.user == nil, me.revoked == true {
                    kind = "session-gone"
                }
            }
            if kind != "hidden" {
                VStack(spacing: 6) {
                    Text(AuthLostText.text(kind)).font(.callout).multilineTextAlignment(.center)
                    HStack(spacing: 16) {
                        if kind != "checking" && kind != "still-signed-in" {
                            Button("상태 다시 확인") { Task { await recheck() } }
                            Button("로그인하기") { kind = "hidden"; openLogin() }
                        }
                        Button("닫기") { kind = "hidden" }
                    }
                    .font(.callout.weight(.semibold))
                }
                .foregroundStyle(Bq.dynamic(light: 0x0C4A6E, dark: 0xE0F2FE))
                .padding(.horizontal, 16).padding(.vertical, 8)
                .frame(maxWidth: .infinity)
                .background(Bq.dynamic(light: 0xF0F9FF, dark: 0x082F49))
            }
        }
    }

    private func recheck() async {
        kind = "checking"
        var me: MeResponse?
        if case .ok(_, let data) = await ApiClient.shared.get("/api/auth/me") { me = ApiClient.decode(MeResponse.self, data) }
        kind = AuthLostText.kind(after: me)
    }
}

struct ServiceNoticeBannerView: View {
    var go: ((String) -> Void)?
    @State private var notice: ServiceNotice?
    @State private var expanded = false
    @AppStorage(NoticeDismissals.key) private var dismissedIds = ""
    /// 옛 판의 한 칸(마지막으로 닫은 id) — 처음 닫을 때 집합으로 옮기고 비운다
    @AppStorage(NoticeDismissals.legacyKey) private var legacyDismissed = ""
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.bqGo) private var bqGo
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(spacing: 0) {
            // 화면이 앞에 있는 동안만 60초마다(다시 앞으로 오면 곧바로 한 번). 조회 실패는 조용히 — 배너가 오류를 만들면 안 된다.
            Color.clear.frame(height: 0).task(id: scenePhase == .active) {
                guard scenePhase == .active else { return }
                while !Task.isCancelled {
                    if case .ok(_, let data) = await ApiClient.shared.get("/api/notice"), let r = ApiClient.decode(ServiceNotices.self, data) {
                        notice = NoticeBanner.pick(r)
                    }
                    try? await Task.sleep(nanoseconds: NoticeBanner.pollSeconds * 1_000_000_000)
                }
            }
            if let n = notice, !NoticeDismissals.read(dismissedIds, legacy: legacyDismissed).contains(n.id), let s = NoticeBanner.styles[n.kind ?? "info"] {
                HStack(alignment: .top, spacing: 8) {
                    Text(s.icon).font(.title3).padding(.top, 2)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("[\(s.head)] \(n.title ?? "")").font(.callout.weight(.bold))
                        if let body = n.body {
                            Text(body).font(.footnote).lineLimit(expanded || !NoticeBanner.long(n) ? nil : 1)
                        }
                        HStack(spacing: 16) {
                            if NoticeBanner.long(n) {
                                Button(expanded ? "접기" : "더 보기") { expanded.toggle() }
                            }
                            if let url = n.linkUrl {
                                Button("자세히 보기") { follow(url) }.underline()
                            }
                        }
                        .font(.footnote.weight(.bold))
                    }
                    Spacer(minLength: 0)
                    Button {
                        dismissedIds = NoticeDismissals.add(dismissedIds, legacy: legacyDismissed, id: n.id)
                        legacyDismissed = ""
                    } label: {
                        Text("×").font(.title2).frame(width: 44, height: 44)
                    }
                    .accessibilityLabel("공지 닫기")
                }
                .foregroundStyle(s.fg)
                .padding(.leading, 12).padding(.vertical, 6)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(s.bg)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("banner.notice")
            }
        }
    }

    private func follow(_ url: String) {
        if CommonRoute.isInternal(url) { (go ?? bqGo.run)(url) }
        else if let u = URL(string: url), u.scheme == "https" || u.scheme == "http" { openURL(u) }
    }
}

extension View {
    /// 화면 맨 위(상태 표시줄 아래)에 연결 끊김·로그인 끊김·서비스 공지를 얹는다
    /// 12-22: safeAreaInset 은 TabView 안 NavigationStack 의 내비게이션 줄을 밀어 내리지 못했다 — 공지 띠가 제목·뒤로·「이 장 듣기」를
    /// 덮어 누를 수 없었다(처리방침 공지가 걸린 뒤 CI testBibleOpenGenesisOneAndNext 가 잡았다). VStack 으로 띠 아래에 화면을 둔다.
    func bqGlobalBanners(openLogin: @escaping () -> Void = {}, go: ((String) -> Void)? = nil) -> some View {
        VStack(spacing: 0) {
            GlobalBanners(openLogin: openLogin, go: go)
            self
        }
    }
}
