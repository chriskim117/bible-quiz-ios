import SwiftUI

// 퀴즈 화면의 부속 — 안드로이드 1.1.31 과 같은 규칙(NativeRoutes.kt QuizEntry.parse · QuizViewModel Scope · QuizScreen Result ·
// ReciteDrafts.kt · ResultCards.kt AskToListenCard · NativeQuizListen.kt · Copyright.kt). 문장은 안드로이드·웹과 한 글자까지 같게 둔다.

// MARK: - 퀴즈 진입(알림·모임 목표) — NativeRoutes.kt QUIZ_KEYS · QuizEntry.parse, 웹 lib/daily-quiz-entry.ts

extension QuizEntry {
    /// 안드로이드 QuizEntry.DAILY_ERROR · 웹 dailyQuizEntry 의 오류 문장
    static let dailyError = "오늘의 퀴즈 링크를 확인하지 못했어요. 받은 알림을 다시 열어 주세요."

    /// 첫 화면(`/`)에서 이 열쇠 중 하나라도 있으면 퀴즈 진입이다(안드로이드 NativeRoutes.QUIZ_KEYS).
    /// from·back 은 들어온 곳 표시, new 는 오늘의 퀴즈 알림이 붙이는 날짜다.
    static let routeKeys: Set<String> = ["retry", "verse", "mode", "goalBook", "goalChapter", "dailyQuiz", "new", "from", "back"]

    /// 모임 「목표 장에서 풀어 물주기」가 여는 경로(안드로이드 Group.kt ForestSection)
    static func goalPath(bookId: Int, chapter: Int) -> String { "/?goalBook=\(bookId)&goalChapter=\(chapter)" }

    /// 쿼리로 첫 문제를 고른다. 퀴즈 진입이지만 첫 문제를 집지 않으면(모드만·new 만) nil — 평소 출제.
    /// 오늘의 퀴즈(dailyQuiz)는 다른 진입과 섞이거나 모양이 틀리면 다시 풀기로 바꾸지 않고 오류로 알린다.
    static func parse(_ items: [URLQueryItem]) -> QuizEntry? {
        func first(_ key: String) -> String? { items.first(where: { $0.name == key }).map { $0.value ?? "" } }
        func pos(_ key: String) -> Int? {
            guard let raw = first(key), let n = Int(raw), n > 0, n <= Int(Int32.max) else { return nil }
            return n
        }
        let mode = first("mode")
        let dailies = items.filter { $0.name == "dailyQuiz" }
        if !dailies.isEmpty {
            let raw = dailies[0].value ?? ""
            let conflict = ["retry", "verse", "goalBook", "goalChapter"].contains { !(first($0) ?? "").isEmpty }
                || (!(mode ?? "").isEmpty && mode != "quiz")
            guard dailies.count == 1, !conflict, raw.range(of: #"^\d+$"#, options: .regularExpression) != nil,
                  let id = Int(raw), id >= 1, id <= Int(Int32.max) else { return .invalid(message: dailyError) }
            return .daily(verseId: id)
        }
        // 다시 풀기(?retry=, 오답 노트·정원 복습)가 고른 절(?verse=, 새 문제 한도)보다 먼저다(웹 QuizClient·안드로이드 QuizEntry 와 같다)
        if let v = pos("retry") { return .of(verseId: v, recite: mode == "recite") }
        if let v = pos("verse") { return .picked(verseId: v, recite: mode == "recite") }
        if let b = pos("goalBook"), let c = pos("goalChapter") { return .goal(bookId: b, chapter: c) }
        return nil
    }

    /// 입구가 모드를 정하는가(다시 풀기·암송하기). 오늘의 퀴즈·모임 목표는 첫 문제만 집고 그다음은 평소 출제라 모드·범위를 고를 수 있다
    var fixesMode: Bool {
        switch self {
        case .retry, .recite, .picked: return true
        case .daily, .goal, .invalid: return false
        }
    }
}

// MARK: - 출제 범위 — 안드로이드 QuizViewModel Scope · QuizScreen Controls

enum QuizScope: Equatable, Hashable {
    case all
    /// "OT" 구약 · "NT" 신약
    case testament(String)
    case book(id: Int, name: String)

    var label: String {
        switch self {
        case .all: return "전체 성경"
        case .testament(let code): return code == "OT" ? "구약" : "신약"
        case .book(_, let name): return name
        }
    }

    static let booksFailedNotice = "책 목록을 불러오지 못했어요. 전체 성경으로는 풀 수 있어요."
    static let booksRetry = "책 목록 다시 불러오기"
}

enum QuizRequest {
    /// POST /api/quiz 본문 — 안드로이드 QuizViewModel.next 와 같은 갈래. 진입(첫 문제)이 범위보다 먼저다.
    /// resume 은 처음 열 때·진입 없이·빈칸 퀴즈일 때만(직전에 받고 안 푼 문제를 돌려받는다).
    static func body(mode: String, entry: QuizEntry?, scope: QuizScope, resume: Bool) -> [String: Any] {
        var body: [String: Any] = ["mode": mode]
        switch entry {
        case .daily(let id)?: body["dailyVerseId"] = id
        case .retry(let id)?, .recite(let id)?: body["verseId"] = id
        case .picked(let id, _)?: body["pickedVerseId"] = id
        case .goal(let b, let c)?:
            body["bookIds"] = [b]
            body["chapter"] = c
        case .invalid?, nil:
            switch scope {
            case .all: break
            case .testament(let code): body["testament"] = code
            case .book(let id, _): body["bookIds"] = [id]
            }
        }
        if resume && entry == nil && mode == "quiz" { body["resume"] = true }
        return body
    }
}

// MARK: - 결과 문구 — 안드로이드 QuizScreen Result · gardenLine

enum QuizResultCopy {
    /// lib/constants.ts TALENT_NOTICE_FREE
    static let talentNoticeFree = TalentCopy.noticeFree

    static func score(_ score: Int) -> String { "\(score)/100" }

    /// 「+N 달란트 적립 · 보유 N」 또는 「보유 달란트 N」과 무료 안내. 모을 수 없고(무료) 가진 것도 0 이면 nil —
    /// 첫 정답 화면에 「보유 달란트 0」이 먼저 보였다(2026-11-24, 웹 QuizClient 와 같다)
    static func talents(_ t: Talents?) -> (badge: String, notice: String?)? {
        let earned = t?.earned ?? 0
        let balance = t?.balance ?? 0
        if t?.canEarn == false && balance == 0 { return nil }
        let badge = earned > 0 ? "+\(earned) 달란트 적립 · 보유 \(grouped(balance))" : "보유 달란트 \(grouped(balance))"
        return (badge, t?.canEarn == false ? talentNoticeFree : nil)
    }

    /// 세 자리마다 쉼표(안드로이드 "%,d")
    static func grouped(_ n: Int) -> String {
        let digits = String(abs(n))
        var out = ""
        for (i, ch) in digits.enumerated() {
            if i > 0 && (digits.count - i) % 3 == 0 { out.append(",") }
            out.append(ch)
        }
        return (n < 0 ? "-" : "") + out
    }

    /// 웹 결과 화면의 정원 문장과 같다(QuizClient). 이벤트가 없으면 nil
    static func gardenLine(_ g: GradeGarden?) -> (text: String, path: String)? {
        switch g?.event {
        case "planted": return ("🌱 이 말씀이 정원에 심겼어요 · 내일 물 주러 오세요", "/garden")
        case "grown":
            let stage = g?.stage ?? 0
            if stage >= Garden.maxStage { return ("🍎 믿음의 나무에 열매 하나가 맺혔어요! 보러 가기", "/garden#faith-tree") }
            let label = Garden.stageLabels.indices.contains(stage) ? Garden.stageLabels[stage] : ""
            return ("🌿 말씀이 자랐어요 — \(label)", "/garden")
        case "watered": return ("💧 복습했어요 · 정원에서 다음 물주기 시각 확인하기", "/garden")
        case "replant": return ("🌧 성장 단계는 그대로예요 · 정원에서 다시 복습해 보세요", "/garden")
        default: return nil
        }
    }

    /// 「내가 쓴 말씀」은 암송이고 만점이 아닐 때만(안드로이드 Result)
    static func showsTyped(recite: Bool, score: Int, typed: String?) -> Bool {
        recite && score < 100 && !(typed ?? "").isEmpty
    }
}

// MARK: - 결과 화면 자동 낭독 — 안드로이드 NativeQuizListen

enum QuizListen {
    /// 자동 낭독은 정답 900ms·오답 400ms 뒤(웹 VerseAudio)
    static func autoDelayMs(correct: Bool) -> Int { correct ? 900 : 400 }
    static func toggleLabel(on: Bool) -> String { on ? "자동 낭독 끄기" : "자동 낭독 켜기" }
}

/// 결과 화면의 「말씀 듣기」와 자동 낭독 스위치 — 스위치는 설정의 「채점 뒤 자동 낭독」(sound.tts)과 같은 값이다
struct QuizListenControls: View {
    let verseId: Int
    let title: String
    @AppStorage(SoundPrefs.ttsKey) private var automatic = false

    var body: some View {
        VStack(spacing: 4) {
            ListenButton(verseId: verseId, title: title)
            Button(QuizListen.toggleLabel(on: automatic)) {
                automatic.toggle()
                if !automatic, Narrator.shared.current == verseId { Narrator.shared.stop() }
            }
            .font(.callout)
            .foregroundStyle(Bq.accentStrong)
            .frame(minHeight: 44)
            .accessibilityIdentifier("quiz.autoListen")
        }
        .frame(maxWidth: .infinity)
    }
}

// MARK: - 고지 — 안드로이드 Copyright.kt QuizFooter

extension Copyright {
    /// 낭독 음원은 자동 생성 — 퀴즈 바닥과 본문 화면 고지(안드로이드 CopyrightFooter·QuizFooter)
    static let narration = "낭독은 자동 생성된 음성입니다"
}

/// 웹 QuizClient 바닥 — 「역본 · 출판사」, 「낭독은 자동 생성된 음성입니다」, 이용약관 · 개인정보처리방침(안드로이드 QuizFooter).
/// 약정 지정 문구 전문은 읽기 이름으로 둔다(CopyrightFooter 와 같다). 약관은 앱 안 문서(native-legal.json, HelpLegalView)로 연다 — 웹으로 보내지 않는다.
struct QuizFooter: View {
    /// 이용약관(terms)·개인정보처리방침(privacy) — CommonRoute.legalDocuments 의 이름
    static let links: [(label: String, document: String)] = [("이용약관", "terms"), ("개인정보처리방침", "privacy")]
    @State private var legal: LegalDoc?

    struct LegalDoc: Identifiable { let document: String; var id: String { document } }

    private func legalButton(_ link: (label: String, document: String)) -> some View {
        Button(link.label) { legal = LegalDoc(document: link.document) }
            .foregroundStyle(Bq.muted)
            .frame(minHeight: 44)
            .accessibilityIdentifier("quiz.legal.\(link.document)")
    }

    var body: some View {
        VStack(spacing: 4) {
            Text(Copyright.short).accessibilityLabel(Copyright.notice)
            Text(Copyright.narration).accessibilityIdentifier("quiz.narrationNotice")
            HStack(spacing: 6) {
                legalButton(Self.links[0])
                Text("·")
                legalButton(Self.links[1])
            }
        }
        .font(.footnote)
        .foregroundStyle(Bq.muted)
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(.top, 8)
        .sheet(item: $legal) { doc in
            NavigationStack {
                HelpLegalView(document: doc.document)
                    .toolbar { ToolbarItem(placement: .cancellationAction) { Button("닫기") { legal = nil } } }
            }
        }
    }
}

// MARK: - 암송 임시 저장 — 안드로이드 ReciteDrafts.kt · 웹 lib/recitation-draft.ts

/// 키는 「사람|구절」(로그인이면 u:<userCode>, 아니면 guest), 본문 판(verseRevision)이 같을 때만 저절로 채우고
/// 다르거나 모르면 묻는다. 7일이 지나면 버리고, 최신 20개·4,000자까지만 둔다. 이 기기에만 있다.
final class ReciteDrafts {
    struct Stored: Codable, Equatable {
        let text: String
        /// 저장 시각(밀리초)
        let at: Int64
        var rev: String? = nil
    }

    enum Load: Equatable {
        case none
        case found(text: String, at: Int64)
        case stale(text: String, at: Int64, changed: Bool)
    }

    struct Verse: Equatable {
        let bookId: Int
        let chapter: Int
        let verse: Int
        var verseEnd: Int? = nil
        var revision: String? = nil
    }

    static let maxDrafts = 20
    static let maxChars = 4000
    static let ttlMs: Int64 = 7 * 24 * 60 * 60 * 1000
    static let futureSkewMs: Int64 = 5 * 60 * 1000
    static let defaultsKey = "recite.drafts"

    static let shared = ReciteDrafts()

    private let read: () -> String?
    private let write: (String) -> Void
    private let now: () -> Int64

    init(defaults: UserDefaults = .standard, key: String = ReciteDrafts.defaultsKey,
         now: @escaping () -> Int64 = { Int64(Date().timeIntervalSince1970 * 1000) }) {
        read = { defaults.string(forKey: key) }
        write = { defaults.set($0, forKey: key) }
        self.now = now
    }

    /// 안드로이드 String.length 와 같게 UTF-16 단위로 센다
    static func length(_ text: String) -> Int { text.utf16.count }

    func save(user: String?, verse v: Verse, text: String) {
        if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { discard(user: user, verse: v); return }
        if Self.length(text) > Self.maxChars { return }
        var next = prune(readAll())
        next[key(user, v)] = Stored(text: text, at: now(), rev: v.revision)
        writeAll(prune(next))
    }

    func load(user: String?, verse v: Verse) -> Load {
        let all = readAll()
        let pruned = prune(all)
        if pruned.count != all.count { writeAll(pruned) }
        guard let d = pruned[key(user, v)] else { return .none }
        if let rev = v.revision, let saved = d.rev, saved == rev { return .found(text: d.text, at: d.at) }
        return .stale(text: d.text, at: d.at, changed: v.revision != nil && d.rev != nil)
    }

    func discard(user: String?, verse v: Verse) {
        var all = readAll()
        if all.removeValue(forKey: key(user, v)) != nil { writeAll(all) }
    }

    /// 저장 시각을 「3분 전」 같은 말로 — 이 저장소의 시계로 잰다
    func age(_ at: Int64) -> String { Self.describeAge(at: at, now: now()) }

    /// 저장된 개수(시험용)
    var count: Int { readAll().count }

    private func key(_ user: String?, _ v: Verse) -> String {
        let end = (v.verseEnd != nil && v.verseEnd != v.verse) ? "-\(v.verseEnd!)" : ""
        return (user.map { "u:\($0)" } ?? "guest") + "|\(v.bookId):\(v.chapter):\(v.verse)\(end)"
    }

    private func prune(_ all: [String: Stored]) -> [String: Stored] {
        let t = now()
        let kept = all.filter { t - $0.value.at < Self.ttlMs }
            .sorted { $0.value.at > $1.value.at }
            .prefix(Self.maxDrafts)
        return Dictionary(uniqueKeysWithValues: kept.map { ($0.key, $0.value) })
    }

    private func readAll() -> [String: Stored] {
        guard let raw = read(), let data = raw.data(using: .utf8),
              let all = try? JSONDecoder().decode([String: Stored].self, from: data) else { return [:] }
        let t = now()
        return all.filter { Self.length($0.value.text) <= Self.maxChars && $0.value.at > 0 && $0.value.at <= t + Self.futureSkewMs }
    }

    private func writeAll(_ all: [String: Stored]) {
        guard let data = try? JSONEncoder().encode(all), let s = String(data: data, encoding: .utf8) else { return }
        write(s)
    }

    /// lib/recitation-draft.ts describeAge
    static func describeAge(at: Int64, now: Int64) -> String {
        let min = max(0, now - at) / 60000
        if min < 1 { return "방금 전" }
        if min < 60 { return "\(min)분 전" }
        if min < 60 * 24 { return "\(min / 60)시간 전" }
        return "\(min / 60 / 24)일 전"
    }
}

/// 쓰다 만 암송 — 본문 판이 같으면 채우고(restored), 다르거나 모르면 묻는다(offer)
enum DraftNotice: Equatable {
    case restored(age: String)
    case offer(text: String, age: String, stale: Bool)

    var message: String {
        switch self {
        case .restored(let age): return "\(age)에 쓰다 만 내용을 불러왔어요. 이 기기에만 저장돼요."
        case .offer(_, let age, let stale):
            return stale ? "\(age)에 쓰던 내용이 있는데, 그 사이 말씀 본문이 바뀌었어요." : "\(age)에 쓰던 내용이 있어요."
        }
    }

    static let discardLabel = "지우고 새로 쓰기"
}

extension Quiz {
    var draftVerse: ReciteDrafts.Verse {
        ReciteDrafts.Verse(bookId: reference.bookId, chapter: reference.chapter, verse: reference.verse,
                           verseEnd: reference.verseEnd, revision: verseRevision)
    }
}

// MARK: - 암송 결과 「우리 조에 들어봐 달라고 하기」 — 안드로이드 ResultCards.kt AskToListenCard · ResultCardModels.kt AskController

struct RecitationAccess: Equatable {
    var group = false
    var premium = false
    var asked = false
}

struct AskNotified: Decodable, Equatable {
    var sent = 0
    var noPush = 0
    var total = 0

    init(sent: Int = 0, noPush: Int = 0, total: Int = 0) { self.sent = sent; self.noPush = noPush; self.total = total }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        sent = try c.decodeIfPresent(Int.self, forKey: .sent) ?? 0
        noPush = try c.decodeIfPresent(Int.self, forKey: .noPush) ?? 0
        total = try c.decodeIfPresent(Int.self, forKey: .total) ?? 0
    }

    private enum CodingKeys: String, CodingKey { case sent, noPush, total }
}

private struct AskReply: Decodable { var notified: AskNotified? }

struct AskState: Equatable {
    var access: RecitationAccess?
    var accessFailed = false
    var sending = false
    var checking = false
    var asked = false
    var notified: AskNotified?
    var notice: String?
}

enum AskRules {
    static let checkingLine = "암송 부탁 상태를 확인하고 있어요…"
    static let accessFailedLine = "암송 부탁 상태를 확인하지 못했어요."
    static let recheck = "다시 확인"
    static let feedbackLink = "모임에서 받은 피드백 확인하기"
    static let joinFirst = "먼저 모임에 참여해 주세요 · 모임 만들기·참여하기"
    static let premiumOnly = "부탁하기는 구독 회원 기능이에요 · 다른 조원 암송 들어주기는 무료예요"
    static let receiptUnknown = "부탁 접수 상태를 확인하지 못했어요. 다시 확인해 주세요."
    static let notReceived = "부탁이 접수되지 않았어요. 다시 시도해 주세요."
    static let askFailed = "부탁하지 못했어요"

    static func path(attemptId: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-_.*")
        return "/api/recitation?attemptId=" + (attemptId.addingPercentEncoding(withAllowedCharacters: allowed) ?? attemptId)
    }

    /// 응답이 셋(group·premium·asked)을 모두 참/거짓으로 주지 않으면 nil — 불완전한 응답으로는 쓰기가 저장되지 않았다고 단정할 수 없다
    static func access(from data: Data) -> RecitationAccess? {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        func bool(_ key: String) -> Bool? {
            guard let n = obj[key] as? NSNumber, CFGetTypeID(n) == CFBooleanGetTypeID() else { return nil }
            return n.boolValue
        }
        guard let g = bool("group"), let p = bool("premium"), let a = bool("asked") else { return nil }
        return RecitationAccess(group: g, premium: p, asked: a)
    }

    static func askButtonLabel(_ s: AskState) -> String {
        s.checking ? "부탁 상태 확인 중…" : s.sending ? "부탁하는 중…" : "우리 조에 들어봐 달라고 하기"
    }

    static func askedLine(_ n: AskNotified?) -> String {
        guard let n, n.total > 0 else { return "우리 조에 부탁했어요." }
        return "우리 조에 부탁했어요. 조원 \(n.total)명 중 \(n.sent)명에게 알렸어요" + (n.noPush > 0 ? " · \(n.noPush)명은 알림을 켜지 않았어요" : "") + "."
    }

    static func canAsk(_ s: AskState) -> Bool {
        !(s.sending || s.checking || s.accessFailed || s.asked || s.access?.asked == true) && s.access?.group == true && s.access?.premium == true
    }

    /// 부탁 POST 의 결과가 모호한가(네트워크·409·5xx) — 다시 보내지 않고 접수 여부를 읽어 확인한다
    static func ambiguous(_ r: ApiResult) -> Bool {
        switch r {
        case .ok: return false
        case .network: return true
        case .http(let status, _): return status == 409 || status >= 500 || (200..<300).contains(status)
        }
    }

    /// 다시 읽은 접수 상태로 안내 — 모름이면 확인 요청, 접수됐으면 없음, 아니면 다시 시도
    static func noticeAfterRecheck(_ access: RecitationAccess?) -> String? {
        guard let access else { return receiptUnknown }
        return access.asked ? nil : notReceived
    }
}

@MainActor
final class AskToListenModel: ObservableObject {
    @Published private(set) var state = AskState()
    private let api: ApiClient
    private let attemptId: String

    init(attemptId: String, api: ApiClient = .shared) {
        self.attemptId = attemptId
        self.api = api
    }

    private func readAccess(loggedOutIsEmpty: Bool = true) async -> RecitationAccess? {
        let r = await api.get(AskRules.path(attemptId: attemptId))
        switch r {
        case .http(401, _) where loggedOutIsEmpty: return RecitationAccess()
        case .ok(_, let data): return AskRules.access(from: data)
        default: return nil
        }
    }

    func load() async {
        guard !state.sending, !state.checking else { return }
        state.checking = true
        state.accessFailed = false
        let access = await readAccess()
        state.access = access
        state.accessFailed = access == nil
        state.checking = false
        state.asked = state.asked || access?.asked == true
        if access != nil { state.notice = nil }
    }

    func ask() async {
        guard AskRules.canAsk(state) else { return }
        state.sending = true
        state.notice = nil
        let r = await api.postJSON("/api/recitation", ["attemptId": attemptId])
        if case .ok(_, let data) = r {
            state.sending = false
            state.asked = true
            state.notified = ApiClient.decode(AskReply.self, data)?.notified
            return
        }
        if AskRules.ambiguous(r) {
            // 모호한 쓰기는 다시 보내지 않는다 — 접수 여부를 읽는 동안 단추는 바쁜 채로 둔다
            let access = await readAccess(loggedOutIsEmpty: false)
            state.sending = false
            if let access { state.access = access }
            state.accessFailed = access == nil
            state.asked = state.asked || access?.asked == true
            state.notice = AskRules.noticeAfterRecheck(access)
            return
        }
        state.sending = false
        if case .http(_, let err) = r, let m = err?.error, !m.isEmpty { state.notice = m } else { state.notice = AskRules.askFailed }
    }
}

/// 암송 결과 아래 — 부탁은 구독 회원·조원만, 들어주기는 누구나(모임 화면). 웹 QuizClient AskToListen 과 같다.
struct AskToListenCard: View {
    @StateObject private var model: AskToListenModel
    let open: (String) -> Void

    init(attemptId: String, open: @escaping (String) -> Void) {
        _model = StateObject(wrappedValue: AskToListenModel(attemptId: attemptId))
        self.open = open
    }

    var body: some View {
        let s = model.state
        VStack(alignment: .leading, spacing: 6) {
            if s.accessFailed {
                HStack {
                    Text(s.notice ?? AskRules.accessFailedLine).frame(maxWidth: .infinity, alignment: .leading)
                    Button(AskRules.recheck) { Task { await model.load() } }
                        .disabled(s.checking || s.sending)
                }
            } else if let a = s.access {
                if s.asked || a.asked {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(AskRules.askedLine(s.notified))
                        Button(AskRules.feedbackLink) { open("/group?tab=listen") }
                            .foregroundStyle(Bq.accentStrong)
                            .accessibilityIdentifier("quiz.ask.feedback")
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Bq.softPanel, in: RoundedRectangle(cornerRadius: 16))
                } else {
                    Button(AskRules.askButtonLabel(s)) { Task { await model.ask() } }
                        .buttonStyle(SecondaryButtonStyle())
                        .disabled(!AskRules.canAsk(s))
                        .accessibilityIdentifier("quiz.ask")
                    if !a.group {
                        Button(AskRules.joinFirst) { open("/group") }.foregroundStyle(Bq.accentStrong)
                    }
                    if a.group && !a.premium {
                        // 무료 회원 — 무료로 할 수 있는 일(다른 조원 암송 들어주기)로 보낸다
                        Button(AskRules.premiumOnly) { open("/group?tab=listen") }.foregroundStyle(Bq.accentStrong)
                        SubscribeCta(from: "recitation")
                    }
                    if let n = s.notice { Text(n).foregroundStyle(Bq.amberFg) }
                }
            } else {
                Text(AskRules.checkingLine).foregroundStyle(Bq.muted)
            }
        }
        .font(.callout)
        .task { await model.load() }
    }
}

extension GroupText {
    /// 모임 숲의 이번 주 목표 단추(안드로이드 Group.kt ForestSection)
    static let goalQuizLabel = "목표 장에서 풀어 물주기"
}

// MARK: - 암송 힌트 409 — 안드로이드 QuizViewModel.hint · 서버 app/api/quiz/hint

enum ReciteHintRules {
    static let limitCode = "HINT_LIMIT"
    static let retryCode = "RETRY"

    /// 409 의 갈래 — 한도면 닫고 한도 문장, RETRY 면 열어 둔 채 「다시 한 번」, 그 밖(ALREADY_GRADED)은 닫고 「이미 채점한 문제예요.」
    static func conflict(error: String?, limit: Int) -> (closed: Bool, note: String) {
        switch error {
        case limitCode?: return (true, "힌트는 여기까지예요(\(limit)회). 남은 부분은 기억을 더듬어 써 보세요.")
        case retryCode?: return (false, "다시 한 번 눌러 주세요.")
        default: return (true, "이미 채점한 문제예요.")
        }
    }

    /// 힌트 단추 — 안드로이드 ReciteInput 과 같은 문장
    static func buttonLabel(busy: Bool, count: Int, limit: Int) -> String {
        busy ? "힌트 받는 중…" : "다음 어절 힌트 · 한도는 어절 절반 (\(count)/\(limit > 0 ? String(limit) : "?"))"
    }
}

// MARK: - 한도 화면 — 안드로이드 QuizScreen Limit · QUIZ_LIMIT_SUBSCRIBE

enum QuizLimitCopy {
    /// lib/constants.ts PAID_DAILY_QUIZ_LIMIT
    static let paidDailyLimit = 50
    /// 무료 한도에 닿은 사람에게만, 앱 안 결제가 켜졌을 때만(SubscribeCta 가 스스로 숨는다)
    static let subscribeLine = "구독하면 하루 \(paidDailyLimit)구절까지 풀 수 있어요."
    static let gardenAction = "그동안 심은 말씀 정원 둘러보기"

    /// 플랜이 없으면 무료(안드로이드 HomeViewModel free = user?.plan.isNullOrEmpty(), 손님도 무료)
    static func isFree(plan: String?) -> Bool { (plan ?? "").isEmpty }

    static func showsSubscribe(free: Bool?, available: Bool) -> Bool { free == true && available }
}

// MARK: - 답 비교 줄 — 안드로이드 QuizScreen answerLine · Josa.kt(iOS 는 CertJosa 가 같은 규칙)

enum QuizAnswerLine {
    /// 「빈칸 1: 고른 답 → 정답」. 맞힌 빈칸은 「✓ 고른 답」. 고른 답·정답에 빈칸 뒤 조사를 받침에 맞춰 붙인다
    static func line(_ i: Int, _ b: GradedBlank) -> String {
        let suffix = b.suffix ?? ""
        let mine = b.userAnswer ?? ""
        let chosen = mine.isEmpty ? "(고르지 않음)" : CertJosa.with(mine, suffix)
        return "빈칸 \(i + 1): " + (b.correct ? "✓ \(chosen)" : "\(chosen) → \(CertJosa.with(b.stem, suffix))")
    }

    /// 답 비교는 만점이 아닐 때만(웹과 같다)
    static func shows(_ g: Grade) -> Bool { !g.isCorrect || g.score < 100 }
}
