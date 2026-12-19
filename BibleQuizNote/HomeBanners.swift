import SwiftUI

// 백오피스가 관리하는 홈 배너 — 안드로이드 HomeBanners.kt(2026-11-28, docs/OPEN-EVENT-BANNERS-LOGIN-DESIGN-20261128.md §5·§10)를 옮겼다.
// 자리는 둘 — 처음 한 번 뜨는 팝업(home_popup)과 홈 카드(home_card). 응답 모양은 §10-2 계약 그대로(GET /api/banners?placement=…&platform=ios).
// 닫기: [닫기] 는 이번 실행만(메모리), 「다음부터 띄우지 않기」는 서버(POST /api/banners/{id}/dismiss forever) + 이 기기의 닫은 id·버전 집합.
// 팝업은 처음 한 번만(2026-11-28 리드 결정 ②) — 한 번 뜬 팝업의 id·버전을 이 기기에 남기고 다시 띄우지 않는다. 그 뒤엔 카드만.
//
// 오픈 이벤트(template event_quiz)는 2026-12-12 부터 iOS 도 그린다(§11) — 받는 곳에 ios 가 생겼고 기기 잠금은 DeviceCheck 다.
// 팝업 자리의 이벤트는 아래 판이 아니라 전체 화면(PromoEventFullScreen, PromoEvent.swift)으로, 첫 방문 환영 안내보다 먼저 뜬다.
// 퀴즈·자동 적용·힌트·이어서 받기 규칙은 PromoEvent.swift(PromoRules)에 있다.

/// 이벤트 퀴즈 — 정답 번호는 서버가 싣지 않는다
struct PromoQuiz: Decodable, Equatable {
    var reference: String = ""
    var text: String = ""
    var choices: [String] = []

    enum CodingKeys: String, CodingKey { case reference, text, choices }

    init(reference: String = "", text: String = "", choices: [String] = []) {
        self.reference = reference; self.text = text; self.choices = choices
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        reference = (try? c.decodeIfPresent(String.self, forKey: .reference)) ?? ""
        text = (try? c.decodeIfPresent(String.self, forKey: .text)) ?? ""
        choices = (try? c.decodeIfPresent([String].self, forKey: .choices)) ?? []
    }
}

/// 이미 받은 이벤트 — 서버가 알려 준 이름·끝나는 시각(ISO)
struct PromoClaimed: Decodable, Equatable {
    var label: String = ""
    var endsAt: String?

    enum CodingKeys: String, CodingKey { case label, endsAt }

    init(label: String = "", endsAt: String? = nil) { self.label = label; self.endsAt = endsAt }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        label = (try? c.decodeIfPresent(String.self, forKey: .label)) ?? ""
        endsAt = try? c.decodeIfPresent(String.self, forKey: .endsAt)
    }
}

/// 서버 배너의 이벤트 칸(§10-2) — code 가 없으면 읽지 않는다(그 배너는 그리지 않는다)
struct HomeBannerEvent: Decodable, Equatable {
    var code: String
    var claimable: Bool = false
    var reason: String?
    var claimPlatforms: [String] = []
    var quiz: PromoQuiz?
    var claimed: PromoClaimed?

    enum CodingKeys: String, CodingKey { case code, claimable, reason, claimPlatforms, quiz, claimed }

    init(code: String, claimable: Bool = false, reason: String? = nil, claimPlatforms: [String] = [], quiz: PromoQuiz? = nil, claimed: PromoClaimed? = nil) {
        self.code = code; self.claimable = claimable; self.reason = reason; self.claimPlatforms = claimPlatforms
        self.quiz = quiz; self.claimed = claimed
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        code = try c.decode(String.self, forKey: .code)
        claimable = (try? c.decodeIfPresent(Bool.self, forKey: .claimable)) ?? false
        reason = try? c.decodeIfPresent(String.self, forKey: .reason)
        claimPlatforms = (try? c.decodeIfPresent([String].self, forKey: .claimPlatforms)) ?? []
        quiz = try? c.decodeIfPresent(PromoQuiz.self, forKey: .quiz)
        claimed = try? c.decodeIfPresent(PromoClaimed.self, forKey: .claimed)
    }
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
    /// 읽은 이벤트 칸 — 망가졌으면 nil(event_quiz 면 그리지 않는다)
    var event: HomeBannerEvent?

    enum CodingKeys: String, CodingKey {
        case id, version, kind, template, title, body, imageUrl, ctaLabel, ctaPath, placement, dismissPolicy, priority, event
    }

    init(id: String, version: Int = 1, kind: String = "info", template: String = "text", title: String, body: String? = nil,
         imageUrl: String? = nil, ctaLabel: String? = nil, ctaPath: String? = nil, placement: String,
         dismissPolicy: String = "session", priority: Int = 0, hasEvent: Bool = false, event: HomeBannerEvent? = nil) {
        self.id = id; self.version = version; self.kind = kind; self.template = template; self.title = title; self.body = body
        self.imageUrl = imageUrl; self.ctaLabel = ctaLabel; self.ctaPath = ctaPath; self.placement = placement
        self.dismissPolicy = dismissPolicy; self.priority = priority; self.hasEvent = hasEvent || event != nil; self.event = event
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
        event = hasEvent ? (try? c.decode(HomeBannerEvent.self, forKey: .event)) : nil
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
    /// image_cta 그림 자리의 비율(가로/세로) — 그림이 오기 전에 자리를 잡는다(12-15 반응 시간). 높이는 220 을 넘지 않는다
    static let imageAspect: CGFloat = 16.0 / 9.0
    /// 높이 220 에 맞는 가장 넓은 폭 — 이보다 넓은 화면(iPad)에서는 가운데에 이 폭으로
    static let imageMaxWidth: CGFloat = 220 * imageAspect
    /// iOS 가 그리는 틀 — event_quiz 는 2026-12-12 부터(§11)
    static let templates: Set<String> = ["text", "image_cta", "event_quiz"]
    static let eventTemplate = "event_quiz"
    /// 홈 카드 자리 — 아직 받지 않은 이벤트(서버가 claimed 를 붙이지 않은 것)는 말씀 쇼츠 바로 아래, 그 밖(받은 이벤트·공지)은 맨 아래(12-15 사용자 지시).
    /// 이 화면에서 방금 받은 것은 서버 응답이 다시 올 때까지 claimed 가 없어 위 자리에 남는다. 안드로이드 BannerRules.cardOnTop 과 같다
    static func cardOnTop(_ b: HomeBanner) -> Bool { b.event != nil && b.event?.claimed == nil }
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

    /// 그릴 수 있는 배너인가 — 다른 자리, 모르는 틀, 제목 없음은 그리지 않는다.
    /// 이벤트(event_quiz)는 안드로이드 BannerRules.renderable 과 같고, 하나 더 — 받는 곳(claimPlatforms)이 적혀 있는데 ios 가 없으면
    /// 그리지 않는다(이 기기에서 받을 수 없는 이벤트에 「한 달 무료」를 보이지 않게). 이미 받은 것은 퀴즈가 없어도 그린다(받은 기록 카드).
    static func renderable(_ b: HomeBanner, placement: String) -> Bool {
        guard b.placement == placement, templates.contains(b.template),
              !b.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
        guard b.template == eventTemplate else { return true }
        guard let e = b.event, PromoRules.validCode(e.code) else { return false }
        if e.claimed != nil { return true }
        if !e.claimPlatforms.isEmpty && !e.claimPlatforms.contains(platform) { return false }
        guard let q = e.quiz, q.choices.count == 4,
              !q.choices.contains(where: { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) else { return false }
        return true
    }

    /// 그 자리의 첫 배너 하나 — 서버가 우선순위·시작 시각으로 줄 세운 순서를 그대로 쓴다.
    /// 「다음부터 띄우지 않기」(id·버전)·이번 실행에 닫은 것은 건너뛴다. 팝업만 — 이 기기에서 한 번 뜬 것(id·버전),
    /// 이미 받은 이벤트(서버 claimed·이 기기에서 받은 code)도 건너뛴다.
    static func pick(_ list: [HomeBanner], placement: String, forever: Set<String>, session: Set<String>,
                     popupSeen: Set<String> = [], claimed: Set<String> = []) -> HomeBanner? {
        list.first { b in
            renderable(b, placement: placement) && !forever.contains(key(b)) && !session.contains(sessionKey(placement, b))
                && !(placement == popup && (popupSeen.contains(key(b)) || b.event?.claimed != nil
                                            || b.event.map { claimed.contains($0.code) } == true))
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

/// 이 기기 저장 — 「다음부터 띄우지 않기」와 한 번 뜬 팝업(id@version), 오픈 이벤트(받은 code·정답 표·이어서 받기 표)
protocol BannerStore: AnyObject {
    func forever() -> Set<String>
    func addForever(_ key: String)
    func popupSeen() -> Set<String>
    func addPopupSeen(_ key: String)
    /// 이 기기에서 받은 이벤트 code
    func claimedCodes() -> Set<String>
    func addClaimed(_ code: String)
    /// 정답 표(ticket) — 서버 10분 유효, 재실행 때 이어 쓴다(안드로이드 BannerStore.ticket)
    func ticket(_ code: String, now: Date) -> String?
    func saveTicket(_ code: String, _ ticket: String, now: Date)
    func clearTicket(_ code: String)
    /// 「이어서 받기」 표 — 손님이 「가입하고 한 달 무료 받기」를 누른 이벤트 code(30분)
    func resumeCode(now: Date) -> String?
    func saveResume(_ code: String, now: Date)
    func clearResume()
    /// 「조용한 이어서 받기」 표(12-18) — 손님에게 이벤트 전체 화면이 열린 순간 남긴다. 「가입하고 받기」가 아닌 다른 길로 가입해도
    /// 30분 안이면 전체 화면을 한 번 더 연다. 받을 수 있는 이벤트가 아니면 아무 말 없이 지운다(안드로이드 BannerStore.softResume)
    func softResumeCode(now: Date) -> String?
    func saveSoftResume(_ code: String, now: Date)
    func clearSoftResume()
}

final class DefaultsBannerStore: BannerStore {
    static let foreverKey = "banners.forever"
    static let popupSeenKey = "banners.popupSeen"
    static let claimedKey = "banners.promoClaimed"
    static let resumeKey = "banners.promoResume"
    static let softResumeKey = "banners.promoSoftResume"
    static func ticketKey(_ code: String) -> String { "banners.promoTicket.\(code)" }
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
    func claimedCodes() -> Set<String> { BannerRules.readList(defaults.string(forKey: Self.claimedKey)) }
    func addClaimed(_ code: String) {
        defaults.set(BannerRules.addCapped(defaults.string(forKey: Self.claimedKey), code, cap: PromoRules.claimedCap), forKey: Self.claimedKey)
    }
    func ticket(_ code: String, now: Date) -> String? {
        PromoRules.readStamped(defaults.string(forKey: Self.ticketKey(code)), now: now, ttl: PromoRules.ticketTTL)
    }
    func saveTicket(_ code: String, _ ticket: String, now: Date) {
        defaults.set(PromoRules.stamped(ticket, at: now), forKey: Self.ticketKey(code))
    }
    func clearTicket(_ code: String) { defaults.removeObject(forKey: Self.ticketKey(code)) }
    func resumeCode(now: Date) -> String? {
        PromoRules.readStamped(defaults.string(forKey: Self.resumeKey), now: now, ttl: PromoRules.resumeTTL).flatMap { PromoRules.validCode($0) ? $0 : nil }
    }
    func saveResume(_ code: String, now: Date) { defaults.set(PromoRules.stamped(code, at: now), forKey: Self.resumeKey) }
    func clearResume() { defaults.removeObject(forKey: Self.resumeKey) }
    func softResumeCode(now: Date) -> String? {
        PromoRules.readStamped(defaults.string(forKey: Self.softResumeKey), now: now, ttl: PromoRules.resumeTTL).flatMap { PromoRules.validCode($0) ? $0 : nil }
    }
    func saveSoftResume(_ code: String, now: Date) { defaults.set(PromoRules.stamped(code, at: now), forKey: Self.softResumeKey) }
    func clearSoftResume() { defaults.removeObject(forKey: Self.softResumeKey) }
}

/// 이 실행(프로세스) 동안만 — [닫기] 와 팝업 「실행당 1번」(이벤트 전체 화면도 이 한 번에 든다)
@MainActor
enum BannerSession {
    static var hidden: Set<String> = []
    static var popupShown = false
    static func resetForTesting() { hidden = []; popupShown = false }
}

@MainActor
final class HomeBannersModel: ObservableObject {
    /// 아래 판으로 뜨는 팝업(text·image_cta)
    @Published private(set) var popup: HomeBanner?
    @Published private(set) var card: HomeBanner?
    @Published private(set) var popupOpen = false
    /// 전체 화면으로 뜰 이벤트 팝업(home_popup 의 event_quiz) — 후보
    @Published private(set) var eventPopup: HomeBanner?
    /// 전체 화면이 떠 있는가
    @Published private(set) var eventOpen = false
    /// 전체 화면에 그리는 이벤트 — 닫은 뒤에도 남겨 둔다(내려가는 동안 빈 화면이 보이지 않게)
    @Published private(set) var shownEvent: HomeBanner?
    /// 로그인 뒤 「이어서 받기」를 확인하는 중 — 그동안 닉네임 창이 먼저 뜨지 않게
    @Published private(set) var resuming = false
    /// 이벤트 code 마다 퀴즈·받기 화면 상태(전체 화면과 카드가 같은 상태를 본다)
    @Published private(set) var events: [String: PromoEventUi] = [:]
    /// 로그인 뒤 「이어서 받기」 대상이 아니었다 — 한 번 보이는 안내(안드로이드 HomeBannersState.resumeNotice · ResumeNotice 판)
    @Published private(set) var resumeNotice: String?

    private var popups: [HomeBanner] = []
    /// 마지막 읽기에서 팝업 목록을 받았는가 — 못 받았으면 「대상이 아니에요」로 오판하지 않는다(안드로이드 popupFetched)
    private var popupFetched = false
    private var cards: [HomeBanner] = []
    /// 저장된 정답 표로 자동 적용을 한 번 해 본 code — 실패하면 「다시 시도」로만
    private var autoTried: Set<String> = []
    /// 로그인 뒤 다시 열 이벤트 — 여는 사이에 배너를 다시 읽어도(홈 복귀 OnReturn) 후보가 지워지지 않게 붙잡아 둔다
    private var resumeBanner: HomeBanner?
    private let store: BannerStore
    private let get: (String) async -> ApiResult
    private let post: (String, [String: Any]) async -> ApiResult
    private let device: PromoDevice
    private let refreshAccount: @MainActor () async -> Void
    private let now: () -> Date

    init(store: BannerStore = DefaultsBannerStore(),
         get: @escaping (String) async -> ApiResult = { await ApiClient.shared.get($0) },
         post: @escaping (String, [String: Any]) async -> ApiResult = { await ApiClient.shared.postJSON($0, $1) },
         device: PromoDevice = SystemPromoDevice(),
         refreshAccount: @escaping @MainActor () async -> Void = { await AuthModel.shared.refresh() },
         now: @escaping () -> Date = { Date() }) {
        self.store = store
        self.get = get
        self.post = post
        self.device = device
        self.refreshAccount = refreshAccount
        self.now = now
    }

    /// 두 자리를 함께 읽는다. 실패한 자리는 지난 목록을 둔다 — 배너가 홈을 망가뜨리지 않는다(계약: 실패는 아무것도 그리지 않는다)
    func load() async {
        let get = self.get
        async let p = get(BannerRules.path(BannerRules.popup))
        async let c = get(BannerRules.path(BannerRules.card))
        let (pr, cr) = await (p, c)
        let gotPopups = Self.banners(pr)
        if let list = gotPopups { popups = list }
        popupFetched = gotPopups != nil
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
        let claimed = store.claimedCodes()
        let seen = store.popupSeen()
        if !popupOpen {
            popup = BannerRules.pick(popups.filter { $0.template != BannerRules.eventTemplate }, placement: BannerRules.popup,
                                     forever: forever, session: session, popupSeen: seen)
        }
        if !eventOpen {
            eventPopup = resumeBanner ?? BannerRules.pick(popups.filter { $0.template == BannerRules.eventTemplate }, placement: BannerRules.popup,
                                          forever: forever, session: session, popupSeen: seen, claimed: claimed)
        }
        card = BannerRules.pick(cards, placement: BannerRules.card, forever: forever, session: session)
        for e in [eventPopup?.event, card?.event].compactMap({ $0 }) { seedEvent(e) }
    }

    /// 이벤트 화면 상태를 처음 만든다 — 서버가 받았다고 하면 받은 화면, 이 기기에 정답 표가 남아 있으면 정답 화면(곧 자동 적용)
    private func seedEvent(_ e: HomeBannerEvent) {
        let cur = events[e.code]
        if let c = e.claimed, cur?.phase != .claimed {
            events[e.code] = PromoEventUi(phase: .claimed, label: c.label.isEmpty ? PromoRules.defaultLabel : c.label, endsAt: c.endsAt)
        } else if cur == nil {
            if let t = store.ticket(e.code, now: now()) { events[e.code] = PromoEventUi(phase: .correct, ticket: t) }
            else { events[e.code] = PromoEventUi() }
        }
    }

    /// 팝업을 연다 — 이 기기에서 그 배너(id·버전)는 처음 한 번만, 실행당 한 번. 화면이 조건(환영 안내가 닫힘)을 본 뒤 부른다.
    /// 연 순간 「보였음」을 남긴다 — 닫기 전에 앱이 꺼져도 다시 뜨지 않는다. 같은 배너는 카드로 남는다.
    func openPopup() {
        guard let p = popup, !popupOpen, !eventOpen, !BannerSession.popupShown else { return }
        if store.popupSeen().contains(BannerRules.key(p)) { recompute(); return }
        BannerSession.popupShown = true
        store.addPopupSeen(BannerRules.key(p))
        popupOpen = true
    }

    /// 전체 화면 이벤트를 열 차례인가 — 화면이 닉네임 창을 미룰지 정할 때 본다
    func eventWaiting(loggedIn: Bool) -> Bool {
        guard let b = eventPopup, !eventOpen, !BannerSession.popupShown else { return false }
        return PromoRules.fullScreenTarget(b, loggedIn: loggedIn, claimed: store.claimedCodes())
    }

    /// 전체 화면 이벤트를 연다(§11-2 ①) — 환영 안내보다 먼저. 처음 한 번·실행당 한 번은 다른 팝업과 같다.
    /// 받은 이벤트·로그인했는데 받을 수 없는 이벤트는 열지 않는다(카드에 이유가 남는다).
    func openEvent(loggedIn: Bool) {
        guard let b = eventPopup, !eventOpen, !popupOpen, !BannerSession.popupShown else { return }
        guard PromoRules.fullScreenTarget(b, loggedIn: loggedIn, claimed: store.claimedCodes()),
              !store.popupSeen().contains(BannerRules.key(b)) else { return }
        BannerSession.popupShown = true
        store.addPopupSeen(BannerRules.key(b))
        // 손님에게 열린 순간 조용한 표 — 「나중에」로 닫고 다른 길로 가입해도 돌아와 한 번 더 연다(12-18 안드로이드 실측과 같은 구조)
        if !loggedIn, let code = b.event?.code, PromoRules.validCode(code) { store.saveSoftResume(code, now: now()) }
        shownEvent = b
        eventOpen = true
    }

    /// 「나중에」·「시작하기」·바깥으로 닫기 — 이번 실행만 숨긴다. 홈 카드는 그대로 남는다
    func closeEvent() {
        guard let b = eventPopup else { eventOpen = false; return }
        BannerSession.hidden.insert(BannerRules.sessionKey(BannerRules.popup, b))
        eventOpen = false
        eventPopup = nil
        recompute()
    }

    /// 손님의 「가입하고 한 달 무료 받기」 — 이어서 받기 표(30분)를 남긴다. 로그인 화면으로 가는 것은 화면이 한다
    func startSignup(code: String) {
        guard PromoRules.validCode(code) else { return }
        store.saveResume(code, now: now())
        if eventOpen { closeEvent() }
    }

    /// 로그인 뒤(§11-2 ③) — 이어서 받기 표가 있으면 배너를 다시 읽고, 같은 code 의 팝업 이벤트가 오면 다시 열 준비를 한다.
    /// 한 번 보인 팝업·이번 실행에 닫은 것이어도 연다. 안 오면 표만 지운다. 열 것이 있으면 true(화면이 openResumed 를 부른다)
    func prepareResume() async -> Bool {
        let hard = store.resumeCode(now: now())
        // 가입 단추를 누른 표가 먼저, 없으면 조용한 표(12-18) — 조용한 표는 받을 수 있는 이벤트일 때만 연다
        guard let code = hard ?? store.softResumeCode(now: now()) else { store.clearResume(); store.clearSoftResume(); return false }
        resuming = true
        await load()
        store.clearResume(); store.clearSoftResume()
        let target = PromoRules.resumeTarget(popups, code: code, claimed: store.claimedCodes())
        // 「가입하고 한 달 무료 받기」·「로그인하고 받기」를 누르고 로그인했는데 같은 이벤트가 오지 않았다(기존 회원·구독 중·이미 받음·이벤트 끝) —
        // 아무 말 없이 끝내지 않고 한 번 안내한다(안드로이드 recompute → NOT_ELIGIBLE_AFTER_LOGIN). 조용한 표·목록을 못 받은 경우는 말하지 않는다
        if hard != nil, target == nil, popupFetched { resumeNotice = PromoRules.notEligibleAfterLogin }
        guard !eventOpen, !popupOpen, let b = target,
              hard != nil || b.event?.claimable == true else { resuming = false; return false }
        resumeBanner = b
        eventPopup = b
        if let e = b.event { seedEvent(e) }
        return true
    }

    /// 「이벤트 안내」 판을 닫는다(「확인」)
    func clearResumeNotice() { resumeNotice = nil }

    /// prepareResume 가 고른 이벤트를 연다 — 로그인했으면 바로 퀴즈(정답 표가 남아 있으면 곧바로 적용)
    func openResumed() {
        defer { resuming = false; resumeBanner = nil }
        guard eventPopup != nil, !eventOpen, !popupOpen else { return }
        BannerSession.popupShown = true
        if let b = eventPopup { store.addPopupSeen(BannerRules.key(b)) }
        shownEvent = eventPopup
        eventOpen = true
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

    /// 카드 자리에 그릴 배너 — 같은 배너가 팝업으로 떠 있는 동안은 비운다(같은 내용이 두 번 보이지 않게).
    /// 이벤트 전체 화면이 떠 있으면 같은 이벤트 카드도 비운다
    var visibleCard: HomeBanner? {
        guard let c = card else { return nil }
        if popupOpen, let p = popup, BannerRules.key(p) == BannerRules.key(c) { return nil }
        if eventOpen, let code = c.event?.code, eventPopup?.event?.code == code { return nil }
        return c
    }

    // MARK: 이벤트 퀴즈·자동 적용(§11-1·§11-2 ④⑤)

    func eventUi(_ code: String) -> PromoEventUi { events[code] ?? PromoEventUi() }

    /// 보기를 고른다 — 정답이면 정답 표를 남기고, 로그인했으면 곧바로 적용(단추 없음). 오답이면 힌트(eliminate)를 받아 둔다
    func answer(_ code: String, choice: Int, loggedIn: Bool) async {
        guard PromoRules.validCode(code), (0..<4).contains(choice) else { return }
        var cur = eventUi(code)
        guard cur.phase == .quiz || cur.phase == .wrong, !cur.removed.contains(choice) else { return }
        cur.phase = .checking; cur.selected = choice; cur.message = nil; cur.code = nil; cur.retryable = false
        events[code] = cur
        let r = await post(PromoRules.answerPath(code), ["choiceIndex": choice])
        let next = PromoRules.afterAnswer(eventUi(code), choice: choice, r)
        events[code] = next
        if next.phase == .correct, let t = next.ticket {
            store.saveTicket(code, t, now: now())
            // 손님은 여기서 멈춘다(「가입하고 한 달 무료 받기」) — 로그인 뒤 autoClaimIfReady 가 이 표로 한 번 적용한다
            if loggedIn { autoTried.insert(code); await claim(code) }
        }
    }

    /// 「힌트 보기」 — 서버가 준 두 보기를 흐리게·누를 수 없게(이 화면 동안 유지)
    func showHint(_ code: String) {
        var cur = eventUi(code)
        guard PromoRules.hintAvailable(cur) else { return }
        cur.removed = PromoRules.mergeRemoved(cur.removed, cur.eliminate)
        events[code] = cur
    }

    /// 저장된 정답 표(재실행·로그인 뒤)로 한 번 자동 적용한다 — 실패하면 「다시 시도」로만
    func autoClaimIfReady(_ code: String, loggedIn: Bool) async {
        let cur = eventUi(code)
        guard loggedIn, cur.phase == .correct, cur.ticket != nil, !cur.retryable, !autoTried.contains(code) else { return }
        autoTried.insert(code)
        await claim(code)
    }

    /// 받기 — DeviceCheck 토큰 둘(조회용·기록용, 매번 새로)과 기기 키를 싣는다. 「다시 시도」도 이 함수(새 토큰으로)
    func claim(_ code: String) async {
        var cur = eventUi(code)
        guard PromoRules.validCode(code), cur.phase == .correct, let ticket = cur.ticket else { return }
        cur.phase = .claiming; cur.message = nil; cur.code = nil; cur.retryable = false
        events[code] = cur
        let key = device.deviceKey()
        let tokens = await device.deviceCheckTokens()
        // 지원 기기인데 토큰을 못 만들었으면 보내지 않는다 — 보내면 서버가 INTEGRITY_REQUIRED(다시 해도 같다는 뜻)로 거절해
        // 「다시 시도」 없는 화면에 멈췄다(2026-12-13 점검). 토큰은 다시 누를 때 새로 만든다
        if tokens == nil && device.deviceCheckSupported() {
            var stop = eventUi(code)
            stop.phase = .correct; stop.message = PromoRules.deviceCheckRetry; stop.code = nil; stop.retryable = true
            events[code] = stop
            return
        }
        let r = await post(PromoRules.claimPath(code), PromoRules.claimBody(ticket: ticket, deviceKey: key, tokens: tokens))
        let next = PromoRules.afterClaim(eventUi(code), r)
        events[code] = next
        switch next.phase {
        case .claimed:
            store.addClaimed(code)
            store.clearTicket(code)
            // 구독 상태(auth.user.plan)를 새로 읽는다 — 홈·설정이 같은 AuthModel 을 본다
            await refreshAccount()
        case .quiz, .blocked:
            store.clearTicket(code)
        default:
            // 로그인이 풀려 있었다 — 다시 로그인하면 이 표로 한 번 더 자동 적용한다
            if next.code == "LOGIN_REQUIRED" { autoTried.remove(code) }
        }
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
                // 12-15 반응 시간: 그림이 오기 전 높이 0 에서 220 으로 커지며 제목·단추를 밀었다 — 16:9 자리를 먼저 잡고 그 안을 채운다
                // (웹 BannerContent 의 object-cover·max-h 와 같은 방식). 못 받으면 예전처럼 자리를 접는다
                AsyncImage(url: url) { phase in
                    Group {
                        if let image = phase.image {
                            Color.clear
                                .aspectRatio(BannerRules.imageAspect, contentMode: .fit)
                                .overlay(image.resizable().scaledToFill())
                                .clipped()
                                .frame(maxWidth: BannerRules.imageMaxWidth)
                        } else if phase.error != nil {
                            Color.clear.frame(height: 0)
                        } else {
                            Color.clear
                                .aspectRatio(BannerRules.imageAspect, contentMode: .fit)
                                .frame(maxWidth: BannerRules.imageMaxWidth)
                        }
                    }
                }
                .frame(maxWidth: .infinity)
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
            // 이벤트의 단추는 퀴즈(PromoEventQuizView)다 — 이동 단추를 함께 두지 않는다(안드로이드 BannerBody)
            if banner.template != BannerRules.eventTemplate, let path = BannerRules.safePath(banner.ctaPath) {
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
    /// 로그인했는가 — 이벤트 카드가 정답 뒤 곧바로 적용할지, 「가입하고 한 달 무료 받기」를 보일지 정한다
    var loggedIn = false
    /// 손님의 「가입하고 한 달 무료 받기」 — 이어서 받기 표를 남기고 로그인 화면으로(HomeView 가 준다)
    var signup: (String) -> Void = { _ in }
    /// 위 자리(쇼츠 아래)에 그리는가 — 위·아래 두 자리 중 맞는 곳 하나에만 그린다
    var top = false

    var body: some View {
        if let b = model.visibleCard, BannerRules.cardOnTop(b) == top {
            VStack(alignment: .leading, spacing: 6) {
                HomeBannerBody(banner: b, go: go)
                if b.template == BannerRules.eventTemplate, let e = b.event {
                    // 카드도 전체 화면과 같은 규칙 — 정답이면 곧바로 적용, 오답이면 힌트(§11-2 ⑥)
                    PromoEventQuizView(model: model, event: e, loggedIn: loggedIn, inCard: true, go: go,
                                       signup: { signup(e.code) }, start: nil)
                        .padding(.top, 4)
                }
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
