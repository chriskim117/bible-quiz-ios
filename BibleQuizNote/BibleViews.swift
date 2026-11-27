import SwiftUI

@MainActor
final class BooksModel: ObservableObject {
    @Published var books: [BookPublic] = []
    @Published var error: String?
    private let api: ApiClient

    init(api: ApiClient = .shared) { self.api = api }

    func load() async {
        error = nil
        switch await api.get("/api/books") {
        case .ok(_, let data):
            if let list = ApiClient.decode([BookPublic].self, data) { books = list } else { error = "책 목록을 읽지 못했어요." }
        case .http(_, let err):
            error = err?.error ?? "책 목록을 불러오지 못했어요. 잠시 후 다시 시도해 주세요."
        case .network(let message):
            error = message
        }
    }
}

struct BibleBooksView: View {
    @StateObject private var model = BooksModel()

    var body: some View {
        NavigationStack {
            Group {
                if let error = model.error {
                    VStack(spacing: 12) {
                        Text(error).foregroundStyle(Bq.body)
                        Button("다시 시도") { Task { await model.load() } }.buttonStyle(SecondaryButtonStyle())
                    }
                    .padding(24)
                } else if model.books.isEmpty {
                    ProgressView("성경을 펼치고 있어요")
                } else {
                    List {
                        section("구약", model.books.filter { $0.testament == "OT" })
                        section("신약", model.books.filter { $0.testament == "NT" })
                    }
                    .scrollContentBackground(.hidden)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Bq.page.ignoresSafeArea())
            .navigationTitle("성경")
            .navigationDestination(for: BookPublic.self) { ChaptersView(book: $0) }
            .navigationDestination(for: ChapterRef.self) { ChapterView(start: $0) }
            .task { if model.books.isEmpty { await model.load() } }
        }
    }

    @ViewBuilder private func section(_ title: String, _ books: [BookPublic]) -> some View {
        if !books.isEmpty {
            Section(title) {
                ForEach(books) { book in
                    NavigationLink(value: book) {
                        Text(book.nameKr).foregroundStyle(Bq.body)
                    }
                }
            }
        }
    }
}

/// 장 고르기. 장 수는 1장 응답의 chapterCount 로 안다(책 목록 API 에는 장 수가 없다).
struct ChaptersView: View {
    let book: BookPublic
    @State private var count: Int?
    @State private var error: String?

    var body: some View {
        ScrollView {
            if let count {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 5), spacing: 10) {
                    ForEach(1...max(count, 1), id: \.self) { ch in
                        NavigationLink(value: ChapterRef(bookId: book.id, chapter: ch)) {
                            Text("\(ch)")
                                .font(.body.weight(.medium))
                                .foregroundStyle(Bq.accentStrong)
                                .frame(maxWidth: .infinity, minHeight: 48)
                                .background(Bq.card, in: RoundedRectangle(cornerRadius: 12))
                                .overlay(RoundedRectangle(cornerRadius: 12).stroke(Bq.line, lineWidth: 1))
                        }
                        .accessibilityLabel("\(book.nameKr) \(ch)장")
                    }
                }
                .padding(16)
            } else if let error {
                Text(error).foregroundStyle(Bq.body).padding(24)
            } else {
                ProgressView().padding(40)
            }
        }
        .background(Bq.page.ignoresSafeArea())
        .navigationTitle(book.nameKr)
        .task {
            guard count == nil else { return }
            switch await ApiClient.shared.get("/api/bible/\(book.id)/1") {
            case .ok(_, let data): count = ApiClient.decode(Chapter.self, data)?.chapterCount ?? 1
            case .http(_, let err): error = err?.error ?? "장 목록을 불러오지 못했어요."
            case .network(let message): error = message
            }
        }
    }
}

@MainActor
final class ChapterModel: ObservableObject {
    @Published var chapter: Chapter?
    @Published var error: String?
    @Published var ref: ChapterRef

    init(ref: ChapterRef) { self.ref = ref }

    func load() async {
        error = nil
        switch await ApiClient.shared.get("/api/bible/\(ref.bookId)/\(ref.chapter)") {
        case .ok(_, let data):
            if let c = ApiClient.decode(Chapter.self, data) { chapter = c } else { error = "본문을 읽지 못했어요." }
        case .http(_, let err): error = err?.error ?? "본문을 불러오지 못했어요. 잠시 후 다시 시도해 주세요."
        case .network(let message): error = message
        }
    }

    func go(_ to: ChapterRef) async {
        ref = to
        chapter = nil
        await load()
    }
}

struct ChapterView: View {
    @StateObject private var model: ChapterModel
    @ObservedObject private var narrator = Narrator.shared
    @Environment(\.textScale) private var scale

    init(start: ChapterRef) { _model = StateObject(wrappedValue: ChapterModel(ref: start)) }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    if let c = model.chapter {
                        Color.clear.frame(height: 0).id("top")
                        ForEach(c.verses) { v in
                            if let h = v.heading, !h.isEmpty {
                                Text(h)
                                    .font(Bq.display(19, relativeTo: .headline))
                                    .foregroundStyle(Bq.title)
                                    .padding(.top, 10)
                            }
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                Text(v.label ?? "\(v.verse)")
                                    .font(.system(size: scale.bodySize - 4, weight: .semibold))
                                    .foregroundStyle(Bq.muted)
                                    .frame(minWidth: 22, alignment: .trailing)
                                Text(v.text)
                                    .font(.system(size: scale.bodySize))
                                    .foregroundStyle(Bq.body)
                                    .lineSpacing(5)
                                    .textSelection(.enabled)
                            }
                            .padding(.vertical, 2)
                            .background(narrator.current == v.id ? Bq.softPanel : Color.clear, in: RoundedRectangle(cornerRadius: 8))
                            .accessibilityElement(children: .combine)
                            .accessibilityAction(named: "여기부터 듣기") { listen(from: v.id, c) }
                            .onLongPressGesture { listen(from: v.id, c) }
                        }
                        HStack(spacing: 12) {
                            Button("이전 장") { if let p = c.prev { Task { await model.go(p); proxy.scrollTo("top") } } }
                                .buttonStyle(SecondaryButtonStyle())
                                .disabled(c.prev == nil)
                            Button("다음 장") { if let n = c.next { Task { await model.go(n); proxy.scrollTo("top") } } }
                                .buttonStyle(PrimaryButtonStyle())
                                .disabled(c.next == nil)
                        }
                        .padding(.top, 16)
                        CopyrightFooter()
                    } else if let error = model.error {
                        Text(error).foregroundStyle(Bq.body)
                        Button("다시 시도") { Task { await model.load() } }.buttonStyle(SecondaryButtonStyle())
                    } else {
                        ProgressView().frame(maxWidth: .infinity, minHeight: 200)
                    }
                }
                .padding(16)
            }
        }
        .background(Bq.page.ignoresSafeArea())
        .navigationTitle(model.chapter.map { "\($0.book.nameKr) \($0.chapter)장" } ?? "")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let c = model.chapter, c.verses.contains(where: { $0.narratable != false }) {
                ToolbarItem(placement: .primaryAction) {
                    let mine = c.verses.contains { $0.id == narrator.current }
                    Button {
                        if mine { narrator.toggle() } else { listen(from: c.verses.first?.id, c) }
                    } label: {
                        Image(systemName: mine && narrator.playing ? "pause.circle.fill" : "play.circle.fill")
                    }
                    .accessibilityLabel(mine && narrator.playing ? "낭독 멈추기" : "이 장 듣기")
                    .accessibilityIdentifier("bible.listen")
                }
            }
        }
        .onChange(of: model.ref) { _ in narrator.stop() }
        .onDisappear { if model.chapter?.verses.contains(where: { $0.id == narrator.current }) == true { narrator.stop() } }
        .task { if model.chapter == nil { await model.load() } }
    }

    /// 이 장을 [id] 절부터 끝까지 차례로 읽는다. 낭독 음원이 없는 절은 건너뛴다. 길게 누르면 그 절부터.
    private func listen(from id: Int?, _ c: Chapter) {
        guard let id, let start = c.verses.firstIndex(where: { $0.id == id }) else { return }
        let list = c.verses[start...].filter { $0.narratable != false }.map { ($0.id, TTSPath.bible($0.id)) }
        narrator.play(verses: list, title: "\(c.book.nameKr) \(c.chapter)장")
    }
}
