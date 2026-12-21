import SwiftUI

// 성경 탭 응답 모양 — 서버 lib/bible-reader.ts(BookShelfItem·ChapterView)와 안드로이드 BibleModels.kt 를 따른다.
// 모르는 필드는 무시하고, 없어도 되는 필드는 옵셔널로 둔다.

/// GET /api/bible/books 의 권 하나(장 수 포함)
struct BibleShelfBook: Decodable, Identifiable, Hashable {
    let id: Int
    let nameKr: String
    var abbrev: String? = nil
    var order: Int? = nil
    let chapters: Int

    var shortName: String {
        if let a = abbrev, !a.isEmpty { return a }
        return String(nameKr.prefix(1))
    }
}

struct BibleShelf: Decodable, Equatable {
    let testament: String
    let books: [BibleShelfBook]
}

struct BibleFootnote: Decodable, Equatable, Hashable {
    let marker: String
    let text: String
}

/// 성경 원문에 본문이 없는 절의 표기(lib/bible-reader.ts NO_TEXT)
let bibleNoText = "(없음)"

struct BibleVerse: Decodable, Identifiable, Equatable {
    let id: Int
    let verse: Int
    var verseEnd: Int? = nil
    var label: String? = nil
    let text: String
    var heading: String? = nil
    var footnotes: [BibleFootnote]? = nil
    var narratable: Bool? = nil
    /// 퀴즈·암송·선물 가능(웹 isUsableVerse). 옛 서버엔 없으니 기본 참
    var quizzable: Bool? = nil

    var labelText: String { label ?? "\(verse)" }
    /// 이 절에 소리가 있는가 — 안드로이드 Narration.speakable 과 같은 조건
    var speakable: Bool {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return !t.isEmpty && t != bibleNoText && narratable == true
    }
    var canQuiz: Bool { quizzable ?? true }
}

struct BibleChapterView: Decodable, Equatable {
    let book: ChapterBook
    let chapter: Int
    let chapterCount: Int
    var prev: ChapterRef? = nil
    var next: ChapterRef? = nil
    let verses: [BibleVerse]
    var endHeading: String? = nil
}

/// GET /api/features — 서버 기능 스위치. 못 읽으면 전부 꺼짐(안드로이드 Features 와 같다).
/// 다른 화면이 쓰는 스위치(결제 등)는 여기서 읽지 않는다.
struct BibleFeatures: Decodable, Equatable {
    var topics: Bool? = nil
    var listening: Bool? = nil
    var parallel: Bool? = nil
    var journal: Bool? = nil
    var content: Bool? = nil
    var marks: Bool? = nil
    var readingPlan: Bool? = nil

    static let off = BibleFeatures()
    var topicsOn: Bool { topics == true }
    var listeningOn: Bool { listening == true }
    var parallelOn: Bool { parallel == true }
    var journalOn: Bool { journal == true }
    var contentOn: Bool { content == true }
    var marksOn: Bool { marks == true }
    var readingPlanOn: Bool { readingPlan == true }

    /// 앱 공용 스위치(FeatureFlags — 같은 /api/features, 불리언만 읽은 값)에서 — 성경 화면이 /api/features 를 따로 받지 않게(12-15 반응 시간)
    static func from(_ flags: [String: Bool]) -> BibleFeatures {
        BibleFeatures(topics: flags["topics"], listening: flags["listening"], parallel: flags["parallel"], journal: flags["journal"],
                      content: flags["content"], marks: flags["marks"], readingPlan: flags["readingPlan"])
    }
}

struct BibleMeetingRole: Decodable { var role: String? = nil }

// MARK: - 이 기기에만 두는 성경 위치(웹 localStorage bq_bible_last 와 같은 뜻)

struct BibleLastRead: Codable, Equatable {
    let bookId: Int
    let bookName: String
    let chapter: Int
}

enum BiblePrefs {
    private static let lastReadKey = "bible.lastRead"
    private static let narrationKey = "bible.narrationOn"

    static var narrationOn: Bool {
        get { UserDefaults.standard.bool(forKey: narrationKey) }
        set { UserDefaults.standard.set(newValue, forKey: narrationKey) }
    }

    static func lastVerse(bookId: Int, chapter: Int) -> Int? {
        let v = UserDefaults.standard.integer(forKey: "bible.last.\(bookId).\(chapter)")
        return v > 0 ? v : nil
    }

    static func remember(bookId: Int, chapter: Int, verseId: Int) {
        UserDefaults.standard.set(verseId, forKey: "bible.last.\(bookId).\(chapter)")
    }

    static func lastRead() -> BibleLastRead? {
        guard let data = UserDefaults.standard.data(forKey: lastReadKey) else { return nil }
        return try? JSONDecoder().decode(BibleLastRead.self, from: data)
    }

    static func rememberChapter(bookId: Int, bookName: String, chapter: Int) {
        if let data = try? JSONEncoder().encode(BibleLastRead(bookId: bookId, bookName: bookName, chapter: chapter)) {
            UserDefaults.standard.set(data, forKey: lastReadKey)
        }
    }
}

// MARK: - 성경 안의 경로 (안드로이드 NativeRoutes 의 /bible 아래)

enum BibleRoute: Hashable {
    case book(Int)
    case chapter(ChapterRef)
    case marks
    case plan
    case topics
    case qt(String?)
    case parallel(editionId: String, bookId: Int, chapter: Int)

    /// 성경 경로면 쌓을 화면 목록(빈 목록은 성경 첫 화면), 아니면 nil.
    /// "/bible/43/3" → [.chapter], "/bible/43" → [.book], "/bible/marks" → [.marks]
    static func parse(_ raw: String) -> [BibleRoute]? {
        guard let comps = URLComponents(string: raw) else { return nil }
        let path = comps.path
        let parts = path.split(separator: "/").map(String.init)
        guard parts.first == "bible" else { return nil }
        if parts.count == 1 { return [] }
        let query = Dictionary((comps.queryItems ?? []).map { ($0.name, $0.value ?? "") }, uniquingKeysWith: { a, _ in a })
        switch parts[1] {
        case "marks": return parts.count == 2 ? [.marks] : nil
        case "plan": return parts.count == 2 ? [.plan] : nil
        case "topics": return parts.count == 2 ? [.topics] : nil
        case "qt":
            if parts.count == 2 { return [.qt(nil)] }
            return parts.count == 3 ? [.qt(parts[2])] : nil
        case "parallel":
            guard parts.count == 2, let e = query["editionId"], !e.isEmpty, e.count <= 100,
                  let b = Int(query["bookId"] ?? ""), (1...66).contains(b),
                  let c = Int(query["chapter"] ?? ""), (1...150).contains(c) else { return nil }
            return [.parallel(editionId: e, bookId: b, chapter: c)]
        default:
            guard let b = Int(parts[1]), (1...66).contains(b), parts[1].count <= 3 else { return nil }
            if parts.count == 2 { return [.book(b)] }
            guard parts.count == 3, let c = Int(parts[2]), (1...150).contains(c), parts[2].count <= 3 else { return nil }
            return [.chapter(ChapterRef(bookId: b, chapter: c))]
        }
    }
}

/// 위젯·외부 링크로 들어온 주소를 앱 경로로 — biblequiznote://open/bible/43/3 → "/bible/43/3".
/// 앱 호스트 주소(https://play.biblequiznote.com/bible/43/3)도 같은 경로로 바꾼다(유니버설 링크용).
enum BibleDeepLink {
    static let scheme = "biblequiznote"

    static func path(from url: URL) -> String? {
        if url.scheme == scheme {
            guard url.host == "open" else { return nil }
            return url.path.isEmpty ? "/" : url.path
        }
        if url.scheme == "https", let host = url.host, host == "biblequiznote.com" || host.hasSuffix(".biblequiznote.com") {
            var p = url.path.isEmpty ? "/" : url.path
            if let q = url.query, !q.isEmpty { p += "?" + q }
            return p
        }
        return nil
    }
}

/// 성경 화면들이 서로 오가는 길. go("/bible/…") 는 성경 탭 안에서, 그 밖의 경로는 앱(리드가 연결한 openPath)이 연다.
struct BibleNavigator {
    var go: (String) -> Void = { _ in }
    /// 성경 밖 경로(/?verse=, /account/journal, /library…)를 열 수 있는가 — 없으면 그 링크를 두지 않는다
    var canOpenOutside = false
}

private struct BibleNavigatorKey: EnvironmentKey {
    static let defaultValue = BibleNavigator()
}

extension EnvironmentValues {
    var bibleNav: BibleNavigator {
        get { self[BibleNavigatorKey.self] }
        set { self[BibleNavigatorKey.self] = newValue }
    }
}

// MARK: - 권 찾기 (lib/book-search.ts · 안드로이드 BookSearch 이식)

/// 초성·숫자(1·2·3→일·이·삼)·순위(이름 앞머리 > 약칭 > 초성 > 가운데)
enum BibleBookSearch {
    static let chosung: [Character] = Array("ㄱㄲㄴㄷㄸㄹㅁㅂㅃㅅㅆㅇㅈㅉㅊㅋㅌㅍㅎ")

    static func chosungOf(_ text: String) -> String {
        var out = ""
        for ch in text {
            let scalars = ch.unicodeScalars
            if scalars.count == 1, let v = scalars.first?.value, v >= 0xAC00, v <= 0xD7A3 {
                out.append(chosung[Int((v - 0xAC00) / 588)])
            } else {
                out.append(ch)
            }
        }
        return out
    }

    private static func rank(name: String, abbrev: String, form: String, isChosung: Bool) -> Int? {
        if name.hasPrefix(form) { return 0 }
        if !abbrev.isEmpty && abbrev.hasPrefix(form) { return 1 }
        if isChosung && chosungOf(name).hasPrefix(form) { return 2 }
        if name.contains(form) { return 3 }
        return nil
    }

    static func search(_ books: [BibleShelfBook], _ query: String, limit: Int = 12) -> [BibleShelfBook] {
        let q = query.replacingOccurrences(of: "\\s+", with: "", options: .regularExpression)
        if q.isEmpty { return [] }
        let digits = q.replacingOccurrences(of: "1", with: "일").replacingOccurrences(of: "2", with: "이").replacingOccurrences(of: "3", with: "삼")
        let forms = digits == q ? [q] : [q, digits]
        let isChosung = q.allSatisfy { chosung.contains($0) }
        var hits: [(book: BibleShelfBook, rank: Int, order: Int)] = []
        for (order, b) in books.enumerated() {
            let ranks = forms.compactMap { rank(name: b.nameKr, abbrev: b.abbrev ?? "", form: $0, isChosung: isChosung) }
            if let best = ranks.min() { hits.append((b, best, order)) }
        }
        hits.sort { $0.rank != $1.rank ? $0.rank < $1.rank : $0.order < $1.order }
        return Array(hits.prefix(limit).map { $0.book })
    }
}

// MARK: - 형광펜 (lib/marks.ts MARK_COLORS 와 같은 목록·문구)

enum BibleMarkColor {
    static let all = ["yellow", "green", "blue"]
    static let labels = ["yellow": "노랑", "green": "초록", "blue": "파랑"]
    static let clear = "표시 지우기"
    static let title = "🖍 내 표시"

    static func label(_ c: String) -> String { labels[c] ?? c }

    private static func alphaDynamic(light: UInt32, dark: UInt32, darkAlpha: CGFloat) -> Color {
        Color(UIColor { trait in
            let isDark = trait.userInterfaceStyle == .dark
            let hex = isDark ? dark : light
            return UIColor(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                           blue: CGFloat(hex & 0xFF) / 255, alpha: isDark ? darkAlpha : 1)
        })
    }

    /// 칠한 절 배경 — 웹 bg-*-100(라이트)·bg-*-900/40(다크)
    static func row(_ c: String) -> Color {
        switch c {
        case "green": return alphaDynamic(light: 0xD1FAE5, dark: 0x064E3B, darkAlpha: 0.4)
        case "blue": return alphaDynamic(light: 0xE0F2FE, dark: 0x0C4A6E, darkAlpha: 0.4)
        default: return alphaDynamic(light: 0xFEF9C3, dark: 0x713F12, darkAlpha: 0.4)
        }
    }

    static func dot(_ c: String) -> Color {
        switch c {
        case "green": return Bq.rgb(0x6EE7B7)
        case "blue": return Bq.rgb(0x7DD3FC)
        default: return Bq.rgb(0xFDE047)
        }
    }
}

// MARK: - 절에서 바로 (웹 components/bible/verse-actions.ts 와 같은 문구·주소)

enum BibleVerseActions {
    static let memorize = "🌱 이 절 외우기 · 맞히면 정원에 심겨요"
    static let journal = "📝 이 절로 묵상 기록"

    // 2026-12-01 말씀 순환 2-1 뒤로 절 링크 줄은 구절 카드 하나를 연다 — 외우기·묵상·선물은 카드 안에 있다.
    // 위 두 문구는 내 표시(BibleMarks)에 남는다(안드로이드 BibleScreens.kt VERSE_ACTION_* 와 같다).

    /// 고른 절 아래 링크 줄 한 칸 — 구절 카드 열기 또는 주소로 가기
    enum RowLink: Equatable {
        case card
        case open(String)
    }

    /// 안드로이드 BibleScreens.kt VerseRow — 「이 구절 더 보기」 → 「🎬 쇼츠로 보기」(밖으로 열 수 있을 때만). 문구에 📖 를 붙이지 않는다
    static func row(verseId: Int, shorts: Bool) -> [(title: String, link: RowLink)] {
        var out: [(title: String, link: RowLink)] = [(title: LoopCopy.verseCardMore, link: RowLink.card)]
        if shorts { out.append((title: ShortsCopy.bibleAction, link: RowLink.open(ShortsCopy.startPath(verseId)))) }
        return out
    }
}

/// 장 읽기 고정 바 문구 — 안드로이드 BibleScreens.kt ReaderBar. [big] 은 큰 글자(접근성 크기)
enum BibleReaderCopy {
    static func hint(narration: Bool, big: Bool) -> String {
        switch (big, narration) {
        case (true, true): return "절을 누르면 읽어요."
        case (true, false): return "스피커를 누르면 읽어요."
        case (false, true): return "절을 누르면 읽어 드려요. 다시 누르면 멈춰요."
        case (false, false): return "소리가 꺼져 있어요. 스피커를 누르면 읽어 드려요."
        }
    }

    /// 큰 글자에서는 「이어 듣기」만 — 켜짐은 토글 모양과 읽기 도구 값으로
    static func autoNext(on: Bool, short: Bool) -> String {
        short ? "이어 듣기" : "이어 듣기 \(on ? "켜짐" : "꺼짐")"
    }

    /// 절 상태 — 안드로이드 VerseRow status: 듣는 중 · 불러오는 중 · 따라 말해 보세요, 그 밖(멈춤 포함)은 없음.
    /// 음원을 받는 동안에도 Narrator.playing 은 참이라 「불러오는 중」을 먼저 본다
    static func verseStatus(isCurrent: Bool, loading: Bool, inGap: Bool, playing: Bool) -> String? {
        guard isCurrent else { return nil }
        if loading { return "불러오는 중" }
        if inGap { return "따라 말해 보세요" }
        if playing { return "듣는 중" }
        return nil
    }
}

/// 「읽기가 어색해요」 신고 — lib/tts-report.ts ttsAwkwardReport 와 같은 모양(POST /api/report, kind narration)
enum BibleTtsAwkward {
    static let hintPrefix = "tts-awkward:"

    static func body(bookName: String, bookId: Int, chapter: Int, verseLabel: String, verseId: Int) -> [String: Any] {
        [
            "kind": "narration",
            "message": "낭독이 어색해요: \(bookName) \(chapter):\(verseLabel)",
            "path": "/bible/\(bookId)/\(chapter)#verse-\(verseLabel)",
            "clientHint": "\(hintPrefix)\(verseId)",
        ]
    }
}

/// 듣기 학습(FEATURE_LISTENING) — 웹 lib/listening/session.ts 의 선택지
enum BibleListening {
    static let repeats = [1, 2, 3, 5, 10]
    static let gaps = [0, 3, 5, 10, 15, 30]
    static let sleep = [0, 5, 15, 30, 60]

    static func status(gap: Bool, playing: Bool, round: Int, repeats: Int, sleepLabel: String?) -> String {
        var s: String
        if gap { s = "따라 말해 보세요 · \(round)/\(repeats)회" }
        else if playing { s = "듣는 중 · \(round)/\(repeats)회" }
        else { s = "듣던 절은 이 기기에 기억돼요. 재생 버튼을 누르면 그 절부터 들어요." }
        if let l = sleepLabel { s += " · \(l) 종료" }
        return s
    }
}

/// 「2026년 9월 1일」 — lib/local-date.ts koreanDateLabel (안드로이드 KoreanDate.label)
enum BibleKoreanDate {
    static func label(_ value: String) -> String {
        let kst = TimeZone(identifier: "Asia/Seoul")!
        let out = DateFormatter()
        out.locale = Locale(identifier: "ko_KR")
        out.dateFormat = "yyyy년 M월 d일"
        if value.range(of: "^\\d{4}-\\d{2}-\\d{2}$", options: .regularExpression) != nil {
            let inF = DateFormatter()
            inF.locale = Locale(identifier: "en_US_POSIX")
            inF.timeZone = TimeZone(identifier: "UTC")
            inF.dateFormat = "yyyy-MM-dd"
            out.timeZone = TimeZone(identifier: "UTC")
            return inF.date(from: value).map { out.string(from: $0) } ?? ""
        }
        out.timeZone = kst
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = iso.date(from: value) { return out.string(from: d) }
        iso.formatOptions = [.withInternetDateTime]
        return iso.date(from: value).map { out.string(from: $0) } ?? ""
    }
}

// MARK: - 요청 도우미

extension ApiClient {
    /// PUT 처럼 Api.swift 에 없는 메서드로 JSON 을 보낸다. 같은 쿠키 저장소(HTTPCookieStorage.shared)를 쓰므로 같은 손님·계정이다.
    func bibleSendJSON(_ path: String, method: String, _ body: [String: Any]) async -> ApiResult {
        await ensureSession()
        var req = request(path, method: method)
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try? JSONSerialization.data(withJSONObject: body)
        req.timeoutInterval = 20
        do {
            let (data, response) = try await URLSession.shared.data(for: req)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            if (200..<300).contains(status) { return .ok(status: status, data: data) }
            return .http(status: status, error: try? JSONDecoder().decode(ApiError.self, from: data))
        } catch {
            return .network(message: NetworkMessages.of(error))
        }
    }

    static func bibleQuery(_ s: String) -> String {
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "&=+?#")
        return s.addingPercentEncoding(withAllowedCharacters: allowed) ?? s
    }
}

/// 서버 기능 스위치를 한 번 읽어 성경 화면들이 같이 본다
@MainActor
final class BibleFeatureStore: ObservableObject {
    @Published private(set) var features = BibleFeatures.off
    @Published private(set) var leader = false
    private var loadedAt: Date?

    func refresh(force: Bool = false) async {
        if !force, let at = loadedAt, Date().timeIntervalSince(at) < 60 { return }
        loadedAt = Date()
        // 스위치와 모임 역할을 함께 보낸다(예전엔 스위치를 받은 뒤에야 모임을 물었다).
        // 스위치는 앱 공용 FeatureFlags 를 같이 쓴다 — 30초 안 중복·진행 중 요청을 합친다. 못 읽으면 이전 값 그대로
        async let meeting = ApiClient.shared.get("/api/group/meeting")
        let flags = FeatureFlags.shared
        await flags.refresh(force: force)
        if flags.loaded { features = BibleFeatures.from(flags.flags) }
        // 비로그인·모임 없음은 200 role:none — 오류가 아니다
        if case .ok(_, let data) = await meeting {
            leader = ApiClient.decode(BibleMeetingRole.self, data)?.role == "leader"
        }
    }
}

/// 「‹ 이전」 n / m쪽 「다음 ›」 — 안드로이드 BqPager
struct BiblePager: View {
    let page: Int
    let pageCount: Int
    let label: String
    var total: Int? = nil
    let onPage: (Int) -> Void

    var body: some View {
        if pageCount > 1 {
            HStack(spacing: 12) {
                arrow("‹", enabled: page > 0, desc: "이전 쪽 \(label)", target: page - 1)
                Text(total.map { "\(page + 1) / \(pageCount)쪽 · 전체 \($0)개" } ?? "\(page + 1) / \(pageCount)쪽")
                    .font(.subheadline)
                    .foregroundStyle(Bq.body)
                arrow("›", enabled: page + 1 < pageCount, desc: "다음 쪽 \(label)", target: page + 1)
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 16)
        }
    }

    private func arrow(_ glyph: String, enabled: Bool, desc: String, target: Int) -> some View {
        Button { onPage(target) } label: {
            Text(glyph).font(.title3.weight(.bold)).frame(width: 44, height: 44)
                .background(Bq.softPanel, in: RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(Bq.line, lineWidth: 1))
        }
        .foregroundStyle(Bq.accentStrong)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.5)
        .accessibilityLabel(desc)
    }
}

/// 입구 카드(웹 `rounded-xl border p-4`) — 확정안: 평범한 카드 + 왼쪽 색 원 아이콘(있으면)
struct BibleEntryLink: View {
    let title: String
    var subtitle: String? = nil
    /// SF Symbols 이름 — 말씀·읽기 계열이라 잎 바탕 + 이끼 진한 색
    var icon: String? = nil
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                if let icon { BqIconCircle(systemName: icon, tone: .word) }
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.body.weight(subtitle == nil ? .regular : .semibold)).foregroundStyle(Bq.body)
                    if let s = subtitle { Text(s).font(.subheadline).foregroundStyle(Bq.muted) }
                }
                Spacer(minLength: 0)
                GoPill()
            }
            .multilineTextAlignment(.leading)
            .padding(14)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .background(Bq.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(Bq.line.opacity(0.8), lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(GoRowButtonStyle())
    }
}

/// 작은 알약 단추(안드로이드 BqPillButton)
struct BiblePill: View {
    let title: String
    var selected = false
    var enabled = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.body.weight(.semibold))
                .padding(.horizontal, 16)
                .frame(minHeight: 44)
                .foregroundStyle(selected ? Bq.onAccent : Bq.accentStrong)
                .background(selected ? Bq.accent : Bq.softPanel, in: Capsule())
                .overlay(Capsule().stroke(selected ? Color.clear : Bq.line, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.5)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// 밑줄 글자 링크(안드로이드 BqTextLink)
struct BibleTextLink: View {
    let title: String
    var strong = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(strong ? .body.weight(.semibold) : .body)
                .underline()
                .foregroundStyle(Bq.accentStrong)
                .multilineTextAlignment(.leading)
                .frame(minHeight: 44, alignment: .leading)
        }
        .buttonStyle(.plain)
    }
}
