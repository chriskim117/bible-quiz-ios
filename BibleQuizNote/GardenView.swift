import SwiftUI

// 말씀 정원(/garden) — 안드로이드 GardenModels.kt·GardenViewModels.kt·GardenScreens.kt 와 같은 모양·문장.
// GET /api/garden/summary 와 GET /api/review/queue?limit=20(서버 스위치가 꺼지면 404 — 그 칸만 숨긴다). 손님도 이 기기 정원으로 받는다.

struct PlantedItem: Decodable, Equatable, Identifiable {
    let id: String
    let verseId: Int
    let stage: Int
    let nextReviewAt: String
    let reference: String
    var short: String? = nil
    let text: String
}

struct Dawn: Decodable, Equatable {
    var streak: Int? = nil
    var best: Int? = nil
    var everWatered: Bool? = nil
    var restLeft: Bool? = nil
}

struct GardenGrowthPolicy: Decodable, Equatable {
    var id: String? = nil
    var minimumFruitDays: Int? = nil
    var milestoneDays: [Int]? = nil
    var reviewIntervalDays: [Int]? = nil

    var isSevenDay: Bool {
        id == "native-seven-day-v1" && minimumFruitDays == 7 && milestoneDays == [0, 1, 3, 5, 7] && reviewIntervalDays == [1, 2, 2, 2, 30]
    }
}

struct GardenSummary: Decodable, Equatable {
    var now: String? = nil
    var loggedIn: Bool? = nil
    var premium: Bool? = nil
    var guestRetentionDays: Int? = nil
    var planted: [PlantedItem] = []
    var dueIds: [String] = []
    var nextReviewAt: String? = nil
    var stageCounts: [Int] = [0, 0, 0, 0, 0]
    var dawn: Dawn? = nil
    var growthPolicy: GardenGrowthPolicy? = nil
}

/// 오늘 복습할 말씀(웹 components/ReviewQueue.tsx)
struct ReviewItem: Decodable, Equatable, Identifiable {
    let verseId: Int
    let reference: String
    var reasons: [String]? = nil
    var href: String? = nil
    var id: Int { verseId }
}
struct ReviewMetric: Decodable, Equatable { var correct: Int? = nil; var total: Int? = nil; var percent: Int? = nil }
struct ReviewQueue: Decodable, Equatable { var total: Int? = nil; var items: [ReviewItem] = []; var metric: ReviewMetric? = nil }

enum Garden {
    static let maxStage = 4
    static let stageLabels = ["씨앗", "새싹", "자람", "꽃", "열매"]
    /** components/StageIcon — 씨앗(0)은 그림으로 그린다 */
    static let stageIcons = ["🫘", "🌱", "🌿", "🌷", "🍎"]
    /** 웹 lib/dawn-streak.ts 와 같은 문장 */
    static let dawnRestLeft = "이번 주 쉼표가 남아 있어 하루는 쉬어도 이어져요"
    static let dawnRestUsed = "이번 주 쉼표를 썼어요 — 남은 날은 새벽마다 이어 주세요"

    static func growthDescription(_ p: GardenGrowthPolicy?) -> String {
        p?.isSevenDay == true
            ? "심은 시각부터 최소 7일이면 열매를 맺을 수 있어요. 물 줄 때마다 정답으로 복습하면 한 단계 자라요. 하루는 24시간이며, 늦게 복습하면 열매도 늦어져요."
            : "물 줄 때가 된 말씀을 정답으로 복습하면 한 단계 자라요. 각 말씀에 표시된 다음 물주기 시각을 확인해 주세요."
    }

    static func growthSchedule(_ p: GardenGrowthPolicy?) -> String {
        p?.isSevenDay == true
            ? "씨앗 0일 → 새싹 1일 → 자람 3일 → 꽃 5일 → 열매 7일\n복습 간격 1·2·2·2일 · 열매 손질 30일\n오답이나 반복 풀이로 성장 기한이 당겨지지 않아요. 기존 말씀의 예정 시각은 유지돼요."
            : "성장 일정은 서버에서 확인해요. 기존 말씀의 예정 시각은 유지돼요."
    }

    static func label(_ stage: Int) -> String { stageLabels[min(max(stage, 0), maxStage)] }

    /** lib/garden-clock.ts reviewWaitLabel — now 는 서버 시각(ms), 0 이면 아직 모름 */
    static func waitLabel(_ nextReviewAt: String, now: Double) -> String {
        guard let at = GardenDate.millis(nextReviewAt) else { return "일정을 확인해 주세요" }
        if now == 0 { return "물 줄 시각 확인 중…" }
        let ms = at - now
        if ms <= 0 { return "지금 물을 줄 수 있어요" }
        let seconds = Int((ms + 999) / 1000)
        if seconds < 60 { return "\(seconds)초 후 물주기" }
        let minutes = (seconds + 59) / 60
        if minutes < 60 { return "\(minutes)분 후 물주기" }
        let hours = minutes / 60
        return hours < 24 ? "\(hours)시간 \(minutes % 60)분 후 물주기" : "\(hours / 24)일 \(hours % 24)시간 후 물주기"
    }

    static func isDue(_ nextReviewAt: String, now: Double) -> Bool {
        now > 0 && (GardenDate.millis(nextReviewAt) ?? .greatestFiniteMagnitude) <= now
    }

    static let reviewReasons = ["due": "복습할 시간이 됐어요", "recent_incorrect": "최근 어려웠던 말씀", "used_hint": "힌트 없이 다시 떠올려 봐요",
                                "overdue": "복습을 기다리고 있어요", "waiting": "오랜만에 돌아볼 말씀"]
    static func reasons(_ i: ReviewItem) -> String { (i.reasons ?? []).compactMap { reviewReasons[$0] }.joined(separator: " · ") }
    /** 웹 reviewMetricLine — 기록이 없으면 그리지 않는다 */
    static func metric(_ m: ReviewMetric?) -> String? {
        guard let m, let total = m.total, total > 0 else { return nil }
        return "최근 30일, 일주일 넘게 지나 힌트 없이 떠올린 암송 \(m.correct ?? 0)/\(total)회 성공 (\(m.percent ?? 0)%)"
    }

    /** 오늘 복습할 말씀 응답이 맞는 모양인가(안드로이드 GardenViewModel review 검사) — 아니면 칸을 숨긴다 */
    static func validQueue(_ q: ReviewQueue) -> Bool {
        (q.total ?? 0) >= q.items.count && q.items.allSatisfy { $0.verseId > 0 && !$0.reference.isEmpty }
    }

    /** 서버가 준 정원이 맞는 모양인가(안드로이드 GardenViewModel 의 검사) */
    static func valid(_ s: GardenSummary) -> Bool {
        s.stageCounts.count == 5 && s.stageCounts.allSatisfy { $0 >= 0 } && s.stageCounts.reduce(0, +) == s.planted.count &&
            Set(s.planted.map(\.id)).count == s.planted.count &&
            s.planted.allSatisfy { !$0.id.isEmpty && $0.verseId > 0 && (0...4).contains($0.stage) && !$0.reference.isEmpty } &&
            s.dueIds.allSatisfy { id in s.planted.contains { $0.id == id } }
    }
}

@MainActor
final class GardenModel: ObservableObject {
    @Published var summary: GardenSummary?
    @Published var review: ReviewQueue?
    @Published var failed = false
    @Published var loading = false
    @Published var now: Double = 0
    /// 정원 안 자리로 옮겨 달라는 요청(/garden#faith-tree — 안드로이드 목록 「믿음의 나무 보러 가기」). 옮긴 뒤 비운다
    @Published var anchor: String?
    private let clock = GardenClock()
    private var epoch = 0
    /// 마지막으로 정원을 받은 때와 그때의 사람(자격 쿠키 해시) — 탭 복귀 가드(GardenReturn)가 본다
    private var loadedAt: Date?
    private var loadedOwner: String?

    /// 탭에 돌아왔을 때 — 30초 안이고, 그 사이 채점(GardenChanges)도 사람 바뀜도 없었으면 다시 묻지 않는다(12-15 반응 시간).
    /// 당겨서 새로 고침·다시 시도·시트 닫기는 load() 로 늘 새로 받는다
    func loadOnReturn() async {
        let owner = CommentaryStore.owner(origin: ApiClient.shared.origin)
        guard summary == nil || owner != loadedOwner
                || GardenReturn.due(loadedAt: loadedAt, changedAt: GardenChanges.at, now: Date()) else { return }
        await load()
    }

    func load() async {
        epoch += 1
        let stamp = epoch
        loading = true
        failed = false
        let startedAt = Date()
        let owner = CommentaryStore.owner(origin: ApiClient.shared.origin)
        async let s = ApiClient.shared.get("/api/garden/summary")
        async let q = ApiClient.shared.get("/api/review/queue?limit=20")
        let (sr, qr) = await (s, q)
        guard stamp == epoch else { return }
        var parsed: GardenSummary?
        if case .ok(_, let d) = sr, let v = ApiClient.decode(GardenSummary.self, d), Garden.valid(v) { parsed = v }
        var queue: ReviewQueue?
        if case .ok(_, let d) = qr, let v = ApiClient.decode(ReviewQueue.self, d), Garden.validQueue(v) { queue = v }
        summary = parsed
        review = parsed == nil ? nil : queue
        failed = parsed == nil
        loading = false
        if parsed != nil { loadedAt = startedAt; loadedOwner = owner } else { loadedAt = nil }
    }

    /// 서버 시각을 1초마다 새긴다 — 물 줄 시각이 오면 다시 읽는다(웹 GardenAutoRefresh)
    func tick() async {
        await clock.sync()
        while !Task.isCancelled {
            now = clock.now()
            if let next = summary?.nextReviewAt.flatMap(GardenDate.millis), now > 0, now >= next, !loading { await load() }
            try? await Task.sleep(nanoseconds: 1_000_000_000)
        }
    }
}

/// 정원 시트 — 구절 보기와 그 말씀 퀴즈를 한 자리에서 바꿔 띄운다(시트 둘을 겹쳐 띄우지 않는다)
enum GardenSheet: Identifiable, Equatable {
    case verse(PlantedItem)
    case quiz(verseId: Int, recite: Bool = false, from: String? = nil, picked: Bool = false)
    var id: String {
        switch self {
        case .verse(let p): return "v-\(p.id)"
        case .quiz(let v, let r, let f, let p): return "q-\(v)-\(r)-\(f ?? "")-\(p)"
        }
    }
}

struct GardenView: View {
    var openQuiz: () -> Void = {}
    /** 로그인 화면(설정 탭의 계정 칸)으로 — 리드가 연결한다 */
    var openLogin: () -> Void = {}
    var openBible: () -> Void = {}
    @StateObject private var model = GardenModel()
    @State private var path: [GardenPath] = []
    @State private var sheet: GardenSheet?
    @State private var refresh = 0
    /// 바깥 링크·알림이 연 정원 하위 화면(RootView.open → AppLinkInbox)
    @ObservedObject private var inbox = AppLinkInbox.shared

    var body: some View {
        NavigationStack(path: $path) {
            GardenHome(model: model)
                .navigationDestination(for: GardenPath.self) { GardenDestination(path: $0) }
        }
        .onReceive(inbox.$garden.compactMap { $0 }) { p in
            inbox.garden = nil
            sheet = nil
            path = []
            route(p)
        }
        .environment(\.gardenGo, GardenGo(run: route))
        .environment(\.gardenRefresh, refresh)
        .sheet(item: $sheet, onDismiss: {
            refresh += 1
            Task { await model.load() }
        }) { s in
            switch s {
            case .verse(let item):
                GardenVerseSheet(item: item, now: model.now) { p in route(p) } close: { sheet = nil }
                    .presentationDetents([.medium, .large])
            case .quiz(let verseId, let recite, let from, let picked):
                NavigationStack {
                    QuizView(entry: picked ? .picked(verseId: verseId, recite: recite) : .of(verseId: verseId, recite: recite), from: from)
                        .toolbar { ToolbarItem(placement: .cancellationAction) { Button("닫기") { sheet = nil } } }
                }
            }
        }
        .environment(\.gardenOpenVerse, { item in sheet = .verse(item) })
    }

    private func route(_ raw: String) {
        switch GardenRouter.action(raw) {
        case .push(let p): sheet = nil; path.append(p)
        case .quiz(let v, let r, let f, let p): sheet = .quiz(verseId: v, recite: r, from: f, picked: p)
        case .newQuiz: sheet = nil; openQuiz()
        case .gardenRoot:
            sheet = nil
            path = []
            if let a = GardenRouter.fragment(raw) { model.anchor = a }
        case .login: sheet = nil; openLogin()
        case .bible: sheet = nil; openBible()
        // 모임(/group…)은 모임 탭이 연다 — 탭 구조의 경로 열기로 넘긴다(초장 「모임으로 돌아가기」와 같은 길)
        case .group: sheet = nil; PushRouter.shared.open(url: raw)
        case .unknown: break
        }
    }
}

private struct GardenOpenVerseKey: EnvironmentKey {
    static let defaultValue: (PlantedItem) -> Void = { _ in }
}

extension EnvironmentValues {
    /// 정원 칸·열매를 누르면 그 구절 시트를 띄운다
    var gardenOpenVerse: (PlantedItem) -> Void {
        get { self[GardenOpenVerseKey.self] }
        set { self[GardenOpenVerseKey.self] = newValue }
    }
}

private let duePerPage = 5
private let plantsPerPage = 9

/// 정원 첫 화면 본문
struct GardenHome: View {
    @ObservedObject var model: GardenModel
    @Environment(\.gardenGo) private var go
    @Environment(\.gardenOpenVerse) private var openVerse
    @State private var explain = false
    @State private var duePage = 0
    @State private var plantPage = 0
    @State private var treePage = 0

    var body: some View {
        ScrollViewReader { proxy in
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("말씀 정원")
                    .font(Bq.display(24, relativeTo: .title))
                    .foregroundStyle(Bq.title)
                    .frame(maxWidth: .infinity)
                    .accessibilityAddTraits(.isHeader)
                // 2026-12-01 사용자 지시(안드로이드와 같게): 맨 위 말씀 서재 그림(누르면 서재), 그 아래 절기, 「오늘 복습할 말씀」은 맨 아래로
                // 2026-12-02 사용자 지시: 설명과 심기 단추를 그림 안에 겹친다(글자를 따로 빼지 않는다). 빈 정원은 아래 「첫 구절 심으러 가기」가 같은 일을 한다
                GardenLibraryBanner { go("/library") }
                SeasonGardenCard()
                if let s = model.summary {
                    content(s)
                } else if model.failed {
                    GardenRetry(message: "정원을 불러오지 못했어요. 연결을 확인하고 다시 시도해 주세요.") { Task { await model.load() } }
                } else {
                    Text("심은 말씀을 불러오고 있어요").foregroundStyle(Bq.muted).frame(maxWidth: .infinity, minHeight: 160)
                }
                GardenMoreLinks()
            }
            .padding(16)
        }
        // 목록에서 「믿음의 나무 보러 가기」로 돌아오면 나무 자리로 옮긴다(안드로이드 /garden#faith-tree)
        .onChange(of: model.anchor) { a in scrollToAnchor(a, proxy) }
        .onChange(of: model.summary != nil) { _ in scrollToAnchor(model.anchor, proxy) }
        }
        .background(Bq.page.ignoresSafeArea())
        .navigationTitle("정원")
        .navigationBarTitleDisplayMode(.inline)
        .task { await model.loadOnReturn() }
        .task { await model.tick() }
        .refreshable { await model.load() }
    }

    /// 정원이 아직 안 그려졌으면(요약 전) 기다렸다가 그린 뒤 옮긴다
    private func scrollToAnchor(_ a: String?, _ proxy: ScrollViewProxy) {
        guard let a, model.summary != nil else { return }
        model.anchor = nil
        DispatchQueue.main.async { withAnimation { proxy.scrollTo(a, anchor: .top) } }
    }

    @ViewBuilder private func content(_ s: GardenSummary) -> some View {
        let due = s.dueIds.compactMap { id in s.planted.first { $0.id == id } }
        let fruits = s.planted.filter { $0.stage == Garden.maxStage }
        if s.planted.count >= 3 && s.loggedIn != true { guestBanner(s) }
        if s.planted.isEmpty {
            OnboardingHint("garden.first")
            emptyCard
            GardenFaithTree(fruits: fruits, page: $treePage).id(GardenFaithTree.anchorId)
            if let q = model.review { GardenReviewPanel(queue: q) }
        } else {
            explainCard(due: due)
            summaryTiles(s, due: due.count, fruits: fruits.count)
            // 내 정원 듣기 — 안드로이드 PlaylistCard 와 같은 자리(요약 다음). 말씀 서재는 맨 위 그림으로 옮겼다(2026-12-01)
            GardenPlaylistCard(premium: s.premium == true, plantedCount: s.planted.count)
            GardenPaperLink(title: "🏅 암송 인증 도전 — 한 장을 통째로, 통과하면 인증서", bg: 0xFAF7EE, line: 0xE3D9BB, fg: 0x8A6D2F) { go("/cert") }
            if let d = s.dawn, (d.streak ?? 0) > 0 || d.everWatered == true { GardenDawnCard(dawn: d) }
            dueCard(s, due: due)
            plantsCard(s)
            GardenFaithTree(fruits: fruits, page: $treePage).id(GardenFaithTree.anchorId)
            stageCard(s)
            // 오늘 복습할 말씀 — 맨 아래(2026-12-01 사용자 지시)
            if let q = model.review { GardenReviewPanel(queue: q) }
        }
    }

    private func guestBanner(_ s: GardenSummary) -> some View {
        Button { go("/login") } label: {
            HStack(spacing: 12) {
                Text("지금 정원은 이 기기에만 저장돼요. \(s.guestRetentionDays ?? 90)일 동안 들르지 않으면 지워질 수 있어요. 로그인해 두면 기기를 바꿔도, 오래 쉬었다 와도 그대로 이어져요.")
                    .font(.callout).foregroundColor(Bq.amberFg).multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                Text("로그인").font(.footnote.weight(.bold)).foregroundColor(.white)
                    .padding(.horizontal, 14).padding(.vertical, 6)
                    .background(Bq.rgb(0xF59E0B), in: Capsule())
            }
            .padding(.horizontal, 16).padding(.vertical, 14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Bq.amberBg, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private var emptyCard: some View {
        // 안드로이드 빈 정원 카드에는 「내 정원」 제목이 없다. iOS 는 남긴다 — UI 시험(FlowUITests.testGardenThenStats)이 새 설치(빈 정원)에서 이 글자로 화면을 확인한다
        VStack(spacing: 12) {
            Text("내 정원").font(GardenStyle.h2).foregroundStyle(Bq.title).accessibilityAddTraits(.isHeader)
            GardenStageIcon(stage: 0, size: 36)
            Text("아직 심긴 말씀이 없어요.\n퀴즈를 풀어 정답을 맞추면 그 구절이 여기에 심겨요.")
                .font(.body).foregroundStyle(Bq.muted).multilineTextAlignment(.center)
            Button("첫 구절 심으러 가기") { go("/") }.buttonStyle(PrimaryButtonStyle())
        }
        .padding(16)
        .frame(maxWidth: .infinity)
        .bqCard()
    }

    private func explainCard(due: [PlantedItem]) -> some View {
        FirstVisitGate(.gardenFirst) { firstVisit in explainBody(due: due, firstVisit: firstVisit) }
    }

    private func explainBody(due: [PlantedItem], firstVisit: Bool) -> some View {
        let open = firstVisit || explain || !Onboarding.shared.introSeen
        return VStack(alignment: .leading, spacing: 10) {
            Button { if !firstVisit { explain.toggle() } } label: {
                HStack {
                    Text("정원은 이렇게 자라요").font(GardenStyle.h2).foregroundStyle(Bq.title)
                    Spacer()
                    if !firstVisit { Text(open ? "접기 ▴" : "펼치기 ▾").font(.callout).foregroundStyle(Bq.muted) }
                }
            }
            .buttonStyle(.plain)
            if open {
                Text("정답을 맞히면 씨앗이 심겨요. 물 줄 시간이 되면 복습 버튼이 열리고, 다시 정답을 맞히면 한 단계 자라요. 틀려도 이미 심은 말씀은 사라지지 않아요 — 처음 틀린 구절은 오답 노트에 모여요. 열매까지 자라면 믿음의 나무에 하나씩 맺혀요.")
                    .font(.body).foregroundStyle(Bq.muted)
            }
            if firstVisit {
                Button("알겠어요") { Onboarding.shared.dismiss(.gardenFirst) }.buttonStyle(SecondaryButtonStyle())
            }
            GardenTextLink(title: "오답 노트 보기") { go("/stats#wrong") }
            GardenSolidButton(title: due.isEmpty ? "새 말씀 심기" : "물 줄 말씀 \(due.count)개 돌보기") { go(due.isEmpty ? "/?new=1" : "/list?kind=due") }
            GardenExportRecordLink().padding(.top, 4)
        }
        .bqCard()
    }

    private func summaryTiles(_ s: GardenSummary, due: Int, fruits: Int) -> some View {
        HStack(spacing: 8) {
            summaryTile("🌱 \(s.planted.count)", "심긴 말씀", "/list?kind=planted")
            summaryTile("💧 \(due)", "물 줄 말씀", "/list?kind=due")
            summaryTile("🍎 \(fruits)", "맺은 열매", "/list?kind=fruit")
        }
    }

    private func summaryTile(_ value: String, _ label: String, _ href: String) -> some View {
        Button { go(href) } label: {
            VStack(spacing: 2) {
                Text(value).font(Bq.display(22, relativeTo: .title2)).foregroundStyle(Bq.accentStrong)
                Text(label).font(.callout).foregroundStyle(Bq.muted)
            }
            .frame(maxWidth: .infinity, minHeight: 72)
            .background(Bq.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Bq.line.opacity(0.6), lineWidth: 1))
            // 누르면 목록으로 간다는 표지 — 숫자 칸이라 글자 없는 동그라미만(12-15 시안 6번)
            .overlay(alignment: .topTrailing) { GoPill(compact: true).padding(6) }
        }
        .buttonStyle(GoRowButtonStyle())
    }

    private func dueCard(_ s: GardenSummary, due: [PlantedItem]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            (Text("💧 물 줄 말씀").foregroundColor(Bq.title) + Text(due.isEmpty ? "" : "  \(due.count)개").font(.body).foregroundColor(Bq.muted))
                .font(GardenStyle.h2)
            Text(Garden.growthDescription(s.growthPolicy)).font(.body).foregroundStyle(Bq.muted)
            if due.isEmpty {
                Text("지금은 물 줄 말씀이 없어요. 모두 촉촉해요 🌦" + (s.nextReviewAt.map { "\n다음 물주기: \(GardenDate.kst($0)) (한국 시간). 시간이 되면 목록이 갱신돼요." } ?? ""))
                    .font(.body).foregroundStyle(Bq.muted).multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity).padding(.vertical, 8)
            } else {
                let pages = (due.count + duePerPage - 1) / duePerPage
                let pg = min(max(duePage, 0), pages - 1)
                ForEach(Array(due.dropFirst(pg * duePerPage).prefix(duePerPage))) { item in
                    GardenDueRow(item: item) { openVerse(item) } water: { go("/?retry=\(item.verseId)") }
                }
                GardenPager(page: pg, pages: pages, label: "물 줄 말씀", total: due.count) { duePage = $0 }
            }
            // 안드로이드: 물 줄 말씀 카드 맨 아래 PushToggleStandalone(웹 PushToggle mt-3) — 물 줄 시간 알림을 여기서 켠다
            PushToggleStandalone()
                .padding(.top, 12)
                .accessibilityIdentifier("garden.pushToggle")
        }
        .bqCard()
    }

    private func plantsCard(_ s: GardenSummary) -> some View {
        let pages = max(1, (s.planted.count + plantsPerPage - 1) / plantsPerPage)
        let pg = min(max(plantPage, 0), pages - 1)
        let shown = Array(s.planted.dropFirst(pg * plantsPerPage).prefix(plantsPerPage))
        let columns = [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)]
        return VStack(alignment: .leading, spacing: 12) {
            Text("내 정원").font(GardenStyle.h2).foregroundStyle(Bq.title).accessibilityAddTraits(.isHeader)
            LazyVGrid(columns: columns, spacing: 8) {
                ForEach(shown) { item in
                    GardenPlantCell(item: item, now: model.now) { openVerse(item) }
                }
            }
            GardenPager(page: pg, pages: pages, label: "내 정원", total: s.planted.count) { plantPage = $0 }
        }
        .bqCard()
    }

    private func stageCard(_ s: GardenSummary) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("단계별로 보기").font(GardenStyle.h2).foregroundStyle(Bq.title)
            HStack(spacing: 6) {
                ForEach(0...Garden.maxStage, id: \.self) { i in
                    Button { go("/list?kind=stage\(i)") } label: {
                        VStack(spacing: 2) {
                            GardenStageIcon(stage: i, size: 18)
                            Text("\(s.stageCounts.indices.contains(i) ? s.stageCounts[i] : 0)").font(.body.weight(.bold)).foregroundStyle(Bq.accentStrong)
                            Text(Garden.stageLabels[i]).font(.footnote).foregroundStyle(Bq.muted)
                        }
                        .frame(maxWidth: .infinity, minHeight: 64)
                        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Bq.line, lineWidth: 1))
                        .overlay(alignment: .topTrailing) { GoPill(compact: true).padding(4) }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(GoRowButtonStyle())
                }
            }
            Text(Garden.growthSchedule(s.growthPolicy)).font(.callout).foregroundStyle(Bq.muted).multilineTextAlignment(.center).frame(maxWidth: .infinity)
        }
        .bqCard()
    }
}

/// iOS 에는 모임 탭(M5)이 아직 없다 — 안드로이드가 모임·홈에서 여는 화면을 정원 아래에서 연다. 기록 화면 길은 UI 시험이 누른다(garden.stats).
struct GardenMoreLinks: View {
    @Environment(\.gardenGo) private var go

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            row("내 기록 · 오답 노트", "chart.bar", "/stats").accessibilityIdentifier("garden.stats")
            Divider()
            row("오늘의 말씀 여정", "map", "/journey")
            Divider()
            row("나의 묵상·기도 기록", "book.closed", "/account/journal")
            Divider()
            row("선한 목자의 초장", "leaf", "/meadow")
            Divider()
            row("랭킹", "trophy", "/ranking")
            if SeasonAdvent.line() != nil {
                Divider()
                row("성탄까지 25절", "sparkles", "/advent")
            }
        }
        .bqCard()
    }

    private func row(_ title: String, _ icon: String, _ path: String) -> some View {
        Button { go(path) } label: {
            HStack {
                Label(title, systemImage: icon)
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(Bq.muted)
            }
            .foregroundStyle(Bq.accentStrong)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - 부품

/// 단계 그림 — 0단계(씨앗)는 웹 SVG 씨앗, 나머지는 🌱🌿🌷🍎
struct GardenStageIcon: View {
    let stage: Int
    var size: CGFloat = 24

    var body: some View {
        if stage > 0 {
            Text(Garden.stageIcons[min(stage, Garden.maxStage)]).font(.system(size: size))
        } else {
            GardenSeedShape().frame(width: size, height: size).accessibilityLabel("씨앗")
        }
    }
}

struct GardenSeedShape: View {
    var body: some View {
        Canvas { ctx, size in
            let k = size.width / 24
            func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x * k, y: y * k) }
            var seed = Path()
            seed.move(to: p(12, 2.6))
            seed.addCurve(to: p(19.4, 13.8), control1: p(16.9, 6), control2: p(19.4, 10.1))
            seed.addCurve(to: p(12, 21.4), control1: p(19.4, 18), control2: p(16.1, 21.4))
            seed.addCurve(to: p(4.6, 13.8), control1: p(7.9, 21.4), control2: p(4.6, 18))
            seed.addCurve(to: p(12, 2.6), control1: p(4.6, 10.1), control2: p(7.1, 6))
            seed.closeSubpath()
            ctx.fill(seed, with: .color(Bq.rgb(0xA97243)))
            var left = Path()
            left.move(to: p(12, 5.6))
            left.addCurve(to: p(8.2, 14.2), control1: p(9.4, 8.6), control2: p(8.2, 11.5))
            left.addCurve(to: p(11.6, 19.2), control1: p(8.2, 16.9), control2: p(9.6, 18.7))
            ctx.stroke(left, with: .color(Bq.rgb(0x8A5A30).opacity(0.75)), style: StrokeStyle(lineWidth: 1.1 * k, lineCap: .round))
            var right = Path()
            right.move(to: p(13.6, 6.4))
            right.addCurve(to: p(17.2, 13.8), control1: p(16, 9), control2: p(17.2, 11.4))
            right.addCurve(to: p(14.2, 18.9), control1: p(17.2, 16.2), control2: p(16, 18))
            ctx.stroke(right, with: .color(Bq.rgb(0xDCAE7B).opacity(0.85)), style: StrokeStyle(lineWidth: 1.6 * k, lineCap: .round))
        }
    }
}

/// 정원 맨 위 말씀 서재 그림 — 서재 화면과 같은 그림(/kick/library.webp, 16:9), 누르면 서재로(2026-12-01).
/// 그림 아래쪽 안에 서재 설명 두 줄과 서재 단추(그림과 같은 곳으로, 2026-12-02 사용자 지시: 1.1.28 은 정원 심기였다)를 그림 배색으로 겹친다(아래쪽 커튼 크림색 #F6F1E3, 글자·단추 짙은 세이지 #34502F)(2026-12-02 사용자 지시, 안드로이드 GardenLibraryBanner 와 같음)
struct GardenLibraryBanner: View {
    let action: () -> Void
    var body: some View {
        ZStack(alignment: .bottomLeading) {
            Button(action: action) {
                Color.clear
                    .aspectRatio(16.0 / 9.0, contentMode: .fit)
                    .overlay(GardenRemoteImage(path: "/kick/library.webp"))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("말씀 서재로 가기")
            .accessibilityIdentifier("garden.libraryBanner")
            VStack(alignment: .leading, spacing: 8) {
                Text(LoopCopy.gardenIntro)
                    .font(.footnote.weight(.bold)).foregroundColor(Bq.rgb(0x34502F)).fixedSize(horizontal: false, vertical: true)
                    .allowsHitTesting(false)
                Button(action: action) {
                    Text(LoopCopy.gardenIntroCta + " ›").font(.footnote.weight(.bold)).foregroundColor(Bq.rgb(0xF6F1E3))
                        .padding(.horizontal, 14).padding(.vertical, 7)
                        .background(Bq.rgb(0x34502F), in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("garden.introLibrary")
            }
            .padding(.horizontal, 16).padding(.top, 28).padding(.bottom, 14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(LinearGradient(stops: [.init(color: Bq.rgb(0xF6F1E3).opacity(0), location: 0), .init(color: Bq.rgb(0xF6F1E3).opacity(0.88), location: 0.3), .init(color: Bq.rgb(0xF6F1E3).opacity(0.96), location: 1)], startPoint: .top, endPoint: .bottom).allowsHitTesting(false))
        }
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
    }
}

/// 말씀 서재·암송 인증 — 웹 양피지색 상자 링크
struct GardenPaperLink: View {
    let title: String
    let bg: UInt32
    let line: UInt32
    let fg: UInt32
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title).font(.body.weight(.bold)).multilineTextAlignment(.center)
                .foregroundColor(Bq.dynamic(light: fg, dark: 0xFCD34D))
                .padding(.horizontal, 16).padding(.vertical, 12)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(Bq.dynamic(light: bg, dark: 0x1C1917), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Bq.dynamic(light: line, dark: 0x44403C), lineWidth: 1))
        }
        .buttonStyle(.plain)
    }
}

struct GardenDawnCard: View {
    let dawn: Dawn

    var body: some View {
        let streak = dawn.streak ?? 0
        let best = dawn.best ?? 0
        VStack(spacing: 2) {
            if streak > 0 {
                Text("🌅 새벽 물주기 \(streak)일째 — 새벽 4~8시에 물을 주면 이어져요").font(.body.weight(.bold))
                if best > streak { Text("가장 길게 이어간 기록은 \(best)일이에요").font(.callout).opacity(0.8) }
                Text(dawn.restLeft ?? true ? Garden.dawnRestLeft : Garden.dawnRestUsed).font(.callout).opacity(0.8)
            } else {
                Text("🌅 새벽 물주기가 끊겼어요").font(.body.weight(.bold))
                Text("가장 길게 이어간 기록은 \(best)일이에요. 오늘 새벽 4~8시에 물을 주면 다시 1일째로 시작돼요.").font(.callout)
                Text("오늘 아직 새벽이 지나지 않았다면 어제까지의 연속은 살아 있어요.").font(.callout).opacity(0.8)
            }
        }
        .multilineTextAlignment(.center)
        .foregroundStyle(Bq.dynamic(light: 0xA06B2A, dark: 0xFCD34D))
        .padding(.horizontal, 16).padding(.vertical, 12)
        .frame(maxWidth: .infinity)
        .background(Bq.dynamic(light: 0xFDF3E3, dark: 0x292524), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}

/// 물 줄 말씀 한 줄 — 웹 DueVerseList
struct GardenDueRow: View {
    let item: PlantedItem
    let open: () -> Void
    let water: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .center) {
                Button(action: open) {
                    HStack(spacing: 6) {
                        GardenStageIcon(stage: item.stage, size: 16)
                        (Text(item.reference).foregroundColor(Bq.title) + Text("  \(Garden.label(item.stage))").font(.callout).foregroundColor(Bq.muted))
                            .font(GardenStyle.h2)
                    }
                }
                .buttonStyle(.plain)
                Spacer()
                Button(action: water) {
                    Text("물주기").font(.callout.weight(.semibold)).foregroundColor(.white)
                        .padding(.horizontal, 14).frame(minHeight: 44)
                        .background(LinearGradient(gradient: Gradient(colors: [Bq.rgb(0x6F8B67), GardenStyle.sage600]), startPoint: .leading, endPoint: .trailing),
                                    in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("garden.water.\(item.verseId)")
            }
            Button(action: open) {
                Text(item.text).font(Bq.display(16, relativeTo: .body)).foregroundStyle(Bq.body).lineLimit(2).multilineTextAlignment(.leading)
            }
            .buttonStyle(.plain)
        }
        .padding(14)
        .background(Bq.softPanel, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Bq.line.opacity(0.5), lineWidth: 1))
    }
}

struct GardenPlantCell: View {
    let item: PlantedItem
    let now: Double
    let open: () -> Void

    var body: some View {
        let status = item.stage == Garden.maxStage ? "맺은 열매"
            : Garden.isDue(item.nextReviewAt, now: now) ? "💧 물 줄 때" : "\(GardenDate.kst(item.nextReviewAt)) 물주기"
        Button(action: open) {
            VStack(spacing: 4) {
                GardenStageIcon(stage: item.stage, size: 24)
                Text((item.short ?? "").isEmpty ? item.reference : item.short ?? "").font(GardenStyle.h2).foregroundStyle(Bq.accentStrong).multilineTextAlignment(.center)
                Text(status).font(.footnote).foregroundStyle(Bq.muted).multilineTextAlignment(.center)
            }
            .padding(.horizontal, 8).padding(.vertical, 12)
            .frame(maxWidth: .infinity, minHeight: 110, alignment: .top)
            .background(Bq.softPanel, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}

/// 구절 시트 — 웹 GardenVerseAction·GardenReviewControls. 물주기는 퀴즈(/?retry=)로.
struct GardenVerseSheet: View {
    let item: PlantedItem
    let now: Double
    let go: (String) -> Void
    let close: () -> Void

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    // 구절 카드(말씀 순환 2-1) — 정원 상태 자리에 물주기 단추를 둔다. 외우기도 물주기와 같은 퀴즈(/?retry=)
                    VerseCardBody(target: VerseCardTarget(verseId: item.verseId, reference: item.reference, text: item.text,
                                                          stage: item.stage, nextReviewAt: item.nextReviewAt),
                                  memorize: { go("/?retry=\($0)") }) {
                        GardenReviewControls(verseId: item.verseId, stage: item.stage, nextReviewAt: item.nextReviewAt, now: now, go: go)
                    }
                    CopyrightFooter()
                }
                .padding(16)
            }
            .background(Bq.page.ignoresSafeArea())
            .navigationTitle(item.reference)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("닫기", action: close) } }
        }
    }
}

/// 단계·물 줄 시각 안내와 복습 단추. 기한 전이면 남은 시간을 보이는 꺼진 단추(서버 시각 기준).
struct GardenReviewControls: View {
    let verseId: Int
    let stage: Int
    let nextReviewAt: String
    let now: Double
    let go: (String) -> Void

    var body: some View {
        let fruit = stage >= Garden.maxStage
        let due = Garden.isDue(nextReviewAt, now: now)
        VStack(alignment: .leading, spacing: 8) {
            Text(fruit ? "열매까지 성장했어요" : "\(Garden.label(stage)) → 다음 단계: \(Garden.label(stage + 1))").font(.callout.weight(.semibold)).foregroundStyle(Bq.title)
            Text(fruit ? "믿음의 나무에 맺힌 열매는 그대로 남아요. 다음 복습: \(GardenDate.kst(nextReviewAt)). 복습해도 열매 단계는 유지돼요."
                 : "물 줄 시각: \(GardenDate.kst(nextReviewAt)) (한국 시간). 정답을 맞히면 한 단계 자라고, 틀리면 그대로 남아 다시 도전할 수 있어요.")
                .font(.callout).foregroundStyle(Bq.body)
            Text(due ? "물주기는 일일 복습 한도에 포함돼요." : "시간이 되면 버튼이 자동으로 열려요. 기다리는 동안 말씀을 읽거나 새 말씀을 심어보세요.")
                .font(.callout).foregroundStyle(Bq.muted)
            Button(due ? (fruit ? "열매 복습하기" : "물주기 · 복습하기") : Garden.waitLabel(nextReviewAt, now: now)) { go("/?retry=\(verseId)") }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(!due)
            Button("새 말씀 심기") { go("/?new=1") }.buttonStyle(SecondaryButtonStyle())
        }
    }
}

/// 오늘 복습할 말씀 — 웹 components/ReviewQueue.tsx
struct GardenReviewPanel: View {
    let queue: ReviewQueue
    @Environment(\.gardenGo) private var go
    @State private var page = 0

    var body: some View {
        let pages = max(1, (queue.items.count + 4) / 5)
        let pg = min(max(page, 0), pages - 1)
        VStack(alignment: .leading, spacing: 12) {
            Text("오늘 복습할 말씀").font(GardenStyle.h2).foregroundStyle(Bq.title).accessibilityAddTraits(.isHeader)
            if queue.items.isEmpty {
                Text("지금 복습할 말씀은 없어요. 다음 물 줄 시간을 기다리거나 새 말씀을 읽어 보세요.").font(.body).foregroundStyle(Bq.muted)
            }
            ForEach(Array(queue.items.dropFirst(pg * 5).prefix(5))) { item in
                Button { go((item.href ?? "").isEmpty ? "/?retry=\(item.verseId)" : item.href ?? "") } label: {
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.reference).font(.body.weight(.bold)).foregroundStyle(Bq.title)
                            Text(Garden.reasons(item)).font(.footnote).foregroundStyle(Bq.muted)
                        }
                        Spacer()
                        Text("다시 풀기").font(.footnote).foregroundStyle(Bq.accentStrong)
                    }
                    .padding(12)
                    .frame(minHeight: 44)
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Bq.line, lineWidth: 1))
                }
                .buttonStyle(.plain)
            }
            GardenPager(page: pg, pages: pages, label: "오늘 복습할 말씀") { page = $0 }
            if let m = Garden.metric(queue.metric) { Text(m).font(.footnote).foregroundStyle(Bq.muted) }
        }
        .bqCard()
    }
}

// MARK: - 믿음의 나무

/// 웹 components/FaithTree: 양피지 카드, 앰버 열매 수 배지, 4:3 나무 그림 위 열매 9자리
struct GardenFaithTree: View {
    let fruits: [PlantedItem]
    @Binding var page: Int
    @Environment(\.gardenGo) private var go
    @Environment(\.gardenOpenVerse) private var openVerse

    /** 웹 FRUIT_POSITIONS — tree-green.png 4:3 화면의 잎 덩어리 자리(%) */
    static let positions: [(CGFloat, CGFloat)] = [(50, 13), (36, 18), (65, 25), (27, 34), (49, 41), (77, 35), (22, 53), (64, 46), (77, 56)]
    static let perPage = 9
    /** 정원 안 자리 이름 — /garden#faith-tree(웹 id="faith-tree") */
    static let anchorId = "faith-tree"

    var body: some View {
        let pages = max(1, (fruits.count + Self.perPage - 1) / Self.perPage)
        let pg = min(max(page, 0), pages - 1)
        let shown = Array(fruits.dropFirst(pg * Self.perPage).prefix(Self.perPage))
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("믿음의 나무").font(Bq.display(20, relativeTo: .title3)).foregroundStyle(Bq.title).accessibilityAddTraits(.isHeader)
                    Spacer()
                    Text("열매 \(fruits.count.grouped)개").font(.body.weight(.bold)).foregroundColor(Bq.rgb(0x78350F))
                        .padding(.horizontal, 12).padding(.vertical, 4)
                        .background(Bq.rgb(0xFEF3C7), in: Capsule())
                }
                Text("말씀 하나가 열매까지 자라면, 나무에도 열매 하나가 맺혀요.").font(.body).foregroundStyle(Bq.muted)
            }
            .padding([.horizontal, .top], 20)
            tree(shown).padding(.top, 12)
            VStack(alignment: .leading, spacing: 6) {
                Text(fruits.isEmpty ? "씨앗 → 새싹 → 자람 → 꽃 → 열매. 물 줄 시간이 된 말씀을 다시 맞히며 첫 열매를 키워 보세요."
                     : "나무의 열매를 누르면 그 말씀과 다음 복습 시각을 볼 수 있어요. 이미 맺은 열매도 모두 담았어요.")
                    .font(.body).foregroundStyle(Bq.muted)
                Text("같은 말씀을 다시 복습해도 열매 수는 늘지 않아요. 틀려도 맺은 열매는 남아요. 구독 여부와 관계없이 쌓여요.").font(.body).foregroundStyle(Bq.muted)
                GardenPager(page: pg, pages: pages, label: "믿음의 나무 열매", total: fruits.count) { page = $0 }
                GardenSolidButton(title: fruits.isEmpty ? "물 줄 말씀 돌보기" : "맺은 말씀 모두 보기") { go(fruits.isEmpty ? "/list?kind=due" : "/list?kind=fruit") }
                    .padding(.top, 8)
            }
            .padding(20)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Bq.dynamic(light: 0xFAF7EE, dark: 0x1C1917), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).stroke(Bq.title.opacity(0.1), lineWidth: 1))
    }

    private func tree(_ shown: [PlantedItem]) -> some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            ZStack(alignment: .topLeading) {
                RadialGradient(gradient: Gradient(colors: [Bq.rgb(0xFFFAF0), Bq.rgb(0xF3EEDC), Bq.rgb(0xDBE6C9)]), center: .center, startRadius: 0, endRadius: max(w, h) * 0.7)
                GardenRemoteImage(path: "/faith/tree-green.png", fill: false)
                    .blendMode(.multiply)
                    .padding(EdgeInsets(top: h * 0.02, leading: w * 0.07, bottom: h * 0.04, trailing: w * 0.07))
                    .frame(width: w, height: h)
                ForEach(Array(shown.enumerated()), id: \.element.id) { i, f in
                    let pos = Self.positions[i]
                    Button { openVerse(f) } label: { GardenFruitMark().frame(width: 36, height: 36).frame(width: 44, height: 44) }
                        .buttonStyle(.plain)
                        .accessibilityLabel("\(f.reference) 열매")
                        .position(x: w * pos.0 / 100, y: h * pos.1 / 100)
                }
                if shown.isEmpty {
                    Text("첫 열매를 기다리고 있어요").font(.body.weight(.medium)).foregroundColor(Bq.rgb(0x2C3627))
                        .padding(.horizontal, 12).padding(.vertical, 8)
                        .frame(width: max(w - 40, 0))
                        .background(Color.white.opacity(0.85), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .position(x: w / 2, y: h - 32)
                }
            }
        }
        .aspectRatio(4 / 3, contentMode: .fit)
        .clipped()
    }
}

/// 웹 열매 SVG(48 상자)
struct GardenFruitMark: View {
    var body: some View {
        Canvas { ctx, size in
            let k = size.width / 48
            func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x * k, y: y * k) }
            var stem = Path()
            stem.move(to: p(24, 14)); stem.addCurve(to: p(29, 3), control1: p(23, 9), control2: p(25, 5))
            ctx.stroke(stem, with: .color(Bq.rgb(0x78502F)), style: StrokeStyle(lineWidth: 3 * k, lineCap: .round))
            var leaf = Path()
            leaf.move(to: p(26, 10)); leaf.addCurve(to: p(41, 4), control1: p(30, 2), control2: p(38, 3))
            leaf.addCurve(to: p(26, 10), control1: p(39, 11), control2: p(33, 14))
            ctx.fill(leaf, with: .color(Bq.rgb(0x496C34)))
            var fruit = Path()
            fruit.move(to: p(24, 15)); fruit.addCurve(to: p(8, 35), control1: p(11, 6), control2: p(1, 20))
            fruit.addCurve(to: p(24, 42), control1: p(12, 44), control2: p(19, 46))
            fruit.addCurve(to: p(40, 35), control1: p(29, 46), control2: p(36, 44))
            fruit.addCurve(to: p(24, 15), control1: p(47, 20), control2: p(37, 6))
            ctx.fill(fruit, with: .color(Bq.rgb(0xD9693C)))
            var shade = Path()
            shade.move(to: p(24, 15)); shade.addCurve(to: p(24, 42), control1: p(29, 21), control2: p(29, 33))
            shade.addCurve(to: p(40, 35), control1: p(29, 46), control2: p(36, 44))
            shade.addCurve(to: p(24, 15), control1: p(47, 20), control2: p(37, 6))
            ctx.fill(shade, with: .color(Bq.rgb(0xB94D31)))
            var shine = Path()
            shine.move(to: p(14, 20)); shine.addCurve(to: p(12, 30), control1: p(11, 23), control2: p(11, 27))
            ctx.stroke(shine, with: .color(Bq.rgb(0xFFE3A2)), style: StrokeStyle(lineWidth: 3 * k, lineCap: .round))
        }
    }
}
