import SwiftUI

// 「함께」 탭 v2(2026-12-23) — 계약은 docs/TOGETHER-V2-API.md, 원칙은 docs/TOGETHER-TAB-IMPL-PLAN-20261221.md.
// 가장 중요한 제약: 판정(GET /api/me/previews 의 together)이 false·오류·오프라인이면 지금 탭·화면이 한 글자도 달라지지 않는다.
// · 판정은 TogetherPreview 하나가 들고, 기본값은 false 다. true 일 때만 하단 마지막 탭이 「함께」가 되고 설정은 홈 오른쪽 위 「도움말·설정」으로 간다.
// · 12-21 계획의 TOGETHER_PREVIEW 빌드 플래그는 쓰지 않는다(1.2.1 — 모든 빌드에 넣고 서버 판정으로만 가린다).
// 이 파일: 판정·탭 목록·경로·응답 모양·문구. 화면은 TogetherViews.swift · TogetherReaders.swift.

// MARK: 판정

struct TogetherPreviewReply: Decodable { var together: Bool? }

enum TogetherGate {
    static let path = "/api/me/previews"

    /// 서버 답 → 판정. 200 이고 together 가 참(Bool)일 때만 true, 200 의 그 밖 모양은 false.
    /// 답을 못 받았으면(오프라인·5xx·옛 서버 404) nil — 화면은 false 로 그리고, 메모하지 않아 다음에 다시 묻는다.
    static func verdict(_ result: ApiResult) -> Bool? {
        guard case .ok(_, let data) = result else { return nil }
        return ApiClient.decode(TogetherPreviewReply.self, data)?.together == true
    }

    /// 같은 응답의 appHome — 「함께」 판정과 따로 읽는다(이 값이 이상해도 「함께」는 흔들리지 않게)
    static func appHome(_ result: ApiResult) -> Bool {
        guard case .ok(_, let data) = result, let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return false }
        return o["appHome"] as? Bool == true
    }

    /// 하단 탭 목록 — false 면 예전 목록 그 자체다(TogetherTests 가 잠근다)
    static func tabs(together: Bool) -> [AppTab] {
        together ? [.garden, .group, .home, .bible, .together] : [.garden, .group, .home, .bible, .settings]
    }

    /// 실행 인자 -startTab — 「함께」는 판정 전에는 없는 탭이라 받지 않는다(홈). 그 밖의 값은 예전 규칙 그대로
    static func startTab(_ raw: String?) -> AppTab {
        switch raw {
        case "quiz", "shorts", nil: return .home
        case "stats": return .garden
        case let raw?:
            guard let t = AppTab(rawValue: raw), t != .together else { return .home }
            return t
        }
    }
}

/// 이 계정에 「함께」가 열렸는가 — 계정(회원 코드)별로 메모하고 계정이 바뀌면 버린다(계획 원칙 7).
/// 손님은 묻지 않는다. 실패·오프라인·옛 서버는 false 이고 메모하지 않는다.
///
/// **마지막 「참」은 단말에 남긴다(2026-12-24 사용자 지시).** 전 회원 공개 뒤, 앱을 켤 때마다 로그인 정보와 판정이 오기 전
/// 예전 탭(설정·?)이 보였다가 바뀌었다. `keep` 이 있으면 남긴 「참」으로 첫 그림을 그리고 확인은 뒤에서 한다 —
/// 같은 계정이고 답을 못 받으면 그대로 쓰고, 다른 계정·손님·서버의 「아니오」면 지운다. `keep` 이 없으면(시험) 예전 규칙 그대로다.
@MainActor
final class TogetherPreview: ObservableObject {
    static let shared = TogetherPreview(keep: UserDefaults.standard)

    /// 마지막으로 「참」을 받은 계정(회원 코드)을 남기는 자리
    static let keepKey = "together.preview.owner"
    private let keep: UserDefaults?
    /// 앱을 켤 때 단말에서 읽은 「참」의 주인 — 서버 답으로 확인하기 전까지만 쓴다
    private var seeded: String?

    @Published private(set) var together: Bool
    /// 홈 카드 「미리 보기」 상태까지 볼 회원인가(약속 §4) — 같은 응답의 appHome. 단말에 남기지 않는다. 손님·실패는 false
    @Published private(set) var appHome = false
    private var memo: (userCode: String, together: Bool)?

    init(keep: UserDefaults? = nil) {
        self.keep = keep
        let owner = keep?.string(forKey: TogetherPreview.keepKey)
        seeded = (owner?.isEmpty == false) ? owner : nil
        together = seeded != nil
    }
    /// 지금 판정을 기다리는 계정(없으면 nil) — 기다리는 사이 계정이 바뀌면 늦게 온 답을 버린다
    private var current: String?

    func sync(me: MeResponse?, api: ApiClient = .shared) async {
        // 로그인 정보가 아직 안 왔다(앱을 막 켰다·오프라인) — 남긴 「참」으로 그린 화면을 그대로 둔다
        if me == nil, seeded != nil { return }
        guard let code = me?.user?.userCode, !code.isEmpty else {
            // 손님으로 확인됐다(로그아웃 포함) — 남긴 것도 지운다
            if me != nil { seeded = nil; keep?.removeObject(forKey: TogetherPreview.keepKey) }
            current = nil
            memo = nil
            if together { together = false }
            if appHome { appHome = false }
            return
        }
        if let m = memo, m.userCode == code {
            if together != m.together { together = m.together }
            return
        }
        // 같은 계정의 판정을 이미 기다리는 중이면 또 묻지 않는다
        if current == code { return }
        // 다른 계정의 판정을 들고 있지 않는다. 같은 계정의 남긴 「참」은 답을 기다리는 동안 그대로 쓴다
        if seeded != code {
            seeded = nil
            if together { together = false }
        }
        current = code
        if appHome { appHome = false }
        let reply = await api.get(TogetherGate.path)
        let v = TogetherGate.verdict(reply)
        // 기다리는 사이 계정이 바뀌었으면(로그아웃·다른 계정) 늦게 온 답을 버린다
        guard current == code else { return }
        current = nil
        // 답을 못 받았으면 false 인 채로 두고 메모하지 않는다 — 다음 로그인 정보 갱신 때 다시 묻는다
        guard let v else { return }
        memo = (code, v)
        let home = TogetherGate.appHome(reply)
        if appHome != home { appHome = home }
        seeded = nil
        if v { keep?.set(code, forKey: TogetherPreview.keepKey) }
        else if keep?.string(forKey: TogetherPreview.keepKey) == code { keep?.removeObject(forKey: TogetherPreview.keepKey) }
        if together != v { together = v }
    }

    /// 시험용
    func reset() { memo = nil; current = nil; seeded = nil; together = false; appHome = false; keep?.removeObject(forKey: TogetherPreview.keepKey) }
}

// MARK: 경로

/// 「함께」 탭 스택의 화면 — 웹 경로(/together/…)와 같은 갈래
enum TogetherRoute: Hashable {
    case author(String)
    case column(String)
    case series(String)
    case story(String)
    case saved

    static let root = "/together"

    /// /together… 인가(첫 화면 포함)
    static func owns(_ raw: String) -> Bool {
        let p = URLComponents(string: raw)?.path ?? raw
        return p == root || p.hasPrefix(root + "/")
    }

    init?(path raw: String) {
        let p = URLComponents(string: raw)?.path ?? raw
        let parts = p.split(separator: "/").map(String.init)
        guard parts.first == "together" else { return nil }
        if parts.count == 2, parts[1] == "saved" { self = .saved; return }
        guard parts.count == 3, TogetherRoute.validId(parts[2]) else { return nil }
        switch parts[1] {
        case "authors": self = .author(parts[2])
        case "columns": self = .column(parts[2])
        case "series": self = .series(parts[2])
        case "stories": self = .story(parts[2])
        default: return nil
        }
    }

    /// 서버 id — 경로에 그대로 싣는다(40자 이하, 영숫자·-·_ 만)
    static func validId(_ id: String) -> Bool {
        id.range(of: #"^[A-Za-z0-9_-]{1,40}$"#, options: .regularExpression) != nil
    }
}

extension AppRoute {
    /// 판정을 아는 쪽(RootView)의 경로 해석. together 가 false 면 of(_:) 그 자체다 — 결과가 한 글자도 달라지지 않는다.
    /// true 일 때만 /together… 는 「함께」 탭으로, /help-settings 는 설정(도움말·설정 화면)으로 간다.
    static func resolve(_ path: String, together: Bool) -> AppRoute {
        guard together else { return of(path) }
        let p = URLComponents(string: path)?.path ?? path
        if TogetherRoute.owns(path) { return .together(path) }
        if p == "/help-settings" { return .tab(.settings) }
        return of(path)
    }
}

// MARK: 응답 모양 — 새 필드는 모두 더해진 것이다. 없으면(옛 서버) 기본값으로 그린다(계약 문서)

struct TogetherVerse: Decodable, Equatable {
    let id: Int
    var ref: String?
    var text: String?
}

struct TogetherQuota: Decodable, Equatable {
    var unlimited: Bool?
    var limit: Int?
    var remaining: Int?
}

/// 필자 — 목사님(pastor)·성경 인물(figure). 인물 목록에서는 storyCount·keyVerse 가 붙는다
struct TogetherAuthor: Decodable, Equatable, Identifiable {
    let id: String
    var name: String?
    var church: String?
    var denomination: String?
    var motto: String?
    var photoUrl: String?
    var kind: String?
    var tagline: String?
    var keyVerseRef: String?
    var synthetic: Bool?
    var storyCount: Int?
    var keyVerse: TogetherVerse?

    var isFigure: Bool { kind == "figure" }
    var displayName: String { name ?? "" }
    /// 「은혜교회 김목사」 — 교회가 없으면 이름만
    var byline: String { [church, name].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " ") }
}

struct TogetherOrg: Decodable, Equatable {
    var id: String?
    var name: String?
    var description: String?
    var officialUrl: String?
    var donateUrl: String?
    var synthetic: Bool?
}

struct TogetherColumnCard: Decodable, Equatable, Identifiable {
    let id: String
    var title: String?
    var excerpt: String?
    var verseRef: String?
    var seq: Int?
    var publishedAt: String?
    var author: TogetherAuthor?
    var opened: Bool?
    var amenCount: Int?
    var amened: Bool?
    var saved: Bool?
    var readCount: Int?
}

struct TogetherColumnsReply: Decodable, Equatable {
    var authors: [TogetherAuthor]?
    var columns: [TogetherColumnCard]?
    var popular: [TogetherColumnCard]?
    var nextBefore: String?
    var quota: TogetherQuota?
    var synthetic: Bool?
}

struct TogetherFiguresReply: Decodable, Equatable { var figures: [TogetherAuthor]? }

struct TogetherAuthorReply: Decodable, Equatable {
    let author: TogetherAuthor
    var keyVerse: TogetherVerse?
    var notify: Bool?
    var columns: [TogetherColumnCard]?
}

struct TogetherColumn: Decodable, Equatable {
    let id: String
    var title: String?
    var verseRef: String?
    var publishedAt: String?
    var author: TogetherAuthor?
    var body: String?
    var excerpt: String?
    var ask: String?
    var seq: Int?
    var verse: TogetherVerse?
}

/// 200 — 본문. 인물 이야기는 quota 가 null(무료)
struct TogetherColumnReply: Decodable, Equatable {
    let column: TogetherColumn
    var amenCount: Int?
    var amened: Bool?
    var saved: Bool?
    var quota: TogetherQuota?
}

/// 402 TOGETHER_COLUMN_LIMIT — 제목·첫 문장만
struct TogetherColumnLocked: Decodable, Equatable {
    var error: String?
    var code: String?
    let column: TogetherColumn
    var quota: TogetherQuota?
}

struct TogetherSeriesRef: Decodable, Equatable {
    let id: String
    var name: String?
}

struct TogetherSeriesLatest: Decodable, Equatable {
    var id: String?
    var title: String?
    var excerpt: String?
    var needs: String?
    var publishedAt: String?
}

/// 후원 대상(연재)
struct TogetherSeries: Decodable, Equatable, Identifiable {
    let id: String
    var name: String?
    var intro: String?
    var category: String?
    var photoUrl: String?
    var org: TogetherOrg?
    var storyCount: Int?
    var latest: TogetherSeriesLatest?
}

struct TogetherSeriesReply: Decodable, Equatable {
    var series: [TogetherSeries]?
    var category: String?
    var synthetic: Bool?
}

struct TogetherStoryCard: Decodable, Equatable, Identifiable {
    let id: String
    var title: String?
    var photoUrl: String?
    var excerpt: String?
    var category: String?
    var needs: String?
    var publishedAt: String?
    var series: TogetherSeriesRef?
    var seriesNo: Int?
    var org: TogetherOrg?
    var prayCount: Int?
    var prayed: Bool?
    var saved: Bool?
}

struct TogetherStoriesReply: Decodable, Equatable {
    var stories: [TogetherStoryCard]?
    var category: String?
    var series: TogetherSeries?
    var categoryCounts: [String: Int]?
    var nextBefore: String?
    var synthetic: Bool?
}

struct TogetherStory: Decodable, Equatable {
    let id: String
    var title: String?
    var photoUrl: String?
    var body: String?
    var needs: String?
    var category: String?
    var publishedAt: String?
    var series: TogetherSeriesRef?
    var seriesNo: Int?
    var org: TogetherOrg?
}

struct TogetherStoryReply: Decodable, Equatable {
    let story: TogetherStory
    var prayCount: Int?
    var prayed: Bool?
    var saved: Bool?
}

struct TogetherSavedReply: Decodable, Equatable {
    struct Column: Decodable, Equatable, Identifiable {
        let id: String
        var title: String?
        var excerpt: String?
        var verseRef: String?
        var author: TogetherAuthor?
    }
    struct Story: Decodable, Equatable, Identifiable {
        let id: String
        var title: String?
        var excerpt: String?
        var photoUrl: String?
        var org: TogetherOrg?
    }
    var columns: [Column]?
    var stories: [Story]?
}

struct TogetherReactReply: Decodable, Equatable {
    var ok: Bool?
    var on: Bool?
    var count: Int?
}

// MARK: 서버 호출

/// 화면이 가르는 네 갈래 — 404 는 「없음」(닫힌 기능·내린 글), 402 는 하루 3편 잠금, 그 밖은 「다시 시도」
enum TogetherLoad<T: Equatable>: Equatable {
    case loading
    case ok(T)
    case gone
    case failed
}

enum TogetherApi {
    /// GET — 상태 코드와 본문을 함께 돌려준다(402 본문의 제목·첫 문장이 필요해 ApiResult 로는 모자란다).
    /// CommonApi.deleteJSON 과 같은 길: 같은 쿠키 저장소·Origin, 응답은 캐시하지 않는다(private, no-store). 못 받으면 status 0
    static func get(_ path: String, api: ApiClient = .shared) async -> (status: Int, data: Data) {
        #if DEBUG
        // 화면 시험 전용 대역(-uiFixture member) — 이 길은 ApiClient.get 을 거치지 않아 12-28 까지 대역이 닿지 않았고, CI 는 「불러오지 못했어요」만 찍었다
        if let canned = UIFixture.get(path) { return (200, canned) }
        #endif
        await api.ensureSession()
        var req = api.request(path, method: "GET")
        req.cachePolicy = .reloadIgnoringLocalCacheData
        do {
            let (data, response) = try await URLSession.shared.data(for: req)
            return ((response as? HTTPURLResponse)?.statusCode ?? 0, data)
        } catch {
            return (0, Data())
        }
    }

    static func load<T: Decodable & Equatable>(_ type: T.Type, _ path: String, api: ApiClient = .shared) async -> TogetherLoad<T> {
        let r = await get(path, api: api)
        return parse(type, status: r.status, data: r.data)
    }

    static func parse<T: Decodable & Equatable>(_ type: T.Type, status: Int, data: Data) -> TogetherLoad<T> {
        if status == 200, let v = ApiClient.decode(type, data) { return .ok(v) }
        return status == 404 ? .gone : .failed
    }

    /// 아멘·저장·기도·새 글 알림 — 성공하면 그 종류의 지금 수(알림·저장은 nil)
    static func react(_ targetType: String, _ targetId: String, _ kind: String, on: Bool, api: ApiClient = .shared) async -> (ok: Bool, count: Int?) {
        let r = await api.postJSON("/api/together/react", ["targetType": targetType, "targetId": targetId, "kind": kind, "on": on])
        guard case .ok(_, let data) = r else { return (false, nil) }
        return (true, ApiClient.decode(TogetherReactReply.self, data)?.count)
    }

    static func escape(_ s: String) -> String {
        s.addingPercentEncoding(withAllowedCharacters: .alphanumerics.union(CharacterSet(charactersIn: "-_"))) ?? ""
    }

    static let columns = "/api/together/columns"
    static let figures = "/api/together/figures"
    static let saved = "/api/together/saved"
    static func author(_ id: String) -> String { "/api/together/authors/" + escape(id) }
    static func column(_ id: String) -> String { "/api/together/columns/" + escape(id) }
    static func story(_ id: String) -> String { "/api/together/stories/" + escape(id) }
    static func series(category: String) -> String { "/api/together/series" + (category.isEmpty ? "" : "?category=" + escape(category)) }
    static func stories(series: String) -> String { "/api/together/stories?series=" + escape(series) }
}

// MARK: 문구·규칙

enum TogetherCopy {
    static let tab = "함께"
    static let lead = "목사님 칼럼, 성경 인물 이야기, 함께 기도할 이야기를 모았어요."
    static let helpSettings = "도움말·설정"
    static let savedTitle = "저장한 글"
    static var savedEmpty: String { bqCopy("아직 저장한 글이 없어요. 칼럼이나 이야기에서 「저장」을 누르면 여기 모여요.") }

    /// 베타 안내 — 계약 문서의 글자 그대로. 목사님 칼럼 쪽·후원 이야기 쪽 화면 맨 위에만(성경 인물 화면에는 없다)
    static let betaBadge = "BETA"
    static let betaColumns = "베타 버전이에요. 여기 나오는 목사님·교회와 칼럼은 모두 AI로 생성된 가상의 글입니다."
    static let betaStories = "베타 버전이에요. 여기 나오는 사연·단체·그림은 모두 AI로 생성된 가상의 글입니다. 실제 모금이 아니에요."

    static let figureNote = "성경 본문을 바탕으로 쉽게 풀어 쓴 이야기예요."
    static var figureFree: String { bqCopy("성경 본문을 바탕으로 쉽게 풀어 쓴 이야기예요. 성경 인물 이야기는 무료로 모두 읽을 수 있어요.") }
    static let askTitle = "오늘 나에게"
    static let quiz = "이 구절로 퀴즈 풀기"
    static let noMoney = "성경 퀴즈 노트는 후원금을 받거나 전하지 않아요. 후원은 단체와 직접 하게 돼요."
    static var lockedFallback: String { bqCopy("오늘 무료로 읽을 수 있는 칼럼 3편을 모두 읽었어요. 내일 다시 열리고, 구독하면 제한 없이 읽을 수 있어요.") }
    static let lockedTomorrow = "내일 다시 3편이 열려요. 이미 읽은 글은 언제든 다시 읽을 수 있어요."
    static var subscribe: String { bqCopy("구독하고 제한 없이 읽기") }
    static let subscribeFrom = "together_column"
    static let loadFailed = "불러오지 못했어요. 연결을 확인하고 다시 시도해 주세요."
    static let columnGone = "이 글은 지금 볼 수 없어요."
    static let authorGone = "이 소개는 지금 볼 수 없어요."
    static let storyGone = "이 이야기는 지금 볼 수 없어요."
    static let columnsEmpty = "첫 칼럼을 준비하고 있어요."
    static let figuresBack = "이전 인물 보기"
    static let figuresNext = "다음 인물 보기"
    static func figureCount(_ n: Int) -> String { "인물 \(n)명" }
    static let pastorsBack = "이전 목사님 보기"
    static let pastorsNext = "다음 목사님 보기"
    static func pastorCount(_ n: Int) -> String { "목사님 \(n)명" }
    static let figuresEmpty = "성경 인물 이야기를 준비하고 있어요."

    /// 하루 3편 안내 — 구독자(무제한)·인물 이야기(quota 없음)는 그리지 않는다
    static func quotaLine(_ q: TogetherQuota?) -> String? {
        guard let q, q.unlimited != true, let limit = q.limit else { return nil }
        return "오늘 새로 읽을 수 있는 칼럼 \(max(0, q.remaining ?? 0))편 · 무료는 하루 \(limit)편, 이미 읽은 글은 다시 읽을 수 있어요"
    }

    /// 본문 → 문단(빈 줄 기준). 문단 안 줄바꿈은 살린다
    static func paragraphs(_ body: String?) -> [String] {
        (body ?? "").replacingOccurrences(of: "\r\n", with: "\n")
            .components(separatedBy: "\n\n")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    /// 사진·누리집 주소 — https 만 받는다. 없거나 빈 문자열·다른 꼴이면 nil(얼굴은 이름 첫 글자 원, 누리집 링크는 그리지 않는다)
    static func photoURL(_ raw: String?) -> URL? {
        guard let raw, let u = URL(string: raw), u.scheme == "https", u.host?.isEmpty == false else { return nil }
        return u
    }

    /// 이름 첫 글자 — 사진이 없을 때의 원
    static func initial(_ name: String?) -> String {
        String((name ?? "").trimmingCharacters(in: .whitespaces).prefix(1))
    }

    /// 칼럼 카드 아랫줄 — 「은혜교회 김목사 · 12월 23일 · 읽음 · 아멘 12」
    static func columnMeta(_ c: TogetherColumnCard) -> String {
        var parts = [c.author?.byline ?? "", c.publishedAt.map(CommonDate.monthDay) ?? ""]
        if let n = c.readCount, n > 0 { parts.append("\(n.formatted())명이 읽었어요") }
        if c.opened == true { parts.append("읽음") }
        if let n = c.amenCount, n > 0 { parts.append("아멘 \(n.formatted())") }
        return parts.filter { !$0.isEmpty }.joined(separator: " · ")
    }

    /// 「지난 칼럼」 — 맨 위 새 칼럼 한 편과 「많이 읽은 칼럼」에 나온 글은 뺀다(웹 ColumnsList)
    static func older(_ r: TogetherColumnsReply) -> [TogetherColumnCard] {
        let popular = Set((r.popular ?? []).map(\.id))
        return Array((r.columns ?? []).dropFirst()).filter { !popular.contains($0.id) }
    }

    /// 베타 안내를 띄울까 — 응답의 synthetic 이거나 글의 필자·단체가 synthetic 일 때
    static func beta(_ flags: Bool?...) -> Bool { flags.contains { $0 == true } }

    /// 후원 이야기 분류 — lib/together/constants.ts TOGETHER_STORY_CATEGORIES 와 같다. 빈 key = 전체
    static let categories: [(key: String, label: String, desc: String)] = [
        ("", "전체", "믿을 수 있는 단체가 전하는 이야기예요. 후원은 단체와 직접 하게 돼요."),
        ("small_church", "미자립 교회", "스스로 운영이 어려운 작은 교회들의 이야기예요."),
        ("neighbor", "어려운 이웃", "홀로 사는 어르신, 한부모 가정 등 도움이 필요한 이웃의 이야기예요."),
        ("next_gen", "다음세대", "아이들과 청소년을 돌보는 곳의 이야기예요."),
        ("mission", "선교지", "해외 선교지에서 전해 온 이야기예요."),
    ]

    static func categoryLabel(_ key: String?) -> String? {
        guard let key, !key.isEmpty else { return nil }
        return categories.first { $0.key == key }?.label
    }

    /// 「필요한 것」 한 줄 — 줄바꿈을 펴고 40자에서 자른다
    static func needsLine(_ needs: String?) -> String? {
        let flat = (needs ?? "").split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        guard !flat.isEmpty else { return nil }
        return "필요한 것: " + (flat.count > 40 ? String(flat.prefix(40)) + "…" : flat)
    }

    /// 잠금 안내 — 서버 문장이 있으면 그것을(앱 호스트 문구), 없으면 기본 문장
    static func lockedText(_ serverError: String?) -> String {
        let t = (serverError ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? lockedFallback : t
    }

    /// 「오늘 나에게」 — 빈 문자열이면 칸을 그리지 않는다(nil)
    static func ask(_ raw: String?) -> String? {
        let t = (raw ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? nil : t
    }

    /// 소식 카드 윗줄 — 「3번째 소식 · 12월 23일」
    static func storyHead(_ s: TogetherStoryCard) -> String {
        [s.seriesNo.map { "\($0)번째 소식" } ?? "", s.publishedAt.map(CommonDate.monthDay) ?? ""].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    /// 소식 카드 아랫줄 — 필요한 것 · 함께 기도하는 사람 수(금액·순위는 없다)
    static func storyMeta(_ s: TogetherStoryCard) -> String {
        let pray = (s.prayCount ?? 0) > 0 ? "함께 기도하는 사람 \((s.prayCount ?? 0).formatted())" : ""
        return [needsLine(s.needs) ?? "", pray].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    /// 공유 주소 — 웹과 같은 경로(앱 호스트). 받은 사람이 미리 보기 회원이 아니면 서버가 404 를 준다
    static func shareURL(_ route: TogetherRoute, origin: URL = ApiClient.shared.origin) -> URL? {
        let path: String
        switch route {
        case .column(let id): path = "/together/columns/" + TogetherApi.escape(id)
        case .story(let id): path = "/together/stories/" + TogetherApi.escape(id)
        case .author(let id): path = "/together/authors/" + TogetherApi.escape(id)
        case .series(let id): path = "/together/series/" + TogetherApi.escape(id)
        case .saved: path = "/together/saved"
        }
        return URL(string: origin.absoluteString + path)
    }

    /// 그 구절 퀴즈 — 웹 quizHref 와 같은 진입(/?retry=)
    static func quizPath(_ verseId: Int) -> String { "/?retry=\(verseId)" }
}

/// 베타 안내 띠의 색 — 새 색 상수는 여기뿐이다(계약 문서). 라이트는 문서 값 그대로, 다크는 같은 호박색 결로 대비 4.5:1 이상
/// (글자 0xFDE9B8 / 바탕 0x3A2A08 ≈ 11:1, 배지 흰 글자 / 0x8A5A12 ≈ 5.9:1 — 배지는 두 모드가 같다).
enum TogetherBetaPalette {
    static let bg = Bq.dynamic(light: 0xFFF6DF, dark: 0x3A2A08)
    static let border = Bq.dynamic(light: 0xE6C97A, dark: 0x7A5A1A)
    static let text = Bq.dynamic(light: 0x5C3D0C, dark: 0xFDE9B8)
    static let badgeBg = Bq.rgb(0x8A5A12)
    static let badgeText = Color.white
}
