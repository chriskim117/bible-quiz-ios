import AuthenticationServices
import SwiftUI

// 계정 칸의 나머지 — 안드로이드 Account.kt(AccountViewModel·AttendanceCard·NicknameSetter·BriefingSection·ProviderLinkButton·LastActiveRow)
// 와 같은 서버 API·같은 문장. 웹 app/account/page.tsx·account-shared.tsx·components/AttendanceTalents 가 원본이다.
// 로그인 시작부(Auth.swift AuthModel.start)는 건드리지 않는다 — 수단 연결은 이 파일의 AccountExtrasModel.startLink 가 따로 한다.

/// lib/auth/nickname-rules.ts 이식 — 기대값 NicknameCases.json(안드로이드 시험과 같은 파일, 웹이 만든다)을 단위 시험이 대조한다
enum Nickname {
    private static let reserved = ["운영자", "관리자", "관리팀", "운영팀", "고객센터", "성경퀴즈노트", "퀴즈노트",
                                   "admin", "administrator", "operator", "official", "staff", "support", "system"]

    /// 앞뒤 공백 제거 + 연속 공백 한 칸으로
    static func normalize(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
    }

    /// 유효하면 nil, 아니면 보여 줄 이유(서버와 같은 문장)
    static func validate(_ raw: String) -> String? {
        let name = normalize(raw)
        let length = name.unicodeScalars.count // JS [...name].length 와 같은 코드 포인트 수
        if length < 2 { return "닉네임은 2글자 이상이어야 해요" }
        if length > 12 { return "닉네임은 12글자까지 쓸 수 있어요" }
        if name.range(of: "^[가-힣ㄱ-ㅎㅏ-ㅣa-zA-Z0-9 ]+$", options: .regularExpression) == nil { return "한글·영문·숫자와 띄어쓰기만 쓸 수 있어요" }
        let flat = name.replacingOccurrences(of: " ", with: "")
        if flat.range(of: "^[0-9]+$", options: .regularExpression) != nil { return "숫자만으로는 정할 수 없어요" }
        if flat.range(of: "[0-9]{7,}", options: .regularExpression) != nil { return "연락처처럼 보이는 숫자는 넣을 수 없어요" }
        let lower = flat.lowercased()
        if reserved.contains(where: { lower.contains($0) }) { return "운영자로 오해될 수 있는 이름이에요" }
        return nil
    }
}

// MARK: 응답 — 서버 app/api/{talents,attendance,briefing,account/privacy,report/unread,auth/nickname,auth/link}

/// GET /api/talents — 남은 한도(remaining)는 「남은 수」다. 화면은 웹처럼 한도-남은 수/한도(쓴 수)를 적는다
struct TalentsReply: Decodable, Equatable {
    struct Remaining: Decodable, Equatable {
        var quiz: Int
        var quizLimit: Int
        var retry: Int
        var retryLimit: Int
        var commentary: Int
        var commentaryLimit: Int
        /// "lifetime" = 무료 평생 맛보기(n/3), "day" = 구독 하루 한도. 옛 서버엔 없다(2026-12-06)
        var commentaryPeriod: String? = nil
    }
    var balance: Int
    var attendedToday: Bool
    var premium: Bool
    /// 달란트가 모이는가 — 2026-12-26 부터 누구나 true. 값이 없던 서버면 구독 여부로 읽는다
    var canEarn: Bool? = nil
    var earns: Bool { canEarn ?? premium }
    var remaining: Remaining
}

/// POST /api/attendance
struct AttendanceReply: Decodable, Equatable {
    var attendedToday: Bool
    var granted: Bool
    var earned: Int
    var balance: Int
}

/// GET /api/briefing — 손님·기록 없음은 briefing: null(lib/briefing BriefingContent)
struct BriefingReply: Decodable, Equatable {
    struct Stats: Decodable, Equatable { var planted = 0; var fruits = 0; var dawn = 0 }
    struct Due: Decodable, Equatable { var verseId: Int; var reference: String }
    struct Suggestion: Decodable, Equatable { var label: String; var href: String }
    struct Briefing: Decodable, Equatable {
        var stats: Stats
        var dueTop: [Due]
        var suggestion: Suggestion?
        enum CodingKeys: String, CodingKey { case stats, dueTop, suggestion }
        init(stats: Stats = Stats(), dueTop: [Due] = [], suggestion: Suggestion? = nil) {
            self.stats = stats; self.dueTop = dueTop; self.suggestion = suggestion
        }
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            stats = try c.decodeIfPresent(Stats.self, forKey: .stats) ?? Stats()
            dueTop = try c.decodeIfPresent([Due].self, forKey: .dueTop) ?? []
            suggestion = try? c.decodeIfPresent(Suggestion.self, forKey: .suggestion)
        }
    }
    var briefing: Briefing?
    enum CodingKeys: String, CodingKey { case briefing }
    init(briefing: Briefing?) { self.briefing = briefing }
    /// 안드로이드처럼 briefing 키가 있어야 한다(없으면 응답이 아니다) — 값이 null 인 것은 「아직 돌아볼 기록이 없어요」
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        guard c.contains(.briefing) else {
            throw DecodingError.keyNotFound(CodingKeys.briefing, .init(codingPath: [], debugDescription: "briefing 없음"))
        }
        briefing = try c.decodeIfPresent(Briefing.self, forKey: .briefing)
    }
}

/// GET·PATCH /api/account/privacy
struct PrivacyReply: Decodable, Equatable { var showLastActive: Bool }

/// POST /api/auth/nickname
struct NicknameReply: Decodable, Equatable {
    var nickname: String
    var nicknameLocked: Bool
}

enum AccountDecode {
    static func talents(_ data: Data) -> TalentsReply? {
        ApiClient.decode(TalentsReply.self, data).flatMap { $0.balance >= 0 ? $0 : nil }
    }
    static func attendance(_ data: Data) -> AttendanceReply? {
        ApiClient.decode(AttendanceReply.self, data).flatMap { $0.balance >= 0 ? $0 : nil }
    }
    static func briefing(_ data: Data) -> BriefingReply? { ApiClient.decode(BriefingReply.self, data) }
    static func privacy(_ data: Data) -> PrivacyReply? { ApiClient.decode(PrivacyReply.self, data) }
    /// GET /api/report/unread {unread} — 음수·숫자 아님은 버린다
    static func unread(_ data: Data) -> Int? {
        guard let n = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["unread"] as? Int, n >= 0 else { return nil }
        return n
    }
    /// 확정 응답이 보낸 이름과 같고 잠겼을 때만 성공으로 본다(안드로이드 setNickname)
    static func nickname(_ data: Data, sent: String) -> NicknameReply? {
        guard let r = ApiClient.decode(NicknameReply.self, data), r.nicknameLocked, r.nickname == sent else { return nil }
        return r
    }
    /// POST /api/auth/app/apple/nonce {nonce} — 서버 lib/auth/apple-nonce 원문(16~128자)
    static func appleNonce(_ data: Data) -> String? {
        guard let n = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["nonce"] as? String, n.count >= 16, n.count <= 128 else { return nil }
        return n
    }
    /// POST /api/auth/link·/api/auth/app/apple/link {url}
    static func linkURL(_ data: Data) -> String? {
        guard let u = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["url"] as? String, !u.isEmpty else { return nil }
        return u
    }
}

// MARK: 로그인 수단 연결 — 안드로이드 NativeAuthFlow.startLink·NativeRouterActivity.link 와 같은 순서

enum AccountLink {
    /// app/account/account-shared.tsx ERROR_MESSAGES(안드로이드 LoginText.ERROR_MESSAGES)
    static let errorMessages: [String: String] = [
        "link_required": "다른 로그인 수단은 아래의 연결 버튼으로 추가해 주세요.",
        "handoff_expired": "링크가 만료됐어요. 다시 로그인해 주세요.",
        "link_expired": "계정 확인이 만료됐거나 현재 회원과 일치하지 않습니다. 기존 로그인 수단으로 다시 확인해 주세요.",
        "login_switch_limit": "짧은 시간에 로그인이 반복됐습니다. 계정 보호를 위해 10분 후 다시 시도해 주세요.",
        "not_configured": "아직 준비 중인 로그인 수단이에요. 조금만 기다려 주세요!",
        "blocked": "이 계정은 이용이 제한되어 로그인할 수 없어요. 이의가 있거나 자동결제 해지가 필요하면 로그인 없이 쓰는 고객지원(/support)으로 알려 주세요.",
        "oauth_failed": "로그인에 실패했어요. 잠시 후 다시 시도해 주세요.",
        "link_conflict": "그 계정은 이미 다른 사용자에 연결돼 있어요. 계정 복구가 필요하면 로그인 없이도 되는 고객지원(/support)으로 알려주세요.",
        "already_linked": "이미 같은 종류의 계정이 연결돼 있어요.",
    ]
    static func error(_ code: String) -> String { errorMessages[code] ?? "문제가 생겼어요. 다시 시도해 주세요." }

    static let confirmTitle = "로그인 수단 연결"
    static let confirmMessage = "현재 회원에 본인의 다른 로그인 수단을 연결합니다. 기록과 구독을 함께 사용하게 됩니다. 먼저 기존 로그인 수단으로 본인 계정임을 확인한 뒤 새 수단을 인증합니다. 다른 사람의 계정은 연결하지 마세요. 계속하시겠어요?"
    static let intro = "본인의 다른 로그인 수단을 연결하면 같은 회원코드의 기록과 구독을 사용할 수 있어요. 기존 수단으로 계정 확인 후 연결합니다."
    static let startFailed = "연결을 시작하지 못했습니다. 다시 시도해 주세요."
    /// Apple 로만 가입한 계정 — 확인할 기존 카카오·구글이 없어 **앱 안 Apple 로그인으로 본인 확인**한다
    /// (서버 POST /api/auth/app/apple/link, 2026-12-07 docs/mobile/APPLE-ONLY-ACCOUNT-PORTABILITY.md 할 일 ①).
    /// 옛 길(/api/auth/link)은 이런 계정을 NO_REAUTH_PROVIDER 로 거절한다 — 1.1.31 까지는 단추 대신 「아직 지원하지 않아요」였다.
    static let appleOnly = "Apple 로 가입한 계정이에요. 연결하기를 누르면 Apple 로 본인 확인을 한 뒤 카카오·구글을 연결해요."
    static let confirmMessageApple = "현재 회원에 본인의 다른 로그인 수단을 연결합니다. 기록과 구독을 함께 사용하게 됩니다. 먼저 이 회원에 연결된 Apple 계정으로 본인임을 확인한 뒤 새 수단을 인증합니다. 다른 사람의 계정은 연결하지 마세요. 계속하시겠어요?"
    static let appleReauthFailed = "Apple 로 본인 확인을 하지 못했어요. 다시 시도해 주세요."

    /// 본인 확인을 Apple 로 받는가 — Apple 만 연결되고 카카오·구글은 아직 없는 계정(그 밖은 옛 길: 기존 카카오·구글로 확인)
    static func reauthByApple(_ linked: MeResponse.Providers?) -> Bool {
        linked?.apple == true && linked?.kakao != true && linked?.google != true
    }
    static func confirmText(for me: MeResponse?) -> String {
        reauthByApple(me?.user?.providers) ? confirmMessageApple : Self.confirmMessage
    }

    static func label(_ provider: String) -> String { provider == "kakao" ? "카카오" : "구글" }
    /// 웹 app/account/page.tsx 의 ?linked= 문장
    static func linkedMessage(_ provider: String) -> String { "\(label(provider)) 계정이 연결됐어요. 어느 쪽으로 로그인해도 같은 기록을 만나요." }

    /// 서버 lib/auth/app-handoff LINK_STATE
    static func isLinkState(_ s: String) -> Bool { s.range(of: "^link_[A-Za-z0-9_-]{43}$", options: .regularExpression) != nil }

    /// /api/auth/link 또는 교환이 준 공급자 인가 URL → 앱이 브라우저로 여는 /api/auth/app/link-start 주소.
    /// 인가 URL 은 카카오·구글의 https 기본 포트 주소이고 state 가 연결 state 일 때만 받는다(안드로이드 NativeAuthFlow.startLink).
    static func startURL(authorize raw: String, origin: URL, challenge: String) -> URL? {
        guard let u = URLComponents(string: raw), u.scheme == "https", u.port == nil || u.port == 443,
              u.user == nil, u.password == nil else { return nil }
        let provider: String
        switch u.host {
        case "accounts.google.com": provider = "google"
        case "kauth.kakao.com": provider = "kakao"
        default: return nil
        }
        guard let state = u.queryItems?.first(where: { $0.name == "state" })?.value, isLinkState(state) else { return nil }
        var c = URLComponents(url: origin.appendingPathComponent("api/auth/app/link-start"), resolvingAgainstBaseURL: false)!
        c.queryItems = [URLQueryItem(name: "provider", value: provider), URLQueryItem(name: "state", value: state),
                        URLQueryItem(name: "app_challenge", value: challenge)]
        return c.url
    }

    enum Outcome: Equatable {
        /// 다음 수단의 인가 URL — 다시 브라우저로 연다
        case next(String)
        case linked(String)
        case failed(String)
    }

    /// 교환(/api/auth/app/redeem)의 path — 서버 continueSocialLink 는 끝났으면 `…/login?linked=kakao`(절대 주소),
    /// 다음 재인증이 남았으면 공급자 인가 URL, 실패면 `…/login?error=…` 를 준다.
    static func outcome(_ path: String) -> Outcome {
        guard let c = URLComponents(string: path) else { return .failed("oauth_failed") }
        if c.scheme == "https", c.host == "accounts.google.com" || c.host == "kauth.kakao.com" { return .next(path) }
        let q = Dictionary((c.queryItems ?? []).map { ($0.name, $0.value ?? "") }, uniquingKeysWith: { a, _ in a })
        if let e = q["error"] { return .failed(e) }
        if let p = q["linked"], p == "kakao" || p == "google" { return .linked(p) }
        return .failed("oauth_failed")
    }
}

/// 웹 lib/constants.ts TALENT_NOTICE (안드로이드 Account.kt TalentCopy 와 같은 문장)
enum TalentCopy {
    /// 달란트는 꾸미기 전용(2026-12-09)
    static var notice: String { bqCopy("달란트로 초장·다시 세운 돌·절기 정원을 꾸며요 · 현금이나 유료 기능에는 쓸 수 없어요") }
    /// 초장 안내 뒤에 붙는 말 — 누구나 모은다(2026-12-26, 안드로이드 FOR_EVERYONE)
    static var forEveryone: String { bqCopy("달란트는 누구나 무료로 모을 수 있어요") }
    /// 초장 초대 카드 아래 한 줄
    static var inviteReward: String { bqCopy("친구가 링크로 들어오면 나와 친구 모두 +1000, 가입하면 모두 +3000 달란트 (들어온 보상은 하루 5명까지)") }
    /// 초대받은 사람의 환영 안내에 덧붙이는 줄 — 서버 claim 응답 reward 가 계약 금액과 같을 때만(안드로이드 TalentCopy.inviteGiftLine)
    static var inviteGiftVisit: String { bqCopy("초대 선물로 1000 달란트를 받았어요") }
    static var inviteGiftSignup: String { bqCopy("가입 선물로 3000 달란트를 받았어요") }
    static func inviteGiftLine(_ reward: Int?) -> String? {
        switch reward { case 1000?: return inviteGiftVisit; case 3000?: return inviteGiftSignup; default: return nil }
    }
    static func withInviteGift(_ text: String, reward: Int?, sep: String = "\n") -> String {
        guard let line = inviteGiftLine(reward) else { return text }
        return text + sep + line
    }
    static let moreWaysTitle = "더 받는 법"
    static let moreWays = "연속 출석 7일 +300 · 30일 +1500 / 암송 완성 +100 / 모임 첫 글 +30 · 릴레이·골든벨 +50 · 우승 +300 / 여정 완주 +1000 · 절기 완주 +2000"
    static func earnLine(_ t: TalentsReply) -> String {
        t.earns
            ? (t.attendedToday ? bqCopy("오늘 출석으로 50 달란트가 쌓였어요.") : bqCopy("출석하면 50 달란트가 쌓이고 그날이 출석표에 남아요."))
            : (t.attendedToday ? "오늘 출석이 기록에 남았어요 — 기록 화면의 출석표에서 볼 수 있어요." : "출석하면 그날이 기록에 남아요 — 기록 화면의 출석표에서 볼 수 있어요.")
    }
    static func cells(_ r: TalentsReply.Remaining) -> [(String, String)] {
        [("새 퀴즈", "\(r.quizLimit - r.quiz)/\(r.quizLimit)"), ("다시 풀기", "\(r.retryLimit - r.retry)/\(r.retryLimit)"),
         (r.commentaryPeriod == "lifetime" ? "해설 맛보기" : "새 해설", "\(r.commentaryLimit - r.commentary)/\(r.commentaryLimit)")]
    }
}

// MARK: Apple 본인 확인 — 연결 전에 앱 안 Apple 로그인으로 신원 토큰을 받는다(로그인 단추 SignInWithAppleButton 과 같은 요청 설정)

final class AppleReauth: NSObject, ASAuthorizationControllerDelegate, ASAuthorizationControllerPresentationContextProviding {
    enum Result: Equatable { case token(String), code(String), cancelled, failed }

    private var continuation: CheckedContinuation<Result, Never>?
    private var controller: ASAuthorizationController?
    /// 탈퇴 때 — 신원 토큰 대신 일회용 authorizationCode 를 꺼낸다(서버가 Apple 토큰 철회에 쓴다, 2026-12-10)
    private var wantCode = false

    /// 탈퇴 직전 Apple 확인 — 이메일·이름 없이 코드만 받는다
    @MainActor
    func runForCode() async -> Result {
        wantCode = true
        return await withCheckedContinuation { c in
            continuation = c
            let request = ASAuthorizationAppleIDProvider().createRequest()
            request.requestedScopes = []
            let ctl = ASAuthorizationController(authorizationRequests: [request])
            ctl.delegate = self
            ctl.presentationContextProvider = self
            controller = ctl
            ctl.performRequests()
        }
    }

    /// 이메일·이름을 청하지 않는다. nonce 는 서버가 준 원문의 SHA-256 만 Apple 로 — 토큰의 nonce 칸에 그대로 돌아온다
    @MainActor
    func run(nonceHash: String) async -> Result {
        await withCheckedContinuation { c in
            continuation = c
            let request = ASAuthorizationAppleIDProvider().createRequest()
            request.requestedScopes = []
            request.nonce = nonceHash
            let ctl = ASAuthorizationController(authorizationRequests: [request])
            ctl.delegate = self
            ctl.presentationContextProvider = self
            controller = ctl
            ctl.performRequests()
        }
    }

    private func finish(_ r: Result) {
        let c = continuation
        continuation = nil
        controller = nil
        c?.resume(returning: r)
    }

    /// 신원 토큰만 꺼낸다(서버가 서명·대상·만료·nonce 를 검증한다)
    static func result(of authorization: ASAuthorization) -> Result {
        guard let credential = authorization.credential as? ASAuthorizationAppleIDCredential,
              let data = credential.identityToken, let token = String(data: data, encoding: .utf8), !token.isEmpty else { return .failed }
        return .token(token)
    }

    /// 일회용 authorizationCode(5분) — 서버가 Apple 에서 refresh_token 으로 바꿔 곧바로 철회한다
    static func code(of authorization: ASAuthorization) -> Result {
        guard let credential = authorization.credential as? ASAuthorizationAppleIDCredential,
              let data = credential.authorizationCode, let code = String(data: data, encoding: .utf8), !code.isEmpty else { return .failed }
        return .code(code)
    }

    func authorizationController(controller: ASAuthorizationController, didCompleteWithAuthorization authorization: ASAuthorization) {
        finish(wantCode ? Self.code(of: authorization) : Self.result(of: authorization))
    }

    func authorizationController(controller: ASAuthorizationController, didCompleteWithError error: Error) {
        finish((error as? ASAuthorizationError)?.code == .canceled ? .cancelled : .failed)
    }

    func presentationAnchor(for controller: ASAuthorizationController) -> ASPresentationAnchor {
        UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first ?? ASPresentationAnchor()
    }
}

// MARK: 모델

@MainActor
final class AccountExtrasModel: ObservableObject {
    @Published private(set) var talents: TalentsReply?
    /// GET /api/subscription — 「구독」·「내 구독」 칸(AccountSubscription.swift, 안드로이드 AccountState.sub)
    @Published private(set) var sub: AccountSubscriptionReply?
    @Published private(set) var privacy: PrivacyReply?
    @Published private(set) var unread = 0
    @Published private(set) var briefing: BriefingReply?
    @Published private(set) var failed: Set<String> = []
    @Published private(set) var busy: String?
    @Published var notice: String?
    @Published private(set) var attendNotice: String?

    private let api: ApiClient
    /// 불러오기 세대 — 사람이 바뀌었거나 다시 불렀으면 늦게 온 답을 버린다(안드로이드 epoch)
    private var generation = 0
    private var webSession: ASWebAuthenticationSession?
    private var anchorProvider: AnchorProvider?
    private var pendingVerifier: String?
    /// 진행 중인 Apple 본인 확인 — 끝날 때까지 붙잡아 둔다(ASAuthorizationController 의 delegate 는 약한 참조)
    private var appleReauth: AppleReauth?
    let loginOrigin = URL(string: "https://biblequiznote.com")!

    init(api: ApiClient = .shared) { self.api = api }

    func reset() {
        generation += 1
        talents = nil; sub = nil; privacy = nil; briefing = nil; failed = []; busy = nil; notice = nil; attendNotice = nil
    }

    /// 지난번에 이 칸을 받은 사람(자격 쿠키 해시) — 같은 사람이 다시 부르면 지난 값을 둔 채 새로 받는다
    private var loadedOwner: String?
    /// 마지막으로 문의 답변 수를 물은 때 — 진입 때 load 와 문의 줄 onAppear 가 같은 숫자를 두 번 묻지 않게(12-15 반응 시간)
    private var unreadAt: Date?
    static let unreadGap: TimeInterval = 3

    /// 저장본 자리(ScreenSnapshotStore, 주인별) — 계정 화면은 들어올 때마다 새로 만들어져 지난 값이 없다
    static let talentsSnapshotKey = "account-talents"
    static let subSnapshotKey = "account-subscription"
    static let privacySnapshotKey = "account-privacy"

    /// 계정 칸이 보일 때 — 문의 답변 수는 손님도(문의는 로그인 없이 남는다), 나머지는 로그인했을 때만.
    /// 12-15 반응 시간: 진입마다 칸이 비었다 채워지던 것 — 같은 사람이면 지난 값을 두고, 처음이면 지난번 응답(저장본)을 먼저 그린 뒤 늘 서버 값으로 덮는다
    func load(loggedIn: Bool) async {
        let owner = CommentaryStore.owner(origin: api.origin)
        if loggedIn, owner != nil, owner == loadedOwner {
            // 같은 사람 — 지난 값은 두고 다시 받는다. 진행 중이던 일의 늦은 답은 세대로 버린다
            generation += 1
            briefing = nil; failed = []; busy = nil; notice = nil; attendNotice = nil
        } else {
            reset()
        }
        loadedOwner = loggedIn ? owner : nil
        let stamp = generation
        if loggedIn, let owner { showSnapshot(owner) }
        unreadAt = Date()
        async let unreadResult = api.get("/api/report/unread")
        if loggedIn {
            async let t = api.get("/api/talents")
            async let s = api.get("/api/subscription")
            async let p = api.get("/api/account/privacy")
            let (tr, sr, pr) = await (t, s, p)
            guard stamp == generation else { return }
            talents = Self.data(tr).flatMap(AccountDecode.talents)
            sub = Self.data(sr).flatMap(AccountSubscriptionReply.parse)
            privacy = Self.data(pr).flatMap(AccountDecode.privacy)
            if talents == nil { failed.insert("talents") }
            if sub == nil { failed.insert("subscription") }
            if privacy == nil { failed.insert("privacy") }
            if let owner {
                let store = ScreenSnapshotStore.shared
                if talents != nil, let d = Self.data(tr) { store.put(owner: owner, key: Self.talentsSnapshotKey, data: d) }
                if sub != nil, let d = Self.data(sr) { store.put(owner: owner, key: Self.subSnapshotKey, data: d) }
                if privacy != nil, let d = Self.data(pr) { store.put(owner: owner, key: Self.privacySnapshotKey, data: d) }
            }
        }
        let ur = await unreadResult
        guard stamp == generation else { return }
        unread = Self.data(ur).flatMap(AccountDecode.unread) ?? 0
    }

    /// 비어 있는 칸만 지난번 응답으로 채운다 — 기다리는 동안 보일 그림일 뿐, 곧 서버 값으로 덮인다
    private func showSnapshot(_ owner: String) {
        let store = ScreenSnapshotStore.shared
        if talents == nil { talents = store.get(owner: owner, key: Self.talentsSnapshotKey).flatMap(AccountDecode.talents) }
        if sub == nil { sub = store.get(owner: owner, key: Self.subSnapshotKey).flatMap(AccountSubscriptionReply.parse) }
        if privacy == nil { privacy = store.get(owner: owner, key: Self.privacySnapshotKey).flatMap(AccountDecode.privacy) }
    }

    /// 문의 내역에서 돌아왔을 때 — 숫자만 다시. 방금(3초 안) 물었으면 건너뛴다(진입 때 load 가 이미 물었다)
    func refreshUnread() async {
        if let at = unreadAt, Date().timeIntervalSince(at) < Self.unreadGap { return }
        unreadAt = Date()
        let stamp = generation
        let r = await api.get("/api/report/unread")
        guard stamp == generation, let n = Self.data(r).flatMap(AccountDecode.unread) else { return }
        unread = n
    }

    func loadBriefing() async {
        guard busy == nil else { return }
        busy = "briefing"; briefing = nil; failed.remove("briefing")
        let stamp = generation
        let r = await api.get("/api/briefing")
        guard stamp == generation else { return }
        briefing = Self.data(r).flatMap(AccountDecode.briefing)
        if briefing == nil { failed.insert("briefing") }
        busy = nil
    }

    func attend() async {
        guard let t = talents, !t.attendedToday, busy == nil else { return }
        busy = "attend"; attendNotice = nil
        let stamp = generation
        let r = await api.postJSON("/api/attendance", [:])
        guard stamp == generation else { return }
        if let a = Self.data(r).flatMap(AccountDecode.attendance), a.attendedToday {
            talents?.attendedToday = true
            talents?.balance = a.balance
        } else if case .http(429, _) = r {
            attendNotice = "출석 요청이 잠시 제한됐어요. 잠시 후 다시 눌러 주세요."
        } else {
            attendNotice = "출석을 확인하지 못했어요. 연결을 확인하고 다시 눌러 주세요."
        }
        busy = nil
    }

    /// 닉네임 1회 확정 — 화면이 확인 창을 띄운 뒤에만 부른다. 결과를 확인하지 못하면 계정을 다시 읽는다
    func setNickname(_ raw: String, auth: AuthModel) async {
        guard Nickname.validate(raw) == nil, auth.user?.nicknameLocked == false, busy == nil else { return }
        let name = Nickname.normalize(raw)
        busy = "nickname"; notice = nil
        let r = await api.postJSON("/api/auth/nickname", ["nickname": name])
        if Self.data(r).flatMap({ AccountDecode.nickname($0, sent: name) }) == nil {
            notice = CommonApi.message(r, "닉네임 확정 결과를 확인하지 못했어요. 계정을 다시 확인해 주세요.")
        }
        await auth.refresh()
        busy = nil
    }

    /// 「이 이름 그대로 쓰기」 — 서버가 지어 준 지금 이름으로 확정(POST /api/auth/nickname {keep:true}, NicknamePromptRules.keepBody)
    func keepNickname(auth: AuthModel) async {
        guard auth.user?.nicknameLocked == false, busy == nil else { return }
        busy = "nickname"; notice = nil
        let r = await api.postJSON("/api/auth/nickname", NicknamePromptRules.keepBody())
        if Self.data(r).map({ NicknamePromptRules.confirmed($0, sent: nil) }) != true {
            notice = CommonApi.message(r, "닉네임 확정 결과를 확인하지 못했어요. 계정을 다시 확인해 주세요.")
        }
        await auth.refresh()
        busy = nil
    }

    /// 「자동 결제 끄기」 — DELETE /api/subscription 뒤 다시 읽어 꺼졌는지 확인한다(안드로이드 AccountViewModel.autoRenewOff).
    /// 기간이 끝나 재시도만 남은 자동결제(lapsedRetry)도 끈다 — 다음 재시도 청구 전에. 화면이 확인 창을 띄운 뒤에만 부른다
    func autoRenewOff() async {
        let lapsed = sub.map { $0.subscription == nil && $0.lapsedRetry != nil } ?? false
        guard sub?.subscription?.autoRenew == true || lapsed, busy == nil else { return }
        busy = "sub"; notice = nil
        let stamp = generation
        let r = await CommonApi.deleteJSON("/api/subscription", [:], api: api)
        guard stamp == generation else { return }
        guard let d = Self.data(r), ((try? JSONSerialization.jsonObject(with: d) as? [String: Any])?["ok"] as? Bool) == true else {
            notice = CommonApi.message(r, AccountSubscriptionCopy.stopUnknown)
            busy = nil
            await reloadSubscription(stamp)
            return
        }
        let again = await api.get("/api/subscription")
        guard stamp == generation else { return }
        let fresh = Self.data(again).flatMap(AccountSubscriptionReply.parse)
        let confirmed = fresh.map { lapsed ? ($0.lapsedRetry == nil && $0.subscription?.autoRenew != true) : $0.subscription?.autoRenew == false } ?? false
        if let fresh { sub = fresh }
        notice = confirmed ? (lapsed ? AccountSubscriptionCopy.lapsedStopped : AccountSubscriptionCopy.stopped) : AccountSubscriptionCopy.recheckFailed
        busy = nil
    }

    private func reloadSubscription(_ stamp: Int) async {
        let r = await api.get("/api/subscription")
        guard stamp == generation, let fresh = Self.data(r).flatMap(AccountSubscriptionReply.parse) else { return }
        sub = fresh
    }

    func setShowLastActive(_ on: Bool) async {
        guard privacy != nil, busy == nil else { return }
        busy = "privacy"; notice = nil
        let stamp = generation
        let r = await Self.patchJSON(api, "/api/account/privacy", ["showLastActive": on])
        guard stamp == generation else { return }
        if let p = Self.data(r).flatMap(AccountDecode.privacy), p.showLastActive == on {
            privacy = p
            notice = on ? "이제 같은 모임 사람에게 마지막 접속일이 보여요." : "이제 조원 카드에 「비공개」로 보여요. 날짜는 보이지 않아요."
        } else {
            notice = "공개 설정 변경 결과를 확인하지 못했어요. 계정을 다시 확인해 주세요."
            let again = await api.get("/api/account/privacy")
            if stamp == generation { privacy = Self.data(again).flatMap(AccountDecode.privacy) }
        }
        busy = nil
    }

    // MARK: 로그인 수단 연결 — POST /api/auth/link → 브라우저(link-start) → 봉인 코드 → /api/auth/app/redeem, 다음 수단이 남았으면 한 번 더

    func startLink(_ provider: String, auth: AuthModel) async {
        guard ["kakao", "google"].contains(provider), busy == nil, let me = auth.me, let user = me.user else { return }
        let ready = provider == "kakao" ? me.providers?.kakao == true && user.providers?.kakao != true
                                        : me.providers?.google == true && user.providers?.google != true
        guard ready else { return }
        busy = "link"; notice = nil
        if AccountLink.reauthByApple(user.providers) {
            guard me.providers?.apple == true else { notice = AccountLink.error("not_configured"); busy = nil; return }
            await startLinkWithApple(provider, auth: auth)
            return
        }
        let r = await api.postJSON("/api/auth/link", ["provider": provider, "confirm": true])
        guard let url = Self.data(r).flatMap(AccountDecode.linkURL) else {
            notice = CommonApi.message(r, AccountLink.startFailed)
            busy = nil
            return
        }
        await openLink(url, auth: auth)
    }

    /// Apple 로 본인 확인 — 서버 nonce(이 기기 세션·10분·한 번) → 앱 안 Apple 로그인(nonce 는 원문의 SHA-256 만 Apple 로)
    /// → POST /api/auth/app/apple/link 가 토큰을 검증하고 이 회원의 Apple 식별자와 대조한 뒤 **연결할 수단의** 인가 URL 을 준다.
    /// 그다음은 카카오·구글 재인증 뒤와 같다(openLink → link-start → 교환).
    private func startLinkWithApple(_ provider: String, auth: AuthModel) async {
        let nr = await api.postJSON("/api/auth/app/apple/nonce", [:])
        guard let nonce = Self.data(nr).flatMap(AccountDecode.appleNonce) else {
            notice = CommonApi.message(nr, AccountLink.startFailed); busy = nil; return
        }
        let reauth = AppleReauth()
        appleReauth = reauth
        let result = await reauth.run(nonceHash: PKCE.sha256Hex(nonce))
        appleReauth = nil
        let token: String
        switch result {
        case .token(let t): token = t
        case .cancelled: busy = nil; return // 닫았으면 조용히 끝낸다(브라우저를 닫았을 때와 같다)
        case .failed, .code: notice = AccountLink.appleReauthFailed; busy = nil; return
        }
        let r = await api.postJSON("/api/auth/app/apple/link", ["provider": provider, "confirm": true, "identityToken": token, "nonce": nonce])
        guard let url = Self.data(r).flatMap(AccountDecode.linkURL) else {
            notice = CommonApi.message(r, AccountLink.startFailed)
            busy = nil
            return
        }
        await openLink(url, auth: auth)
    }

    private func openLink(_ authorizeURL: String, auth: AuthModel) async {
        let verifier = PKCE.verifier()
        let challenge = PKCE.challenge(verifier)
        guard let start = AccountLink.startURL(authorize: authorizeURL, origin: loginOrigin, challenge: challenge) else {
            notice = AccountLink.error("link_expired"); busy = nil; return
        }
        // 브라우저를 열기 전에 이 앱 세션으로 challenge 를 등록한다(SEC-20261128 ③, 안드로이드 NativeAuthFlow.register). 실패해도 연다
        _ = await AppChallenge.register(challenge, api: api)
        pendingVerifier = verifier
        let session = ASWebAuthenticationSession(url: start, callbackURLScheme: AuthCallback.scheme) { [weak self] url, error in
            Task { @MainActor in await self?.finishLink(url: url, error: error, auth: auth) }
        }
        let anchor = AnchorProvider(UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first ?? ASPresentationAnchor())
        anchorProvider = anchor
        session.presentationContextProvider = anchor
        // 로그인과 같이 — 기기 Safari 에 남은 다른 사람의 공급자 로그인으로 확인되지 않게
        session.prefersEphemeralWebBrowserSession = true
        webSession = session
        if !session.start() { pendingVerifier = nil; webSession = nil; busy = nil; notice = AccountLink.startFailed }
    }

    private func finishLink(url: URL?, error: Error?, auth: AuthModel) async {
        webSession = nil
        let verifier = pendingVerifier
        pendingVerifier = nil
        // 브라우저를 닫았으면 조용히 끝낸다(안드로이드는 계정 화면으로 돌아갈 뿐 문장을 띄우지 않는다)
        if let e = error as? ASWebAuthenticationSessionError, e.code == .canceledLogin { busy = nil; return }
        guard let url, let verifier else { busy = nil; notice = AccountLink.error("oauth_failed"); return }
        switch AuthCallback.parse(url) {
        case .code(let code):
            let r = await api.postJSON("/api/auth/app/redeem", ["code": code, "verifier": verifier])
            let path: String?
            switch r {
            case .ok(_, let data): path = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["path"] as? String
            case .http(_, let err): path = err?.path
            case .network(let m): notice = m; busy = nil; await auth.refresh(); return
            }
            switch AccountLink.outcome(path ?? "/login?error=oauth_failed") {
            case .next(let next):
                await openLink(next, auth: auth)
                return
            case .linked(let p):
                notice = AccountLink.linkedMessage(p)
            case .failed(let e):
                notice = AccountLink.error(e)
            }
            await auth.refresh()
        case .error(let e):
            notice = AccountLink.error(e)
        case .unrelated:
            notice = AccountLink.error("oauth_failed")
        }
        busy = nil
    }

    // MARK: 요청 도우미

    private static func data(_ r: ApiResult) -> Data? {
        if case .ok(_, let d) = r { return d }
        return nil
    }

    /// ApiClient 에 없는 PATCH(CommonApi.deleteJSON 과 같은 모양 — 같은 쿠키 저장소·Origin)
    static func patchJSON(_ api: ApiClient, _ path: String, _ body: [String: Any]) async -> ApiResult {
        await api.ensureSession()
        var req = api.request(path, method: "PATCH")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try? JSONSerialization.data(withJSONObject: body)
        do {
            let (data, response) = try await URLSession.shared.data(for: req)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            if (200..<300).contains(status) { return .ok(status: status, data: data) }
            return .http(status: status, error: try? JSONDecoder().decode(ApiError.self, from: data))
        } catch {
            return .network(message: NetworkMessages.of(error))
        }
    }

}

// MARK: 화면 조각 — AccountSection 이 로그인한 사람에게 붙인다

/// 웹 account-shared NicknameSetter — 앰버 상자, 확정 전에 한 번 더 묻는다(AccountSection 이 확인 창을 띄운다)
struct NicknameSetterView: View {
    let busy: Bool
    let onConfirm: (String) -> Void
    @State private var name = ""

    var body: some View {
        let error = name.isEmpty ? nil : Nickname.validate(name)
        let ready = !busy && !name.isEmpty && error == nil
        VStack(alignment: .leading, spacing: 8) {
            Text("닉네임을 정해주세요").font(.headline).foregroundStyle(Bq.amberFg).accessibilityAddTraits(.isHeader)
            (Text("한 번 정하면 바꿀 수 없어요.").bold()
                + Text(" 랭킹과 모임에 이 이름으로 보여요.\n2~12글자, 한글·영문·숫자와 띄어쓰기만 쓸 수 있어요. 이름·전화번호 같은 개인정보는 넣지 말아주세요."))
                .font(.footnote).foregroundStyle(Bq.amberFg)
            HStack(spacing: 8) {
                TextField("예: 새벽이슬", text: $name)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .padding(.horizontal, 12).frame(minHeight: 44)
                    .background(Bq.card, in: RoundedRectangle(cornerRadius: 12))
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(Bq.line, lineWidth: 1))
                    .disabled(busy)
                    .onChange(of: name) { v in if v.count > 36 { name = String(v.prefix(36)) } }
                    .accessibilityLabel("닉네임")
                    .accessibilityIdentifier("account.nickname.field")
                Button { onConfirm(Nickname.normalize(name)) } label: {
                    Text(busy ? "정하는 중…" : "확정").font(.headline).foregroundStyle(.white)
                        .padding(.horizontal, 16).frame(minHeight: 44)
                        .background(Color(red: 0.96, green: 0.62, blue: 0.04).opacity(ready ? 1 : 0.5), in: RoundedRectangle(cornerRadius: 12))
                }
                .buttonStyle(.plain)
                .disabled(!ready)
                .accessibilityIdentifier("account.nickname.confirm")
            }
            if let error { Text(error).font(.footnote).foregroundStyle(Bq.amberFg) }
        }
        .padding(14)
        .background(Bq.amberBg, in: RoundedRectangle(cornerRadius: 16))
        .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
    }
}

/// components/AttendanceTalents — 「N 달란트」와 출석 단추, 설명, 오늘의 한도
struct AttendanceTalentsView: View {
    let talents: TalentsReply
    let busy: String?
    let error: String?
    let attend: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Label("\(talents.balance.formatted()) 달란트", systemImage: "circle.circle.fill")
                        .font(.headline).foregroundStyle(Bq.amberFg)
                    // lib/talents/attendance-promise earnLine — 적립되는 사람에게만(2026-12-26 부터 누구나)
                    if talents.earns { Text("출석 +50 · 퀴즈 1문제 +10").font(.footnote).foregroundStyle(Bq.muted) }
                }
                Spacer()
                if talents.attendedToday {
                    Text("오늘 출석 완료").font(.subheadline.weight(.semibold)).foregroundStyle(Bq.muted)
                        .padding(.horizontal, 16).frame(minHeight: 44)
                        .background(Bq.softPanel, in: Capsule())
                } else {
                    Button(action: attend) {
                        Text(busy == "attend" ? "출석 중..." : (talents.earns ? "출석 체크 +50" : "출석 체크"))
                            .font(.subheadline.weight(.semibold)).foregroundStyle(Bq.onAccent)
                            .padding(.horizontal, 16).frame(minHeight: 44)
                            .background(Bq.accent, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .disabled(busy != nil)
                    .accessibilityIdentifier("account.attend")
                }
            }
            .accessibilityElement(children: .contain)
            Text(TalentCopy.earnLine(talents)).font(.callout).foregroundStyle(Bq.accent)
            Text(TalentCopy.notice).font(.footnote).foregroundStyle(Bq.muted)
            // 더 받는 법 — 적립 줄처럼 모을 수 있는 사람에게만(안드로이드 AttendanceCard 와 같다)
            if talents.earns {
                Text(TalentCopy.moreWaysTitle).font(.callout.weight(.bold)).foregroundStyle(Bq.accent)
                Text(TalentCopy.moreWays).font(.footnote).foregroundStyle(Bq.muted)
            }
            VStack(alignment: .leading, spacing: 4) {
                ForEach(TalentCopy.cells(talents.remaining), id: \.0) { label, value in
                    HStack {
                        Text(label).foregroundStyle(Bq.muted)
                        Spacer()
                        Text(value).foregroundStyle(Bq.body)
                    }
                    .font(.callout)
                }
                Text("자정(한국 시간)에 모두 다시 채워져요.").font(.footnote).foregroundStyle(Bq.muted).padding(.top, 2)
            }
            .padding(.horizontal, 14).padding(.vertical, 10)
            .background(Bq.softPanel, in: RoundedRectangle(cornerRadius: 16))
            if let error { Text(error).font(.callout).foregroundStyle(Bq.bad) }
        }
        .padding(.vertical, 4)
    }
}

/// components/BriefingCard — 접힌 한 줄, 펼칠 때 불러온다
struct BriefingDisclosure: View {
    @ObservedObject var model: AccountExtrasModel
    @State private var open = false

    var body: some View {
        DisclosureGroup(isExpanded: Binding(get: { open }, set: { v in
            open = v
            if v && model.briefing == nil { Task { await model.loadBriefing() } }
        })) {
            content
        } label: {
            Text("🌅 이번 주 암송 브리핑").font(.body.weight(.semibold)).foregroundStyle(Bq.accent)
        }
        .accessibilityIdentifier("account.briefing")
    }

    @ViewBuilder private var content: some View {
        if model.failed.contains("briefing") {
            Text("브리핑을 불러오지 못했어요. 잠시 후 다시 확인해 주세요.").foregroundStyle(Bq.body)
            Button("닫고 다시 확인하기") { open = false }
        } else if let reply = model.briefing {
            if let b = reply.briefing {
                HStack(spacing: 8) {
                    stat("이번 주 심음", b.stats.planted, "🌱")
                    stat("총 열매", b.stats.fruits, "🍎")
                    stat("새벽 물주기", b.stats.dawn, "🌅")
                }
                if !b.dueTop.isEmpty {
                    Text("💧 잊히기 직전이에요").font(.footnote.weight(.bold)).foregroundStyle(Bq.muted)
                    ForEach(b.dueTop, id: \.verseId) { d in
                        Button { PushRouter.shared.open(url: "/?retry=\(d.verseId)") } label: {
                            HStack {
                                Text(d.reference).foregroundStyle(Bq.body)
                                Spacer()
                                Text("물주기").font(.footnote.weight(.bold)).foregroundStyle(Bq.accent)
                                GoPill()
                            }
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(GoRowButtonStyle())
                    }
                }
                if let sg = b.suggestion {
                    Button("\(sg.label) →") {
                        open = false
                        PushRouter.shared.open(url: sg.href == "/" ? "/?new=1" : sg.href)
                    }
                    .buttonStyle(SecondaryButtonStyle())
                }
            } else {
                Text(bqCopy("아직 돌아볼 기록이 없어요.")).foregroundStyle(Bq.muted)
            }
        } else {
            Text("한 주를 돌아보고 있어요…").font(.footnote).foregroundStyle(Bq.muted).frame(maxWidth: .infinity)
        }
    }

    private func stat(_ label: String, _ value: Int, _ icon: String) -> some View {
        VStack(spacing: 2) {
            Text("\(icon) \(value)").font(.headline).foregroundStyle(Bq.accent)
            Text(label).font(.footnote).foregroundStyle(Bq.muted).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 8)
        .background(Bq.softPanel, in: RoundedRectangle(cornerRadius: 12))
        .accessibilityElement(children: .combine)
    }
}

/// account-shared ProviderButtons(mode="link") — 연결된 것은 「연결됨 ✓」, 아니면 연결 단추
struct ProviderLinkRows: View {
    let me: MeResponse
    let busy: Bool
    let onLink: (String) -> Void

    var body: some View {
        let linked = me.user?.providers
        VStack(alignment: .leading, spacing: 8) {
            Text(AccountLink.intro).font(.footnote).foregroundStyle(Bq.muted)
            if AccountLink.reauthByApple(linked) {
                Text(AccountLink.appleOnly).font(.callout).foregroundStyle(Bq.muted).accessibilityIdentifier("account.link.appleOnly")
            }
            ForEach(["kakao", "google"], id: \.self) { provider in
                let isLinked = provider == "kakao" ? linked?.kakao == true : linked?.google == true
                let ready = provider == "kakao" ? me.providers?.kakao == true : me.providers?.google == true
                if isLinked {
                    Text("\(AccountLink.label(provider)) 연결됨 ✓").font(.callout.weight(.medium)).foregroundStyle(Bq.muted)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(Bq.softPanel, in: Capsule())
                } else {
                    Button { onLink(provider) } label: {
                        Text(busy ? "계정 확인 준비 중…" : "\(AccountLink.label(provider)) 연결하기")
                            .font(.callout.weight(.bold))
                            .foregroundStyle(provider == "kakao" ? Bq.rgb(0x191919) : Bq.body)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .background(provider == "kakao" ? Bq.rgb(0xFEE500) : Bq.card, in: Capsule())
                            .overlay(Capsule().stroke(provider == "kakao" ? Color.clear : Bq.line, lineWidth: 1))
                            .opacity(ready && !busy ? 1 : 0.5)
                    }
                    .buttonStyle(.plain)
                    .disabled(!ready || busy)
                    .accessibilityIdentifier("account.link.\(provider)")
                }
            }
        }
        .padding(.vertical, 4)
    }
}

/// 스위치 이름 — 무엇을 정하는지(누구에게 무엇이) 이름에서 보이게(12-14 사용자: 「내 정보 공개 설정」에서 찾지 못했다). 안드로이드·웹과 같다
enum LastActiveCopy {
    static let title = "조원에게 마지막 접속일 보이기"
}

/// components/LastActiveToggle — 끄면 조원 카드에 「비공개」
struct LastActiveToggle: View {
    @ObservedObject var model: AccountExtrasModel

    var body: some View {
        let on = model.privacy?.showLastActive
        Toggle(isOn: Binding(get: { on ?? false }, set: { v in Task { await model.setShowLastActive(v) } })) {
            VStack(alignment: .leading, spacing: 2) {
                Text(LastActiveCopy.title).foregroundStyle(Bq.body)
                Text(bqCopy("같은 모임 사람이 내 이름을 누르면 보이는 카드에 마지막 접속일을 적을지 정해요. 끄면 그 줄이 「비공개」로 보여요. 가입일·달란트·푼 문제 수·구독 여부는 그대로 보여요."))
                    .font(.footnote).foregroundStyle(Bq.muted)
                if on == nil { Text("불러오는 중…").font(.footnote).foregroundStyle(Bq.muted) }
                else if model.busy == "privacy" { Text("바꾸는 중…").font(.footnote).foregroundStyle(Bq.muted) }
            }
        }
        .tint(Bq.accent)
        .disabled(on == nil || model.busy != nil)
        .accessibilityIdentifier("account.privacy.lastActive")
    }
}
