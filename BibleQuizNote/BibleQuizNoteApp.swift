import SwiftUI
import WidgetKit

@main
struct BibleQuizNoteApp: App {
    /// 푸시 토큰·알림 누름·App Store 거래 감시(AppDelegate.swift)
    @UIApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    init() {
        // 첫 요청 전에 세션 쿠키를 Keychain 에서 되살린다(SessionCookieVault, SEC-20261128 ④). ApiClient.shared 가 시작을 맡는다.
        _ = ApiClient.shared
        // 글자 크기 「작게」를 뺐다(2026-12-09) — 옛 저장값은 「보통」으로 고쳐 둔다(설정의 세 칸 중 하나가 골라져 있게)
        TextScale.migrate()
    }

    var body: some Scene {
        WindowGroup {
            // 새 버전이 공개되면 실행·복귀 때 닫을 수 없는 업데이트 덮개(12-10, AppStoreUpdate.swift)
            AppStoreUpdateGate { RootView() }
        }
    }
}

/// 하단 탭 — 안드로이드 BottomBar.kt 와 같은 순서(정원 · 모임 · 홈 · 성경 · 설정). 퀴즈는 홈에서 띄운다.
/// together 는 「함께」 미리 보기 판정이 true 인 회원에게만 설정 자리에 들어간다(TogetherGate.tabs — false 면 목록이 예전 그대로).
enum AppTab: String, Hashable {
    case garden, group, home, bible, settings
    case together
}

/// 말씀 쇼츠 한 번 열기 — 들어온 곳(홈 카드·성경 구절·링크)마다 새로
struct ShortsLaunch: Identifiable, Equatable {
    let id = UUID()
    var start: Int?
    /// 영상 쇼츠 공유 링크(/shorts?video=, 12-14) — 그 영상부터
    var video: String? = nil
}

/// 홈 안 퀴즈 한 판. entry 가 없으면 오늘의 문제. 퀴즈 진입 링크가 오면 새 판으로 바꿔 같은 자리(홈)에 연다.
/// focus: 첫 카드로 스크롤할지 — nil 이면 진입이 구절을 집었을 때만(QuizFocus.firstCard)
struct QuizLaunch: Identifiable, Equatable {
    let id = UUID()
    var entry: QuizEntry? = nil
    var focus: Bool? = nil

    /// /recite… 진입은 암송으로 연다(안드로이드 HomeEntryRouting.initialMode: screen == "recite")
    static func opensRecite(_ path: String) -> Bool {
        let p = URLComponents(string: path)?.path ?? path
        return p.hasPrefix("/recite")
    }
}

/// 앱 안 경로(푸시·링크·다른 탭의 단추)를 탭과 화면으로 — 안드로이드 NativeRoutes 의 갈래를 줄였다.
enum AppRoute: Equatable {
    case tab(AppTab)
    case quiz(QuizEntry?)
    case bible(String)
    /// 말씀 쇼츠(전체 화면) — start 가 있으면 그 절부터(성경 탭 「쇼츠로 보기」)
    case shorts(start: Int?, video: String? = nil)
    /// 정원 탭으로 가서 그 하위 화면까지 — 경로는 GardenRouter.action 이 화면으로 바꾼다(인증서·서재·여정·선물권·꾸미기 자랑…)
    case garden(String)
    /// 설정 탭으로 가서 공통 화면(CommonRoute — 도움말·고객지원·문의 내역·약관)까지
    case settings(String)
    /// 모임 탭 — 초대·모임 고르기·나눔·골든벨은 모임 탭의 우편함(InviteLinks)이 연다
    case group(String)
    /// 계정 복구(/recover) — 토큰은 링크의 해시로만 온다(RecoveryLink). 경로만 오면 「유효한 링크로 다시」 안내
    case recover
    /// 「함께」 탭(/together…) — of(_:) 는 이 값을 내지 않는다. 판정이 true 일 때 resolve(_:together:) 만 낸다(Together.swift)
    case together(String)
    /// 앱에 없는 우리 주소 — 앱 안 웹 화면(InAppWeb.swift, 2026-12-29). 새 화면을 앱 심사 없이 여는 길이다
    case web(String)

    /// 앱에 있는 화면이면 그것, 없으면 약속 §2 — 우리 주소면 웹 화면, 막은 경로·이상한 주소면 예전처럼 정원
    static func of(_ path: String) -> AppRoute {
        native(path) ?? (InAppRules.decide(path, native: false, web: false) == .web ? .web(path) : .tab(.garden))
    }

    static func isWeb(_ path: String) -> Bool {
        if case .web = of(path) { return true }
        return false
    }

    /// 앱에 있는 화면. 정말 모르는 경로만 nil 이다
    static func native(_ path: String) -> AppRoute? {
        // 짧은 주소 /v/<code>(공유 착륙, 말씀 순환 3단계) — 그 절 퀴즈 + 초대
        if let short = ShortLink.appPath(path) { return native(short) }
        let comps = URLComponents(string: path)
        let p = comps?.path ?? path
        let q = Dictionary((comps?.queryItems ?? []).map { ($0.name, $0.value ?? "") }, uniquingKeysWith: { a, _ in a })
        if p == "/" || p.isEmpty {
            // 퀴즈 진입(오답 다시 풀기·고른 절·모임 목표·오늘의 퀴즈 알림·모드) — 안드로이드 NativeRoutes QUIZ_KEYS 와 같다.
            // 해석은 QuizEntry.parse(알림 링크가 틀리면 .invalid 로 문장을 보인다). 첫 문제를 집지 않는 진입(모드만·new 만)은 평소 출제
            let items = comps?.queryItems ?? []
            // 오늘의 성경 상식 알림(1.2.3) — /?trivia=1&dailyQuiz=… : 새 앱은 홈(맨 위 상식 카드). dailyQuiz 는 옛 앱이 그 절 빈칸으로 열라고 실은 것
            if q["trivia"] == "1" { return .tab(.home) }
            if items.contains(where: { QuizEntry.routeKeys.contains($0.name) }) { return .quiz(QuizEntry.parse(items)) }
            return .tab(.home)
        }
        if p == "/quiz" || p.hasPrefix("/quiz/") || p.hasPrefix("/recite") { return .quiz(nil) }
        if p == "/bible" || p.hasPrefix("/bible/") { return .bible(path) }
        if p == "/shorts" { return .shorts(start: ShortsCopy.start(fromQuery: q["start"]), video: ShortsVideoCopy.videoId(fromQuery: q["video"])) }
        if p == "/recover" { return .recover }
        for g in ["/group", "/goldenbell", "/join", "/gift"] where p == g || p.hasPrefix(g + "/") { return .group(path) }
        if CommonRoute(path: path) != nil { return .settings(path) }
        // 묵상 기록은 정원 스택의 화면이다(안드로이드 journal) — /account 보다 먼저
        if p == "/account/journal" { return .garden(path) }
        for s in ["/settings", "/login", "/account", "/help", "/support", "/terms", "/privacy", "/licenses", "/refund-policy"]
            where p == s || p.hasPrefix(s + "/") { return .tab(.settings) }
        // 정원·여정·초원·서재·인증서·랭킹·기록·절기·꾸미기 자랑·선물권 — 화면이 있으면 그 화면까지
        if case .push = GardenRouter.action(path) { return .garden(path) }
        // 정원 안 자리(/garden#faith-tree) — #자리를 버리면 정원 맨 위가 열린다(2026-12-29 사용자 신고 「열매 보러 가기」)
        if GardenRouter.action(path) == .gardenRoot, GardenRouter.fragment(path) != nil { return .garden(path) }
        // 정원 첫 화면과, 앱에서는 정원으로 가는 자리(절기 목록 · 판정이 꺼진 사람의 「함께」·「도움말·설정」)
        let known = p.hasSuffix("/") ? String(p.dropLast()) : p
        if ["/garden", "/seasons", "/help-settings"].contains(known) || TogetherRoute.owns(path) { return .tab(.garden) }
        return nil
    }
}

struct RootView: View {
    /// 시뮬레이터 화면 캡처(CI)가 탭을 고를 수 있게 — `-startTab quiz` 같은 실행 인자. 평소에는 홈.
    /// 옛 값 quiz 는 홈(안의 퀴즈 첫 카드)으로, stats 는 정원으로 간다.
    private static let startArg = UserDefaults.standard.string(forKey: "startTab")
    @State private var tab: AppTab = TogetherGate.startTab(startArg)
    /// 「함께」 미리 보기 판정(GET /api/me/previews) — 기본 false. false·오류·오프라인이면 아래 화면은 예전 그대로다
    @ObservedObject private var preview = TogetherPreview.shared
    /// 화면에 적용한 판정 — 설정 탭을 보고 있는 동안에는 켜지 않는다(로그인 직후 보던 화면이 사라지지 않게). 끄는 것은 바로
    /// 처음 값은 단말에 남긴 지난번 판정 — 답을 기다리는 동안 예전 탭이 보였다 바뀌지 않게(12-24)
    @State private var togetherOn = TogetherPreview.shared.together
    /// 「도움말·설정」(판정 true 일 때 설정 탭 대신) — 처음 열 칸
    @State private var helpSettings: HelpSettingsLaunch?
    /// 홈 안 퀴즈 — CI 캡처(-startTab quiz)는 첫 카드부터 보이게
    @State private var homeQuiz = QuizLaunch(focus: startArg == "quiz" ? true : nil)
    @State private var bibleIncoming: String?
    @State private var shorts: ShortsLaunch? = startArg == "shorts" ? ShortsLaunch() : nil
    @State private var recover: RecoveryLaunch?
    /// 앱 안 웹 화면(전체 화면) — 앱에 없는 주소와 「웹으로」 돌린 기능의 정확한 주소
    @State private var web: InAppWebLaunch?
    /// 「웹으로」 돌린 탭이지만 지금은 네이티브로 그린다 — 웹으로 열 수 없는 화면(받은 선물권)이 그 안에 있을 때. 탭을 떠나면 풀린다
    @State private var nativeTab: AppTab?
    @AppStorage("textScale") private var textScaleRaw = TextScale.normal.rawValue
    @ObservedObject private var push = PushRouter.shared
    /// 운영 스위치(AppSwitches.swift) — 앱 심사 없이 끈 기능
    @ObservedObject private var switches = AppSwitches.shared
    @Environment(\.scenePhase) private var scenePhase
    @ObservedObject private var onboardingState = Onboarding.shared
    /// 첫 정답 뒤 알림 사전 안내 — 어느 탭에서든 이 자리에서 띄운다(12-23, SignupNudge.swift)
    @ObservedObject private var pushPrime = PushPrimeGate.shared

    var body: some View {
        TabView(selection: $tab) {
            // 「새 말씀 심기」 — 안드로이드처럼 홈의 퀴즈로(첫 카드까지 내려 준다)
            GardenView(openQuiz: { homeQuiz = QuizLaunch(focus: true); tab = .home }, openLogin: { open("/login") }, openBible: { tab = .bible })
                .bqSwitch("garden")
                .environment(\.bqNativeHere, nativeTab == .garden)
                .tabItem { Label("정원", systemImage: "leaf") }
                .tag(AppTab.garden)
            GroupHomeView(go: { open($0) })
                .bqSwitch("group")
                .environment(\.bqNativeHere, nativeTab == .group)
                .tabItem { Label("모임", systemImage: "person.2") }
                .tag(AppTab.group)
            HomeView(launch: homeQuiz,
                     openDue: { open("/list?kind=due") },
                     openJourney: { open("/journey") },
                     // 안드로이드 HomeTopSection — 로그인했으면 내 계정, 아니면 로그인 화면
                     openAccount: { open(AuthModel.shared.user != nil ? "/account" : "/login") },
                     openShorts: { shorts = ShortsLaunch() },
                     // 판정 true 일 때만 — 머리줄 「?」가 톱니(「도움말·설정」)가 된다. false 면 nil(예전 그대로)
                     openHelpSettings: homeHelpSettings)
                .tabItem { Label("홈", systemImage: "house") }
                .tag(AppTab.home)
            BibleBooksView(openPath: { open($0) }, incoming: $bibleIncoming)
                .bqSwitch("bible")
                .environment(\.bqNativeHere, nativeTab == .bible)
                .tabItem { Label("성경", systemImage: "book") }
                .tag(AppTab.bible)
            if togetherOn {
                TogetherHomeView(openHelpSettings: { helpSettings = HelpSettingsLaunch() }, openPath: { open($0) })
                    .bqSwitch("together")
                    .tabItem { Label(TogetherCopy.tab, systemImage: "heart") }
                    .tag(AppTab.together)
            } else {
                SettingsView(openHome: { tab = .home }, openPath: { open($0) })
                    .tabItem { Label("설정", systemImage: "gearshape") }
                    .tag(AppTab.settings)
            }
        }
        .tint(Bq.accent)
        .alert(pushPrime.promise.title, isPresented: $pushPrime.show) {
            Button(PushPrime.later, role: .cancel) { PushPrefs.autoAsked = true }
            Button(PushPrime.yes) { Task { await PushFirstRun.onLaunch(promise: pushPrime.promise) } }
        } message: { Text(PushPrime.body) }
        .environment(\.textScale, TextScale.resolve(textScaleRaw))
        .bqGlobalBanners(openLogin: { open("/login") }, go: { open($0) })
        .bqAppearance()
        .overlay(alignment: .bottomTrailing) {
            // 홈 환영 창이 떠 있는 동안은 숨긴다 — 창의 시작 단추 끝을 덮었다(안드로이드는 시트가 열리면 숨긴다, 12-01 CI 캡처)
            if onboardingState.introSeen {
                BgmFloatingButton().padding(.trailing, 16).padding(.bottom, 64).bqSwitchHidden("bgm")
            }
        }
        // 말씀 쇼츠 — 전체 화면 전용(하단 메뉴·음악 단추 없음). ✕·왼쪽 끝 밀기로 들어오기 전 화면으로
        .fullScreenCover(item: $shorts) { launch in
            // 운영 스위치로 껐으면 쉬는 화면 — 전체 화면이라 닫기 단추를 함께 둔다
            Group {
                if let rule = switches.off("shorts") {
                    RestingView(message: rule.message, close: { shorts = nil })
                } else {
                    ShortsView(start: launch.start, video: launch.video, close: { shorts = nil }, openLogin: { shorts = nil; open("/login") })
                }
            }
            .environment(\.textScale, TextScale.resolve(textScaleRaw))
        }
        // 「도움말·설정」 — 판정 true 인 회원의 설정 화면(설정 탭 자리는 「함께」가 쓴다). 설정 목록·사용법 화면을 그대로 싣는다
        .fullScreenCover(item: $helpSettings) { launch in
            SettingsView(openHome: { helpSettings = nil; tab = .home },
                         openPath: { p in helpSettings = nil; open(p) },
                         close: { helpSettings = nil },
                         startSegment: launch.segment)
                .environment(\.textScale, TextScale.resolve(textScaleRaw))
        }
        // 앱 안 웹 화면 — 「닫기」로 들어오기 전 화면으로
        .modifier(InAppWebCover(launch: $web))
        // 공유받은 영상 때문에 가입하러 갔다가 로그인되면 그 영상으로 다시(12-14, ShortsPendingLink)
        .onReceive(AuthModel.shared.$me) { me in
            if me?.user != nil, let p = ShortsPendingLink.take() { open(p) }
        }
        // 「함께」 판정 — 로그인 정보가 바뀔 때마다(계정별 메모라 같은 계정이면 다시 묻지 않는다). 손님·실패는 false
        .onReceive(AuthModel.shared.$me) { me in
            Task { await preview.sync(me: me) }
        }
        .onReceive(preview.$together) { applyTogether($0) }
        .onChange(of: tab) { t in
            if t != nativeTab { nativeTab = nil }
            applyTogether(preview.together)
        }
        // 계정 복구 — 어느 탭 위에서든 시트로. 복구되면 설정 탭(계정 칸)으로
        .sheet(item: $recover) { launch in
            AccountRecoverView(token: launch.token,
                               done: { recover = nil; open("/settings") },
                               openSupport: { recover = nil; open("/support") },
                               close: { recover = nil })
                .environment(\.textScale, TextScale.resolve(textScaleRaw))
        }
        .onOpenURL { raw in
            // 카카오톡 로그인에서 돌아온 주소(kakao{키}://oauth?…) — SDK 가 토큰으로 바꾼다(KakaoTalkLoginBridge). 화면은 열지 않는다
            if KakaoTalkLoginBridge.handleOpenUrl(raw) { return }
            // 카카오톡 「앱에서 열기」(kakao{키}://kakaolink?path=…) — 허용된 공유 화면이면 앱 호스트 주소로 바꿔 아래 길을 그대로 탄다.
            // 키가 비었거나 허용 밖 경로면 아무것도 하지 않는다(그냥 앱이 열린 것)
            let url: URL
            if KakaoLinkIn.isKakaoLink(raw, appKey: BqShareConfig.kakaoKey) {
                guard let p = KakaoLinkIn.path(from: raw, appKey: BqShareConfig.kakaoKey),
                      let u = URL(string: ApiClient.shared.origin.absoluteString + p) else { return }
                url = u
            } else {
                url = raw
            }
            // 계정 복구는 토큰이 해시(#token=…)에 있어 경로로 바꾸기 전에 본다(BibleDeepLink.path 는 해시를 버린다)
            if let r = RecoveryLink.parse(url) {
                shorts = nil
                if web != nil { web = nil; BqCovers.whenClear { recover = r } } else { recover = r }
                return
            }
            // 모임을 「웹으로」 돌렸으면 아래 경로 열기가 웹으로 연다
            if InAppJudge.decision(InAppRules.path(of: url)) != .web, handleInviteURL(url) { web = nil; nativeTab = .group; tab = .group; return }
            if let p = BibleDeepLink.path(from: url) { open(p) }
        }
        .onReceive(push.$pendingPath) { path in
            // @Published 는 값을 바꾸기 **전에** 알린다 — 여기서 push.consume() 으로 읽으면 아직 옛 값(nil)이라, 앱이 떠 있는 동안 들어온
            // 경로(알림 누름)는 열리지 않고 남았다가 다음 경로 때 한 박자 늦게 열렸다(12-26 화면 순회 시험에서 발견). 알림으로 받은 값을 쓰고, 비우기는 값이 놓인 뒤에
            guard let p = path else { return }
            Task { @MainActor in push.consume() }
            open(p)
        }
        .task { WidgetCenter.shared.reloadAllTimelines() }
        // 운영 스위치 — 앞에 있는 동안 60초마다 다시 묻는다(뒤로 가면 멈추고, 돌아오면 바로 다시)
        .task(id: scenePhase == .active) {
            if scenePhase == .active { await switches.keepFresh() }
        }
        #if DEBUG
        // 화면 시험 전용 — 실행 인자 `-openPath /help` 로 앱 경로 하나를 연다(알림을 눌러 들어온 것과 같은 길). 출시 빌드에는 없다
        .task {
            guard let p = UserDefaults.standard.string(forKey: "openPath"), p.hasPrefix("/") else { return }
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            await PushRouter.shared.open(url: p)
        }
        #endif
        // 잠긴 기능 자리의 「구독하기」(SubscribeCta)를 보일지 — 서버 appleIap·App Store 상품을 한 번 읽어 둔다(10분 간격)
        .task { await SubscribeAvailability.shared.refresh() }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willEnterForegroundNotification)) { _ in
            Task { await SubscribeAvailability.shared.refresh() }
        }
    }

    /// 다른 화면이 넘긴 앱 경로를 연다. 모임 화면의 "/" 는 「퀴즈로 돌아가기」다.
    private func open(_ raw: String) {
        // 웹 화면이 떠 있으면 먼저 닫는다 — 그 위에는 다른 화면이 뜨지 않는다
        if web != nil {
            web = nil
            BqCovers.whenClear { open(raw) }
            return
        }
        let path = ShortLink.appPath(raw) ?? raw
        // 초대 링크(/?ref=CODE) — 홈이든 퀴즈든 한 번 알린다(웹 InviteCatcher·안드로이드 HomeViewModel.claimInvite).
        // 알림은 홈 머리줄 아래 상자(안드로이드 HomeTopSection — 예전 iOS 는 전역 alert 였다)
        if let code = InviteRef.code(from: path) {
            Task { @MainActor in
                if let reply = await InviteRef.claimReply(code), reply.welcomed == true {
                    HomeLandingModel.shared.noteInvite(reward: reply.reward)
                }
            }
        }
        // 앱에 없는 주소·「웹으로」 돌린 기능(약속 §2)
        if InAppJudge.decision(path) == .web { openWeb(path); return }
        nativeTab = InAppJudge.nativeTab(path)
        // 「도움말·설정」 덮개가 남아 있으면 그 밑에서 열려 보이지 않는다 — 설정 쪽으로 가는 길만 그대로 둔다
        if helpSettings != nil, !staysInSettings(path) { helpSettings = nil }
        // 판정이 false 면 resolve 는 AppRoute.of 그 자체다
        switch AppRoute.resolve(path, together: togetherOn) {
        case .tab(.settings) where togetherOn:
            // 설정 탭이 없다 — 「도움말·설정」을 연다(/help-settings?tab=help 는 사용법 칸)
            shorts = nil
            openHelpSettings(path)
        case .settings(let p) where togetherOn:
            shorts = nil
            openHelpSettings(p)
            AppLinkInbox.shared.settings = p
        case .together(let p):
            shorts = nil
            helpSettings = nil
            tab = .together
            AppLinkInbox.shared.together = p
        case .tab(let t):
            // 쇼츠 위에서 다른 탭으로 가면 덮개를 닫는다. 「/」(퀴즈로 돌아가기)는 홈 탭 — 퀴즈가 홈 안에 있다
            shorts = nil
            tab = t
        case .quiz(let entry):
            // 퀴즈 진입(/quiz·/recite·구절 집은 진입) — 홈 탭의 퀴즈를 새 판으로(안드로이드 HomeEntryRouting). /recite 는 암송으로 연다
            if QuizLaunch.opensRecite(path) { UserDefaults.standard.set("recite", forKey: "quizMode") }
            shorts = nil
            homeQuiz = QuizLaunch(entry: entry)
            tab = .home
        case .bible(let p):
            tab = .bible
            bibleIncoming = p
        case .shorts(let start, let video):
            // 영상 공유 링크의 초대 코드(?ref=) — 홈의 /?ref= 와 같이 한 번 알린다
            if let code = ShortsVideoCopy.ref(fromQuery: URLComponents(string: path)?.queryItems?.first(where: { $0.name == "ref" })?.value) {
                Task { _ = await InviteRef.claim(code) }
            }
            shorts = ShortsLaunch(start: start, video: video)
        case .garden(let p):
            shorts = nil
            tab = .garden
            AppLinkInbox.shared.garden = p
        case .settings(let p):
            shorts = nil
            tab = .settings
            AppLinkInbox.shared.settings = p
        case .group(let p):
            shorts = nil
            tab = .group
            if let url = URL(string: "https://biblequiznote.com" + p) { _ = handleInviteURL(url) }
        case .recover:
            shorts = nil
            recover = RecoveryLaunch(token: nil)
        case .web(let p):
            openWeb(p) // 위에서 이미 걸렀다 — 갈래를 빠짐없이 적어 둔다
        }
    }

    private func staysInSettings(_ path: String) -> Bool {
        switch AppRoute.resolve(path, together: togetherOn) {
        case .settings, .tab(.settings): return true
        default: return false
        }
    }

    /// 앱 안 웹 화면으로. 탭의 첫 주소면 그 탭(문이 웹을 그린다), 그 밖은 정확한 주소를 전체 화면으로
    private func openWeb(_ path: String) {
        let covered = shorts != nil || helpSettings != nil || recover != nil
        shorts = nil
        helpSettings = nil
        recover = nil
        if let t = [AppTab.garden, .group, .bible].first(where: { AppSwitchRules.webPaths[$0.rawValue] == path }), AppRoute.native(path) != nil {
            nativeTab = nil
            tab = t
            return
        }
        // 홈의 이벤트 화면·정원의 시트처럼 다른 화면이 띄운 덮개도 있다 — 내려간 뒤에 올린다
        if covered || BqCovers.busy { BqCovers.whenClear { web = InAppWebLaunch(path: path) } } else { web = InAppWebLaunch(path: path) }
    }

    /// 홈 머리줄 단추가 열 「도움말·설정」 — 판정이 적용됐을 때만 있다(없으면 홈은 예전 「?」)
    private var homeHelpSettings: (() -> Void)? {
        guard togetherOn else { return nil }
        return { helpSettings = HelpSettingsLaunch() }
    }

    /// 「도움말·설정」을 연다 — 이미 열려 있으면 그대로 두고(쌓을 경로는 우편함으로 간다) 처음이면 맞는 칸으로
    private func openHelpSettings(_ path: String) {
        if helpSettings == nil { helpSettings = HelpSettingsLaunch(segment: HelpSettings.startSegment(path)) }
    }

    /// 판정을 화면에 적용한다. false 는 바로(탭이 사라지므로 자리를 옮긴다), true 는 설정 탭을 보고 있지 않을 때만
    private func applyTogether(_ on: Bool) {
        if !on {
            guard togetherOn else { return }
            // 「도움말·설정」을 보던 중이면(로그아웃 등) 되살아난 설정 탭으로, 「함께」를 보던 중이면 홈으로
            let wasInSettings = helpSettings != nil
            helpSettings = nil
            togetherOn = false
            if wasInSettings { tab = .settings } else if tab == .together { tab = .home }
        } else if !togetherOn, tab != .settings {
            togetherOn = true
        }
    }
}

/// 「도움말·설정」 한 번 열기 — 처음 보일 칸(설정·사용법)
struct HelpSettingsLaunch: Identifiable, Equatable {
    let id = UUID()
    var segment = HelpSettings.settings
}

private struct TextScaleKey: EnvironmentKey {
    static let defaultValue: TextScale = .normal
}

extension EnvironmentValues {
    var textScale: TextScale {
        get { self[TextScaleKey.self] }
        set { self[TextScaleKey.self] = newValue }
    }
}
