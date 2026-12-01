import SwiftUI

// 통독 계획(/bible/plan) — 안드로이드 ReadingPlan.kt·웹 components/bible/ReadingPlanPanel.tsx 와 같다(FEATURE_READING_PLAN).
// 분량표는 서버(lib/reading-plan.ts)가 준다. 놓친 날은 건너뛰지 않고 이어 읽는다. GET·POST /api/reading-plan

enum BiblePlanText {
    static let title = "📅 통독 계획"

    /// 1,189 처럼 세 자리마다 쉼표
    static func grouped(_ n: Int) -> String {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.locale = Locale(identifier: "ko_KR")
        return f.string(from: NSNumber(value: n)) ?? "\(n)"
    }

    static func percent(done: Int, total: Int) -> Int { total > 0 ? done * 100 / total : 0 }
}

struct BiblePlanChoice: Decodable, Equatable, Identifiable {
    let id: String
    let title: String
    let days: Int
    let desc: String
    let chapters: Int
}

struct BiblePlanChapter: Decodable, Equatable {
    let bookId: Int
    let chapter: Int
    let label: String
}

struct BiblePlanReply: Decodable, Equatable {
    var plan: String? = nil
    var title: String? = nil
    var startDate: String? = nil
    var totalDays: Int? = nil
    var doneCount: Int? = nil
    var doneDays: [Int]? = nil
    var day: Int? = nil
    var chapters: [BiblePlanChapter]? = nil
    var behind: Int? = nil
    var choices: [BiblePlanChoice]? = nil
}

@MainActor
final class BiblePlanModel: ObservableObject {
    @Published var view: BiblePlanReply?
    @Published var busy = false
    @Published var error: String?
    @Published var unavailable = false

    func load() async {
        switch await ApiClient.shared.get("/api/reading-plan") {
        case .ok(_, let data):
            view = ApiClient.decode(BiblePlanReply.self, data)
            error = view == nil ? "통독 계획을 불러오지 못했어요." : nil
        case .http(let status, _):
            unavailable = status == 404
            error = "통독 계획을 불러오지 못했어요."
        case .network(let message):
            error = message
        }
    }

    private func send(_ body: [String: Any]) async {
        guard !busy else { return }
        busy = true
        error = nil
        let r = await ApiClient.shared.postJSON("/api/reading-plan", body)
        busy = false
        if case .ok(_, let data) = r {
            if let v = ApiClient.decode(BiblePlanReply.self, data) { view = v }
        } else {
            error = "저장하지 못했어요. 다시 시도해 주세요."
        }
    }

    func start(_ plan: String) async { await send(["action": "start", "plan": plan]) }
    func done(_ day: Int) async { await send(["action": "done", "day": day]) }
    func undo(_ day: Int) async { await send(["action": "undo", "day": day]) }
    func stop() async { await send(["action": "stop"]) }
}


/// 성경 탭의 /bible/plan 화면
struct BiblePlanScreen: View {
    @StateObject private var model = BiblePlanModel()
    @Environment(\.bibleNav) private var nav
    @State private var confirmStop = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text(BiblePlanText.title).font(Bq.display(24)).foregroundStyle(Bq.title).accessibilityAddTraits(.isHeader)
                if model.unavailable {
                    Text("준비 중이에요.").foregroundStyle(Bq.body)
                } else {
                    content
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 24)
        }
        .background(Bq.page.ignoresSafeArea())
        .navigationTitle("통독 계획")
        .navigationBarTitleDisplayMode(.inline)
        .task { await model.load() }
        .confirmationDialog("통독 계획을 그만둘까요? 지금까지의 표시가 지워져요.", isPresented: $confirmStop, titleVisibility: .visible) {
            Button("그만두기", role: .destructive) { Task { await model.stop() } }
            Button("계속하기", role: .cancel) {}
        }
    }

    @ViewBuilder private var content: some View {
        OnboardingHint("plan")
        if let error = model.error {
            Text(error).foregroundStyle(Bq.amberFg)
            if model.view == nil { BibleTextLink(title: "다시 시도") { Task { await model.load() } } }
        }
        if let v = model.view {
            if v.plan == nil {
                Text("계획을 고르면 오늘 읽을 장을 알려 드려요. 하루를 놓쳐도 건너뛰지 않고 그다음부터 이어 읽어요.").foregroundStyle(Bq.muted)
                ForEach(v.choices ?? []) { c in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(c.title).font(.body.weight(.semibold)).foregroundStyle(Bq.title)
                        Text("\(c.desc) · \(c.days)일 · \(BiblePlanText.grouped(c.chapters))장").foregroundStyle(Bq.muted)
                        BiblePill(title: "이 계획으로 시작", enabled: !model.busy) { Task { await model.start(c.id) } }
                    }
                    .bqCard()
                }
            } else {
                progress(v)
                BibleTextLink(title: "계획 그만두기") { confirmStop = true }
            }
        } else if model.error == nil {
            Text("불러오는 중…").foregroundStyle(Bq.muted)
        }
    }

    private func progress(_ v: BiblePlanReply) -> some View {
        let total = v.totalDays ?? 0
        let done = v.doneCount ?? 0
        let pct = BiblePlanText.percent(done: done, total: total)
        return VStack(alignment: .leading, spacing: 12) {
            Text("\(v.title ?? "") · \(done)/\(total)일 (\(pct)%)").font(.body.weight(.semibold)).foregroundStyle(Bq.title)
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Bq.softPanel)
                    Capsule().fill(Bq.accent).frame(width: geo.size.width * CGFloat(pct) / 100)
                }
            }
            .frame(height: 12)
            .accessibilityElement()
            .accessibilityLabel("진행률")
            .accessibilityValue("\(pct)%")
            if let day = v.day {
                Text("\(day)일째 읽을 곳").font(Bq.display(20, relativeTo: .title3)).foregroundStyle(Bq.title).accessibilityAddTraits(.isHeader)
                if let behind = v.behind, behind > 0 {
                    Text("예정보다 \(behind)일 늦어요. 괜찮아요, 여기서 이어 읽어요.").foregroundStyle(Bq.amberFg)
                }
                FlowLayout(spacing: 8, lineSpacing: 8) {
                    ForEach(Array((v.chapters ?? []).enumerated()), id: \.offset) { item in
                        BiblePill(title: item.element.label) { nav.go("/bible/\(item.element.bookId)/\(item.element.chapter)") }
                    }
                }
                Button(model.busy ? "저장 중…" : "✓ \(day)일째 다 읽었어요") { Task { await model.done(day) } }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(model.busy)
            } else {
                Text("🎉 계획을 모두 마쳤어요!").font(.body.weight(.semibold)).foregroundStyle(Bq.title)
            }
            if let last = v.doneDays?.last {
                BibleTextLink(title: "\(last)일째 표시 되돌리기") { Task { await model.undo(last) } }
            }
        }
        .bqCard()
    }
}
