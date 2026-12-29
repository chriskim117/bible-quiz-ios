import SwiftUI
import UIKit
import DeviceCheck

// 오픈 이벤트 퀴즈·자동 적용·힌트·이어서 받기 — docs/OPEN-EVENT-BANNERS-LOGIN-DESIGN-20261128.md §11(2026-12-12)이 계약이다.
// 안드로이드 HomeBanners.kt 의 PromoRules·EventUi 를 옮기고, §11 로 바뀐 것(정답 → 곧바로 적용, 오답 → 힌트, 전체 화면, iOS DeviceCheck)을 더했다.
//
// - POST /api/promo-events/{code}/answer {choiceIndex} → {correct:true,ticket} | {correct:false, eliminate?:[a,b]}  (분당 10회, 429 = RATE_LIMITED)
// - POST /api/promo-events/{code}/claim {ticket, platform:"ios", deviceKey, deviceCheckToken, deviceCheckUpdateToken}
//   → {ok:true,label,endsAt} | {error, code}. 서버 error 문장을 그대로 보인다(플랫폼별 문장은 서버가 준다).
// - DeviceCheck 토큰은 한 번만 쓴다(애플) — 조회용·기록용을 각각 새로 만든다. 지원하지 않는 기기(시뮬레이터)는 칸을 빼고 보낸다(서버가 거절 문장을 준다).

/// 이벤트 퀴즈·받기 화면 상태(이벤트 code 마다) — 안드로이드 EventUi + 힌트(eliminate·removed)·「다시 시도」(retryable)
struct PromoEventUi: Equatable {
    enum Phase: Equatable { case quiz, checking, wrong, correct, claiming, claimed, blocked }

    var phase: Phase = .quiz
    var selected: Int?
    var ticket: String?
    /// 서버 문장(error) 그대로 — 없으면 앱 기본 문장
    var message: String?
    /// 거절 코드(code)
    var code: String?
    /// 마지막 오답 응답의 힌트(지울 보기 번호)
    var eliminate: [Int] = []
    /// 「힌트 보기」로 흐리게 한 보기 — 이 화면 동안 유지
    var removed: [Int] = []
    /// 적용이 연결 끊김·서버 사정으로 실패했다 — 「다시 시도」(claim 만 다시)
    var retryable = false
    var label: String?
    var endsAt: String?
    /// 이번 수령에 함께 넣은 달란트(12-18, 서버 응답 talents — 실제 지급값). 0 이면 안내하지 않는다
    var talents: Int = 0
}

/// 정답 응답 — 칸 하나가 망가져도 나머지는 읽는다
struct PromoAnswerReply: Decodable {
    var correct: Bool?
    var ticket: String?
    var eliminate: [Int]?

    enum CodingKeys: String, CodingKey { case correct, ticket, eliminate }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        correct = try? c.decodeIfPresent(Bool.self, forKey: .correct)
        ticket = try? c.decodeIfPresent(String.self, forKey: .ticket)
        eliminate = try? c.decodeIfPresent([Int].self, forKey: .eliminate)
    }
}

/// 받기 응답(성공 또는 {error, code})
struct PromoClaimReply: Decodable {
    var ok: Bool?
    var label: String?
    var endsAt: String?
    var error: String?
    var code: String?
    var talents: Int?

    enum CodingKeys: String, CodingKey { case ok, label, endsAt, error, code, talents }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        ok = try? c.decodeIfPresent(Bool.self, forKey: .ok)
        label = try? c.decodeIfPresent(String.self, forKey: .label)
        endsAt = try? c.decodeIfPresent(String.self, forKey: .endsAt)
        error = try? c.decodeIfPresent(String.self, forKey: .error)
        code = try? c.decodeIfPresent(String.self, forKey: .code)
        talents = try? c.decodeIfPresent(Int.self, forKey: .talents)
    }
}

/// DeviceCheck 토큰 둘 — 조회용(query_two_bits)·기록용(update_two_bits). 각각 base64(줄바꿈 없음)
struct PromoDeviceTokens: Equatable {
    let query: String
    let update: String
}

/// 순수 규칙 — PromoEventTests 가 잠근다(문구는 안드로이드 PromoRules 와 같다)
enum PromoRules {
    /// 다시 시도해도 결과가 바뀌지 않는 거절 — 서버 문장만 남긴다(안드로이드 TERMINAL)
    static let terminal: Set<String> = ["NOT_ACTIVE", "NOT_NEW_MEMBER", "ALREADY_SUBSCRIBED", "ALREADY_CLAIMED", "ALREADY_CLAIMED_IDENTITY",
                                        "ALREADY_CLAIMED_DEVICE", "APP_ONLY", "SOLD_OUT", "DEVICE_REQUIRED"]
    static let wrong = "아쉬워요, 다시 골라 보세요."
    static let claimFailed = "지금은 적용하지 못했어요. 잠시 뒤 다시 시도해 주세요."
    /// DeviceCheck 를 지원하는 기기인데 토큰을 못 만들었다(망 순간 끊김·애플 서버 오류) — 받기를 보내지 않고 「다시 시도」(2026-12-13 점검)
    static let deviceCheckRetry = "기기 확인이 잠시 되지 않았어요. 잠시 뒤 다시 시도해 주세요."
    static let answerFailed = "정답을 확인하지 못했어요. 잠시 뒤 다시 골라 주세요."
    static let loginFirst = "로그인하면 고른 정답이 그대로 남아 있어요. 로그인한 뒤 이 카드에서 이어서 적용해 주세요."
    static var linkGuide: String { bqCopy("카카오·구글을 한 계정에 연결해 두세요. 어느 쪽으로 로그인해도 같은 계정이라 기록과 구독이 나뉘지 않아요.") }
    static var notClaimable: String { bqCopy("지금은 이 이벤트를 받을 수 없어요.") }
    static var applying: String { bqCopy("구독권을 적용하고 있어요…") }
    static let checking = "정답을 확인하고 있어요…"
    static var signup: String { bqCopy("가입하고 한 달 무료 받기") }
    /// 손님이 처음 맞힌 바로 뒤 전체 화면 맨 위 한 줄(2026-12-23 광고 대책 — 이미 맞힌 사람에게 「하나만 맞히면」만 보이던 것). 안드로이드 PromoRules.JUST_CORRECT_*
    static let justCorrectTitle = "🎉 방금 첫 문제를 맞혔어요"
    static let justCorrectBody = "가입하면 오늘 맞힌 기록이 그대로 남아요."
    /// 순수 판정(시험용) — 손님이고, 이 기기가 처음 맞혔고, 가입 단추를 보이는 화면일 때만
    static func showJustCorrect(loggedIn: Bool, firstCorrect: Bool, signupShown: Bool) -> Bool { !loggedIn && firstCorrect && signupShown }
    /// 정답 화면의 손님 단추 — 안드로이드 EventQuiz 「로그인하고 받기」(전체 화면 첫 단추 「가입하고 한 달 무료 받기」와 다르다)
    static let loginToClaim = "로그인하고 받기"
    /// 로그인 뒤 「이어서 받기」 대상이 아니었다 — 안드로이드 PromoRules.NOT_ELIGIBLE_AFTER_LOGIN 과 ResumeNotice 판
    static var notEligibleAfterLogin: String { bqCopy("이 계정은 이번 이벤트를 받을 수 없어요. 이벤트가 시작된 뒤 새로 가입했고 구독 중이 아닌 분만, 한 사람에 한 번 받을 수 있어요.") }
    static let resumeNoticeTitle = "이벤트 안내"
    static let resumeNoticeOk = "확인"
    static let later = "나중에"
    static let start = "시작하기"
    static let hint = "힌트 보기"
    static let retry = "다시 시도"
    static let removedValue = "힌트로 지운 보기"
    static var defaultLabel: String { bqCopy("오픈 이벤트 월간") }

    static let ticketTTL: TimeInterval = 10 * 60
    static let resumeTTL: TimeInterval = 30 * 60
    static let claimedCap = 50
    static let platform = "ios"

    /// 사유 코드의 문장 — 서버가 error 를 주지 않았을 때만 쓴다. 무결성 문장은 iOS 에 맞춘 기본값(보통은 서버 문장이 온다, §11-1)
    static var messages: [String: String] { [
        "NOT_ACTIVE": bqCopy("지금은 받을 수 있는 이벤트가 아니에요."),
        "LOGIN_REQUIRED": "로그인하고 받을 수 있어요.",
        "NOT_NEW_MEMBER": bqCopy("이벤트가 시작된 뒤 가입한 분만 받을 수 있어요."),
        "ALREADY_SUBSCRIBED": bqCopy("지금 구독 중이라 받을 수 없어요. 구독 기간이 끝난 뒤 이벤트 기간 안에 다시 받을 수 있어요."),
        "ALREADY_CLAIMED": "이미 받으셨어요.",
        "ALREADY_CLAIMED_IDENTITY": bqCopy("이 로그인 계정으로 이미 받은 기록이 있어요. 이벤트는 한 사람에 한 번이에요."),
        "ALREADY_CLAIMED_DEVICE": bqCopy("이 기기에서 이미 받은 기록이 있어요. 이벤트는 한 사람에 한 번이에요."),
        "APP_ONLY": bqCopy("이벤트는 앱에서만 받을 수 있어요. 앱에서 다시 시도해 주세요."),
        "DEVICE_REQUIRED": "기기를 확인하지 못했어요. 앱을 최신 버전으로 업데이트한 뒤 다시 시도해 주세요.",
        "INTEGRITY_REQUIRED": "기기 확인이 필요해요. App Store 에서 받은 최신 앱으로 다시 시도해 주세요.",
        "INTEGRITY_FAILED": "기기 확인을 통과하지 못했어요. App Store 에서 받은 앱으로 다시 시도해 주세요.",
        "SOLD_OUT": "준비한 수량이 모두 소진됐어요. 관심 가져 주셔서 고마워요.",
        "TICKET_INVALID": "퀴즈를 다시 풀고 받아 주세요.",
        "RATE_LIMITED": "요청이 너무 잦아요. 잠시 후 다시 시도해 주세요.",
    ] }

    static func reasonText(_ code: String?) -> String {
        guard let c = code?.trimmingCharacters(in: .whitespacesAndNewlines), let m = messages[c] else { return notClaimable }
        return m
    }

    private static let codeChars = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_")
    /// 이벤트 code — 영문·숫자·-·_ 1~64자(안드로이드 BannerRules.validCode). 그래서 경로에 그대로 넣는다
    static func validCode(_ code: String?) -> Bool {
        guard let code, (1...64).contains(code.count) else { return false }
        return code.unicodeScalars.allSatisfy { codeChars.contains($0) }
    }
    static func answerPath(_ code: String) -> String { "/api/promo-events/\(code)/answer" }
    static func claimPath(_ code: String) -> String { "/api/promo-events/\(code)/claim" }

    // MARK: 저장 — 「시각(ms)|값」 한 줄

    static func stamped(_ value: String, at: Date) -> String { "\(Int64((at.timeIntervalSince1970 * 1000).rounded(.down)))|\(value)" }

    /// 시각이 [0, ttl) 안이면 값. 시계가 뒤로 가 미래 시각이 된 것도 버린다(안드로이드 ticket 의 in 0 until TTL)
    static func readStamped(_ raw: String?, now: Date, ttl: TimeInterval) -> String? {
        guard let raw, let bar = raw.firstIndex(of: "|"), let ms = Int64(raw[..<bar]) else { return nil }
        let value = String(raw[raw.index(after: bar)...])
        guard !value.isEmpty else { return nil }
        let age = now.timeIntervalSince1970 - Double(ms) / 1000
        return age >= 0 && age < ttl ? value : nil
    }

    // MARK: 전체 화면·이어서 받기

    /// 전체 화면이 첫 단추 「가입하고 한 달 무료 받기」를 보일까 — 손님이고 정답 표가 없고 받지 않았을 때(안드로이드 EventFullscreen).
    /// 정답 표가 남은 손님(정답을 고른 뒤 로그인하지 않고 돌아옴)은 퀴즈 정답 화면과 「로그인하고 받기」를 본다
    static func fullScreenSignup(loggedIn: Bool, ui: PromoEventUi) -> Bool {
        !loggedIn && ui.ticket == nil && ui.phase != .claimed
    }

    /// 전체 화면의 「나중에」 — 가입 단추 화면은 늘, 퀴즈 화면은 받는 중·받은 뒤가 아닐 때(안드로이드 EventFullscreen)
    static func fullScreenLater(loggedIn: Bool, ui: PromoEventUi) -> Bool {
        if fullScreenSignup(loggedIn: loggedIn, ui: ui) { return true }
        return ui.phase != .claimed && ui.phase != .claiming
    }

    /// 정답 화면에서 로그인 안내를 그릴 때 함께 보일 상태 문장 — 같은 말(로그인 필요)은 두 번 그리지 않는다(안드로이드 statusMessage, S7)
    static func loginPromptMessage(_ ui: PromoEventUi) -> String? {
        guard let m = ui.message else { return nil }
        if ui.code == "LOGIN_REQUIRED" || m == loginFirst || m == messages["LOGIN_REQUIRED"] { return nil }
        return m
    }

    /// 전체 화면으로 띄울 이벤트인가(§11-2 ①②④) — 팝업 자리의 event_quiz, 받지 않음(서버·이 기기), 손님이거나 받을 수 있는 회원
    static func fullScreenTarget(_ b: HomeBanner, loggedIn: Bool, claimed: Set<String>) -> Bool {
        guard b.placement == BannerRules.popup, BannerRules.renderable(b, placement: BannerRules.popup),
              let e = b.event, e.claimed == nil, !claimed.contains(e.code) else { return false }
        return !loggedIn || e.claimable
    }

    /// 로그인 뒤 다시 열 이벤트(§11-2 ③) — 이어서 받기 표의 code 와 같은 팝업 이벤트. 한 번 보인 것·이번 실행에 닫은 것이어도 고른다
    static func resumeTarget(_ popups: [HomeBanner], code: String, claimed: Set<String>) -> HomeBanner? {
        guard validCode(code), !claimed.contains(code) else { return nil }
        return popups.first { b in
            b.template == BannerRules.eventTemplate && BannerRules.renderable(b, placement: BannerRules.popup)
                && b.event?.code == code && b.event?.claimed == nil
        }
    }

    // MARK: 힌트

    /// 서버 eliminate — 0~3 안의 서로 다른 번호, 최대 둘
    static func eliminate(_ raw: [Int]?) -> [Int] {
        var out: [Int] = []
        for i in raw ?? [] where (0..<4).contains(i) && !out.contains(i) { out.append(i) }
        return Array(out.prefix(2))
    }

    /// 흐리게 할 보기를 더한다 — 넷을 다 지우지는 않는다
    static func mergeRemoved(_ removed: [Int], _ add: [Int]) -> [Int] {
        var out = removed
        for i in add where !out.contains(i) && out.count < 3 { out.append(i) }
        return out
    }

    /// 「힌트 보기」를 보일까 — 오답 화면이고 아직 흐리게 하지 않은 힌트가 있을 때
    static func hintAvailable(_ ui: PromoEventUi) -> Bool {
        ui.phase == .wrong && ui.eliminate.contains { !ui.removed.contains($0) } && ui.removed.count < 3
    }

    // MARK: 응답 해석

    /// POST answer 결과
    static func afterAnswer(_ ui: PromoEventUi, choice: Int, _ r: ApiResult) -> PromoEventUi {
        var next = ui
        next.retryable = false
        switch r {
        case .ok(_, let data):
            let reply = ApiClient.decode(PromoAnswerReply.self, data)
            if reply?.correct == true, let t = reply?.ticket?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty {
                return PromoEventUi(phase: .correct, selected: choice, ticket: t, removed: ui.removed)
            }
            if reply?.correct == true || reply == nil {
                next.phase = .quiz; next.selected = nil; next.message = answerFailed; next.code = nil
                return next
            }
            next.phase = .wrong; next.selected = choice; next.message = wrong; next.code = nil
            next.eliminate = eliminate(reply?.eliminate)
            return next
        case .http(let status, let err):
            let code = clean(err?.code) ?? (status == 429 ? "RATE_LIMITED" : nil)
            let msg = clean(err?.error)
            if let code, terminal.contains(code) {
                next.phase = .blocked; next.selected = nil; next.ticket = nil; next.message = msg ?? reasonText(code); next.code = code
                return next
            }
            next.phase = .quiz; next.selected = nil; next.message = msg ?? code.flatMap { messages[$0] } ?? answerFailed; next.code = code
            return next
        case .network(let message):
            next.phase = .quiz; next.selected = nil; next.message = message; next.code = nil
            return next
        }
    }

    /// POST claim 결과 — 받음 / 퀴즈로(표 만료) / 막힘(다시 해도 같음) / 정답 화면에 남아 「다시 시도」 또는 로그인 안내
    static func afterClaim(_ ui: PromoEventUi, _ r: ApiResult) -> PromoEventUi {
        switch r {
        case .ok(_, let data):
            let reply = ApiClient.decode(PromoClaimReply.self, data)
            if reply?.ok == true {
                return PromoEventUi(phase: .claimed, label: clean(reply?.label) ?? defaultLabel, endsAt: clean(reply?.endsAt), talents: max(0, reply?.talents ?? 0))
            }
            return claimError(ui, status: 200, message: clean(reply?.error), code: clean(reply?.code))
        case .http(let status, let err):
            return claimError(ui, status: status, message: clean(err?.error), code: clean(err?.code))
        case .network(let message):
            var next = ui
            next.phase = .correct; next.message = message; next.code = nil; next.retryable = true
            return next
        }
    }

    private static func claimError(_ ui: PromoEventUi, status: Int, message: String?, code: String?) -> PromoEventUi {
        let code = code ?? (status == 429 ? "RATE_LIMITED" : status == 401 ? "LOGIN_REQUIRED" : nil)
        let text = message ?? code.flatMap { messages[$0] } ?? claimFailed
        var next = ui
        next.message = text; next.code = code; next.retryable = false
        if code == "TICKET_INVALID" {
            return PromoEventUi(phase: .quiz, message: text, code: code, removed: ui.removed)
        }
        if let code, terminal.contains(code) {
            next.phase = .blocked; next.ticket = nil
            return next
        }
        next.phase = .correct
        // 「다시 시도」는 서버 사정(5xx·503)·잦은 요청만 — 안드로이드 afterClaim 의 retry 와 같다. 기기 확인 거절(INTEGRITY_*)·로그인 풀림은
        // 다시 눌러도 같으니 서버 문장만 둔다(로그인 풀림은 화면이 code 를 보고 로그인 안내를 그린다). 연결 끊김은 위 .network 에서 retryable
        next.retryable = status >= 500 || code == "RATE_LIMITED"
        return next
    }

    private static func clean(_ s: String?) -> String? {
        guard let t = s?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty else { return nil }
        return t
    }

    // MARK: 받기 본문·성공 문장

    /// claim 본문(§11-1) — 기기 키·DeviceCheck 토큰은 있을 때만 싣는다(없으면 서버가 DEVICE_REQUIRED·INTEGRITY_REQUIRED 문장을 준다)
    static func claimBody(ticket: String, deviceKey: String?, tokens: PromoDeviceTokens?) -> [String: Any] {
        var body: [String: Any] = ["ticket": ticket, "platform": platform]
        if let k = deviceKey?.trimmingCharacters(in: .whitespacesAndNewlines), !k.isEmpty { body["deviceKey"] = k }
        if let t = tokens, !t.query.isEmpty, !t.update.isEmpty {
            body["deviceCheckToken"] = t.query
            body["deviceCheckUpdateToken"] = t.update
        }
        return body
    }

    /// iOS 기기 키 — identifierForVendor 의 소문자 UUID(§11-1)
    static func deviceKey(_ id: UUID?) -> String? { id?.uuidString.lowercased() }

    /// 끝나는 날 — 한국 날짜 「M월 D일」. 못 읽으면 nil(날짜 없이 쓴다)
    static func day(_ iso: String?) -> String? {
        guard let d = NicknamePromptCopy.parseDate(iso) else { return nil }
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Asia/Seoul")!
        // 이용 기간이라 연도까지(2026-12-20 사용자 지시)
        let c = cal.dateComponents([.year, .month, .day], from: d)
        guard let y = c.year, let m = c.month, let dd = c.day else { return nil }
        return "\(y)년 \(m)월 \(dd)일"
    }

    /// 수령과 함께 넣은 달란트 안내(12-18, 안드로이드 talentsLine) — 0 이면 nil
    static func talentsLine(_ talents: Int) -> String? {
        guard talents > 0 else { return nil }
        let f = NumberFormatter(); f.numberStyle = .decimal; f.locale = Locale(identifier: "en_US")
        return "달란트 \(f.string(from: NSNumber(value: talents)) ?? String(talents))도 넣어 드렸어요. 정원 꾸미기에 써 보세요."
    }

    /// 받은 문장 — 「오픈 이벤트 월간이 적용됐어요 · 1월 12일까지」(안드로이드 claimedLine, 조사는 받침으로)
    static func claimedLine(label: String, endsAt: String?) -> String {
        let name = label.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? defaultLabel : label
        return CertJosa.with(name, "이") + " 적용됐어요" + (day(endsAt).map { " · \($0)까지" } ?? "")
    }
}

/// 이 기기 확인 수단 — 시험은 바꿔 끼운다
protocol PromoDevice {
    @MainActor func deviceKey() -> String?
    @MainActor func deviceCheckTokens() async -> PromoDeviceTokens?
    /// 이 기기가 DeviceCheck 를 지원하는가 — 지원하는데 토큰을 못 만들었으면 일시 실패라 「다시 시도」를 보인다
    @MainActor func deviceCheckSupported() -> Bool
}

extension PromoDevice {
    @MainActor func deviceCheckSupported() -> Bool { true }
}

/// identifierForVendor + DeviceCheck(DCDevice). DeviceCheck 는 entitlement 가 따로 필요 없다
final class SystemPromoDevice: PromoDevice {
    init() {}

    @MainActor func deviceKey() -> String? { PromoRules.deviceKey(UIDevice.current.identifierForVendor) }

    @MainActor func deviceCheckSupported() -> Bool { DCDevice.current.isSupported }

    /// 지원하지 않으면(시뮬레이터 등) nil — 칸을 빼고 보낸다. 토큰은 한 번만 쓰므로 둘을 각각 새로 만든다
    @MainActor func deviceCheckTokens() async -> PromoDeviceTokens? {
        guard DCDevice.current.isSupported else { return nil }
        guard let query = await Self.token() else { return nil }
        var update = await Self.token()
        if update == query { update = await Self.token() }
        guard let update, update != query else { return nil }
        return PromoDeviceTokens(query: query, update: update)
    }

    /// 주 행위자 밖에서 부른다 — 완료 처리기는 DeviceCheck 가 임의 큐에서 부른다
    private static func token() async -> String? {
        await withCheckedContinuation { (c: CheckedContinuation<String?, Never>) in
            DCDevice.current.generateToken { data, _ in
                c.resume(returning: data.map { $0.base64EncodedString() })
            }
        }
    }
}

// MARK: - 화면

/// 이벤트 퀴즈 — 전체 화면과 홈 카드가 함께 쓴다. 보기 넷 → 정답이면 곧바로 적용(단추 없음), 오답이면 힌트
struct PromoEventQuizView: View {
    @ObservedObject var model: HomeBannersModel
    let event: HomeBannerEvent
    let loggedIn: Bool
    /// 홈 카드 안인가 — 받은 뒤 「내 구독 확인하기」 링크(카드)·「시작하기」(전체 화면)
    var inCard = false
    let go: (String) -> Void
    /// 정답 화면의 「로그인하고 받기」 — 이어서 받기 표 + 로그인 화면
    let signup: () -> Void
    /// 전체 화면의 「시작하기」(닫기) — 카드는 nil
    let start: (() -> Void)?

    private var ui: PromoEventUi { model.eventUi(event.code) }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        // 저장된 정답 표(재실행·로그인 뒤)가 있으면 한 번 곧바로 적용한다
        .task(id: "\(event.code)|\(loggedIn)") {
            await model.autoClaimIfReady(event.code, loggedIn: loggedIn)
        }
    }

    @ViewBuilder
    private var content: some View {
        let ui = self.ui
        switch ui.phase {
        case .claimed:
            claimedView(ui)
        case .blocked:
            // 연결 안내는 받기 성공 화면에서만(B-M3)
            status(ui.message ?? PromoRules.reasonText(ui.code), bold: true)
        default:
            if loggedIn && !event.claimable && ui.phase == .quiz && ui.ticket == nil {
                // 로그인했는데 서버가 받을 수 없다고 했으면 퀴즈를 내지 않고 이유만(손님은 로그인 뒤 판정이 바뀔 수 있어 퀴즈를 둔다)
                Text(PromoRules.reasonText(event.reason)).font(.body).foregroundStyle(Bq.muted)
                    .fixedSize(horizontal: false, vertical: true)
            } else if let quiz = event.quiz {
                quizPanel(quiz)
                if ui.phase == .correct || ui.phase == .claiming {
                    correctView(ui, quiz: quiz)
                } else {
                    choices(ui, quiz: quiz)
                }
            }
        }
    }

    private func quizPanel(_ quiz: PromoQuiz) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            if !quiz.reference.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Text(quiz.reference).font(.footnote).foregroundStyle(Bq.muted)
            }
            Text(quiz.text).font(.body.weight(.bold)).foregroundStyle(Bq.body).fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Bq.softPanel, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    @ViewBuilder
    private func choices(_ ui: PromoEventUi, quiz: PromoQuiz) -> some View {
        ForEach(Array(quiz.choices.enumerated()), id: \.offset) { i, c in
            let removed = ui.removed.contains(i)
            let wrong = ui.phase == .wrong && ui.selected == i
            Button {
                let code = event.code, loggedIn = self.loggedIn
                Task { await model.answer(code, choice: i, loggedIn: loggedIn) }
            } label: {
                Text((wrong ? "✗ " : "") + c)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 12)
            }
            .buttonStyle(SecondaryButtonStyle())
            .disabled(removed || ui.phase == .checking)
            .opacity(removed ? 0.35 : 1)
            .accessibilityValue(removed ? PromoRules.removedValue : (wrong ? "오답" : ""))
            .accessibilityIdentifier("promo.choice.\(i)")
        }
        if ui.phase == .checking {
            status(PromoRules.checking, muted: true)
        }
        if let m = ui.message { status(m) }
        if PromoRules.hintAvailable(ui) {
            Button(PromoRules.hint) { withAnimation { model.showHint(event.code) } }
                .buttonStyle(SecondaryButtonStyle())
                .accessibilityIdentifier("promo.hint")
        }
    }

    @ViewBuilder
    private func correctView(_ ui: PromoEventUi, quiz: PromoQuiz) -> some View {
        let picked = ui.selected.flatMap { quiz.choices.indices.contains($0) ? quiz.choices[$0] : nil }
        status("⭕ 정답이에요! " + (picked.map { "「\($0)」" } ?? ""), bold: true)
        if !loggedIn || ui.code == "LOGIN_REQUIRED" {
            Text(PromoRules.loginFirst).font(.body).foregroundStyle(Bq.muted).fixedSize(horizontal: false, vertical: true)
            // 「로그인하고 받기」 — 이어서 받기 표를 남기고 로그인 화면으로(안드로이드 rememberResume + go("/login"))
            Button(PromoRules.loginToClaim, action: signup)
                .buttonStyle(PrimaryButtonStyle())
                .accessibilityIdentifier("promo.loginToClaim")
            if let m = PromoRules.loginPromptMessage(ui) { status(m) }
        } else if ui.phase == .claiming || (ui.message == nil && !ui.retryable) {
            HStack(spacing: 8) {
                ProgressView()
                Text(PromoRules.applying).font(.body).foregroundStyle(Bq.muted)
            }
            .accessibilityElement(children: .combine)
        } else {
            if let m = ui.message { status(m) }
            if ui.retryable {
                Button(PromoRules.retry) {
                    let code = event.code
                    Task { await model.claim(code) }
                }
                .buttonStyle(PrimaryButtonStyle())
                .accessibilityIdentifier("promo.retry")
            }
        }
    }

    @ViewBuilder
    private func claimedView(_ ui: PromoEventUi) -> some View {
        status("🎉 " + PromoRules.claimedLine(label: ui.label ?? PromoRules.defaultLabel, endsAt: ui.endsAt), bold: true)
        if let t = PromoRules.talentsLine(ui.talents) { status("🪙 " + t, muted: true) }
        if let start {
            Button(PromoRules.start, action: start)
                .buttonStyle(PrimaryButtonStyle())
                .accessibilityIdentifier("promo.start")
        } else if inCard {
            Button(bqCopy("내 구독 확인하기")) { go("/account") }
                .font(.body.weight(.semibold))
                .foregroundStyle(Bq.accentStrong)
                .frame(minHeight: 44)
        }
        // 계정 연결 안내(§4-2) — 받기 성공 화면에서만
        Text(PromoRules.linkGuide).font(.footnote).foregroundStyle(Bq.muted).fixedSize(horizontal: false, vertical: true)
        Button("계정 화면에서 연결하기") { go("/account") }
            .font(.footnote.weight(.semibold))
            .foregroundStyle(Bq.accentStrong)
            .frame(minHeight: 44)
            .accessibilityIdentifier("promo.linkGuide")
    }

    private func status(_ text: String, bold: Bool = false, muted: Bool = false) -> some View {
        Text(text)
            .font(bold ? .body.weight(.bold) : .body)
            .foregroundStyle(muted ? Bq.muted : Bq.body)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// 전체 화면 이벤트(§11-2 ①②④) — 손님은 가입 유도(정답 표가 남은 손님은 정답 화면), 회원은 바로 퀴즈. 「나중에」는 이번 실행만 숨긴다(홈 카드는 남는다)
struct PromoEventFullScreen: View {
    @ObservedObject var model: HomeBannersModel
    let banner: HomeBanner
    let loggedIn: Bool
    let go: (String) -> Void
    let signup: (String) -> Void
    let close: () -> Void

    var body: some View {
        ZStack {
            Bq.page.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if let e = banner.event, PromoRules.showJustCorrect(loggedIn: loggedIn, firstCorrect: FirstRun.shared.correct,
                                                                         signupShown: PromoRules.fullScreenSignup(loggedIn: loggedIn, ui: model.eventUi(e.code))) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(PromoRules.justCorrectTitle).font(.headline).foregroundStyle(Bq.accentStrong)
                            Text(PromoRules.justCorrectBody).font(.subheadline).foregroundStyle(Bq.body)
                        }
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier("promo.justCorrect")
                    }
                    HomeBannerBody(banner: banner, go: go)
                    if let e = banner.event {
                        let ui = model.eventUi(e.code)
                        // 손님(정답 표 없음): 「가입하고 한 달 무료 받기」. 회원·정답 표가 남은 손님: 퀴즈(정답 화면이면 받기 또는 「로그인하고 받기」) — 안드로이드 EventFullscreen
                        if PromoRules.fullScreenSignup(loggedIn: loggedIn, ui: ui) {
                            Button(PromoRules.signup) { signup(e.code) }
                                .buttonStyle(PrimaryButtonStyle())
                                .accessibilityIdentifier("promo.signup")
                        } else {
                            PromoEventQuizView(model: model, event: e, loggedIn: loggedIn, go: go,
                                               signup: { signup(e.code) }, start: close)
                        }
                        if PromoRules.fullScreenLater(loggedIn: loggedIn, ui: ui) {
                            Button(PromoRules.later, action: close)
                                .buttonStyle(SecondaryButtonStyle())
                                .accessibilityIdentifier("promo.later")
                        }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 28)
                .frame(maxWidth: 520)
                .frame(maxWidth: .infinity)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape) { close() }
        .accessibilityIdentifier("promo.fullscreen")
    }
}
