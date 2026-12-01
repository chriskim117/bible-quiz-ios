import SwiftUI

struct GardenDue: Decodable { var due: Int? }

/// 오늘의 말씀 — 안드로이드 TodayVerse.kt(홈 화면 위젯)와 같은 목록·같은 날짜 규칙. 한국 날짜로 날마다 한 구절.
/// 본문은 공개 장 API(GET /api/bible/{권}/{장})에서 받는다 — 개역개정 원문은 앱에 싣지 않는다.
/// 앱 쪽 덧붙임. 목록·Ref·Shown·cached() 는 위젯과 함께 쓰는 TodayVerseWidget/TodayVerseCore.swift 에 있다(같은 저장 키).
extension TodayVerse {
    static func epochDay(kstDay: String) -> Int? {
        let p = kstDay.split(separator: "-").compactMap { Int($0) }
        guard p.count == 3 else { return nil }
        var c = DateComponents(); c.year = p[0]; c.month = p[1]; c.day = p[2]
        var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "UTC")!
        guard let d = cal.date(from: c) else { return nil }
        return Int((d.timeIntervalSince1970 / 86_400).rounded(.down))
    }

    static func pick(kstDay: String) -> Ref {
        let n = epochDay(kstDay: kstDay) ?? 0
        let m = verses.count
        return verses[((n % m) + m) % m]
    }

    /// 장 응답에서 그 절(합절이면 그 합절)을 찾는다
    static func shown(day: String, ref: Ref, chapter: Chapter) -> Shown? {
        guard let v = chapter.verses.first(where: { ref.verse >= $0.verse && ref.verse <= ($0.verseEnd ?? $0.verse) }),
              !v.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return Shown(date: day, text: v.text, reference: "\(chapter.book.nameKr) \(chapter.chapter):\(v.label ?? String(v.verse))",
                     bookId: chapter.book.id, chapter: chapter.chapter)
    }

    /// 오늘 것이 저장돼 있으면 그것을, 아니면 받아서 저장한다. 실패하면 마지막 저장본.
    static func load(api: ApiClient = .shared) async -> Shown? {
        let day = CommonDate.kstDay()
        let saved = cached()
        if saved?.date == day { return saved }
        let ref = pick(kstDay: day)
        if case .ok(_, let data) = await api.get("/api/bible/\(ref.bookId)/\(ref.chapter)"),
           let ch = ApiClient.decode(Chapter.self, data), let fresh = shown(day: day, ref: ref, chapter: ch) {
            if let enc = try? JSONEncoder().encode(fresh) { UserDefaults.standard.set(enc, forKey: "todayVerse.shown") }
            return fresh
        }
        return saved
    }
}

/// 홈 진입 줄을 무엇까지 그릴지 — 서버 스위치와 연결된 화면이 있는지로 정한다(HomeTests 가 잠근다)
struct HomeEntryPlan: Equatable {
    var showDue: Bool
    var showJourney: Bool
    var showAccount: Bool

    static func make(due: Int, journeyFlag: Bool, hasDue: Bool, hasJourney: Bool, hasAccount: Bool) -> HomeEntryPlan {
        HomeEntryPlan(showDue: due > 0 && hasDue, showJourney: journeyFlag && hasJourney, showAccount: hasAccount)
    }
}

/// 홈 칸의 순서 — 안드로이드 1.1.25 HomeTopSection(계정 줄·쇼츠 카드) → 퀴즈 → HomeEntrySection
/// (이어서 하기: 물 줄 말씀 → 마지막 코스 · 여정 · 절기 · 말씀 더 깊이 · 배너 카드).
/// 오늘의 말씀(위젯과 같은 구절)은 안드로이드 홈에 없는 iOS 칸이라 그 뒤에 둔다.
enum HomeSection: CaseIterable, Hashable {
    case account, shorts, quiz, due, course, journey, seasons, deeper, banner, today
    static let order: [HomeSection] = [.account, .shorts, .quiz, .due, .course, .journey, .seasons, .deeper, .banner, .today]
}

/// 홈 「이어서 하기 · 코스」 — 안드로이드 HomeEntrySection 의 lastCourse 줄. 저장은 서재 코스 화면이 한다(LibraryLastCourse, 30일)
enum HomeContinue {
    static func path(courseId: String) -> String { "/library/" + GardenNet.enc(courseId) }
    /// 제목이 비어 있으면 「코스」라고만 쓴다(옛 저장본)
    static func title(_ raw: String) -> String {
        let t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? "코스" : t
    }
}

@MainActor
final class HomeModel: ObservableObject {
    @Published var seasons: [SeasonSlot] = []
    @Published var due = 0
    @Published var today: TodayVerse.Shown? = TodayVerse.cached()
    private let api: ApiClient

    init(api: ApiClient = .shared) { self.api = api }

    func load() async {
        let api = self.api
        async let s = api.get("/api/seasons")
        async let d = api.get("/api/garden/due")
        async let t = TodayVerse.load(api: api)
        await FeatureFlags.shared.refresh()
        // 절기·물 줄 말씀·오늘의 말씀 칸은 덤이다 — 못 불러오면 칸을 숨길 뿐 홈은 그대로 쓴다.
        if case .ok(_, let data) = await s, let slots = ApiClient.decode(SeasonSlots.self, data) {
            seasons = Array(slots.slots.prefix(2))
        }
        if case .ok(_, let data) = await d { due = ApiClient.decode(GardenDue.self, data)?.due ?? 0 }
        if let shown = await t { today = shown }
    }
}

/// 첫 화면 — 안드로이드 1.1.23 HomeScreen 의 배열(HomeTopSection → 퀴즈 → HomeEntrySection):
/// 머리줄 → 계정 줄 → 말씀 쇼츠 카드 → 퀴즈 → 이어서 하기(물 줄 말씀) → 오늘의 말씀 여정 → 절기 → 말씀 더 깊이
/// → (iOS 덧붙임) 오늘의 말씀 · 성경 읽기 · 앱 사용 정보 → 사업자 정보. 순서는 HomeSection.order 가 정하고 ShortsTests 가 잠근다.
/// 다른 작업자 화면으로 가는 단추는 클로저로만 받는다 — 넘기지 않으면(nil) 그 줄을 그리지 않는다.
struct HomeView: View {
    var openQuiz: () -> Void
    var openBible: () -> Void
    /// 물 줄 말씀 목록(안드로이드 /list?kind=due)
    var openDue: (() -> Void)? = nil
    /// 오늘의 말씀 여정(/journey) — 서버 스위치 journey 가 켜졌을 때만 보인다
    var openJourney: (() -> Void)? = nil
    /// 계정 줄(로그인·내 계정) — 설정 탭의 계정 칸
    var openAccount: (() -> Void)? = nil
    /// 오늘의 말씀을 누르면 그 장 — (권 번호, 장)
    var openChapter: ((Int, Int) -> Void)? = nil
    /// 「연 해설 다시 보기」(/list?kind=solved)
    var openSolved: (() -> Void)? = nil
    /// 「오류 제보」(설정의 문제 제보하기)
    var openReport: (() -> Void)? = nil
    /// 말씀 쇼츠(전체 화면)
    var openShorts: (() -> Void)? = nil
    /// 앱 안 경로 열기(배너 단추·「이어서 하기」 코스) — 넘기지 않으면 탭 구조의 경로 열기(RootView.open)로 보낸다(PushRouter 를 거친다)
    var openPath: ((String) -> Void)? = nil

    @StateObject private var model = HomeModel()
    @StateObject private var banners = HomeBannersModel()
    @State private var lastCourse: (id: String, title: String)? = LibraryLastCourse.read()
    @ObservedObject private var auth = AuthModel.shared
    @ObservedObject private var flags = FeatureFlags.shared
    @ObservedObject private var onboarding = Onboarding.shared
    /// 닉네임 확정 창(NicknamePrompt.swift) — 환영 안내 뒤, 홈 팝업 앞
    @ObservedObject private var nicknamePrompt = NicknamePromptModel.shared
    @State private var path = NavigationPath()

    private var plan: HomeEntryPlan {
        .make(due: model.due, journeyFlag: flags.isOn("journey"), hasDue: openDue != nil, hasJourney: openJourney != nil, hasAccount: openAccount != nil)
    }

    /// 무료인가 — 로그인 정보를 받기 전에는 모른다(nil)
    private var free: Bool? {
        guard auth.loaded else { return nil }
        return (auth.user?.plan ?? "").isEmpty
    }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("성경 퀴즈 노트")
                            .font(Bq.display(32, relativeTo: .largeTitle))
                            .foregroundStyle(Bq.title)
                        Text("오늘도 한 구절, 마음에 심어요")
                            .font(.body)
                            .foregroundStyle(Bq.muted)
                    }
                    .padding(.top, 12)

                    ForEach(HomeSection.order, id: \.self) { section($0) }

                    VStack(alignment: .leading, spacing: 10) {
                        Text("성경 읽기").font(Bq.display(22, relativeTo: .title2)).foregroundStyle(Bq.title)
                        Text("개역개정 66권을 장별로 읽어요.").font(.callout).foregroundStyle(Bq.body)
                        Button("성경 펼치기", action: openBible)
                            .buttonStyle(SecondaryButtonStyle())
                    }
                    .bqCard()

                    NavigationLink(value: CommonRoute.help) {
                        HStack {
                            Text("❓ 앱 사용 정보").font(.body.weight(.semibold)).foregroundStyle(Bq.title)
                            Spacer()
                            Text("›").foregroundStyle(Bq.muted)
                        }
                        .padding(.horizontal, 16).frame(minHeight: 48)
                        .background(Bq.softPanel, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                    .accessibilityIdentifier("home.help")

                    // 사업자 정보 — 첫 화면 최하단, 접지 않는다(저작권 고지 포함)
                    HelpBusinessFooter()
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
            .background(Bq.page.ignoresSafeArea())
            .commonDestinations()
            .task {
                async let b: Void = banners.load()
                await model.load()
                if !auth.loaded { await auth.refresh() }
                await b
            }
            .onAppear { lastCourse = LibraryLastCourse.read() }
            .refreshable { await model.load(); await auth.refresh(); await banners.load() }
        }
        .environment(\.bqGo, BqGoAction { p in
            if let r = CommonRoute(path: p) { path.append(r) } else { path = NavigationPath() }
        })
        .overlay {
            if !onboarding.introSeen {
                OnboardingIntroView(free: free) { withAnimation { onboarding.dismissIntro() } }
                    .transition(.opacity)
            } else if auth.loaded, banners.popupOpen, let b = banners.popup {
                // 백오피스 팝업(home_popup) — 환영 안내를 닫은 뒤, 로그인 상태를 읽은 뒤, 실행당 한 번·이 기기에서 처음 한 번
                HomeBannerPopup(banner: b, go: { p in withAnimation { banners.dismiss(b, placement: BannerRules.popup, forever: false) }; go(p) }) { forever in
                    withAnimation { banners.dismiss(b, placement: BannerRules.popup, forever: forever) }
                }
                .transition(.opacity)
            }
        }
        // 닉네임 확정 창 — 로그인 회원이 아직 안 정했으면 이 기기·이 계정에 처음 한 번(환영 안내를 닫은 뒤, 홈 팝업이 떠 있지 않을 때).
        // 팝업보다 먼저 연다(팝업은 600ms 쉬고 다시 확인하므로 이 창이 떠 있으면 닫힌 뒤로 미뤄진다)
        .task(id: nicknameTrigger) {
            guard onboarding.introSeen, auth.loaded, !banners.popupOpen else { return }
            nicknamePrompt.offerFirstIfNeeded()
        }
        // 팝업은 조건이 갖춰진 뒤 잠깐 쉬고 연다 — 같은 순간에 열리는 다른 판(환영 안내·닉네임 창)이 먼저 자리를 잡게(안드로이드와 같은 600ms)
        .task(id: popupTrigger) {
            guard onboarding.introSeen, auth.loaded, banners.popup != nil, !banners.popupOpen, !nicknamePrompt.isPresented else { return }
            try? await Task.sleep(nanoseconds: 600_000_000)
            guard !Task.isCancelled, onboarding.introSeen, !nicknamePrompt.isPresented else { return }
            withAnimation { banners.openPopup() }
        }
        .bqAppearance()
    }

    private var popupTrigger: String {
        "\(onboarding.introSeen)|\(auth.loaded)|\(banners.popup.map(BannerRules.key) ?? "-")|\(nicknamePrompt.isPresented)"
    }

    private var nicknameTrigger: String {
        "\(onboarding.introSeen)|\(auth.loaded)|\(auth.user?.userCode ?? "-")|\(auth.user?.nicknameLocked.map(String.init) ?? "-")|\(banners.popupOpen)"
    }

    /// 앱 안 경로로 — 공통 화면(도움말·약관 등)은 이 탭 안에 쌓고, 나머지는 탭 구조의 경로 열기로
    private func go(_ p: String) {
        if let r = CommonRoute(path: p) { path.append(r); return }
        if let open = openPath { open(p) } else { PushRouter.shared.open(url: p) }
    }

    @ViewBuilder
    private func section(_ s: HomeSection) -> some View {
        switch s {
        case .account: accountRow
        case .shorts: if let open = openShorts { ShortsCoverCard(onOpen: open) }
        case .quiz: quizCard
        case .due: dueRow
        case .course: courseRow
        case .journey: journeyRow
        case .seasons: seasonsCard
        case .deeper: if auth.loaded { deeperCard }
        case .banner: if auth.loaded && onboarding.introSeen { HomeBannerCard(model: banners, go: go) }
        case .today: if let t = model.today { todayCard(t) }
        }
    }

    private var quizCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("빈칸 퀴즈").font(Bq.display(22, relativeTo: .title2)).foregroundStyle(Bq.title)
            Text("구절의 핵심 단어를 골라 채우며 말씀을 외워요. 하루 몇 문제면 충분해요.")
                .font(.callout).foregroundStyle(Bq.body)
            Button("오늘의 문제 풀기", action: openQuiz)
                .buttonStyle(PrimaryButtonStyle())
                .accessibilityIdentifier("home.startQuiz")
        }
        .bqCard()
    }

    @ViewBuilder
    private var accountRow: some View {
        let p = plan
        if auth.loaded, p.showAccount, let open = openAccount {
            VStack(alignment: .leading, spacing: 6) {
                let nick = auth.user.map { $0.nickname ?? "성도" }
                Button(action: open) {
                    HStack(spacing: 8) {
                        Text("👤")
                        Text(nick ?? "로그인").font(.body.weight(.bold)).lineLimit(1)
                        Text("›").foregroundStyle(Bq.muted)
                    }
                    .foregroundStyle(Bq.title)
                    .padding(.leading, 16).padding(.trailing, 14).frame(minHeight: 44)
                    .background(Bq.card.opacity(0.65), in: Capsule())
                    .shadow(color: .black.opacity(0.06), radius: 1, y: 1)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(nick.map { "내 계정 — \($0)" } ?? "로그인")
                if auth.user == nil {
                    (Text("지금 푸는 기록과 달란트는 ") + Text("이 기기에").bold() + Text(" 쌓여요. 로그인하면 계정으로 옮겨져 다른 기기에서도 이어서 볼 수 있어요."))
                        .font(.body).foregroundColor(Bq.muted)
                }
            }
        }
    }

    @ViewBuilder
    private var dueRow: some View {
        if plan.showDue, let open = openDue {
            entryRow(action: open) {
                Text("💧 이어서 하기 · ").foregroundColor(Bq.muted) + Text("물 줄 말씀 \(model.due)개").bold() + Text("가 기다려요").foregroundColor(Bq.muted)
            }
            .accessibilityIdentifier("home.due")
        }
    }

    @ViewBuilder
    private var courseRow: some View {
        if let c = lastCourse {
            entryRow(action: { go(HomeContinue.path(courseId: c.id)) }) {
                Text("이어서 하기 · ").foregroundColor(Bq.muted) + Text(HomeContinue.title(c.title)).bold()
            }
            .accessibilityIdentifier("home.course")
        }
    }

    @ViewBuilder
    private var journeyRow: some View {
        if plan.showJourney, let open = openJourney {
            Button(action: open) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("오늘의 말씀 여정").font(.body.weight(.bold)).foregroundStyle(Bq.title)
                    Text("읽고 이해하고 외우고 적용하기 · 5~10분 · 언제든 이어가기").font(.body).foregroundStyle(Bq.muted)
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Bq.softPanel, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Bq.line, lineWidth: 1))
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("home.journey")
        }
    }

    @ViewBuilder
    private var seasonsCard: some View {
        if !model.seasons.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(Array(model.seasons.enumerated()), id: \.element.id) { i, s in
                    HStack(spacing: 8) {
                        Text(s.emoji)
                        // Text 이어 붙이기의 색은 iOS 16 에서 foregroundColor 만 된다(foregroundStyle 은 17+)
                        Text("\(s.lead(position: i)) · ").foregroundColor(Bq.muted)
                            + Text(s.name).foregroundColor(Bq.title).bold()
                            + Text(" · \(s.line)").foregroundColor(Bq.muted)
                    }
                    .font(.subheadline)
                    .accessibilityElement(children: .combine)
                }
            }
            .bqCard()
        }
    }

    private func entryRow(action: @escaping () -> Void, label: () -> Text) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                label().font(.body).foregroundColor(Bq.title)
                Spacer(minLength: 0)
                Text("→").foregroundStyle(Bq.muted)
            }
            .padding(.horizontal, 16).padding(.vertical, 10)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .background(Bq.softPanel, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private func todayCard(_ t: TodayVerse.Shown) -> some View {
        let content = VStack(alignment: .leading, spacing: 6) {
            Text("오늘의 말씀").font(Bq.display(19, relativeTo: .headline)).foregroundStyle(Bq.title)
            Text(t.text).font(.body).foregroundStyle(Bq.body).fixedSize(horizontal: false, vertical: true)
            Text(t.reference).font(.footnote).foregroundStyle(Bq.muted)
        }
        .bqCard()
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("home.todayVerse")
        return Group {
            if let open = openChapter {
                Button { open(t.bookId, t.chapter) } label: { content }.buttonStyle(.plain)
                    .accessibilityHint("그 장을 열어요")
            } else {
                content
            }
        }
    }

    /// 안드로이드 DeeperEntryCard — 앱 호스트는 소비 전용이라 「구독 안내」 링크는 그리지 않는다
    private var deeperCard: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("📖 말씀 더 깊이 — 구절 해설").font(.body.weight(.bold)).foregroundStyle(Bq.title).accessibilityAddTraits(.isHeader)
            Text(free ?? true
                 ? "문제를 풀면 결과 아래에서 열려요 · 무료 3구절 맛보기(준비된 해설만) · 이용권이 있는 계정은 새 해설 하루 5구절"
                 : "문제를 풀면 결과 아래에서 열려요 · 구독 이용 중: 새 해설 하루 5구절 · 한 번 연 해설은 계속 다시 보기")
                .font(.body).foregroundStyle(Bq.body)
            if openSolved != nil || openReport != nil {
                HStack(spacing: 12) {
                    if let s = openSolved { Button("연 해설 다시 보기", action: s).font(.body.weight(.semibold)) }
                    if let r = openReport { Button("오류 제보", action: r).font(.body) }
                }
                .foregroundStyle(Bq.accentStrong)
                .buttonStyle(.plain)
                .frame(minHeight: 44)
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Bq.card.opacity(0.7), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Bq.line.opacity(0.7), lineWidth: 1))
    }
}
