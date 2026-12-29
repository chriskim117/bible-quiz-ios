import SwiftUI

// 성경 탭 — 안드로이드 BibleScreens.kt·BibleIndex.kt·BibleViewModel.kt 와 같은 순서·문구.
// 목록 GET /api/bible/books, 장 GET /api/bible/{권}/{장}, 낭독 /api/tts?…&source=bible(저장된 음원만, 무료 경로).

@MainActor
final class BooksModel: ObservableObject {
    @Published var shelves: [BibleShelf] = []
    @Published var error: String?
    @Published var loading = false
    private let api: ApiClient

    init(api: ApiClient = .shared) { self.api = api }

    var allBooks: [BibleShelfBook] { shelves.flatMap { $0.books } }
    func book(_ id: Int) -> BibleShelfBook? { allBooks.first { $0.id == id } }

    func load() async {
        guard !loading else { return }
        loading = true
        error = nil
        defer { loading = false }
        switch await api.get("/api/bible/books") {
        case .ok(_, let data):
            if let list = ApiClient.decode([BibleShelf].self, data) { shelves = list } else { error = "책 목록을 읽지 못했어요." }
        case .http(let status, let err):
            error = status == 503 ? "성경 본문을 새로 정리하는 중이에요. 잠시 후 다시 열어 주세요." : (err?.error ?? "책 목록을 불러오지 못했어요. 잠시 후 다시 시도해 주세요.")
        case .network(let message):
            error = message
        }
    }
}

/// 성경 탭의 첫 화면.
/// - openPath: 성경 밖 경로(/?verse=…, /?retry=…, /account/journal?verseId=…, /library/…)를 여는 길. 없으면 그 링크를 숨긴다.
/// - incoming: 위젯·링크로 들어온 성경 경로("/bible/43/3"). 받으면 그 화면을 열고 nil 로 되돌린다.
struct BibleBooksView: View {
    let openPath: ((String) -> Void)?
    let incoming: Binding<String?>

    init(openPath: ((String) -> Void)? = nil, incoming: Binding<String?> = .constant(nil)) {
        self.openPath = openPath
        self.incoming = incoming
    }

    @StateObject private var model = BooksModel()
    @StateObject private var features = BibleFeatureStore()
    @State private var path: [BibleRoute] = []
    @State private var last: BibleLastRead?

    var body: some View {
        NavigationStack(path: $path) {
            BibleIndexView(model: model, features: features, last: last)
                .navigationDestination(for: BibleRoute.self) { route in
                    destination(route)
                }
        }
        .environmentObject(model)
        .environmentObject(features)
        .environment(\.bibleNav, BibleNavigator(go: go, canOpenOutside: openPath != nil))
        .task {
            if model.shelves.isEmpty { await model.load() }
            await features.refresh()
        }
        .onAppear {
            last = BiblePrefs.lastRead()
            consumeIncoming()
        }
        .onChange(of: path) { _ in last = BiblePrefs.lastRead() }
        .onChange(of: incoming.wrappedValue) { _ in consumeIncoming() }
    }

    @ViewBuilder private func destination(_ route: BibleRoute) -> some View {
        switch route {
        case .book(let id): ChaptersView(bookId: id)
        case .chapter(let ref): ChapterView(start: ref)
        case .marks: BibleMarksView()
        case .plan: BiblePlanScreen()
        case .topics: BibleTopicsView()
        case .qt(let id): BibleQtView(id: id)
        case .parallel(let e, let b, let c): BibleParallelView(editionId: e, bookId: b, chapter: c)
        }
    }

    private func consumeIncoming() {
        guard let p = incoming.wrappedValue else { return }
        incoming.wrappedValue = nil
        go(p)
    }

    private func go(_ raw: String) {
        if let stack = BibleRoute.parse(raw) {
            if stack.isEmpty { path = [] } else { path.append(contentsOf: stack) }
        } else {
            openPath?(raw)
        }
    }
}

/// 웹 app/bible/page.tsx — 제목·부제 → 이어 읽기 → 오늘의 해설 동영상 → QT → 통독 계획 → 내 표시 → 주제 검색 → 권 찾기 → 권 목록 → 저작권
private struct BibleIndexView: View {
    @ObservedObject private var switches = AppSwitches.shared
    @ObservedObject var model: BooksModel
    @ObservedObject var features: BibleFeatureStore
    let last: BibleLastRead?
    @Environment(\.bibleNav) private var nav

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                // 「함께」 탭과 같은 머리 — 앱 그림 + 가운데 제목·가운데 부제(2026-12-27 사용자 지시)
                VStack(spacing: 4) {
                    BqBrandTitle("성경 읽기")
                    Text("성경전서 개역개정판" + (switches.isOn("narration") ? " · 스피커를 켜면 절을 읽어 드려요" : ""))
                        .font(.subheadline)
                        .foregroundStyle(Bq.muted)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity)
                OnboardingHint("bible", action: (label: "낭독 켜기", run: { BiblePrefs.narrationOn = true })).bqSwitchHidden("narration")

                // 확정안 — 「이어 읽기」가 이 화면의 대표 카드다. 진행률은 받은 권 목록의 장 수로만 센다
                if let last { BibleRecentCard(last: last, total: model.book(last.bookId)?.chapters) }
                let f = features.features
                BibleDailyVideoCard(companion: f.topicsOn
                    ? BibleQuickTile(icon: "safari", tone: .lilac, title: "상황과 주제로 말씀 찾기", action: { nav.go("/bible/topics") })
                    : nil)
                if f.contentOn {
                    BibleEntryLink(title: "검수된 QT", subtitle: "말씀의 문맥과 오늘의 적용을 읽어 보세요", icon: "book") { nav.go("/bible/qt") }
                }
                if f.readingPlanOn {
                    BibleEntryLink(title: "\(BiblePlanText.title) — 오늘 읽을 곳", icon: "calendar") { nav.go("/bible/plan") }
                }
                if f.marksOn {
                    BibleEntryLink(title: "\(BibleMarkColor.title) — 칠해 둔 절 모아 보기", icon: "highlighter") { nav.go("/bible/marks") }
                }

                if let error = model.error, model.shelves.isEmpty {
                    Text(error).foregroundStyle(Bq.amberFg)
                    if !model.loading {
                        Button("다시 시도") { Task { await model.load() } }.buttonStyle(SecondaryButtonStyle())
                    }
                }
                if model.shelves.isEmpty && model.error == nil {
                    // 안드로이드 BibleIndex — 기도하는 예수님 그림(JesusLoading, 「불러오는 중」)
                    JesusLoadingView()
                }
                if !model.shelves.isEmpty {
                    BibleBookSearchBox(books: model.allBooks)
                    ForEach(model.shelves, id: \.testament) { shelf in
                        BibleShelfGroup(shelf: shelf)
                    }
                    BibleCopyrightNotice()
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 24)
        }
        .background(Bq.page.ignoresSafeArea())
        .navigationTitle("성경")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable {
            await features.refresh(force: true)
            if model.shelves.isEmpty { await model.load() }
        }
    }
}

/// 웹 BibleRecent — 「마지막으로 읽은 곳」 + 권 장 + 진행 막대 + 이어 읽기 + 장 고르기(확정안 대표 카드)
private struct BibleRecentCard: View {
    let last: BibleLastRead
    /// 그 권의 총 장 수 — 권 목록을 아직 못 받았으면 nil 이고 진행 표시를 그리지 않는다
    let total: Int?
    @Environment(\.bibleNav) private var nav

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("마지막으로 읽은 곳").font(.subheadline.weight(.semibold)).foregroundStyle(Bq.muted)
                Spacer(minLength: 8)
                if let total, total > 0 {
                    Text("\(min(last.chapter, total)) / \(total)장").font(.subheadline).foregroundStyle(Bq.muted)
                        .accessibilityLabel("\(total)장 중 \(min(last.chapter, total))장")
                }
            }
            Text("\(last.bookName) \(last.chapter)장")
                .font(Bq.display(24, relativeTo: .title2))
                .foregroundStyle(Bq.title)
            if let total, total > 0 {
                BqProgressBar(fraction: Double(min(last.chapter, total)) / Double(total))
                    .accessibilityHidden(true)
            }
            HStack(spacing: 10) {
                BiblePill(title: "이어 읽기", selected: true) { nav.go("/bible/\(last.bookId)/\(last.chapter)") }
                    .accessibilityLabel("이어 읽기 \(last.bookName) \(last.chapter)장")
                    .bqButtonLeaf()
                Button { nav.go("/bible/\(last.bookId)") } label: {
                    Text("장 고르기").font(.body.weight(.semibold)).foregroundStyle(Bq.accentStrong)
                        .padding(.horizontal, 16).frame(minHeight: 44)
                        .background(Bq.card, in: Capsule())
                        .overlay(Capsule().stroke(Bq.line, lineWidth: 1))
                }
                .buttonStyle(.plain)
            }
            .padding(.top, 2)
        }
        .bqHeroCard()
        // 확정안 B — 대표 카드 오른쪽 아래 빈 모서리 잔가지
        .bqTwig(.bottomTrailing, size: 56, inset: 10)
    }
}

/// 권 찾기 — 후보를 누르면 이름만 입력칸에 넣고, 가는 것은 「검색」이 한다(웹 BookSearch 와 같다)
private struct BibleBookSearchBox: View {
    let books: [BibleShelfBook]
    @Environment(\.bibleNav) private var nav
    @State private var query = ""
    @State private var chosen: BibleShelfBook?
    @State private var missed = false
    @State private var listOpen = false

    private var matches: [BibleShelfBook] { BibleBookSearch.search(books, query) }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("권 찾기").font(.body.weight(.semibold)).foregroundStyle(Bq.title)
            (Text("첫 글자만 쳐도 돼요. 목록에서 권을 고른 뒤 ") + Text("검색").bold() + Text("을 누르세요."))
                .font(.subheadline)
                .foregroundColor(Bq.muted)
            HStack(alignment: .top, spacing: 8) {
                VStack(spacing: 4) {
                    HStack(spacing: 8) {
                        Image(systemName: "magnifyingglass").foregroundStyle(Bq.muted).accessibilityHidden(true)
                        TextField("예: 여, 요한, 계", text: $query)
                            .submitLabel(.search)
                            .onSubmit(submit)
                            .onChange(of: query) { _ in
                                if chosen?.nameKr != query { chosen = nil; listOpen = true }
                                missed = false
                            }
                            .accessibilityLabel("권 찾기")
                    }
                    .padding(.horizontal, 16)
                    .frame(minHeight: 48)
                    .background(Bq.card, in: Capsule())
                    .overlay(Capsule().stroke(Bq.line, lineWidth: 1))
                    if listOpen && !matches.isEmpty {
                        VStack(spacing: 0) {
                            ForEach(matches) { b in
                                Button {
                                    chosen = b
                                    query = b.nameKr
                                    listOpen = false
                                    missed = false
                                } label: {
                                    HStack {
                                        Text(b.nameKr).foregroundStyle(Bq.title)
                                        Spacer()
                                        Text("\(b.abbrev ?? "") · \(b.chapters)장").font(.subheadline).foregroundStyle(Bq.muted)
                                    }
                                    .padding(.horizontal, 16)
                                    .frame(minHeight: 44)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("찾은 권 \(b.nameKr)")
                            }
                        }
                        .padding(.vertical, 4)
                        .background(Bq.card, in: RoundedRectangle(cornerRadius: 16))
                        .overlay(RoundedRectangle(cornerRadius: 16).stroke(Bq.line, lineWidth: 1))
                    }
                }
                BiblePill(title: "검색", selected: true, action: submit)
            }
            .padding(.top, 4)
            if missed {
                Text("'\(query.trimmingCharacters(in: .whitespaces))' — 이렇게 시작하는 권이 없어요. 아래 목록에서 찾아 주세요.")
                    .font(.subheadline)
                    .foregroundStyle(Bq.muted)
            }
        }
    }

    private func submit() {
        let trimmed = query.trimmingCharacters(in: .whitespaces)
        let target = (chosen?.nameKr == trimmed ? chosen : nil) ?? matches.first
        guard let target else { missed = !trimmed.isEmpty; listOpen = false; return }
        listOpen = false
        missed = false
        nav.go("/bible/\(target.id)")
    }
}

/// 웹 BookShelfList — 「구약 39권」 + 갈래 범례 + 3칸 격자(약자 · 이름 · 장 수). 큰 글자에서는 2칸.
/// 확정안 — 권 타일은 갈래 색 옅은 바탕 + 윗줄 4 색 띠(BibleGenre)
private struct BibleShelfGroup: View {
    let shelf: BibleShelf
    @Environment(\.bibleNav) private var nav
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let cols = typeSize >= .accessibility1 ? 2 : 3
        let nt = shelf.testament != "OT"
        VStack(alignment: .leading, spacing: 12) {
            (Text(nt ? "신약" : "구약").font(Bq.display(18, relativeTo: .headline))
                + Text("  \(shelf.books.count)권").font(.body).foregroundColor(Bq.muted))
                .foregroundColor(Bq.title)
                .accessibilityAddTraits(.isHeader)
            // 갈래 범례 한 줄 — 색만으로 가르지 않게 이름을 함께 쓴다
            FlowLayout(spacing: 12, lineSpacing: 6) {
                ForEach(BibleGenre.legend(newTestament: nt), id: \.self) { g in
                    HStack(spacing: 5) {
                        RoundedRectangle(cornerRadius: 2).fill(g.tone.ink).frame(width: 9, height: 9)
                        Text(g.label(newTestament: nt)).font(.footnote).foregroundStyle(Bq.muted)
                    }
                }
            }
            .accessibilityElement(children: .combine)
            // 게으른 격자를 쓰지 않는다 — 화면 밖 권도 바로 찾을 수 있게(UI 시험 「창세기」)
            ForEach(Array(stride(from: 0, to: shelf.books.count, by: cols)), id: \.self) { start in
                HStack(spacing: 8) {
                    ForEach(start..<min(start + cols, shelf.books.count), id: \.self) { i in
                        bookCard(shelf.books[i], ordinal: shelf.books[i].order ?? ((nt ? 39 : 0) + i + 1))
                    }
                    if start + cols > shelf.books.count {
                        ForEach(0..<(start + cols - shelf.books.count), id: \.self) { _ in
                            Color.clear.frame(maxWidth: .infinity)
                        }
                    }
                }
            }
        }
    }

    private func bookCard(_ b: BibleShelfBook, ordinal: Int) -> some View {
        let tone = BibleGenre.of(ordinal).tone
        return Button { nav.go("/bible/\(b.id)") } label: {
            VStack(spacing: 2) {
                Text(b.shortName).font(Bq.display(20, relativeTo: .title3)).foregroundStyle(Bq.title)
                Text(b.nameKr).font(.subheadline).foregroundStyle(Bq.accentStrong).lineLimit(1)
                Text("\(b.chapters)장").font(.footnote).foregroundStyle(Bq.muted)
            }
            .padding(.horizontal, 8)
            .padding(.top, 12)
            .padding(.bottom, 10)
            .frame(maxWidth: .infinity, minHeight: 76)
            .background(tone.fill, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(alignment: .top) { Rectangle().fill(tone.ink).frame(height: 4) }
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(b.nameKr)
        .accessibilityValue("\(b.chapters)장")
    }
}

/// 권의 갈래 — 권 순서(1~66)로만 정한다. 안드로이드와 같은 경계·같은 색(확정안 A 절)
/// 구약: 율법서 1~5 · 역사서 6~17 · 시가서 18~22 · 선지서 23~39 / 신약: 복음서 40~43 · 역사서 44 · 서신서 45~65 · 예언서 66
enum BibleGenre: Hashable {
    case law, history, poetry, prophecy

    static func of(_ order: Int) -> BibleGenre {
        switch order {
        case ...5: return .law
        case 6...17: return .history
        case 18...22: return .poetry
        case 23...39: return .prophecy
        case 40...43: return .law
        case 44: return .history
        case 45...65: return .poetry
        default: return .prophecy
        }
    }

    static func legend(newTestament: Bool) -> [BibleGenre] { [.law, .history, .poetry, .prophecy] }

    func label(newTestament nt: Bool) -> String {
        switch self {
        case .law: return nt ? "복음서" : "율법서"
        case .history: return "역사서"
        case .poetry: return nt ? "서신서" : "시가서"
        case .prophecy: return nt ? "예언서" : "선지서"
        }
    }

    /// 율법·복음 = 세이지, 역사 = 라일락, 시가·서신 = 블러시, 선지·예언 = 새순(옅은 면 바탕)
    var tone: BqTone {
        switch self {
        case .law: return .word
        case .history: return .lilac
        case .poetry: return .bloom
        case .prophecy: return .gardenAlt
        }
    }
}

/// 장 고르기 — 「창세기 창 · 50장」 → 「읽을 장을 고르세요.」 → 최근 읽은 장 → 5칸 장 단추(최근은 진하게)
struct ChaptersView: View {
    let bookId: Int
    @EnvironmentObject private var books: BooksModel
    @Environment(\.bibleNav) private var nav

    var body: some View {
        ScrollView {
            if let book = books.book(bookId) {
                let recent = BiblePrefs.lastRead().flatMap { $0.bookId == bookId ? $0.chapter : nil }
                VStack(alignment: .leading, spacing: 8) {
                    (Text(book.nameKr).font(Bq.display(24))
                        + Text(" \(book.shortName) · \(book.chapters)장").font(.body).foregroundColor(Bq.muted))
                        .foregroundColor(Bq.title)
                        .accessibilityAddTraits(.isHeader)
                    Text("읽을 장을 고르세요.").foregroundStyle(Bq.muted)
                    if let recent {
                        HStack(spacing: 0) {
                            Text("최근 읽은 장 · ").foregroundStyle(Bq.accentStrong)
                            Button { nav.go("/bible/\(bookId)/\(recent)") } label: {
                                Text("\(book.nameKr) \(recent)장").bold().underline().foregroundStyle(Bq.accentStrong).frame(minHeight: 44)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("최근 읽은 장 \(book.nameKr) \(recent)장")
                        }
                    }
                    ForEach(Array(stride(from: 1, through: book.chapters, by: 5)), id: \.self) { start in
                        HStack(spacing: 8) {
                            ForEach(start..<(start + 5), id: \.self) { ch in
                                if ch <= book.chapters {
                                    chapterButton(book, ch, current: ch == recent)
                                } else {
                                    Color.clear.frame(maxWidth: .infinity, minHeight: 48)
                                }
                            }
                        }
                    }
                    .padding(.top, 8)
                }
                .padding(16)
            } else if let error = books.error {
                VStack(spacing: 12) {
                    Text(error).foregroundStyle(Bq.body)
                    Button("다시 시도") { Task { await books.load() } }.buttonStyle(SecondaryButtonStyle())
                }
                .padding(24)
            } else {
                JesusLoadingView()
            }
        }
        .background(Bq.page.ignoresSafeArea())
        .navigationTitle(books.book(bookId)?.nameKr ?? "")
        .task { if books.shelves.isEmpty { await books.load() } }
    }

    private func chapterButton(_ book: BibleShelfBook, _ ch: Int, current: Bool) -> some View {
        Button { nav.go("/bible/\(book.id)/\(ch)") } label: {
            Text("\(ch)")
                .font(.body.weight(.bold))
                .foregroundStyle(current ? Bq.onAccent : Bq.accentStrong)
                .frame(maxWidth: .infinity, minHeight: 48)
                .background(current ? Bq.accent : Bq.card, in: RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(Bq.line, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(book.nameKr) \(ch)장")
    }
}

// MARK: - 장 읽기

struct BibleVerseNote: Equatable {
    let verseId: Int
    let text: String
    var retry = false
}

@MainActor
final class ChapterModel: ObservableObject {
    @Published var chapter: BibleChapterView?
    @Published var error: String?
    @Published var ref: ChapterRef
    @Published var selected: Int?
    @Published var note: BibleVerseNote?
    /// 형광펜 — 절 번호(verse) → 색
    @Published var marks: [Int: String] = [:]
    @Published var markBusy = false
    /// 절 id → "sending" | "done" | "fail"
    @Published var awkward: [Int: String] = [:]
    @Published var discussFor: Int?
    @Published var discussBusy = false
    private var generation = 0

    init(ref: ChapterRef) { self.ref = ref }

    func load(marksOn: Bool) async {
        generation += 1
        let mine = generation
        error = nil
        let r = ref
        let result = await ApiClient.shared.get("/api/bible/\(r.bookId)/\(r.chapter)")
        guard mine == generation else { return }
        switch result {
        case .ok(_, let data):
            if let c = ApiClient.decode(BibleChapterView.self, data), c.book.id == r.bookId, c.chapter == r.chapter {
                chapter = c
                BiblePrefs.rememberChapter(bookId: r.bookId, bookName: c.book.nameKr, chapter: r.chapter)
                // 같은 장에 마지막 절이 남아 있으면 그 절을 골라 둔다(자동 재생은 하지 않는다)
                selected = BiblePrefs.lastVerse(bookId: r.bookId, chapter: r.chapter)
                if marksOn { await loadMarks() }
            } else {
                error = "본문을 읽지 못했어요."
            }
        case .http(let status, _):
            error = status == 503 ? "성경 본문을 새로 정리하는 중이에요. 잠시 후 다시 열어 주세요."
                : status == 404 ? "없는 장이에요." : "본문을 불러오지 못했어요. 잠시 후 다시 시도해 주세요."
        case .network(let message):
            error = message
        }
    }

    func go(_ to: ChapterRef, marksOn: Bool) async {
        ref = to
        chapter = nil
        selected = nil
        note = nil
        marks = [:]
        awkward = [:]
        discussFor = nil
        await load(marksOn: marksOn)
    }

    /// 그 장의 형광펜 — 사용자 상태라 장을 열 때마다 읽는다. 못 읽으면 칠하지 않을 뿐
    func loadMarks() async {
        let r = ref
        guard case .ok(_, let data) = await ApiClient.shared.get("/api/marks?bookId=\(r.bookId)&chapter=\(r.chapter)"),
              let m = ApiClient.decode(BibleChapterMarks.self, data), r == ref else { return }
        marks = Dictionary((m.marks ?? []).map { ($0.verse, $0.color) }, uniquingKeysWith: { a, _ in a })
    }

    func select(_ v: BibleVerse) {
        selected = v.id
        BiblePrefs.remember(bookId: ref.bookId, chapter: ref.chapter, verseId: v.id)
    }

    /// 칠하기·색 바꾸기·지우기(nil). 먼저 칠해 보이고, 실패하면 되돌리고 그 절에 알린다
    func paint(_ v: BibleVerse, _ color: String?) async {
        guard let c = chapter, !markBusy else { return }
        let before = marks[v.verse]
        markBusy = true
        marks[v.verse] = color
        let body: [String: Any] = ["bookId": c.book.id, "chapter": c.chapter, "verse": v.verse, "color": color.map { $0 as Any } ?? NSNull()]
        let r = await ApiClient.shared.bibleSendJSON("/api/marks", method: "PUT", body)
        markBusy = false
        switch r {
        case .ok: break
        case .http(_, let err):
            marks[v.verse] = before
            note = BibleVerseNote(verseId: v.id, text: err?.error ?? "표시를 저장하지 못했어요.")
        case .network:
            marks[v.verse] = before
            note = BibleVerseNote(verseId: v.id, text: "연결이 끊겼어요. 잠시 후 다시 시도해 주세요.")
        }
    }

    /// 「읽기가 어색해요」 — 보내는 중·보낸 절은 다시 보내지 않는다
    func reportAwkward(_ v: BibleVerse) async {
        guard let c = chapter, awkward[v.id] != "sending", awkward[v.id] != "done" else { return }
        awkward[v.id] = "sending"
        let body = BibleTtsAwkward.body(bookName: c.book.nameKr, bookId: c.book.id, chapter: c.chapter, verseLabel: v.labelText, verseId: v.id)
        if case .ok = await ApiClient.shared.postJSON("/api/report", body) { awkward[v.id] = "done" } else { awkward[v.id] = "fail" }
    }

    /// 리더: 이 절로 토론 열기(POST /api/group/comments kind discussion)
    func openDiscussion(_ v: BibleVerse, question: String) async -> Bool {
        let q = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !discussBusy, !q.isEmpty else { return false }
        discussBusy = true
        defer { discussBusy = false }
        // 409 NICKNAME_REQUIRED → 닉네임 확정 창, 정하면 같은 질문으로 다시 연다(NicknamePrompt.swift)
        switch await NicknameGate.send({ await ApiClient.shared.postJSON("/api/group/comments", ["kind": "discussion", "verseId": v.id, "content": q]) }) {
        case .ok:
            discussFor = nil
            note = BibleVerseNote(verseId: v.id, text: "토론을 열었어요. 모임 화면에서 조원의 답을 볼 수 있어요.")
            return true
        case .http(_, let err):
            note = BibleVerseNote(verseId: v.id, text: err?.error ?? "토론을 열지 못했어요.")
        case .network:
            note = BibleVerseNote(verseId: v.id, text: "연결이 끊겼어요. 잠시 후 다시 시도해 주세요.")
        }
        return false
    }
}

struct BibleChapterMark: Decodable, Equatable {
    let verse: Int
    let color: String
}

struct BibleChapterMarks: Decodable { var marks: [BibleChapterMark]? = nil }

struct ChapterView: View {
    @StateObject private var model: ChapterModel
    @ObservedObject private var narrator = Narrator.shared
    @ObservedObject private var switches = AppSwitches.shared
    @EnvironmentObject private var features: BibleFeatureStore
    @Environment(\.textScale) private var scale
    @Environment(\.bibleNav) private var nav
    @Environment(\.dynamicTypeSize) private var typeSize
    @AppStorage("bible.narrationOn") private var narrationOn = false
    @State private var autoNext = false
    @State private var repeats = 1
    @State private var gapSeconds = 0

    init(start: ChapterRef) { _model = StateObject(wrappedValue: ChapterModel(ref: start)) }

    private var marksOn: Bool { features.features.marksOn }
    /// 운영 스위치 「낭독 듣기」 — 끄면 소리 단추가 모두 사라지고 절을 눌러도 읽지 않는다
    private var listenOn: Bool { switches.isOn("narration") }
    private var mine: Bool { model.chapter?.verses.contains { $0.id == narrator.current } ?? false }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                // 「번역본 나란히 읽기」 칸은 LazyVStack 밖 — 안에 두면 스크롤해 화면 밖으로 나갔다 올 때마다 onDisappear→hide·.task 로 목록을 다시 받았다(R1-08)
                VStack(alignment: .leading, spacing: 6) {
                    Color.clear.frame(height: 1).id("top")
                    if let c = model.chapter {
                        BibleEditionChoices(bookId: c.book.id, chapter: c.chapter)
                    }
                LazyVStack(alignment: .leading, spacing: 6) {
                    if let c = model.chapter {
                        if features.features.listeningOn, listenOn { listeningCard(c) }
                        ForEach(c.verses) { v in
                            BibleVerseRow(verse: v, chapter: c, model: model, narrator: narrator, narrationOn: narrationOn && listenOn, listenOn: listenOn,
                                          marksOn: marksOn, leader: features.leader && switches.isOn("groupPosts"),
                                          bodySize: scale.bodySize, onTap: { tap(v, c) }, onListen: { listen(from: v.id, c, continuing: true) })
                                .id(v.id)
                        }
                        if let h = c.endHeading, !h.isEmpty {
                            Text(h).font(Bq.display(19, relativeTo: .headline)).foregroundStyle(Bq.title).padding(.vertical, 12)
                        }
                        // 장 읽기만 낭독 고지까지 세 줄(안드로이드 BibleScreens.kt CopyrightFooter())
                        CopyrightFooter(narration: true)
                    } else if let error = model.error {
                        Text(error).foregroundStyle(Bq.amberFg)
                        Button("다시 시도") { Task { await model.load(marksOn: marksOn) } }.buttonStyle(SecondaryButtonStyle())
                    } else {
                        JesusLoadingView()
                    }
                }
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 24)
            }
            .safeAreaInset(edge: .top, spacing: 0) { readerBar }
            .onChange(of: model.chapter?.verses.first?.id) { _ in
                if let id = model.selected { DispatchQueue.main.async { withAnimation { proxy.scrollTo(id, anchor: .top) } } }
                else { proxy.scrollTo("top") }
            }
            .onChange(of: model.ref) { _ in proxy.scrollTo("top") }
        }
        .background(Bq.page.ignoresSafeArea())
        .navigationTitle(model.chapter.map { "\($0.book.nameKr) \($0.chapter)장" } ?? "")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if listenOn, let c = model.chapter, c.verses.contains(where: { $0.speakable }) {
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        if mine { narrator.toggle() } else { listenFromSelected(c) }
                    } label: {
                        Image(systemName: mine && narrator.playing ? "pause.circle.fill" : "play.circle.fill")
                    }
                    .accessibilityLabel(mine && narrator.playing ? "낭독 멈추기" : "이 장 듣기")
                    .accessibilityIdentifier("bible.listen")
                }
            }
        }
        .onChange(of: model.ref) { _ in narrator.stop() }
        .onChange(of: features.features.marksOn) { on in if on { Task { await model.loadMarks() } } }
        .onChange(of: narrator.finishedAt) { id in
            if let id, let c = model.chapter, c.verses.contains(where: { $0.id == id }) {
                model.note = BibleVerseNote(verseId: id, text: "\(c.chapter)장을 다 들었어요.")
            }
        }
        .onChange(of: narrator.sleptAt) { id in
            if let id { model.note = BibleVerseNote(verseId: id, text: "취침 타이머가 끝나 낭독을 멈췄어요.") }
        }
        .onChange(of: narrator.failedVerse) { id in
            if let id, let msg = narrator.error { model.note = BibleVerseNote(verseId: id, text: msg, retry: true) }
        }
        .onDisappear { if mine { narrator.stop() } }
        .task {
            // 본문을 스위치 뒤에 세우지 않는다 — 함께 보낸다(12-15 반응 시간). 형광펜 스위치가 늦게 켜지면 위 onChange(marksOn) 가 형광펜을 읽는다
            async let f: Void = features.refresh()
            if model.chapter == nil { await model.load(marksOn: marksOn) }
            await f
        }
    }

    // MARK: 고정 바 — ① 이전 장 · 제목 · 다음 장 ② 이어 듣기 · 정지 ③ 안내 · 스피커

    private var readerBar: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 4) {
                navButton(big ? "‹" : "‹ 이전 장", label: "이전 장", target: model.chapter?.prev)
                Spacer(minLength: 0)
                if let c = model.chapter {
                    Button { nav.go("/bible/\(c.book.id)") } label: {
                        Text(c.book.nameKr).font(Bq.display(18, relativeTo: .headline)).underline().lineLimit(1).foregroundStyle(Bq.title)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(c.book.nameKr) 장 목록")
                    Text(" \(c.chapter)장").font(Bq.display(18, relativeTo: .headline)).foregroundStyle(Bq.title).fixedSize()
                    Text(" / \(c.chapterCount)").font(.body.weight(.medium)).foregroundStyle(Bq.muted).fixedSize()
                }
                Spacer(minLength: 0)
                navButton(big ? "›" : "다음 장 ›", label: "다음 장", target: model.chapter?.next)
            }
            if listenOn {
            // 줄이 모자라면 「■ 정지」가 다음 줄로 내려간다(안드로이드 FlowRow SpaceBetween)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    autoNextSwitch
                    Spacer(minLength: 0)
                    stopPill
                }
                VStack(alignment: .leading, spacing: 6) {
                    autoNextSwitch
                    stopPill
                }
            }
            HStack(spacing: 8) {
                Text(BibleReaderCopy.hint(narration: narrationOn, big: big))
                    .font(big ? .subheadline : .subheadline.weight(.semibold))
                    .foregroundStyle(Bq.title)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button {
                    narrationOn.toggle()
                    if !narrationOn { autoNext = false; if mine { narrator.stop() } }
                } label: {
                    Image(systemName: narrationOn ? "speaker.wave.2.fill" : "speaker.slash")
                        .font(.title3)
                        .frame(width: 44, height: 44)
                        .foregroundStyle(narrationOn ? Bq.onAccent : Bq.accentStrong)
                        .background(narrationOn ? Bq.accent : Bq.card, in: Circle())
                        .overlay(Circle().stroke(narrationOn ? Bq.accent : Bq.line, lineWidth: 1))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(narrationOn ? "암송 나레이션 끄기" : "암송 나레이션 켜기")
            }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(Bq.page.opacity(0.97))
        .overlay(Rectangle().fill(Bq.line.opacity(0.7)).frame(height: 1), alignment: .bottom)
    }

    /// 이어 듣기 스위치 — 큰 글자에서는 「이어 듣기」만(안드로이드 AutoNextSwitch short)
    private var autoNextSwitch: some View {
        Button { autoNext.toggle() } label: {
            HStack(spacing: 8) {
                Capsule().fill(autoNext ? Color.white.opacity(0.4) : Bq.line)
                    .frame(width: 28, height: 16)
                    .overlay(Circle().fill(Color.white).frame(width: 12, height: 12).padding(2), alignment: autoNext ? .trailing : .leading)
                Text(BibleReaderCopy.autoNext(on: autoNext, short: big)).font(.body.weight(.semibold)).lineLimit(1)
            }
            .padding(.horizontal, 16)
            .frame(minHeight: 44)
            .foregroundStyle(autoNext ? Bq.onAccent : Bq.accentStrong)
            .background(autoNext ? Bq.accent : Bq.card, in: Capsule())
            .overlay(Capsule().stroke(Bq.line, lineWidth: autoNext ? 0 : 1))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("이어 듣기")
        .accessibilityValue(autoNext ? "켜짐" : "꺼짐")
    }

    private var stopPill: some View {
        BiblePill(title: "■ 정지", enabled: mine) { narrator.stop() }
            .accessibilityLabel("정지")
    }

    /// 큰 글자(접근성 크기) — 이전/다음 장을 ‹ › 로 줄이고 안내를 짧게(안드로이드 BqFontScale.large, 11-20 딥다이브 2번)
    private var big: Bool { typeSize >= .xxLarge } // 12-26 검수: xxLarge·xxxLarge 에서도 첫 줄이 줄 폭을 넘는다

    private func navButton(_ text: String, label: String, target: ChapterRef?) -> some View {
        Button {
            if let t = target { Task { await model.go(t, marksOn: marksOn) } }
        } label: {
            Text(text).font(.body.weight(.semibold)).padding(.horizontal, 8).frame(minHeight: 44)
        }
        .buttonStyle(.plain)
        .foregroundStyle(Bq.accentStrong)
        .opacity(target == nil ? 0.4 : 1)
        .disabled(target == nil)
        .accessibilityLabel(label)
    }

    // MARK: 듣기 학습 카드(FEATURE_LISTENING)

    private func listeningCard(_ c: BibleChapterView) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            picker("한 절 반복", BibleListening.repeats.map { ($0, "\($0)회") }, $repeats)
            picker("따라 말할 시간", BibleListening.gaps.map { ($0, "\($0)초") }, $gapSeconds)
            HStack(spacing: 8) {
                Text("취침 타이머").foregroundStyle(Bq.body)
                Menu {
                    ForEach(BibleListening.sleep, id: \.self) { m in
                        Button(m > 0 ? "\(m)분 뒤 종료" : "꺼짐") { narrator.setSleep(minutes: m) }
                    }
                } label: {
                    menuLabel(narrator.sleepMinutes > 0 ? "\(narrator.sleepMinutes)분 뒤 종료" : "꺼짐")
                }
                .accessibilityLabel("취침 타이머 \(narrator.sleepMinutes > 0 ? "\(narrator.sleepMinutes)분 뒤 종료" : "꺼짐")")
            }
            Button { listenFromSelected(c) } label: {
                Text("▶ 선택한 절부터 듣기").font(.headline).padding(.horizontal, 20).frame(minHeight: 44)
                    .foregroundStyle(Bq.onAccent).background(Bq.accent, in: RoundedRectangle(cornerRadius: 12))
            }
            .buttonStyle(.plain)
            Text(BibleListening.status(gap: mine && narrator.inGap, playing: mine && narrator.playing, round: narrator.round,
                                       repeats: narrator.repeats, sleepLabel: narrator.sleepAt.map(Self.sleepLabel)))
                .foregroundStyle(Bq.body)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(Bq.line, lineWidth: 1))
        .padding(.horizontal, 4)
        .padding(.vertical, 8)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("듣기 학습 설정")
    }

    private static func sleepLabel(_ d: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "ko_KR")
        f.dateFormat = "a hh:mm"
        return f.string(from: d)
    }

    private func picker(_ label: String, _ options: [(Int, String)], _ value: Binding<Int>) -> some View {
        HStack(spacing: 8) {
            Text(label).foregroundStyle(Bq.body)
            Menu {
                ForEach(Array(options.enumerated()), id: \.offset) { item in
                    Button(item.element.1) { narrator.stop(); value.wrappedValue = item.element.0 }
                }
            } label: {
                menuLabel(options.first { $0.0 == value.wrappedValue }?.1 ?? "")
            }
            .accessibilityLabel("\(label) \(options.first { $0.0 == value.wrappedValue }?.1 ?? "")")
        }
    }

    private func menuLabel(_ text: String) -> some View {
        HStack(spacing: 6) {
            Text(text).foregroundStyle(Bq.body)
            Text("▾").font(.caption).foregroundStyle(Bq.muted)
        }
        .padding(.horizontal, 12)
        .frame(minHeight: 44)
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Bq.line, lineWidth: 1))
    }

    // MARK: 낭독

    /// 절을 누르면 — 듣는 중인 절을 다시 누르면 정지, 아니면 고르고 소리가 켜져 있으면 읽는다
    private func tap(_ v: BibleVerse, _ c: BibleChapterView) {
        if narrator.current == v.id { narrator.stop(); return }
        model.select(v)
        model.note = nil
        guard narrationOn, listenOn else { return }
        if !v.speakable {
            if autoNext { listen(from: v.id, c, continuing: true) }
            else { model.note = BibleVerseNote(verseId: v.id, text: "이 절은 원문에 본문이 없어 음성이 없어요.") }
            return
        }
        listen(from: v.id, c, continuing: autoNext)
    }

    /// 「▶ 선택한 절부터 듣기」·툴바 「이 장 듣기」 — 고른 절(없으면 첫 소리 있는 절)부터 장 끝까지. 낭독을 켠다
    private func listenFromSelected(_ c: BibleChapterView) {
        if !narrationOn { narrationOn = true }
        let start = c.verses.first { $0.id == model.selected && $0.speakable } ?? c.verses.first { $0.speakable }
        guard let start else { return }
        autoNext = true
        listen(from: start.id, c, continuing: true)
    }

    /// [id] 절부터 읽는다. continuing 이면 소리 없는 절을 건너뛰며 장 끝까지, 아니면 그 절만.
    private func listen(from id: Int, _ c: BibleChapterView, continuing: Bool) {
        guard listenOn, let startIndex = c.verses.firstIndex(where: { $0.id == id }) else { return }
        let tail = c.verses[startIndex...].filter { $0.speakable }
        let list = continuing ? Array(tail) : Array(tail.prefix(1).filter { $0.id == id })
        guard let first = list.first else { return }
        if let v = c.verses.first(where: { $0.id == first.id }) { model.select(v) }
        model.note = nil
        let opts = Narrator.Options(repeats: features.features.listeningOn ? repeats : 1,
                                    gapSeconds: features.features.listeningOn ? gapSeconds : 0, speed: 0.9)
        narrator.play(verses: list.map { ($0.id, TTSPath.bible($0.id)) }, title: "\(c.book.nameKr) \(c.chapter)장", options: opts)
    }
}

/// 절 한 줄 — 소제목 → 번호·본문 → (고른 절) 외우기·묵상 링크·형광펜 → 토론·정지·어색해요 → 안내 → 각주
private struct BibleVerseRow: View {
    let verse: BibleVerse
    let chapter: BibleChapterView
    @ObservedObject var model: ChapterModel
    @ObservedObject var narrator: Narrator
    let narrationOn: Bool
    let listenOn: Bool
    let marksOn: Bool
    let leader: Bool
    let bodySize: CGFloat
    let onTap: () -> Void
    let onListen: () -> Void
    @Environment(\.bibleNav) private var nav
    @State private var footnotesOpen = false
    @State private var question = ""
    /// 구절 카드(말씀 순환 2-1) — 「이 구절 더 보기」
    @State private var card: VerseCardTarget?

    private var v: BibleVerse { verse }
    private var selected: Bool { model.selected == v.id }
    /// 안드로이드 VerseRow — 듣는 중 · 불러오는 중 · 따라 말해 보세요(멈춤은 표시하지 않는다)
    private var status: String? {
        BibleReaderCopy.verseStatus(isCurrent: narrator.current == v.id, loading: narrator.loading,
                                    inGap: narrator.inGap, playing: narrator.playing)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let h = v.heading, !h.isEmpty {
                Text(h)
                    .font(Bq.display(19, relativeTo: .headline))
                    .foregroundStyle(Bq.title)
                    .padding(.top, 14)
                    .accessibilityAddTraits(.isHeader)
            }
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(v.labelText)
                    .font(.system(size: max(bodySize - 2, 13), weight: .bold))
                    .foregroundStyle(Bq.muted)
                    .frame(minWidth: 26, alignment: .trailing)
                Text(v.text)
                    .font(.system(size: bodySize))
                    .foregroundStyle(Bq.body)
                    .lineSpacing(6)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.vertical, 8)
            .padding(.horizontal, 6)
            .background(rowBackground, in: RoundedRectangle(cornerRadius: 12))
            .contentShape(Rectangle())
            .onTapGesture(perform: onTap)
            .onLongPressGesture(perform: onListen)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
            .accessibilityValue(status ?? model.marks[v.verse].map { "\(BibleMarkColor.label($0)) 표시" } ?? "")
            .accessibilityAction(.default, onTap)
            .accessibilityActions { if listenOn { Button("여기부터 듣기", action: onListen) } }

            if selected && v.narratable == true { actions }
            menuLine
            if let note = model.note, note.verseId == v.id {
                VStack(alignment: .leading, spacing: 4) {
                    Text(note.text).foregroundStyle(Bq.amberFg)
                    if note.retry, listenOn {
                        Button("다시 듣기", action: onListen).buttonStyle(SecondaryButtonStyle())
                    }
                }
                .padding(.leading, 10)
            }
            if let notes = v.footnotes, !notes.isEmpty {
                Button { footnotesOpen.toggle() } label: {
                    Text("각주 \(notes.count)" + (footnotesOpen ? " ▲" : " ▼")).foregroundStyle(Bq.accentStrong).frame(minHeight: 44)
                }
                .buttonStyle(.plain)
                .padding(.leading, 10)
                if footnotesOpen {
                    ForEach(notes, id: \.self) { f in
                        Text("\(f.marker) \(f.text)").font(.footnote).foregroundStyle(Bq.body).padding(.leading, 16)
                    }
                }
            }
        }
        .sheet(item: $card) { t in
            VerseCardSheet(target: t, memorize: { v in nav.go("/?verse=\(v)") }, close: { card = nil })
        }
    }

    private func openCard() {
        let c = chapter
        card = VerseCardTarget(verseId: v.id, reference: "\(c.book.nameKr) \(c.chapter):\(v.labelText)", text: v.text)
    }

    private var rowBackground: Color {
        if selected { return Bq.softPanel }
        if let c = model.marks[v.verse] { return BibleMarkColor.row(c) }
        return .clear
    }

    @ViewBuilder private var actions: some View {
        // 말씀 순환 2-1(2026-12-01, 안드로이드 BibleScreens.kt VerseRow): 「이 구절 더 보기」 → 「🎬 쇼츠로 보기」 둘뿐이다.
        // 외우기·묵상·선물은 구절 카드 안에 있다. 쇼츠는 그 절부터(/shorts?start=), 밖으로 열 수 없는 자리에서는 두지 않는다
        // 한 줄(안드로이드 FlowRow 가로 16)에 안 들어가면(큰 글자) 세로로 — 글자가 잘리지 않게
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: 16) { verseLinks }
            VStack(alignment: .leading, spacing: 0) { verseLinks }
        }
        .padding(.leading, 4)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(v.labelText)절로 할 수 있는 일")
        if marksOn {
            HStack(spacing: 0) {
                Text("🖍")
                ForEach(BibleMarkColor.all, id: \.self) { c in
                    let on = model.marks[v.verse] == c
                    Button { Task { await model.paint(v, on ? nil : c) } } label: {
                        Circle().fill(BibleMarkColor.dot(c)).frame(width: 28, height: 28)
                            .overlay(Circle().stroke(on ? Bq.accentStrong : Color.clear, lineWidth: 2))
                            .frame(width: 44, height: 44)
                    }
                    .buttonStyle(.plain)
                    .disabled(model.markBusy)
                    .accessibilityLabel("\(BibleMarkColor.label(c))으로 표시")
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
                if model.marks[v.verse] != nil {
                    BibleTextLink(title: BibleMarkColor.clear) { Task { await model.paint(v, nil) } }
                }
            }
            .padding(.leading, 4)
            .accessibilityElement(children: .contain)
            .accessibilityLabel("\(v.labelText)절 형광펜")
        }
    }

    @ViewBuilder private var verseLinks: some View {
        ForEach(Array(BibleVerseActions.row(verseId: v.id, shorts: nav.canOpenOutside).enumerated()), id: \.offset) { item in
            switch item.element.link {
            case .card:
                BibleTextLink(title: item.element.title, strong: true) { openCard() }
                    .accessibilityIdentifier("versecard.more")
            case .open(let path):
                BibleTextLink(title: item.element.title, strong: true) { nav.go(path) }
                    .accessibilityIdentifier("verse.shorts")
            }
        }
    }

    /// 리더의 「💬 이 절로 토론 열기」 · 「■ 정지」 · 상태 · 「🔈 읽기가 어색해요」(들은 절에만)
    @ViewBuilder private var menuLine: some View {
        let active = status != nil
        let canReport = narrationOn && narrator.heard == v.id && (selected || narrator.current == v.id)
        if (selected && leader) || active || canReport {
            VStack(alignment: .leading, spacing: 6) {
                if selected && leader && model.discussFor == v.id { discussForm }
                HStack(spacing: 12) {
                    if selected && leader && model.discussFor != v.id {
                        Button { model.discussFor = v.id } label: {
                            Text("💬 이 절로 토론 열기").font(.body.weight(.semibold)).frame(minHeight: 44)
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(Bq.accentStrong)
                    }
                    if active {
                        Button { narrator.stop() } label: {
                            Text("■ 정지").font(.body.weight(.semibold)).padding(.horizontal, 12).frame(minHeight: 44)
                                .overlay(Capsule().stroke(Bq.line, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(Bq.accentStrong)
                        .accessibilityLabel("\(v.labelText)절 듣기 정지")
                    }
                    if let status { Text(status).font(.footnote).foregroundStyle(Bq.accent) }
                    if canReport {
                        if model.awkward[v.id] == "done" {
                            Text("✓ 알려 주셔서 고마워요").font(.footnote.weight(.semibold)).foregroundStyle(Bq.accent)
                        } else {
                            Button { Task { await model.reportAwkward(v) } } label: {
                                Text(model.awkward[v.id] == "fail" ? "다시 보내기 · 읽기 어색해요" : "🔈 읽기가 어색해요")
                                    .underline().foregroundStyle(Bq.muted).frame(minHeight: 44)
                            }
                            .buttonStyle(.plain)
                            .disabled(model.awkward[v.id] == "sending")
                            .accessibilityLabel("\(v.labelText)절 읽기가 어색하다고 알리기")
                        }
                    }
                }
            }
            .padding(.leading, 10)
        }
    }

    private var discussForm: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("리더의 질문 · 120자까지").font(.body.weight(.semibold)).foregroundStyle(Bq.title)
            TextField("예: 이 절에서 하나님은 어떤 분으로 보이나요", text: $question)
                .onChange(of: question) { q in if q.count > 120 { question = String(q.prefix(120)) } }
                .padding(10)
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(Bq.line, lineWidth: 1))
                .disabled(model.discussBusy)
            HStack {
                Button("닫기") { model.discussFor = nil }.foregroundStyle(Bq.accentStrong).frame(minHeight: 44)
                Spacer()
                Button(model.discussBusy ? "여는 중…" : "토론 열기") {
                    Task { if await model.openDiscussion(v, question: question) { question = "" } }
                }
                .buttonStyle(PrimaryButtonStyle())
                .frame(maxWidth: 160)
                .disabled(model.discussBusy || question.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(12)
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(Bq.line, lineWidth: 1))
    }
}
