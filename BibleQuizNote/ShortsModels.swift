import Foundation
import UIKit

// 말씀 쇼츠 — 안드로이드 1.1.23 ShortsModels.kt 의 iOS 판. 계약: docs/SHORTS-CONTRACT-20261129.md §2·§4·§7.
// 서버 응답 모양·문구·순수 규칙은 안드로이드와 같게 적는다(ShortsTests 가 잠근다).

struct ShortsItem: Decodable, Equatable, Identifiable {
    var verseId: Int
    var bookId: Int
    var bookName: String = ""
    var chapter: Int
    var verse: Int
    var verseEnd: Int? = nil
    var ref: String
    var text: String
    var translation: String = ""
    /// start | curated | season | popular | fallback
    var source: String = "fallback"
    var likeCount: Int = 0
    var liked: Bool = false
    var noteCount: Int = 0

    var id: Int { verseId }

    init(verseId: Int, bookId: Int, bookName: String = "", chapter: Int, verse: Int, verseEnd: Int? = nil, ref: String, text: String,
         translation: String = "", source: String = "fallback", likeCount: Int = 0, liked: Bool = false, noteCount: Int = 0) {
        self.verseId = verseId; self.bookId = bookId; self.bookName = bookName; self.chapter = chapter; self.verse = verse
        self.verseEnd = verseEnd; self.ref = ref; self.text = text; self.translation = translation; self.source = source
        self.likeCount = likeCount; self.liked = liked; self.noteCount = noteCount
    }

    private enum K: String, CodingKey { case verseId, bookId, bookName, chapter, verse, verseEnd, ref, text, translation, source, likeCount, liked, noteCount }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: K.self)
        verseId = try c.decode(Int.self, forKey: .verseId)
        bookId = try c.decode(Int.self, forKey: .bookId)
        bookName = try c.decodeIfPresent(String.self, forKey: .bookName) ?? ""
        chapter = try c.decode(Int.self, forKey: .chapter)
        verse = try c.decode(Int.self, forKey: .verse)
        verseEnd = try c.decodeIfPresent(Int.self, forKey: .verseEnd)
        ref = try c.decode(String.self, forKey: .ref)
        text = try c.decode(String.self, forKey: .text)
        translation = try c.decodeIfPresent(String.self, forKey: .translation) ?? ""
        source = try c.decodeIfPresent(String.self, forKey: .source) ?? "fallback"
        likeCount = try c.decodeIfPresent(Int.self, forKey: .likeCount) ?? 0
        liked = try c.decodeIfPresent(Bool.self, forKey: .liked) ?? false
        noteCount = try c.decodeIfPresent(Int.self, forKey: .noteCount) ?? 0
    }
}

struct ShortsFeed: Decodable, Equatable {
    var dateKst: String = ""
    var items: [ShortsItem] = []
    var nextCursor: String? = nil

    init(dateKst: String = "", items: [ShortsItem] = [], nextCursor: String? = nil) {
        self.dateKst = dateKst; self.items = items; self.nextCursor = nextCursor
    }

    private enum K: String, CodingKey { case dateKst, items, nextCursor }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: K.self)
        dateKst = try c.decodeIfPresent(String.self, forKey: .dateKst) ?? ""
        items = try c.decodeIfPresent([ShortsItem].self, forKey: .items) ?? []
        nextCursor = try c.decodeIfPresent(String.self, forKey: .nextCursor)
    }
}

/// 좋아요 응답 {liked, likeCount}
struct ShortsLikeReply: Decodable { var liked: Bool?; var likeCount: Int? }

/// 열린 시트 — 나눔(기존 VerseNotesCardView)·해설(기존 DeeperCardView)
/// 나눔·해설·구절 카드(「…」, 말씀 순환 2-1)
enum ShortsSheetKind: String { case notes, deeper, card }

struct ShortsSheetTarget: Identifiable, Equatable {
    var kind: ShortsSheetKind
    var verseId: Int
    var id: String { "\(kind.rawValue)-\(verseId)" }
}

/// 넘기는 장의 배열 — 안드로이드 ShortsPages 와 같다. 「오늘의 말씀」 10절 뒤 끝 카드 한 장(더 있을 때), 맨 끝에 꼬리 한 장(끝·실패·받는 중).
struct ShortsPages: Equatable {
    enum Kind: Equatable { case item(Int), summary, tail }
    static let today = 10

    var items: Int
    var tail: Bool

    /// 10절을 넘게 받았을 때만 10번째 뒤에 끝 카드(「더 넘기기」). 10절 이하면 꼬리가 끝 카드다
    var summaryAt: Int? { items > Self.today ? Self.today : nil }
    var count: Int { items == 0 ? 0 : items + (summaryAt != nil ? 1 : 0) + (tail ? 1 : 0) }

    func kind(_ page: Int) -> Kind {
        if let s = summaryAt {
            if page == s { return .summary }
            if page > s && page - 1 < items { return .item(page - 1) }
            if page < s && page < items { return .item(page) }
            return .tail
        }
        return page < items ? .item(page) : .tail
    }

    func pageOf(item: Int) -> Int { item + ((summaryAt.map { item >= $0 } ?? false) ? 1 : 0) }
}

/// 쇼츠 한 장의 겉모습 — 순수 계산. 안드로이드 ShortsLook 의 값을 pt 로 그대로 옮겼다.
enum ShortsLook {
    /// 본문 글자 크기 — 짧은 절 30 → 긴 절 22, 그 사이는 길이에 비례
    static let maxPt: CGFloat = 30
    static let minPt: CGFloat = 22
    static let shortChars = 40
    static let longChars = 160

    static func fontPt(_ length: Int) -> CGFloat {
        if length <= shortChars { return maxPt }
        if length >= longChars { return minPt }
        return maxPt - (maxPt - minPt) * CGFloat(length - shortChars) / CGFloat(longChars - shortChars)
    }

    /// 배경 그림을 쓸까 — 대비 높이기·투명도 줄이기면 그림 없이 단색+짙은 글자
    static func useBackground(highContrast: Bool, reduceTransparency: Bool, hasImages: Bool) -> Bool {
        hasImages && !highContrast && !reduceTransparency
    }

    /// 어두운 겹침막(검정 알파) — (위치 0~1, 알파). 글자가 맨 위부터 놓이므로 화면 전체가 textZoneAlpha 이상(안드로이드 1.1.22)
    static let scrim: [(at: CGFloat, alpha: Double)] = [(0, 0.55), (1, 0.62)]
    /// 맨 위 줄(✕·진행 막대·출처) 밑의 옅은 겹침막
    static let topScrim: [(at: CGFloat, alpha: Double)] = [(0, 0.45), (1, 0)]
    static let textTop: CGFloat = 0
    static let textZoneAlpha = 0.55
    /// 오른쪽 단추 원·보조 알약·「말씀 | 영상」 전환·소리 단추의 바탕(검정 알파) — 안드로이드 ShortsLook.BUTTON_ALPHA
    static let buttonAlpha = 0.55
    /// ✕ 단추 바탕(검정 알파) — 안드로이드 Shorts.kt CloseButton
    static let closeAlpha = 0.35
    /// 맨 위 줄 단추(✕·전환 칸·소리)의 높이 — 안드로이드 BqTokens.MinTouch 48dp
    static let topControl: CGFloat = 48
    /// 위 겹침막 높이(안전 영역 아래로) — 안드로이드 120dp
    static let topScrimHeight: CGFloat = 120
    /// 영상 쇼츠 아래 겹침막 — 투명 → 검정 0.55, 높이 200(안드로이드 ShortsVideoFeed.kt VideoPage)
    static let videoBottomScrimHeight: CGFloat = 200
    static let videoBottomScrimAlpha = 0.55
    /// 그림 위 주 알약(흰 바탕)의 글자색 — 안드로이드 BqTokens.Sage800
    static let primaryPillInk: UInt32 = 0x333C2E

    /// 한 화면에 다 들어가도록 줄일 때의 바닥 — 이보다 작아야 들어가면 이 크기로 그리고 넘치는 끝은 자른다(스크롤은 없다)
    static let fitMinPt: CGFloat = 10
    /// 맞춤 크기를 고르는 눈금
    static let fitStepPt: CGFloat = 0.5

    /// 한 화면 맞춤 — maxPt 에서 minPt 까지 0.5 눈금 가운데 fits 가 참인 가장 큰 크기. 어느 것도 안 맞으면 minPt.
    /// fits 는 글자가 클수록 거짓이 되는 단조 판정이라고 보고 이분 탐색한다(안드로이드 ShortsLook.fitSp 와 같은 규칙).
    static func fitPt(_ maxPt: CGFloat, minPt: CGFloat = fitMinPt, fits: (CGFloat) -> Bool) -> CGFloat {
        if maxPt <= minPt { return minPt }
        let steps = Int((maxPt - minPt) / fitStepPt)
        let at = { (i: Int) -> CGFloat in maxPt - CGFloat(i) * fitStepPt }
        if fits(maxPt) { return maxPt }
        var lo = 0, hi = steps + 1 // lo: 안 맞는 것이 확인된 눈금, hi: 맞는 첫 눈금 후보(steps+1 = 바닥)
        while hi - lo > 1 {
            let mid = (lo + hi) / 2
            if fits(at(mid)) { hi = mid } else { lo = mid }
        }
        return hi > steps ? minPt : at(hi)
    }

    private static func lin(_ c: Double) -> Double { c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }

    /// WCAG 대비 — 흰 글자 vs (흰 배경 위 검정 alpha 겹침) 최악의 경우
    static func whiteTextContrastOverWorstCase(_ alpha: Double) -> Double {
        let l = lin(1.0 - alpha)
        return 1.05 / (l + 0.05)
    }

    /// 본문 줄 간격 — 글자 크기에 비례(안드로이드 lineHeight 1.6em 에 가깝게)
    static func lineSpacing(_ pt: CGFloat) -> CGFloat { (pt * 0.4).rounded() }

    static let verseFontName = "GowunDodum-Regular"

    static func verseFont(_ pt: CGFloat) -> UIFont { UIFont(name: verseFontName, size: pt) ?? .systemFont(ofSize: pt) }

    /// 본문이 [width] 폭에서 차지하는 높이 — 화면이 그리는 것과 같은 글꼴·줄 간격·어절 단위 줄바꿈
    static func textHeight(_ text: String, pt: CGFloat, width: CGFloat) -> CGFloat {
        let p = NSMutableParagraphStyle()
        p.lineSpacing = lineSpacing(pt)
        p.lineBreakMode = .byWordWrapping
        p.lineBreakStrategy = .hangulWordPriority
        let s = NSAttributedString(string: text, attributes: [.font: verseFont(pt), .paragraphStyle: p])
        let r = s.boundingRect(with: CGSize(width: max(width, 1), height: .greatestFiniteMagnitude),
                               options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil)
        return ceil(r.height)
    }
}

/// 쇼츠 배경 그림 — 같은 구절은 늘 같은 그림(verseId % 30, 0부터 → shorts_bg_01). 그림이 없으면 nil(단색)
enum ShortsBackgrounds {
    static let count = 30
    static let names: [String] = (1...count).map { String(format: "shorts_bg_%02d", $0) }

    static func name(forVerse verseId: Int, names: [String] = names) -> String? {
        guard !names.isEmpty else { return nil }
        let n = names.count
        return names[((verseId % n) + n) % n]
    }

    /// 에셋 카탈로그에 그림이 실렸는가 — 한 번만 본다
    static let available: Bool = UIImage(named: names[0]) != nil
}

enum ShortsCopy {
    /// 듣기 단추의 읽기 이름 — 받는 중·읽는 중·멈춤(안드로이드 Shorts SideButtons)
    static func audioDescription(loading: Bool, playing: Bool) -> String {
        if loading { return "듣기 정지, 불러오는 중" }
        return playing ? "듣기 정지" : "듣기"
    }
    static let offTitle = "잠시 쉬어 가요"
    static var offBody: String { bqCopy("말씀 쇼츠를 잠시 정리하고 있어요. 조금 뒤에 다시 와 주세요.") }
    static let end = "오늘 말씀을 다 봤어요"
    static let empty = "오늘 볼 말씀을 준비하고 있어요. 잠시 뒤에 다시 와 주세요."
    static let likeFailed = "좋아요를 저장하지 못했어요. 잠시 뒤에 다시 눌러 주세요."
    static let likeOffline = "연결이 끊겨 좋아요를 저장하지 못했어요."
    static let likeLimit = "좋아요를 너무 빨리 눌렀어요. 잠시 뒤에 다시 눌러 주세요."
    static let login = "로그인하면 마음에 닿은 말씀에 좋아요를 남길 수 있어요."
    static let audioFailed = "음성을 불러오지 못했어요. 연결을 확인하고 다시 들어 보세요."
    static let feedFailed = "말씀을 불러오지 못했어요. 잠시 후 다시 시도해 주세요."
    static let close = "쇼츠 닫기"
    static let memorize = "퀴즈로 풀어보기"
    static let more = "더 넘기기"
    static let quizLiked = "담은 구절로 퀴즈 풀기"
    static let homeTitle = "말씀 쇼츠"
    static let homeLine = "한 장에 한 절씩 넘겨 읽어요"
    /// 홈 표지 카드(12-14 사용자) — 쇼츠가 영상으로 열리므로 특정 구절을 내세우지 않는다. 안드로이드 ShortsCopy.COVER_TITLE·COVER_TEXT 와 같은 글자
    static var coverTitle: String { bqCopy("말씀 쇼츠 보기") }
    static var coverText: String { bqCopy("짧은 영상과 말씀 구절을 쇼츠로 만나 보세요") }
    /// 표지 카드 배지(12-18 사용자 시안 C) — 안드로이드 ShortsCopy.COVER_BADGE 와 같은 글자
    static let coverBadge = "재미있는 성경이야기"
    static let hintIcon = "🎬"
    static var hintTitle: String { bqCopy("말씀 쇼츠는 한 장에 한 절씩 넘겨 읽는 곳이에요") }
    static let hintBody = "위로 밀면 다음 말씀이 나와요. 마음에 닿은 구절은 오른쪽 ♡ 로 표시하고, 나눔과 해설도 그 옆 단추로 열어요."
    /// 성경 탭 구절 메뉴(안드로이드 VERSE_ACTION_SHORTS)
    static var bibleAction: String { bqCopy("🎬 쇼츠로 보기") }

    static func summary(read: Int, liked: Int) -> String { "오늘 \(read)절을 읽었어요 · 마음에 담은 구절 \(liked)" }
    static func progress(_ n: Int) -> String { "오늘의 말씀 \(n)/\(ShortsPages.today)" }
    /// 그 구절 빈칸 퀴즈 — 안드로이드와 같은 경로(/?mode=quiz&verse=). iOS 는 AppRoute.of 가 .quiz(.picked(verseId:recite:)) 로 읽는다(새 문제 한도로 그 절)
    static func memorizePath(_ verseId: Int) -> String { "/?mode=quiz&verse=\(verseId)" }
    static func memorizeEntry(_ verseId: Int) -> QuizEntry? {
        if case .quiz(let e) = AppRoute.of(memorizePath(verseId)) { return e }
        return nil
    }
    /// 성경 탭 「쇼츠로 보기」 — 그 절부터
    static func startPath(_ verseId: Int) -> String { "/shorts?start=\(verseId)" }
    /// 쇼츠의 「로그인하기」 — 로그인을 마치면 그 절 쇼츠로 돌아온다(안드로이드 ShortsCopy.loginPath, iOS 는 LoginNext 가 연다)
    static func loginPath(_ verseId: Int) -> String {
        "/login?next=" + (startPath(verseId).addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "")
    }
    /// 오른쪽 「더 보기」(구절 카드) 단추 그림 — 안드로이드와 같은 가운데 말줄임표 U+22EF
    static let moreGlyph = "\u{22EF}"
    static func pageDescription(_ item: ShortsItem) -> String {
        "\(item.ref), \(item.text), 좋아요 \(item.likeCount)개" + (item.liked ? ", 누름" : "")
    }

    /// 출처 표지 — 고정 대체 목록(fallback)은 표지를 달지 않는다
    static func sourceLabel(_ source: String) -> String? {
        switch source {
        case "curated": return "오늘의 말씀"
        case "season": return "절기 말씀"
        case "popular": return "많이 좋아한 구절"
        case "start": return "고른 구절"
        default: return nil
        }
    }

    static func likeDescription(_ count: Int, liked: Bool) -> String { "좋아요 \(count)개" + (liked ? ", 누름" : "") }
    static func notesDescription(_ count: Int) -> String { "나눔 \(count)개" }

    /// 공유 글 — 본문은 넣지 않는다(계약 §4). ?s=shorts 는 웹 장 화면의 공유 표지(안드로이드 1.1.23)
    /// 공유 주소 — 그 구절 + 내 회원 코드의 짧은 주소 /v/(말씀 순환 3-1). 받는 사람은 그 구절 빈칸 하나로 착륙한다
    static func shareURL(_ item: ShortsItem, origin: String, userCode: String?) -> String {
        ShortLink.verseURL(origin: origin, verseId: item.verseId, userCode: userCode)
    }

    static func shareText(_ item: ShortsItem, origin: String, userCode: String?) -> String {
        "\(item.ref) — 성경 퀴즈 노트\n\(shareURL(item, origin: origin, userCode: userCode))"
    }

    /// 피드 경로 — start 는 첫 요청에만(계약 §2.1), cursor 가 있으면 싣지 않는다
    static func feedPath(cursor: String?, start: Int?) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-_.~")
        if let c = cursor { return "/api/shorts/feed?cursor=" + (c.addingPercentEncoding(withAllowedCharacters: allowed) ?? c) }
        if let s = start { return "/api/shorts/feed?start=\(s)" }
        return "/api/shorts/feed"
    }

    /// `/shorts?start=45318` 의 start — 숫자 1~6자리만
    static func start(fromQuery raw: String?) -> Int? {
        guard let raw, raw.range(of: #"^\d{1,6}$"#, options: .regularExpression) != nil, let n = Int(raw), n > 0 else { return nil }
        return n
    }
}

/// 첫 진입 코치마크 — 웹에 화면이 없어 공용 안내 목록(Onboarding.Hint) 밖에 둔다(안드로이드 AppHint.ShortsFirst, 키 onboarding/shorts.first).
/// 환영 안내 뒤에만 · 처음 보인 순간 기록 · 「앱 사용법 다시 보기」로 초기화.
enum ShortsCoachMark {
    static let id = "shorts.first"
    /// Onboarding.storeKey(id) 와 같은 모양(onboarding.<id>) — 시험이 둘을 같게 잠근다
    static let key = "onboarding.shorts.first"

    static func shouldShow(introSeen: Bool, seen: Bool, showing: Bool) -> Bool {
        guard introSeen else { return false }
        return showing || !seen
    }

    /// 화면이 열릴 때 한 번 — 보일 차례면 바로 본 것으로 적고 참을 돌려준다
    static func takeTurn(introSeen: Bool, defaults: UserDefaults = .standard) -> Bool {
        guard shouldShow(introSeen: introSeen, seen: defaults.bool(forKey: key), showing: false) else { return false }
        defaults.set(true, forKey: key)
        return true
    }
}

/// 서버 호출 — 시험은 가짜로 바꾼다
struct ShortsNet {
    var get: (String) async -> ApiResult
    var like: (_ verseId: Int, _ on: Bool) async -> ApiResult
    /// 영상 시청 기록(12-14, POST /api/shorts/videos/view) — 시험은 바꿔 끼운다
    var post: (_ path: String, _ body: [String: String]) async -> ApiResult = { path, body in await ApiClient.shared.postJSON(path, body) }

    static let live = ShortsNet(
        get: { await ApiClient.shared.get($0) },
        like: { id, on in
            let path = "/api/verses/\(id)/like"
            // 본문은 읽지 않는다 — 앱은 {} 를 보낸다(계약 §7-1)
            return on ? await ApiClient.shared.postJSON(path, [:]) : await CommonApi.deleteJSON(path, [:])
        })
}

/// 듣기 — 성경 탭과 같은 엔진(Narrator)·같은 경로(TTSPath.bible). 시험은 가짜로 바꾼다
struct ShortsAudio {
    var current: @MainActor () -> Int?
    var play: @MainActor (_ verseId: Int, _ title: String) -> Void
    var stop: @MainActor () -> Void

    static let live = ShortsAudio(
        current: { Narrator.shared.current },
        play: { id, title in Narrator.shared.play(verses: [(id, TTSPath.bible(id))], title: title, options: Narrator.Options(speed: 0.9)) },
        stop: { Narrator.shared.stop() })
    static let silent = ShortsAudio(current: { nil }, play: { _, _ in }, stop: {})
}

/// 말씀 쇼츠 — 세로로 넘기는 한 절 한 장. GET /api/shorts/feed(손님도) · POST/DELETE /api/verses/:id/like.
/// 안드로이드 ShortsViewModel 과 같은 흐름(미리 받기·낙관적 좋아요·bad_cursor 복구·끝 카드 집계).
@MainActor
final class ShortsModel: ObservableObject {
    static let prefetchLeft = 3

    @Published private(set) var items: [ShortsItem] = []
    @Published private(set) var nextCursor: String?
    /// 첫 묶음을 받았는가 — 받기 전에는 장을 그리지 않는다
    @Published private(set) var loaded = false
    @Published private(set) var loading = false
    @Published private(set) var loadingMore = false
    /// 503 shorts_off — 「잠시 쉬어 가요」
    @Published private(set) var off = false
    /// 첫 묶음 실패 — 다시 시도 단추
    @Published private(set) var error: String?
    /// 다음 묶음 실패 — 마지막 장에 다시 시도 단추
    @Published private(set) var moreError: String?
    /// 보고 있는 구절(items 의 위치)
    @Published private(set) var page = 0
    /// 진행 중인 좋아요 — 연타는 한 건만
    @Published private(set) var liking: Set<Int> = []
    @Published private(set) var notice: String?
    /// 손님이 좋아요를 눌렀다 — 로그인 안내
    @Published private(set) var loginPrompt = false
    /// 이번에 본 절(끝 카드 「오늘 n절을 읽었어요」)
    @Published private(set) var seen: Set<Int> = []
    /// 이번에 좋아요한 절 — 누른 순서대로(끝 카드 「담은 구절로 퀴즈 풀기」는 마지막 것)
    @Published private(set) var likedNow: [Int] = []
    /// 듣기를 이 화면이 시작한 절
    @Published private(set) var audioVerse: Int?

    private let net: ShortsNet
    private let audio: ShortsAudio
    private let start: Int?
    private let loggedInSource: @MainActor () -> Bool?
    /// 서버가 알려 준 로그인 여부(401·성공) — 있으면 이쪽이 먼저
    private var loggedInKnown: Bool?
    private var generation = 0

    init(net: ShortsNet = .live, audio: ShortsAudio = .live, start: Int? = nil, loggedIn: @escaping @MainActor () -> Bool? = { nil }) {
        self.net = net
        self.audio = audio
        self.start = start
        self.loggedInSource = loggedIn
    }

    var ended: Bool { loaded && nextCursor == nil && moreError == nil }
    var pages: ShortsPages { ShortsPages(items: items.count, tail: !items.isEmpty && (ended || moreError != nil || loadingMore)) }
    var pageCount: Int { pages.count }
    private var loggedIn: Bool? { loggedInKnown ?? loggedInSource() }

    private static func code(_ r: ApiResult) -> String? { if case .http(_, let e) = r { return e?.code }; return nil }
    private static func status(_ r: ApiResult) -> Int? { if case .http(let s, _) = r { return s }; return nil }
    private static func isOff(_ r: ApiResult) -> Bool { status(r) == 503 && code(r) == "shorts_off" }
    /// 400 bad_cursor — 그 cursor 를 버리고 첫 묶음부터(계약 §7-2)
    private static func isBadCursor(_ r: ApiResult) -> Bool { status(r) == 400 && code(r) == "bad_cursor" }
    private static func decode(_ r: ApiResult) -> ShortsFeed? {
        if case .ok(_, let data) = r { return ApiClient.decode(ShortsFeed.self, data) }
        return nil
    }

    /// 화면이 열릴 때 한 번 — 이미 받았으면 그대로
    func open() async {
        guard !loaded, !loading else { return }
        await load(cursor: nil, restoreVerse: nil)
    }

    func retry() async {
        error = nil; off = false
        await load(cursor: nil, restoreVerse: nil)
    }

    private func load(cursor: String?, restoreVerse: Int?) async {
        generation += 1
        let mine = generation
        loading = true; error = nil
        let r = await net.get(ShortsCopy.feedPath(cursor: cursor, start: start))
        guard mine == generation else { return }
        let feed = Self.decode(r)
        if feed == nil, cursor != nil, Self.isBadCursor(r) { await load(cursor: nil, restoreVerse: restoreVerse); return }
        guard let feed else {
            loading = false
            off = Self.isOff(r)
            error = off ? nil : CommonApi.message(r, ShortsCopy.feedFailed)
            return
        }
        var known = Set<Int>()
        let list = feed.items.filter { known.insert($0.verseId).inserted }
        items = list
        nextCursor = feed.nextCursor
        loaded = true; loading = false; loadingMore = false; moreError = nil
        page = restoreVerse.flatMap { v in list.firstIndex { $0.verseId == v } } ?? 0
        remember(page)
        await maybeLoadMore()
    }

    /// 끝에서 3장 남으면 다음 묶음을 미리 받는다(계약 §4)
    func maybeLoadMore() async {
        guard loaded, !loadingMore, nextCursor != nil, moreError == nil else { return }
        guard items.count - 1 - page <= Self.prefetchLeft else { return }
        await loadMore()
    }

    func loadMore() async {
        guard let cursor = nextCursor, !loadingMore else { return }
        loadingMore = true; moreError = nil
        let mine = generation
        let r = await net.get(ShortsCopy.feedPath(cursor: cursor, start: start))
        guard mine == generation else { return }
        let feed = Self.decode(r)
        if feed == nil, Self.isBadCursor(r) {
            // 이어 받을 cursor 가 거절됐다 — 첫 묶음부터 다시, 보던 절이 거기 있으면 그 자리로
            loadingMore = false
            let watching = items.indices.contains(page) ? items[page].verseId : nil
            await load(cursor: nil, restoreVerse: watching)
            return
        }
        guard let feed else {
            loadingMore = false
            moreError = Self.isOff(r) ? ShortsCopy.offBody : CommonApi.message(r, ShortsCopy.feedFailed)
            return
        }
        var known = Set(items.map(\.verseId))
        let fresh = feed.items.filter { known.insert($0.verseId).inserted }
        items += fresh
        nextCursor = feed.nextCursor
        loadingMore = false
        // 받은 묶음이 모두 이미 본 절이면(자정 넘김 등) 바로 다음 묶음으로
        await maybeLoadMore()
    }

    func retryMore() async { moreError = nil; await loadMore() }

    /// 화면의 장 번호로 — 구절 장이면 자리를 적고, 끝 카드·꼬리 장은 듣기만 멈춘다
    func onPageIndex(_ index: Int) async {
        switch pages.kind(index) {
        case .item(let i):
            guard i != page else { return }
            stopAudio()
            page = i
            notice = nil; loginPrompt = false
            remember(i)
        default:
            stopAudio()
            notice = nil; loginPrompt = false
        }
        await maybeLoadMore()
    }

    private func remember(_ i: Int) {
        guard items.indices.contains(i) else { return }
        seen.insert(items[i].verseId)
    }

    private func update(_ verseId: Int, _ change: (inout ShortsItem) -> Void) {
        guard let i = items.firstIndex(where: { $0.verseId == verseId }) else { return }
        change(&items[i])
    }

    // MARK: 좋아요 — 낙관적 갱신, 실패하면 되돌린다

    func toggleLike(_ verseId: Int) async {
        guard let before = items.first(where: { $0.verseId == verseId }), !liking.contains(verseId) else { return }
        if loggedIn == false { loginPrompt = true; notice = nil; return }
        let want = !before.liked
        let guess = max(0, before.likeCount + (want ? 1 : -1))
        liking.insert(verseId); notice = nil; loginPrompt = false
        update(verseId) { $0.liked = want; $0.likeCount = guess }
        let r = await net.like(verseId, want)
        liking.remove(verseId)
        let revert = { self.update(verseId) { $0.liked = before.liked; $0.likeCount = before.likeCount } }
        if case .ok(_, let data) = r, let reply = ApiClient.decode(ShortsLikeReply.self, data),
           let liked = reply.liked, let count = reply.likeCount, count >= 0 {
            loggedInKnown = true
            update(verseId) { $0.liked = liked; $0.likeCount = count }
            likedNow.removeAll { $0 == verseId }
            if liked { likedNow.append(verseId) }
            return
        }
        revert()
        switch r {
        case .http(401, _): loggedInKnown = false; loginPrompt = true
        case .http(429, _): notice = ShortsCopy.likeLimit
        case .network: notice = ShortsCopy.likeOffline
        // like_unavailable(503)·verse_not_found(404)·모르는 code — 서버가 준 문장을 그대로(없으면 기본 문장)
        default: notice = CommonApi.message(r, ShortsCopy.likeFailed)
        }
    }

    /// 영상 쇼츠에서 누른 좋아요를 이 피드에도 — 같은 절이 피드에 있을 때만(서버가 준 값 그대로)
    func applyLike(_ verseId: Int, liked: Bool, count: Int) {
        guard items.contains(where: { $0.verseId == verseId }), count >= 0 else { return }
        update(verseId) { $0.liked = liked; $0.likeCount = count }
        likedNow.removeAll { $0 == verseId }
        if liked { likedNow.append(verseId) }
    }

    /// 두 번 두드리기 — 좋아요만 한다(이미 눌렀으면 취소하지 않는다). 참이면 화면은 하트를 피운다.
    /// 요청은 [send] 로 넘겨 화면이 Task 로 돌린다(시험은 바로 기다린다).
    func likeByDoubleTap(_ verseId: Int, send: (@escaping () async -> Void) -> Void) -> Bool {
        guard let item = items.first(where: { $0.verseId == verseId }) else { return false }
        if item.liked { return true }
        if loggedIn == false { loginPrompt = true; notice = nil; return false }
        send { await self.toggleLike(verseId) }
        return true
    }

    func dismissNotice() { notice = nil; loginPrompt = false }

    /// 나눔 시트를 닫았다 — 그 절의 나눔 수를 다시 읽는다(계약 §7-8: GET /api/notes?verseId=&page=0 의 total)
    func refreshNoteCount(_ verseId: Int) async {
        guard case .ok(_, let data) = await net.get("/api/notes?verseId=\(verseId)&page=0"),
              let page = ApiClient.decode(NotesPage.self, data), let total = page.total, total >= 0 else { return }
        update(verseId) { $0.noteCount = total }
    }

    // MARK: 듣기 — 자동 재생 없음, 넘기면 멈춘다

    func isPlaying(_ verseId: Int) -> Bool { audioVerse == verseId && audio.current() == verseId }

    func toggleAudio(_ verseId: Int) {
        if isPlaying(verseId) { stopAudio(); return }
        guard let item = items.first(where: { $0.verseId == verseId }) else { return }
        stopAudio()
        audioVerse = verseId
        audio.play(verseId, item.ref)
    }

    func stopAudio() {
        guard audioVerse != nil else { return }
        if audio.current() == audioVerse { audio.stop() }
        audioVerse = nil
    }
}

/// 홈의 쇼츠 표지 카드 — 오늘 첫 구절(피드 첫 묶음의 첫 절)의 그림·첫 줄. 프로세스 안에서 10분 동안 다시 쓴다.
/// 사용자별 칸(liked)은 쓰지 않는다.
@MainActor
enum ShortsCover {
    struct Cover: Equatable { var verseId: Int; var ref: String; var text: String; var count: Int }
    enum Outcome: Equatable { case cover(Cover), empty, off, failed }
    static let ttl: TimeInterval = 10 * 60

    private static var memo: (at: Date, cover: Cover)?

    static func fresh(now: Date = Date()) -> Cover? {
        guard let m = memo, now.timeIntervalSince(m.at) >= 0, now.timeIntervalSince(m.at) < ttl else { return nil }
        return m.cover
    }

    static func remember(_ c: Cover?, now: Date = Date()) { memo = c.map { (now, $0) } }

    /// 마지막으로 받은 표지 구절(기기 저장, 12-15 사용자 신고 2차) — 앱을 열 때 피드를 기다리지 않고 그 그림을 바로 그린다.
    /// 한 번 그린 그림은 그 화면에서 바꾸지 않는다(새로 받은 구절은 다음 실행에). 안드로이드 ShortsCover.lastVerse 와 같다.
    private nonisolated static let kVerse = "bq.shorts.coverVerse"
    nonisolated static func lastVerse(_ d: UserDefaults = .standard) -> Int? { let v = d.integer(forKey: kVerse); return v > 0 ? v : nil }
    nonisolated static func saveVerse(_ v: Int, _ d: UserDefaults = .standard) { d.set(v, forKey: kVerse) }
    nonisolated static func keepShown(_ shown: Int?, _ loaded: Int?) -> Int? { shown ?? loaded }

    static func load(net: ShortsNet = .live) async -> Outcome {
        if let c = fresh() { return .cover(c) }
        let r = await net.get("/api/shorts/feed")
        if case .http(503, let e) = r, e?.code == "shorts_off" { return .off }
        guard case .ok(_, let data) = r, let feed = ApiClient.decode(ShortsFeed.self, data) else { return .failed }
        guard let first = feed.items.first else { return .empty }
        let c = Cover(verseId: first.verseId, ref: first.ref, text: first.text, count: feed.items.count)
        remember(c)
        return .cover(c)
    }
}
