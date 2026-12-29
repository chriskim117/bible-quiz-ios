import SwiftUI
import UserNotifications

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

/// 홈 칸의 순서 — 안드로이드 HomeScreen: 머리줄 → HomeTopSection(계정 줄·쇼츠 카드) → **퀴즈(첫 문제가 열린 상태)** → HomeEntrySection
/// (이어서 하기: 물 줄 말씀 → 마지막 코스 · 여정 · 절기 · 말씀 더 깊이 · 배너 카드) → 사업자 정보.
/// 예전 iOS 에만 있던 칸(오늘의 말씀·성경 읽기 카드·「❓ 앱 사용 정보」 줄)은 2026-12-09 에 뺐다 — 앱 사용 정보는 머리줄의 「?」.
enum HomeSection: CaseIterable, Hashable {
    case account, newYearWord, shorts, eventCard, quiz, due, course, journey, seasons, deeper, banner
    /// 퀴즈 위(모드 단추 위) — 받지 않은 이벤트 카드는 쇼츠 바로 아래(12-15 사용자 지시, 안드로이드 afterShorts).
    /// 2027 신년 말씀 뽑기 배너는 말씀 쇼츠 배너 바로 위(2026-12-15 명세 ①)
    static let top: [HomeSection] = [.account, .newYearWord, .shorts, .eventCard]
    /// 퀴즈 아래(문제 카드·「다음 문제」 아래)
    static let bottom: [HomeSection] = [.due, .course, .journey, .seasons, .deeper, .banner]
    static let order: [HomeSection] = top + [.quiz] + bottom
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
    private let api: ApiClient

    init(api: ApiClient = .shared) { self.api = api }

    /// 절기 줄 — 서버가 준 만큼 그린다(안드로이드 SeasonSlotsRow 는 slots 를 자르지 않는다. 예전 iOS 는 두 줄로 잘랐다)
    nonisolated static func seasonRows(_ reply: SeasonSlots) -> [SeasonSlot] { reply.slots }

    func load() async {
        let api = self.api
        async let s = api.get("/api/seasons")
        async let d = api.get("/api/garden/due")
        await FeatureFlags.shared.refresh()
        // 절기·물 줄 말씀 칸은 덤이다 — 못 불러오면 칸을 숨길 뿐 홈은 그대로 쓴다.
        if case .ok(_, let data) = await s, let slots = ApiClient.decode(SeasonSlots.self, data) {
            seasons = Self.seasonRows(slots)
        }
        if case .ok(_, let data) = await d { due = ApiClient.decode(GardenDue.self, data)?.due ?? 0 }
    }
}

/// 첫 화면 — 안드로이드 HomeScreen(quiz 를 넘긴 배열): 머리줄(로고·제목·부제·「?」) → 계정 줄 → 2027 신년 말씀 배너 → 말씀 쇼츠 카드
/// → **퀴즈(첫 문제가 열린 상태, QuizView 의 홈 모드)** → 이어서 하기(물 줄 말씀·코스) → 오늘의 말씀 여정 → 절기 → 말씀 더 깊이 → 배너 → 사업자 정보.
/// 순서는 HomeSection 이 정하고 ShortsTests 가 잠근다. 퀴즈 진입 링크(/quiz·/recite·구절 집은 진입)는 RootView 가 [launch] 를 바꿔 같은 자리에 연다.
/// 다른 작업자 화면으로 가는 단추는 클로저로만 받는다 — 넘기지 않으면(nil) 그 줄을 그리지 않는다.
struct HomeView: View {
    /// 홈 퀴즈 한 판 — 바뀌면(id) 새 진입으로 다시 연다(안드로이드 HomeEntryRouting.quizEntry)
    var launch = QuizLaunch()
    /// 물 줄 말씀 목록(안드로이드 /list?kind=due)
    var openDue: (() -> Void)? = nil
    /// 오늘의 말씀 여정(/journey) — 서버 스위치 journey 가 켜졌을 때만 보인다
    var openJourney: (() -> Void)? = nil
    /// 계정 줄 — 로그인했으면 /account, 아니면 /login(안드로이드 HomeTopSection)
    var openAccount: (() -> Void)? = nil
    /// 「연 해설 다시 보기」(/list?kind=solved)
    var openSolved: (() -> Void)? = nil
    /// 말씀 쇼츠(전체 화면)
    var openShorts: (() -> Void)? = nil
    /// 앱 안 경로 열기(배너 단추·「이어서 하기」 코스) — 넘기지 않으면 탭 구조의 경로 열기(RootView.open)로 보낸다(PushRouter 를 거친다)
    var openPath: ((String) -> Void)? = nil
    /// 「함께」 미리 보기 회원(판정 true)에게만 넘긴다 — 머리줄 「?」가 톱니가 되어 「도움말·설정」을 연다. nil 이면 예전 그대로 「?」→앱 사용 정보
    var openHelpSettings: (() -> Void)? = nil

    @ObservedObject private var switches = AppSwitches.shared
    @StateObject private var model = HomeModel()
    @StateObject private var banners = HomeBannersModel()
    /// 2027 신년 말씀 뽑기 — 홈 배너·뽑기 화면·내 계정 보관함이 같은 값을 본다(NewYearWord.swift)
    @ObservedObject private var newYearWord = NewYearWordModel.shared
    /// 서버가 정하는 카드·순서(AppHome.swift)
    @ObservedObject private var appHome = AppHome.shared
    @State private var newYearWordDraw = false
    @State private var newYearWordOffer = false
    @State private var lastCourse: (id: String, title: String)? = LibraryLastCourse.read()
    @ObservedObject private var auth = AuthModel.shared
    @ObservedObject private var flags = FeatureFlags.shared
    @ObservedObject private var onboarding = Onboarding.shared
    /// 첫 실행 순서(2026-12-21 사용자 결정) — 처음 답하기 전에는 창을 띄우지 않는다
    @ObservedObject private var firstRun = FirstRun.shared
    /// 닉네임 확정 창(NicknamePrompt.swift) — 환영 안내 뒤, 홈 팝업 앞
    @ObservedObject private var nicknamePrompt = NicknamePromptModel.shared
    /// 로그인 직후·초대 착륙 상자(HomeLanding.swift) — 안드로이드 HomeTopSection 맨 위
    @ObservedObject private var landing = HomeLandingModel.shared
    /// 알림 사전 안내(1.2.3, SignupNudge.swift 의 PushPrime) — 창은 RootView 가 띄운다(PushPrimeGate)
    @State private var path = NavigationPath()
    /// 다시 보일 때 새로 읽기(안드로이드 OnReturn) — 첫 등장은 .task 가 읽는다
    @State private var appeared = false
    @State private var bannersAt: Date?
    /// 첫 읽기를 이미 했는가 — 탭에 돌아올 때 .task 가 다시 돌아도 onAppear(refreshOnReturn) 하나만 읽는다(12-15 반응 시간)
    @State private var started = false
    /// 계정 줄의 지난 모습 — 로그인 정보를 받기 전 자리를 먼저 잡는다(받으면 늘 서버 값으로 덮는다)
    @State private var accountSnapshot: HomeAccountSnapshot? = HomeAccountSnapshot.read()
    @Environment(\.scenePhase) private var scenePhase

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
            QuizView(entry: launch.entry, focusFirstCard: launch.focus,
                     home: QuizHomeSlots(top: AnyView(topSection), bottom: AnyView(bottomSection),
                                         footer: AnyView(HelpBusinessFooter()),
                                         help: { if let open = openHelpSettings { open() } else { path.append(CommonRoute.help) } },
                                         helpSettings: openHelpSettings != nil))
            .id(launch.id)
            .commonDestinations()
            .task {
                // .task 는 탭에 돌아올 때마다 다시 돈다 — 돌아올 때는 onAppear 의 refreshOnReturn 이 맡는다(요청이 두 번 나가지 않게)
                guard !started else { return }
                started = true
                bannersAt = Date()
                // 로그인·홈 값·배너를 함께 보낸다 — 예전엔 계정 줄이 절기·물 줄 말씀·스위치를 다 받은 뒤에야 생겨 아래가 밀렸다
                async let b: Void = banners.load()
                async let m: Void = model.load()
                async let n: Void = newYearWord.load()
                async let t: Void = DailyTriviaModel.shared.load()
                if !auth.loaded { await auth.refresh(shared: true) }
                saveAccountSnapshot()
                await m
                await b
                await n
                await t
            }
            .onAppear {
                // 한 번 보인 로그인·초대 상자는 다시 돌아오면 걷는다
                landing.homeAppeared()
                lastCourse = LibraryLastCourse.read()
                // 다른 화면·탭에서 돌아오면 로그인·물 줄 말씀·스위치를 다시 읽는다 — 퀴즈에서 물을 주고 오면 줄이 바로 바뀌어야 한다(안드로이드 HomeScreen OnReturn(vm::refresh))
                if appeared { Task { await refreshOnReturn() } }
                appeared = true
            }
            .onDisappear { landing.homeDisappeared() }
            .onChange(of: scenePhase) { p in
                if p == .active, appeared { Task { await refreshOnReturn() } }
            }
            .refreshable {
                async let m: Void = model.load()
                async let a: Void = auth.refresh()
                async let b: Void = banners.load()
                async let n: Void = newYearWord.load()
                _ = await (m, a, b, n)
                saveAccountSnapshot()
            }
            // 로그인 뒤(§11-2 ③) — 손님이 이벤트 화면에서 「가입하고 한 달 무료 받기」를 눌렀으면 배너를 다시 읽어 같은 이벤트를 바로 퀴즈로 다시 연다
            .onChange(of: auth.user?.userCode) { code in
                // 신년 말씀은 사람 것 — 로그인·로그아웃·계정 바꿈이면 다시 묻는다
                if newYearWord.userChanged(code) { Task { await newYearWord.load() } }
                guard code != nil else { landing.signedOut(); return }
                Task { await resumeEventAfterLogin() }
            }
            // 2027 신년 말씀 뽑기 화면(③) — 이벤트 전체 화면과 다른 칸에 붙인다(한 칸에 둘을 붙이면 하나가 안 뜬다)
            .fullScreenCover(isPresented: $newYearWordDraw) {
                NewYearWordDrawScreen(model: newYearWord,
                                      close: { newYearWordDraw = false },
                                      login: { newYearWordDraw = false; newYearWordLater { go("/login") } },
                                      locker: {
                                          newYearWordDraw = false
                                          newYearWord.openLockerOnce = true
                                          newYearWordLater { go("/account") }
                                      })
                    .bqAppearance()
            }
            // 구독 회원 아님 안내(⑤)
            .sheet(isPresented: $newYearWordOffer) {
                NewYearWordOfferSheet(loggedIn: auth.user != nil,
                                      login: { newYearWordOffer = false; newYearWordLater { go("/login") } },
                                      close: { newYearWordOffer = false },
                                      afterSubscribe: {
                                          Task {
                                              await auth.refresh()
                                              _ = newYearWord.userChanged(auth.user?.userCode)
                                              await newYearWord.load()
                                              // 구독이 열렸으면 안내를 닫고 바로 뽑기 화면으로
                                              if newYearWord.banner == .draw {
                                                  newYearWordOffer = false
                                                  newYearWordLater { newYearWordDraw = true }
                                              }
                                          }
                                      })
                    .bqAppearance()
            }
        }
        .environment(\.bqGo, BqGoAction { p in
            if let r = CommonRoute(path: p) { path.append(r) }
            else if AppRoute.isWeb(p) { go(p) } // 앱에 없는 우리 주소는 웹 화면으로(12-29)
            else { path = NavigationPath() }
        })
        .overlay {
            if !onboarding.introSeen, firstRun.answered {
                OnboardingIntroView(free: free) { withAnimation { onboarding.dismissIntro() } }
                    .transition(.opacity)
            } else if auth.loaded, banners.popupOpen, !banners.eventOpen, let b = banners.popup {
                // 백오피스 팝업(home_popup) — 환영 안내를 닫은 뒤, 로그인 상태를 읽은 뒤, 실행당 한 번·이 기기에서 처음 한 번
                HomeBannerPopup(banner: b, go: { p in withAnimation { banners.dismiss(b, placement: BannerRules.popup, forever: false) }; go(p) }) { forever in
                    withAnimation { banners.dismiss(b, placement: BannerRules.popup, forever: forever) }
                }
                .transition(.opacity)
            }
        }
        // 오픈 이벤트 전체 화면(§11-2 ①) — 아래 판이 아니라 화면 전체를 덮는다. 첫 방문 환영 안내보다 먼저(안내는 그 밑에서 기다렸다가 닫으면 이어진다)
        .fullScreenCover(isPresented: Binding(get: { banners.eventOpen }, set: { if !$0 { banners.closeEvent() } })) {
            if let b = banners.shownEvent {
                PromoEventFullScreen(model: banners, banner: b, loggedIn: auth.user != nil,
                                     go: { p in banners.closeEvent(); go(p) },
                                     signup: { code in signupForEvent(code) },
                                     close: { banners.closeEvent() })
                    .bqAppearance()
            }
        }
        // 로그인 뒤 「이어서 받기」 대상이 아니었다 — 한 번 안내하고 「확인」으로 닫는다(안드로이드 ResumeNotice). 이벤트 화면이 떠 있지 않을 때만
        .alert(PromoRules.resumeNoticeTitle, isPresented: Binding(get: { banners.resumeNotice != nil && !banners.eventOpen },
                                                               set: { if !$0 { banners.clearResumeNotice() } })) {
            Button(PromoRules.resumeNoticeOk, role: .cancel) { banners.clearResumeNotice() }
        } message: {
            Text(banners.resumeNotice ?? "")
        }
        // 이벤트 전체 화면은 환영 안내를 기다리지 않는다 — 로그인 상태(손님·회원)를 읽은 뒤, 닉네임 창이 떠 있지 않을 때
        .task(id: eventTrigger) {
            // 손님은 처음 맞힌 뒤에만(FirstRun.popupAllowed, 12-27 되돌림)
            guard auth.loaded, banners.eventPopup != nil, !banners.eventOpen, !banners.resuming, !nicknamePrompt.isPresented,
                  popupAllowed else { return }
            try? await Task.sleep(nanoseconds: 300_000_000)
            guard !Task.isCancelled, !nicknamePrompt.isPresented, !banners.resuming else { return }
            banners.openEvent(loggedIn: auth.user != nil)
        }
        // 닉네임 확정 창 — 로그인 회원이 아직 안 정했으면 이 기기·이 계정에 처음 한 번(환영 안내를 닫은 뒤, 홈 팝업·이벤트 화면이 떠 있지 않을 때).
        // 팝업보다 먼저 연다(팝업은 600ms 쉬고 다시 확인하므로 이 창이 떠 있으면 닫힌 뒤로 미뤄진다). 이벤트 화면은 닉네임 창보다 먼저(§11-2 ⑦)
        .task(id: nicknameTrigger) {
            guard onboarding.introSeen, auth.loaded, !banners.popupOpen, !banners.eventOpen, !banners.resuming,
                  !banners.eventWaiting(loggedIn: auth.user != nil) else { return }
            nicknamePrompt.offerFirstIfNeeded()
        }
        // 팝업은 조건이 갖춰진 뒤 잠깐 쉬고 연다 — 같은 순간에 열리는 다른 판(환영 안내·닉네임 창)이 먼저 자리를 잡게(안드로이드와 같은 600ms)
        .task(id: popupTrigger) {
            guard onboarding.introSeen, auth.loaded, popupAllowed, banners.popup != nil, !banners.popupOpen, !banners.eventOpen, !nicknamePrompt.isPresented else { return }
            try? await Task.sleep(nanoseconds: 600_000_000)
            guard !Task.isCancelled, onboarding.introSeen, !nicknamePrompt.isPresented, !banners.eventOpen else { return }
            withAnimation { banners.openPopup() }
        }
        // 알림 첫 질문 — 앱을 켜자마자 묻지 않고(AppDelegate), 처음 맞힌 뒤 창이 모두 닫히면 한 번(PushFirstRun 이 한 번만 묻는다)
        .task(id: pushAskReady) {
            guard pushAskReady else { return }
            try? await Task.sleep(nanoseconds: 800_000_000)
            guard !Task.isCancelled, pushAskReady else { return }
            // 1.2.3(12-23): 시스템 창 앞에 사전 안내(PushPrime) — 「좋아요」일 때만 시스템 창. 이미 허용된 기기는 창 없이 등록만
            let status = PushPermission(await UNUserNotificationCenter.current().notificationSettings().authorizationStatus)
            if PushPrime.shouldShow(asked: PushPrefs.autoAsked, enabled: PushPrefs.enabled, notAsked: status == .notAsked) { PushPrimeGate.shared.open() }
            else { await PushFirstRun.onLaunch() }
        }
        .bqAppearance()
    }

    /// 돌아왔을 때 — 홈 값은 늘, 배너는 30초 안에 돌아오면 건너뛴다(안드로이드 OnReturn(ReturnGap.BROWSE_MS) { banners.load() })
    private func refreshOnReturn() async {
        let now = Date()
        let loadBanners = HomeReturn.due(last: bannersAt, now: now, minGap: HomeReturn.browseGap)
        if loadBanners { bannersAt = now }
        // 홈 값·로그인(·배너)을 함께 보낸다
        async let m: Void = model.load()
        async let a: Void = auth.refresh(shared: true)
        async let n: Void = newYearWord.load()
        async let t: Void = DailyTriviaModel.shared.load()
        if loadBanners { await banners.load() }
        _ = await (m, a, n, t)
        saveAccountSnapshot()
    }

    /// 받은 계정 줄을 기기에 둔다 — 다음 실행에서 로그인 정보를 받기 전 같은 자리를 먼저 그린다
    private func saveAccountSnapshot() {
        guard auth.loaded else { return }
        let snap = HomeAccountSnapshot.make(auth.user)
        accountSnapshot = snap
        snap.write()
    }

    private var popupTrigger: String {
        "\(onboarding.introSeen)|\(auth.loaded)|\(banners.popup.map(BannerRules.key) ?? "-")|\(nicknamePrompt.isPresented)|\(banners.eventOpen)|\(popupAllowed)"
    }

    /// 이벤트 전체 화면·홈 팝업을 띄워도 되는가 — 손님은 처음 맞힌 뒤
    private var popupAllowed: Bool {
        FirstRun.popupAllowed(loggedIn: auth.user != nil, correct: firstRun.correct, graded: firstRun.graded)
    }

    private var nicknameTrigger: String {
        "\(onboarding.introSeen)|\(auth.loaded)|\(auth.user?.userCode ?? "-")|\(auth.user?.nicknameLocked.map(String.init) ?? "-")|\(banners.popupOpen)|\(banners.eventOpen)|\(banners.resuming)|\(banners.eventPopup.map(BannerRules.key) ?? "-")"
    }

    private var eventTrigger: String {
        "\(auth.loaded)|\(auth.user?.userCode ?? "-")|\(banners.eventPopup.map(BannerRules.key) ?? "-")|\(banners.eventOpen)|\(banners.resuming)|\(nicknamePrompt.isPresented)|\(popupAllowed)"
    }

    /// 알림 첫 질문(2026-12-21) — 처음 맞히고, 환영 안내·이벤트 화면·팝업·닉네임 창이 모두 닫혔을 때
    /// 운영 스위치로 끈 동안은 묻지도, 물은 것으로 적지도 않는다
    private var pushAskReady: Bool {
        switches.isOn("pushPrime") && FirstRun.pushAskReady(correct: firstRun.correct, introSeen: onboarding.introSeen,
                              overlayOpen: banners.eventOpen || banners.popupOpen || nicknamePrompt.isPresented || banners.resuming)
    }

    /// 손님의 「가입하고 한 달 무료 받기」 — 이어서 받기 표(30분)를 남기고 로그인 화면으로
    private func signupForEvent(_ code: String) {
        banners.startSignup(code: code)
        go("/login")
    }

    /// 로그인 뒤 이어서 받기 — 같은 이벤트가 오면 로그인 화면을 걷고 전체 화면을 다시 연다(로그인 화면은 홈 스택 위에 쌓여 있다)
    private func resumeEventAfterLogin() async {
        guard await banners.prepareResume() else { return }
        path = NavigationPath()
        // 스택을 걷는 움직임과 전체 화면 올림이 겹치지 않게 잠깐 쉰다
        try? await Task.sleep(nanoseconds: 400_000_000)
        banners.openResumed()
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
        case .newYearWord:
            NewYearWordHomeBanner(model: newYearWord) { b in
                switch b {
                case .draw, .drawn: newYearWordDraw = true
                case .locked: newYearWordOffer = true
                case .hidden: break
                }
            }
            .bqSwitchHidden("newYearWord")
        case .shorts: if let open = openShorts { ShortsCoverCard(onOpen: open).bqSwitchHidden("shorts") }
        case .quiz: EmptyView() // 퀴즈는 QuizView 자체다(홈 모드)
        case .due: dueRow
        case .course: courseRow.bqSwitchHidden("library")
        case .journey: journeyRow.bqSwitchHidden("journey")
        case .seasons: seasonsCard.bqSwitchHidden("seasons")
        case .deeper: if auth.loaded { deeperCard }
        case .eventCard:
            if auth.loaded && onboarding.introSeen {
                HomeBannerCard(model: banners, go: go, loggedIn: auth.user != nil, signup: { signupForEvent($0) }, top: true)
            }
        case .banner:
            if auth.loaded && onboarding.introSeen {
                HomeBannerCard(model: banners, go: go, loggedIn: auth.user != nil, signup: { signupForEvent($0) })
            }
        }
    }

    private var homeLayout: AppHomeLayout { appHome.layout(member: auth.loaded ? auth.user != nil : nil) }

    @ViewBuilder
    private func cell(_ c: AppHomeCell) -> some View {
        switch c {
        case .card(let item): AppHomeCard(item: item, go: go)
        case .builtin(let b):
            switch b {
            // 오늘의 성경 상식(1.2.3, DailyTrivia.swift) — 서버 스위치가 꺼져 있으면 높이 0
            case .trivia: DailyTriviaCard(go: go)
            case .newYearWord: section(.newYearWord)
            case .shorts: section(.shorts)
            case .due: section(.due)
            case .course: section(.course)
            case .journey: section(.journey)
            case .season: section(.seasons)
            }
        }
    }

    /// 퀴즈 위 — (로그인 직후·초대 착륙 상자) · 계정 줄·쇼츠 카드. 상자는 방금 한 일의 답이라 머리줄 바로 아래(안드로이드 HomeTopSection)
    private var topSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HomeLandingBoxes(model: landing, nickname: auth.user?.nickname)
            section(.account)
            // 가입 다시 권하기(1.2.3, SignupNudge.swift) — 맞힌 손님에게 하루 한 번까지
            if auth.loaded && auth.user == nil { SignupNudgeCard(loggedIn: false) { go("/login") }.bqSwitchHidden("signupNudge") }
            // 상식·신년 말씀·쇼츠 — 순서·숨김·사이에 끼는 카드는 서버가 정한다(AppHome). 받은 것이 없으면 예전 순서 그대로
            ForEach(homeLayout.top) { cell($0) }
            section(.eventCard)
        }
    }

    /// 퀴즈 아래 — 진입 줄·여정·절기·말씀 더 깊이·배너
    private var bottomSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            // 물 줄 말씀·코스·여정·절기 — 위와 같다(AppHome)
            ForEach(homeLayout.bottom) { cell($0) }
            section(.deeper)
            section(.banner)
        }
    }

    @ViewBuilder
    private var accountRow: some View {
        let p = plan
        if p.showAccount, let open = openAccount {
            if auth.loaded {
                accountChip(nick: auth.user.map { $0.nickname ?? "성도" }, open: open)
            } else if let snap = accountSnapshot {
                // 로그인 정보를 받는 동안 — 지난번 모습으로 자리만 잡는다(누르지 않는다, 받으면 바로 서버 값으로 바뀐다)
                accountChip(nick: snap.nickname, open: {})
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
    }

    private func accountChip(nick: String?, open: @escaping () -> Void) -> some View {
        // 손님 안내는 칩 오른쪽 한 줄(2026-12-24 「홈 첫 화면 덜어내기」 — 예전엔 칩 아래 두 줄 문단). 좁으면 글만 줄바꿈되고 칩은 밀리지 않는다
        HStack(alignment: .center, spacing: 10) {
            Button(action: open) {
                HStack(spacing: 8) {
                    Image(systemName: "person").font(.system(size: 17, weight: .semibold)) // 이모지는 검게 그려진다 — 칩 글자색(흰색)을 따르는 기호로(12-09)
                    Text(nick ?? "로그인").font(.body.weight(.bold)).lineLimit(1)
                    Text("›").opacity(0.75)
                }
                // 12-10 사용자 지시: 빈칸 퀴즈 탭이 쓰던 초록(웹 bg-sage-500 text-white · 안드 Sage500)
                .foregroundStyle(Color.white)
                .padding(.leading, 16).padding(.trailing, 14).frame(minHeight: 44)
                .background(Bq.rgb(0x5F7D58), in: Capsule())
                .shadow(color: .black.opacity(0.12), radius: 2, y: 1)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(nick.map { "내 계정 — \($0)" } ?? "로그인")
            .layoutPriority(1)
            if nick == nil {
                Text(HomeGuestCopy.loginHint)
                    .font(.subheadline).foregroundStyle(Bq.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("home.guestHint")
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
                HStack(spacing: 12) {
                    // 확정안 — 말씀·읽기 줄은 잎 바탕 색 원 아이콘(홈은 구조를 그대로 두고 아이콘만 더한다)
                    BqIconCircle(systemName: "book", tone: .word)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("오늘의 말씀 여정").font(.body.weight(.bold)).foregroundStyle(Bq.title)
                        Text("읽고 이해하고 외우고 적용하기 · 5~10분 · 언제든 이어가기").font(.body).foregroundStyle(Bq.muted)
                    }
                    Spacer(minLength: 0)
                    GoPill()
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Bq.softPanel, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Bq.line, lineWidth: 1))
            }
            .buttonStyle(GoRowButtonStyle())
            .accessibilityIdentifier("home.journey")
        }
    }

    @ViewBuilder
    private var seasonsCard: some View {
        // 안드로이드 SeasonSlotsRow — 한 상자 안에 두 줄, 줄마다 누르면 그 절기 화면(대림절은 /advent), 끝에 GO 알약(12-15, 옛 「›」), 줄 사이 구분선
        if !model.seasons.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(model.seasons.enumerated()), id: \.element.id) { i, s in
                    if i > 0 { Divider().overlay(Bq.line) }
                    Button { go(s.path) } label: {
                        HStack(spacing: 12) {
                            Text(s.emoji)
                            // Text 이어 붙이기의 색은 iOS 16 에서 foregroundColor 만 된다(foregroundStyle 은 17+)
                            (Text("\(s.lead(position: i)) · ").foregroundColor(Bq.muted)
                                + Text(s.name).foregroundColor(Bq.title).bold()
                                + Text(" · \(s.line)").foregroundColor(Bq.muted))
                                .lineLimit(1)
                                .truncationMode(.tail)
                            Spacer(minLength: 0)
                            GoPill()
                        }
                        .font(.body)
                        .padding(.horizontal, 16).padding(.vertical, 10)
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(GoRowButtonStyle())
                    .accessibilityElement(children: .combine)
                    .accessibilityHint("\(s.name) 열기")
                    .accessibilityIdentifier("home.season.\(i)")
                }
            }
            .background(Bq.softPanel, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
    }

    private func entryRow(action: @escaping () -> Void, label: () -> Text) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                label().font(.body).foregroundColor(Bq.title)
                Spacer(minLength: 0)
                GoPill()
            }
            .padding(.horizontal, 16).padding(.vertical, 10)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .background(Bq.softPanel, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(GoRowButtonStyle())
    }

    /// 「말씀 더 깊이」(말씀 순환 1-7) — 여기서는 열 수 없는 안내 카드를 지우고, 연 해설이 있을 때만 한 줄 링크를 둔다.
    /// 해설은 퀴즈 결과·구절 카드에서 연다
    @ViewBuilder private var deeperCard: some View {
        if HomeDeeper.hasOpened() {
            // 안드로이드 OpenedCommentaryLink — 굵은 밑줄 글자 링크(BqTextLink strong). 상자·「→」 없이 왼쪽 끝을 본문에 맞춘다
            Button { if let s = openSolved { s() } else { go(HomeDeeper.path) } } label: {
                Text(HomeDeeper.label).font(.body.weight(.semibold)).underline()
                    .foregroundStyle(Bq.accentStrong)
                    .frame(minHeight: 48, alignment: .leading)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("home.deeper")
        }
    }
}

/// 돌아왔을 때 다시 읽을지 — 안드로이드 ReturnGap.due(minGapMs 0 이면 늘, 아니면 그 시간이 지났을 때). 처음 읽은 적이 없으면 읽는다
/// 홈 계정 줄의 지난 모습(12-15 반응 시간) — 첫 그림이 /api/auth/me 를 기다리면 계정 줄이 늦게 생겨 아래가 밀렸다.
/// 기다리는 동안 보일 그림일 뿐이고 홈은 언제나 서버에 다시 묻는다. 주인(자격 쿠키 해시)별 ScreenSnapshotStore 에 둔다 — 로그아웃·탈퇴 때 지워진다.
struct HomeAccountSnapshot: Codable, Equatable {
    /// 계정 줄 글자 — nil 이면 손님(「로그인」)
    var nickname: String?

    static let key = "home-account"

    static func make(_ user: MeResponse.User?) -> HomeAccountSnapshot {
        HomeAccountSnapshot(nickname: user.map { $0.nickname ?? "성도" })
    }

    static func decode(_ data: Data) -> HomeAccountSnapshot? { try? JSONDecoder().decode(HomeAccountSnapshot.self, from: data) }
    func encoded() -> Data? { try? JSONEncoder().encode(self) }

    static func read(store: ScreenSnapshotStore = .shared, origin: URL = ApiClient.shared.origin) -> HomeAccountSnapshot? {
        guard let owner = CommentaryStore.owner(origin: origin), let data = store.get(owner: owner, key: key) else { return nil }
        return decode(data)
    }

    func write(store: ScreenSnapshotStore = .shared, origin: URL = ApiClient.shared.origin) {
        guard let owner = CommentaryStore.owner(origin: origin), let data = encoded() else { return }
        store.put(owner: owner, key: Self.key, data: data)
    }
}

enum HomeReturn {
    /// 안드로이드 ReturnGap.BROWSE_MS(30초)
    static let browseGap: TimeInterval = 30
    static func due(last: Date?, now: Date, minGap: TimeInterval) -> Bool {
        guard let last, minGap > 0 else { return true }
        return now.timeIntervalSince(last) >= minGap
    }
}

/// 홈 「말씀 더 깊이」 한 줄 — 연 해설(단말 저장본)이 있을 때만
enum HomeDeeper {
    static let label = "📖 연 해설 다시 보기"
    static let path = "/list?kind=solved"
    static func hasOpened(store: CommentaryStore = .shared, origin: URL = ApiClient.shared.origin) -> Bool {
        CommentaryStore.owner(origin: origin).map { store.hasAny(owner: $0) } ?? false
    }
}

/// 홈 머리줄 — 안드로이드 BqHomeHeader(BrandHeading.kt): 로고 40 + 「성경 퀴즈 노트」·부제 + 오른쪽 끝 「앱 사용 정보」(?) 단추
struct QuizHomeHeader: View {
    var subtitle = "오늘도 한 구절, 마음에 심어요"
    let help: () -> Void
    /// 「함께」 미리 보기 회원 — 톱니 모양·접근성 이름 「도움말·설정」. false 면 예전 「?」 그대로
    var helpSettings = false

    var body: some View {
        HStack(spacing: 10) {
            Image("BrandMark")
                .resizable().interpolation(.high).scaledToFill()
                .frame(width: 40, height: 40)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .shadow(color: Bq.rgb(0x5F7D58).opacity(0.25), radius: 6, y: 2)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text("성경 퀴즈 노트").font(Bq.display(24, relativeTo: .title)).foregroundStyle(Bq.title)
                    .accessibilityAddTraits(.isHeader)
                Text(subtitle).font(.body).foregroundStyle(Bq.muted)
            }
            Spacer(minLength: 0)
            Button(action: help) {
                Image(systemName: helpSettings ? "gearshape" : "questionmark.circle")
                    .font(.system(size: 20, weight: .medium))
                    // 12-10 사용자 지시(3차): 이름 칩과 같은 초록(웹 bg-sage-500 text-white · 안드 Sage500)
                    .foregroundStyle(Color.white)
                    .frame(width: 48, height: 48)
                    .background(Bq.rgb(0x5F7D58), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .shadow(color: Bq.rgb(0x2C3627).opacity(0.18), radius: 4, y: 2)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(helpSettings ? "도움말·설정" : "앱 사용 정보")
            .accessibilityIdentifier("home.help")
        }
        .padding(.top, 4)
    }
}

/// 홈 손님 안내 — 로그인 칩 오른쪽 한 줄(2026-12-24, 웹·안드로이드와 같은 문장)
enum HomeGuestCopy {
    static let loginHint = "로그인하면 기록이 이어져요"
}
