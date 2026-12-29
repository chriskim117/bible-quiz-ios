import SwiftUI

// 내 말씀 목록(/list?kind=) — 안드로이드 GardenScreens ListScreen·ListViewModel, 응답 GET /api/mylist?kind=&page=. 쪽이 범위를 넘으면 서버가 마지막 쪽으로 맞춘다.

struct GardenRef: Decodable, Equatable { let verseId: Int; let stage: Int; let nextReviewAt: String }

struct MyListItem: Decodable, Equatable, Identifiable {
    let id: String
    let reference: String
    var badge: String? = nil
    var correct: Bool? = nil
    var hintCount: Int? = nil
    var text: String? = nil
    var at: String? = nil
    var garden: GardenRef? = nil
    /// 빈칸 퀴즈를 「소리로 듣기」로 풀었다(kind=solved 에서만, 썼을 때만 온다) — 「소리로 들음」 배지
    var listened: Bool? = nil
}

enum MyListCopy {
    /// 웹 app/list/page.tsx 「소리로 들음」
    static let listenedBadge = "소리로 들음"
}

struct MyListPage: Decodable, Equatable {
    let kind: String
    var items: [MyListItem] = []
    var total: Int = 0
    var page: Int = 0
    var pageSize: Int = 10
    var nextReviewAt: String? = nil

    var valid: Bool {
        page >= 0 && (1...100).contains(pageSize) && total >= items.count && items.count <= pageSize &&
            items.allSatisfy { !$0.id.isEmpty && !$0.reference.isEmpty && ($0.garden.map { (0...4).contains($0.stage) } ?? true) }
    }
}

enum GardenListKind {
    static let all: Set<String> = ["planted", "due", "fruit", "solved", "stage0", "stage1", "stage2", "stage3", "stage4"]

    /** 목록 종류별 제목·설명·돌아갈 곳(웹 app/list/page.tsx) */
    static func info(_ kind: String) -> (title: String, description: String, back: String) {
        switch kind {
        case "due": return ("물 줄 말씀", "복습할 때가 된 구절이에요. 급한 순서예요.", "/garden")
        case "fruit": return ("맺은 열매", "열매까지 자라 믿음의 나무에 하나씩 맺힌 말씀이에요.", "/garden")
        case "solved": return ("내가 푼 퀴즈", "채점까지 끝난 퀴즈예요. 최근 순서예요.", "/ranking")
        case "stage0": return ("씨앗", "처음 맞혀 막 심은 구절이에요.", "/garden")
        case "stage1": return ("새싹", "한 번 물을 주어 싹이 난 구절이에요.", "/garden")
        case "stage2": return ("자람", "두 번 물을 주어 자라는 중이에요.", "/garden")
        case "stage3": return ("꽃", "곧 열매가 될 구절이에요.", "/garden")
        case "stage4": return ("열매", "믿음의 나무에 열매로 맺힌 말씀이에요.", "/garden")
        default: return ("심긴 말씀", "정답을 맞춰 정원에 심은 구절이에요.", "/garden")
        }
    }
}

@MainActor
final class GardenListModel: ObservableObject {
    let kind: String
    @Published var page: MyListPage?
    @Published var failed = false
    @Published var now: Double = 0
    private var requested = 0
    private var epoch = 0
    private let clock = GardenClock()

    init(kind: String) { self.kind = GardenListKind.all.contains(kind) ? kind : "planted" }

    func load(_ p: Int) async {
        epoch += 1
        let stamp = epoch
        requested = max(p, 0)
        page = nil
        failed = false
        let r = await ApiClient.shared.get("/api/mylist?kind=\(kind)&page=\(requested)")
        guard stamp == epoch else { return }
        if case .ok(_, let d) = r, let v = ApiClient.decode(MyListPage.self, d), v.kind == kind, v.valid {
            page = v
            requested = v.page
        } else {
            failed = true
        }
    }

    func reload() async { await load(requested) }

    func tick() async {
        await clock.sync()
        while !Task.isCancelled {
            now = clock.now()
            try? await Task.sleep(nanoseconds: 1_000_000_000)
        }
    }
}

struct GardenListView: View {
    @StateObject private var model: GardenListModel
    @Environment(\.gardenGo) private var go
    @Environment(\.gardenRefresh) private var refresh
    @State private var open: String?

    init(kind: String) { _model = StateObject(wrappedValue: GardenListModel(kind: kind)) }

    var body: some View {
        let k = GardenListKind.info(model.kind)
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text(k.title).font(Bq.display(24, relativeTo: .title)).foregroundStyle(Bq.title).accessibilityAddTraits(.isHeader)
                Text(k.description).font(.body).foregroundStyle(Bq.muted)
                if model.kind == "fruit" || model.kind == "stage4" {
                    Button("믿음의 나무 보러 가기") { go("/garden#faith-tree") }.buttonStyle(SecondaryButtonStyle())
                }
                list
                GardenTextLink(title: "돌아가기") { go(k.back) }.frame(maxWidth: .infinity).padding(.top, 20)
                if model.page?.items.isEmpty == false { CopyrightFooter() }
            }
            .padding(16)
        }
        .background(Bq.page.ignoresSafeArea())
        .navigationTitle(k.title)
        .navigationBarTitleDisplayMode(.inline)
        .task { await model.reload() }
        .task { await model.tick() }
        .onChange(of: refresh) { _ in Task { await model.reload() } }
    }

    @ViewBuilder private var list: some View {
        if let p = model.page {
            if p.items.isEmpty {
                VStack(spacing: 8) {
                    Text(model.kind == "due" ? "지금은 물 줄 말씀이 없어요. 시간이 되면 여기에 나타나요." : bqCopy("아직 여기 담긴 게 없어요"))
                        .font(.body).foregroundStyle(Bq.body).multilineTextAlignment(.center)
                    if model.kind == "due", let next = p.nextReviewAt {
                        Text("다음 물주기: \(GardenDate.kst(next)) (한국 시간)").font(.body).foregroundStyle(Bq.muted)
                    }
                    Button("퀴즈 풀러 가기") { go("/") }.buttonStyle(PrimaryButtonStyle()).padding(.top, 8)
                }
                .padding(16)
                .frame(maxWidth: .infinity)
                .bqCard()
            } else {
                Text("모두 \(p.total.grouped)개 · 누르면 말씀이 보여요").font(.body).foregroundStyle(Bq.muted)
                ForEach(p.items) { item in row(item) }
                let pages = (p.total + p.pageSize - 1) / max(p.pageSize, 1)
                GardenPager(page: p.page, pages: pages, label: GardenListKind.info(model.kind).title, total: p.total) { n in Task { await model.load(n) } }
            }
        } else if model.failed {
            VStack(alignment: .leading, spacing: 8) {
                Text("목록을 불러오지 못했어요. 연결을 확인하고 다시 시도해 주세요.").font(.body).foregroundColor(Bq.amberFg)
                GardenTextLink(title: "다시 불러오기", strong: true) { Task { await model.load(0) } }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Bq.amberBg, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        } else {
            JesusLoadingView()
        }
    }

    private func row(_ item: MyListItem) -> some View {
        let expanded = open == item.id
        return VStack(alignment: .leading, spacing: 0) {
            Button { open = expanded ? nil : item.id } label: {
                HStack(spacing: 8) {
                    Text(item.reference).font(Bq.display(16, relativeTo: .body)).foregroundStyle(Bq.title)
                    Spacer(minLength: 4)
                    if let c = item.correct { Text(c ? "정답" : "오답").font(.callout).foregroundColor(c ? GardenStyle.sage600 : GardenStyle.warn) }
                    if let b = item.badge, !b.isEmpty { Text(b).font(.callout).foregroundStyle(Bq.muted) }
                    if let h = item.hintCount, h > 0 {
                        Text("힌트 \(h)회").font(.footnote.weight(.semibold)).foregroundColor(Bq.amberFg)
                            .padding(.horizontal, 8).padding(.vertical, 2).background(Bq.amberBg, in: Capsule())
                    }
                    // 웹 app/list/page.tsx 와 같은 배지 — 점수는 같아도 어떻게 얻었는지가 남는다
                    if item.listened == true {
                        Text(MyListCopy.listenedBadge).font(.footnote.weight(.semibold)).foregroundColor(Bq.amberFg)
                            .padding(.horizontal, 8).padding(.vertical, 2).background(Bq.amberBg, in: Capsule())
                    }
                    Text(item.at.map(GardenDate.monthDay) ?? "").font(.callout).foregroundStyle(Bq.muted)
                    Image(systemName: expanded ? "chevron.up" : "chevron.down").font(.caption).foregroundStyle(Bq.muted)
                }
                .padding(.horizontal, 16).padding(.vertical, 12)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(expanded ? "펼침" : "접힘")
            if expanded {
                Divider()
                VStack(alignment: .leading, spacing: 8) {
                    Text(item.text ?? "").font(Bq.display(16, relativeTo: .body)).foregroundStyle(Bq.body).lineSpacing(5)
                    if let g = item.garden {
                        GardenReviewControls(verseId: g.verseId, stage: g.stage, nextReviewAt: g.nextReviewAt, now: model.now) { go($0) }
                    }
                }
                .padding(.horizontal, 16).padding(.vertical, 12)
            }
        }
        .background(Bq.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Bq.line.opacity(0.6), lineWidth: 1))
    }
}
