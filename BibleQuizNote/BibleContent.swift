import SwiftUI

// 검수된 QT(/bible/qt)와 번역본 나란히 읽기(/bible/parallel) — 안드로이드 NativeContent.kt·NativeContentScreen.kt·NativeEditionPicker.kt 와 같다.
// 권리가 걸린 본문이라 저장하지 않는다 — 화면이 가려지면 지우고, 다시 보이면 새로 받는다(늦게 온 답은 버린다).

// MARK: - 응답

struct BibleQtPayload: Decodable, Equatable {
    let passage: String
    let context: String
    let explanation: String
    let questions: [String]
    let prayer: String
}

struct BibleQtSource: Decodable, Equatable {
    let label: String
    var url: String? = nil
}

struct BibleQt: Decodable, Equatable {
    let id: String
    var version: Int? = nil
    var dateKst: String? = nil
    var isLatestFallback: Bool? = nil
    let title: String
    var summary: String? = nil
    var authorName: String? = nil
    var reviewerName: String? = nil
    var reviewedAt: String? = nil
    var sources: [BibleQtSource]? = nil
    var fullAccess: Bool? = nil
    var payload: BibleQtPayload? = nil
}

struct BibleQtReply: Decodable { var qt: BibleQt? = nil }

struct BibleParallelCanonical: Decodable, Equatable, Identifiable {
    let id: Int
    let verse: Int
    var verseEnd: Int? = nil
    let text: String
}

struct BibleParallelPassage: Decodable, Equatable {
    let verseStart: Int
    let verseEnd: Int
    let text: String
}

struct BibleParallel: Decodable, Equatable {
    let editionId: String
    let translation: String
    let copyrightNotice: String
    let passages: [BibleParallelPassage]
    let canonical: [BibleParallelCanonical]
}

struct BibleLicensedEdition: Decodable, Equatable, Identifiable {
    let id: String
    let translation: String
    var label: String? = nil
}

struct BibleLicensedEditionReply: Decodable {
    let bookId: Int
    let chapter: Int
    let editions: [BibleLicensedEdition]
}

struct BibleParallelRow: Identifiable, Equatable {
    let canonical: BibleParallelCanonical
    let passages: [BibleParallelPassage]
    var id: Int { canonical.id }
}

/// 안드로이드 NativeContentRules — 주소 검사·구간 겹침 정렬·보일 수 있는가
enum BibleContentRules {
    static func qtPath(_ id: String?) -> String? {
        guard let id else { return "/api/content/qt/today" }
        let uuid = "^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$"
        return id.range(of: uuid, options: .regularExpression) != nil ? "/api/content/qt/\(id)" : nil
    }

    static func parallelPath(editionId: String, bookId: Int, chapter: Int) -> String? {
        guard !editionId.isEmpty, editionId.count <= 100, (1...66).contains(bookId), (1...150).contains(chapter) else { return nil }
        return "/api/bible/parallel?editionId=\(ApiClient.bibleQuery(editionId))&bookId=\(bookId)&chapter=\(chapter)"
    }

    /// lib/parallel-policy.ts 와 같은 구간 겹침 규칙(합절 포함)
    static func align(_ canonical: [BibleParallelCanonical], _ passages: [BibleParallelPassage]) -> [BibleParallelRow] {
        canonical.map { v in
            BibleParallelRow(canonical: v, passages: passages.filter { $0.verseStart <= (v.verseEnd ?? v.verse) && $0.verseEnd >= v.verse })
        }
    }

    static func canShow(_ p: BibleParallel, requested: String) -> Bool {
        p.editionId == requested && !p.copyrightNotice.trimmingCharacters(in: .whitespaces).isEmpty
            && !p.translation.trimmingCharacters(in: .whitespaces).isEmpty && !p.canonical.isEmpty
            && p.canonical.allSatisfy { $0.verse > 0 && ($0.verseEnd ?? $0.verse) >= $0.verse }
            && p.passages.allSatisfy { $0.verseStart > 0 && $0.verseEnd >= $0.verseStart }
    }

    static func validEditions(_ r: BibleLicensedEditionReply, bookId: Int, chapter: Int) -> Bool {
        r.bookId == bookId && r.chapter == chapter
            && r.editions.allSatisfy { !$0.id.isEmpty && $0.id.count <= 100 && !$0.translation.trimmingCharacters(in: .whitespaces).isEmpty }
            && Set(r.editions.map { $0.id }).count == r.editions.count
    }

    /// 번역본 고르기 앞의 서버 스위치 판정 — 안드로이드 NativeEditionPicker.show: 스위치를 못 읽으면 숨기지 않고 「확인하지 못했어요」
    enum EditionGate: Equatable { case unknown, off, on }

    static func editionGate(loaded: Bool, failed: Bool, parallel: Bool) -> EditionGate {
        if !loaded || failed { return .unknown }
        return parallel ? .on : .off
    }

    static let editionUnknown = "번역본 이용 가능 여부를 확인하지 못했어요."
    static let editionLoadFailed = "번역본 목록을 불러오지 못했어요. 연결을 확인하고 다시 시도해 주세요."

    static func validSource(_ raw: String) -> URL? {
        guard let u = URL(string: raw), let scheme = u.scheme, ["https", "http"].contains(scheme),
              let host = u.host, !host.isEmpty, u.user == nil else { return nil }
        return u
    }
}

// MARK: - QT

enum BibleQtCopy {
    /// 잠긴 QT 자리 — 안드로이드 NativeContentScreen.kt 와 같은 문장, 구독 단추 없음
    static let locked = "전체 QT는 베이직에서 읽을 수 있어요."
}

@MainActor
final class BibleQtModel: ObservableObject {
    @Published var loading = false
    @Published var qt: BibleQt?
    @Published var loaded = false
    @Published var error: String?
    private var generation = 0
    let id: String?

    init(id: String?) { self.id = id }

    func hide() {
        generation += 1
        loading = false
        qt = nil
        loaded = false
        error = nil
    }

    func load() async {
        hide()
        let mine = generation
        guard let path = BibleContentRules.qtPath(id) else { error = "QT 주소를 확인해 주세요."; return }
        loading = true
        let r = await ApiClient.shared.get(path)
        guard mine == generation else { return }
        loading = false
        switch r {
        case .ok(_, let data):
            guard let reply = ApiClient.decode(BibleQtReply.self, data) else {
                error = "QT를 불러오지 못했어요. 연결을 확인한 뒤 다시 시도해 주세요."
                return
            }
            // 권한은 서버가 정한다 — 요약만 주는 답에 실수로 실린 본문은 무시한다
            var q = reply.qt
            if q?.fullAccess != true { q?.payload = nil }
            if let q, q.id.isEmpty || (id != nil && q.id != id) {
                error = "QT를 확인하지 못했어요. 다시 시도해 주세요."
            } else {
                qt = q
                loaded = true
            }
        case .http(let status, _):
            error = status == 404 ? "지금은 이 QT를 읽을 수 없어요. 성경 읽기를 이용해 주세요."
                : status == 401 ? "로그인 상태를 확인한 뒤 다시 열어 주세요."
                : "QT를 불러오지 못했어요. 연결을 확인한 뒤 다시 시도해 주세요."
        case .network:
            error = "QT를 불러오지 못했어요. 연결을 확인한 뒤 다시 시도해 주세요."
        }
    }
}

/// 권리 본문 화면 공통 — 보이면 새로 받고, 앱이 뒤로 가거나 화면을 떠나면 지운다
private struct BibleRightsLifecycle: ViewModifier {
    let load: () async -> Void
    let hide: () -> Void
    @Environment(\.scenePhase) private var phase

    func body(content: Content) -> some View {
        content
            .task { await load() }
            .onDisappear(perform: hide)
            .onChange(of: phase) { p in
                if p == .active { Task { await load() } } else if p == .background { hide() }
            }
    }
}

struct BibleQtView: View {
    @StateObject private var model: BibleQtModel
    @Environment(\.bibleNav) private var nav
    @Environment(\.openURL) private var openURL

    init(id: String?) { _model = StateObject(wrappedValue: BibleQtModel(id: id)) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text(model.qt?.title ?? "오늘의 QT").font(Bq.display(24)).foregroundStyle(Bq.title).accessibilityAddTraits(.isHeader)
                OnboardingHint("qt")
                if model.loading {
                    Text("QT를 확인하고 있어요…").foregroundStyle(Bq.body)
                } else if let e = model.error {
                    Text(e).foregroundStyle(Bq.body)
                } else if let qt = model.qt {
                    article(qt)
                } else if model.loaded {
                    Text(bqCopy("아직 발행된 QT가 없습니다. 성경을 읽으며 오늘의 말씀을 만나 보세요.")).foregroundStyle(Bq.body)
                }
                Button("다시 확인") { Task { await model.load() } }
                    .buttonStyle(SecondaryButtonStyle())
                    .disabled(model.loading)
                BibleTextLink(title: "성경 읽기") { nav.go("/bible") }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 24)
        }
        .background(Bq.page.ignoresSafeArea())
        .navigationTitle("QT")
        .navigationBarTitleDisplayMode(.inline)
        .modifier(BibleRightsLifecycle(load: { await model.load() }, hide: { model.hide() }))
    }

    @ViewBuilder private func article(_ qt: BibleQt) -> some View {
        Text("\(qt.isLatestFallback == true ? "최근 발행 QT" : "오늘의 QT") · \(qt.dateKst ?? "")").foregroundStyle(Bq.muted)
        if let s = qt.summary { Text(s).foregroundStyle(Bq.body) }
        if let p = qt.payload {
            heading("본문")
            Text(p.passage).foregroundStyle(Bq.body)
            heading("본문의 문맥")
            Text(p.context).foregroundStyle(Bq.body)
            heading("말씀 이해하기")
            Text(p.explanation).foregroundStyle(Bq.body)
            heading("오늘의 적용")
            ForEach(Array(p.questions.enumerated()), id: \.offset) { item in
                Text("\(item.offset + 1). \(item.element)").foregroundStyle(Bq.body)
            }
            heading("짧은 기도")
            Text(p.prayer).foregroundStyle(Bq.body)
        } else {
            // 잠긴 자리는 문장 하나 — 안드로이드 NativeContentScreen.kt 와 같이 구독 단추를 두지 않는다(2026-12-19 「iOS 는 안드와 같게」)
            Text(BibleQtCopy.locked).foregroundStyle(Bq.body)
                .accessibilityIdentifier("qt.locked")
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(Bq.line, lineWidth: 1))
        }
        Divider()
        Text("작성 \(qt.authorName ?? "") · 검수 \(qt.reviewerName ?? "")").font(.footnote).foregroundStyle(Bq.muted)
        Text("검수일 \(qt.reviewedAt.map(BibleKoreanDate.label).flatMap { $0.isEmpty ? nil : $0 } ?? "-") · 원고 버전 \(qt.version ?? 0)")
            .font(.footnote).foregroundStyle(Bq.muted)
        heading("출처")
        ForEach(Array((qt.sources ?? []).enumerated()), id: \.offset) { item in
            if let raw = item.element.url, let url = BibleContentRules.validSource(raw) {
                BibleTextLink(title: "• \(item.element.label)") { openURL(url) }
            } else {
                Text("• \(item.element.label)").foregroundStyle(Bq.body)
            }
        }
        CopyrightFooter()
    }

    private func heading(_ t: String) -> some View {
        Text(t).font(.headline).foregroundStyle(Bq.title).padding(.top, 4).accessibilityAddTraits(.isHeader)
    }
}

// MARK: - 번역본 나란히 읽기

@MainActor
final class BibleParallelModel: ObservableObject {
    @Published var loading = false
    @Published var value: BibleParallel?
    @Published var error: String?
    private var generation = 0
    let editionId: String
    let bookId: Int
    let chapter: Int

    init(editionId: String, bookId: Int, chapter: Int) {
        self.editionId = editionId
        self.bookId = bookId
        self.chapter = chapter
    }

    func hide() {
        generation += 1
        loading = false
        value = nil
        error = nil
    }

    func load() async {
        hide()
        let mine = generation
        guard let path = BibleContentRules.parallelPath(editionId: editionId, bookId: bookId, chapter: chapter) else {
            error = "본문을 확인해 주세요."
            return
        }
        loading = true
        let r = await ApiClient.shared.get(path)
        guard mine == generation else { return }
        loading = false
        switch r {
        case .ok(_, let data):
            if let v = ApiClient.decode(BibleParallel.self, data), BibleContentRules.canShow(v, requested: editionId) { value = v }
            else { error = "대조 본문을 불러오지 못했어요. 연결을 확인한 뒤 다시 시도해 주세요." }
        case .http(let status, let err):
            if status == 404 { error = err?.error ?? "현재 표시할 수 없는 번역본이에요." }
            else if [400, 401, 403].contains(status) { error = err?.error ?? "본문 이용 권한을 확인해 주세요." }
            else { error = "대조 본문을 불러오지 못했어요. 연결을 확인한 뒤 다시 시도해 주세요." }
        case .network:
            error = "대조 본문을 불러오지 못했어요. 연결을 확인한 뒤 다시 시도해 주세요."
        }
    }
}

struct BibleParallelView: View {
    @StateObject private var model: BibleParallelModel
    @Environment(\.bibleNav) private var nav

    init(editionId: String, bookId: Int, chapter: Int) {
        _model = StateObject(wrappedValue: BibleParallelModel(editionId: editionId, bookId: bookId, chapter: chapter))
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 16) {
                BibleTextLink(title: "성경 읽기로") { nav.go("/bible/\(model.bookId)/\(model.chapter)") }
                Text("번역본 나란히 읽기").font(Bq.display(24)).foregroundStyle(Bq.title).accessibilityAddTraits(.isHeader)
                OnboardingHint("parallel")
                if model.loading { Text("본문 이용 권한을 확인하고 있어요…").foregroundStyle(Bq.body) }
                if let e = model.error { Text(e).foregroundStyle(Bq.body) }
                Button("다시 확인") { Task { await model.load() } }
                    .buttonStyle(SecondaryButtonStyle())
                    .disabled(model.loading)
                if let v = model.value {
                    Text("번역에 따라 절의 묶음과 표현이 다를 수 있어요. 퀴즈와 암송은 성경전서 개역개정판을 기준으로 해요.")
                        .font(.footnote).foregroundStyle(Bq.muted)
                    ForEach(BibleContentRules.align(v.canonical, v.passages)) { row in
                        VStack(alignment: .leading, spacing: 10) {
                            Text("성경전서 개역개정판 · \(row.canonical.verse)절").font(.footnote.weight(.bold)).foregroundStyle(Bq.muted)
                            Text(row.canonical.text).foregroundStyle(Bq.body)
                            Text(v.translation).font(.footnote.weight(.bold)).foregroundStyle(Bq.muted)
                            if row.passages.isEmpty {
                                Text("이 절에 대응하는 본문이 수록되지 않았어요.").foregroundStyle(Bq.body)
                            } else {
                                ForEach(Array(row.passages.enumerated()), id: \.offset) { item in
                                    let p = item.element
                                    Text("\(p.verseStart == p.verseEnd ? "\(p.verseStart)" : "\(p.verseStart)–\(p.verseEnd)")절 \(p.text)").foregroundStyle(Bq.body)
                                }
                            }
                        }
                        .bqCard()
                    }
                    Text(v.copyrightNotice).font(.footnote).foregroundStyle(Bq.muted)
                    CopyrightFooter()
                }
            }
            .padding(24)
        }
        .background(Bq.page.ignoresSafeArea())
        .navigationTitle("나란히 읽기")
        .navigationBarTitleDisplayMode(.inline)
        .modifier(BibleRightsLifecycle(load: { await model.load() }, hide: { model.hide() }))
    }
}

// MARK: - 장 읽기 맨 위의 번역본 고르기(스위치 parallel 이 켜졌을 때만)

@MainActor
final class BibleEditionPickerModel: ObservableObject {
    enum Phase: Equatable { case hidden, loading, ready, error(String) }
    @Published var phase: Phase = .hidden
    @Published var editions: [BibleLicensedEdition] = []
    private var generation = 0

    func hide() {
        generation += 1
        phase = .hidden
        editions = []
    }

    /// 들어올 때마다 서버 스위치(parallel)를 새로 읽는다(30초 안 중복은 합친다) — 안드로이드 NativeEditionPicker.show 와 같다.
    /// [force] 는 「번역본 목록 다시 확인」을 누른 경우
    func show(bookId: Int, chapter: Int, force: Bool = false) async {
        hide()
        guard (1...66).contains(bookId), (1...150).contains(chapter) else { return }
        let mine = generation
        let flags = FeatureFlags.shared
        await flags.refresh(force: force)
        guard mine == generation else { return }
        switch BibleContentRules.editionGate(loaded: flags.loaded, failed: flags.failed, parallel: flags.isOn("parallel")) {
        case .unknown:
            phase = .error(BibleContentRules.editionUnknown)
            return
        case .off:
            return
        case .on:
            break
        }
        phase = .loading
        let r = await ApiClient.shared.get("/api/native/bible/parallel/editions?bookId=\(bookId)&chapter=\(chapter)")
        guard mine == generation else { return }
        switch r {
        case .http(404, _):
            phase = .hidden
        case .ok(_, let data):
            if let reply = ApiClient.decode(BibleLicensedEditionReply.self, data), BibleContentRules.validEditions(reply, bookId: bookId, chapter: chapter) {
                editions = reply.editions
                phase = .ready
            } else {
                phase = .error(BibleContentRules.editionLoadFailed)
            }
        default:
            phase = .error(BibleContentRules.editionLoadFailed)
        }
    }
}

struct BibleEditionChoices: View {
    let bookId: Int
    let chapter: Int
    @StateObject private var model = BibleEditionPickerModel()
    @Environment(\.bibleNav) private var nav

    var body: some View {
        Group {
            if model.phase != .hidden {
                VStack(alignment: .leading, spacing: 4) {
                    Text("번역본 나란히 읽기").font(.headline).foregroundStyle(Bq.title).accessibilityAddTraits(.isHeader)
                    switch model.phase {
                    case .loading:
                        Text("번역본 목록을 확인하고 있어요.").foregroundStyle(Bq.body)
                    case .error(let message):
                        Text(message).foregroundStyle(Bq.body)
                        BibleTextLink(title: "번역본 목록 다시 확인") { Task { await reload(force: true) } }
                    case .ready:
                        if model.editions.isEmpty {
                            Text(bqCopy("이 장에서 나란히 읽을 수 있는 번역본이 아직 없어요.")).foregroundStyle(Bq.body)
                        } else {
                            FlowLayout(spacing: 8, lineSpacing: 4) {
                                ForEach(model.editions) { e in
                                    BiblePill(title: "\(e.translation) 나란히 읽기") {
                                        nav.go("/bible/parallel?editionId=\(ApiClient.bibleQuery(e.id))&bookId=\(bookId)&chapter=\(chapter)")
                                    }
                                }
                            }
                        }
                    case .hidden:
                        EmptyView()
                    }
                }
                .padding(.vertical, 8)
            }
        }
        .task(id: "\(bookId)-\(chapter)") { await reload() }
        .onDisappear { model.hide() }
    }

    private func reload(force: Bool = false) async { await model.show(bookId: bookId, chapter: chapter, force: force) }
}
