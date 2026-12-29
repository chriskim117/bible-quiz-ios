import SwiftUI

// 오늘의 말씀 여정(/journey, /journey?id=) — 안드로이드 Journey.kt(웹 components/JourneyClient.tsx). 응답 GET /api/journey/today.
// 서버 기능 스위치(FEATURE_JOURNEY)가 꺼져 있으면 404 — 준비 중 문장을 보인다.

struct JourneyPlan: Decodable, Equatable { let verseId: Int; let reference: String; let bookId: Int; let chapter: Int; var verse: Int? = nil }
struct JourneyStep: Decodable, Equatable { let stepKey: String; var status: String? = nil }
struct JourneyItem: Decodable, Equatable { let id: String; let dateKst: String; let planSnapshot: JourneyPlan; var completedAt: String? = nil; var steps: [JourneyStep]? = nil }
struct JourneyRecommendation: Decodable, Equatable { let dateKst: String; let plan: JourneyPlan }
struct JourneyPrevious: Decodable, Equatable, Identifiable { let id: String; let dateKst: String; let planSnapshot: JourneyPlan }
struct JourneyReply: Decodable, Equatable {
    var expectedActor: String? = nil
    var journey: JourneyItem? = nil
    var recommendation: JourneyRecommendation? = nil
    var previous: [JourneyPrevious]? = nil
    var journalEnabled: Bool? = nil
}

enum JourneyText {
    /** lib/journey.ts JOURNEY_STEPS·JOURNEY_LABELS */
    static let steps: [(String, String)] = [("read", "말씀 읽기"), ("understand", "해설 살펴보기"), ("quiz", "퀴즈 풀기"), ("recite", "암송하기"), ("apply", "오늘의 적용")]
    static func statusLabel(_ s: String?) -> String { s == "done" ? "완료" : s == "skipped" ? "건너뜀" : "진행 전" }
    /** 스스로 표시하는 단계의 단추 — 퀴즈·암송은 채점이 자동으로 완료한다 */
    static func doneButton(_ key: String) -> String? {
        switch key {
        case "read": return "읽었어요"
        case "understand": return "해설을 살펴봤어요"
        case "apply": return "적용을 정했어요"
        default: return nil
        }
    }
}

@MainActor
final class JourneyModel: ObservableObject {
    let id: String?
    @Published var view: JourneyReply?
    @Published var error: String?
    @Published var notice: String?
    @Published var busy = false
    @Published var unavailable: String?

    init(id: String?) { self.id = id }

    func load() async {
        busy = true; error = nil; unavailable = nil
        let r = await GardenNet.get("/api/journey/today" + (id.map { "?id=" + GardenNet.enc($0) } ?? ""))
        busy = false
        if let r, r.ok, let v = r.decode(JourneyReply.self), !(v.expectedActor ?? "").isEmpty {
            view = v
        } else if r?.status == 404 {
            view = nil
            unavailable = r?.error?.error ?? "여정을 준비 중이에요."
        } else {
            view = nil
            error = "여정을 불러오지 못했어요."
        }
    }

    private func mutate(_ path: String, _ body: [String: Any]) async {
        guard !busy, view != nil else { return }
        busy = true; error = nil; notice = nil
        let r = await GardenNet.post(path, body)
        busy = false
        if let r, r.ok {
            await load()
        } else if let r, r.status == 409, r.error?.code == "ACTOR_CHANGED" {
            await load()
            notice = "계정이 바뀌었어요. 현재 계정을 확인한 뒤 다시 시작해 주세요."
        } else {
            view = nil
            error = r.map { $0.error?.error ?? "저장 결과를 확인하지 못했어요. 다시 확인해 주세요." } ?? "저장 결과를 확인하지 못했어요. 연결을 확인하고 다시 확인해 주세요."
        }
    }

    func start() async {
        guard let v = view, v.journey == nil else { return }
        await mutate("/api/journey/start", ["expectedActor": v.expectedActor ?? ""])
    }

    func mark(_ key: String, _ status: String) async {
        guard let j = view?.journey else { return }
        await mutate("/api/journey/steps/\(key)", ["journeyId": j.id, "status": status, "idempotencyKey": UUID().uuidString.lowercased()])
    }
}

struct JourneyView: View {
    @StateObject private var model: JourneyModel
    @Environment(\.gardenGo) private var go
    @Environment(\.gardenRefresh) private var refresh
    private let id: String?

    /// 여정 단계 → 퀴즈 — 결과 「← 여정으로 돌아가기」가 이 여정으로 오게 back 을 붙인다(안드로이드 Journey.kt LoopReturn.suffix("journey", id))
    static func quizPath(_ verseId: Int, key: String, journey id: String?) -> String {
        "/?retry=\(verseId)&mode=\(key == "recite" ? "recite" : "quiz")" + LoopReturn.suffix("journey", back: id)
    }

    init(id: String?) {
        self.id = id
        _model = StateObject(wrappedValue: JourneyModel(id: id))
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("오늘의 말씀 여정").font(Bq.display(24, relativeTo: .title)).foregroundStyle(Bq.title).accessibilityAddTraits(.isHeader)
                OnboardingHint("journey")
                if let n = model.notice { Text(n).font(.body).foregroundStyle(Bq.body) }
                if let e = model.error {
                    Text(e).font(.body).foregroundColor(GardenStyle.warn)
                    GardenTextLink(title: "다시 확인") { Task { await model.load() } }
                }
                if let u = model.unavailable {
                    Text(u).font(.body).foregroundStyle(Bq.body)
                    GardenTextLink(title: "성경 읽기는 계속 이용할 수 있어요") { go("/bible") }
                }
                if let v = model.view {
                    content(v)
                } else if model.error == nil && model.unavailable == nil {
                    Text("여정을 불러오고 있어요.").font(.body).foregroundStyle(Bq.muted)
                }
                CopyrightFooter()
            }
            .padding(16)
        }
        .background(Bq.page.ignoresSafeArea())
        .navigationTitle("여정")
        .navigationBarTitleDisplayMode(.inline)
        .task { await model.load() }
        .onChange(of: refresh) { _ in Task { await model.load() } }
    }

    @ViewBuilder private func content(_ v: JourneyReply) -> some View {
        let journey = v.journey
        if let plan = journey?.planSnapshot ?? v.recommendation?.plan {
            Text("\(journey?.dateKst ?? v.recommendation?.dateKst ?? "") · \(plan.reference)").font(.title3.weight(.bold)).foregroundStyle(Bq.title)
            if let j = journey {
                Text(bqCopy("원하는 순서로 이어가세요. 퀴즈·암송의 무료 한도는 그대로예요. 준비되지 않은 해설이나 어려운 단계는 건너뛸 수 있어요.")).font(.callout).foregroundStyle(Bq.muted)
                ForEach(Array(JourneyText.steps.enumerated()), id: \.offset) { i, step in
                    stepCard(i, step.0, step.1, plan: plan, journey: j, journalEnabled: v.journalEnabled == true)
                }
                if j.completedAt != nil {
                    Text("이 여정을 마쳤어요. 건너뛴 단계는 언제든 다시 해볼 수 있어요.").font(.body.weight(.medium)).foregroundStyle(Bq.body)
                }
            } else {
                GardenSolidButton(title: "오늘 여정 시작하기", enabled: !model.busy) { Task { await model.start() } }
            }
        } else {
            Text("오늘의 말씀을 준비 중이에요.").font(.body).foregroundStyle(Bq.body)
            GardenTextLink(title: "성경 읽기는 계속 이용할 수 있어요") { go("/bible") }
        }
        if let prev = v.previous, !prev.isEmpty {
            Text("이전 여정 이어가기").font(.body.weight(.bold)).foregroundStyle(Bq.title)
            ForEach(prev) { p in
                GardenTextLink(title: "\(p.dateKst) · \(p.planSnapshot.reference)") { go("/journey?id=\(p.id)") }
            }
        }
        if id != nil { GardenTextLink(title: "오늘 여정으로") { go("/journey") } }
    }

    private func stepCard(_ i: Int, _ key: String, _ label: String, plan: JourneyPlan, journey: JourneyItem, journalEnabled: Bool) -> some View {
        let status = journey.steps?.first { $0.stepKey == key }?.status
        return VStack(alignment: .leading, spacing: 8) {
            Text("\(i + 1). \(label) · \(JourneyText.statusLabel(status))").font(.body.weight(.bold)).foregroundStyle(Bq.title).accessibilityAddTraits(.isHeader)
            stepBody(key, plan: plan, journalEnabled: journalEnabled)
            if status != "done" {
                HStack(spacing: 10) {
                    if let done = JourneyText.doneButton(key) {
                        Button(done) { Task { await model.mark(key, "done") } }.buttonStyle(SecondaryButtonStyle()).disabled(model.busy)
                    }
                    if status != "skipped" {
                        GardenTextLink(title: "이번에는 건너뛰기") { Task { await model.mark(key, "skipped") } }
                            .disabled(model.busy)
                            .accessibilityLabel("\(label) 이번에는 건너뛰기")
                    }
                }
            }
        }
        .bqCard()
    }

    @ViewBuilder private func stepBody(_ key: String, plan: JourneyPlan, journalEnabled: Bool) -> some View {
        switch key {
        case "read":
            GardenTextLink(title: "앞뒤 문맥과 함께 읽기") { go("/bible/\(plan.bookId)/\(plan.chapter)") }
        case "understand":
            DeeperCardView(verseId: plan.verseId)
        case "quiz", "recite":
            GardenTextLink(title: key == "quiz" ? "이 말씀 퀴즈 풀기" : "이 말씀 암송하기") { go(JourneyView.quizPath(plan.verseId, key: key, journey: id)) }
            Text("정답을 맞히면 자동으로 완료돼요. 마친 뒤 이 여정으로 돌아오세요.").font(.callout).foregroundStyle(Bq.muted)
        case "apply":
            Text("오늘 실천할 한 가지를 마음에 정해 보세요.").font(.body).foregroundStyle(Bq.body)
            if journalEnabled { GardenTextLink(title: "나만의 기록에 적기") { go("/account/journal?verseId=\(plan.verseId)") } }
        default:
            EmptyView()
        }
    }
}
