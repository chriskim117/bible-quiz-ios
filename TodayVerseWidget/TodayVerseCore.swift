import Foundation

/// 홈 화면 위젯 「오늘의 말씀」 — 안드로이드 TodayVerse.kt 와 같은 목록·같은 날짜 규칙(한국 날짜로 날마다 한 구절).
/// 서버 변경 없이 공개 장 API(GET /api/bible/{권}/{장}, 불변 캐시·세션 불필요)에서 본문을 받는다. 본문은 앱에 싣지 않는다.
/// 앱과 위젯 두 대상에 함께 들어간다(앱 쪽은 단위 시험용). App Group 이 없으니 위젯은 자기 저장소에만 마지막 구절을 둔다.
enum TodayVerse {
    struct Ref: Equatable {
        let bookId: Int
        let chapter: Int
        let verse: Int
    }

    /// 널리 암송되는 구절 60개 — 안드로이드 TodayVerse.VERSES 와 같은 순서(바꾸면 두 쪽을 같이 바꾼다)
    static let verses: [Ref] = [
        Ref(bookId: 43, chapter: 3, verse: 16), Ref(bookId: 19, chapter: 23, verse: 1), Ref(bookId: 50, chapter: 4, verse: 13), Ref(bookId: 23, chapter: 40, verse: 31),
        Ref(bookId: 20, chapter: 3, verse: 5), Ref(bookId: 24, chapter: 29, verse: 11), Ref(bookId: 45, chapter: 8, verse: 28), Ref(bookId: 40, chapter: 11, verse: 28),
        Ref(bookId: 43, chapter: 14, verse: 6), Ref(bookId: 19, chapter: 119, verse: 105), Ref(bookId: 6, chapter: 1, verse: 9), Ref(bookId: 46, chapter: 13, verse: 4),
        Ref(bookId: 48, chapter: 5, verse: 22), Ref(bookId: 58, chapter: 11, verse: 1), Ref(bookId: 40, chapter: 6, verse: 33), Ref(bookId: 50, chapter: 4, verse: 6),
        Ref(bookId: 62, chapter: 4, verse: 8), Ref(bookId: 19, chapter: 46, verse: 1), Ref(bookId: 23, chapter: 41, verse: 10), Ref(bookId: 40, chapter: 5, verse: 9),
        Ref(bookId: 49, chapter: 2, verse: 8), Ref(bookId: 47, chapter: 5, verse: 17), Ref(bookId: 55, chapter: 3, verse: 16), Ref(bookId: 59, chapter: 1, verse: 5),
        Ref(bookId: 60, chapter: 5, verse: 7), Ref(bookId: 66, chapter: 21, verse: 4), Ref(bookId: 5, chapter: 31, verse: 6), Ref(bookId: 33, chapter: 6, verse: 8),
        Ref(bookId: 25, chapter: 3, verse: 22), Ref(bookId: 52, chapter: 5, verse: 16), Ref(bookId: 51, chapter: 3, verse: 23), Ref(bookId: 43, chapter: 1, verse: 1),
        Ref(bookId: 1, chapter: 1, verse: 1), Ref(bookId: 19, chapter: 37, verse: 5), Ref(bookId: 19, chapter: 121, verse: 1), Ref(bookId: 20, chapter: 16, verse: 9),
        Ref(bookId: 21, chapter: 3, verse: 1), Ref(bookId: 40, chapter: 22, verse: 37), Ref(bookId: 45, chapter: 12, verse: 2), Ref(bookId: 45, chapter: 5, verse: 8),
        Ref(bookId: 43, chapter: 15, verse: 5), Ref(bookId: 43, chapter: 8, verse: 32), Ref(bookId: 48, chapter: 2, verse: 20), Ref(bookId: 58, chapter: 12, verse: 2),
        Ref(bookId: 19, chapter: 1, verse: 1), Ref(bookId: 19, chapter: 27, verse: 1), Ref(bookId: 19, chapter: 91, verse: 1), Ref(bookId: 23, chapter: 53, verse: 5),
        Ref(bookId: 40, chapter: 28, verse: 20), Ref(bookId: 44, chapter: 1, verse: 8), Ref(bookId: 43, chapter: 11, verse: 25), Ref(bookId: 45, chapter: 10, verse: 9),
        Ref(bookId: 50, chapter: 4, verse: 4), Ref(bookId: 52, chapter: 5, verse: 18), Ref(bookId: 62, chapter: 1, verse: 9), Ref(bookId: 58, chapter: 13, verse: 8),
        Ref(bookId: 19, chapter: 139, verse: 14), Ref(bookId: 35, chapter: 3, verse: 18), Ref(bookId: 41, chapter: 10, verse: 45), Ref(bookId: 42, chapter: 1, verse: 37),
    ]

    static let kst = TimeZone(identifier: "Asia/Seoul")!

    /// 한국 날짜의 YYYY-MM-DD 와 1970-01-01 부터의 날 수(안드로이드 LocalDate.toEpochDay 와 같은 값)
    static func day(_ now: Date = Date()) -> (label: String, epochDay: Int) {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = kst
        let c = cal.dateComponents([.year, .month, .day], from: now)
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!
        let midnight = utc.date(from: DateComponents(year: c.year, month: c.month, day: c.day))!
        let epoch = Int((midnight.timeIntervalSince1970 / 86_400).rounded(.down))
        return (String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0), epoch)
    }

    static func pick(epochDay: Int) -> Ref {
        let n = verses.count
        return verses[((epochDay % n) + n) % n]
    }

    /// 다음 한국 자정(위젯 갱신 시각)
    static func nextMidnight(after now: Date = Date()) -> Date {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = kst
        let start = cal.startOfDay(for: now)
        return cal.date(byAdding: .day, value: 1, to: start) ?? now.addingTimeInterval(86_400)
    }

    /// 위젯에 그릴 한 구절. date 는 KST YYYY-MM-DD
    struct Shown: Codable, Equatable {
        let date: String
        let text: String
        let reference: String
        let bookId: Int
        let chapter: Int
    }

    // 장 응답에서 위젯이 쓰는 몫만
    struct ChapterReply: Decodable {
        struct Book: Decodable { let id: Int; let nameKr: String }
        struct Verse: Decodable { let verse: Int; var verseEnd: Int? = nil; var label: String? = nil; let text: String }
        let book: Book
        let chapter: Int
        let verses: [Verse]
    }

    /// 장 응답에서 그 절(합절이면 그 합절)을 찾는다
    static func shown(date: String, ref: Ref, reply: ChapterReply) -> Shown? {
        guard let v = reply.verses.first(where: { ref.verse >= $0.verse && ref.verse <= ($0.verseEnd ?? $0.verse) }) else { return nil }
        let text = v.text.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty { return nil }
        return Shown(date: date, text: text, reference: "\(reply.book.nameKr) \(reply.chapter):\(v.label ?? "\(v.verse)")",
                     bookId: reply.book.id, chapter: reply.chapter)
    }

    /// 앱을 여는 주소 — 앱의 BibleDeepLink 가 받는다(biblequiznote://open/bible/43/3)
    static func openURL(_ shown: Shown?) -> URL {
        URL(string: shown.map { "biblequiznote://open/bible/\($0.bookId)/\($0.chapter)" } ?? "biblequiznote://open/bible")!
    }

    private static let cacheKey = "todayVerse.shown"

    static func cached(_ defaults: UserDefaults = .standard) -> Shown? {
        defaults.data(forKey: cacheKey).flatMap { try? JSONDecoder().decode(Shown.self, from: $0) }
    }

    /// 오늘 것이 저장돼 있으면 그것을, 아니면 받아서 저장한다. 실패하면 마지막 저장본.
    static func load(origin: URL, now: Date = Date(), defaults: UserDefaults = .standard, session: URLSession = .shared) async -> Shown? {
        let today = day(now)
        let saved = cached(defaults)
        if let saved, saved.date == today.label { return saved }
        let ref = pick(epochDay: today.epochDay)
        guard let url = URL(string: origin.absoluteString + "/api/bible/\(ref.bookId)/\(ref.chapter)") else { return saved }
        var req = URLRequest(url: url)
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.timeoutInterval = 15
        guard let result = try? await session.data(for: req),
              let http = result.1 as? HTTPURLResponse, (200..<300).contains(http.statusCode),
              let reply = try? JSONDecoder().decode(ChapterReply.self, from: result.0),
              let fresh = shown(date: today.label, ref: ref, reply: reply) else { return saved }
        if let enc = try? JSONEncoder().encode(fresh) { defaults.set(enc, forKey: cacheKey) }
        return fresh
    }
}
