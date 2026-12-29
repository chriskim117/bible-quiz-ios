import Photos
import SwiftUI
import UIKit

// 2027 신년 말씀 뽑기(2026-12-15) — 명세 ~/bible-quiz-artifacts/2026-12-15/verse2027/SPEC.md, 서버 app/api/new-year-word/route.ts.
// GET  /api/new-year-word → { enabled, year, loggedIn, premium, word }   (word = 뽑은 말씀, 없으면 null)
// POST /api/new-year-word → 200 { word, created } / 401 login_required / 403 subscription_required / 503 new_year_word_off
// 사용자 상태라 캐시하지 않는다(docs/CACHING.md) — 홈·내 계정에 들어올 때마다 다시 묻고, 뽑으면 바로 배너·보관함을 바꾼다.
// 기기에 남기는 것은 홈 배너 자리를 먼저 잡는 지난 응답(ScreenSnapshotStore, 계정별)뿐이고, 받으면 늘 서버 값으로 덮는다.
// 이 파일은 응답 해석·규칙·모델·카드 그림·저장/공유, 화면은 NewYearWordViews.swift.

/// 뽑은 말씀 — 서버 present() 의 모양 그대로
struct NewYearWord: Codable, Equatable {
    var verseNo: Int
    var ref: String
    var text: String
    /// 배경 id(dawn-meadow 등) — 모르는 id 는 dawn-meadow 로 그린다(NewYearWordRules.assetName)
    var background: String
    /// 「2027 나의 말씀」·장절 글자색 "#rrggbb"
    var accent: String
    /// 뽑은 시각(ISO, UTC)
    var drawnAt: String

    enum CodingKeys: String, CodingKey { case verseNo, ref, text, background, accent, drawnAt }

    init(verseNo: Int, ref: String, text: String, background: String, accent: String, drawnAt: String) {
        self.verseNo = verseNo; self.ref = ref; self.text = text
        self.background = background; self.accent = accent; self.drawnAt = drawnAt
    }

    /// 본문·장절이 없으면 받지 않는다(그릴 것이 없다). 나머지는 빠져도 기본값으로 그린다
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        ref = try c.decode(String.self, forKey: .ref)
        text = try c.decode(String.self, forKey: .text)
        guard !ref.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw DecodingError.dataCorruptedError(forKey: .text, in: c, debugDescription: "빈 말씀")
        }
        verseNo = (try? c.decodeIfPresent(Int.self, forKey: .verseNo)) ?? 0
        background = (try? c.decodeIfPresent(String.self, forKey: .background)) ?? NewYearWordRules.fallbackBackground
        accent = (try? c.decodeIfPresent(String.self, forKey: .accent)) ?? ""
        drawnAt = (try? c.decodeIfPresent(String.self, forKey: .drawnAt)) ?? ""
    }
}

/// GET 응답
struct NewYearWordState: Codable, Equatable {
    var enabled: Bool
    var year: Int
    var loggedIn: Bool
    var premium: Bool
    var word: NewYearWord?

    enum CodingKeys: String, CodingKey { case enabled, year, loggedIn, premium, word }

    init(enabled: Bool, year: Int = NewYearWordRules.year, loggedIn: Bool, premium: Bool, word: NewYearWord?) {
        self.enabled = enabled; self.year = year; self.loggedIn = loggedIn; self.premium = premium; self.word = word
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        // enabled 가 없으면 꺼진 것으로 본다 — 모르는 응답으로 배너를 세우지 않는다
        enabled = (try? c.decodeIfPresent(Bool.self, forKey: .enabled)) ?? false
        year = (try? c.decodeIfPresent(Int.self, forKey: .year)) ?? NewYearWordRules.year
        loggedIn = (try? c.decodeIfPresent(Bool.self, forKey: .loggedIn)) ?? false
        premium = (try? c.decodeIfPresent(Bool.self, forKey: .premium)) ?? false
        // word 가 깨졌으면 없는 것으로 — 배너는 「뽑기」/「구독 회원 전용」으로 남는다
        word = (try? c.decodeIfPresent(NewYearWord.self, forKey: .word)) ?? nil
    }
}

/// POST 200 본문
struct NewYearWordDrawReply: Decodable {
    var word: NewYearWord
    var created: Bool?
}

/// 홈 배너의 네 모습(명세 ①)
enum NewYearWordBanner: Equatable {
    /// 배너 없음 — 꺼졌거나(enabled=false) 아직/못 받았다
    case hidden
    /// 상태 A — 구독 회원·아직 안 뽑음
    case draw
    /// 상태 B — 뽑은 뒤(구독이 끝나도 뽑은 말씀은 계속 보인다)
    case drawn(NewYearWord)
    /// 상태 C — 로그인 안 했거나 구독 아님
    case locked

    static func from(_ state: NewYearWordState?) -> NewYearWordBanner {
        guard let s = state, s.enabled else { return .hidden }
        if let w = s.word { return .drawn(w) }
        if s.loggedIn && s.premium { return .draw }
        return .locked
    }
}

/// 뽑기 결과
enum NewYearWordDrawOutcome: Equatable {
    case word(NewYearWord, created: Bool)
    /// 401 — 로그인 화면으로
    case login
    /// 403 — 구독 회원 아님 안내(⑤)
    case subscribe
    /// 그 밖(503 꺼짐·500·연결 실패) — 「잠시 후 다시 시도해 주세요」
    case failed

    static func from(_ r: ApiResult) -> NewYearWordDrawOutcome {
        switch r {
        case .ok(_, let data):
            guard let reply = ApiClient.decode(NewYearWordDrawReply.self, data) else { return .failed }
            return .word(reply.word, created: reply.created ?? false)
        case .http(let status, let e):
            if status == 401 || e?.code == "login_required" { return .login }
            if status == 403 || e?.code == "subscription_required" { return .subscribe }
            return .failed
        case .network:
            return .failed
        }
    }
}

/// 규칙·문구 — 시험(NewYearWordTests)이 잠근다
enum NewYearWordRules {
    static let year = 2027
    static let path = "/api/new-year-word"
    static let fallbackBackground = "dawn-meadow"
    /// 서버 lib/new-year-word/catalog.ts NEW_YEAR_BACKGROUNDS 의 id — 앱과의 계약(바뀌지 않는다)
    static let backgrounds = ["dawn-meadow", "blossom-sky", "sea-sunrise", "dove-olive", "lake-morning",
                              "wheat-gold", "garden-path", "sky-rays", "hills-rainbow", "snow-dawn"]
    /// dawn-meadow 의 accent — 글자색을 못 읽으면 이것으로
    static let fallbackAccent: UInt32 = 0xA8475F

    /// 배경 id → 에셋 이름(Assets.xcassets/NewYearWord/nyw_<id 의 - 를 _ 로>). 모르는 id 는 dawn-meadow
    static func assetName(background: String) -> String {
        let id = backgrounds.contains(background) ? background : fallbackBackground
        return "nyw_" + id.replacingOccurrences(of: "-", with: "_")
    }

    /// "#rrggbb" → 0xRRGGBB. 모양이 다르면 dawn-meadow 의 색
    static func accentHex(_ raw: String) -> UInt32 {
        let s = raw.trimmingCharacters(in: .whitespaces)
        guard s.count == 7, s.hasPrefix("#"), let v = UInt32(s.dropFirst(), radix: 16) else { return fallbackAccent }
        return v
    }

    /// 뽑은 날(한국 날짜) — 「2026. 12. 15. 뽑음」. 시각을 못 읽으면 nil(줄을 그리지 않는다)
    static func drawnLabel(_ iso: String) -> String? {
        guard let d = parseISO(iso) else { return nil }
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Asia/Seoul")!
        let c = cal.dateComponents([.year, .month, .day], from: d)
        guard let y = c.year, let m = c.month, let day = c.day else { return nil }
        return "\(y). \(m). \(day). 뽑음"
    }

    static func parseISO(_ iso: String) -> Date? {
        let withFraction = ISO8601DateFormatter()
        withFraction.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = withFraction.date(from: iso) { return d }
        let plain = ISO8601DateFormatter()
        plain.formatOptions = [.withInternetDateTime]
        return plain.date(from: iso)
    }

    /// 낱말 단위 줄바꿈(웹 keep-all) — 한 어절 안의 글자 사이에 WORD JOINER(U+2060)를 넣어 띄어쓰기에서만 줄이 바뀌게 한다.
    /// SwiftUI Text 는 lineBreakStrategy 를 받지 않고, 카드는 ImageRenderer 로도 그리므로 UILabel 을 쓸 수 없다
    static let joiner: Character = "\u{2060}"
    static func keepAll(_ text: String) -> String {
        var out = ""
        var prev: Character?
        for ch in text {
            if let p = prev, !p.isWhitespace, !ch.isWhitespace { out.append(joiner) }
            out.append(ch)
            prev = ch
        }
        return out
    }

    /// 공유할 때 함께 보내는 글
    static func shareText(ref: String) -> String { "나의 \(year) 말씀 — \(ref)\n성경 퀴즈 노트에서 뽑았어요" }

    /// 저장 이미지 크기(px) — 기준 270×480 의 4배
    static let imageScale: CGFloat = 4
    static let baseWidth: CGFloat = 270
    static let baseHeight: CGFloat = 480

    // 화면 문장
    static let cardBadge = "\(year) 나의 말씀"
    static let saved = "사진에 저장했어요"
    static let saveDenied = "사진 저장을 허용해 주세요 · 설정 › 성경 퀴즈 노트 › 사진"
    static let saveFailed = "이미지를 저장하지 못했어요. 다시 시도해 주세요."
    static let drawFailed = "잠시 후 다시 시도해 주세요"
    /// 잠긴 배너 둘째 줄 — 앱 안 구독을 팔 때와 못 팔 때(안드로이드 NewYearWordCopy.LOCKED_LINE·LOCKED_LINE_NO_BILLING, SubscribeCopy.WEB_GUIDE 와 같은 규칙)
    static var lockedLine: String { bqCopy("구독하면 바로 뽑을 수 있어요") }
    static var lockedLineNoBilling: String { bqCopy("구독 회원 계정으로 로그인하면 뽑을 수 있어요") }
    static func lockedLine(billing: Bool) -> String { billing ? lockedLine : lockedLineNoBilling }
    static let learn = "알아보기"
    /// 뽑기 화면 — 서버가 꺼 두었을 때(enabled=false, 안드로이드 NywPhase.Off · NewYearWordCopy.OFF)
    static let off = "신년 말씀 뽑기를 잠시 쉬고 있어요"
    static func isOff(_ state: NewYearWordState?) -> Bool { state?.enabled == false }
    /// 구독 회원 아님 안내 — 손님의 단추(안드로이드 NewYearWordCopy.SHEET_LOGIN)
    static let sheetLogin = "로그인하고 말씀 뽑기"
    /// 상태 A 배너 오른쪽 겹친 그림 셋 — (배경 id, 기울기°, 가로 밀기) 안드로이드 FannedThumbs 와 같다
    static let fanThumbs: [(id: String, angle: Double, dx: CGFloat)] = [("sea-sunrise", -14, -22), ("dawn-meadow", -3, 0), ("sky-rays", 10, 22)]
    static let saveLabel = "이미지 저장"
    static let shareLabel = "카카오톡 공유"
}

/// 바깥 세상 — 시험은 가짜로 바꾼다(CommentaryShortsDeps 와 같은 모양)
struct NewYearWordDeps {
    var get: () async -> ApiResult
    var post: () async -> ApiResult
    /// 지난 응답을 둘 주인(자격 쿠키 해시) — 없으면 기기에 남기지 않는다
    var owner: () -> String?
    var store: ScreenSnapshotStore

    @MainActor static func live() -> NewYearWordDeps {
        NewYearWordDeps(get: { await ApiClient.shared.get(NewYearWordRules.path) },
                        post: { await ApiClient.shared.postJSON(NewYearWordRules.path, [:]) },
                        owner: { CommentaryStore.owner(origin: ApiClient.shared.origin) },
                        store: .shared)
    }
}

/// 홈 배너·뽑기 화면·내 계정 보관함이 함께 보는 값 — 한 곳에서 바뀌면(뽑기) 모두 바로 바뀐다
@MainActor
final class NewYearWordModel: ObservableObject {
    static let shared = NewYearWordModel(deps: .live())
    static let snapshotKey = "home-new-year-word"

    /// 이번 실행에서 서버가 준 마지막 값(같은 사람). nil = 아직 못 받았다
    @Published private(set) var state: NewYearWordState?
    /// 서버 값을 받기 전에 홈 배너 자리를 잡을 지난 응답 — 누르지 못하게 그린다
    @Published private(set) var placeholder: NewYearWordState?
    /// 「보러 가기」로 내 계정에 왔다 — 보관함 줄을 펼쳐 둔다(한 번 쓰면 끈다)
    @Published var openLockerOnce = false

    private let deps: NewYearWordDeps
    /// 늦게 온 옛 응답이 새 응답을 덮지 않게
    private var generation = 0
    /// 지금 값이 누구 것인가(로그인 정보의 userCode). nil = 손님이거나 아직 모른다
    private var who: String?

    init(deps: NewYearWordDeps) {
        self.deps = deps
        placeholder = readSnapshot()
    }

    var banner: NewYearWordBanner { .from(state) }
    /// 홈이 그릴 값 — 받았으면 서버 값, 받기 전이면 지난 응답
    var shown: NewYearWordState? { state ?? placeholder }
    var isPlaceholder: Bool { state == nil && placeholder != nil }
    /// 보관함에 보일 말씀(enabled 이고 뽑은 것이 있을 때만)
    var lockerWord: NewYearWord? { state?.enabled == true ? state?.word : nil }

    /// 로그인 정보가 바뀌었다 — 다시 물어야 하면 true.
    /// 첫 로그인 정보(모름 → 회원)는 같은 쿠키로 이미 묻고 있으니 다시 묻지 않는다. 단 받은 값이 손님 것이면(로그인 직후) 다시 묻는다.
    /// 다른 사람 값으로 바뀌면(로그아웃·계정 바꿈) 지난 사람의 말씀이 보이지 않게 먼저 걷는다
    func userChanged(_ code: String?) -> Bool {
        let before = who
        who = code
        if code == before { return false }
        if before == nil, code != nil, state?.loggedIn != false { return false }
        if before != nil {
            generation += 1
            state = nil
            placeholder = nil
        }
        return true
    }

    /// 다시 묻는다 — 홈·내 계정에 들어올 때마다
    func load() async {
        generation += 1
        let mine = generation
        let r = await deps.get()
        guard mine == generation else { return }
        if case .ok(_, let data) = r, let s = ApiClient.decode(NewYearWordState.self, data) {
            state = s
            placeholder = nil
            writeSnapshot(s)
        } else if state == nil {
            // 처음 받기가 실패하면 조용히 배너를 숨긴다(명세). 이번 실행에서 받은 값이 있으면 그대로 둔다 — 잠깐 끊겼다고 홈이 밀리지 않게
            placeholder = nil
        }
    }

    /// 뽑는다 — 성공하면 배너(B)·보관함을 바로 바꾼다
    func draw() async -> NewYearWordDrawOutcome {
        let outcome = NewYearWordDrawOutcome.from(await deps.post())
        if case .word(let w, _) = outcome {
            generation += 1 // 뽑기 전에 나간 GET 이 늦게 와서 「뽑기」로 되돌리지 않게
            var s = state ?? NewYearWordState(enabled: true, loggedIn: true, premium: true, word: nil)
            s.enabled = true
            s.loggedIn = true
            s.word = w
            state = s
            placeholder = nil
            writeSnapshot(s)
        }
        return outcome
    }

    private func readSnapshot() -> NewYearWordState? {
        guard let owner = deps.owner(), let data = deps.store.get(owner: owner, key: Self.snapshotKey) else { return nil }
        return try? JSONDecoder().decode(NewYearWordState.self, from: data)
    }

    private func writeSnapshot(_ s: NewYearWordState) {
        guard let owner = deps.owner(), let data = try? JSONEncoder().encode(s) else { return }
        deps.store.put(owner: owner, key: Self.snapshotKey, data: data)
    }
}

/// 카드 글꼴 — 명세: 앱에 세리프가 있으면 그것, 없으면 시스템 세리프. 앱 글꼴(고운돋움)은 세리프가 아니다.
/// iOS 에 한글 명조(AppleMyungjo)가 있으면 쓰고, 없으면 .serif 디자인(한글은 시스템 대체 글꼴로 그려진다).
/// 카드는 그림이라 글자 크기 설정(Dynamic Type)을 따르지 않는다 — 저장 이미지와 화면이 같은 그림이어야 한다
enum NewYearWordFont {
    static let myungjo = "AppleMyungjo"
    static let hasMyungjo: Bool = UIFont(name: myungjo, size: 15) != nil

    static func serif(_ size: CGFloat, bold: Bool = false) -> Font {
        if hasMyungjo { return Font.custom(myungjo, fixedSize: size).weight(bold ? .bold : .regular) }
        return .system(size: size, weight: bold ? .bold : .regular, design: .serif)
    }
}

/// 말씀 카드(9:16) — 화면·저장·공유가 같은 그림. 기준 270×480, 다른 폭은 비례로 키운다(명세 「말씀 카드」)
struct NewYearWordCard: View {
    let word: NewYearWord
    var width: CGFloat = NewYearWordRules.baseWidth
    /// 화면에서는 모서리 18, 저장 이미지는 네모(사진 앱에서 모서리 밖이 검게 보이지 않게)
    var rounded = true

    var body: some View {
        let s = width / NewYearWordRules.baseWidth
        let height = width * NewYearWordRules.baseHeight / NewYearWordRules.baseWidth
        let accent = Bq.rgb(NewYearWordRules.accentHex(word.accent))
        return ZStack {
            Image(NewYearWordRules.assetName(background: word.background))
                .resizable().scaledToFill()
                .frame(width: width, height: height)
                .clipped()
            VStack(spacing: 0) {
                Text(NewYearWordRules.cardBadge)
                    .font(.system(size: 11 * s, weight: .bold))
                    .tracking(11 * s * 0.12)
                    .foregroundColor(accent)
                    .lineLimit(1)
                    .padding(.vertical, 5 * s).padding(.horizontal, 12 * s)
                    .background(Color.white.opacity(0.86), in: Capsule())
                    .padding(.top, 22 * s)
                Spacer(minLength: 8 * s)
                VStack(spacing: 10 * s) {
                    Text(NewYearWordRules.keepAll(word.text))
                        .font(NewYearWordFont.serif(15 * s))
                        .lineSpacing(15 * s * 0.55)
                        .multilineTextAlignment(.center)
                        .foregroundColor(Bq.rgb(0x33303A))
                        .minimumScaleFactor(0.7)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(word.ref)
                        .font(.system(size: 12 * s, weight: .bold))
                        .foregroundColor(accent)
                        .lineLimit(1)
                }
                .padding(.vertical, 18 * s).padding(.horizontal, 16 * s)
                .frame(maxWidth: .infinity)
                .background(Color.white.opacity(0.80), in: RoundedRectangle(cornerRadius: 14 * s, style: .continuous))
                .padding(.horizontal, 18 * s)
                Spacer(minLength: 8 * s)
                HStack(spacing: 7 * s) {
                    Image("BrandMark")
                        .resizable().interpolation(.high).scaledToFill()
                        .frame(width: 20 * s, height: 20 * s)
                        .clipShape(RoundedRectangle(cornerRadius: 5 * s, style: .continuous))
                    Text("성경 퀴즈 노트")
                        .font(.system(size: 11 * s, weight: .bold))
                        .foregroundColor(Bq.rgb(0x47603F))
                }
                .padding(.top, 10 * s).padding(.bottom, 12 * s)
                .frame(maxWidth: .infinity)
                .background(Color.white.opacity(0.88))
            }
            .frame(width: width, height: height)
        }
        .frame(width: width, height: height)
        .clipShape(RoundedRectangle(cornerRadius: rounded ? 18 * s : 0, style: .continuous))
        .environment(\.colorScheme, .light)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(NewYearWordRules.cardBadge) 카드 — \(word.ref). \(word.text)")
    }
}

/// 카드 이미지 — 1080×1920 px(기준의 4배)로 그려 사진에 저장하거나 공유 창으로 보낸다(그림 그리기는 ImageRenderer, iOS 16+)
@MainActor
enum NewYearWordImage {
    static func render(_ word: NewYearWord) -> UIImage? {
        let r = ImageRenderer(content: NewYearWordCard(word: word, rounded: false))
        r.scale = NewYearWordRules.imageScale
        r.isOpaque = true
        return r.uiImage
    }

    enum SaveResult: Equatable { case saved, denied, failed }

    /// 사진 앨범에 JPG(품질 0.92)로 — 추가 전용 권한(NSPhotoLibraryAddUsageDescription)만 묻는다
    static func save(_ image: UIImage) async -> SaveResult {
        guard let jpeg = image.jpegData(compressionQuality: 0.92) else { return .failed }
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else { return .denied }
        do {
            try await PHPhotoLibrary.shared().performChanges {
                PHAssetCreationRequest.forAsset().addResource(with: .photo, data: jpeg, options: nil)
            }
            return .saved
        } catch {
            return .failed
        }
    }

    static func message(_ r: SaveResult) -> String {
        switch r {
        case .saved: return NewYearWordRules.saved
        case .denied: return NewYearWordRules.saveDenied
        case .failed: return NewYearWordRules.saveFailed
        }
    }
}
