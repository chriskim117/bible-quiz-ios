import SwiftUI

// 백오피스가 관리하는 홈 배너 — 안드로이드 HomeBanners.kt(2026-11-28, docs/OPEN-EVENT-BANNERS-LOGIN-DESIGN-20261128.md §5·§10)를 옮겼다.
// 자리는 둘 — 처음 한 번 뜨는 팝업(home_popup)과 홈 카드(home_card). 응답 모양은 §10-2 계약 그대로(GET /api/banners?placement=…&platform=ios).
// 닫기: [닫기] 는 이번 실행만(메모리), 「다음부터 띄우지 않기」는 서버(POST /api/banners/{id}/dismiss forever) + 이 기기의 닫은 id·버전 집합.
// 팝업은 처음 한 번만(2026-11-28 리드 결정 ②) — 한 번 뜬 팝업의 id·버전을 이 기기에 남기고 다시 띄우지 않는다. 그 뒤엔 카드만.
//
// 오픈 이벤트(kind event · template event_quiz)는 iOS 에서 그리지 않는다 — 퀴즈·받기(/api/promo-events/*)가 Play Integrity 를 쓰고,
// 무결성 필수 이벤트는 서버가 안드로이드 밖 수령을 APP_ONLY 로 거절한다(lib/promo/integrity.ts integrityGate). 그런데 서버는 iOS 에도
// 이벤트 배너를 보낼 수 있다(배너 플랫폼에 ios 가 있으면 손님 LOGIN_REQUIRED·회원 APP_ONLY·받은 사람 카드). 누를 수 없는 배너라 숨긴다.

/// 서버 배너의 이벤트 칸 — iOS 는 그리지 않으므로 「이벤트인가」만 본다
struct HomeBannerEvent: Decodable, Equatable {
    var code: String?
}

struct HomeBanner: Decodable, Equatable {
    let id: String
    var version: Int = 1
    var kind: String = "info"
    var template: String = "text"
    var title: String = ""
    var body: String?
    var imageUrl: String?
    var ctaLabel: String?
    var ctaPath: String?
    var placement: String = ""
    var dismissPolicy: String = "session"
    var priority: Int = 0
    /// 응답에 event 칸이 있었는가(모양이 망가져 읽지 못했어도 이벤트로 본다)
    var hasEvent = false

    enum CodingKeys: String, CodingKey {
        case id, version, kind, template, title, body, imageUrl, ctaLabel, ctaPath, placement, dismissPolicy, priority, event
    }

    init(id: String, version: Int = 1, kind: String = "info", template: String = "text", title: String, body: String? = nil,
         imageUrl: String? = nil, ctaLabel: String? = nil, ctaPath: String? = nil, placement: String,
         dismissPolicy: String = "session", priority: Int = 0, hasEvent: Bool = false) {
        self.id = id; self.version = version; self.kind = kind; self.template = template; self.title = title; self.body = body
        self.imageUrl = imageUrl; self.ctaLabel = ctaLabel; self.ctaPath = ctaPath; self.placement = placement
        self.dismissPolicy = dismissPolicy; self.priority = priority; self.hasEvent = hasEvent
    }

    /// id 는 서버가 문자열 또는 숫자로 줄 수 있다 — 어느 쪽이든 문자열로 읽는다(안드로이드 LenientIdSerializer)
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let raw: String
        if let s = try? c.decode(String.self, forKey: .id) { raw = s }
        else if let n = try? c.decode(Int.self, forKey: .id) { raw = String(n) }
        else { throw DecodingError.dataCorruptedError(forKey: .id, in: c, debugDescription: "banner id") }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw DecodingError.dataCorruptedError(forKey: .id, in: c, debugDescription: "banner id") }
        id = trimmed
        version = (try? c.decodeIfPresent(Int.self, forKey: .version)) ?? 1
        kind = (try? c.decodeIfPresent(String.self, forKey: .kind)) ?? "info"
        template = (try? c.decodeIfPresent(String.self, forKey: .template)) ?? "text"
        title = (try? c.decodeIfPresent(String.self, forKey: .title)) ?? ""
        body = try? c.decodeIfPresent(String.self, forKey: .body)
        imageUrl = try? c.decodeIfPresent(String.self, forKey: .imageUrl)
        ctaLabel = try? c.decodeIfPresent(String.self, forKey: .ctaLabel)
        ctaPath = try? c.decodeIfPresent(String.self, forKey: .ctaPath)
        placement = (try? c.decodeIfPresent(String.self, forKey: .placement)) ?? ""
        dismissPolicy = (try? c.decodeIfPresent(String.self, forKey: .dismissPolicy)) ?? "session"
        priority = (try? c.decodeIfPresent(Int.self, forKey: .priority)) ?? 0
        hasEvent = c.contains(.event) && (try? c.decodeNil(forKey: .event)) == false
    }

    /// 오픈 이벤트 배너인가 — 종류·틀·event 칸 중 하나라도 이벤트면 이벤트다
    var isEvent: Bool { kind == "event" || template == "event_quiz" || hasEvent }
}

/// GET /api/banners 응답. 한 건이 망가져도 나머지는 읽는다
struct HomeBannerList: Decodable {
    var banners: [HomeBanner] = []

    private struct Maybe: Decodable {
        let value: HomeBanner?
        init(from decoder: Decoder) throws { value = try? HomeBanner(from: decoder) }
    }
    private enum CodingKeys: String, CodingKey { case banners }

    init(banners: [HomeBanner]) { self.banners = banners }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        banners = ((try? c.decodeIfPresent([Maybe].self, forKey: .banners)) ?? []).compactMap(\.value)
    }
}

/// 순수 규칙 — HomeBannerTests 가 잠근다(안드로이드 BannerRules 와 같은 뜻)
enum BannerRules {
    static let popup = "home_popup"
    static let card = "home_card"
    static let platform = "ios"
    /// iOS 가 그리는 틀 — event_quiz 는 그리지 않는다(위 머리말)
    static let templates: Set<String> = ["text", "image_cta"]
    static let foreverCap = 200
    static let popupSeenCap = 200

    static func path(_ placement: String) -> String { "/api/banners?placement=\(placement)&platform=\(platform)" }
    static func key(_ b: HomeBanner) -> String { "\(b.id)@\(b.version)" }
    static func sessionKey(_ placement: String, _ b: HomeBanner) -> String { "\(placement):\(key(b))" }

    private static let idChars = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_")
    static func encodedId(_ b: HomeBanner) -> String { b.id.addingPercentEncoding(withAllowedCharacters: idChars) ?? b.id }
    static func dismissPath(_ b: HomeBanner) -> String { "/api/banners/\(encodedId(b))/dismiss" }

    /// 앱 안 경로만 연다 — 바깥 주소·`//`·역슬래시는 버린다(계약: cta_path 는 앱 안 경로만)
    static func safePath(_ p: String?) -> String? {
        guard let t = p?.trimmingCharacters(in: .whitespacesAndNewlines), t.hasPrefix("/"), !t.hasPrefix("//"),
              !t.contains("\\"), t.count <= 300 else { return nil }
        return t
    }

    /// 그림은 https 이고 호스트가 있고 사용자 정보가 없는 주소만
    static func safeImage(_ u: String?) -> URL? {
        guard let t = u?.trimmingCharacters(in: .whitespacesAndNewlines), let c = URLComponents(string: t),
              c.scheme?.lowercased() == "https", let host = c.host, !host.isEmpty, c.user == nil, c.password == nil else { return nil }
        return c.url
    }

    static func ctaLabel(_ b: HomeBanner) -> String {
        let t = b.ctaLabel?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return t.isEmpty ? "자세히 보기" : t
    }

    static func trimmedBody(_ b: HomeBanner) -> String? {
        let t = b.body?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return t.isEmpty ? nil : t
    }

    /// 그릴 수 있는 배너인가 — 다른 자리, 모르는 틀, 제목 없음, 오픈 이벤트는 그리지 않는다
    static func renderable(_ b: HomeBanner, placement: String) -> Bool {
        b.placement == placement && !b.isEvent && templates.contains(b.template)
            && !b.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// 그 자리의 첫 배너 하나 — 서버가 우선순위·시작 시각으로 줄 세운 순서를 그대로 쓴다.
    /// 「다음부터 띄우지 않기」(id·버전)·이번 실행에 닫은 것은 건너뛴다. 팝업만 — 이 기기에서 한 번 뜬 것(id·버전)도 건너뛴다.
    static func pick(_ list: [HomeBanner], placement: String, forever: Set<String>, session: Set<String>,
                     popupSeen: Set<String> = []) -> HomeBanner? {
        list.first { b in
            renderable(b, placement: placement) && !forever.contains(key(b)) && !session.contains(sessionKey(placement, b))
                && !(placement == popup && popupSeen.contains(key(b)))
        }
    }

    /// 닫는 방식 — 팝업은 언제나 닫을 수 있다(none 이어도 [닫기]만). 카드는 정책 그대로
    static func canClose(_ b: HomeBanner, placement: String) -> Bool { placement == popup || b.dismissPolicy != "none" }
    static func canForever(_ b: HomeBanner) -> Bool { b.dismissPolicy == "forever_allowed" }

    /// 저장 목록은 끝에서부터 cap 개만 남긴다(줄바꿈으로 이은 순서 있는 목록)
    static func addCapped(_ raw: String?, _ item: String, cap: Int) -> String {
        let list = (raw ?? "").split(separator: "\n").map(String.init).filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty && $0 != item } + [item]
        return list.suffix(cap).joined(separator: "\n")
    }

    static func readList(_ raw: String?) -> Set<String> {
        Set((raw ?? "").split(separator: "\n").map(String.init).filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty })
    }
}

/// 팝업 접근성 이름 — 화면 읽기가 무엇의 팝업·닫기인지 말하게 제목을 넣는다(안드로이드 BannerA11y, B-M7·S9)
enum BannerA11y {
    static func pane(_ title: String) -> String { "알림 — \(title)" }
    static func scrim(_ title: String) -> String { "「\(title)」 알림 닫기" }
    static func close(_ title: String) -> String { "「\(title)」 닫기" }
}

/// 이 기기 저장 — 「다음부터 띄우지 않기」와 한 번 뜬 팝업(id@version)
protocol BannerStore: AnyObject {
    func forever() -> Set<String>
    func addForever(_ key: String)
    func popupSeen() -> Set<String>
    func addPopupSeen(_ key: String)
}

final class DefaultsBannerStore: BannerStore {
    static let foreverKey = "banners.forever"
    static let popupSeenKey = "banners.popupSeen"
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    func forever() -> Set<String> { BannerRules.readList(defaults.string(forKey: Self.foreverKey)) }
    func addForever(_ key: String) {
        defaults.set(BannerRules.addCapped(defaults.string(forKey: Self.foreverKey), key, cap: BannerRules.foreverCap), forKey: Self.foreverKey)
    }
    func popupSeen() -> Set<String> { BannerRules.readList(defaults.string(forKey: Self.popupSeenKey)) }
    func addPopupSeen(_ key: String) {
        defaults.set(BannerRules.addCapped(defaults.string(forKey: Self.popupSeenKey), key, cap: BannerRules.popupSeenCap), forKey: Self.popupSeenKey)
    }
}

/// 이 실행(프로세스) 동안만 — [닫기] 와 팝업 「실행당 1번」
@MainActor
enum BannerSession {
    static var hidden: Set<String> = []
    static var popupShown = false
    static func resetForTesting() { hidden = []; popupShown = false }
}

@MainActor
final class HomeBannersModel: ObservableObject {
    @Published private(set) var popup: HomeBanner?
    @Published private(set) var card: HomeBanner?
    @Published private(set) var popupOpen = false

    private var popups: [HomeBanner] = []
    private var cards: [HomeBanner] = []
    private let store: BannerStore
    private let get: (String) async -> ApiResult
    private let post: (String, [String: Any]) async -> ApiResult

    init(store: BannerStore = DefaultsBannerStore(),
         get: @escaping (String) async -> ApiResult = { await ApiClient.shared.get($0) },
         post: @escaping (String, [String: Any]) async -> ApiResult = { await ApiClient.shared.postJSON($0, $1) }) {
        self.store = store
        self.get = get
        self.post = post
    }

    /// 두 자리를 함께 읽는다. 실패한 자리는 지난 목록을 둔다 — 배너가 홈을 망가뜨리지 않는다(계약: 실패는 아무것도 그리지 않는다)
    func load() async {
        let get = self.get
        async let p = get(BannerRules.path(BannerRules.popup))
        async let c = get(BannerRules.path(BannerRules.card))
        let (pr, cr) = await (p, c)
        if let list = Self.banners(pr) { popups = list }
        if let list = Self.banners(cr) { cards = list }
        recompute()
    }

    static func banners(_ r: ApiResult) -> [HomeBanner]? {
        guard case .ok(_, let data) = r else { return nil }
        return ApiClient.decode(HomeBannerList.self, data)?.banners
    }

    private func recompute() {
        let forever = store.forever()
        let session = BannerSession.hidden
        if !popupOpen {
            popup = BannerRules.pick(popups, placement: BannerRules.popup, forever: forever, session: session, popupSeen: store.popupSeen())
        }
        card = BannerRules.pick(cards, placement: BannerRules.card, forever: forever, session: session)
    }

    /// 팝업을 연다 — 이 기기에서 그 배너(id·버전)는 처음 한 번만, 실행당 한 번. 화면이 조건(환영 안내가 닫힘)을 본 뒤 부른다.
    /// 연 순간 「보였음」을 남긴다 — 닫기 전에 앱이 꺼져도 다시 뜨지 않는다. 같은 배너는 카드로 남는다.
    func openPopup() {
        guard let p = popup, !popupOpen, !BannerSession.popupShown else { return }
        if store.popupSeen().contains(BannerRules.key(p)) { recompute(); return }
        BannerSession.popupShown = true
        store.addPopupSeen(BannerRules.key(p))
        popupOpen = true
    }

    func dismiss(_ b: HomeBanner, placement: String, forever: Bool) {
        if forever && BannerRules.canForever(b) {
            store.addForever(BannerRules.key(b))
            let post = self.post
            let path = BannerRules.dismissPath(b)
            let version = b.version
            // 실패해도 이 기기에는 이미 적었다 — 다른 기기에 퍼지는 것만 늦어진다
            Task { _ = await post(path, ["version": version, "forever": true]) }
        } else {
            BannerSession.hidden.insert(BannerRules.sessionKey(placement, b))
        }
        if placement == BannerRules.popup { popupOpen = false; popup = nil }
        recompute()
    }

    /// 카드 자리에 그릴 배너 — 같은 배너가 팝업으로 떠 있는 동안은 비운다(같은 내용이 두 번 보이지 않게)
    var visibleCard: HomeBanner? {
        guard let c = card else { return nil }
        if popupOpen, let p = popup, BannerRules.key(p) == BannerRules.key(c) { return nil }
        return c
    }
}

// MARK: - 화면

/// 배너 본문 — 그림(image_cta)·제목·본문·이동 단추
struct HomeBannerBody: View {
    let banner: HomeBanner
    let go: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if banner.template == "image_cta", let url = BannerRules.safeImage(banner.imageUrl) {
                AsyncImage(url: url) { phase in
                    Group {
                        if let image = phase.image {
                            image.resizable().scaledToFit()
                        } else {
                            Color.clear.frame(height: 0)
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: 220)
                .accessibilityHidden(true)
            }
            Text(banner.title)
                .font(Bq.display(19, relativeTo: .headline))
                .foregroundStyle(Bq.title)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            if let text = BannerRules.trimmedBody(banner) {
                Text(text).font(.body).foregroundStyle(Bq.body).fixedSize(horizontal: false, vertical: true)
            }
            if let path = BannerRules.safePath(banner.ctaPath) {
                Button(BannerRules.ctaLabel(banner)) { go(path) }
                    .buttonStyle(PrimaryButtonStyle())
                    .accessibilityIdentifier("home.banner.cta")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// 「다음부터 띄우지 않기」 체크칸과 [닫기]
struct HomeBannerCloseRow: View {
    let banner: HomeBanner
    let placement: String
    let close: (Bool) -> Void
    @State private var forever = false

    var body: some View {
        if BannerRules.canClose(banner, placement: placement) {
            HStack(spacing: 8) {
                if BannerRules.canForever(banner) {
                    Button { forever.toggle() } label: {
                        HStack(spacing: 8) {
                            Image(systemName: forever ? "checkmark.square.fill" : "square")
                                .font(.title3)
                                .foregroundStyle(Bq.accent)
                            Text("다음부터 띄우지 않기").font(.body).foregroundStyle(Bq.body)
                        }
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("다음부터 띄우지 않기")
                    .accessibilityValue(forever ? "선택됨" : "선택 안 됨")
                    .accessibilityAddTraits(.isButton)
                    .accessibilityIdentifier("home.banner.forever")
                }
                Spacer(minLength: 0)
                Button { close(forever) } label: {
                    Text("닫기")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(Bq.accentStrong)
                        .padding(.horizontal, 18)
                        .frame(minHeight: 44)
                        .background(Bq.softPanel, in: Capsule())
                        .overlay(Capsule().stroke(Bq.line, lineWidth: 1))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(BannerA11y.close(banner.title))
                .accessibilityIdentifier("home.banner.close")
            }
            .padding(.top, 4)
            .id(BannerRules.key(banner))
        }
    }
}

/// 홈 카드(home_card) — 홈 순서의 「배너」 자리(말씀 더 깊이 뒤). 환영 안내가 떠 있는 동안은 그리지 않는다
struct HomeBannerCard: View {
    @ObservedObject var model: HomeBannersModel
    let go: (String) -> Void

    var body: some View {
        if let b = model.visibleCard {
            VStack(alignment: .leading, spacing: 6) {
                HomeBannerBody(banner: b, go: go)
                HomeBannerCloseRow(banner: b, placement: BannerRules.card) { model.dismiss(b, placement: BannerRules.card, forever: $0) }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Bq.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Bq.accent.opacity(0.5), lineWidth: 1.5))
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("home.banner.card")
        }
    }
}

/// 홈 팝업(home_popup) — 화면 아래쪽 판, 바깥 누르기·화면 읽기의 닫기 동작(두 손가락 문지르기)은 [닫기](이번 실행만)
struct HomeBannerPopup: View {
    let banner: HomeBanner
    let go: (String) -> Void
    let close: (Bool) -> Void

    var body: some View {
        ZStack(alignment: .bottom) {
            // 덮개와 판은 형제 — 덮개의 누르기가 판 안 글을 하나로 삼키지 않게(B-M7·S9)
            Color.black.opacity(0.4).ignoresSafeArea()
                .contentShape(Rectangle())
                .onTapGesture { close(false) }
                .accessibilityElement()
                .accessibilityLabel(BannerA11y.scrim(banner.title))
                .accessibilityAddTraits(.isButton)
                .accessibilityAction { close(false) }
            VStack(spacing: 0) {
                ViewThatFits(in: .vertical) {
                    HomeBannerBody(banner: banner, go: go)
                    ScrollView { HomeBannerBody(banner: banner, go: go) }
                }
                .frame(maxHeight: 460)
                HomeBannerCloseRow(banner: banner, placement: BannerRules.popup, close: close)
                    .padding(.top, 6)
            }
            .padding(20)
            .frame(maxWidth: 420)
            .background(Bq.card, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
            .shadow(color: .black.opacity(0.18), radius: 16, y: 4)
            .padding(16)
            .accessibilityElement(children: .contain)
            .accessibilityLabel(BannerA11y.pane(banner.title))
            .accessibilityAddTraits(.isModal)
            .accessibilityIdentifier("home.banner.popup")
        }
        .accessibilityAction(.escape) { close(false) }
    }
}
