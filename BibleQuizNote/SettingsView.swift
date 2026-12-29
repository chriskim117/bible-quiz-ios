import SafariServices
import SwiftUI

/// 설정 — 안드로이드 SettingsScreen.kt 와 같은 칸: 화면(밝기·글자·앱 사용법 다시 보기)·소리(전부 기본 꺼짐)·문제 제보·안내 문서.
/// 계정은 「내 계정」 진입 줄 하나(안드로이드 「계정과 약관」의 내 계정 단추) — 회원 정보·로그인은 따로 된 화면(AccountScreens.swift).
/// 알림 칸은 「알림 · 이용권 › 알림」 화면 하나에 안드로이드 「알림과 오늘의 퀴즈」 카드처럼 모았다 — 기기 알림 켜기·끄기(APNs, PushSettings.swift)와
/// 오늘의 퀴즈 시각·알림 종류(/api/notify/daily-quiz·/api/notify/kinds, NotifySettings.swift).
/// 구독(App Store)은 「내 이용권」, 결제 내역·영수증·환불은 내 계정의 「결제와 문의」(안드로이드 SettingsScreen 과 같다).
struct SettingsView: View {
    /// 「앱 사용법 다시 보기」·「퀴즈로 돌아가기」 — 홈 탭으로 보내는 일은 탭을 가진 쪽이 정한다
    var openHome: () -> Void = {}
    /// 다른 탭의 화면으로 가는 앱 경로(RootView.open) — 계정 칸의 묵상 기록·내 기록·초장 바로가기
    var openPath: (String) -> Void = { _ in }

    @AppStorage("textScale") private var textScaleRaw = TextScale.normal.rawValue
    @AppStorage(AppTheme.key) private var theme = AppTheme.system
    @AppStorage(SoundPrefs.bibleNarrationKey) private var bibleNarration = false
    @AppStorage(SoundPrefs.ttsKey) private var tts = false
    @AppStorage(SoundPrefs.bgmKey) private var bgmOn = false
    @AppStorage(SoundPrefs.sfxKey) private var sfx = false
    @AppStorage(SoundPrefs.shortsVideoKey) private var shortsVideo = false
    @ObservedObject var auth: AuthModel = .shared
    @ObservedObject private var bgm = Bgm.shared
    @ObservedObject private var switches = AppSwitches.shared
    @State private var path = NavigationPath()
    /// 바깥 링크·알림이 연 공통 화면(RootView.open → AppLinkInbox) — 도움말·고객지원·문의 내역·약관
    @ObservedObject private var inbox = AppLinkInbox.shared

    /// 「도움말·설정」 합친 화면의 닫기(「함께」 미리 보기 회원 — 하단 설정 탭 자리를 「함께」가 쓴다, Together.swift).
    /// nil 이면(판정 false) 지금 설정 탭 그대로다 — 아래 body 의 else 갈래가 예전 화면 그 자체다.
    var close: (() -> Void)? = nil
    /// 합친 화면의 두 칸 — 설정(첫 칸) · 사용법. 설정 탭에서는 쓰지 않는다
    @State private var segment: String

    init(openHome: @escaping () -> Void = {}, openPath: @escaping (String) -> Void = { _ in },
         close: (() -> Void)? = nil, startSegment: String = HelpSettings.settings) {
        self.openHome = openHome
        self.openPath = openPath
        self.close = close
        _segment = State(initialValue: startSegment)
    }

    private var version: String {
        let v = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "-"
        let b = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "-"
        return "\(v) (\(b))"
    }

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                if let close {
                    // 「도움말·설정」 — 위 두 칸 「설정 · 사용법」. 설정 칸은 설정 탭의 목록 그대로, 사용법 칸은 앱 사용 정보 화면(HelpView) 그대로다
                    // 두 칸 단추는 위에 고정하지 않고 각 칸의 스크롤 맨 위에 실어 내용과 함께 올라간다(12-24 저녁 사용자 지시)
                    VStack(spacing: 0) {
                        if segment == HelpSettings.help {
                            HelpView(title: TogetherCopy.helpSettings, header: AnyView(segmentsRow))
                        } else {
                            settingsList
                        }
                    }
                    .background(Bq.page.ignoresSafeArea())
                    // 맨 위 「도움말·설정」 글씨는 뺐다(12-23 사용자 지시) — 「닫기」만 남는다
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("닫기", action: close).accessibilityIdentifier("helpSettings.close")
                        }
                    }
                } else {
                    settingsList.navigationTitle("설정")
                }
            }
            .commonDestinations()
            .task {
                await auth.refresh(shared: true)
                bgm.sync()
            }
        }
        .environment(\.bqGo, BqGoAction(run: handle))
        .onReceive(inbox.$settings.compactMap { $0 }) { p in
            inbox.settings = nil
            path = NavigationPath()
            guard let r = CommonRoute(path: p) else { return }
            // 합친 화면에서는 도움말(/help)이 「사용법」 칸이다 — 같은 화면을 한 겹 더 쌓지 않는다
            if close != nil, let seg = HelpSettings.segment(for: r) { segment = seg; if seg == HelpSettings.help { return } }
            path.append(r)
        }
        .bqAppearance()
    }

    /// 설정 목록 — 설정 탭과 「도움말·설정」의 설정 칸이 같은 목록을 쓴다(항목이 빠질 수 없다)
    /// 「도움말·설정」 위 두 칸 「설정 · 사용법」 — 목록·사용법 화면의 첫 줄로 실린다
    private var segmentsRow: some View {
        TogetherSegments(items: HelpSettings.segments, selection: $segment, idPrefix: "helpSettings.tab")
    }

    private var settingsList: some View {
            List {
                if close != nil {
                    Section {
                        // 로고·「설정」 제목이 맨 위, 두 칸 단추는 그 아래(12-24 밤 사용자 지시 — 안드로이드 SettingsScreen 과 같은 순서)
                        VStack(spacing: 10) {
                            HStack(spacing: 10) {
                                Image("BrandMark").resizable().scaledToFit().frame(width: 36, height: 36)
                                    .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                                    .accessibilityHidden(true)
                                Text("설정").font(Bq.display(26, relativeTo: .title)).foregroundStyle(Bq.title)
                                    .accessibilityAddTraits(.isHeader)
                            }
                            .frame(maxWidth: .infinity)
                            segmentsRow
                        }
                        // 목록 줄은 둥근 모서리로 내용을 잘라 낸다 — 줄 끝까지 닿은 단추의 오른쪽 테두리·그림자가 깎여 흐려졌다(12-26 실기기 신고).
                        // 단추를 줄 가장자리에서 조금 떼어 테두리가 잘리는 자리 밖에 둔다
                        .padding(.horizontal, 6).padding(.bottom, 6)
                    }
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0)) // layout-ok: 안의 단추를 줄 끝에서 6pt 뗐다(위 padding)
                }
                // 안드로이드 SettingsScreen 「계정과 약관」 — 계정 일은 따로 된 「내 계정」 화면에(손님이면 그 자리에 로그인 화면)
                Section {
                    Text("출석·달란트, 구독, 결제 내역, 문의 내역, 고객지원은 계정 화면에 있어요.")
                        .font(.footnote).foregroundStyle(Bq.muted)
                    NavigationLink(value: CommonRoute.account) {
                        HStack {
                            Text("내 계정").font(.body.weight(.semibold)).foregroundStyle(Bq.title)
                            Spacer()
                            if let nick = auth.user?.nickname { Text(nick).font(.footnote).foregroundStyle(Bq.muted).lineLimit(1) }
                        }
                    }
                    .accessibilityIdentifier("settings.account")
                } header: {
                    // 소개와 첫 진입 안내는 「내 계정」 칸의 머리글로 — 따로 된 칸이면 칸 사이 기본 간격(iOS 16 은
                    // listSectionSpacing 이 없다)만큼 큰 빈칸이 남았다(12-09 CI 캡처 두 번). 안내가 숨으면 높이 0.
                    VStack(alignment: .leading, spacing: 8) {
                        Text(SettingsCopy.intro)
                            .font(.body).foregroundStyle(Bq.muted)
                        OnboardingHint("settings")
                    }
                    .textCase(nil)
                    .padding(.bottom, 4)
                }

                // 사용자 차단(App Store 1.2) — 로그인했을 때만. 차단은 나눔·모임 글의 「차단」 단추로, 여기서는 보고 푼다
                if auth.user != nil { BlockedUsersSection() }

                // 알림(APNs)·내 이용권(App Store 구독) — PushSettings.swift·StoreSubscriptionView.swift
                Section {
                    NavigationLink {
                        PushSettingsView().navigationTitle("알림")
                    } label: { Label(SettingsCopy.notifyRow, systemImage: "bell") }
                    .accessibilityIdentifier("settings.push")
                    // 값(CommonRoute) 링크로 연다 — 목적지 링크로 열면 그 안의 값 링크(기존 결제 내역 확인·로그인)가 이 화면 「아래」에 깔려
                    // 눌러도 화면이 안 바뀐다(2026-12-19 CI UI 시험에서 발견, 뒤로 단추 이름이 「결제 내역」이었다)
                    NavigationLink(value: CommonRoute.subscription) {
                        Label("내 이용권", systemImage: "leaf.circle")
                    }
                    .accessibilityIdentifier("settings.subscription")
                } header: {
                    Text("알림 · 이용권")
                } footer: {
                    // 안드로이드 「내 계정을 따라다녀요」 구역 설명 — 알림 시각·종류와 이용권은 계정에 저장된다
                    Text(SettingsCopy.accountScope)
                }

                // 선물권·초대권 코드 등록 칸은 설정이 아니라 「내 이용권」에 있다 — 안드로이드 설정에도 코드 칸이 없다(NativeBillingScreen 의 NativeAccessScreen).
                // 입구는 내 계정 「구독」 칸의 「🎟️ 선물권·초대권 코드가 있으세요?」(2026-12-19 사용자 결정으로 iOS 에도 되살림).

                Section {
                    // 밝기 모드 — 글자 크기와 같은 나란한 세 칸(2026-12-24, 예전엔 시스템 segmented Picker). 식별자 settings.theme.<값>
                    VStack(alignment: .leading, spacing: 8) {
                        Text("밝기 모드").font(.body.weight(.medium)).foregroundStyle(Bq.title)
                        SettingSegments(items: AppTheme.options.map { (id: $0.0, label: $0.1) },
                                        selected: AppTheme.selected(theme),
                                        idPrefix: "settings.theme",
                                        pick: { theme = $0 })
                    }
                    .padding(.vertical, 4)
                    Text("시스템을 고르면 휴대폰의 밝기 설정을 따라가요.").font(.footnote).foregroundStyle(Bq.muted)
                    // 안드로이드 SettingsScreen — 「글자 크기」 나란한 세 칸(보통·크게·아주 크게) + 「이 기기에만 저장돼요.」
                    VStack(alignment: .leading, spacing: 8) {
                        Text("글자 크기").font(.body.weight(.medium)).foregroundStyle(Bq.title)
                        TextScaleSegments(selection: $textScaleRaw)
                        Text("이 기기에만 저장돼요.").font(.footnote).foregroundStyle(Bq.muted)
                    }
                    .padding(.vertical, 4)
                    VStack(alignment: .leading, spacing: 8) {
                        Text("앱 사용법").font(.body.weight(.medium)).foregroundStyle(Bq.title)
                        Text("처음 접속했을 때 보여 드린 사용법을 다시 볼 수 있어요. 누르면 홈에서 환영 안내부터 다시 보여 드리고, 메뉴마다 처음 들어갈 때의 안내 카드도 다시 한 번씩 떠요.")
                            .font(.footnote).foregroundStyle(Bq.muted)
                        Button("앱 사용법 다시 보기") {
                            Onboarding.shared.resetAll()
                            path = NavigationPath()
                            openHome()
                        }
                        .buttonStyle(SecondaryButtonStyle())
                        .accessibilityIdentifier("settings.resetOnboarding")
                    }
                    .padding(.vertical, 4)
                } header: {
                    Text("화면 · 이 기기")
                } footer: {
                    Text("이 앱에만 저장돼요. 다른 기기에서는 따로 정해요.")
                }

                Section {
                    Text("배경 음악은 낭독을 들을 때도 그대로 흐르고, 한 곡은 끝까지 들려준 뒤 다음 곡으로 넘어가요.")
                        .font(.footnote).foregroundStyle(Bq.muted).bqSwitchHidden("bgm")
                    soundToggle("성경 절 낭독", "성경 화면에서 절을 눌렀을 때 읽어 줘요", $bibleNarration, id: "settings.sound.bible").bqSwitchHidden("narration")
                    soundToggle("말씀 자동 낭독", "켜면 채점이 끝난 뒤 구절을 소리로 읽어줘요", $tts, id: "settings.sound.tts").bqSwitchHidden("narration")
                    soundToggle("배경 음악", "성탄 캐롤 피아노 연주가 잔잔하게 흘러요", $bgmOn, id: "settings.sound.bgm")
                        .onChange(of: bgmOn) { on in bgm.sync(userAction: on) }
                        .bqSwitchHidden("bgm")
                    if bgmOn, switches.isOn("bgm"), let note = bgm.note {
                        Text(note).font(.footnote).foregroundStyle(Bq.muted)
                    }
                    if bgmOn, switches.isOn("bgm"), bgm.phase == .interrupted || bgm.phase == .error {
                        Button("배경 음악 다시 재생") { bgm.sync(userAction: true) }.buttonStyle(SecondaryButtonStyle())
                    }
                    soundToggle("채점 효과음", "정답·오답에 딩동댕 소리가 나요", $sfx, id: "settings.sound.sfx")
                        .onChange(of: sfx) { on in if on { Sfx.play(Sfx.correct()) } }
                    // 영상 쇼츠 소리(12-14 사용자) — 기본 꺼짐, 영상 위 🔇 단추와 같은 저장값
                    soundToggle(ShortsVideoCopy.settingTitle, ShortsVideoCopy.settingHint, $shortsVideo, id: "settings.sound.shortsVideo")
                    // 웹 LeaveAudioRow·안드로이드 SettingsScreen 「앱을 떠나면 소리 멈추기」 — 기본 켜짐(안드로이드와 같다).
                    // 끄면 낭독이 화면을 꺼도 이어진다(잠금 화면에서 멈춤). 배경 음악은 어느 쪽이든 앱을 떠나면 멈춘다(Bgm)
                    // 12-18 사용자 결정: 안드로이드처럼 켜진 채 비활성 — 고를 수 없는 값을 스위치처럼 두지 않고 사실을 적는다
                    soundToggle(SoundPrefs.stopOnLeaveTitle, SoundPrefs.stopOnLeaveHint(true), .constant(true), id: "settings.sound.stopOnLeave")
                        .disabled(true)
                } header: {
                    Text("소리 · 이 기기")
                }

                // 홈 화면 「오늘의 말씀」 위젯 안내 — 안드로이드 설정의 「홈 화면 위젯」 카드(12-18 iOS 동등 검수).
                // iOS 는 앱이 위젯을 대신 붙일 수 없어 붙이는 방법만 적는다
                Section {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(SettingsCopy.widgetLead).foregroundStyle(Bq.body)
                        Text(SettingsCopy.widgetHowTo).font(.footnote).foregroundStyle(Bq.muted)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("settings.widget")
                } header: {
                    Text("홈 화면 위젯 · 이 기기")
                }

                Section {
                    SupportReportCard()
                }

                // 안드로이드 SettingsScreen 「계정과 약관」의 ExportRecordLink — 같은 문장·같은 내려받기(GardenRecordExport)
                Section("기록 내보내기") {
                    GardenExportRecordLink()
                }

                Section("안내") {
                    route("앱 사용 정보", .help)
                    route("이용약관", .legal(document: "terms", anchor: nil))
                    route("개인정보처리방침", .legal(document: "privacy", anchor: nil))
                    route("환불 정책", .legal(document: "refund-policy", anchor: nil))
                    route("오픈소스 라이선스", .legal(document: "licenses", anchor: nil))
                }

                // 서버가 더하는 메뉴 줄(AppHome) — 로그인한 사람은 「내 계정」 메뉴 끝에서 본다
                if auth.user == nil { AppHomeMenuSection() }

                Section("저작권") {
                    Text(Copyright.notice).font(.footnote).foregroundStyle(Bq.muted)
                    Text("제목 글꼴: 고운돋움(SIL Open Font License 1.1)").font(.footnote).foregroundStyle(Bq.muted)
                }

                Section {
                    // 안드로이드 SettingsScreen 맨 아래 「퀴즈로 돌아가기」 — 첫 화면(홈)으로
                    Button("퀴즈로 돌아가기") {
                        path = NavigationPath()
                        openHome()
                    }
                    .font(.body).foregroundStyle(Bq.muted).frame(maxWidth: .infinity)
                    .accessibilityIdentifier("settings.backToQuiz")
                }
                .listRowBackground(Color.clear)

                Section {
                    // 지금 깔린 판 — 문의 때 「어느 버전인가요」를 화면에서 바로 읽는다(안드로이드 appVersionLine)
                    LabeledContent("앱 버전", value: version)
                        .accessibilityIdentifier("app-version")
                }
            }
            .scrollContentBackground(.hidden)
            .background(Bq.page.ignoresSafeArea())
            .refreshable { await auth.refresh() }
    }

    /// 화면 안 링크 — 공통 화면은 쌓고, 설정·계정·로그인은 이 화면 맨 위(계정 칸)로, 첫 화면은 홈 탭으로
    private func handle(_ p: String) {
        if let r = CommonRoute(path: p) {
            // 합친 화면: 도움말은 「사용법」 칸으로(쌓지 않는다)
            if close != nil, r == .help { path = NavigationPath(); segment = HelpSettings.help; return }
            path.append(r)
            return
        }
        // 앱에 없는 우리 주소는 웹 화면으로(12-29)
        if AppRoute.isWeb(p) { PushRouter.shared.open(url: p); return }
        path = NavigationPath()
        if close != nil { segment = HelpSettings.settings }
        if p == "/" { openHome() }
    }

    /// 안내 줄 — NavigationLink(value:) 와 같은 길(path 에 쌓기). 목록이 붙이는 chevron 대신 GO 알약을 단다(12-15 시안 6번)
    private func route(_ title: String, _ r: CommonRoute) -> some View {
        // 합친 화면에서는 「앱 사용 정보」 줄이 「사용법」 칸으로 넘긴다(같은 화면을 한 겹 더 쌓지 않는다). 설정 탭에서는 예전 그대로 쌓는다
        Button { if close != nil, r == .help { segment = HelpSettings.help } else { path.append(r) } } label: {
            HStack {
                Text(title).foregroundStyle(Bq.body)
                Spacer(minLength: 8)
                GoPill()
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(GoRowButtonStyle())
    }

    private func soundToggle(_ title: String, _ detail: String, _ on: Binding<Bool>, id: String) -> some View {
        Toggle(isOn: on) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).foregroundStyle(Bq.body)
                Text(detail).font(.footnote).foregroundStyle(Bq.muted)
            }
        }
        .tint(Bq.accent)
        .accessibilityIdentifier(id)
    }
}

/// 「도움말·설정」 합친 화면의 두 칸(2026-12-22 사용자 지시) — 설정(첫 칸) · 사용법
enum HelpSettings {
    static let settings = "settings"
    static let help = "help"
    static let segments: [(id: String, label: String)] = [(settings, "설정"), (help, "사용법")]

    /// 공통 경로가 도착할 칸 — 도움말(/help)은 사용법 칸, 그 밖(계정·로그인·구독·결제 내역·문의·약관)은 설정 칸 위에 그 화면을 쌓는다
    static func segment(for route: CommonRoute) -> String? {
        route == .help ? help : settings
    }

    /// 처음 열 칸 — /help·/help-settings?tab=help 는 사용법, 그 밖은 설정
    static func startSegment(_ path: String?) -> String {
        guard let path else { return settings }
        let comps = URLComponents(string: path)
        if comps?.path == "/help" { return help }
        if comps?.path == "/help-settings", comps?.queryItems?.contains(where: { $0.name == "tab" && $0.value == "help" }) == true { return help }
        return settings
    }
}

/// 설정 첫 화면 문장 — 안드로이드 SettingsScreen.kt 글자 그대로
enum SettingsCopy {
    /// 홈 화면 「오늘의 말씀」 위젯 안내(12-18, 안드로이드 설정 카드와 같은 첫 문장)
    static let widgetLead = "날마다 한 구절을 홈 화면에서 만나요. 누르면 그 장이 열려요."
    static let widgetHowTo = "홈 화면의 빈 곳을 길게 누르고 왼쪽 위 「편집」 › 「위젯 추가」에서 「성경 퀴즈 노트」를 찾아 추가해요."
    static let intro = "이 기기의 화면·소리와, 계정에 저장되는 알림을 정해요. 제보와 약관도 여기 있어요."
    /// 안드로이드 카드 제목 「알림과 오늘의 퀴즈」 — iOS 는 그 카드를 한 화면(PushSettingsView)으로 연다
    static let notifyRow = "알림과 오늘의 퀴즈"
    static let accountScope = "계정에 저장돼요. 다른 기기로 로그인해도 그대로예요."
    static let backToSettings = "설정으로 돌아가기"
}

/// 밝기 모드 — 안드로이드 UiSettings(라이트·다크·시스템, 기본 시스템). 루트 뷰에 `.bqAppearance()` 를 붙이면 앱 전체에 걸린다.
enum AppTheme {
    static let key = "theme"
    static let system = "system"
    static let options: [(String, String)] = [("light", "라이트"), ("dark", "다크"), ("system", "시스템")]

    /// 저장값이 고르고 있는 칸 — 모르는 값은 「시스템」(scheme 이 nil 을 주는 것과 같은 뜻)
    static func selected(_ raw: String) -> String {
        options.contains(where: { $0.0 == raw }) ? raw : system
    }

    static func scheme(_ raw: String) -> ColorScheme? {
        switch raw {
        case "light": return .light
        case "dark": return .dark
        default: return nil
        }
    }
}

struct AppearanceModifier: ViewModifier {
    @AppStorage(AppTheme.key) private var theme = AppTheme.system
    func body(content: Content) -> some View { content.preferredColorScheme(AppTheme.scheme(theme)) }
}

extension View {
    func bqAppearance() -> some View { modifier(AppearanceModifier()) }
}

struct WebPage: Identifiable {
    let url: URL
    var id: String { url.absoluteString }
}

struct SafariView: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> SFSafariViewController { SFSafariViewController(url: url) }
    func updateUIViewController(_ controller: SFSafariViewController, context: Context) {}
}

