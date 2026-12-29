import AVFoundation
import SwiftUI
import UIKit

// 영상 쇼츠 — 말씀 쇼츠 화면 안의 「영상」 피드(2026-12-13 사용자 결정). 계약: docs/SHORTS-VIDEO-CONTRACT-20261213.md §2·§3.
// 안드로이드와 같은 글자·같은 동작. GET /api/shorts/videos(손님도) 를 화면을 열 때 한 번 받아 items 가 1개 이상일 때만 「말씀 | 영상」 전환을 보인다.
// 503(shorts_video_off·shorts_video_unavailable)·404(옛 서버)·빈 목록·받기 실패는 모두 전환을 숨긴다(오류 화면 없음).
// 영상·포스터는 공개 R2(https, MediaFetcher.publicAudioHost)의 불변 파일 — 서명·쿠키 없이 받은 주소를 그대로 쓴다(ATS 기본 허용).

/// 서버 응답의 한 편 — { id, verseId, ref, hook, seconds, width, height, videoUrl, posterUrl }
struct ShortsVideoItem: Decodable, Equatable, Identifiable {
    var id: String
    /// 서비스 역본의 절 id — 없으면 nil(그때 좋아요·「영상 해설」 연결만 뺀다)
    var verseId: Int?
    var ref: String
    var hook: String = ""
    var seconds: Double = 0
    var width: Int = 1080
    var height: Int = 1920
    var videoUrl: String
    var posterUrl: String = ""
    /// 12-14 서버가 더함 — 말씀 피드와 같은 첫 상태. 옛 서버·절 없음이면 nil(그때는 「좋아요」·「나눔」 글자)
    var likeCount: Int?
    var liked: Bool?
    var noteCount: Int?
    /// 올린 날(KST, 12-14) — 새 영상끼리 최신순
    var addedAt: String = ""
    /// 새 영상 — 회전마다 맨 앞(최신순). 옛 서버는 없다(false = 전부 섞는다)
    var fresh: Bool = false

    init(id: String, verseId: Int?, ref: String, hook: String = "", seconds: Double = 0, width: Int = 1080, height: Int = 1920,
         videoUrl: String, posterUrl: String = "", likeCount: Int? = nil, liked: Bool? = nil, noteCount: Int? = nil,
         addedAt: String = "", fresh: Bool = false) {
        self.id = id; self.verseId = verseId; self.ref = ref; self.hook = hook; self.seconds = seconds
        self.width = width; self.height = height; self.videoUrl = videoUrl; self.posterUrl = posterUrl
        self.likeCount = likeCount; self.liked = liked; self.noteCount = noteCount
        self.addedAt = addedAt; self.fresh = fresh
    }

    private enum K: String, CodingKey { case id, verseId, ref, hook, seconds, width, height, videoUrl, posterUrl, likeCount, liked, noteCount, addedAt, fresh }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: K.self)
        id = try c.decode(String.self, forKey: .id)
        verseId = try c.decodeIfPresent(Int.self, forKey: .verseId)
        ref = try c.decodeIfPresent(String.self, forKey: .ref) ?? ""
        hook = try c.decodeIfPresent(String.self, forKey: .hook) ?? ""
        seconds = try c.decodeIfPresent(Double.self, forKey: .seconds) ?? 0
        width = try c.decodeIfPresent(Int.self, forKey: .width) ?? 1080
        height = try c.decodeIfPresent(Int.self, forKey: .height) ?? 1920
        videoUrl = try c.decode(String.self, forKey: .videoUrl)
        posterUrl = try c.decodeIfPresent(String.self, forKey: .posterUrl) ?? ""
        // 첫 상태는 모양이 달라도 영상은 살린다(try?) — 음수는 버린다
        likeCount = (try? c.decodeIfPresent(Int.self, forKey: .likeCount)).flatMap { $0 }.flatMap { $0 >= 0 ? $0 : nil }
        liked = (try? c.decodeIfPresent(Bool.self, forKey: .liked)).flatMap { $0 }
        noteCount = (try? c.decodeIfPresent(Int.self, forKey: .noteCount)).flatMap { $0 }.flatMap { $0 >= 0 ? $0 : nil }
        addedAt = (try? c.decodeIfPresent(String.self, forKey: .addedAt)).flatMap { $0 } ?? ""
        fresh = (try? c.decodeIfPresent(Bool.self, forKey: .fresh)).flatMap { $0 } ?? false
    }
}

/// 무료 하루 3편(12-14) — 오늘 본 영상(watched)과 하루 편수. unlimited 면 구독자. 옛 서버는 이 칸이 없다(nil = 제한 없음)
struct ShortsVideoAccess: Decodable, Equatable {
    var unlimited: Bool = true
    var freePerDay: Int = 3
    var watched: [String] = []
    var limitText: String = ""

    init(unlimited: Bool = true, freePerDay: Int = 3, watched: [String] = [], limitText: String = "") {
        self.unlimited = unlimited; self.freePerDay = freePerDay; self.watched = watched; self.limitText = limitText
    }

    private enum K: String, CodingKey { case unlimited, freePerDay, watched, limitText }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: K.self)
        unlimited = (try? c.decodeIfPresent(Bool.self, forKey: .unlimited)).flatMap { $0 } ?? true
        freePerDay = (try? c.decodeIfPresent(Int.self, forKey: .freePerDay)).flatMap { $0 } ?? 3
        watched = (try? c.decodeIfPresent([String].self, forKey: .watched)).flatMap { $0 } ?? []
        limitText = (try? c.decodeIfPresent(String.self, forKey: .limitText)).flatMap { $0 } ?? ""
    }
}

struct ShortsVideoList: Decodable, Equatable {
    var dateKst: String = ""
    var items: [ShortsVideoItem] = []
    var access: ShortsVideoAccess?

    init(dateKst: String = "", items: [ShortsVideoItem] = [], access: ShortsVideoAccess? = nil) { self.dateKst = dateKst; self.items = items; self.access = access }

    private enum K: String, CodingKey { case dateKst, items, access }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: K.self)
        dateKst = try c.decodeIfPresent(String.self, forKey: .dateKst) ?? ""
        access = (try? c.decodeIfPresent(ShortsVideoAccess.self, forKey: .access)).flatMap { $0 }
        // 한 편이 깨져도 나머지는 보이게 — 한 편씩 풀고 못 푼 것은 버린다
        var out: [ShortsVideoItem] = []
        if var list = try? c.nestedUnkeyedContainer(forKey: .items) {
            while !list.isAtEnd {
                if let item = try? list.decode(ShortsVideoItem.self) {
                    out.append(item)
                } else if (try? list.decode(ShortsVideoSkip.self)) == nil {
                    break
                }
            }
        }
        items = out
    }
}

/// 못 푼 한 편을 건너뛰는 자리 — 무엇이든 받는다
private struct ShortsVideoSkip: Decodable { init(from decoder: Decoder) throws {} }

/// 회전마다 보일 순서(12-14 사용자 결정) — 안드로이드 ShortsVideoOrder 와 같은 규칙.
/// 새 영상(fresh)은 최신순으로 맨 앞, 나머지는 씨앗·회전 번호로 섞는다. 한 회전 안 중복 없음, 회전 경계에 같은 영상이 붙지 않는다.
final class ShortsVideoOrder {
    private let items: [ShortsVideoItem]
    private let seed: UInt64
    private var raws: [Int: [Int]] = [:]
    private var orders: [Int: [Int]] = [:]

    init(items: [ShortsVideoItem], seed: UInt64) { self.items = items; self.seed = seed }

    var count: Int { items.count }

    private func raw(_ lap: Int) -> [Int] {
        if let r = raws[lap] { return r }
        var x = seed ^ (UInt64(bitPattern: Int64(lap)) &* 0x9E3779B97F4A7C15)
        func next() -> UInt64 {
            x = x &+ 0x9E3779B97F4A7C15
            var z = x
            z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
            z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
            return z ^ (z >> 31)
        }
        let fresh = items.indices.filter { items[$0].fresh }.map { ($0, next()) }
            .sorted { a, b in items[a.0].addedAt != items[b.0].addedAt ? items[a.0].addedAt > items[b.0].addedAt : a.1 < b.1 }.map(\.0)
        var rest = items.indices.filter { !items[$0].fresh }
        if rest.count > 1 {
            for i in stride(from: rest.count - 1, through: 1, by: -1) { rest.swapAt(i, Int(next() % UInt64(i + 1))) }
        }
        let r = fresh + rest
        raws[lap] = r
        return r
    }

    /// 그 회전의 순서(영상 위치 목록)
    func order(_ lap: Int) -> [Int] {
        if let o = orders[lap] { return o }
        var o = raw(lap)
        // 앞 회전의 끝과 같은 영상으로 시작하면 둘째와 바꾼다(새 영상이 있으면 일어나지 않는다)
        if o.count > 1, o[0] == raw(lap - 1)[o.count - 1] { o.swapAt(0, 1) }
        orders[lap] = o
        return o
    }

    /// 회전 [lap] 의 장 [page] → 영상 위치. page == count 는 다음 회전의 첫 편(넘김 끝의 「첫 편」 장)
    func item(page: Int, lap: Int) -> Int {
        guard count > 0 else { return 0 }
        return page < count ? order(lap)[max(page, 0)] : order(lap + 1)[0]
    }

    /// 미리 준비할 다음 편
    func next(page: Int, lap: Int) -> Int {
        guard count > 1 else { return item(page: page, lap: lap) }
        if page + 1 < count { return order(lap)[page + 1] }
        if page + 1 == count { return order(lap + 1)[0] }
        return order(lap + 1)[1]
    }

    /// 그 영상이 회전 0 의 몇 번째 장인가
    func page(of index: Int) -> Int { order(0).firstIndex(of: index) ?? 0 }
}

/// 쇼츠 화면의 두 갈래 — 12-14 부터 기본은 영상(특정 구절로 들어오면 말씀)
enum ShortsMode: String { case word, video }

/// 안드로이드와 같은 글자(계약 §3)
enum ShortsVideoCopy {
    /// 공유 링크로 온 비회원 — 그 영상 위에(12-14, 안드로이드 SIGNUP_TEXT·SIGNUP)
    static let signupText = "회원가입하면 공유받은 영상을 바로 볼 수 있어요"
    static let signup = "회원가입하고 영상 보기"
    /// 영상 id — 서버 매니페스트 id(예 is40-31). 공유 링크 ?video= 도 이것만 받는다
    static func videoId(fromQuery raw: String?) -> String? {
        guard let v = raw, v.range(of: "^[a-z0-9][a-z0-9-]{0,39}$", options: .regularExpression) != nil else { return nil }
        return v
    }
    /// 공유한 사람의 초대 코드(?ref=)
    static func ref(fromQuery raw: String?) -> String? {
        guard let v = raw, v.range(of: "^[A-Za-z0-9]{3,12}$", options: .regularExpression) != nil else { return nil }
        return v
    }
    /// 영상 공유 링크의 경로 — 받은 사람의 앱이 그 영상부터 연다(웹은 착륙 페이지)
    static func sharePath(_ id: String, userCode: String?) -> String {
        "/shorts?video=\(id)" + (ref(fromQuery: userCode).map { "&ref=\($0)" } ?? "")
    }
    static let word = "말씀"
    static let video = "영상"
    static let switchLabel = "쇼츠 종류"
    static let failed = "영상을 불러오지 못했어요"
    static let retry = "다시 시도"
    /// 말씀 카드 단추 줄(「🎬 해설 보기」 옆)
    static let pill = "▶ 영상 해설"
    static let pillLabel = "영상 해설 보기"
    static let play = "재생"
    static let pause = "일시정지"
    /// 소리 단추 — 그림은 지금 상태, 설명은 누르면 일어날 일(안드로이드 ShortsVideoCopy.muteGlyph·muteDescription 과 같은 글자)
    static func muteGlyph(_ muted: Bool) -> String { muted ? "🔇" : "🔊" }
    static func muteLabel(_ muted: Bool) -> String { muted ? "소리 켜기" : "소리 끄기" }
    static var settingTitle: String { bqCopy("영상 쇼츠 소리") }
    static var settingHint: String { bqCopy("말씀 쇼츠 영상을 소리와 함께 틀어요 · 끄면 소리 없이 재생돼요") }
    static let share = "공유하기"
    static let quiz = "퀴즈"
    static let quizDescription = "이 말씀 퀴즈로 풀어보기"
    static let subscribeFrom = "shorts_video"
    static let viewPath = "/api/shorts/videos/view"
    static func limitText(_ perDay: Int) -> String { "오늘 무료 영상 \(perDay)편을 다 봤어요. 구독하면 언제든 볼 수 있어요." }
    static func freeLeft(_ n: Int) -> String { "오늘 무료 영상 \(n)편 남았어요" }
    static let nextVideo = "다음 영상"

    /// 쪽 설명 「영상 쇼츠, {ref}. {hook}」
    static func pageDescription(_ item: ShortsVideoItem) -> String { "영상 쇼츠, \(item.ref). \(item.hook)" }

    static func likeDescription(liked: Bool, count: Int?) -> String {
        if let count { return ShortsCopy.likeDescription(count, liked: liked) }
        return "좋아요" + (liked ? ", 누름" : "")
    }
    static func notesLabel(_ count: Int?) -> String { count.map { "\($0)" } ?? "나눔" }
    static func notesDescription(_ count: Int?) -> String { count.map { ShortsCopy.notesDescription($0) } ?? "나눔" }

    /// 공유 주소 — 12-14 사용자 결정: 구절 짧은 주소(/v/ → 홈 퀴즈)가 아니라 그 영상으로(구독자는 바로, 무료는 하루 3편 안에서, 비회원은 가입부터)
    static func shareURL(_ item: ShortsVideoItem, origin: String, userCode: String?) -> String {
        origin + sharePath(item.id, userCode: userCode)
    }

    /// 공유 글 — 말씀 쇼츠와 같은 모양(구절 위치 + 링크). 영상 파일은 보내지 않는다
    static func shareText(_ item: ShortsVideoItem, origin: String, userCode: String?) -> String {
        "\(item.ref) — 성경 퀴즈 노트\n\(shareURL(item, origin: origin, userCode: userCode))"
    }
}

/// 순수 규칙 — ShortsVideoTests 가 잠근다
enum ShortsVideoRules {
    static let path = "/api/shorts/videos"

    /// 받은 결과 → 보여 줄 목록. 실패·꺼짐·빈 목록은 [] (= 전환을 숨긴다). 같은 id 는 첫 것만, https 주소가 아닌 편은 뺀다
    /// 무료 접근 정보 — 없으면(옛 서버·실패) nil
    static func access(_ r: ApiResult) -> ShortsVideoAccess? {
        guard case .ok(_, let data) = r, let list = ApiClient.decode(ShortsVideoList.self, data) else { return nil }
        return list.access
    }

    static func items(_ r: ApiResult) -> [ShortsVideoItem] {
        guard case .ok(_, let data) = r, let list = ApiClient.decode(ShortsVideoList.self, data) else { return [] }
        var known = Set<String>()
        return list.items.filter { item in
            guard let url = URL(string: item.videoUrl), url.scheme?.lowercased() == "https", url.host != nil else { return false }
            return known.insert(item.id).inserted
        }
    }

    /// 넘김 장 수 — 2편 이상이면 끝에 「첫 편」 한 장을 더 둔다(거기 닿으면 소리 없이 0 으로 옮겨 무한 순환). 1편이면 넘김 없음
    static func pageCount(_ count: Int) -> Int { count > 1 ? count + 1 : count }

    /// 장 번호 → 영상 위치
    static func itemIndex(page: Int, count: Int) -> Int { count > 0 ? ((page % count) + count) % count : 0 }

    /// 끝의 「첫 편」 장인가 — 여기 자리 잡으면 0 으로 옮긴다
    static func wraps(page: Int, count: Int) -> Bool { count > 1 && page == count }

    /// 미리 준비할 다음 편 — 마지막 다음은 첫 편
    static func next(_ index: Int, count: Int) -> Int { count > 0 ? (index + 1) % count : 0 }

    /// 그 절의 영상 위치 — 말씀 카드 「▶ 영상 해설」
    static func index(of verseId: Int, in items: [ShortsVideoItem]) -> Int? { items.firstIndex { $0.verseId == verseId } }
}

/// 영상 목록·좋아요 — 목록은 화면을 열 때 한 번. 좋아요는 말씀 쇼츠와 같은 API(POST/DELETE /api/verses/:id/like)
@MainActor
final class ShortsVideoModel: ObservableObject {
    struct LikeState: Equatable { var liked: Bool; var count: Int? }

    @Published private(set) var items: [ShortsVideoItem] = []
    @Published private(set) var loaded = false
    /// 영상 쪽에서 누른 좋아요 — 말씀 피드에 없는 절도 여기 남는다
    @Published private(set) var likes: [Int: LikeState] = [:]
    /// 영상 쪽에서 나눔 시트를 닫은 뒤 다시 읽은 나눔 수 — 말씀 피드에 없는 절
    @Published private(set) var noteCounts: [Int: Int] = [:]
    /// 무료 하루 3편(12-14) — nil 이면 옛 서버(제한 없음)
    @Published private(set) var access: ShortsVideoAccess?
    /// 서버가 402 로 거절한 영상
    @Published private(set) var refused: Set<String> = []
    private var claiming: Set<String> = []
    /// 구독자가 이번에 화면을 연 동안 본 영상으로 이미 남긴 것(12-17)
    private var seenSent: Set<String> = []
    /// 영상 순서를 섞는 씨앗 — 화면을 열 때마다 새로(12-14)
    let seed = UInt64.random(in: .min ... .max)
    @Published private(set) var liking: Set<Int> = []
    @Published private(set) var notice: String?
    @Published private(set) var loginPrompt = false

    private let net: ShortsNet
    private let loggedInSource: @MainActor () -> Bool?
    private var loggedInKnown: Bool?
    private var loading = false

    /// 공유 링크로 받은 영상(?video=) — 그 영상부터 열고, 비회원이면 가입부터(12-14)
    let sharedVideo: String?
    /// 공유받은 영상인데 비회원 — 그 영상은 틀지 않고 가입 안내를 보인다
    @Published private(set) var signupVideo: String?
    /// 가입 화면으로 이미 한 번 보냈다
    var signupSent = false

    init(net: ShortsNet = .live, loggedIn: @escaping @MainActor () -> Bool? = { nil }, sharedVideo: String? = nil) {
        self.net = net
        self.loggedInSource = loggedIn
        self.sharedVideo = sharedVideo
    }

    /// 공유받은 영상의 목록 위치 — 피드를 그 편부터 연다
    var sharedIndex: Int? { sharedVideo.flatMap { id in items.firstIndex { $0.id == id } } }

    /// 로그인 여부가 바뀌었다(처음 앎·가입하고 돌아옴) — 비회원이면 안내, 회원이 되면 걷고 무료 몫을 센다
    func syncSignup() {
        guard let id = sharedVideo, items.contains(where: { $0.id == id }) else { return }
        switch loggedInSource() {
        case false?: if signupVideo != id { signupVideo = id }
        case true?:
            if signupVideo != nil { signupVideo = nil; Task { await claim(id) } }
        case nil: break
        }
    }

    /// 지금 틀지 않는 영상 — 무료 3편을 다 봤거나, 공유받은 비회원이거나
    func blocked(_ id: String) -> Bool { signupVideo == id || locked(id) }

    var available: Bool { !items.isEmpty }

    func open() async {
        guard !loaded, !loading else { return }
        loading = true
        let r = await net.get(ShortsVideoRules.path)
        items = ShortsVideoRules.items(r)
        access = ShortsVideoRules.access(r)
        loaded = true
        loading = false
        syncSignup()
    }

    func index(of verseId: Int) -> Int? { ShortsVideoRules.index(of: verseId, in: items) }

    /// 이 영상이 잠겼나 — 구독자·옛 서버·오늘 이미 본 영상·남은 편수가 있으면 아니다
    func locked(_ id: String) -> Bool {
        guard let a = access, !a.unlimited, !a.watched.contains(id) else { return false }
        return refused.contains(id) || a.watched.count >= a.freePerDay
    }

    /// 무료면 오늘 남은 편수(잠기지 않은 쪽의 안내), 구독자·옛 서버는 nil
    var freeLeft: Int? {
        guard let a = access, !a.unlimited else { return nil }
        return max(0, a.freePerDay - a.watched.count)
    }

    /// 새 영상이 자리 잡으면 오늘 몫으로 센다 — 402 면 잠근다. 이미 본 영상·옛 서버·잠긴 영상은 부르지 않는다(구독자는 본 기록만 한 번)
    func claim(_ id: String) async {
        // 12-17 「1회전씩 랜덤」 — 구독자도 본 영상을 남긴다(세지 않음). 서버가 다음에 열 때 안 본 영상부터 준다. 화면을 연 동안 한 번만
        if let a = access, a.unlimited {
            guard !seenSent.contains(id) else { return }
            seenSent.insert(id)
            _ = await net.post(ShortsVideoCopy.viewPath, ["id": id])
            return
        }
        guard let a = access, !a.unlimited, !a.watched.contains(id), !blocked(id), !claiming.contains(id) else { return }
        claiming.insert(id)
        let r = await net.post(ShortsVideoCopy.viewPath, ["id": id])
        claiming.remove(id)
        struct Reply: Decodable { var unlimited: Bool?; var watched: [String]? }
        switch r {
        case .ok(_, let data):
            let reply = ApiClient.decode(Reply.self, data)
            if reply?.unlimited == true { access?.unlimited = true }
            else { access?.watched = reply?.watched ?? Array(Set(a.watched + [id])) }
        case .http(402, let e):
            refused.insert(id)
            if let m = e?.error, !m.isEmpty { access?.limitText = m }
        default: break
        }
    }

    /// 구독 화면을 닫은 뒤 — 잠금을 다시 읽는다(목록은 그대로)
    func reloadAccess() async {
        let r = await net.get(ShortsVideoRules.path)
        guard let a = ShortsVideoRules.access(r) else { return }
        access = a
        if a.unlimited { refused = [] }
    }
    func has(_ verseId: Int) -> Bool { index(of: verseId) != nil }

    /// 좋아요 상태 — 영상 쪽에서 누른 것 → 말씀 피드가 아는 것 → 영상 목록이 준 첫 상태(12-14) → 모름(옛 서버).
    /// 첫 상태가 없을 때는 누른 뒤 전체 합계가 나타나 수가 2·3·4 로 튀어 보였다(12-14 사용자 신고)
    func likeState(_ verseId: Int, known: ShortsItem?) -> LikeState {
        if let s = likes[verseId] { return s }
        if let k = known { return LikeState(liked: k.liked, count: k.likeCount) }
        if let v = items.first(where: { $0.verseId == verseId }) { return LikeState(liked: v.liked ?? false, count: v.likeCount) }
        return LikeState(liked: false, count: nil)
    }

    /// 나눔 수 — 말씀 피드 → 영상 쪽에서 다시 읽은 값 → 영상 목록의 첫 값. 모르면 nil
    func noteCount(_ verseId: Int, known: ShortsItem?) -> Int? {
        if let k = known { return k.noteCount }
        if let n = noteCounts[verseId] { return n }
        return items.first(where: { $0.verseId == verseId })?.noteCount
    }

    /// 나눔 시트를 닫은 뒤 — 말씀 피드에 없는 절의 수를 다시 읽는다
    func refreshNoteCount(_ verseId: Int) async {
        guard has(verseId), case .ok(_, let data) = await net.get("/api/notes?verseId=\(verseId)&page=0"),
              let page = ApiClient.decode(NotesPage.self, data), let total = page.total, total >= 0 else { return }
        noteCounts[verseId] = total
    }

    /// 말씀 피드가 아는 절의 기록은 지운다 — 말씀 쪽에서 바꾼 상태가 이기도록(「영상」으로 바꿀 때 부른다)
    func forget(known: Set<Int>) {
        for k in Array(likes.keys) where known.contains(k) { likes[k] = nil }
    }

    /// 낙관적 갱신 → 실패하면 되돌린다. 성공하면 서버 값을 돌려준다(말씀 피드에도 반영하라고)
    func toggleLike(_ verseId: Int, known: ShortsItem?) async -> LikeState? {
        guard !liking.contains(verseId) else { return nil }
        if (loggedInKnown ?? loggedInSource()) == false { loginPrompt = true; notice = nil; return nil }
        let before = likeState(verseId, known: known)
        let want = !before.liked
        liking.insert(verseId); notice = nil; loginPrompt = false
        likes[verseId] = LikeState(liked: want, count: before.count.map { max(0, $0 + (want ? 1 : -1)) })
        let r = await net.like(verseId, want)
        liking.remove(verseId)
        if case .ok(_, let data) = r, let reply = ApiClient.decode(ShortsLikeReply.self, data),
           let liked = reply.liked, let count = reply.likeCount, count >= 0 {
            loggedInKnown = true
            let s = LikeState(liked: liked, count: count)
            likes[verseId] = s
            return s
        }
        likes[verseId] = before
        switch r {
        case .http(401, _): loggedInKnown = false; loginPrompt = true
        case .http(429, _): notice = ShortsCopy.likeLimit
        case .network: notice = ShortsCopy.likeOffline
        default: notice = CommonApi.message(r, ShortsCopy.likeFailed)
        }
        return nil
    }

    func dismissNotice() { notice = nil; loginPrompt = false }
}

/// 진행 막대 값 — 0.1초마다 바뀌므로 막대만 이것을 본다(쪽 전체를 다시 그리지 않게)
@MainActor
final class ShortsVideoProgress: ObservableObject {
    @Published var value: Double = 0
}

/// 재생기 — 지금 편과 다음 한 편만 AVPlayer 를 들고 있다(다음 편은 멈춘 채 버퍼). 끝나면 처음부터(무한 반복).
/// 소리를 켜고 재생할 때만 배경 음악을 쉬게 하고(Bgm.hold) 말씀 쇼츠 듣기를 멈춘다. 화면을 떠나면 모두 놓는다.
/// 음소거(기본, 12-14 사용자)면 소리 없이 재생만 한다 — 오디오 세션을 잡지 않아 다른 앱 음악·배경 음악이 그대로 흐른다.
@MainActor
final class ShortsVideoPlayback: ObservableObject {
    struct PageState: Equatable { var started = false; var failed = false }

    static let holdOwner = "shortsVideo"

    @Published private(set) var players: [Int: AVPlayer] = [:]
    @Published private(set) var states: [Int: PageState] = [:]
    @Published private(set) var current: Int?
    /// 사용자가 눌러 멈췄다 — 다른 편으로 넘기면 풀린다
    @Published private(set) var paused = false
    /// 소리 꺼짐 — 저장값(SoundPrefs.shortsVideo, 기본 꺼짐)에서 시작한다
    @Published private(set) var muted: Bool
    let progress = ShortsVideoProgress()

    private final class Entry {
        let token = UUID()
        let player: AVPlayer
        var status: NSKeyValueObservation?
        var end: NSObjectProtocol?
        var time: Any?
        init(player: AVPlayer) { self.player = player }
    }

    private let items: [ShortsVideoItem]
    private let onStart: @MainActor () -> Void
    private var entries: [Int: Entry] = [:]
    /// 앱이 뒤로 갔다
    private var suspended = false
    /// 잠긴 편(무료 3편을 다 봄) — 받지도 틀지도 않는다
    private var blocked: Set<Int> = []
    /// 마지막으로 미리 준비한 다음 편(회전 순서의)
    private var lastNext: Int?
    private var holding = false

    init(items: [ShortsVideoItem], onStart: @escaping @MainActor () -> Void, muted: Bool = !SoundPrefs.shortsVideo) {
        self.items = items
        self.onStart = onStart
        self.muted = muted
    }

    /// 영상 위 🔇/🔊 단추 — 설정의 「영상 쇼츠 소리」와 같은 저장값을 바꾼다
    func toggleMute() {
        muted.toggle()
        UserDefaults.standard.set(!muted, forKey: SoundPrefs.shortsVideoKey)
        for e in entries.values { e.player.isMuted = muted }
        if muted { syncHold() } else { play() }
    }

    func state(_ k: Int) -> PageState { states[k] ?? PageState() }

    /// 그 편이 자리 잡았다 — 앞 편은 멈추고 처음으로, 이 편은 소리 켜고 재생, 다음 편은 미리 준비
    func focus(_ k: Int, next: Int? = nil) {
        guard items.indices.contains(k) else { return }
        let nxt = next.flatMap { items.indices.contains($0) ? $0 : nil } ?? ShortsVideoRules.next(k, count: items.count)
        lastNext = nxt
        for i in Array(entries.keys) where i != k && i != nxt { release(i) }
        if current != k {
            if let c = current, let e = entries[c] {
                e.player.pause()
                e.player.seek(to: .zero)
            }
            current = k
            paused = false
            progress.value = 0
        }
        if entries[k] == nil, !blocked.contains(k) { makeEntry(k) }
        if nxt != k, entries[nxt] == nil, !blocked.contains(nxt) { makeEntry(nxt) }
        play()
    }

    /// 잠금이 바뀌었다 — 잠긴 편은 놓고, 지금 편이 풀렸으면 다시 잡는다
    func setBlocked(_ b: Set<Int>) {
        guard b != blocked else { return }
        blocked = b
        for i in Array(entries.keys) where b.contains(i) { release(i) }
        if let c = current { current = nil; focus(c, next: lastNext) }
    }

    /// 화면 누름 — 일시정지/재생
    func togglePause() {
        guard let c = current, let e = entries[c] else { return }
        paused.toggle()
        if paused { e.player.pause(); syncHold() } else { play() }
    }

    func suspend() {
        suspended = true
        if let c = current { entries[c]?.player.pause() }
        syncHold()
    }

    func resume() {
        guard suspended else { return }
        suspended = false
        play()
    }

    func retry(_ k: Int) {
        release(k)
        guard current == k else { return }
        makeEntry(k)
        play()
    }

    /// 화면을 떠났다 — 모두 놓는다
    func stopAll() {
        for i in Array(entries.keys) { release(i) }
        current = nil
        paused = false
        syncHold()
    }

    private func play() {
        guard let c = current, !paused, !suspended, !blocked.contains(c), let e = entries[c], state(c).failed == false else { syncHold(); return }
        e.player.isMuted = muted
        // 소리 없이 틀 때는 다른 소리를 끊지 않는다(듣기·낭독 정지·세션 활성화 없음)
        if !muted { onStart(); activateSession() }
        e.player.play()
        syncHold()
    }

    private func makeEntry(_ k: Int) {
        guard let url = URL(string: items[k].videoUrl) else {
            states[k] = PageState(started: false, failed: true)
            return
        }
        let item = AVPlayerItem(url: url)
        // 다음 편이 넘길 때 끊기지 않을 만큼만 미리 받는다
        item.preferredForwardBufferDuration = 5
        let p = AVPlayer(playerItem: item)
        p.actionAtItemEnd = .none
        p.isMuted = muted
        let e = Entry(player: p)
        let token = e.token
        e.status = item.observe(\.status, options: [.new]) { [weak self] item, _ in
            let failed = item.status == .failed
            Task { @MainActor in
                guard failed, let self, self.entries[k]?.token == token else { return }
                self.fail(k)
            }
        }
        e.end = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.looped(k, token) }
        }
        e.time = p.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.1, preferredTimescale: 600), queue: .main) { [weak self] time in
            let t = time.seconds
            Task { @MainActor in self?.tick(k, token, t) }
        }
        entries[k] = e
        players[k] = p
        states[k] = PageState()
    }

    private func release(_ k: Int) {
        guard let e = entries[k] else { states[k] = nil; return }
        e.player.pause()
        if let t = e.time { e.player.removeTimeObserver(t) }
        if let o = e.end { NotificationCenter.default.removeObserver(o) }
        e.status = nil
        e.player.replaceCurrentItem(with: nil)
        entries[k] = nil
        players[k] = nil
        states[k] = nil
    }

    private func fail(_ k: Int) {
        var s = state(k)
        s.failed = true
        states[k] = s
        entries[k]?.player.pause()
        syncHold()
    }

    /// 끝 → 처음부터 다시
    private func looped(_ k: Int, _ token: UUID) {
        guard let e = entries[k], e.token == token else { return }
        e.player.seek(to: .zero)
        if current == k, !paused, !suspended { e.player.play() } else { e.player.pause() }
    }

    private func tick(_ k: Int, _ token: UUID, _ t: Double) {
        guard let e = entries[k], e.token == token, t.isFinite else { return }
        if t > 0.05, !state(k).started {
            var s = state(k)
            s.started = true
            states[k] = s
        }
        guard current == k else { return }
        let d = e.player.currentItem?.duration.seconds ?? 0
        let total = d.isFinite && d > 0 ? d : items[k].seconds
        progress.value = total > 0 ? min(1, max(0, t / total)) : 0
    }

    /// 무음 스위치에서도 소리가 나게 — 해설 영상(BibleVideoModel)과 같은 세션 범주
    private func activateSession() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .moviePlayback)
        try? session.setActive(true)
    }

    /// 재생 중에만 배경 음악을 쉬게 한다
    private func syncHold() {
        let want: Bool = {
            guard let c = current, !paused, !suspended, !muted, entries[c] != nil else { return false }
            return !state(c).failed
        }()
        guard want != holding else { return }
        holding = want
        AudioUsers.videoActive = want
        Bgm.shared.hold(Self.holdOwner, want)
    }
}

/// AVPlayerLayer — 9:16 화면을 채운다(넘치는 쪽은 자른다). 조작 단추는 없다
struct ShortsVideoSurface: UIViewRepresentable {
    let player: AVPlayer?

    func makeUIView(context: Context) -> PlayerView {
        let v = PlayerView()
        v.backgroundColor = .clear
        v.playerLayer.videoGravity = .resizeAspectFill
        v.playerLayer.player = player
        v.isUserInteractionEnabled = false
        return v
    }

    func updateUIView(_ v: PlayerView, context: Context) {
        if v.playerLayer.player !== player { v.playerLayer.player = player }
    }

    final class PlayerView: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
        var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
    }
}

/// 맨 위 가운데 「말씀 | 영상」 전환
struct ShortsModeSwitch: View {
    @Binding var mode: ShortsMode
    let onBg: Bool

    var body: some View {
        HStack(spacing: 2) {
            segment(.word, ShortsVideoCopy.word)
            segment(.video, ShortsVideoCopy.video)
        }
        .padding(3)
        .background(onBg ? Color.black.opacity(ShortsLook.buttonAlpha) : Bq.softPanel, in: Capsule())
        .accessibilityElement(children: .contain)
        .accessibilityLabel(ShortsVideoCopy.switchLabel)
    }

    private func segment(_ m: ShortsMode, _ title: String) -> some View {
        let on = mode == m
        let ink: Color = onBg ? (on ? Bq.rgb(ShortsLook.primaryPillInk) : .white) : (on ? Bq.onAccent : Bq.body)
        let fill: Color = on ? (onBg ? Color.white.opacity(0.92) : Bq.accent) : .clear
        return Button { mode = m } label: {
            Text(title).font(.body.weight(.bold))
                .foregroundStyle(ink)
                .padding(.horizontal, 16)
                .frame(minWidth: 64, minHeight: ShortsLook.topControl)
                .background(fill, in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier("shorts.mode.\(m.rawValue)")
    }
}

/// 전환이 있을 때의 맨 위 줄 — ✕ 는 지금 자리(왼쪽), 전환은 가운데. 둘이 겹치지 않는다
struct ShortsHeader: View {
    let onBg: Bool
    @Binding var mode: ShortsMode
    let close: () -> Void
    /// 영상 피드의 오른쪽 위 소리 단추(12-14) — 말씀 피드는 nil
    var muted: Bool? = nil
    var toggleMute: () -> Void = {}
    /// 말씀 피드의 출처 표지(오늘의 말씀…) — 오른쪽 자리(안드로이드 ShortsTopRow end)
    var badge: String? = nil

    /// 안드로이드 ShortsTopRow — 양옆이 같은 몫을 나눠 가져 전환이 가운데에 서고, 긴 표지는 겹치지 않고 줄임표로 줄어든다
    var body: some View {
        HStack(spacing: 8) {
            HStack(spacing: 0) {
                ShortsCloseButton(onBg: onBg, action: close)
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity)
            ShortsModeSwitch(mode: $mode, onBg: onBg)
                .fixedSize()
            HStack(spacing: 0) {
                Spacer(minLength: 0)
                if let muted { ShortsMuteButton(muted: muted, action: toggleMute) }
                else if let badge { ShortsSourceBadge(label: badge, onBg: onBg) }
            }
            .frame(maxWidth: .infinity)
        }
        .padding(.leading, 8).padding(.trailing, 16).padding(.top, 8)
    }
}

/// 오른쪽 위 소리 단추 — ✕ 와 같은 반투명 원 44pt. 그림은 지금 상태(🔇 = 소리 꺼짐), 낭독 설명은 누르면 일어날 일
struct ShortsMuteButton: View {
    let muted: Bool
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Text(ShortsVideoCopy.muteGlyph(muted)).font(.body)
                .frame(width: ShortsLook.topControl, height: ShortsLook.topControl)
                .background(Color.black.opacity(ShortsLook.buttonAlpha), in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(ShortsVideoCopy.muteLabel(muted))
        .accessibilityIdentifier("shorts.video.mute")
    }
}

/// 「영상」 피드 — 세로 전체 화면 넘김(말씀 피드와 같은 ShortsPager). 한 쪽 = 영상 한 편, 마지막 다음은 첫 편
struct ShortsVideoFeedView: View {
    @ObservedObject var videos: ShortsVideoModel
    @ObservedObject var words: ShortsModel
    @Binding var mode: ShortsMode
    let close: () -> Void
    let openLogin: () -> Void
    /// 좋아요·나눔의 「로그인하기」 — /login?next=/shorts?start=절 (안드로이드 VideoNotes 의 ShortsCopy.loginPath)
    let openLoginReturning: (Int) -> Void
    let onIndex: (Int) -> Void
    /// 나눔·구절 카드 시트(12-14) — 쇼츠 화면이 띄운다
    let openSheet: (ShortsSheetTarget) -> Void
    /// 시트·퀴즈가 덮고 있다 — 그동안 영상을 멈춘다
    let covered: Bool
    /// 「✏️ 퀴즈」 — 그 절 빈칸 퀴즈(말씀 카드와 같은 곳)
    let openQuiz: (Int) -> Void

    @StateObject private var playback: ShortsVideoPlayback
    @State private var pageIndex: Int
    /// 몇 번째 회전인가 — 끝의 「첫 편」 장에서 0 으로 옮길 때 하나 는다(회전마다 새로 섞은 순서, 12-14)
    @State private var lap = 0
    private let order: ShortsVideoOrder
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// [items] 는 videos.items 를 부르는 쪽(body)이 넘긴다 — 목록은 화면을 열 때 한 번 받고 바뀌지 않는다
    init(videos: ShortsVideoModel, items: [ShortsVideoItem], words: ShortsModel, mode: Binding<ShortsMode>, start: Int,
         close: @escaping () -> Void, openLogin: @escaping () -> Void, openLoginReturning: @escaping (Int) -> Void = { _ in }, onIndex: @escaping (Int) -> Void,
         openSheet: @escaping (ShortsSheetTarget) -> Void = { _ in }, covered: Bool = false, openQuiz: @escaping (Int) -> Void = { _ in }) {
        self.videos = videos
        self.words = words
        _mode = mode
        self.close = close
        self.openLogin = openLogin
        self.openLoginReturning = openLoginReturning
        self.onIndex = onIndex
        self.openSheet = openSheet
        self.covered = covered
        self.openQuiz = openQuiz
        let w = words
        _playback = StateObject(wrappedValue: ShortsVideoPlayback(items: items, onStart: {
            // 말씀 쇼츠 「듣기」·다른 낭독은 영상이 도는 동안 멈춘다(오디오 포커스)
            w.stopAudio()
            if Narrator.shared.current != nil { Narrator.shared.stop() }
        }))
        let n = items.count
        let order = ShortsVideoOrder(items: items, seed: videos.seed)
        self.order = order
        _pageIndex = State(initialValue: n > 0 ? order.page(of: min(max(start, 0), n - 1)) : 0)
    }

    private var count: Int { videos.items.count }
    private var currentItem: Int { order.item(page: pageIndex, lap: lap) }

    var body: some View {
        GeometryReader { outer in
            let insets = outer.safeAreaInsets
            ZStack(alignment: .top) {
                Color.black.ignoresSafeArea()
                ShortsPager(count: ShortsVideoRules.pageCount(count), index: $pageIndex, animate: !reduceMotion, onEdgeBack: close,
                            next: { step(+1) }, previous: { step(-1) }) { i in
                    page(order.item(page: i, lap: lap), insets: insets)
                }
                .ignoresSafeArea()
                // 맨 위 — ✕ · 「말씀 | 영상」 · 🔇. 영상 위라 옅은 겹침막을 깐다(안드로이드 ShortsVideoFeed 120dp)
                VStack(spacing: 0) {
                    LinearGradient(stops: ShortsLook.topScrim.map { Gradient.Stop(color: .black.opacity($0.alpha), location: $0.at) }, startPoint: .top, endPoint: .bottom)
                        .frame(height: insets.top + ShortsLook.topScrimHeight)
                    Spacer(minLength: 0)
                }
                .ignoresSafeArea()
                .allowsHitTesting(false)
                .accessibilityHidden(true)
                ShortsHeader(onBg: true, mode: $mode, close: close, muted: playback.muted, toggleMute: playback.toggleMute)
            }
        }
        .onAppear {
            sendToSignup()
            playback.setBlocked(blockedItems)
            playback.focus(currentItem, next: order.next(page: pageIndex, lap: lap)); onIndex(currentItem)
            claimCurrent()
        }
        .onChange(of: blockedItems) { b in playback.setBlocked(b) }
        .onChange(of: videos.signupVideo) { _ in sendToSignup() }
        .onReceive(AuthModel.shared.$me) { _ in videos.syncSignup() }
        .onChange(of: pageIndex) { i in
            let k = order.item(page: i, lap: lap)
            playback.focus(k, next: order.next(page: i, lap: lap))
            onIndex(k)
            claimCurrent()
            videos.dismissNotice()
            if ShortsVideoRules.wraps(page: i, count: count) {
                // 끝의 「첫 편」 장 — 넘김 애니메이션이 끝난 뒤 소리 없이 0 으로(같은 재생기를 그대로 쓴다)
                Task { @MainActor in
                    try? await Task.sleep(nanoseconds: 450_000_000)
                    guard pageIndex == i else { return }
                    var t = Transaction()
                    t.disablesAnimations = true
                    // 다음 회전으로 — 장 0 은 다음 회전의 첫 편이라 지금 보는 영상과 같다(재생기 그대로)
                    withTransaction(t) { lap += 1; pageIndex = 0 }
                }
            }
        }
        .onChange(of: scenePhase) { p in
            if p == .active { if !covered { playback.resume() } } else { playback.suspend() }
        }
        .onChange(of: covered) { c in
            if c { playback.suspend() } else if scenePhase == .active { playback.resume() }
        }
        .onDisappear { playback.stopAll() }
    }

    /// 무료 3편 — 잠긴 편 번호
    private var blockedItems: Set<Int> { Set(videos.items.indices.filter { videos.blocked(videos.items[$0].id) }) }

    /// 공유받은 영상인데 비회원 — 가입(로그인) 화면으로 한 번. 가입하면 앱이 그 영상으로 다시 연다(ShortsPendingLink)
    private func sendToSignup() {
        guard let id = videos.signupVideo, !videos.signupSent else { return }
        videos.signupSent = true
        ShortsPendingLink.set("/shorts?video=\(id)")
        openLogin()
    }

    private func claimCurrent() {
        guard videos.items.indices.contains(currentItem) else { return }
        let id = videos.items[currentItem].id
        Task { await videos.claim(id) }
    }

    private func step(_ d: Int) {
        let target = min(max(pageIndex + d, 0), max(ShortsVideoRules.pageCount(count) - 1, 0))
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.28)) { pageIndex = target }
    }

    @ViewBuilder private func page(_ k: Int, insets: EdgeInsets) -> some View {
        if videos.items.indices.contains(k) {
            ShortsVideoPageView(item: videos.items[k], index: k, current: k == currentItem, playback: playback, progress: playback.progress,
                                videos: videos, words: words, insets: insets, origin: ApiClient.shared.origin.absoluteString,
                                openLogin: openLogin, openLoginReturning: openLoginReturning, openSheet: openSheet, openQuiz: openQuiz, next: { step(+1) })
        }
    }
}

/// 영상 한 편 한 쪽
private struct ShortsVideoPageView: View {
    let item: ShortsVideoItem
    let index: Int
    let current: Bool
    @ObservedObject var playback: ShortsVideoPlayback
    let progress: ShortsVideoProgress
    @ObservedObject var videos: ShortsVideoModel
    @ObservedObject var words: ShortsModel
    let insets: EdgeInsets
    let origin: String
    let openLogin: () -> Void
    let openLoginReturning: (Int) -> Void
    let openSheet: (ShortsSheetTarget) -> Void
    let openQuiz: (Int) -> Void
    let next: () -> Void

    var body: some View {
        let state = playback.state(index)
        let locked = videos.blocked(item.id)
        let signup = videos.signupVideo == item.id
        let pausedNow = current && playback.paused && !locked
        ZStack(alignment: .bottomLeading) {
            Color.black
            ShortsVideoSurface(player: playback.players[index])
                .accessibilityHidden(true)
            // 첫 프레임 전·실패한 쪽에는 포스터
            if !state.started || state.failed || locked {
                GeometryReader { g in
                    AsyncImage(url: URL(string: item.posterUrl)) { img in
                        img.resizable().scaledToFill()
                    } placeholder: { Color.black }
                    .frame(width: g.size.width, height: g.size.height)
                    .clipped()
                }
                .accessibilityHidden(true)
            }
            // 아래 겹침막 — 구절 위치·단추가 읽히게(안드로이드 VideoPage: 투명 → 검정 0.55, 높이 200)
            VStack(spacing: 0) {
                Spacer(minLength: 0)
                LinearGradient(colors: [.clear, .black.opacity(ShortsLook.videoBottomScrimAlpha)], startPoint: .top, endPoint: .bottom)
                    .frame(height: ShortsLook.videoBottomScrimHeight)
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            // 누르면 일시정지/재생 — 쪽 설명도 여기 단다
            Color.black.opacity(0.001)
                .contentShape(Rectangle())
                .onTapGesture { if current, !state.failed, !locked { playback.togglePause() } }
                .accessibilityElement()
                .accessibilityLabel(ShortsVideoCopy.pageDescription(item))
                .accessibilityValue(pausedNow ? ShortsVideoCopy.pause : "")
                .accessibilityAddTraits(.startsMediaSession)
                .accessibilityAction(named: pausedNow ? ShortsVideoCopy.play : ShortsVideoCopy.pause) { if current { playback.togglePause() } }
                .accessibilityAction(named: ShortsVideoCopy.nextVideo, next)
            if pausedNow && !state.failed {
                Text("▶").font(.system(size: 44, weight: .bold)).foregroundStyle(.white)
                    .frame(width: 88, height: 88)
                    .background(Color.black.opacity(0.45), in: Circle())
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            if signup {
                // 공유받은 영상 — 비회원은 가입부터(12-14 사용자 결정)
                VStack(spacing: 12) {
                    Text(ShortsVideoCopy.signupText)
                        .font(.body.weight(.semibold)).foregroundStyle(.white).multilineTextAlignment(.center)
                    Button(ShortsVideoCopy.signup) {
                        ShortsPendingLink.set("/shorts?video=\(item.id)")
                        openLogin()
                    }
                    .buttonStyle(PrimaryButtonStyle()).frame(maxWidth: 240)
                    .accessibilityIdentifier("shorts.video.signup")
                }
                .padding(20)
                .background(Color.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 16))
                .padding(.horizontal, 20)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if locked {
                // 무료 하루 3편을 다 봤다 — 포스터 위에 구독 안내(12-14 사용자 결정)
                VStack(spacing: 12) {
                    Text(videos.access.map { $0.limitText.isEmpty ? ShortsVideoCopy.limitText($0.freePerDay) : $0.limitText } ?? ShortsVideoCopy.limitText(3))
                        .font(.body.weight(.semibold)).foregroundStyle(.white).multilineTextAlignment(.center)
                    SubscribeCta(from: ShortsVideoCopy.subscribeFrom, strong: true) { Task { await videos.reloadAccess() } }
                        .frame(maxWidth: 240)
                }
                .padding(20)
                .background(Color.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 16))
                .padding(.horizontal, 20)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .accessibilityIdentifier("shorts.video.locked")
            } else if state.failed {
                VStack(spacing: 12) {
                    Text(ShortsVideoCopy.failed).font(.body.weight(.semibold)).foregroundStyle(.white)
                        .multilineTextAlignment(.center)
                    Button(ShortsVideoCopy.retry) { playback.retry(index) }
                        .buttonStyle(PrimaryButtonStyle()).frame(maxWidth: 200)
                        .accessibilityIdentifier("shorts.video.retry")
                }
                .padding(20)
                .background(Color.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 16))
                .padding(.horizontal, 20)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            HStack(alignment: .bottom, spacing: 8) {
                VStack(alignment: .leading, spacing: 8) {
                    if current { notes }
                    Text(item.ref).font(.body.weight(.bold)).foregroundStyle(.white)
                        .lineLimit(1)
                        .shadow(color: .black.opacity(0.6), radius: 3)
                        .accessibilityHidden(true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                sideButtons
            }
            .padding(EdgeInsets(top: 0, leading: 20, bottom: insets.bottom + 20, trailing: 12))
            if current {
                ShortsVideoProgressBar(progress: progress)
                    .padding(.bottom, insets.bottom)
            }
        }
    }

    @ViewBuilder private var notes: some View {
        if let left = videos.freeLeft, !videos.locked(item.id) {
            Text(ShortsVideoCopy.freeLeft(left)).font(.body).foregroundStyle(.white.opacity(0.9))
        }
        if videos.loginPrompt {
            VStack(alignment: .leading, spacing: 8) {
                Text(ShortsCopy.login).font(.body).foregroundStyle(.white)
                Button("로그인하기") {
                    videos.dismissNotice()
                    if let v = item.verseId { openLoginReturning(v) } else { openLogin() }
                }
                    .buttonStyle(PrimaryButtonStyle()).frame(maxWidth: 200)
            }
        }
        if let n = videos.notice { Text(n).font(.body).foregroundStyle(Bq.rgb(0xFDE68A)) }
    }

    private var sideButtons: some View {
        VStack(spacing: 14) {
            if let v = item.verseId {
                let known = words.items.first { $0.verseId == v }
                let s = videos.likeState(v, known: known)
                ShortsSideButton(glyph: s.liked ? "♥" : "♡", label: s.count.map { "\($0)" } ?? "좋아요",
                                 description: ShortsVideoCopy.likeDescription(liked: s.liked, count: s.count), onBg: true, highlight: s.liked) {
                    Task {
                        if let r = await videos.toggleLike(v, known: known), let count = r.count {
                            await words.applyLike(v, liked: r.liked, count: count)
                        }
                    }
                }
                .accessibilityIdentifier("shorts.video.like")
                // 나눔 — 말씀 카드와 같은 시트(12-14, 기획의 「좋아요·나눔·공유·퀴즈」)
                let notes = videos.noteCount(v, known: known)
                ShortsSideButton(glyph: "💬", label: ShortsVideoCopy.notesLabel(notes), description: ShortsVideoCopy.notesDescription(notes), onBg: true) {
                    openSheet(ShortsSheetTarget(kind: .notes, verseId: v))
                }
                .accessibilityIdentifier("shorts.video.notes")
                // 퀴즈 풀기 — 말씀 카드의 「✏️ 퀴즈로 풀어보기」와 같은 곳(12-14 사용자)
                ShortsSideButton(glyph: "✏️", label: ShortsVideoCopy.quiz, description: ShortsVideoCopy.quizDescription, onBg: true) { openQuiz(v) }
                    .accessibilityIdentifier("shorts.video.quiz")
            }
            BqShareButton(request: .shortsVideo(item, origin: origin, userCode: AuthModel.shared.user?.userCode)) {
                ShortsSideButtonLabel(glyph: "↗", label: "공유", onBg: true, highlight: false)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(ShortsVideoCopy.share)
            .bqSwitchHidden("cardShare")
            // 구절 카드(외우기=퀴즈·해설·내 말로 한 줄·나눔·건네기) — 말씀 카드의 「⋯」와 같다
            if let v = item.verseId {
                ShortsSideButton(glyph: ShortsCopy.moreGlyph, label: "더 보기", description: LoopCopy.verseCardMore, onBg: true) {
                    openSheet(ShortsSheetTarget(kind: .card, verseId: v))
                }
                .accessibilityIdentifier("shorts.video.card")
            }
        }
    }
}

/// 맨 아래 얇은 진행 막대
private struct ShortsVideoProgressBar: View {
    @ObservedObject var progress: ShortsVideoProgress

    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Rectangle().fill(Color.white.opacity(0.25))
                Rectangle().fill(Color.white.opacity(0.9)).frame(width: g.size.width * CGFloat(progress.value))
            }
        }
        .frame(height: 3)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}


/// 가입(로그인)하고 돌아올 쇼츠 경로 — 쇼츠 덮개는 로그인 화면을 열며 닫힌다. 로그인되면 앱이 이 경로를 다시 연다.
/// 10분이 지나면 버린다(가입을 그만두고 한참 뒤 다른 일로 로그인했을 때 갑자기 쇼츠가 열리지 않게).
@MainActor
enum ShortsPendingLink {
    private static var value: (path: String, at: Date)?
    static func set(_ path: String) { value = (path, Date()) }
    static func take(now: Date = Date()) -> String? {
        defer { value = nil }
        guard let v = value, now.timeIntervalSince(v.at) < 600 else { return nil }
        return v.path
    }
}
