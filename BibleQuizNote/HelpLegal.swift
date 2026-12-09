import SwiftUI

// 약관·개인정보·환불 정책·라이선스 — 안드로이드 NativeLegal.kt 와 같은 원문(Resources/native-legal.json).
// 그 파일은 scripts/gen-native-legal.mjs 가 웹 페이지(app/terms 등)에서 만든 산출물 mobile/android/app/src/main/assets/native-legal.json
// 을 그대로 복사한 것이다 — 고치지 말고 다시 복사한다(HelpLegalTests 가 문서 넷이 있는지 잠근다).
// 앱에 실어 두므로 연결이 없어도 읽힌다.

struct LegalRun: Decodable, Equatable {
    let text: String
    var href: String?
    var bold: Bool?
}

struct LegalBlock: Decodable, Equatable {
    let tag: String
    var id: String?
    var runs: [LegalRun]?

    var allRuns: [LegalRun] { runs ?? [] }
    var plain: String { allRuns.map(\.text).joined() }
    /// 블록 전체가 한 링크면 그 주소(홀로 선 이동 링크)
    var navigationHref: String? {
        guard let h = allRuns.first?.href, allRuns.allSatisfy({ $0.href == h }) else { return nil }
        return h
    }
}

struct LegalDocument: Decodable, Equatable { let blocks: [LegalBlock] }

struct LegalSnapshot: Decodable {
    let schema: Int
    let documents: [String: LegalDocument]
}

/// 웹 문서 페이지(app/terms 등 + components/DocIndex)의 자리 — 블록을 웹과 같은 모양 단위로 묶는다(안드로이드 LegalItem)
enum LegalItem: Equatable {
    case title(String, anchors: Set<String>)
    case lead(LegalBlock, anchors: Set<String>)
    case index(title: String, note: String?, chips: [LegalChip], anchors: Set<String>)
    case heading(LegalBlock, back: LegalBlock?, anchors: Set<String>)
    case body(LegalBlock, anchors: Set<String>)

    var anchors: Set<String> {
        switch self {
        case .title(_, let a), .lead(_, let a), .index(_, _, _, let a), .heading(_, _, let a), .body(_, let a): return a
        }
    }
}

struct LegalChip: Equatable, Hashable { let label: String; let href: String }

enum HelpLegal {
    static let indexAnchor = "doc-index"

    static func load(bundle: Bundle = .main) -> LegalSnapshot? {
        guard let url = bundle.url(forResource: "native-legal", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let snap = try? JSONDecoder().decode(LegalSnapshot.self, from: data), snap.schema == 1 else { return nil }
        return snap
    }

    static func layout(_ doc: LegalDocument) -> [LegalItem] {
        var out: [LegalItem] = []
        var pending = Set<String>()
        var i = 0
        let blocks = doc.blocks
        func take() -> Set<String> { defer { pending = [] }; return pending }
        while i < blocks.count {
            let b = blocks[i]
            if b.tag == "anchor" {
                if let id = b.id { pending.insert(id) }
                i += 1
            } else if b.tag == "h1" {
                out.append(.title(b.plain, anchors: take())); i += 1
                if i < blocks.count, blocks[i].tag == "p", !blocks[i].allRuns.contains(where: { $0.href != nil }) {
                    out.append(.lead(blocks[i], anchors: [])); i += 1
                }
            } else if pending.contains(indexAnchor), b.tag == "p" {
                let title = b.plain; i += 1
                var note: String?
                if i < blocks.count, blocks[i].tag == "p", !blocks[i].allRuns.contains(where: { $0.href != nil }) {
                    note = blocks[i].plain; i += 1
                }
                var chips: [LegalChip] = []
                while i < blocks.count, blocks[i].tag == "li", let h = blocks[i].navigationHref {
                    chips.append(LegalChip(label: blocks[i].plain, href: h)); i += 1
                }
                out.append(.index(title: title, note: note, chips: chips, anchors: take()))
            } else if ["h2", "h3", "h4"].contains(b.tag) {
                let next = i + 1 < blocks.count ? blocks[i + 1] : nil
                let back = (next?.tag == "a" && next?.navigationHref?.hasPrefix("#") == true) ? next : nil
                out.append(.heading(b, back: back, anchors: take()))
                i += back != nil ? 2 : 1
            } else {
                out.append(.body(b, anchors: take())); i += 1
            }
        }
        return out
    }

    static func position(of anchor: String, in items: [LegalItem]) -> Int? {
        items.firstIndex { $0.anchors.contains(anchor) }
    }

    /// 링크 표시용 — 본문 안 링크는 이 앱 전용 주소로 감싸 열기 동작에서 가른다
    static let linkScheme = "bqlegal"

    static func attributed(_ block: LegalBlock, links: Bool) -> AttributedString {
        var out = AttributedString()
        for run in block.allRuns {
            var part = AttributedString(run.text)
            if run.bold == true { part.inlinePresentationIntent = .stronglyEmphasized }
            if links, let h = run.href, var comps = URLComponents(string: "\(linkScheme)://go") {
                comps.queryItems = [URLQueryItem(name: "h", value: h)]
                part.link = comps.url
                part.underlineStyle = .single
            }
            out += part
        }
        return out
    }

    static func decodeLink(_ url: URL) -> String? {
        guard url.scheme == linkScheme else { return nil }
        return URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "h" }?.value
    }
}

struct HelpLegalView: View {
    let document: String
    var anchor: String?
    @State private var items: [LegalItem]?
    @State private var failed = false
    @State private var notice: String?
    @Environment(\.bqGo) private var go
    @Environment(\.openURL) private var openURL

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    if let notice {
                        Text(notice).font(.callout).foregroundStyle(Bq.amberFg).padding(.bottom, 12)
                    }
                    if failed {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("안내 문서를 열지 못했어요").font(.body)
                            // 안드로이드 NativeLegal.kt — 실패 화면의 「홈으로」
                            Button("홈으로") { go("/") }.buttonStyle(PrimaryButtonStyle())
                        }
                    } else if let items {
                        ForEach(Array(items.enumerated()), id: \.offset) { i, item in
                            row(item, proxy: proxy).id(i)
                        }
                        CopyrightFooter().padding(.top, 24)
                    } else {
                        Text("불러오는 중…").font(.body).foregroundStyle(Bq.muted)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 32)
            }
            .background(Bq.page.ignoresSafeArea())
            .environment(\.openURL, OpenURLAction { url in
                if let h = HelpLegal.decodeLink(url) { follow(h, proxy: proxy); return .handled }
                return .systemAction
            })
            .task {
                guard items == nil else { return }
                guard let doc = HelpLegal.load()?.documents[document] else { failed = true; return }
                let laid = HelpLegal.layout(doc)
                items = laid
                if let anchor, let pos = HelpLegal.position(of: anchor, in: laid) {
                    try? await Task.sleep(nanoseconds: 100_000_000)
                    proxy.scrollTo(pos, anchor: .top)
                }
            }
        }
        .navigationBarTitleDisplayMode(.inline)
    }

    private func follow(_ href: String, proxy: ScrollViewProxy) {
        if href.hasPrefix("#") {
            if let items, let pos = HelpLegal.position(of: String(href.dropFirst()), in: items) {
                withAnimation { proxy.scrollTo(pos, anchor: .top) }
            }
        } else if CommonRoute.isInternal(href) {
            go(href)
        } else if let url = URL(string: href), ["https", "http", "mailto", "tel"].contains(url.scheme ?? "") {
            // 바깥 주소는 브라우저·메일·전화 앱으로 — 앱 안 웹 화면으로 열지 않는다
            openURL(url) { ok in if !ok { notice = "링크를 열 앱을 찾지 못했어요." } }
        } else {
            notice = "이 링크를 열 수 없어요."
        }
    }

    @ViewBuilder
    private func row(_ item: LegalItem, proxy: ScrollViewProxy) -> some View {
        switch item {
        case .title(let text, _):
            Text(text).font(Bq.display(26, relativeTo: .title)).foregroundStyle(Bq.title)
                .accessibilityAddTraits(.isHeader)
        case .lead(let block, _):
            Text(HelpLegal.attributed(block, links: false)).font(.body).foregroundStyle(Bq.muted).padding(.top, 4)
        case .index(let title, let note, let chips, _):
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.body.weight(.bold)).foregroundStyle(Bq.title).accessibilityAddTraits(.isHeader)
                if let note { Text(note).font(.footnote).foregroundStyle(Bq.muted) }
                FlowLayout(spacing: 12, lineSpacing: 12) {
                    ForEach(chips, id: \.self) { chip in
                        Button { follow(chip.href, proxy: proxy) } label: {
                            Text(chip.label).font(.body).foregroundStyle(Bq.body)
                                .padding(.horizontal, 12).frame(minHeight: 44)
                                .overlay(Capsule().stroke(Bq.line, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.top, 8)
            }
            .padding(.horizontal, 16).padding(.vertical, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Bq.softPanel, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .padding(.top, 16)
        case .heading(let block, let back, _):
            HStack(alignment: .firstTextBaseline) {
                Text(HelpLegal.attributed(block, links: false)).font(Bq.display(17, relativeTo: .headline)).foregroundStyle(Bq.title)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                if let back, let h = back.navigationHref {
                    Button { follow(h, proxy: proxy) } label: {
                        Text(back.plain).font(.footnote).foregroundStyle(Bq.muted).underline().frame(minHeight: 44)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.top, 24).padding(.bottom, 8)
        case .body(let block, _):
            if let h = block.navigationHref {
                Button { follow(h, proxy: proxy) } label: {
                    Text(block.plain).font(.body).foregroundStyle(Bq.body).underline()
                        .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                }
                .buttonStyle(.plain)
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    Text(HelpLegal.attributed(block, links: true)).font(.body).foregroundStyle(Bq.body)
                        .tint(Bq.accentStrong)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.leading, block.tag == "li" ? 16 : 0)
                        .padding(.vertical, block.tag == "table-row" ? 8 : 0)
                        .padding(.bottom, 12)
                    if block.tag == "table-row" { Divider() }
                }
            }
        }
    }
}
