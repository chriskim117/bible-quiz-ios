import SwiftUI

// 내 기록(/stats) — 안드로이드 StatsScreens.kt 와 같은 모양·문장. 응답 GET /api/stats?page=, 다시 세운 돌 GET /api/stones?page=.
// 손님도 이 기기 기록으로 받는다.

struct StatsSummary: Decodable, Equatable { var total = 0; var correct = 0; var avgScore = 0 }
struct BookStat: Decodable, Equatable, Identifiable { let bookId: Int; let name: String; let total: Int; let correct: Int; let avgScore: Int; var id: Int { bookId } }
struct WrongNote: Decodable, Equatable, Identifiable {
    let verseId: Int
    let reference: String
    let text: String
    var stems: [String]? = nil
    var userAnswers: [String]? = nil
    var score: Int? = nil
    var id: Int { verseId }
}
struct WrongPage: Decodable, Equatable { var total = 0; var page = 0; var pageSize = 10; var rows: [WrongNote] = [] }
struct StatsReply: Decodable, Equatable {
    var balance: Int? = nil
    var attendedToday: Bool? = nil
    var attendanceDates: [String]? = nil
    var summary: StatsSummary? = nil
    var books: [BookStat]? = nil
    var wrong: WrongPage? = nil
}

struct Stone: Decodable, Equatable, Identifiable {
    let verseId: Int
    let reference: String
    let text: String
    let wrongAt: String
    let raisedAt: String
    var id: Int { verseId }
}
struct StonesReply: Decodable, Equatable {
    var pro: Bool? = nil
    var stones: [Stone]? = nil
    var total: Int? = nil
    var page: Int? = nil
    var pageSize: Int? = nil
}

enum StatsCopy {
    static let backToQuiz = "← 퀴즈로"
}

enum StatsMath {
    /** 이 달 출석 수 — 웹 AttendanceCalendar 와 같이 "YYYY-MM" 접두로 센다 */
    static func monthCount(_ dates: [String], year: Int, month: Int) -> Int {
        let prefix = String(format: "%04d-%02d", year, month)
        return dates.filter { $0.hasPrefix(prefix) }.count
    }
    static func accuracy(_ s: StatsSummary) -> Int { s.total > 0 ? Int((Double(s.correct) * 100 / Double(s.total)).rounded()) : 0 }
    /** components/StoneField jitter — 같은 순번은 언제나 같은 자리 */
    static func jitter(_ index: Int, _ salt: Int) -> Double {
        let x = sin(Double(index + 1) * 12.9898 + Double(salt) * 78.233) * 43758.5453
        return ((x - floor(x)) * 1e6).rounded() / 1e6
    }
    static func stoneSize(_ s: Stone) -> String {
        let days = ((GardenDate.millis(s.raisedAt) ?? 0) - (GardenDate.millis(s.wrongAt) ?? 0)) / 86_400_000
        return days >= 7 ? "tall" : days >= 1 ? "mid" : "small"
    }
}

@MainActor
final class StatsModel: ObservableObject {
    @Published var data: StatsReply?
    @Published var error: String?
    @Published var page = 0
    private var epoch = 0

    func load(page: Int = 0) async {
        epoch += 1
        let stamp = epoch
        error = nil
        let r = await ApiClient.shared.get("/api/stats?page=\(max(page, 0))")
        guard stamp == epoch else { return }
        switch r {
        case .ok(_, let d):
            if let v = ApiClient.decode(StatsReply.self, d) { data = v; self.page = max(page, 0) } else { error = "기록을 불러오지 못했어요. 연결을 확인하고 다시 시도해 주세요." }
        case .http, .network: error = "기록을 불러오지 못했어요. 연결을 확인하고 다시 시도해 주세요."
        }
    }
}

struct StatsView: View {
    @StateObject private var model = StatsModel()
    @State private var retry: WrongNote?
    @State private var month: Int = StatsView.currentMonth()
    @State private var bookPage = 0
    @Environment(\.gardenGo) private var go
    @Environment(\.gardenRefresh) private var refresh
    /** 정원 화면 안에서 열 때 — 바깥 NavigationStack 을 쓰고, 다시 풀기는 정원의 퀴즈 시트로 */
    var embedded = false

    static func currentMonth() -> Int {
        let c = GardenDate.kstCalendar.dateComponents([.year, .month], from: Date())
        return (c.year ?? 2026) * 100 + (c.month ?? 1)
    }

    var body: some View {
        if embedded { page } else { NavigationStack { page } }
    }

    private var page: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                // 안드로이드 StatsScreen 머리 — 왼쪽 제목, 오른쪽 「← 퀴즈로」 상자(BqBackBox)
                HStack(alignment: .center) {
                    Text("📊 내 기록").font(Bq.display(24, relativeTo: .title)).foregroundStyle(Bq.title).accessibilityAddTraits(.isHeader)
                    Spacer(minLength: 8)
                    Button(StatsCopy.backToQuiz) { go("/") }
                        .font(.body).foregroundStyle(Bq.accentStrong)
                        .padding(.horizontal, 12).frame(minHeight: 44)
                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Bq.line, lineWidth: 1))
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("stats.backToQuiz")
                }
                OnboardingHint("stats")
                Text("틀려도 심은 말씀은 사라지지 않아요. 성장 단계가 뒤로 가지도 않고요. 다음 복습이 하루 당겨질 뿐이에요.")
                    .font(.body).foregroundStyle(Bq.accentStrong)
                    .padding(.horizontal, 14).padding(.vertical, 10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Bq.softPanel, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                GardenExportRecordLink()
                if let d = model.data {
                    StatsCalendar(dates: d.attendanceDates ?? [], ym: $month)
                    content(d)
                } else if let e = model.error {
                    GardenRetry(message: e) { Task { await model.load(page: model.page) } }
                } else {
                    ProgressView("기록을 불러오고 있어요").frame(maxWidth: .infinity, minHeight: 200)
                }
            }
            .padding(16)
        }
        .background(Bq.page.ignoresSafeArea())
        .navigationTitle("내 기록")
        .navigationBarTitleDisplayMode(.inline)
        .task { await model.load(page: model.page) }
        .refreshable { await model.load(page: model.page) }
        .onChange(of: refresh) { _ in Task { await model.load(page: model.page) } }
        .sheet(item: $retry, onDismiss: { Task { await model.load(page: model.page) } }) { note in
            NavigationStack {
                QuizView(entry: .retry(verseId: note.verseId))
                    .toolbar { ToolbarItem(placement: .cancellationAction) { Button("닫기") { retry = nil } } }
            }
        }
    }

    @ViewBuilder private func content(_ d: StatsReply) -> some View {
        let s = d.summary ?? StatsSummary()
        if StatsView.showsEmptyOnly(s) {
            // 안드로이드 StatsScreens 와 같이 빈 카드 하나만 — 칸·책별 성적·오답 노트·돌 들판은 그리지 않는다(2026-12-19)
            VStack(spacing: 8) {
                Text("🌱").font(.system(size: 36))
                Text("아직 푼 문제가 없어요.").font(.body).foregroundStyle(Bq.muted)
                Button("첫 문제 풀러 가기") { go("/") }.buttonStyle(PrimaryButtonStyle()).padding(.top, 8)
                    .accessibilityIdentifier("stats.empty.start")
            }
            .padding(32)
            .frame(maxWidth: .infinity)
            .bqCard()
        } else {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("\((d.balance ?? 0).grouped) 달란트").font(.title2.weight(.bold)).foregroundStyle(Bq.title)
                    Spacer()
                    Text(d.attendedToday == true ? "오늘 출석 완료" : "오늘 출석 전").font(.callout).foregroundStyle(Bq.muted)
                }
                Text("출석 +50 · 퀴즈 1개당 +10").font(.callout).foregroundStyle(Bq.muted)
                Text(TalentCopy.notice).font(.callout).foregroundStyle(Bq.muted)
            }
            .bqCard()
            HStack(spacing: 8) {
                tile("푼 문제", "\(s.total)개")
                tile("정답률", "\(StatsMath.accuracy(s))%")
                tile("평균 점수", "\(s.avgScore)점")
            }
            books(d.books ?? [])
            wrong(d.wrong ?? WrongPage())
            StatsStoneField()
        }
    }

    /// 푼 문제가 0개면 빈 카드만 그린다(안드로이드 StatsScreens `summary.total == 0` → return)
    static func showsEmptyOnly(_ s: StatsSummary) -> Bool { s.total == 0 }

    private func tile(_ label: String, _ value: String) -> some View {
        VStack(spacing: 4) {
            Text(value).font(.title3.weight(.bold)).foregroundStyle(Bq.accentStrong)
            Text(label).font(.callout).foregroundStyle(Bq.muted)
        }
        .frame(maxWidth: .infinity, minHeight: 64)
        .background(Bq.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    @ViewBuilder private func books(_ list: [BookStat]) -> some View {
        if !list.isEmpty {
            let pages = (list.count + 11) / 12
            let pg = min(max(bookPage, 0), pages - 1)
            VStack(alignment: .leading, spacing: 8) {
                Text("책별 성적").font(.body.weight(.bold)).foregroundStyle(Bq.title).accessibilityAddTraits(.isHeader)
                ForEach(Array(list.dropFirst(pg * 12).prefix(12))) { b in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(b.name).foregroundStyle(Bq.body)
                            Spacer()
                            Text("\(b.correct)/\(b.total) 정답 · 평균 \(b.avgScore)점").font(.callout).foregroundStyle(Bq.muted)
                        }
                        ProgressView(value: Double(min(max(b.avgScore, 0), 100)), total: 100).tint(Bq.accent)
                    }
                }
                GardenPager(page: pg, pages: pages, label: "책별 성적") { bookPage = $0 }
            }
            .bqCard()
        }
    }

    private func wrong(_ w: WrongPage) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("오답 노트").font(.body.weight(.bold)).foregroundStyle(Bq.title).accessibilityAddTraits(.isHeader)
                Spacer()
                Text("\(w.total)개").font(.callout).foregroundStyle(Bq.muted)
            }
            Text("틀린 구절이에요. 다시 풀어서 정답을 맞추면 목록에서 사라집니다.").font(.callout).foregroundStyle(Bq.muted)
            if w.rows.isEmpty { Text("다시 풀 오답이 없어요 🎉").font(.body).foregroundStyle(Bq.body) }
            ForEach(w.rows) { n in
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("\(n.reference) · \(n.score ?? 0)점").font(.body.weight(.bold)).foregroundStyle(Bq.title)
                        Spacer()
                        Button("다시 풀기") { if embedded { go("/?retry=\(n.verseId)") } else { retry = n } }
                            .font(.callout.weight(.semibold))
                            .foregroundColor(Bq.onAccent)
                            .padding(.horizontal, 12).frame(minHeight: 40)
                            .background(Bq.accent, in: Capsule())
                            .accessibilityIdentifier("stats.retry.\(n.verseId)")
                    }
                    Text(n.text).font(Bq.display(16, relativeTo: .body)).foregroundStyle(Bq.body)
                    // 웹 /stats 와 같게 — 암송처럼 빈칸 정답이 없으면 줄을 감추고, 내 답이 없으면 그 부분만 뺀다
                    if let stems = n.stems, !stems.isEmpty {
                        let mine = n.userAnswers ?? []
                        Text("정답: " + stems.joined(separator: ", ") + (mine.isEmpty ? "" : " · 내 답: " + mine.joined(separator: ", ")))
                            .font(.callout).foregroundStyle(Bq.muted)
                    }
                }
                .padding(.vertical, 6)
            }
            let pages = max(1, (w.total + max(w.pageSize, 1) - 1) / max(w.pageSize, 1))
            if pages > 1 {
                HStack {
                    Button("← 이전") { Task { await model.load(page: w.page - 1) } }.disabled(w.page <= 0)
                    Spacer()
                    Text("\(w.page + 1) / \(pages)").font(.footnote).foregroundStyle(Bq.muted)
                    Spacer()
                    Button("다음 →") { Task { await model.load(page: w.page + 1) } }.disabled(w.page + 1 >= pages)
                }
                .foregroundStyle(Bq.accentStrong)
                .frame(minHeight: 44)
            }
        }
        .bqCard()
    }
}

/// 출석표 — 웹 AttendanceCalendar(일요일 시작, 출석한 날은 체크 원, 오늘은 고리)
struct StatsCalendar: View {
    let dates: [String]
    @Binding var ym: Int

    var body: some View {
        let year = ym / 100, month = ym % 100
        let cal = GardenDate.kstCalendar
        let first = cal.date(from: DateComponents(year: year, month: month, day: 1)) ?? Date()
        let lead = (cal.component(.weekday, from: first) + 6) % 7
        let days = cal.range(of: .day, in: .month, for: first)?.count ?? 30
        let todayKey = GardenDate.todayKey()
        let current = todayKey.hasPrefix(String(format: "%04d-%02d", year, month))
        let attended = Set(dates)
        let weeks = (lead + days + 6) / 7
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                (Text("🗓️ 출석표").foregroundColor(Bq.title) + Text("  이번 달 \(StatsMath.monthCount(dates, year: year, month: month))일 출석").font(.callout).foregroundColor(Bq.accentStrong))
                    .font(.body.weight(.bold))
                Spacer(minLength: 0)
                arrow("‹", "이전 달", enabled: true) { ym = shift(-1) }
                Text("\(year)년 \(month)월").font(.callout.weight(.semibold)).foregroundStyle(Bq.body).frame(minWidth: 80)
                arrow("›", "다음 달", enabled: !current) { ym = shift(1) }
            }
            HStack(spacing: 0) {
                ForEach(Array("일월화수목금토".enumerated()), id: \.offset) { i, c in
                    Text(String(c)).font(.callout.weight(.semibold))
                        .foregroundColor(i == 0 ? Bq.bad : i == 6 ? Bq.accentStrong : Bq.muted)
                        .frame(maxWidth: .infinity)
                }
            }
            ForEach(0..<weeks, id: \.self) { w in
                HStack(spacing: 0) {
                    ForEach(0..<7, id: \.self) { dow in
                        dayCell(day: w * 7 + dow - lead + 1, days: days, year: year, month: month, attended: attended, todayKey: todayKey)
                            .frame(maxWidth: .infinity)
                    }
                }
            }
        }
        .bqCard()
    }

    private func shift(_ delta: Int) -> Int {
        var y = ym / 100, m = ym % 100 + delta
        if m < 1 { m = 12; y -= 1 }
        if m > 12 { m = 1; y += 1 }
        return y * 100 + m
    }

    @ViewBuilder private func dayCell(day: Int, days: Int, year: Int, month: Int, attended: Set<String>, todayKey: String) -> some View {
        if day >= 1 && day <= days {
            let key = String(format: "%04d-%02d-%02d", year, month, day)
            let on = attended.contains(key)
            let isToday = key == todayKey
            VStack(spacing: 2) {
                ZStack {
                    if on {
                        Circle().fill(Bq.accent)
                        Image(systemName: "checkmark").font(.system(size: 13, weight: .heavy)).foregroundColor(.white)
                    } else {
                        if isToday { Circle().stroke(Bq.line, lineWidth: 2) }
                        Text("\(day)").font(.footnote.weight(isToday ? .bold : .regular)).foregroundStyle(isToday ? Bq.accentStrong : Bq.muted)
                    }
                }
                .frame(width: 32, height: 32)
                if on { Text("\(day)").font(.caption).foregroundStyle(Bq.accentStrong) }
            }
            .padding(.vertical, 2)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(on ? "\(day)일 출석" : "\(day)일")
        } else {
            Color.clear.frame(height: 32)
        }
    }

    private func arrow(_ glyph: String, _ label: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(glyph).font(.system(size: 24, weight: .bold))
                .frame(width: 44, height: 44)
                .overlay(Circle().stroke(enabled ? Bq.line : Color.clear, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .foregroundColor(enabled ? Bq.accentStrong : Bq.muted)
        .disabled(!enabled)
        .accessibilityLabel(label)
    }
}

// MARK: - 다시 세운 돌

@MainActor
final class StatsStonesModel: ObservableObject {
    @Published var reply: StonesReply?
    @Published var failed = false
    private var epoch = 0

    func load(_ page: Int) async {
        epoch += 1
        let stamp = epoch
        reply = nil
        failed = false
        let r = await ApiClient.shared.get("/api/stones?page=\(max(page, 0))")
        guard stamp == epoch else { return }
        if case .ok(_, let d) = r, var v = ApiClient.decode(StonesReply.self, d) {
            if v.pro != true { v.stones = []; v.total = 0 }
            reply = v
        } else {
            failed = true
        }
    }
}

/// 다시 세운 돌 — 웹 StoneField 와 같은 배치(4줄 깊이·황금비 가로·jitter), 크기는 되돌리기까지 걸린 날.
struct StatsStoneField: View {
    @StateObject private var stones = StatsStonesModel()
    @StateObject private var decor = DecorModel(place: "stones")
    @State private var picked: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let r = stones.reply {
                if r.pro != true {
                    Text("다시 세운 돌").font(.body.weight(.bold)).foregroundStyle(Bq.title).accessibilityAddTraits(.isHeader)
                    Text("틀렸던 구절을 다시 맞히면 들판에 돌이 하나 서요. 오답 노트가 남은 것을 센다면, 이 들판은 이미 넘어선 것을 셉니다.").font(.callout).foregroundStyle(Bq.muted)
                    Text("사무엘이 돌을 취하여 … 세워 … 에벤에셀이라 하니라 (삼상 7:12)").font(Bq.display(15, relativeTo: .callout)).foregroundStyle(Bq.body)
                    // 잠겼다는 말이 없어 무료 회원이 기능이 고장 난 줄 알았다(2026-12-06 검수) — 웹 StoneField 와 같게
                    Text("다시 세운 돌은 구독 회원의 기능이에요. 재료(오답과 그 뒤의 정답)는 지금도 쌓이고 있어요.").font(.callout).foregroundStyle(Bq.muted)
                    SubscribeCta(from: "stones")
                } else {
                    field(r)
                }
            } else {
                Text(stones.failed ? "돌을 불러오지 못했어요. 다시 시도해 주세요." : "돌을 불러오고 있어요.").font(.body).foregroundStyle(Bq.body)
                if stones.failed { Button("다시 불러오기") { Task { await stones.load(0) } }.buttonStyle(SecondaryButtonStyle()) }
            }
        }
        .bqCard()
        .task { await stones.load(0) }
        .task { await decor.load() }
    }

    @ViewBuilder private func field(_ r: StonesReply) -> some View {
        let list = r.stones ?? []
        let page = r.page ?? 0
        let size = max(r.pageSize ?? 10, 1)
        let total = r.total ?? 0
        Text("다시 세운 돌 \(total)개").font(.body.weight(.bold)).foregroundStyle(Bq.title).accessibilityAddTraits(.isHeader)
        Text("틀렸던 구절을 다시 맞힌 날, 돌이 하나 섭니다. 오래 붙들었던 구절일수록 큰 돌이에요.").font(.callout).foregroundStyle(Bq.muted)
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            ZStack(alignment: .topLeading) {
                GardenRemoteImage(path: "/kick/stone-field.webp").frame(width: w, height: h).clipped()
                DecorLayer(decor: decor.decor, width: w, height: h)
                ForEach(Array(list.enumerated()), id: \.element.id) { local, stone in
                    stoneView(stone, index: page * size + local, w: w, h: h)
                }
            }
        }
        .aspectRatio(16 / 9, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        if list.isEmpty { Text("아직 세운 돌이 없어요. 오답 노트의 구절을 다시 맞히면 여기에 하나 섭니다.").font(.callout).foregroundStyle(Bq.muted) }
        GardenPager(page: page, pages: (total + size - 1) / size, label: "돌 보기", total: total, style: .every) { n in Task { await stones.load(n) } }
        if let sel = list.first(where: { $0.verseId == picked }) {
            Text(sel.reference).font(.body.weight(.bold)).foregroundStyle(Bq.title)
            Text(sel.text).font(Bq.display(16, relativeTo: .body)).foregroundStyle(Bq.body)
            Text("\(GardenDate.dot(sel.wrongAt))에 틀리고 \(GardenDate.dot(sel.raisedAt))에 다시 맞혔어요").font(.callout).foregroundStyle(Bq.muted)
        } else {
            Text("돌을 누르면 그 구절을 볼 수 있어요").font(.callout).foregroundStyle(Bq.muted)
        }
        DecorPanel(model: decor)
    }

    private func stoneView(_ stone: Stone, index i: Int, w: CGFloat, h: CGFloat) -> some View {
        let kind = StatsMath.stoneSize(stone)
        let hPct: Double = kind == "tall" ? 22 : kind == "mid" ? 17 : 12
        let depth = (Double(i % 4) + StatsMath.jitter(i, 3) * 0.7) / 4
        let top = 62 + depth * (93 - 62)
        let sh = h * CGFloat(hPct * (0.65 + depth * 0.5) / 100)
        let left = w * CGFloat((11 + (Double(i) * 0.618033 + StatsMath.jitter(i, 1) * 0.09).truncatingRemainder(dividingBy: 1) * 78) / 100)
        let on = picked == stone.verseId
        return Button { picked = on ? nil : stone.verseId } label: {
            GardenRemoteImage(path: "/kick/stone-\(kind).webp", fill: false, placeholder: false)
                .frame(width: sh * 1.4, height: sh)
                .scaleEffect(x: StatsMath.jitter(i, 2) < 0.45 ? -1 : 1, y: 1)
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.white.opacity(on ? 1 : 0), lineWidth: 2))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(stone.reference) 다시 세운 날 보기")
        .accessibilityAddTraits(on ? .isSelected : [])
        .position(x: left, y: h * CGFloat(top / 100) - sh / 2)
        .zIndex(top * 10)
    }
}
