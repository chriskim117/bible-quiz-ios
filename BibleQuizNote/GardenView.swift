import SwiftUI

// GET /api/garden/summary — 안드로이드 GardenModels.kt GardenSummary 와 같은 모양. 손님도 이 기기 정원으로 받는다.
struct PlantedItem: Decodable, Equatable, Identifiable {
    let id: String
    let verseId: Int
    let stage: Int
    let nextReviewAt: String
    let reference: String
    var short: String? = nil
    let text: String
}

struct Dawn: Decodable, Equatable { var streak = 0; var best = 0; var everWatered = false; var restLeft = true }

struct GardenSummary: Decodable, Equatable {
    var now: String? = nil
    var loggedIn: Bool? = nil
    var guestRetentionDays: Int? = nil
    var planted: [PlantedItem] = []
    var dueIds: [String] = []
    var nextReviewAt: String? = nil
    var stageCounts: [Int] = [0, 0, 0, 0, 0]
    var dawn: Dawn? = nil
}

enum Garden {
    static let stageLabels = ["씨앗", "새싹", "자람", "꽃", "열매"]
    static let stageEmoji = ["🌰", "🌱", "🌿", "🌸", "🍎"]
    static let maxStage = 4
    /** 안드로이드 GardenModels 의 성장 안내와 같은 문장(7일 코스) */
    static let policy = "씨앗 0일 → 새싹 1일 → 자람 3일 → 꽃 5일 → 열매 7일 · 물 줄 때마다 정답으로 복습하면 한 단계 자라요."
    /** 웹 lib/dawn-streak.ts 와 같은 문장 */
    static let dawnRestLeft = "이번 주 쉼표가 남아 있어 하루는 쉬어도 이어져요"
    static let dawnRestUsed = "이번 주 쉼표를 썼어요 — 남은 날은 새벽마다 이어 주세요"

    private static let iso: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    static func date(_ s: String) -> Date? {
        iso.date(from: s) ?? ISO8601DateFormatter().date(from: s)
    }

    /// 한국 시간 「11월 28일 (목) 오전 9:30」
    static func kst(_ s: String) -> String {
        guard let d = date(s) else { return s }
        let f = DateFormatter()
        f.locale = Locale(identifier: "ko_KR")
        f.timeZone = TimeZone(identifier: "Asia/Seoul")
        f.dateFormat = "M월 d일 (E) a h:mm"
        return f.string(from: d)
    }

    static func isDue(_ item: PlantedItem, summary: GardenSummary) -> Bool { summary.dueIds.contains(item.id) }
}

@MainActor
final class GardenModel: ObservableObject {
    @Published var summary: GardenSummary?
    @Published var error: String?

    func load() async {
        error = nil
        switch await ApiClient.shared.get("/api/garden/summary") {
        case .ok(_, let d):
            if let s = ApiClient.decode(GardenSummary.self, d) { summary = s } else { error = "정원을 읽지 못했어요." }
        case .http(_, let err): error = err?.error ?? "정원을 불러오지 못했어요. 잠시 후 다시 시도해 주세요."
        case .network(let m): error = m
        }
    }
}

struct GardenView: View {
    @StateObject private var model = GardenModel()
    @State private var water: PlantedItem?
    var openQuiz: () -> Void = {}

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if let s = model.summary {
                        stages(s)
                        due(s)
                        all(s)
                    } else if let e = model.error {
                        Text(e).foregroundStyle(Bq.body).bqCard()
                        Button("다시 시도") { Task { await model.load() } }.buttonStyle(SecondaryButtonStyle())
                    } else {
                        ProgressView("정원에 가고 있어요").frame(maxWidth: .infinity, minHeight: 200)
                    }
                    NavigationLink {
                        StatsView(embedded: true)
                    } label: {
                        HStack {
                            Label("내 기록 · 오답 노트", systemImage: "chart.bar")
                            Spacer()
                            Image(systemName: "chevron.right").foregroundStyle(Bq.muted)
                        }
                        .foregroundStyle(Bq.accentStrong)
                        .bqCard()
                    }
                    .accessibilityIdentifier("garden.stats")
                }
                .padding(16)
            }
            .background(Bq.page.ignoresSafeArea())
            .navigationTitle("정원")
            .task { await model.load() }
            .refreshable { await model.load() }
            .sheet(item: $water, onDismiss: { Task { await model.load() } }) { item in
                NavigationStack {
                    QuizView(entry: .retry(verseId: item.verseId))
                        .toolbar { ToolbarItem(placement: .cancellationAction) { Button("닫기") { water = nil } } }
                }
            }
        }
    }

    private func stages(_ s: GardenSummary) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("내 정원").font(Bq.display(22, relativeTo: .title2)).foregroundStyle(Bq.title)
            HStack(spacing: 6) {
                ForEach(0..<5, id: \.self) { i in
                    VStack(spacing: 4) {
                        Text(Garden.stageEmoji[i]).font(.title2)
                        Text("\(s.stageCounts.indices.contains(i) ? s.stageCounts[i] : 0)").font(.headline).foregroundStyle(Bq.accentStrong)
                        Text(Garden.stageLabels[i]).font(.caption).foregroundStyle(Bq.muted)
                    }
                    .frame(maxWidth: .infinity, minHeight: 84)
                    .background(Bq.softPanel, in: RoundedRectangle(cornerRadius: 12))
                    .accessibilityElement(children: .combine)
                }
            }
            Text(Garden.policy).font(.footnote).foregroundStyle(Bq.muted)
            if let d = s.dawn, d.everWatered {
                VStack(alignment: .leading, spacing: 2) {
                    Text(d.streak > 0 ? "🌅 새벽 물주기 \(d.streak)일째 — 새벽 4~8시에 물을 주면 이어져요" : "🌅 새벽 물주기가 끊겼어요")
                        .font(.callout.weight(.semibold)).foregroundStyle(Bq.amberFg)
                    Text(d.restLeft ? Garden.dawnRestLeft : Garden.dawnRestUsed).font(.footnote).foregroundStyle(Bq.amberFg)
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Bq.amberBg, in: RoundedRectangle(cornerRadius: 12))
            }
            if s.loggedIn != true, let days = s.guestRetentionDays {
                Text("지금 정원은 이 기기에만 저장돼요. \(days)일 동안 들르지 않으면 지워질 수 있어요. 로그인해 두면 기기를 바꿔도, 오래 쉬었다 와도 그대로 이어져요.")
                    .font(.footnote).foregroundStyle(Bq.muted)
            }
        }
        .bqCard()
    }

    private func due(_ s: GardenSummary) -> some View {
        let list = s.planted.filter { Garden.isDue($0, summary: s) }
        return VStack(alignment: .leading, spacing: 10) {
            Text("💧 물 줄 말씀").font(Bq.display(20, relativeTo: .title3)).foregroundStyle(Bq.title)
            if list.isEmpty {
                if s.planted.isEmpty {
                    Text("아직 심은 말씀이 없어요. 퀴즈에서 맞힌 구절이 씨앗으로 심겨요.").font(.callout).foregroundStyle(Bq.body)
                    Button("퀴즈 풀러 가기", action: openQuiz).buttonStyle(SecondaryButtonStyle())
                } else {
                    Text("지금은 물 줄 말씀이 없어요. 모두 촉촉해요 🌦" + (s.nextReviewAt.map { "\n다음 물주기: \(Garden.kst($0))" } ?? ""))
                        .font(.callout).foregroundStyle(Bq.body)
                }
            }
            ForEach(list) { item in
                HStack(alignment: .center, spacing: 10) {
                    Text(Garden.stageEmoji[min(max(item.stage, 0), Garden.maxStage)]).font(.title3)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.reference).font(.subheadline.weight(.semibold)).foregroundStyle(Bq.title)
                        Text(item.short ?? item.text).font(.footnote).foregroundStyle(Bq.muted).lineLimit(1)
                    }
                    Spacer()
                    Button(item.stage >= Garden.maxStage ? "열매 복습" : "물주기") { water = item }
                        .font(.callout.weight(.semibold))
                        .padding(.horizontal, 12).padding(.vertical, 8)
                        .background(Bq.accent, in: Capsule())
                        .foregroundStyle(Bq.onAccent)
                        .accessibilityIdentifier("garden.water.\(item.verseId)")
                }
                .padding(.vertical, 4)
            }
            if !list.isEmpty { Text("물주기는 일일 복습 한도에 포함돼요.").font(.footnote).foregroundStyle(Bq.muted) }
        }
        .bqCard()
    }

    @ViewBuilder private func all(_ s: GardenSummary) -> some View {
        if !s.planted.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text("심은 말씀 \(s.planted.count)").font(Bq.display(20, relativeTo: .title3)).foregroundStyle(Bq.title)
                ForEach(s.planted) { item in
                    HStack {
                        Text("\(Garden.stageEmoji[min(max(item.stage, 0), Garden.maxStage)]) \(item.reference)").foregroundStyle(Bq.body)
                        Spacer()
                        Text(item.stage >= Garden.maxStage ? "맺은 열매" : Garden.isDue(item, summary: s) ? "💧 물 줄 때" : Garden.kst(item.nextReviewAt))
                            .font(.footnote).foregroundStyle(Bq.muted)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            .bqCard()
        }
    }
}
