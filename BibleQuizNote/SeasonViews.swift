import SwiftUI

// 교회력 절기 상세(/seasons/<id>)·대림절 「성탄까지 25절」(/advent) — 안드로이드 Seasons.kt·Advent.kt.
// 원천은 서버 DB(church_seasons) → GET /api/seasons/<id>, GET /api/advent. 홈 두 줄은 1판(HomeView)에 있다.

struct ChurchSeason: Decodable, Equatable {
    let id: String
    let name: String
    var color: String? = nil
    var status: String? = nil
    var startsOn: String? = nil
    var endsOn: String? = nil
    var daysUntil: Int? = nil
    var dayOfSeason: Int? = nil
    var openCount: Int? = nil
    var total: Int? = nil
    var href: String? = nil
    var line: String? = nil
    var emoji: String? = nil
    var summary: String? = nil
    var about: String? = nil
    var practice: [String]? = nil
    var fact: String? = nil
    var colorMeaning: String? = nil
}
struct SeasonVerse: Decodable, Equatable { let id: Int; let reference: String; let text: String; var planted: Bool? = nil }
struct ChurchSeasonItem: Decodable, Equatable, Identifiable { let day: Int; let ref: String; var opensOn: String? = nil; var verse: SeasonVerse? = nil; var id: Int { day } }
struct ChurchSeasonReply: Decodable, Equatable { let season: ChurchSeason; var next: ChurchSeason? = nil; var planted: Int? = nil; var items: [ChurchSeasonItem]? = nil }

struct AdventItem: Decodable, Equatable, Identifiable { let day: Int; let ref: String; var verse: SeasonVerse? = nil; var id: Int { day } }
struct AdventReply: Decodable, Equatable {
    let phase: String
    var openCount: Int? = nil
    var total: Int? = nil
    var daysLeft: Int? = nil
    var planted: Int? = nil
    var items: [AdventItem]? = nil
}

enum SeasonText {
    /** 교회력 색 — 웹 lib/season-colors.ts SEASON_DOT(흰 절기는 흰 바탕에서 보이게 금빛) */
    static func dot(_ color: String?) -> Color {
        switch color {
        case "white": return Bq.rgb(0xC9A54A)
        case "green": return Bq.rgb(0x3F8A56)
        case "red": return Bq.rgb(0xC0473B)
        default: return Bq.rgb(0x7A5AA6)
        }
    }
    /** 「2027-02-10」 → 「2월 10일」 */
    /// 열린 날은 모두, 아직 안 열린 날은 바로 다음 하루만(웹 lib/season-days.ts isShownDay, 12-09)
    static func shownDay(it day: Int, hasVerse: Bool, openCount: Int) -> Bool { hasVerse || day <= openCount + 1 }

    static func md(_ date: String?) -> String {
        guard let date else { return "" }
        let p = date.split(separator: "-").compactMap { Int($0) }
        return p.count == 3 ? "\(p[1])월 \(p[2])일" : date
    }
    static func range(_ s: ChurchSeason) -> String { s.startsOn == s.endsOn ? md(s.startsOn) : "\(md(s.startsOn)) ~ \(md(s.endsOn))" }
    static func validId(_ id: String) -> Bool { id.range(of: #"^[a-z]+-\d{4}$"#, options: .regularExpression) != nil }
}

/// 대림절 홈 줄 — 웹 lib/advent.ts(adventState·daysToChristmas)와 같은 규칙. 날짜는 한국 달력.
enum SeasonAdvent {
    static let total = 25

    /** 그 해 대림절 첫날 — 성탄 전 네 번째 주일 */
    static func start(year: Int) -> DateComponents {
        let cal = GardenDate.kstCalendar
        let christmas = cal.date(from: DateComponents(year: year, month: 12, day: 25))!
        let weekday = cal.component(.weekday, from: christmas) // 일=1
        let back = weekday == 1 ? 7 : weekday - 1 // 성탄 바로 전 주일까지
        let sunday = cal.date(byAdding: .day, value: -back - 21, to: christmas)!
        return cal.dateComponents([.year, .month, .day], from: sunday)
    }

    /** 홈 줄 문구 — 보이지 않을 때 nil. 대림절 첫 주일부터 12월 31일까지 */
    static func line(today: Date = Date()) -> String? {
        let cal = GardenDate.kstCalendar
        let t = cal.dateComponents([.year, .month, .day], from: today)
        guard let y = t.year, let m = t.month, let d = t.day else { return nil }
        let s = start(year: y)
        let todayKey = m * 100 + d, startKey = (s.month ?? 12) * 100 + (s.day ?? 1)
        if todayKey < startKey { return nil }
        if m == 12 && d > total { return "25절 모두 열렸어요" }
        let open = m == 11 ? 1 : max(d, 1)
        let todayDate = cal.date(from: DateComponents(year: y, month: m, day: d))!
        let christmas = cal.date(from: DateComponents(year: y, month: 12, day: 25))!
        let left = cal.dateComponents([.day], from: todayDate, to: christmas).day ?? 0
        return left == 0 ? "오늘은 성탄절" : "오늘 \(open)번째 말씀 · 성탄까지 \(left)일"
    }
}

@MainActor
final class SeasonDetailModel: ObservableObject {
    let id: String
    @Published var data: ChurchSeasonReply?
    @Published var failed = false

    init(id: String) { self.id = id }

    func load() async {
        failed = false
        guard SeasonText.validId(id) else { data = nil; failed = true; return }
        if case .ok(_, let d) = await ApiClient.shared.get("/api/seasons/\(id)"), let v = ApiClient.decode(ChurchSeasonReply.self, d) {
            data = v
        } else {
            data = nil
            failed = true
        }
    }
}

struct SeasonDetailView: View {
    @StateObject private var model: SeasonDetailModel
    @Environment(\.gardenGo) private var go
    @Environment(\.gardenRefresh) private var refresh

    init(id: String) { _model = StateObject(wrappedValue: SeasonDetailModel(id: id)) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if let d = model.data {
                    content(d)
                } else {
                    Text("절기").font(Bq.display(24, relativeTo: .title)).foregroundStyle(Bq.title)
                    if model.failed {
                        GardenRetry(message: "절기를 불러오지 못했어요.") { Task { await model.load() } }
                    } else {
                        ProgressView().frame(maxWidth: .infinity, minHeight: 120)
                    }
                }
                CopyrightFooter()
            }
            .padding(16)
        }
        .background(Bq.page.ignoresSafeArea())
        .navigationTitle("절기")
        .navigationBarTitleDisplayMode(.inline)
        .task { await model.load() }
        .onChange(of: refresh) { _ in Task { await model.load() } }
    }

    @ViewBuilder private func content(_ d: ChurchSeasonReply) -> some View {
        let s = d.season
        let total = s.total ?? 0
        Text("\(s.emoji ?? "") \(s.name)".trimmingCharacters(in: .whitespaces)).font(Bq.display(24, relativeTo: .title)).foregroundStyle(Bq.title).accessibilityAddTraits(.isHeader)
        Text("\(SeasonText.range(s)) · " + (s.status == "now" ? (s.line ?? "") : (s.daysUntil == 1 ? "내일 시작" : "\(s.daysUntil ?? 0)일 뒤 시작")))
            .font(.footnote).foregroundStyle(Bq.muted)
        VStack(alignment: .leading, spacing: 8) {
            Text("절기 알아보기").font(.headline).foregroundStyle(Bq.title)
            if let a = s.about, !a.isEmpty { Text(a).font(.body).foregroundStyle(Bq.body) }
            HStack(spacing: 8) {
                Circle().fill(SeasonText.dot(s.color)).frame(width: 10, height: 10)
                Text("교회력 색 · \(s.colorMeaning ?? "")").font(.footnote).foregroundStyle(Bq.muted)
            }
            if let practice = s.practice, !practice.isEmpty {
                Text("이렇게 보내요").font(.body.weight(.bold)).foregroundStyle(Bq.title)
                ForEach(practice, id: \.self) { Text("• \($0)").font(.body).foregroundStyle(Bq.body) }
            }
            if let f = s.fact, !f.isEmpty { Text("💡 \(f)").font(.body).foregroundStyle(Bq.title) }
        }
        .bqCard()
        Text("절기 말씀" + (total > 0 ? " \(total)절" : "")).font(.headline).foregroundStyle(Bq.title)
        if total == 0 {
            Text("이 절기의 말씀을 준비하고 있어요.").font(.body).foregroundStyle(Bq.muted)
        } else if s.status == "upcoming" {
            Text("\(SeasonText.md(s.startsOn))부터 하나씩 열려요. 맞힌 말씀은 정원에 심겨요.").font(.body).foregroundStyle(Bq.muted)
        } else {
            HStack(spacing: 12) {
                ProgressView(value: Double(d.planted ?? 0), total: Double(max(total, 1))).tint(Bq.accent)
                Text("\(d.planted ?? 0) / \(total)").font(.callout.weight(.semibold)).foregroundStyle(Bq.body)
            }
            ForEach((d.items ?? []).filter { SeasonText.shownDay(it: $0.day, hasVerse: $0.verse != nil, openCount: s.openCount ?? 0) }) { it in
                SeasonVerseRow(label: SeasonText.md(it.opensOn), verse: it.verse, opened: it.day <= (s.openCount ?? 0)) { go("/?verse=\($0)") }
            }
        }
        if let n = d.next {
            Button { if let h = n.href { go(h) } } label: {
                HStack {
                    (Text("이어지는 절기 · ").foregroundColor(Bq.muted) + Text("\(n.emoji ?? "") ").foregroundColor(Bq.body)
                        + Text(n.name).bold().foregroundColor(Bq.body) + Text(" · \(SeasonText.md(n.startsOn))").foregroundColor(Bq.muted))
                        .font(.body)
                    Spacer()
                    Text("›").foregroundStyle(Bq.muted)
                }
                .frame(minHeight: 44)
                .bqCard()
            }
            .buttonStyle(.plain)
        }
    }
}

/// 절기·대림절 말씀 한 줄 — 열린 말씀은 「심기」/「다시 풀기」, 아니면 안내 한 줄
struct SeasonVerseRow: View {
    let label: String
    let verse: SeasonVerse?
    let opened: Bool
    let play: (Int) -> Void

    var body: some View {
        if let v = verse {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text((v.planted == true ? "🌱 " : "") + "\(label) · \(v.reference)").font(.body.weight(.bold)).foregroundStyle(Bq.title)
                    Spacer()
                    Button(v.planted == true ? "다시 풀기" : "심기") { play(v.id) }
                        .font(.callout.weight(.semibold))
                        .foregroundColor(Bq.accentStrong)
                        .padding(.horizontal, 14).frame(minHeight: 40)
                        .background(Bq.softPanel, in: Capsule())
                }
                Text(v.text).font(Bq.display(17, relativeTo: .body)).foregroundStyle(Bq.body).lineSpacing(5)
            }
            .padding(.vertical, 4)
        } else {
            Text("\(label) · " + (opened ? "말씀을 불러오지 못했어요" : "아직 열리지 않았어요")).font(.footnote).foregroundStyle(Bq.muted)
        }
    }
}

@MainActor
final class SeasonAdventModel: ObservableObject {
    @Published var data: AdventReply?
    @Published var failed = false

    func load() async {
        failed = false
        if case .ok(_, let d) = await ApiClient.shared.get("/api/advent"), let v = ApiClient.decode(AdventReply.self, d) {
            data = v
        } else {
            data = nil
            failed = true
        }
    }
}

struct SeasonAdventView: View {
    @StateObject private var model = SeasonAdventModel()
    @Environment(\.gardenGo) private var go
    @Environment(\.gardenRefresh) private var refresh

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("성탄까지 25절").font(Bq.display(24, relativeTo: .title)).foregroundStyle(Bq.title).accessibilityAddTraits(.isHeader)
                Text("12월 1일부터 하루에 한 절씩 열려요. 열린 말씀을 퀴즈로 맞히면 정원에 심겨요.").font(.body).foregroundStyle(Bq.muted)
                if let d = model.data {
                    content(d)
                } else if model.failed {
                    GardenRetry(message: "말씀을 불러오지 못했어요.") { Task { await model.load() } }
                } else {
                    ProgressView().frame(maxWidth: .infinity, minHeight: 120)
                }
                CopyrightFooter()
            }
            .padding(16)
        }
        .background(Bq.page.ignoresSafeArea())
        .navigationTitle("대림절")
        .navigationBarTitleDisplayMode(.inline)
        .task { await model.load() }
        .onChange(of: refresh) { _ in Task { await model.load() } }
    }

    @ViewBuilder private func content(_ d: AdventReply) -> some View {
        let total = d.total ?? SeasonAdvent.total
        if d.phase == "before" {
            Text("대림절 첫 주일부터 열려요.").font(.body).foregroundStyle(Bq.body)
        } else {
            if d.phase == "open", let left = d.daysLeft {
                Text(left == 0 ? "오늘은 성탄절이에요 🎄" : "성탄까지 \(left)일").font(.title3.weight(.semibold)).foregroundStyle(Bq.title)
            }
            VStack(alignment: .leading, spacing: 6) {
                ProgressView(value: Double(d.planted ?? 0), total: Double(max(total, 1))).tint(Bq.accent)
                Text("\(d.planted ?? 0) / \(total)").font(.callout.weight(.semibold)).foregroundStyle(Bq.body)
                Text("놓친 날의 말씀도 언제든 풀 수 있어요.").font(.footnote).foregroundStyle(Bq.muted)
            }
            .bqCard()
            ForEach((d.items ?? []).filter { SeasonText.shownDay(it: $0.day, hasVerse: $0.verse != nil, openCount: d.openCount ?? 0) }) { it in
                SeasonVerseRow(label: "12월 \(it.day)일", verse: it.verse, opened: it.day <= (d.openCount ?? 0)) { go("/?verse=\($0)") }
            }
        }
    }
}
