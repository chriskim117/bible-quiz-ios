import SwiftUI

// 「내 표시」(/bible/marks) — 안드로이드 Marks.kt·웹 components/bible/MarksList.tsx 와 같다(FEATURE_MARKS).
// 색으로 거르기, 그 자리로 가기(/bible/권/장), 바로 외우기(/?verse=), 지우기. GET·PUT /api/marks

struct BibleMarkItem: Decodable, Equatable, Identifiable {
    let bookId: Int
    let chapter: Int
    let verse: Int
    let color: String
    var verseId: Int? = nil
    let reference: String
    var text: String? = nil

    var id: String { "\(bookId):\(chapter):\(verse)" }
}

struct BibleMarksPage: Decodable, Equatable {
    var items: [BibleMarkItem]? = nil
    var total: Int? = nil
    var page: Int? = nil
    var pageSize: Int? = nil

    var list: [BibleMarkItem] { items ?? [] }
    var count: Int { total ?? 0 }
    var pageCount: Int {
        let size = max(pageSize ?? 20, 1)
        return (count + size - 1) / size
    }
}

@MainActor
final class BibleMarksModel: ObservableObject {
    @Published var color: String?
    @Published var page = 0
    @Published var data: BibleMarksPage?
    @Published var error: String?
    @Published var busy = false
    @Published var unavailable = false
    private var request = 0

    func load() async {
        request += 1
        let mine = request
        var q = "page=\(page)"
        if let c = color { q += "&color=\(c)" }
        let r = await ApiClient.shared.get("/api/marks?\(q)")
        guard mine == request else { return }
        switch r {
        case .ok(_, let body):
            let d = ApiClient.decode(BibleMarksPage.self, body)
            data = d
            error = d == nil ? "표시를 불러오지 못했어요." : nil
        case .http(let status, _):
            unavailable = status == 404
            error = "표시를 불러오지 못했어요."
        case .network(let message):
            error = message
        }
    }

    func pick(_ c: String?) async {
        color = c
        page = 0
        data = nil
        await load()
    }

    func go(page n: Int) async {
        page = n
        await load()
    }

    func clear(_ it: BibleMarkItem) async {
        guard !busy else { return }
        busy = true
        let r = await ApiClient.shared.bibleSendJSON("/api/marks", method: "PUT",
                                                    ["bookId": it.bookId, "chapter": it.chapter, "verse": it.verse, "color": NSNull()])
        busy = false
        if case .ok = r {
            error = nil
            await load()
        } else {
            error = "지우지 못했어요. 다시 시도해 주세요."
        }
    }
}

struct BibleMarksView: View {
    @StateObject private var model = BibleMarksModel()
    @Environment(\.bibleNav) private var nav

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text(BibleMarkColor.title).font(Bq.display(24)).foregroundStyle(Bq.title).accessibilityAddTraits(.isHeader)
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
        .navigationTitle("내 표시")
        .navigationBarTitleDisplayMode(.inline)
        .task { await model.load() }
    }

    @ViewBuilder private var content: some View {
        Text("칠해 둔 절이 최근 순으로 모여요. 눌러서 그 자리로 가거나 바로 외워요.").foregroundStyle(Bq.muted)
        OnboardingHint("marks")
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                BiblePill(title: "전체", selected: model.color == nil) { Task { await model.pick(nil) } }
                ForEach(BibleMarkColor.all, id: \.self) { c in
                    BiblePill(title: BibleMarkColor.label(c), selected: model.color == c) { Task { await model.pick(c) } }
                }
            }
        }
        if let error = model.error {
            Text(error).foregroundStyle(Bq.amberFg)
            BibleTextLink(title: "다시 시도") { Task { await model.load() } }
        }
        if let d = model.data {
            if d.count == 0 {
                Text(model.color.map { "\(BibleMarkColor.label($0))으로 칠한 절이 없어요." } ?? "아직 칠한 절이 없어요. 성경을 읽다가 절을 누르고 🖍 색을 골라 보세요.")
                    .foregroundStyle(Bq.muted)
            } else {
                ForEach(d.list) { item in row(item) }
                BiblePager(page: d.page ?? model.page, pageCount: d.pageCount, label: "내 표시", total: d.count) { n in
                    Task { await model.go(page: n) }
                }
            }
        } else if model.error == nil {
            Text("불러오는 중…").foregroundStyle(Bq.muted)
        }
        CopyrightFooter()
    }

    private func row(_ it: BibleMarkItem) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            BibleTextLink(title: it.reference, strong: true) { nav.go("/bible/\(it.bookId)/\(it.chapter)") }
            if let t = it.text, !t.isEmpty {
                Text(t).foregroundStyle(Bq.body).lineSpacing(4)
            }
            HStack(spacing: 16) {
                if let id = it.verseId, nav.canOpenOutside {
                    BibleTextLink(title: BibleVerseActions.memorize, strong: true) { nav.go("/?verse=\(id)") }
                }
                BibleTextLink(title: BibleMarkColor.clear) { Task { await model.clear(it) } }
                    .disabled(model.busy)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(BibleMarkColor.row(it.color), in: RoundedRectangle(cornerRadius: 12))
    }
}
