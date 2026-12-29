import SwiftUI

// M4 정원·기록·절기 묶음의 공통 부품 — 앱 경로 해석, 날짜 꼴, 원본 응답 요청, 쪽 넘김.
// 안드로이드는 화면마다 go("/경로") 로 옮겨 다닌다. iOS 는 정원 탭의 NavigationStack 하나에 같은 경로를 GardenPath 로 쌓는다.

// MARK: - 경로

/// 정원 탭 안에서 여는 화면. 안드로이드 NativeRoutes 의 경로 이름과 1:1 로 맞춘다.
enum GardenPath: Hashable {
    case list(kind: String)
    case stats
    case ranking
    case meadow
    case library(shelf: String?)
    case course(id: String)
    case trial
    case cert
    case journey(id: String?)
    case journal(verseId: Int?)
    case season(id: String)
    case advent
    case decorShare(token: String)
    case giftPass(code: String, ref: String?)
    case chapter(bookId: Int, chapter: Int)
}

/// go("/…") 가 해야 할 일 — 정원 탭 안에서 쌓을 화면이거나, 탭 밖으로 넘기는 일.
enum GardenAction: Equatable {
    case push(GardenPath)
    /** 그 말씀으로 퀴즈 한 판(/?retry=, /?verse=) — 정원 화면이 시트로 띄운다 */
    /** from: 들어온 곳(journey·library…) — 결과 맨 위 돌아가기(말씀 순환 1-1) */
    /** picked: 고른 절(/?verse=) — 새 문제 한도로 그 절(pickedVerseId). 다시 풀기(/?retry=)는 false */
    case quiz(verseId: Int, recite: Bool = false, from: String? = nil, picked: Bool = false)
    /** 새 말씀 심기·퀴즈로(/, /?new=1) — 퀴즈 탭으로 */
    case newQuiz
    /** 정원 첫 화면으로(/garden) */
    case gardenRoot
    case login
    case bible
    /** 모임 탭은 M5 — 연결 전에는 아무것도 하지 않는다 */
    case group
    case unknown
}

enum GardenRouter {
    static func query(_ path: String) -> [String: String] {
        let comps = URLComponents(string: "https://x" + (path.hasPrefix("/") ? path : "/" + path))
        return Dictionary((comps?.queryItems ?? []).map { ($0.name, $0.value ?? "") }, uniquingKeysWith: { a, _ in a })
    }

    /// 경로의 # 뒤 자리 이름(/garden#faith-tree → "faith-tree"). 없거나 비면 nil
    static func fragment(_ raw: String) -> String? {
        let parts = raw.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false)
        guard parts.count == 2, !parts[1].isEmpty else { return nil }
        return String(parts[1])
    }

    /// 안드로이드 화면이 부르는 경로 문자열을 iOS 행동으로 바꾼다.
    static func action(_ raw: String) -> GardenAction {
        let noFragment = raw.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false).first.map(String.init) ?? raw
        let pathOnly = noFragment.split(separator: "?", maxSplits: 1, omittingEmptySubsequences: false).first.map(String.init) ?? noFragment
        let q = query(noFragment)
        let parts = pathOnly.split(separator: "/").map(String.init)
        if parts.isEmpty {
            // 다시 풀기가 고른 절보다 먼저다(안드로이드 QuizEntry.parse)
            if let v = q["retry"].flatMap(Int.init), v > 0 { return .quiz(verseId: v, recite: q["mode"] == "recite", from: LoopRules.from(q["from"])) }
            if let v = q["verse"].flatMap(Int.init), v > 0 { return .quiz(verseId: v, recite: q["mode"] == "recite", from: LoopRules.from(q["from"]), picked: true) }
            return .newQuiz
        }
        switch parts[0] {
        case "garden": return .gardenRoot
        case "list": return .push(.list(kind: q["kind"] ?? "planted"))
        case "stats": return .push(.stats)
        case "ranking": return .push(.ranking)
        case "meadow": return .push(.meadow)
        // /recover 는 계정 복구다(인증서 화면이 아니다) — 토큰이 링크 해시에 있어 앱(RootView, RecoveryLink)이 연다
        case "cert": return .push(.cert)
        case "advent": return .push(.advent)
        case "login": return .login
        case "group": return .group
        case "journey": return .push(.journey(id: q["id"].flatMap { $0.isEmpty ? nil : $0 }))
        case "account":
            if parts.count > 1, parts[1] == "journal" { return .push(.journal(verseId: q["verseId"].flatMap(Int.init))) }
            return .login
        case "library":
            if parts.count > 1 { return parts[1] == "trial" ? .push(.trial) : .push(.course(id: parts[1])) }
            return .push(.library(shelf: q["shelf"].flatMap { $0.isEmpty ? nil : $0 }))
        case "seasons":
            if parts.count > 1 { return .push(.season(id: parts[1])) }
            return .unknown
        case "decor-share":
            if parts.count > 1 { return .push(.decorShare(token: parts[1])) }
            return .unknown
        case "gift-pass":
            // 받은 선물권 화면(안드로이드 NativeRoutes 와 같다). 맛보기(/gift-pass/preview)는 웹 화면이다.
            // 2026-12-19 사용자 결정으로 되살렸다(12-06 의 App Store 3.1.1 제외는 사용자 결정이 아니었다). 서버 AASA 도 /gift-pass/* 를 앱으로 연다.
            if parts.count > 1, parts[1] != "preview" { return .push(.giftPass(code: parts[1].removingPercentEncoding ?? parts[1], ref: q["ref"])) }
            return .unknown
        case "bible":
            if parts.count > 2, let b = Int(parts[1]), let c = Int(parts[2]) { return .push(.chapter(bookId: b, chapter: c)) }
            return .bible
        default: return .unknown
        }
    }
}

/// 화면이 경로로 옮겨 가는 길 — 정원 화면(GardenView)이 넣어 준다. 정원 밖에서 열면 아무것도 하지 않는다.
struct GardenGo {
    var run: (String) -> Void = { _ in }
    func callAsFunction(_ path: String) { run(path) }
}

private struct GardenGoKey: EnvironmentKey {
    static let defaultValue = GardenGo()
}

/// 퀴즈 시트를 닫을 때마다 하나씩 는다 — 뒤에 깔린 화면이 진도(🌱)를 다시 읽는 신호.
private struct GardenRefreshKey: EnvironmentKey {
    static let defaultValue = 0
}

extension EnvironmentValues {
    var gardenGo: GardenGo {
        get { self[GardenGoKey.self] }
        set { self[GardenGoKey.self] = newValue }
    }
    var gardenRefresh: Int {
        get { self[GardenRefreshKey.self] }
        set { self[GardenRefreshKey.self] = newValue }
    }
}

/// 정원 탭 스택이 경로 하나를 그린다.
struct GardenDestination: View {
    let path: GardenPath

    var body: some View {
        // 「웹으로」 돌린 화면은 탭 주소가 아니라 이 화면의 주소를 연다(AppSwitchGate)
        screen.environment(\.bqWebPath, path.webPath)
    }

    @ViewBuilder private var screen: some View {
        switch path {
        case .list(let kind): GardenListView(kind: kind)
        case .stats: StatsView(embedded: true)
        case .ranking: RankingView().bqSwitch("ranking")
        case .meadow: GardenMeadowView().bqSwitch("meadow")
        case .library(let shelf): LibraryView(startShelf: shelf).bqSwitch("library")
        case .course(let id): LibraryCourseView(id: id).bqSwitch("library")
        case .trial: LibraryTrialView().bqSwitch("library")
        case .cert: CertView().bqSwitch("cert")
        case .journey(let id): JourneyView(id: id).bqSwitch("journey")
        case .journal(let verseId): JournalView(verseId: verseId).bqSwitch("journal")
        case .season(let id): SeasonDetailView(id: id).bqSwitch("seasons")
        case .advent: SeasonAdventView().bqSwitch("seasons")
        case .decorShare(let token): DecorShareView(token: token).bqSwitch("decorShare").bqSwitch("meadow")
        case .giftPass(let code, let ref): GardenGiftPassView(rawCode: code, ref: ref)
        case .chapter(let b, let c): GardenChapterHost(ref: ChapterRef(bookId: b, chapter: c))
        }
    }
}

// MARK: - 날짜(한국 시간)

enum GardenDate {
    static let kstZone = TimeZone(identifier: "Asia/Seoul")!

    private static let isoFrac: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()
    private static let isoPlain = ISO8601DateFormatter()

    static func date(_ s: String) -> Date? { isoFrac.date(from: s) ?? isoPlain.date(from: s) }
    static func millis(_ s: String) -> Double? { date(s).map { $0.timeIntervalSince1970 * 1000 } }

    static func format(_ d: Date, _ pattern: String) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "ko_KR")
        f.timeZone = kstZone
        f.dateFormat = pattern
        return f.string(from: d)
    }

    /// 「10. 20. 오후 10:35」 — 안드로이드 Garden.kst
    static func kst(_ iso: String) -> String { date(iso).map { format($0, "M. d. a h:mm") } ?? "" }
    /// 「9월 30일」
    static func monthDay(_ iso: String) -> String { date(iso).map { format($0, "M월 d일") } ?? "" }
    /// 「2026.09.30」
    static func dot(_ iso: String) -> String { date(iso).map { format($0, "yyyy.MM.dd") } ?? "" }

    /// 「2026년 9월 1일」 — 날짜만 온 값(YYYY-MM-DD)은 그 날짜 그대로(안드로이드 KoreanDate.label)
    static func label(_ value: String) -> String {
        if value.range(of: #"^\d{4}-\d{2}-\d{2}$"#, options: .regularExpression) != nil {
            let p = value.split(separator: "-").compactMap { Int($0) }
            return p.count == 3 ? "\(p[0])년 \(p[1])월 \(p[2])일" : ""
        }
        return date(value).map { format($0, "yyyy년 M월 d일") } ?? ""
    }

    /// 한국 날짜 「2026-11-27」
    static func todayKey(_ now: Date = Date()) -> String { format(now, "yyyy-MM-dd") }

    static var kstCalendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = kstZone
        return c
    }
}

// MARK: - 원본 응답 요청

/// ApiClient.shared 와 같은 쿠키 저장소·Origin 으로 보내되, 오류 본문을 통째로 돌려준다(본인 구매 되묻기처럼 오류 본문에 필드가 더 있다).
struct GardenRaw {
    let status: Int
    let data: Data
    var ok: Bool { (200..<300).contains(status) }
    func decode<T: Decodable>(_ type: T.Type) -> T? { try? JSONDecoder().decode(type, from: data) }
    var error: ApiError? { decode(ApiError.self) }
    var text: String? { String(data: data, encoding: .utf8) }
}

enum GardenNet {
    private static let session: URLSession = {
        let config = URLSessionConfiguration.default
        config.httpCookieStorage = HTTPCookieStorage.shared
        config.httpShouldSetCookies = true
        config.httpCookieAcceptPolicy = .always
        config.timeoutIntervalForRequest = 20
        // 사용자별 응답만 오가는 통로 — 늘 새로 받고(정책) 디스크에도 남기지 않는다(urlCache=nil, 2026-12-01 Api.swift 와 같은 규칙)
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.urlCache = nil
        return URLSession(configuration: config)
    }()

    /// 네트워크 실패면 nil
    static func send(_ method: String, _ path: String, json: [String: Any]? = nil, accept: String = "application/json") async -> GardenRaw? {
        let api = ApiClient.shared
        await api.ensureSession()
        var req = api.request(path, method: method)
        req.setValue(accept, forHTTPHeaderField: "Accept")
        if let json {
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try? JSONSerialization.data(withJSONObject: json)
        }
        do {
            let (data, response) = try await session.data(for: req)
            return GardenRaw(status: (response as? HTTPURLResponse)?.statusCode ?? 0, data: data)
        } catch {
            return nil
        }
    }

    static func get(_ path: String) async -> GardenRaw? { await send("GET", path) }
    static func post(_ path: String, _ body: [String: Any]) async -> GardenRaw? { await send("POST", path, json: body) }
    static func patch(_ path: String, _ body: [String: Any]) async -> GardenRaw? { await send("PATCH", path, json: body) }
    static func delete(_ path: String, _ body: [String: Any]) async -> GardenRaw? { await send("DELETE", path, json: body) }

    static func enc(_ s: String) -> String {
        s.addingPercentEncoding(withAllowedCharacters: .alphanumerics.union(CharacterSet(charactersIn: "-._~"))) ?? s
    }
}

/// 서버 시각 — 물주기 단추가 열리는 기준(웹 useGardenClock 처럼 /api/server-time 과의 차이를 잰다).
struct GardenServerTime: Decodable { let now: Double }

final class GardenClock {
    /// 이 실행에서 잰 서버 시각 차이 — 프로세스당 한 번만 잰다(12-15 반응 시간: 정원 탭에 돌아올 때마다 /api/server-time 을 불렀다).
    /// 정원·목록이 같이 쓴다. 메인 스레드(화면 모델)에서만 읽고 쓴다
    private static var measured: Double?
    private var offset: Double? = GardenClock.measured
    func sync() async {
        if let m = Self.measured { offset = m; return }
        let before = Date().timeIntervalSince1970 * 1000
        guard case .ok(_, let d) = await ApiClient.shared.get("/api/server-time"), let t = ApiClient.decode(GardenServerTime.self, d) else { return }
        let after = Date().timeIntervalSince1970 * 1000
        let o = t.now - (before + after) / 2
        offset = o
        Self.measured = o
    }
    /** 서버 기준 지금(ms). 아직 못 쟀으면 0 */
    func now() -> Double { offset.map { Date().timeIntervalSince1970 * 1000 + $0 } ?? 0 }
}

/// 정원 탭 복귀 가드(12-15 반응 시간) — 마지막으로 받은 뒤 30초가 지났거나, 그 사이 정원을 바꾸는 일(채점)이 있었으면 다시 받는다
enum GardenReturn {
    /// 안드로이드 ReturnGap.BROWSE_MS 와 같은 30초
    static let browseGap: TimeInterval = 30
    static func due(loadedAt: Date?, changedAt: Date?, now: Date, gap: TimeInterval = GardenReturn.browseGap) -> Bool {
        guard let loadedAt else { return true }
        if let changedAt, changedAt >= loadedAt { return true }
        return now.timeIntervalSince(loadedAt) >= gap
    }
}

/// 정원을 바꾸는 일이 있었던 때 — 채점(QuizModel.submit)이 적는다. 정원 탭이 돌아올 때 30초 가드를 건너뛰고 바로 다시 받게
@MainActor
enum GardenChanges {
    private(set) static var at: Date?
    static func mark(_ now: Date = Date()) { at = now }
}

// MARK: - 작은 부품

enum GardenStyle {
    /** 웹 카드 h2 — font-serif font-bold 16 */
    static let h2 = Bq.display(17, relativeTo: .headline)
    static let warn = Bq.dynamic(light: 0xB45309, dark: 0xFCD34D)
    static let sage600 = Bq.rgb(0x5F7D58)
}

extension Int {
    /** 「1,234」 */
    var grouped: String {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.locale = Locale(identifier: "ko_KR")
        return f.string(from: NSNumber(value: self)) ?? "\(self)"
    }
}

/// ‹ 1 / 3쪽 › — 안드로이드 BqPager·SimplePager
struct GardenPager: View {
    let page: Int
    let pages: Int
    var label: String = ""
    var total: Int? = nil
    var unit: String = "개"
    /// 개수 앞말 — 안드로이드 BqPager 는 「  · 전체 N개」, 돌 보기(StatsScreens)·양 보기(Meadow)는 손으로 그린 「 · 모두 N개」다
    var style: TotalStyle = .all
    let onPage: (Int) -> Void

    enum TotalStyle { case all, every }

    /// 가운데 글자 — 안드로이드와 글자 그대로(BqPager 는 가운뎃점 앞이 두 칸)
    static func text(page: Int, pages: Int, total: Int?, unit: String = "개", style: TotalStyle = .all) -> String {
        let head = "\(page + 1) / \(pages)쪽"
        guard let total else { return head }
        switch style {
        case .all: return head + "  · 전체 \(total.grouped)\(unit)"
        case .every: return head + " · 모두 \(total)\(unit)"
        }
    }

    var body: some View {
        if pages > 1 {
            HStack(spacing: 12) {
                Button { onPage(page - 1) } label: { Text("‹").font(.title2.weight(.bold)).frame(minWidth: 44, minHeight: 44) }
                    .disabled(page <= 0)
                    .accessibilityLabel("이전 쪽 \(label)")
                Text(Self.text(page: page, pages: pages, total: total, unit: unit, style: style))
                    .font(.footnote).foregroundStyle(Bq.muted)
                Button { onPage(page + 1) } label: { Text("›").font(.title2.weight(.bold)).frame(minWidth: 44, minHeight: 44) }
                    .disabled(page + 1 >= pages)
                    .accessibilityLabel("다음 쪽 \(label)")
            }
            .foregroundStyle(Bq.accentStrong)
            .frame(maxWidth: .infinity)
        }
    }
}

/// 실패 문장 + 「다시 불러오기」
struct GardenRetry: View {
    let message: String
    var label: String = "다시 불러오기"
    let action: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(message).font(.body).foregroundStyle(Bq.body)
            Button(label, action: action).buttonStyle(SecondaryButtonStyle())
        }
        .bqCard()
    }
}

/// 밑줄 글자 단추(안드로이드 BqTextLink)
struct GardenTextLink: View {
    let title: String
    var strong = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title).underline().font(strong ? .body.weight(.bold) : .body)
                .foregroundColor(strong ? Bq.accentStrong : Bq.muted)
                .frame(minHeight: 44)
        }
        .buttonStyle(.plain)
    }
}

/// 작은 주 행동 단추(웹 rounded-xl bg-sage-600) — 폭은 글자만큼
struct GardenSolidButton: View {
    let title: String
    var enabled = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title).font(.body.weight(.bold)).foregroundColor(Bq.onAccent)
                .padding(.horizontal, 16).frame(minHeight: 44)
                .background(Bq.accent.opacity(enabled ? 1 : 0.5), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
    }
}

/// 앱 호스트 그림(/kick/…, /meadow/…) — 못 받으면 연한 판만
struct GardenRemoteImage: View {
    let path: String
    var fill = true
    /** 그림 위에 얹는 조각(돌·장식·양)은 받는 동안 비워 둔다 */
    var placeholder = true

    var body: some View {
        if let bundled = BundledArt.image(path) {
            // layout-ok: 부품 정의 — 쓰는 쪽이 크기를 못박는다(scripts/lint_layout.py 가 쓰는 자리마다 본다)
            if fill { Image(uiImage: bundled).resizable().scaledToFill() } else { Image(uiImage: bundled).resizable().scaledToFit() }
        } else {
            remote
        }
    }

    private var remote: some View {
        AsyncImage(url: URL(string: ApiClient.shared.origin.absoluteString + path)) { phase in
            if let image = phase.image {
                // layout-ok: 부품 정의 — 쓰는 쪽이 크기를 못박는다
                if fill { image.resizable().scaledToFill() } else { image.resizable().scaledToFit() }
            } else if placeholder {
                Bq.softPanel
            } else {
                Color.clear
            }
        }
    }
}

/// 서버 정적 그림 중 앱에 같이 넣은 것(2026-12-02) — 안드로이드 BundledArt.kt 와 같은 목록·같은 파일 이름.
/// 서버가 모든 경로를 `private, max-age=0, must-revalidate` 로 내보내 AsyncImage 가 화면에 들 때마다 서버에 다시 물었다.
/// 정원 맨 위 서재 그림·절기 그림이 한 박자 늦게 뜨던 원인이고, 믿음의 나무는 PNG 2.1MB 였다(앱 사본은 webp).
/// 목록에 없는 경로는 지금처럼 서버에서 받는다.
enum BundledArt {
    static let files: [String: String] = [
        "/kick/library.webp": "kick_library",
        "/kick/season-advent.webp": "kick_season_advent",
        "/kick/season-autumn.webp": "kick_season_autumn",
        "/kick/season-easter.webp": "kick_season_easter",
        "/kick/season-lent.webp": "kick_season_lent",
        "/kick/season-plain.webp": "kick_season_plain",
        "/kick/season-spring.webp": "kick_season_spring",
        "/kick/season-winter.webp": "kick_season_winter",
        "/kick/season-xmas-dark.webp": "kick_season_xmas_dark",
        "/kick/season-xmas-lit.webp": "kick_season_xmas_lit",
        "/kick/stone-field.webp": "kick_stone_field",
        "/kick/stone-mid.webp": "kick_stone_mid",
        "/kick/stone-small.webp": "kick_stone_small",
        "/kick/stone-tall.webp": "kick_stone_tall",
        "/meadow/meadow.webp": "meadow_meadow",
        "/meadow/lamb.webp": "meadow_lamb",
        "/meadow/sheep-stand.webp": "meadow_sheep_stand",
        "/meadow/sheep-graze.webp": "meadow_sheep_graze",
        "/faith/tree-green.png": "faith_tree_green",
    ]
    private static let cache = NSCache<NSString, UIImage>()

    static func image(_ path: String) -> UIImage? {
        guard let name = files[path] else { return nil }
        if let hit = cache.object(forKey: name as NSString) { return hit }
        guard let url = Bundle.main.url(forResource: name, withExtension: "webp"),
              let image = UIImage(contentsOfFile: url.path) else { return nil }
        cache.setObject(image, forKey: name as NSString)
        return image
    }
}

/// 공유 시트에 넘길 임시 파일. 화면을 떠나면 지운다.
enum GardenShareFile {
    static func write(_ data: Data, name: String) -> URL? {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("share", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent(name)
        try? FileManager.default.removeItem(at: url)
        do {
            try data.write(to: url, options: [.atomic, .completeFileProtection])
            return url
        } catch {
            return nil
        }
    }

    static func remove(_ url: URL?) {
        if let url { try? FileManager.default.removeItem(at: url) }
    }
}

/// 정원 탭 안에서 여는 성경 장 — 장 화면은 성경 탭이 넣어 주는 두 객체(책 목록·기능 스위치)를 환경에서 찾는데,
/// 정원 스택에는 그것이 없어 앱이 죽었다(12-26 화면 순회 시험에서 발견, 11-27 첫 판부터). 여기서 따로 만들어 넣는다.
struct GardenChapterHost: View {
    let ref: ChapterRef
    @StateObject private var books = BooksModel()
    @StateObject private var features = BibleFeatureStore()

    var body: some View {
        ChapterView(start: ref)
            .environmentObject(books)
            .environmentObject(features)
            .task { await features.refresh() }
    }
}
