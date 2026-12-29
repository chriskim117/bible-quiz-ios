import SwiftUI
import UIKit

// 해설 쇼츠 — 말씀 쇼츠 카드의 「🎬 해설 보기」. 계약: ~/bible-quiz-artifacts/2026-12-09/commentary-shorts/CONTRACT.md
// GET /api/shorts/commentary?verseId= 의 lines(1~4문장)를 그대로 쓴다. 배경 그림(그 쇼츠 카드와 같은 그림) 위에 글로.
// 2026-12-10 사용자 결정: 음성을 뺐다(기기 음성 품질이 낮다). 가급적 한 쪽에, 글자가 너무 작아지면 다음 쪽(CommentaryPages).
// 무료는 하루 1편 — 402 면 같은 문장 + 앱 안 구독 단추(SubscribeCta). 바깥 결제 링크는 두지 않는다(App Store 3.1.1).

/// 서버 응답 — { verseId, reference, lines, audioUrl, fullHref, remainingFree }
struct CommentaryShort: Decodable, Equatable {
    var verseId: Int
    var reference: String = ""
    var lines: [String] = []
    /// 서버는 언제나 null(12-10 음성 제거) — 옛 앱 호환 칸. 이 판은 읽지 않는다
    var audioUrl: String? = nil
    var fullHref: String = ""
    /// 무료면 오늘 남은 편수(0 또는 1), 구독자는 nil
    var remainingFree: Int? = nil

    init(verseId: Int, reference: String = "", lines: [String] = [], audioUrl: String? = nil, fullHref: String = "", remainingFree: Int? = nil) {
        self.verseId = verseId
        self.reference = reference
        self.lines = lines
        self.audioUrl = audioUrl
        self.fullHref = fullHref
        self.remainingFree = remainingFree
    }

    private enum K: String, CodingKey { case verseId, reference, lines, audioUrl, fullHref, remainingFree }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: K.self)
        verseId = try c.decode(Int.self, forKey: .verseId)
        reference = try c.decodeIfPresent(String.self, forKey: .reference) ?? ""
        let raw = try c.decodeIfPresent([String].self, forKey: .lines) ?? []
        lines = CommentaryShortsRules.clean(raw)
        audioUrl = try c.decodeIfPresent(String.self, forKey: .audioUrl)
        fullHref = try c.decodeIfPresent(String.self, forKey: .fullHref) ?? ""
        remainingFree = try c.decodeIfPresent(Int.self, forKey: .remainingFree)
    }
}

/// 웹·안드로이드와 같은 글자
enum CommentaryShortsCopy {
    static let button = "🎬 해설 보기"
    static let buttonLabel = "해설 쇼츠 보기"
    static var missing: String { bqCopy("이 말씀의 해설은 아직 준비 중이에요") }
    static var limit: String { bqCopy("오늘 무료 해설 쇼츠는 다 봤어요. 구독하면 언제든 볼 수 있어요.") }
    static var freeUsed: String { bqCopy("오늘 무료 해설 쇼츠를 봤어요 · 구독하면 언제든 볼 수 있어요") }
    static let full = "해설 전문 보기"
    static let prev = "이전"
    static let next = "다음"
    static var close: String { bqCopy("해설 쇼츠 닫기") }
    static let retry = "다시 시도"
    static let failed = "해설을 불러오지 못했어요. 잠시 후 다시 시도해 주세요."
    static let loading = "해설을 준비하고 있어요"
    static let fullTitle = "말씀 더 깊이"
    /// 한도·준비 중 카드의 닫기 단추 — 안드로이드 CommentaryShortsPlayer 「닫기」(✕ 의 읽기 이름 close 와 다르다)
    static let closeButton = "닫기"
    /// SubscribeCta 의 자리 이름(SubscribeGate.from 모양)
    static let subscribeFrom = "commentary_shorts"

    static func step(_ index: Int, _ count: Int) -> String { "\(index + 1)/\(count)" }
    static func stepLabel(_ index: Int, _ count: Int) -> String { "\(count)쪽 중 \(index + 1)쪽" }
}

/// 순수 규칙 — 시험이 잠근다
enum CommentaryShortsRules {
    /// 배경 그림 확대 — 10초에 1.0 → 1.08
    static let zoomSeconds = 10.0
    static let zoomTo: CGFloat = 1.08
    /// 그림이 없을 때의 바탕(안드로이드 BqTokens.Sage800)과 글 뒤 어두운 막(검정 알파, 안드로이드 CAPTION_SCRIM)
    static let backdrop: UInt32 = 0x333C2E
    static let scrim = 0.64

    /// 상태 카드의 단추 — 안드로이드 CommentaryShortsPlayer: 한도 = 구독하기·닫기, 준비 중 = 닫기, 실패 = 다시 시도만
    enum CardAction: Equatable { case subscribe, close, retry }

    static func cardActions(_ phase: CommentaryShortsModel.Phase) -> [CardAction] {
        switch phase {
        case .limit: return [.subscribe, .close]
        case .missing: return [.close]
        case .failed: return [.retry]
        case .loading, .ready: return []
        }
    }

    static func path(_ verseId: Int) -> String { "/api/shorts/commentary?verseId=\(verseId)" }

    /// 빈 문장만 뺀다 — 자르기·나누기는 서버가 한다(클라이언트는 lines 를 그대로 쓴다)
    static func clean(_ raw: [String]) -> [String] {
        let trimmed = raw.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        return trimmed.filter { !$0.isEmpty }
    }

    enum Outcome: Equatable {
        case ready(CommentaryShort)
        case limit(String)
        case missing
        case failed(String)
    }

    static func outcome(_ r: ApiResult) -> Outcome {
        switch r {
        case .ok(_, let data):
            guard let s = ApiClient.decode(CommentaryShort.self, data), !s.lines.isEmpty else { return .failed(CommentaryShortsCopy.failed) }
            return .ready(s)
        case .http(402, let e):
            let text = e?.error ?? ""
            return .limit(text.isEmpty ? CommentaryShortsCopy.limit : text)
        case .http(404, _):
            return .missing
        default:
            return .failed(CommonApi.message(r, CommentaryShortsCopy.failed))
        }
    }
}

/// 쪽 나누기 — 순수 계산(CommentaryShortsTests). 웹 lib/shorts/commentary-pages.ts·안드 CommentaryPages 와 같은 규칙.
/// 1. 전체(문장을 빈칸 하나로 이은 한 문단)를 maxPt 부터 1씩 줄여 칸에 들어가는 가장 큰 크기 → 한 쪽.
/// 2. minPt 에서도 안 들어가면 minPt 로 고정하고 앞 문장부터 들어가는 만큼씩 묶는다. 문장은 쪽 사이에서 자르지 않는다.
///    문장 하나가 칸을 넘으면 그 문장만 한 쪽(화면은 그 칸 안에서 스크롤).
enum CommentaryPages {
    static let maxPt = 26
    /// 이보다 작으면 쇼츠 위 글로 읽기 어렵다
    static let minPt = 20
    static let fontName = "GowunDodum-Regular"

    struct Layout: Equatable {
        var size: Int
        var pages: [[String]]
    }

    static func text(_ lines: [String]) -> String { lines.joined(separator: " ") }

    static func paginate(_ lines: [String], max: Int = maxPt, min: Int = minPt, fits: (String, Int) -> Bool) -> Layout {
        guard !lines.isEmpty else { return Layout(size: max, pages: []) }
        let all = text(lines)
        for size in stride(from: max, through: min, by: -1) where fits(all, size) {
            return Layout(size: size, pages: [lines])
        }
        var pages: [[String]] = []
        var cur: [String] = []
        for line in lines {
            if !cur.isEmpty && fits(text(cur + [line]), min) {
                cur.append(line)
            } else {
                if !cur.isEmpty { pages.append(cur) }
                cur = [line]
            }
        }
        if !cur.isEmpty { pages.append(cur) }
        return Layout(size: min, pages: pages)
    }

    /// 기준 크기(pt) → 실제 글자 크기 — 글자 크기 설정(Dynamic Type)을 따른다. 재기와 그리기가 같은 값을 쓴다
    static func scaled(_ size: Int) -> CGFloat {
        UIFontMetrics(forTextStyle: .title1).scaledValue(for: CGFloat(size))
    }

    static func lineSpacing(_ points: CGFloat) -> CGFloat { (points * 0.5).rounded() }

    /// 그 크기로 그 글이 width 폭에서 height 높이 안에 들어가는가
    static func fits(_ text: String, size: Int, width: CGFloat, height: CGFloat) -> Bool {
        let points = scaled(size)
        let font = UIFont(name: fontName, size: points) ?? .systemFont(ofSize: points)
        let style = NSMutableParagraphStyle()
        style.lineSpacing = lineSpacing(points)
        style.lineBreakStrategy = .hangulWordPriority
        let box = (text as NSString).boundingRect(
            with: CGSize(width: width, height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading],
            attributes: [.font: font, .paragraphStyle: style], context: nil)
        return ceil(box.height) <= height
    }
}

/// 바깥 세상 — 시험은 가짜로 바꾼다
struct CommentaryShortsDeps {
    var get: (String) async -> ApiResult

    @MainActor static func live() -> CommentaryShortsDeps {
        CommentaryShortsDeps(get: { await ApiClient.shared.get($0) })
    }
}

/// 해설 쇼츠 한 편 — 받기만 한다. 쪽 나누기는 칸 크기를 아는 화면이 CommentaryPages 로 한다
@MainActor
final class CommentaryShortsModel: ObservableObject {
    enum Phase: Equatable { case loading, ready, limit(String), missing, failed(String) }

    @Published private(set) var phase: Phase = .loading
    @Published private(set) var short: CommentaryShort?

    let verseId: Int
    private let deps: CommentaryShortsDeps
    private var fetching = false
    private var closed = false

    /// 기본값은 본문에서 — 기본 인자 식은 격리 없는 문맥에서 평가돼 @MainActor live() 를 부를 수 없다(CI)
    init(verseId: Int, deps: CommentaryShortsDeps? = nil) {
        self.verseId = verseId
        self.deps = deps ?? .live()
    }

    var lines: [String] { short?.lines ?? [] }
    /// 무료 이용자인가(서버 remainingFree 가 숫자) — 아래 안내
    var freeUser: Bool { short?.remainingFree != nil }

    func open() async {
        guard phase == .loading, short == nil, !fetching, !closed else { return }
        fetching = true
        let r = await deps.get(CommentaryShortsRules.path(verseId))
        fetching = false
        guard !closed else { return }
        switch CommentaryShortsRules.outcome(r) {
        case .ready(let s):
            short = s
            phase = .ready
        case .limit(let m): phase = .limit(m)
        case .missing: phase = .missing
        case .failed(let m): phase = .failed(m)
        }
    }

    func retry() async {
        guard case .failed = phase else { return }
        phase = .loading
        await open()
    }

    func close() { closed = true }
}

/// 띄울 해설 쇼츠 — 쇼츠 카드에서 넘긴다
struct CommentaryShortsLaunch: Identifiable, Equatable {
    let verseId: Int
    let reference: String
    /// 그 쇼츠 카드와 같은 그림(에셋 이름). nil 이면 짙은 단색
    let background: String?
    var id: Int { verseId }
}

/// 전체 화면 보기 — 배경 그림 천천히 확대 · 어두운 막 · 해설 글(칸에 맞춰 쪽 나눔) · 이전/다음 · 해설 전문 보기 · ✕.
/// 배경 음악은 그대로 둔다(자기 소리가 없다).
struct CommentaryShortsView: View {
    let launch: CommentaryShortsLaunch
    let close: () -> Void
    /// 「해설 전문 보기」 — 안드로이드처럼 이 화면을 닫고 쇼츠의 「말씀 더 깊이」 시트를 연다(ShortsView 가 넘긴다). nil 이면 이 화면 위 시트로
    var openFull: ((Int) -> Void)? = nil

    @StateObject private var model: CommentaryShortsModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.sizeCategory) private var sizeCategory
    @State private var zoom: CGFloat = 1
    @State private var fullOpen = false
    @State private var layout: CommentaryPages.Layout?
    @State private var page = 0

    init(launch: CommentaryShortsLaunch, close: @escaping () -> Void, openFull: ((Int) -> Void)? = nil) {
        self.launch = launch
        self.close = close
        self.openFull = openFull
        _model = StateObject(wrappedValue: CommentaryShortsModel(verseId: launch.verseId))
    }

    var body: some View {
        ZStack {
            backdrop
            VStack(spacing: 0) {
                topBar
                content
            }
        }
        .task { await model.open() }
        .onAppear(perform: startZoom)
        .onDisappear { model.close() }
        .sheet(isPresented: $fullOpen) { fullSheet }
        .accessibilityAction(.escape) { done() }
    }

    private func done() {
        model.close()
        close()
    }

    private func startZoom() {
        guard !reduceMotion else { return }
        withAnimation(.linear(duration: CommentaryShortsRules.zoomSeconds)) {
            zoom = CommentaryShortsRules.zoomTo
        }
    }

    @ViewBuilder private var backdrop: some View {
        GeometryReader { g in
            if let name = launch.background {
                Image(name)
                    .resizable()
                    .scaledToFill()
                    .frame(width: g.size.width, height: g.size.height)
                    .scaleEffect(zoom)
                    .clipped()
            } else {
                Bq.rgb(CommentaryShortsRules.backdrop)
            }
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
        Color.black.opacity(CommentaryShortsRules.scrim)
            .ignoresSafeArea()
            .accessibilityHidden(true)
    }

    /// ✕ · 그 옆 구절 위치(맨글자, 해설을 받은 뒤에만) — 안드로이드 CommentaryShortsPlayer 윗줄
    private var topBar: some View {
        HStack(spacing: 10) {
            Button(action: done) {
                Text("✕")
                    .font(.body.weight(.bold))
                    .foregroundStyle(Color.white)
                    .frame(width: ShortsLook.topControl, height: ShortsLook.topControl)
                    .background(Color.black.opacity(ShortsLook.buttonAlpha), in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(CommentaryShortsCopy.close)
            .accessibilityIdentifier("commentary-shorts.close")
            if model.phase == .ready, let ref = model.short?.reference, !ref.isEmpty {
                Text(ref)
                    .font(.body.weight(.bold))
                    .foregroundStyle(Color.white.opacity(0.92))
                    .lineLimit(1)
                    .accessibilityIdentifier("commentary-shorts.reference")
            }
            Spacer(minLength: 0)
        }
        .padding(16)
    }

    @ViewBuilder private var content: some View {
        switch model.phase {
        case .loading:
            // 안드로이드와 같이 도는 표시만(문장 없음)
            centered { ProgressView().tint(.white).accessibilityLabel(CommentaryShortsCopy.loading) }
        case .ready:
            reader
        case .limit(let message):
            centered { notice(message) }
        case .missing:
            centered { notice(CommentaryShortsCopy.missing) }
        case .failed(let message):
            centered { notice(message) }
        }
    }

    private func centered<V: View>(@ViewBuilder _ v: () -> V) -> some View {
        VStack { Spacer(minLength: 0); v(); Spacer(minLength: 0) }.frame(maxWidth: .infinity)
    }

    /// 글 칸(남은 높이 전부) + 아래 줄
    private var reader: some View {
        VStack(spacing: 0) {
            GeometryReader { g in
                let width = min(g.size.width, 560)
                let key = "\(Int(width))x\(Int(g.size.height))x\(sizeCategory)"
                ScrollView {
                    pageText
                        .frame(width: width, alignment: .leading)
                        .frame(minHeight: g.size.height)
                        .frame(maxWidth: .infinity)
                }
                .task(id: key) { measure(width: width, height: g.size.height) }
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 12)
            footer
        }
    }

    @ViewBuilder private var pageText: some View {
        if let l = layout {
            let lines = l.pages.indices.contains(page) ? l.pages[page] : model.lines
            let points = CommentaryPages.scaled(l.size)
            Text(CommentaryPages.text(lines))
                .font(.custom(CommentaryPages.fontName, fixedSize: points))
                .foregroundStyle(Color.white)
                .lineSpacing(CommentaryPages.lineSpacing(points))
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .shadow(color: .black.opacity(0.6), radius: 6, y: 2)
                .accessibilityIdentifier("commentary-shorts.text")
        }
    }

    private func measure(width: CGFloat, height: CGFloat) {
        guard width > 0, height > 0 else { return }
        let next = CommentaryPages.paginate(model.lines) { text, size in
            CommentaryPages.fits(text, size: size, width: width, height: height)
        }
        layout = next
        page = min(page, max(0, next.pages.count - 1))
    }

    private var footer: some View {
        let total = layout?.pages.count ?? 1
        return VStack(spacing: 10) {
            if total > 1 {
                HStack {
                    Button("‹ \(CommentaryShortsCopy.prev)") { page = max(0, page - 1) }
                        .buttonStyle(SecondaryButtonStyle())
                        .frame(maxWidth: 120)
                        .disabled(page == 0)
                        .accessibilityIdentifier("commentary-shorts.prev")
                    Spacer(minLength: 0)
                    Text(CommentaryShortsCopy.step(page, total))
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Color.white.opacity(0.92))
                        .accessibilityLabel(CommentaryShortsCopy.stepLabel(page, total))
                    Spacer(minLength: 0)
                    Button("\(CommentaryShortsCopy.next) ›") { page = min(total - 1, page + 1) }
                        .buttonStyle(SecondaryButtonStyle())
                        .frame(maxWidth: 120)
                        .disabled(page >= total - 1)
                        .accessibilityIdentifier("commentary-shorts.next")
                }
            }
            Button(CommentaryShortsCopy.full) { openFullCommentary() }
                .buttonStyle(PrimaryButtonStyle())
                .accessibilityIdentifier("commentary-shorts.full")
            if model.freeUser {
                Text(CommentaryShortsCopy.freeUsed)
                    .font(.body)
                    .foregroundStyle(Color.white.opacity(0.9))
                    .multilineTextAlignment(.center)
                // 앱 안 구독 화면(StoreKit)만 — App Store 결제가 꺼져 있으면 단추가 없다
                SubscribeCta(from: CommentaryShortsCopy.subscribeFrom)
            }
        }
        .frame(maxWidth: 560)
        .padding(.horizontal, 24)
        .padding(.bottom, 16)
    }

    /// 「해설 전문 보기」 — 안드로이드 openFullCommentary: 이 화면을 닫고 쇼츠의 「말씀 더 깊이」 시트
    private func openFullCommentary() {
        guard let openFull else { fullOpen = true; return }
        let verseId = launch.verseId
        done()
        openFull(verseId)
    }

    /// 한도·준비 중·실패 — 흰 카드(본문색 글, 가운데) 안에 단추(안드로이드 PlayerCard·CardText, 너비 480까지)
    private func notice(_ text: String) -> some View {
        VStack(spacing: 12) {
            Text(text)
                .font(.body)
                .foregroundStyle(Bq.body)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .fixedSize(horizontal: false, vertical: true)
            ForEach(CommentaryShortsRules.cardActions(model.phase), id: \.self) { action in
                switch action {
                case .subscribe:
                    SubscribeCta(from: CommentaryShortsCopy.subscribeFrom, strong: true)
                case .close:
                    Button(CommentaryShortsCopy.closeButton, action: done)
                        .buttonStyle(SecondaryButtonStyle())
                        .frame(maxWidth: 280)
                        .accessibilityIdentifier("commentary-shorts.card-close")
                case .retry:
                    Button(CommentaryShortsCopy.retry) { Task { await model.retry() } }
                        .buttonStyle(PrimaryButtonStyle())
                        .frame(maxWidth: 280)
                        .accessibilityIdentifier("commentary-shorts.retry")
                }
            }
        }
        .bqCard()
        .frame(maxWidth: 480)
        .padding(16)
        .accessibilityIdentifier("commentary-shorts.card")
    }

    private var fullSheet: some View {
        NavigationStack {
            ScrollView {
                DeeperCardView(verseId: launch.verseId)
                    .padding(16)
            }
            .navigationTitle(CommentaryShortsCopy.fullTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("닫기") { fullOpen = false }
                }
            }
        }
    }
}
