import SwiftUI

// 「함께」 읽기 화면(v2, docs/TOGETHER-V2-API.md) — 목사님 화면 · 칼럼/인물 이야기 읽기 · 하루 3편 잠금(402) · 후원 대상의 소식 목록 · 소식 읽기 · 저장한 글.
// 전부 「함께」 탭 스택(TogetherHomeView) 안에 쌓인다. 내비게이션 줄은 시스템 것을 그대로 쓴다(공지 띠는 RootView 가 VStack 으로 위에 얹는다).

/// 읽기 화면 공통 틀 — 스크롤 + 바탕
private struct TogetherPage<Content: View>: View {
    var title = ""
    @ViewBuilder var content: () -> Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16, content: content)
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Bq.page.ignoresSafeArea())
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: 목사님(필자) 화면

struct TogetherAuthorView: View {
    let id: String
    @State private var state: TogetherLoad<TogetherAuthorReply> = .loading
    @State private var busy = false

    var body: some View {
        TogetherPage {
            switch state {
            case .loading:
                ProgressView().frame(maxWidth: .infinity).padding(.vertical, 24)
            case .gone:
                TogetherNote(text: TogetherCopy.authorGone)
            case .failed:
                TogetherLoadFailed { Task { await load() } }
            case .ok(let data):
                content(data)
            }
        }
        .task { await load() }
    }

    @ViewBuilder
    private func content(_ data: TogetherAuthorReply) -> some View {
        let a = data.author
        let list = data.columns ?? []
        // 성경 인물 화면에는 베타 안내가 없다
        if !a.isFigure, TogetherCopy.beta(a.synthetic) { TogetherBetaStrip(text: TogetherCopy.betaColumns) }
        VStack(spacing: 8) {
            TogetherFace(name: a.name, photoUrl: a.photoUrl, size: 88)
            Text(a.displayName).font(Bq.display(23, relativeTo: .title2)).foregroundStyle(Bq.title)
                .accessibilityAddTraits(.isHeader)
            let sub = a.isFigure ? (a.tagline ?? "") : [a.church ?? "", a.denomination ?? ""].filter { !$0.isEmpty }.joined(separator: " · ")
            if !sub.isEmpty { Text(sub).font(.body).foregroundStyle(Bq.body).multilineTextAlignment(.center) }
            if let m = a.motto, !m.isEmpty {
                Text(a.isFigure ? m : "“\(m)”").font(.body).foregroundStyle(Bq.muted).multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !a.isFigure {
                TogetherToggle(on: data.notify == true, label: "새 글 알림 받기", onLabel: "새 글 알림 받는 중", busy: busy, id: "together.notify") {
                    Task { await toggleNotify(data) }
                }
                .padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity)
        .bqCard()
        if a.isFigure, let v = data.keyVerse { TogetherVerseCard(ref: v.ref ?? a.keyVerseRef, text: v.text) }
        if !list.isEmpty {
            TogetherSectionTitle(text: a.isFigure ? "\(a.displayName) 이야기 \(list.count)" : "쓴 칼럼 \(list.count)")
        }
        ForEach(list) { c in
            TogetherColumnRow(column: c, meta: TogetherAuthorView.meta(c, figure: a.isFigure))
        }
        if a.isFigure {
            Text(TogetherCopy.figureNote).font(.footnote).foregroundStyle(Bq.muted).fixedSize(horizontal: false, vertical: true)
        }
    }

    static func meta(_ c: TogetherColumnCard, figure: Bool) -> String {
        if figure { return c.opened == true ? "읽음" : "이야기로 읽기 ›" }
        return [c.publishedAt.map(CommonDate.monthDay) ?? "", c.opened == true ? "읽음" : ""].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    private func load() async {
        let r = await TogetherApi.load(TogetherAuthorReply.self, TogetherApi.author(id))
        if case .ok = r { state = r; return }
        if case .ok = state { return }
        state = r
    }

    private func toggleNotify(_ data: TogetherAuthorReply) async {
        guard !busy else { return }
        let on = !(data.notify == true)
        busy = true
        var next = data
        next.notify = on
        state = .ok(next)
        let r = await TogetherApi.react("author", data.author.id, "notify", on: on)
        if !r.ok { state = .ok(data) }
        busy = false
    }
}

// MARK: 칼럼·인물 이야기 읽기

/// 칼럼 읽기의 갈래 — 200 본문 · 402 잠금(제목·첫 문장) · 404 없음 · 그 밖 다시 시도
enum TogetherColumnPhase: Equatable {
    case loading
    case ok(TogetherColumnReply)
    case locked(TogetherColumnLocked)
    case gone
    case failed

    static func of(status: Int, data: Data) -> TogetherColumnPhase {
        if status == 200, let v = ApiClient.decode(TogetherColumnReply.self, data) { return .ok(v) }
        if status == 402, let v = ApiClient.decode(TogetherColumnLocked.self, data) { return .locked(v) }
        return status == 404 ? .gone : .failed
    }
}

struct TogetherColumnReader: View {
    let id: String

    @State private var phase: TogetherColumnPhase = .loading
    @State private var busy = false
    @Environment(\.bqGo) private var bqGo

    var body: some View {
        TogetherPage {
            switch phase {
            case .loading:
                ProgressView().frame(maxWidth: .infinity).padding(.vertical, 24)
            case .gone:
                TogetherNote(text: TogetherCopy.columnGone)
            case .failed:
                TogetherLoadFailed { Task { await load() } }
            case .locked(let data):
                locked(data)
            case .ok(let data):
                if data.column.author?.isFigure == true { figureStory(data) } else { pastorColumn(data) }
            }
        }
        .task {
            // 한 번 연 글은 돌아와도 다시 받지 않는다(하루 3편 셈·아멘 상태를 흔들지 않는다)
            if phase == .loading { await load() }
        }
    }

    // 하루 3편 잠금 — 제목·첫 문장 + 안내 + 구독(앱 안 구독 단추, 바깥 결제 링크 없음)
    @ViewBuilder
    private func locked(_ data: TogetherColumnLocked) -> some View {
        if TogetherCopy.beta(data.column.author?.synthetic) { TogetherBetaStrip(text: TogetherCopy.betaColumns) }
        VStack(alignment: .leading, spacing: 12) {
            Text(data.column.title ?? "").font(Bq.display(22, relativeTo: .title2)).foregroundStyle(Bq.title)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            if let e = data.column.excerpt, !e.isEmpty {
                Text(e).font(.body).foregroundStyle(Bq.body).fixedSize(horizontal: false, vertical: true)
            }
            Text(TogetherCopy.lockedText(data.error))
                .font(.body).foregroundStyle(Bq.body)
                .fixedSize(horizontal: false, vertical: true)
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Bq.leaf, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            SubscribeCta(from: TogetherCopy.subscribeFrom, label: TogetherCopy.subscribe, strong: true, wide: true) {
                Task { await load() }
            }
            Text(TogetherCopy.lockedTomorrow).font(.footnote).foregroundStyle(Bq.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .bqCard()
        .accessibilityIdentifier("together.locked")
    }

    // 목사님 칼럼 — (베타 안내) → 제목 → 필자 → 구절 카드 → 본문 → 퀴즈 · 아멘 · 저장 · 공유 → 하루 3편 안내
    @ViewBuilder
    private func pastorColumn(_ data: TogetherColumnReply) -> some View {
        let c = data.column
        if TogetherCopy.beta(c.author?.synthetic) { TogetherBetaStrip(text: TogetherCopy.betaColumns) }
        Text(c.title ?? "").font(Bq.display(25, relativeTo: .title)).foregroundStyle(Bq.title)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
        if let a = c.author {
            authorLine(a, sub: [a.church ?? "", c.publishedAt.map(CommonDate.monthDay) ?? ""].filter { !$0.isEmpty }.joined(separator: " · "), size: 36)
        }
        if let v = c.verse { TogetherVerseCard(ref: v.ref ?? c.verseRef, text: v.text) }
        TogetherParagraphs(c.body)
        Divider()
        if let v = c.verse { quizButton(v.id) }
        FlowLayout(spacing: 8, lineSpacing: 8) {
            TogetherToggle(on: data.amened == true, label: "아멘", onLabel: "아멘 했어요", count: data.amenCount ?? 0, busy: busy, id: "together.amen") {
                Task { await toggle("amen", data) }
            }
            TogetherToggle(on: data.saved == true, label: "저장", onLabel: "저장했어요", busy: busy, id: "together.save") {
                Task { await toggle("save", data) }
            }
            shareButton(c.title)
        }
        if let line = TogetherCopy.quotaLine(data.quota) {
            Text(line).font(.footnote).foregroundStyle(Bq.muted).fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("together.quota")
        }
    }

    // 성경 인물 이야기 — 인물 머리 → 제목 → 구절 카드 → 문단 → 「오늘 나에게」 → 퀴즈 · 저장 · 공유. 무료라 한도 문구·베타 안내가 없다
    @ViewBuilder
    private func figureStory(_ data: TogetherColumnReply) -> some View {
        let c = data.column
        if let a = c.author {
            authorLine(a, sub: ["성경 인물 이야기", c.verseRef ?? ""].filter { !$0.isEmpty }.joined(separator: " · "), size: 44)
        }
        Text(c.title ?? "").font(Bq.display(25, relativeTo: .title)).foregroundStyle(Bq.title)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
        if let v = c.verse { TogetherVerseCard(ref: v.ref ?? c.verseRef, text: v.text) }
        TogetherParagraphs(c.body)
        if let ask = TogetherCopy.ask(c.ask) {
            VStack(alignment: .leading, spacing: 6) {
                Text(TogetherCopy.askTitle).font(.footnote.weight(.bold)).foregroundStyle(Bq.accentStrong)
                Text(ask).font(.body).foregroundStyle(Bq.body).lineSpacing(4).fixedSize(horizontal: false, vertical: true)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Bq.leaf, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("together.ask")
        }
        Divider()
        if let v = c.verse { quizButton(v.id) }
        FlowLayout(spacing: 8, lineSpacing: 8) {
            TogetherToggle(on: data.saved == true, label: "저장", onLabel: "저장했어요", busy: busy, id: "together.save") {
                Task { await toggle("save", data) }
            }
            shareButton(c.title)
        }
        Text(TogetherCopy.figureFree).font(.footnote).foregroundStyle(Bq.muted).fixedSize(horizontal: false, vertical: true)
    }

    private func authorLine(_ a: TogetherAuthor, sub: String, size: CGFloat) -> some View {
        NavigationLink(value: TogetherRoute.author(a.id)) {
            HStack(spacing: 10) {
                TogetherFace(name: a.name, photoUrl: a.photoUrl, size: size)
                VStack(alignment: .leading, spacing: 0) {
                    Text(a.displayName).font(.callout.weight(.bold)).foregroundStyle(Bq.body)
                    if !sub.isEmpty { Text(sub).font(.footnote).foregroundStyle(Bq.muted) }
                }
                Spacer(minLength: 0)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("together.column.author")
    }

    private func quizButton(_ verseId: Int) -> some View {
        Button(TogetherCopy.quiz) { bqGo(TogetherCopy.quizPath(verseId)) }
            .buttonStyle(PrimaryButtonStyle())
            .accessibilityIdentifier("together.quiz")
    }

    @ViewBuilder
    private func shareButton(_ title: String?) -> some View {
        if let url = TogetherCopy.shareURL(.column(id)) {
            ShareLink(item: url, subject: Text(title ?? "")) {
                Text("공유").font(.callout.weight(.bold)).foregroundStyle(Bq.accentStrong)
                    .padding(.horizontal, 16)
                    .frame(minHeight: 44)
                    .background(Bq.card, in: Capsule())
                    .overlay(Capsule().stroke(Bq.line, lineWidth: 1))
            }
            .accessibilityIdentifier("together.share")
        }
    }

    private func load() async {
        let r = await TogetherApi.get(TogetherApi.column(id))
        phase = TogetherColumnPhase.of(status: r.status, data: r.data)
    }

    private func toggle(_ kind: String, _ data: TogetherColumnReply) async {
        guard !busy else { return }
        busy = true
        var next = data
        let on: Bool
        if kind == "amen" {
            on = !(data.amened == true)
            next.amened = on
            next.amenCount = max(0, (data.amenCount ?? 0) + (on ? 1 : -1))
        } else {
            on = !(data.saved == true)
            next.saved = on
        }
        phase = .ok(next)
        let r = await TogetherApi.react("column", data.column.id, kind, on: on)
        if !r.ok {
            phase = .ok(data)
        } else if kind == "amen", let n = r.count {
            next.amenCount = n
            phase = .ok(next)
        }
        busy = false
    }
}

// MARK: 후원 대상(연재)의 소식 목록

struct TogetherSeriesView: View {
    let id: String
    @State private var state: TogetherLoad<TogetherStoriesReply> = .loading

    var body: some View {
        TogetherPage {
            switch state {
            case .loading:
                ProgressView().frame(maxWidth: .infinity).padding(.vertical, 24)
            case .gone:
                TogetherNote(text: TogetherCopy.storyGone)
            case .failed:
                TogetherLoadFailed { Task { await load() } }
            case .ok(let data):
                content(data)
            }
        }
        .task { await load() }
    }

    @ViewBuilder
    private func content(_ data: TogetherStoriesReply) -> some View {
        let list = data.stories ?? []
        if TogetherCopy.beta(data.synthetic, data.series?.org?.synthetic) { TogetherBetaStrip(text: TogetherCopy.betaStories) }
        if let s = data.series {
            VStack(alignment: .leading, spacing: 0) {
                TogetherPhoto(url: s.photoUrl, synthetic: s.org?.synthetic == true, badge: TogetherCopy.categoryLabel(s.category))
                VStack(alignment: .leading, spacing: 6) {
                    Text(s.name ?? "").font(Bq.display(22, relativeTo: .title2)).foregroundStyle(Bq.title)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                    if let intro = s.intro, !intro.isEmpty {
                        Text(intro).font(.body).foregroundStyle(Bq.body).fixedSize(horizontal: false, vertical: true)
                    }
                    if let org = s.org?.name, !org.isEmpty { Text(org).font(.footnote).foregroundStyle(Bq.muted) }
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(Bq.card)
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(Bq.line.opacity(0.6), lineWidth: 1))
        }
        TogetherSectionTitle(text: "전해 온 소식 \(list.count)")
        if list.isEmpty { TogetherNote(text: "첫 소식을 준비하고 있어요.") }
        ForEach(list) { s in
            NavigationLink(value: TogetherRoute.story(s.id)) {
                VStack(alignment: .leading, spacing: 4) {
                    let head = TogetherCopy.storyHead(s)
                    if !head.isEmpty { Text(head).font(.footnote.weight(.bold)).foregroundStyle(Bq.accentStrong) }
                    Text(s.title ?? "").font(.headline).foregroundStyle(Bq.title).lineLimit(2).multilineTextAlignment(.leading)
                    if let e = s.excerpt, !e.isEmpty {
                        Text(e).font(.body).foregroundStyle(Bq.body).lineLimit(2).multilineTextAlignment(.leading)
                    }
                    let meta = TogetherCopy.storyMeta(s)
                    if !meta.isEmpty { Text(meta).font(.footnote).foregroundStyle(Bq.muted).multilineTextAlignment(.leading) }
                }
                .bqCard()
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("together.story.\(s.id)")
        }
        Text(TogetherCopy.noMoney).font(.footnote).foregroundStyle(Bq.muted).fixedSize(horizontal: false, vertical: true)
    }

    private func load() async {
        let r = await TogetherApi.load(TogetherStoriesReply.self, TogetherApi.stories(series: id))
        if case .ok = r { state = r; return }
        if case .ok = state { return }
        state = r
    }
}

// MARK: 소식 읽기

/// (베타 안내) → 사진 → 제목 → 분류·단체 → 본문 → 필요한 것 → 기도로 함께하기 · 저장 → 단체 소개 → 「후원금을 받거나 전하지 않아요」
/// 앱은 돈을 받지 않는다. 후원 연결 단추는 두지 않는다(서버도 donateUrl 을 늘 null 로 준다 — 법률 자문 전).
struct TogetherStoryReader: View {
    let id: String
    @State private var state: TogetherLoad<TogetherStoryReply> = .loading
    @State private var busy = false
    @Environment(\.openURL) private var openURL

    var body: some View {
        TogetherPage {
            switch state {
            case .loading:
                ProgressView().frame(maxWidth: .infinity).padding(.vertical, 24)
            case .gone:
                TogetherNote(text: TogetherCopy.storyGone)
            case .failed:
                TogetherLoadFailed { Task { await load() } }
            case .ok(let data):
                content(data)
            }
        }
        .task {
            if state == .loading { await load() }
        }
    }

    @ViewBuilder
    private func content(_ data: TogetherStoryReply) -> some View {
        let s = data.story
        if TogetherCopy.beta(s.org?.synthetic) { TogetherBetaStrip(text: TogetherCopy.betaStories) }
        TogetherPhoto(url: s.photoUrl, ratio: 16.0 / 9.0, synthetic: s.org?.synthetic == true)
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        Text(s.title ?? "").font(Bq.display(25, relativeTo: .title)).foregroundStyle(Bq.title)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
        let sub = [TogetherCopy.categoryLabel(s.category) ?? "", s.org?.name ?? ""].filter { !$0.isEmpty }.joined(separator: " · ")
        if !sub.isEmpty { Text(sub).font(.footnote).foregroundStyle(Bq.muted) }
        if let series = s.series {
            NavigationLink(value: TogetherRoute.series(series.id)) {
                Text([series.name ?? "", s.seriesNo.map { "\($0)번째 소식" } ?? ""].filter { !$0.isEmpty }.joined(separator: " · ") + " ›")
                    .font(.callout.weight(.medium)).foregroundStyle(Bq.accentStrong)
                    .multilineTextAlignment(.leading)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("together.story.series")
        }
        TogetherParagraphs(s.body)
        if let needs = s.needs?.trimmingCharacters(in: .whitespacesAndNewlines), !needs.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Text("필요한 것").font(.headline).foregroundStyle(Bq.accentStrong)
                TogetherParagraphs(needs)
            }
            .bqCard()
            .accessibilityIdentifier("together.needs")
        }
        FlowLayout(spacing: 8, lineSpacing: 8) {
            TogetherToggle(on: data.prayed == true, label: "기도로 함께하기", onLabel: "함께 기도하고 있어요", count: data.prayCount ?? 0, busy: busy, id: "together.pray") {
                Task { await toggle("pray", data) }
            }
            TogetherToggle(on: data.saved == true, label: "저장", onLabel: "저장했어요", busy: busy, id: "together.save") {
                Task { await toggle("save", data) }
            }
        }
        VStack(alignment: .leading, spacing: 6) {
            if let name = s.org?.name, !name.isEmpty { Text(name).font(.headline).foregroundStyle(Bq.accentStrong) }
            if let d = s.org?.description, !d.isEmpty {
                Text(d).font(.body).foregroundStyle(Bq.body).fixedSize(horizontal: false, vertical: true)
            }
            // 누리집 주소가 비었으면(가상 단체) 링크를 그리지 않는다
            if let url = TogetherCopy.photoURL(s.org?.officialUrl) {
                Button { openURL(url) } label: {
                    Text("단체 공식 홈페이지").font(.callout.weight(.medium)).foregroundStyle(Bq.accentStrong).underline()
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("together.org.site")
            }
            Text(TogetherCopy.noMoney).font(.footnote).foregroundStyle(Bq.muted).fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("together.noMoney")
        }
        .bqCard()
    }

    private func load() async {
        state = await TogetherApi.load(TogetherStoryReply.self, TogetherApi.story(id))
    }

    private func toggle(_ kind: String, _ data: TogetherStoryReply) async {
        guard !busy else { return }
        busy = true
        var next = data
        let on: Bool
        if kind == "pray" {
            on = !(data.prayed == true)
            next.prayed = on
            next.prayCount = max(0, (data.prayCount ?? 0) + (on ? 1 : -1))
        } else {
            on = !(data.saved == true)
            next.saved = on
        }
        state = .ok(next)
        let r = await TogetherApi.react("story", data.story.id, kind, on: on)
        if !r.ok {
            state = .ok(data)
        } else if kind == "pray", let n = r.count {
            next.prayCount = n
            state = .ok(next)
        }
        busy = false
    }
}

// MARK: 저장한 글

struct TogetherSavedView: View {
    @State private var state: TogetherLoad<TogetherSavedReply> = .loading

    var body: some View {
        TogetherPage(title: TogetherCopy.savedTitle) {
            switch state {
            case .loading:
                ProgressView().frame(maxWidth: .infinity).padding(.vertical, 24)
            case .gone, .failed:
                TogetherLoadFailed { Task { await load() } }
            case .ok(let data):
                let columns = data.columns ?? []
                let stories = data.stories ?? []
                if columns.isEmpty && stories.isEmpty { TogetherNote(text: TogetherCopy.savedEmpty) }
                ForEach(columns) { c in
                    row(.column(c.id), kind: c.author?.isFigure == true ? "성경 인물 이야기" : "칼럼", by: c.author?.name, title: c.title, excerpt: c.excerpt)
                }
                ForEach(stories) { s in
                    row(.story(s.id), kind: "후원 이야기", by: s.org?.name, title: s.title, excerpt: s.excerpt)
                }
            }
        }
        // 저장을 풀고 돌아오면 목록에서 빠진다
        .task { await load() }
    }

    private func row(_ route: TogetherRoute, kind: String, by: String?, title: String?, excerpt: String?) -> some View {
        NavigationLink(value: route) {
            VStack(alignment: .leading, spacing: 4) {
                Text([kind, by ?? ""].filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.footnote.weight(.bold)).foregroundStyle(Bq.accentStrong)
                Text(title ?? "").font(.headline).foregroundStyle(Bq.title).lineLimit(2).multilineTextAlignment(.leading)
                if let e = excerpt, !e.isEmpty {
                    Text(e).font(.body).foregroundStyle(Bq.body).lineLimit(2).multilineTextAlignment(.leading)
                }
            }
            .bqCard()
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func load() async {
        let r = await TogetherApi.load(TogetherSavedReply.self, TogetherApi.saved)
        if case .ok = r { state = r; return }
        if case .ok = state { return }
        state = r
    }
}
