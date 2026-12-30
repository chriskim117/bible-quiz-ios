import SwiftUI

// 「함께」 탭 첫 화면(v2, docs/TOGETHER-V2-API.md 「화면 구성」) — 위 두 칸 「칼럼 · 후원 이야기」, 칼럼 안에 다시 「목사님 칼럼 · 성경 인물」.
// 판정이 true 인 회원에게만 RootView 가 이 화면을 하단 마지막 탭에 올린다(Together.swift). 읽기 화면은 TogetherReaders.swift.
// 색·단추는 기존 토큰(Bq.*)·공용 모양만 쓴다 — 새 색은 베타 안내 띠(TogetherBetaPalette)뿐이다.
// 글자는 글자 크기 설정(Dynamic Type)을 따르는 글꼴 이름(.body·.callout·.footnote)만 쓰고, 누를 곳은 44pt 이상이다.

// MARK: 공용 조각

/// 베타 안내 띠 — 목사님 칼럼 쪽·후원 이야기 쪽 화면 맨 위(성경 인물 화면에는 없다)
struct TogetherBetaStrip: View {
    let text: String

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Text(TogetherCopy.betaBadge)
                .font(.caption.weight(.bold))
                .foregroundStyle(TogetherBetaPalette.badgeText)
                .padding(.horizontal, 8).padding(.vertical, 3)
                .background(TogetherBetaPalette.badgeBg, in: Capsule())
                .fixedSize()
            Text(text)
                .font(.footnote)
                .foregroundStyle(TogetherBetaPalette.text)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(TogetherBetaPalette.bg, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(TogetherBetaPalette.border, lineWidth: 1))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("together.beta")
    }
}

/// 얼굴 — 서버가 준 사진(photoUrl)을 원형으로. 없거나 못 받으면 이름 첫 글자 원
struct TogetherFace: View {
    let name: String?
    let photoUrl: String?
    var size: CGFloat = 56

    var body: some View {
        Group {
            if let url = TogetherCopy.photoURL(photoUrl) {
                AsyncImage(url: url) { phase in
                    if let img = phase.image { img.resizable().scaledToFill() } else { initial } // layout-ok: 아래 Group 의 frame(size)+clipShape 가 잡는다
                }
            } else {
                initial
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .accessibilityHidden(true)
    }

    private var initial: some View {
        ZStack {
            Bq.leaf
            Text(TogetherCopy.initial(name))
                .font(.system(size: size * 0.4, weight: .bold))
                .foregroundStyle(Bq.accentStrong)
        }
    }
}

/// 사진 한 장(후원 대상·소식) — 정해진 비율로 잘라 그린다. 주소가 없으면 그리지 않는다
struct TogetherPhoto: View {
    let url: String?
    var ratio: CGFloat = 16.0 / 9.0
    /// AI 로 생성한 가상의 그림이면 표시를 얹는다
    var synthetic = false
    var badge: String? = nil

    var body: some View {
        if let u = TogetherCopy.photoURL(url) {
            Color.clear
                .aspectRatio(ratio, contentMode: .fit)
                .overlay {
                    AsyncImage(url: u) { phase in
                        if let img = phase.image { img.resizable().scaledToFill() } else { Bq.paperAlt }
                    }
                }
                .clipped()
                .overlay(alignment: .topLeading) {
                    if let badge { TogetherTag(text: badge).padding(10) }
                }
                .overlay(alignment: .bottomTrailing) {
                    if synthetic {
                        Text("AI 가상 그림")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Color.white)
                            .padding(.horizontal, 8).padding(.vertical, 3)
                            .background(Color.black.opacity(0.7), in: Capsule())
                            .padding(8)
                    }
                }
                .accessibilityHidden(true)
        }
    }
}

/// 작은 표지(분류·구절 주소) — 글자 크기 설정을 따른다
struct TogetherTag: View {
    let text: String
    var strong = false

    var body: some View {
        Text(text)
            .font(.footnote.weight(.bold))
            .foregroundStyle(strong ? Bq.onAccent : Bq.accentStrong)
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(strong ? Bq.accent : Bq.leaf, in: Capsule())
    }
}

/// 두 칸 고르기(칼럼·후원 이야기 / 목사님 칼럼·성경 인물 / 설정·사용법) — 떨어진 단추 둘(2026-12-24 사용자 결정 「시안 A」:
/// 연한 바탕 위 흰 알약은 단추로 안 보였다). `sub` 는 칼럼 안의 아래 칸(둥근 네모).
/// · 위 칸: 고른 쪽 진한 세이지 면 + 흰 글자, 안 고른 쪽 흰 면 + 진한 테두리 + 진한 글자
/// · 아래 칸: 고른 쪽 진한 연두 면 + 굵은 세이지 테두리, 안 고른 쪽 흰 면 + 진한 테두리 + 옅은 그림자
struct TogetherSegments: View {
    let items: [(id: String, label: String)]
    @Binding var selection: String
    let idPrefix: String
    var sub = false

    private static let edge = Bq.dynamic(light: 0x84927B, dark: 0x57534E)
    private static let subOn = Bq.dynamic(light: 0xDCE6D3, dark: 0x263223)
    /// 큰 단추의 고른 면 — sage-500(12-24 저녁 사용자 지시 「색톤이 너무 진해」로 accent(sage-600)보다 한 단계 연하게). 테두리는 accent
    private static let mainOn = Bq.dynamic(light: 0x5F7D58, dark: 0xA9BBA0)

    var body: some View {
        HStack(spacing: sub ? 8 : 10) {
            ForEach(items, id: \.id) { item in
                let on = item.id == selection
                let shape = RoundedRectangle(cornerRadius: sub ? 14 : 22, style: .continuous)
                Button { selection = item.id } label: {
                    Text(item.label)
                        .font(.callout.weight(.bold))
                        .foregroundStyle(on ? (sub ? Bq.title : Bq.onAccent) : Bq.accentStrong)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(on ? (sub ? TogetherSegments.subOn : TogetherSegments.mainOn) : Bq.card, in: shape)
                        .overlay(shape.strokeBorder(on ? Bq.accent : TogetherSegments.edge, lineWidth: on && sub ? 2 : 1.5))
                        .shadow(color: .black.opacity(on && sub ? 0 : 0.12), radius: on ? 2 : 1, y: 1)
                        .contentShape(shape)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
                .accessibilityIdentifier("\(idPrefix).\(item.id)")
            }
        }
    }
}

/// 아멘·저장·기도·알림 — 누르면 바로 바꾸고, 실패하면 부른 쪽이 되돌린다
struct TogetherToggle: View {
    let on: Bool
    let label: String
    let onLabel: String
    var count: Int? = nil
    var busy = false
    let id: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Text(on ? onLabel : label).font(.callout.weight(.bold))
                if let count { Text(count.formatted()).font(.footnote.weight(.medium)) }
            }
            .foregroundStyle(on ? Bq.onAccent : Bq.accentStrong)
            .padding(.horizontal, 16)
            .frame(minHeight: 44)
            .background(on ? Bq.accent : Bq.card, in: Capsule())
            .overlay(Capsule().stroke(Bq.line, lineWidth: on ? 0 : 1))
        }
        .buttonStyle(.plain)
        .disabled(busy)
        .opacity(busy ? 0.5 : 1)
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier(id)
    }
}

/// 「불러오지 못했어요」 + 다시 시도
struct TogetherLoadFailed: View {
    let retry: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(TogetherCopy.loadFailed).font(.body).foregroundStyle(Bq.body)
                .fixedSize(horizontal: false, vertical: true)
            Button("다시 시도", action: retry).buttonStyle(SecondaryButtonStyle())
                .accessibilityIdentifier("together.retry")
        }
        .bqCard()
    }
}

/// 안내 한 줄 카드(없음·빈 목록)
struct TogetherNote: View {
    let text: String

    var body: some View {
        Text(text).font(.body).foregroundStyle(Bq.muted)
            .fixedSize(horizontal: false, vertical: true)
            .bqCard()
    }
}

struct TogetherSectionTitle: View {
    let text: String

    var body: some View {
        Text(text)
            .font(Bq.display(19, relativeTo: .title3))
            .foregroundStyle(Bq.title)
            .accessibilityAddTraits(.isHeader)
            .padding(.top, 4)
    }
}

/// 구절 카드 — 주소 + 본문
struct TogetherVerseCard: View {
    let ref: String?
    let text: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let ref, !ref.isEmpty { Text(ref).font(.footnote.weight(.bold)).foregroundStyle(Bq.accentStrong) }
            if let text, !text.isEmpty {
                Text(text).font(.body).foregroundStyle(Bq.body).lineSpacing(4)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .bqCard()
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("together.verse")
    }
}

/// 문단 — 서버 글은 일반 텍스트로만 그린다
struct TogetherParagraphs: View {
    let body_: String?
    var font: Font = .body

    init(_ body: String?, font: Font = .body) {
        self.body_ = body
        self.font = font
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ForEach(Array(TogetherCopy.paragraphs(body_).enumerated()), id: \.offset) { item in
                Text(item.element).font(font).foregroundStyle(Bq.body).lineSpacing(6)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// 칼럼·이야기 한 줄 카드 — 누르면 그 글로
struct TogetherColumnRow: View {
    let column: TogetherColumnCard
    /// 아랫줄 — 목사님 칼럼은 필자·날짜·읽음·아멘, 인물 이야기는 읽음만
    var meta: String? = nil

    var body: some View {
        NavigationLink(value: TogetherRoute.column(column.id)) {
            VStack(alignment: .leading, spacing: 4) {
                if let ref = column.verseRef, !ref.isEmpty {
                    Text(ref).font(.footnote.weight(.bold)).foregroundStyle(Bq.accentStrong)
                }
                Text(column.title ?? "").font(.headline).foregroundStyle(Bq.title)
                    .lineLimit(2).multilineTextAlignment(.leading)
                if let e = column.excerpt, !e.isEmpty {
                    Text(e).font(.body).foregroundStyle(Bq.body).lineLimit(2).multilineTextAlignment(.leading)
                }
                let line = meta ?? TogetherCopy.columnMeta(column)
                if !line.isEmpty { Text(line).font(.footnote).foregroundStyle(Bq.muted).padding(.top, 2) }
            }
            .bqCard()
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("together.column.\(column.id)")
    }
}

// MARK: 첫 화면

struct TogetherHomeView: View {
    /// 오른쪽 위 톱니 — 「도움말·설정」(설정 탭이 빠진 자리의 설정 화면)
    var openHelpSettings: () -> Void = {}
    /// 다른 탭의 화면으로 가는 앱 경로(RootView.open) — 「이 구절로 퀴즈 풀기」
    var openPath: (String) -> Void = { _ in }

    @State private var path = NavigationPath()
    @AppStorage("together.tab") private var tab = "columns"
    @AppStorage("together.sub") private var sub = "pastor"
    /// 바깥 링크가 연 화면(RootView.open → AppLinkInbox) — /together/columns/…·/together/stories/…
    @ObservedObject private var inbox = AppLinkInbox.shared

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    // 다른 탭(정원·모임·설정)과 같은 머리 — 로고를 왼쪽에 붙인 가운데 제목 + 가운데 부제. 톱니는 홈 머리줄에만(12-23 사용자 지시)
                    HStack(spacing: 10) {
                        Image("BrandMark")
                            .resizable().interpolation(.high).scaledToFill()
                            .frame(width: 36, height: 36)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .accessibilityHidden(true)
                        Text(TogetherCopy.tab).font(Bq.display(26, relativeTo: .largeTitle)).bold().foregroundStyle(Bq.title)
                            .accessibilityAddTraits(.isHeader)
                    }
                    .frame(maxWidth: .infinity)
                    Text(TogetherCopy.lead).font(.body).foregroundStyle(Bq.muted)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity)
                        .fixedSize(horizontal: false, vertical: true)
                    TogetherSegments(items: [("columns", "칼럼"), ("stories", "후원 이야기")], selection: $tab, idPrefix: "together.tab")
                    HStack {
                        Spacer(minLength: 0)
                        NavigationLink(value: TogetherRoute.saved) {
                            Text(TogetherCopy.savedTitle).font(.callout.weight(.medium)).foregroundStyle(Bq.accentStrong)
                                .underline()
                                .frame(minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("together.saved")
                    }
                    if tab == "stories" {
                        TogetherSeriesList()
                    } else {
                        TogetherSegments(items: [("pastor", "목사님 칼럼"), ("figures", "성경 인물")], selection: $sub, idPrefix: "together.sub", sub: true)
                        if sub == "figures" { TogetherFiguresView() } else { TogetherPastorList() }
                    }
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(Bq.page.ignoresSafeArea())
            .navigationTitle(TogetherCopy.tab)
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: TogetherRoute.self) { route in
                TogetherDestinationView(route: route)
            }
            .commonDestinations()
        }
        .environment(\.bqGo, BqGoAction(run: handle))
        .onReceive(inbox.$together.compactMap { $0 }) { p in
            inbox.together = nil
            path = NavigationPath()
            if let r = TogetherRoute(path: p) { path.append(r) }
        }
        .bqAppearance()
    }

    /// 화면 안 링크 — 「함께」 화면은 쌓고, 공통 화면(구독·약관)도 이 스택에, 그 밖(퀴즈 등)은 탭을 가진 쪽으로
    private func handle(_ p: String) {
        if let r = TogetherRoute(path: p) { path.append(r); return }
        if TogetherRoute.owns(p) { path = NavigationPath(); return }
        if let r = CommonRoute(path: p) { path.append(r); return }
        openPath(p)
    }
}

struct TogetherDestinationView: View {
    let route: TogetherRoute

    var body: some View {
        switch route {
        case .author(let id): TogetherAuthorView(id: id)
        case .column(let id): TogetherColumnReader(id: id)
        case .series(let id): TogetherSeriesView(id: id)
        case .story(let id): TogetherStoryReader(id: id)
        case .saved: TogetherSavedView()
        }
    }
}

// MARK: 목사님 칼럼

/// (베타 안내) → 얼굴 줄 → 하루 3편 안내 → 새 칼럼 큰 카드 → 많이 읽은 칼럼 → 지난 칼럼
struct TogetherPastorList: View {
    @State private var state: TogetherLoad<TogetherColumnsReply> = .loading
    /// 「더 보기」로 이어 받은 지난 칼럼
    @State private var more: [TogetherColumnCard] = []
    @State private var nextBefore: String?
    @State private var loadingMore = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            switch state {
            case .loading:
                ProgressView().frame(maxWidth: .infinity).padding(.vertical, 24)
            case .gone, .failed:
                TogetherLoadFailed { Task { await load() } }
            case .ok(let data):
                content(data)
            }
        }
        // 글을 읽고 돌아오면 읽음·남은 편수가 바뀐다 — 보일 때마다 다시 읽는다(실패하면 지금 목록을 그대로 둔다)
        .task { await load() }
    }

    @ViewBuilder
    private func content(_ data: TogetherColumnsReply) -> some View {
        let columns = data.columns ?? []
        let authors = data.authors ?? []
        if TogetherCopy.beta(data.synthetic) { TogetherBetaStrip(text: TogetherCopy.betaColumns) }
        if !authors.isEmpty {
            // 성경 인물과 같은 줄 — 「목사님 N명」과 화살표(12-30 사용자)
            TogetherFaceStrip(title: TogetherCopy.pastorCount(authors.count), backLabel: TogetherCopy.pastorsBack, nextLabel: TogetherCopy.pastorsNext,
                              identifier: "together.authors", ids: authors.map(\.id), cell: 84) {
                    ForEach(authors) { a in
                        NavigationLink(value: TogetherRoute.author(a.id)) {
                            VStack(spacing: 4) {
                                TogetherFace(name: a.name, photoUrl: a.photoUrl, size: 58)
                                    .padding(3)
                                    .overlay(Circle().stroke(Bq.accent, lineWidth: 2))
                                Text(a.displayName).font(.footnote.weight(.bold)).foregroundStyle(Bq.body).lineLimit(1)
                                if let c = a.church, !c.isEmpty {
                                    Text(c).font(.footnote).foregroundStyle(Bq.muted).lineLimit(1)
                                }
                            }
                            .frame(width: 84)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("\(a.displayName) 칼럼 보기")
                        .accessibilityIdentifier("together.author.\(a.id)")
                        .id(a.id)
                    }
            }
        }
        if let line = TogetherCopy.quotaLine(data.quota) {
            Text(line).font(.footnote).foregroundStyle(Bq.muted)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("together.quota")
        }
        if let latest = columns.first {
            latestCard(latest)
            let popular = data.popular ?? []
            if !popular.isEmpty {
                TogetherSectionTitle(text: "많이 읽은 칼럼")
                ForEach(popular) { TogetherColumnRow(column: $0) }
            }
            let older = TogetherCopy.older(data) + more
            if !older.isEmpty {
                TogetherSectionTitle(text: "지난 칼럼")
                ForEach(older) { TogetherColumnRow(column: $0) }
            }
            if nextBefore != nil {
                Button(loadingMore ? "불러오는 중…" : "지난 칼럼 더 보기") { Task { await loadMore() } }
                    .buttonStyle(SecondaryButtonStyle())
                    .disabled(loadingMore)
                    .accessibilityIdentifier("together.columns.more")
            }
        } else {
            TogetherNote(text: TogetherCopy.columnsEmpty)
        }
    }

    private func latestCard(_ c: TogetherColumnCard) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if let a = c.author {
                NavigationLink(value: TogetherRoute.author(a.id)) {
                    HStack(spacing: 8) {
                        TogetherFace(name: a.name, photoUrl: a.photoUrl, size: 36)
                        Text(a.byline).font(.callout.weight(.bold)).foregroundStyle(Bq.body).lineLimit(1)
                        Spacer(minLength: 8)
                        TogetherTag(text: "새 칼럼", strong: true)
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            NavigationLink(value: TogetherRoute.column(c.id)) {
                VStack(alignment: .leading, spacing: 8) {
                    if let ref = c.verseRef, !ref.isEmpty { TogetherTag(text: "함께 칼럼 · \(ref)") }
                    Text(c.title ?? "").font(Bq.display(21, relativeTo: .title2)).foregroundStyle(Bq.title)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                    if let e = c.excerpt, !e.isEmpty {
                        Text(e).font(.body).foregroundStyle(Bq.body).lineLimit(3).multilineTextAlignment(.leading)
                    }
                    let line = TogetherCopy.columnMeta(c)
                    if !line.isEmpty { Text(line).font(.footnote).foregroundStyle(Bq.muted) }
                }
                .bqHeroCard()
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("together.latest")
        }
    }

    private func load() async {
        let r = await TogetherApi.load(TogetherColumnsReply.self, TogetherApi.columns)
        if case .ok(let data) = r {
            state = r
            more = []
            nextBefore = data.nextBefore
        } else if case .ok = state {
            // 이미 그린 목록이 있으면 그대로 둔다
        } else {
            state = r
        }
    }

    private func loadMore() async {
        guard let before = nextBefore, !loadingMore else { return }
        loadingMore = true
        defer { loadingMore = false }
        let path = TogetherApi.columns + "?before=" + (before.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "")
        if case .ok(let page) = await TogetherApi.load(TogetherColumnsReply.self, path) {
            let seen = Set(more.map(\.id))
            more += (page.columns ?? []).filter { !seen.contains($0.id) }
            nextBefore = page.nextBefore
        }
    }
}

// MARK: 성경 인물

/// 얼굴 고르는 줄의 틀(2026-12-28 시안 C, 12-30 부터 목사님 줄도 함께 쓴다) — 「인물 N명」과 이전·다음 화살표를 얼굴 줄 위에 둔다. 얼굴 줄만 있을 때는 옆에 더 있다는
/// 표시가 없었다. 끝에 닿은 쪽 화살표는 흐려지고, 더 있는 쪽 가장자리는 흐리게 사라진다. 다 보이면 화살표를 두지 않는다.
struct TogetherFaceStrip<Faces: View>: View {
    let title: String
    let backLabel: String
    let nextLabel: String
    /// 줄의 이름표 — 화살표는 뒤에 .back/.next 가 붙는다
    let identifier: String
    let ids: [String]
    var cell: CGFloat = TogetherFigureStrip.cell
    @ViewBuilder let faces: () -> Faces
    /// 얼굴 줄(움직이는 쪽)과 보이는 틀의 왼쪽 끝 — 화면 전체 좌표. 차이가 지금까지 민 거리다
    @State private var contentX: CGFloat = 0
    @State private var viewX: CGFloat = 0
    @State private var width: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var calm

    var body: some View {
        let offset = viewX - contentX
        let edge = TogetherFigureStrip.edges(offset: offset, content: TogetherFigureStrip.contentWidth(ids.count, cell: cell), width: width)
        ScrollViewReader { proxy in
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Text(title).font(.headline).foregroundStyle(Bq.title)
                        .accessibilityAddTraits(.isHeader)
                    Spacer(minLength: 8)
                    if edge.back || edge.next {
                        arrow("chevron.left", backLabel, "\(identifier).back", edge.back) { move(proxy, offset, -3) }
                        arrow("chevron.right", nextLabel, "\(identifier).next", edge.next) { move(proxy, offset, 3) }
                    }
                }
                .frame(minHeight: 44)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: TogetherFigureStrip.gap) {
                        faces()
                    }
                    .padding(.vertical, 2)
                    // PreferenceKey 로 올려 보냈더니 스크롤 안의 값이 밖에 닿지 않아 화살표가 아예 안 떴다(12-28 CI, iOS 26.2) — 그 자리에서 바로 적는다
                    .background(GeometryReader { g in
                        let x = g.frame(in: .global).minX
                        Color.clear.onAppear { contentX = x }.onChange(of: x) { contentX = $0 }
                    })
                }
                .background(GeometryReader { g in
                    let f = g.frame(in: .global)
                    Color.clear.onAppear { viewX = f.minX; width = f.width }
                        .onChange(of: f.minX) { viewX = $0 }
                        .onChange(of: f.width) { width = $0 }
                })
                .mask {
                    HStack(spacing: 0) {
                        LinearGradient(colors: [edge.back ? .clear : .black, .black], startPoint: .leading, endPoint: .trailing).frame(width: 40)
                        Color.black
                        LinearGradient(colors: [.black, edge.next ? .clear : .black], startPoint: .leading, endPoint: .trailing).frame(width: 40)
                    }
                }
                .accessibilityIdentifier(identifier)
            }
        }
    }

    private func move(_ proxy: ScrollViewProxy, _ offset: CGFloat, _ step: Int) {
        guard !ids.isEmpty else { return }
        let id = ids[TogetherFigureStrip.target(offset: offset, by: step, count: ids.count, cell: cell)]
        if calm { proxy.scrollTo(id, anchor: .leading) } else { withAnimation { proxy.scrollTo(id, anchor: .leading) } }
    }

    private func arrow(_ symbol: String, _ label: String, _ id: String, _ on: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 18, weight: .bold))
                .foregroundStyle(on ? Bq.accentStrong : Bq.line)
                .frame(width: 48, height: 44)
                .background(Bq.card, in: Capsule())
                .overlay(Capsule().stroke(on ? Bq.accent : Bq.line, lineWidth: 1.5))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .disabled(!on)
        .accessibilityLabel(label)
        .accessibilityIdentifier(id)
    }
}

/// 성경 인물 고르는 줄
struct TogetherFigureStrip: View {
    let figures: [TogetherAuthor]
    let currentId: String
    let pick: (String) -> Void

    /// 한 칸의 폭과 사이 — 화살표는 세 칸씩 옮긴다
    static let cell: CGFloat = 72
    static let gap: CGFloat = 14

    /// 얼굴 줄 전체의 폭 — 칸이 고정폭이라 재지 않고 셈한다
    static func contentWidth(_ count: Int, cell: CGFloat = TogetherFigureStrip.cell) -> CGFloat { count > 0 ? CGFloat(count) * cell + CGFloat(count - 1) * gap : 0 }
    /// 줄의 지금 자리로 어느 쪽에 더 있는지
    static func edges(offset: CGFloat, content: CGFloat, width: CGFloat) -> (back: Bool, next: Bool) {
        guard width > 0, content > width + 4 else { return (false, false) }
        return (offset > 4, offset < content - width - 4)
    }
    /// 화살표를 누르면 왼쪽 끝에 올 칸 번호
    static func target(offset: CGFloat, by step: Int, count: Int, cell: CGFloat = TogetherFigureStrip.cell) -> Int {
        let first = Int((max(0, offset) / (cell + gap)).rounded())
        return min(max(0, first + step), max(0, count - 1))
    }

    var body: some View {
        TogetherFaceStrip(title: TogetherCopy.figureCount(figures.count), backLabel: TogetherCopy.figuresBack, nextLabel: TogetherCopy.figuresNext,
                          identifier: "together.figures", ids: figures.map(\.id)) {
            ForEach(figures) { f in face(f).id(f.id) }
        }
    }

    private func face(_ f: TogetherAuthor) -> some View {
        let on = f.id == currentId
        return Button { pick(f.id) } label: {
            VStack(spacing: 4) {
                TogetherFace(name: f.name, photoUrl: f.photoUrl, size: 58)
                    .padding(3)
                    .overlay(Circle().stroke(on ? Bq.accent : Bq.line, lineWidth: on ? 3 : 1))
                Text(f.displayName).font(.footnote.weight(on ? .bold : .regular))
                    .foregroundStyle(on ? Bq.title : Bq.muted).lineLimit(1)
            }
            .frame(width: Self.cell)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(f.displayName) 이야기 보기")
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier("together.figure.\(f.id)")
    }
}

/// 인물 줄(고른 인물 강조) → 인물 카드(시대·한 줄·대표 구절) → 그 인물의 이야기 목록(본문 순서). 무료라 한도 문구·베타 안내가 없다
struct TogetherFiguresView: View {
    @State private var state: TogetherLoad<TogetherFiguresReply> = .loading
    @State private var picked: String?
    @State private var stories: TogetherLoad<TogetherAuthorReply> = .loading

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            switch state {
            case .loading:
                ProgressView().frame(maxWidth: .infinity).padding(.vertical, 24)
            case .gone, .failed:
                TogetherLoadFailed { Task { await load() } }
            case .ok(let data):
                let figures = data.figures ?? []
                if figures.isEmpty {
                    TogetherNote(text: TogetherCopy.figuresEmpty)
                } else {
                    content(figures)
                }
            }
        }
        .task { await load() }
        .task(id: picked) { await loadStories() }
    }

    @ViewBuilder
    private func content(_ figures: [TogetherAuthor]) -> some View {
        let current = figures.first { $0.id == picked } ?? figures[0]
        TogetherFigureStrip(figures: figures, currentId: current.id) { picked = $0 }

        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                TogetherFace(name: current.name, photoUrl: current.photoUrl, size: 72)
                VStack(alignment: .leading, spacing: 4) {
                    if let t = current.tagline, !t.isEmpty { Text(t).font(.footnote.weight(.bold)).foregroundStyle(Bq.accentStrong) }
                    Text(current.displayName).font(Bq.display(22, relativeTo: .title2)).foregroundStyle(Bq.title)
                        .accessibilityAddTraits(.isHeader)
                    if let m = current.motto, !m.isEmpty {
                        Text(m).font(.body).foregroundStyle(Bq.body).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            if let v = current.keyVerse {
                VStack(alignment: .leading, spacing: 4) {
                    Text(v.ref ?? current.keyVerseRef ?? "").font(.footnote.weight(.bold)).foregroundStyle(Bq.accentStrong)
                    Text(v.text ?? "").font(.body).foregroundStyle(Bq.body).lineSpacing(4)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Bq.leaf, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
        }
        .bqCard()
        .accessibilityIdentifier("together.figure.card")

        switch stories {
        case .loading:
            ProgressView().frame(maxWidth: .infinity).padding(.vertical, 16)
        case .gone:
            TogetherNote(text: TogetherCopy.authorGone)
        case .failed:
            TogetherLoadFailed { Task { await loadStories() } }
        case .ok(let reply):
            // 고른 인물이 바뀌는 사이에는 앞 인물의 목록을 그리지 않는다
            if reply.author.id == current.id {
                let list = reply.columns ?? []
                TogetherSectionTitle(text: "\(current.displayName) 이야기 \(list.count)")
                if list.isEmpty { TogetherNote(text: TogetherCopy.figuresEmpty) }
                ForEach(list) { c in
                    TogetherColumnRow(column: c, meta: c.opened == true ? "읽음" : "이야기로 읽기 ›")
                }
            } else {
                ProgressView().frame(maxWidth: .infinity).padding(.vertical, 16)
            }
        }
        Text(TogetherCopy.figureNote).font(.footnote).foregroundStyle(Bq.muted)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func load() async {
        let r = await TogetherApi.load(TogetherFiguresReply.self, TogetherApi.figures)
        if case .ok(let data) = r {
            state = r
            // 이야기 목록은 .task(id: picked) 가 읽는다(돌아올 때도 다시 돈다 — 읽음 표시)
            if picked == nil || !(data.figures ?? []).contains(where: { $0.id == picked }) { picked = data.figures?.first?.id }
        } else if case .ok = state {
            // 지금 목록을 그대로 둔다
        } else {
            state = r
        }
    }

    private func loadStories() async {
        guard let id = picked else { return }
        let r = await TogetherApi.load(TogetherAuthorReply.self, TogetherApi.author(id))
        guard id == picked else { return }
        if case .ok = r { stories = r; return }
        if case .ok(let old) = stories, old.author.id == id { return }
        stories = r
    }
}

// MARK: 후원 이야기 — 분류 칩 → 후원 대상(연재) 카드

struct TogetherSeriesList: View {
    @State private var state: TogetherLoad<TogetherSeriesReply> = .loading
    @State private var category = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if case .ok(let data) = state, TogetherCopy.beta(data.synthetic) {
                TogetherBetaStrip(text: TogetherCopy.betaStories)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(TogetherCopy.categories, id: \.key) { c in
                        let on = c.key == category
                        Button { category = c.key } label: {
                            Text(c.label).font(.callout.weight(.bold))
                                .foregroundStyle(on ? Bq.onAccent : Bq.accentStrong)
                                .padding(.horizontal, 16)
                                .frame(minHeight: 44)
                                .background(on ? Bq.accent : Bq.card, in: Capsule())
                                .overlay(Capsule().stroke(Bq.line, lineWidth: on ? 0 : 1))
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(on ? .isSelected : [])
                        .accessibilityIdentifier("together.category.\(c.key.isEmpty ? "all" : c.key)")
                    }
                }
                .padding(.vertical, 2)
            }
            if let c = TogetherCopy.categories.first(where: { $0.key == category }) {
                Text(c.desc).font(.footnote).foregroundStyle(Bq.muted).fixedSize(horizontal: false, vertical: true)
            }
            switch state {
            case .loading:
                ProgressView().frame(maxWidth: .infinity).padding(.vertical, 24)
            case .gone, .failed:
                TogetherLoadFailed { Task { await load() } }
            case .ok(let data):
                let list = data.series ?? []
                if list.isEmpty {
                    TogetherNote(text: category.isEmpty ? "첫 이야기를 준비하고 있어요." : "이 분류의 이야기를 준비하고 있어요.")
                }
                ForEach(list) { card($0) }
            }
        }
        .task(id: category) { await load() }
    }

    private func card(_ s: TogetherSeries) -> some View {
        NavigationLink(value: TogetherRoute.series(s.id)) {
            VStack(alignment: .leading, spacing: 0) {
                TogetherPhoto(url: s.photoUrl, synthetic: s.org?.synthetic == true, badge: TogetherCopy.categoryLabel(s.category))
                VStack(alignment: .leading, spacing: 6) {
                    if TogetherCopy.photoURL(s.photoUrl) == nil, let label = TogetherCopy.categoryLabel(s.category) { TogetherTag(text: label) }
                    Text(s.name ?? "").font(.headline).foregroundStyle(Bq.title).multilineTextAlignment(.leading)
                    if let intro = s.intro, !intro.isEmpty {
                        Text(intro).font(.body).foregroundStyle(Bq.body).lineLimit(2).multilineTextAlignment(.leading)
                    }
                    if let latest = s.latest, let t = latest.title, !t.isEmpty {
                        Text("새 소식 · \(t)").font(.callout.weight(.medium)).foregroundStyle(Bq.accentStrong)
                            .lineLimit(2).multilineTextAlignment(.leading)
                        if let needs = TogetherCopy.needsLine(latest.needs) {
                            Text(needs).font(.footnote).foregroundStyle(Bq.muted).lineLimit(2).multilineTextAlignment(.leading)
                        }
                    }
                    let meta = [s.org?.name ?? "", (s.storyCount ?? 0) > 0 ? "소식 \(s.storyCount ?? 0)편" : ""].filter { !$0.isEmpty }.joined(separator: " · ")
                    if !meta.isEmpty { Text(meta).font(.footnote).foregroundStyle(Bq.muted) }
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(Bq.card)
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(Bq.line.opacity(0.6), lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("together.series.\(s.id)")
    }

    private func load() async {
        let asked = category
        let r = await TogetherApi.load(TogetherSeriesReply.self, TogetherApi.series(category: asked))
        guard asked == category else { return }
        state = r
    }
}
