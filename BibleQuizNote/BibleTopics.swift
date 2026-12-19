import SwiftUI

// 상황과 주제로 말씀 찾기(/bible/topics) — 안드로이드 Topics.kt·웹 components/ScriptureSearch 와 같다.
// 주제 칩 GET /api/scripture/topics, 검색 GET /api/scripture/search?q=&topic=. 스위치(FEATURE_TOPICS)가 꺼지면 404 — 준비 중.

struct BibleScriptureTopic: Decodable, Equatable, Identifiable {
    let slug: String
    let label: String
    var id: String { slug }
}

struct BibleScriptureTopicsReply: Decodable { var topics: [BibleScriptureTopic]? = nil }

struct BibleScripturePassage: Decodable, Equatable {
    let id: Int
    let text: String
    let bookId: Int
    let chapter: Int
    let verse: Int
    var verseEnd: Int? = nil
}

struct BibleScriptureResult: Decodable, Equatable, Identifiable {
    let id: String
    var title: String? = nil
    var summary: String? = nil
    var reference: String? = nil
    let passage: BibleScripturePassage
}

struct BibleScriptureSearchReply: Decodable { var results: [BibleScriptureResult]? = nil }

enum BibleTopicsPaging {
    static let size = 5
    static func pageCount(_ n: Int) -> Int { max(1, (n + size - 1) / size) }
}

@MainActor
final class BibleTopicsModel: ObservableObject {
    @Published var topics: [BibleScriptureTopic]?
    @Published var unavailable = false
    @Published var topic = ""
    @Published var rows: [BibleScriptureResult]?
    @Published var busy = false
    @Published var error: String?
    @Published var page = 0
    private var generation = 0

    func load() async {
        generation += 1
        let mine = generation
        topics = nil
        busy = true
        error = nil
        unavailable = false
        let r = await ApiClient.shared.get("/api/scripture/topics")
        guard mine == generation else { return }
        busy = false
        switch r {
        case .ok(_, let data):
            if let t = ApiClient.decode(BibleScriptureTopicsReply.self, data)?.topics { topics = t }
            else { error = "주제 목록을 불러오지 못했어요. 다시 시도해 주세요." }
        case .http(let status, _):
            if status == 404 { unavailable = true } else { error = "주제 목록을 불러오지 못했어요. 다시 시도해 주세요." }
        case .network:
            error = "주제 목록을 불러오지 못했어요. 다시 시도해 주세요."
        }
    }

    func search(_ q: String, topic t: String) async {
        guard topics != nil, !unavailable else { return }
        generation += 1
        let mine = generation
        topic = t
        rows = nil
        busy = true
        error = nil
        page = 0
        let path = "/api/scripture/search?q=\(ApiClient.bibleQuery(q))&topic=\(ApiClient.bibleQuery(t))"
        let r = await ApiClient.shared.get(path)
        guard mine == generation else { return }
        busy = false
        switch r {
        case .ok(_, let data):
            if let list = ApiClient.decode(BibleScriptureSearchReply.self, data)?.results { rows = list }
            else { error = "말씀을 불러오지 못했어요. 다시 검색해 주세요." }
        case .http(let status, let err):
            if status == 404 { unavailable = true } else { error = err?.error ?? "말씀을 불러오지 못했어요. 다시 검색해 주세요." }
        case .network:
            error = "말씀을 불러오지 못했어요. 다시 검색해 주세요."
        }
    }
}

struct BibleTopicsView: View {
    @StateObject private var model = BibleTopicsModel()
    @Environment(\.bibleNav) private var nav
    @State private var q = ""

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("상황과 주제로 말씀 찾기").font(Bq.display(24)).foregroundStyle(Bq.title).accessibilityAddTraits(.isHeader)
                if model.unavailable {
                    Text("준비 중이에요.").foregroundStyle(Bq.body)
                    BibleTextLink(title: "다시 확인하기") { Task { await model.load() } }
                } else if let topics = model.topics {
                    form(topics)
                } else {
                    Text(model.error ?? "주제 목록을 불러오고 있어요.").foregroundStyle(Bq.body)
                    if model.error != nil { BibleTextLink(title: "다시 불러오기") { Task { await model.load() } } }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 24)
        }
        .background(Bq.page.ignoresSafeArea())
        .navigationTitle("주제별 말씀")
        .navigationBarTitleDisplayMode(.inline)
        .task { if model.topics == nil { await model.load() } }
    }

    @ViewBuilder private func form(_ topics: [BibleScriptureTopic]) -> some View {
        Text("말씀 서재에 수록된 본문을 주제와 성경 좌표로 찾아보세요. 앞뒤 문맥을 함께 읽으며 묵상해 보세요.").foregroundStyle(Bq.muted)
        OnboardingHint("topics")
        HStack(alignment: .bottom, spacing: 8) {
            VStack(alignment: .leading, spacing: 4) {
                Text("검색어").foregroundStyle(Bq.body)
                TextField("불안, 감사, 시편 23", text: $q)
                    .submitLabel(.search)
                    .onSubmit { Task { await model.search(q, topic: model.topic) } }
                    .onChange(of: q) { v in if v.count > 80 { q = String(v.prefix(80)) } }
                    .padding(.horizontal, 8)
                    .frame(minHeight: 44)
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(Bq.body.opacity(0.7), lineWidth: 1))
                    .accessibilityLabel("검색어")
            }
            Button { Task { await model.search(q, topic: model.topic) } } label: {
                Text("찾기").padding(.horizontal, 16).frame(minHeight: 44)
                    .foregroundStyle(Bq.onAccent).background(Bq.accent, in: RoundedRectangle(cornerRadius: 8))
            }
            .buttonStyle(.plain)
            .disabled(model.busy)
            .opacity(model.busy ? 0.5 : 1)
        }
        FlowLayout(spacing: 8, lineSpacing: 8) {
            chip("전체", selected: false) { Task { await model.search(q, topic: "") } }
            ForEach(topics) { t in
                chip(t.label, selected: model.topic == t.slug) { Task { await model.search(q, topic: t.slug) } }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("말씀 주제")
        if model.busy { Text("찾는 중이에요.").foregroundStyle(Bq.body) }
        if let e = model.error { Text(e).foregroundStyle(Bq.amberFg) }
        if let rows = model.rows {
            if rows.isEmpty {
                Text("일치하는 본문을 찾지 못했어요. 검색어를 줄이거나 다른 주제를 골라 보세요.").foregroundStyle(Bq.body)
            } else {
                let pages = BibleTopicsPaging.pageCount(rows.count)
                let pg = min(max(model.page, 0), pages - 1)
                ForEach(rows.dropFirst(pg * BibleTopicsPaging.size).prefix(BibleTopicsPaging.size)) { c in card(c) }
                BiblePager(page: pg, pageCount: pages, label: "관련 말씀", total: rows.count) { n in model.page = n }
            }
        }
        // 안드로이드 Topics.kt — 약정 지정 문구 한 문단(BibleCopyrightNotice small)
        BibleCopyrightNotice(small: true)
    }

    private func chip(_ label: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label).foregroundStyle(Bq.body).padding(.horizontal, 12).frame(minHeight: 44)
                .background(selected ? Bq.softPanel : Color.clear, in: Capsule())
                .overlay(Capsule().stroke(Bq.body.opacity(0.7), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .disabled(model.busy)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func card(_ c: BibleScriptureResult) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(c.title ?? "").font(Bq.display(18, relativeTo: .headline)).foregroundStyle(Bq.title).accessibilityAddTraits(.isHeader)
            if let s = c.summary, !s.isEmpty { Text(s).foregroundStyle(Bq.muted) }
            if let r = c.reference, !r.isEmpty { Text(r).font(.subheadline).foregroundStyle(Bq.body) }
            Text(c.passage.text).foregroundStyle(Bq.body).lineSpacing(4).padding(.vertical, 6)
            BibleTextLink(title: "앞뒤 문맥 읽기·듣기") {
                // 그 장의 마지막 절 자리에 적어 두면 성경 화면이 그 절을 골라 그 자리로 간다(안드로이드와 같다)
                BiblePrefs.remember(bookId: c.passage.bookId, chapter: c.passage.chapter, verseId: c.passage.id)
                nav.go("/bible/\(c.passage.bookId)/\(c.passage.chapter)")
            }
            if nav.canOpenOutside {
                BibleTextLink(title: "이 말씀 학습") { nav.go("/?retry=\(c.passage.id)") }
                BibleTextLink(title: "연결된 서재 코스") { nav.go("/library/\(c.id)") }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Bq.body.opacity(0.7), lineWidth: 1))
    }
}
