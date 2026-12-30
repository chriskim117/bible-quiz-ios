import Combine
import SwiftUI

// 우리 모임(/group) — 안드로이드 Group.kt GroupScreen·GroupViewModel. 응답은 app/api/group GET(계약 group.json), 문장·구성은 웹 app/group/page.tsx.
// 이번 주 모임·계획은 GroupWeekly.swift, 나눔 게시판은 GroupBoard.swift, 모임 시간은 GroupMeetingView.swift, 골든벨은 GoldenbellView.swift.

@MainActor
final class GroupHomeModel: ObservableObject {
    @Published var status: GroupStatus?
    @Published var failed = false
    @Published var notice: String?
    @Published var busy = false
    @Published var createError: String?
    /// 게시판별 알림 저장에 실패했다(12-30)
    @Published var boardPushFailed = false
    @Published var rotated: GroupRotateReply?
    @Published var books: [BookPublic] = []
    /// 모임이 있어도 「모임 추가」(만들기·초대 안내)를 펼쳤는가
    @Published var adding = false
    /// 모임을 바꿀 때마다 오른다 — 아래 카드(이번 주 모임·게시판)가 새 모임 것을 다시 받게 id 로 쓴다
    @Published var generation = 0
    private var started = false

    func start() async {
        guard !started else { return }
        started = true
        // 2026-12-02 모임 진입이 한 박자 늦었다 — 지난번에 본 모임을 먼저 그리고 곧바로 새로 받는다(안드로이드 GroupViewModel 과 같다)
        showSnapshot()
        async let b = GroupApi.books()
        await load()
        books = await b
    }

    /// 저장본 자리 — 고른 모임마다 따로(x-bq-group 이 응답을 가른다)
    private var snapshotKey: String { "group-" + (GroupSelection.id ?? "default") }
    private var snapshotOwner: String? { CommentaryStore.owner(origin: ApiClient.shared.origin) }

    private func showSnapshot() {
        guard status == nil, let owner = snapshotOwner,
              let data = ScreenSnapshotStore.shared.get(owner: owner, key: snapshotKey),
              let s = ApiClient.decode(GroupStatus.self, data) else { return }
        status = s
    }

    /// 계정이 바뀌었다 — 앞 계정(또는 손님)의 화면을 지우고 새로 받는다. 저장본은 쿠키별이라 새 계정 것이 있으면 먼저 그린다
    func reloadForAccountChange() async {
        status = nil
        adding = false
        showSnapshot()
        await load()
    }

    /// 요청 번호 — 모임을 바꾸는 사이 먼저 나간 응답이 늦게 와도 고른 모임 화면을 덮지 않는다(R2 P2-1)
    private var loadSeq = 0

    func load() async {
        loadSeq += 1
        let my = loadSeq
        let key = snapshotKey
        let r = await GroupApi.get("/api/group")
        guard GroupHomeRules.isCurrent(my, latest: loadSeq, sentKey: key, nowKey: snapshotKey) else { return }
        let s = GroupApi.decode(GroupStatus.self, r)
        if let s { status = s }
        failed = s == nil
        #if DEBUG
        if UIFixture.kind != nil { return } // 대역 응답을 기기에 남기지 않는다 — 뒤의 손님 화면에 회원 모임이 먼저 그려진다
        #endif
        if s != nil, key == snapshotKey, let owner = snapshotOwner, case .ok(_, let data) = r {
            ScreenSnapshotStore.shared.put(owner: owner, key: key, data: data)
        }
    }

    /// 게시판별 알림 저장 — 시험은 가짜로 바꾼다. 대상 모임은 GroupApi 가 싣는 x-bq-group
    var sendBoardPush: ([String: Bool]) async -> ApiResult = { await GroupApi.send(GroupBoardPushText.path, method: "PUT", body: GroupBoardPushText.body($0)) }
    private var pushQueue: Task<Void, Never>?
    private var pushPending = 0

    private func editBoardPush(_ groupId: String?, _ f: (GroupBoardPush) -> GroupBoardPush) {
        // 저장하는 사이 모임을 바꿨으면 다른 모임의 값을 건드리지 않는다
        guard var s = status, var g = s.group, g.id == groupId, let p = g.boardPush else { return }
        g.boardPush = f(p); s.group = g; status = s
    }

    /// 누르는 즉시 바꾸고 차례대로 저장한다. 실패하면 그때 바꾼 칸만 되돌린다
    @discardableResult
    func setBoardPush(_ change: [String: Bool]) -> Task<Void, Never>? {
        guard let g = status?.group, let now = g.boardPush else { return nil }
        let before = Dictionary(uniqueKeysWithValues: change.keys.map { ($0, now[$0] ?? true) })
        editBoardPush(g.id) { $0.with(change) }
        boardPushFailed = false
        pushPending += 1
        let prev = pushQueue
        let task = Task { [weak self] in
            await prev?.value
            guard let self else { return }
            // 서버의 쓰기 한도는 초당 한 번이다 — 두 칸을 잇달아 누르면 뒤의 것이 429 다. 처리 전에 거절된 것이라 잠깐 뒤 다시 보낸다
            var r = await self.sendBoardPush(change)
            for _ in 0..<3 {
                guard case .http(429, _) = r else { break }
                try? await Task.sleep(nanoseconds: 1_100_000_000)
                r = await self.sendBoardPush(change)
            }
            self.pushPending -= 1
            if GroupApi.isOk(r), let saved = GroupApi.decode(GroupBoardPushReply.self, r)?.boards {
                if self.pushPending == 0 { self.editBoardPush(g.id) { _ in saved } } // 뒤에 누른 것이 남았으면 덮지 않는다
            } else {
                self.editBoardPush(g.id) { $0.with(before) }
                self.boardPushFailed = true
            }
        }
        pushQueue = task
        return task
    }

    /// 초대 링크(/group?join=코드)로 합류 — 웹과 같은 문장
    func join(_ code: String) async {
        let r = await GroupApi.post("/api/group/join", ["code": code])
        let reply = GroupApi.decode(GroupJoinReply.self, r)
        if GroupApi.isOk(r) {
            if let id = reply?.id { GroupSelection.set(id) }
            notice = "\"\(reply?.name ?? "")\" 모임에 함께하게 됐어요 🌿"
        } else if GroupApi.code(r) == "LOGIN_REQUIRED" {
            notice = bqCopy("모임에 참여하려면 먼저 로그인해주세요. 로그인 후 초대 링크를 다시 열면 돼요.")
        } else {
            notice = GroupApi.message(r, "모임 참여에 실패했어요")
        }
        adding = false
        generation += 1
        await load()
    }

    func create(name: String, maxMembers: Int) async {
        guard !busy, name.trimmingCharacters(in: .whitespaces).count >= 2 else { return }
        busy = true
        createError = nil
        let r = await GroupApi.post("/api/group", ["name": name, "maxMembers": maxMembers])
        if GroupApi.isOk(r) {
            if let id = GroupApi.decode(GroupCreateReply.self, r)?.id { GroupSelection.set(id) }
            adding = false
            generation += 1
        } else {
            createError = GroupApi.message(r, "모임을 만들지 못했어요")
        }
        await load()
        busy = false
    }

    func leave(memberId: String?) async {
        guard !busy else { return }
        busy = true
        notice = nil
        var body: [String: Any] = [:]
        if let memberId { body["memberId"] = memberId }
        let r = await GroupApi.post("/api/group/leave", body)
        if !GroupApi.isOk(r) {
            notice = GroupApi.message(r, memberId == nil ? "모임에서 나가지 못했어요. 다시 시도해 주세요." : "조원을 내보내지 못했어요. 다시 시도해 주세요.")
        } else if memberId == nil {
            // 나간 모임을 고른 채 두지 않는다 — 다음 모임(기본)으로
            GroupSelection.set(nil)
            generation += 1
        }
        await load()
        busy = false
    }

    func setGoal(bookId: Int, chapter: Int) async {
        guard chapter >= 1 else { return }
        let r = await GroupApi.post("/api/group/goal", ["bookId": bookId, "chapter": chapter])
        if !GroupApi.isOk(r) { notice = GroupApi.message(r, "목표를 정하지 못했어요") }
        await load()
    }

    /// 초대 코드 재발급 — 결과를 분명히 말한다. 끊겼으면 바뀌었다고 단정하지 않는다. 옛 코드는 어디에도 다시 보이지 않는다.
    func rotate() async {
        guard !busy else { return }
        busy = true
        notice = nil
        rotated = nil
        let r = await GroupApi.patch("/api/group")
        switch r {
        case .ok:
            if let d = GroupApi.decode(GroupRotateReply.self, r), let c = d.inviteCode, !c.isEmpty { rotated = d }
            else { notice = "새 링크를 만들었어요. 아래에서 확인해 주세요." }
        case .http: notice = GroupApi.message(r, "새 링크를 만들지 못했어요. 지금 링크는 그대로예요.")
        case .network: notice = "연결이 끊겨 결과를 확인하지 못했어요. 아래 링크를 확인한 뒤 다시 시도해 주세요."
        }
        await load()
        busy = false
    }

    /// 모임 고르기 — 헤더(x-bq-group)를 바꾸고 다시 불러온다
    func pick(_ id: String) async {
        GroupSelection.set(id)
        adding = false
        notice = nil
        rotated = nil
        generation += 1
        await load()
    }

    /// 리더 넘기기 — 넘긴 사람은 그 모임 조원으로 남는다
    func transfer(memberId: String, nickname: String) async {
        guard !busy else { return }
        busy = true
        notice = nil
        let r = await GroupApi.post("/api/group/transfer", ["memberId": memberId])
        // 화면을 먼저 새 역할로 바꾼 뒤 안내한다(웹과 같은 순서)
        await load()
        notice = GroupApi.isOk(r) ? GroupText.transferDone(nickname) : GroupApi.message(r, "리더를 넘기지 못했어요")
        generation += 1
        busy = false
    }

    /// 모임 닫기 — 이름을 그대로 적어야 서버가 받는다. 기록은 지우지 않고 표시만(되살리기 없음)
    func close(confirmName: String, groupName: String) async {
        guard !busy else { return }
        busy = true
        notice = nil
        let r = await GroupApi.delete("/api/group", ["confirmName": confirmName])
        if GroupApi.isOk(r) { GroupSelection.set(nil) }
        await load()
        notice = GroupApi.isOk(r) ? GroupText.closeDone(groupName) : GroupApi.message(r, "모임을 닫지 못했어요")
        generation += 1
        busy = false
    }

    func memberCard(_ nickname: String) async -> Result<GroupMemberCard, GoldenbellNotifyError> {
        let r = await GroupApi.get("/api/group/member/" + GroupApi.enc(nickname))
        switch r {
        case .ok:
            if let c = GroupApi.decode(GroupMemberCard.self, r) { return .success(c) }
            return .failure(GoldenbellNotifyError(message: "지금은 볼 수 없어요. 잠시 후 다시 시도해 주세요."))
        case .http: return .failure(GoldenbellNotifyError(message: GroupApi.message(r, "지금은 볼 수 없어요. 잠시 후 다시 시도해 주세요.")))
        case .network: return .failure(GoldenbellNotifyError(message: "연결을 확인한 뒤 다시 시도해 주세요."))
        }
    }

    func goldenbellPage(_ page: Int) async -> GroupGoldenbellPage? {
        GroupApi.decode(GroupGoldenbellPage.self, await GroupApi.get("/api/goldenbell/records?page=\(page)"))
    }
}

/// 늦게 온 /api/group 응답을 받을지 — 가장 최근 요청이고, 보낸 뒤 고른 모임(x-bq-group)이 바뀌지 않았을 때만
enum GroupHomeRules {
    static func isCurrent(_ my: Int, latest: Int, sentKey: String, nowKey: String) -> Bool { my == latest && sentKey == nowKey }
}

private struct GroupConfirm: Identifiable {
    let id = UUID()
    let message: String
    let action: () -> Void
}

private struct GroupNickname: Identifiable {
    let id: String
}

/// 모임 탭 하나 — 리드가 탭 구조(BibleQuizNoteApp.swift)에 GroupHomeView() 로 연결한다.
/// go 는 모임 탭 밖(퀴즈 탭 "/", 설정 탭 "/account"·"/login", 초장 "/meadow", 랭킹 "/ranking")으로 가는 길 — 주지 않으면 그 단추를 그리지 않는다.
struct GroupHomeView: View {
    var go: ((String) -> Void)?
    @StateObject private var model = GroupHomeModel()
    @ObservedObject private var links = InviteLinks.shared
    @State private var path: [GroupRoute] = []
    @State private var confirm: GroupConfirm?
    @State private var card: GroupNickname?
    @State private var boardCount: Int?
    @State private var closeOpen = false
    @State private var closeName = ""
    @State private var login = false
    /// 로그인 상태 — 바뀌면 모임을 다시 읽는다(2026-12-06 실기기: 설정 탭에서 로그인했는데 먼저 열어 둔 모임 탭은 「로그인 후 이용」 그대로였다)
    @ObservedObject private var auth: AuthModel = .shared
    @State private var share: BqShareRequest?
    @State private var boardOpen = false
    @State private var newsOpen = false
    @State private var newsCount: Int?
    @State private var forestOpen = false
    @State private var recordsOpen = false

    init(go: ((String) -> Void)? = nil) { self.go = go }

    private var origin: String { ApiClient.shared.origin.absoluteString }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        Color.clear.frame(height: 0).id("top")
                        header
                        content
                        if let go {
                            GroupLink("퀴즈로 돌아가기", color: Bq.muted) { go("/") }.frame(maxWidth: .infinity).padding(.top, 16)
                        }
                        CopyrightFooter()
                    }
                    .padding(.horizontal, 16).padding(.vertical, 24)
                }
                // 알림은 맨 위에 뜬다 — 아래쪽 단추를 누른 사람도 결과를 보게 그리로 올린다
                .onChange(of: model.notice) { n in if n != nil { withAnimation { proxy.scrollTo("top", anchor: .top) } } }
            }
            .background(Bq.page.ignoresSafeArea())
            .navigationTitle("우리 모임")
            .navigationBarTitleDisplayMode(.inline)
            .refreshable { await model.load() }
            .navigationDestination(for: GroupRoute.self) { route in destination(route) }
        }
        .environment(\.groupPush, { path.append($0) })
        .environment(\.groupGo, go)
        .environment(\.groupBoardPush, model.status?.group?.boardPush)
        .task { await model.start() }
        // 게시판 칸 「(글 수) N」 — 진입·복귀·모임 바꿈 때 다시 받는다
        .task(id: "\(model.generation):\(model.status?.selectedGroupId ?? "")") { await GroupBoardBadges.shared.refresh(force: true) }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in Task { await GroupBoardBadges.shared.refresh() } }
        // 탭은 한 번 만들어지면 살아 있어 start 가 다시 돌지 않는다 — 로그인·로그아웃·계정 전환 때 새로 받는다
        .onChange(of: auth.user?.userCode) { _ in Task { await model.reloadForAccountChange() } }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willEnterForegroundNotification)) { _ in Task { await model.load() } }
        .onReceive(links.$pending.compactMap { $0 }) { link in
            links.pending = nil
            open(link)
        }
        .alert("", isPresented: Binding(get: { confirm != nil }, set: { if !$0 { confirm = nil } }), presenting: confirm) { c in
            Button("확인") { c.action() }
            Button("취소", role: .cancel) {}
        } message: { c in Text(c.message) }
        .sheet(item: $card) { GroupMemberCardSheet(nickname: $0.id, model: model, go: go) }
        .bqShareHost($share)
        .sheet(isPresented: $login, onDismiss: { Task { await model.load() } }) { GroupLoginSheet() }
    }

    private func open(_ link: InviteLink) {
        switch link {
        case .join(let code): path = [.join(code: code)]
        case .joinNow(let code): path = []; Task { await model.join(code) }
        case .pick(let id): path = []; Task { await model.pick(id) }
        case .group: path = []
        case .meeting: path = [.meeting]
        case .goldenbell(let code): path = [.goldenbell(code: code)]
        case .gift(let code, let ref): path = [.gift(code: code, ref: ref)]
        }
    }

    @ViewBuilder private func destination(_ route: GroupRoute) -> some View {
        switch route {
        case .meeting: GroupMeetingView()
        case .goldenbell(let code):
            GoldenbellView(startCode: code).bqSwitch("goldenbell")
                .environment(\.bqWebPath, "/goldenbell" + (code.map { "?code=" + GardenNet.enc($0) } ?? ""))
        case .chapter(let bookId, let chapter): ChapterView(start: ChapterRef(bookId: bookId, chapter: chapter))
        case .quiz(let verseId, let recite, let from): QuizView(entry: .of(verseId: verseId, recite: recite), from: from)
        case .goalQuiz(let bookId, let chapter): QuizView(entry: .goal(bookId: bookId, chapter: chapter))
        case .join(let code): InviteJoinView(code: code) { c in path = []; Task { await model.join(c) } }
        case .gift(let code, let ref): InviteGiftView(code: code, ref: ref)
        }
    }

    @ViewBuilder private var header: some View {
        // 「함께」 탭과 같은 머리 — 앱 그림 + 가운데 제목·가운데 부제(2026-12-27 사용자 지시)
        BqBrandTitle("우리 모임")
        Text("서로의 암송을 들어주고 궁금한 것을 물어보는 자리예요. 듣고 답하는 건 누구나 할 수 있어요.")
            .foregroundStyle(Bq.muted).multilineTextAlignment(.center).frame(maxWidth: .infinity)
            .fixedSize(horizontal: false, vertical: true)
        if let n = model.notice {
            Text(n).multilineTextAlignment(.center).foregroundStyle(Bq.accentStrong)
                .padding(.horizontal, 16).padding(.vertical, 12).frame(maxWidth: .infinity)
                .background(Bq.softPanel, in: RoundedRectangle(cornerRadius: 16))
                .accessibilityAddTraits(.updatesFrequently)
        }
        if let s = model.status, s.loggedIn == true, let groups = s.groups, !groups.isEmpty {
            // 내 모임 고르기(2026-11-26) — 종이 대표 카드 안에 「내 모임 n / N」·이름·조원 이니셜·모임 바꾸기·「＋ 모임 추가」
            GroupHeroCard(model: model, status: s, groups: groups, adding: model.adding,
                          pick: { id in Task { await model.pick(id) } },
                          toggleAdding: { model.adding.toggle(); model.createError = nil })
            Text(GroupText.limitLine(limit: s.groupLimit ?? 3, count: groups.count)).font(.subheadline).foregroundStyle(Bq.muted)
        }
        // 모임 서브 메뉴 — 초장과 랭킹은 로그인 여부·모임 소속과 무관하게 열려 있다(확정안: 색 원 아이콘 2칸 타일)
        if let go {
            HStack(spacing: 10) {
                ForEach([("leaf", BqTone.garden, "선한 목자의 초장", "/meadow"), ("trophy", BqTone.lilac, "랭킹", "/ranking")], id: \.3) { icon, tone, label, href in
                    Button { go(href) } label: {
                        HStack(spacing: 10) {
                            BqIconCircle(systemName: icon, tone: tone)
                            Text(label).font(.callout.bold()).foregroundStyle(Bq.title).multilineTextAlignment(.leading)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 0)
                        }
                        .padding(12).frame(maxWidth: .infinity, minHeight: 60)
                        .background(Bq.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(Bq.line.opacity(0.6), lineWidth: 1))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(label)
                }
            }
        }
        // 손님·모임 없음 — 모임이 무엇을 하는 곳인지와 첫 동작. 모임이 있으면 아래 group.first 가 맡는다
        OnboardingHint("group.start", present: model.status.map { !$0.isIn } ?? false)
    }

    @ViewBuilder private var content: some View {
        if let s = model.status {
            VStack(alignment: .leading, spacing: 16) {
                if !model.adding && s.roleValue == "leader", let g = s.group {
                    leader(g)
                } else if !model.adding && s.roleValue == "member", let g = s.group {
                    member(g)
                } else if s.loggedIn != true {
                    GroupCard {
                        Text("모임 기능은 로그인 후 이용할 수 있어요.").foregroundStyle(Bq.muted).multilineTextAlignment(.center).frame(maxWidth: .infinity)
                        // 로그인을 마치면 모임 탭으로 돌아온다(안드로이드 Group.kt /login?next=%2Fgroup)
                        Button("로그인하러 가기") { if let go { go(GroupText.guestLoginPath) } else { login = true } }.buttonStyle(SecondaryButtonStyle())
                    }
                } else {
                    GroupCreateCard(busy: model.busy, error: model.createError) { name, n in Task { await model.create(name: name, maxMembers: n) } }
                    GroupCard {
                        Text("초대받았나요?").font(Bq.display(17, relativeTo: .headline)).bold().foregroundStyle(Bq.accentStrong).frame(maxWidth: .infinity)
                        Text(bqCopy("리더가 보낸 초대 링크를 열면 바로 모임에 참여돼요.")).foregroundStyle(Bq.muted).multilineTextAlignment(.center).frame(maxWidth: .infinity)
                    }
                }
            }
            .id("\(model.generation):\(s.selectedGroupId ?? "")")
        } else if model.failed {
            Text("모임을 불러오지 못했어요.")
            Button("다시 시도") { Task { await model.load() } }.buttonStyle(SecondaryButtonStyle())
        } else {
            JesusLoadingView()
        }
    }

    /// 이 모임 인원(리더 포함) — 서버 memberCount(조원도 받는다, 12-11), 옛 서버면 명단+1. 조원은 명단을 못 받아 「1명만 봐요」로 틀렸다
    private func memberCount(_ g: GroupInfo) -> Int { g.memberCount ?? ((g.members?.count ?? 0) + 1) }

    @ViewBuilder private func sharedSections(_ g: GroupInfo, role: String, inviteUrl: String?) -> some View {
        OnboardingHint("group.first")
        GroupFold(title: "🗣️ 나눔 게시판", hint: GroupText.boardHint(boardCount), open: $boardOpen, board: "board") {
            GroupBoardView(role: role, memberCount: memberCount(g), inviteUrl: inviteUrl, goal: g.goal) { boardCount = $0; Task { await GroupBoardBadges.shared.refresh() } }.bqSwitchNote("groupPosts")
        }
        GroupProgressSection(progress: g.progress) { card = GroupNickname(id: $0) }
        GroupFold(title: "🌳 우리 모임 숲", hint: "전체 \((g.forest ?? []).count)그루", open: $forestOpen) {
            GroupForestSection(forest: g.forest ?? [], goal: g.goal, totals: g.forestTotals) { card = GroupNickname(id: $0) }
        }
        if !(g.goldenbell ?? []).isEmpty {
            GroupFold(title: "🔔 골든벨 기록", hint: "우리 모임이 함께한 지난 판들", open: $recordsOpen) {
                GroupGoldenbellRecords(records: g.goldenbell ?? [], model: model)
            }
        }
    }

    /// 공유 게시판(2026-12-09, GroupNews.swift) — 12-10 사용자: 「이번 주 모임」과 「큐티 나눔」 사이에 놓는다(GroupWeeklySection 이 꽂는다)
    private var newsFold: AnyView {
        AnyView(GroupFold(title: GroupNewsText.title, hint: GroupNewsText.hint(newsCount), open: $newsOpen, board: "news") {
            GroupNewsView(pushElsewhere: model.status?.group?.boardPush != nil) { newsCount = $0; Task { await GroupBoardBadges.shared.refresh() } }.bqSwitchNote("groupPosts")
        })
    }

    @ViewBuilder private func leader(_ g: GroupInfo) -> some View {
        let inviteUrl = g.inviteCode.map { "\(origin)/join/\($0)" }
        GroupWeeklySection(role: "leader", goal: g.goal, memberCount: memberCount(g), afterMeeting: newsFold)
        GroupCard {
            Text(g.name).font(Bq.display(19, relativeTo: .headline)).bold()
            Text(GroupBoardPushText.headcount(members: g.members?.count ?? 0, capacity: g.maxMembers)).font(.subheadline).foregroundStyle(Bq.muted)
            if let cap = g.maxMembers {
                GroupCapacityEditor(current: g.members?.count ?? 0, maxMembers: cap) { await model.load() }
                    .id("\(g.id ?? ""):\(cap)")
            }
            Button(bqCopy("카카오톡으로 초대하기")) { if let u = inviteUrl { share = .groupInvite(name: g.name, url: u, origin: origin) } }
                .buttonStyle(PrimaryButtonStyle())
            if let u = inviteUrl { Text(u).font(.subheadline).textSelection(.enabled).frame(maxWidth: .infinity) }
            GroupLink("새 링크 만들기 (지금 링크는 못 쓰게 돼요)") {
                confirm = GroupConfirm(message: "새 링크를 만들면 지금 링크는 바로 못 쓰게 돼요. 이미 나눠 준 링크로는 아무도 들어올 수 없어요. 계속할까요?") { Task { await model.rotate() } }
            }
            .disabled(model.busy).frame(maxWidth: .infinity)
            if let r = model.rotated, let code = r.inviteCode {
                let url = "\(origin)/join/\(code)"
                GroupPanel {
                    Text("새 링크를 만들었어요. 지금까지 나눠 준 링크로는 이제 아무도 들어올 수 없어요.").bold()
                    Text(url).font(.subheadline).textSelection(.enabled)
                    if let exp = r.inviteExpiresAt { Text("이 링크는 \(GroupDate.monthDay(exp))까지 쓸 수 있어요.").font(.subheadline) }
                    HStack(spacing: 16) {
                        Button("새 링크 다시 보내기") { share = .groupInvite(name: g.name, url: url, origin: origin) }.font(.body.bold())
                        Button("확인했어요") { model.rotated = nil }
                    }
                    .frame(minHeight: 44)
                }
            }
        }
        sharedSections(g, role: "leader", inviteUrl: inviteUrl)
        Button("🔔 말씀 골든벨 열기 — 모임에서 다 같이 퀴즈쇼") { path.append(.goldenbell(code: nil)) }.buttonStyle(PrimaryButtonStyle())
        GoldenbellHowToButton().frame(maxWidth: .infinity)
        GroupGoalPicker(books: model.books) { b, c in Task { await model.setGoal(bookId: b, chapter: c) } }
        GroupCard("조원") {
            let members = g.members ?? []
            if members.isEmpty {
                Text(bqCopy("아직 조원이 없어요. 초대 링크를 보내보세요!")).multilineTextAlignment(.center).frame(maxWidth: .infinity)
            }
            ForEach(Array(members.enumerated()), id: \.element.id) { i, m in
                if i > 0 { Divider() }
                HStack(spacing: 8) {
                    GroupMemberName(nickname: m.nickname) { card = GroupNickname(id: $0) }
                    Spacer()
                    Button("리더 넘기기") {
                        if !model.busy { confirm = GroupConfirm(message: GroupText.transferConfirm(m.nickname)) { Task { await model.transfer(memberId: m.id, nickname: m.nickname) } } }
                    }
                    .font(.subheadline).foregroundStyle(Bq.muted)
                    Button("내보내기") { confirm = GroupConfirm(message: "이 조원을 내보낼까요?") { Task { await model.leave(memberId: m.id) } } }
                        .font(.subheadline).underline().disabled(model.busy)
                }
                .frame(minHeight: 44)
            }
        }
        // 모임 닫기(2026-11-26) — 웹 data-group-close 와 같은 문장. 이름을 그대로 적어야 닫힌다
        GroupCard("모임 닫기") {
            Text(GroupText.closeBody).foregroundStyle(Bq.muted)
            if !closeOpen {
                Button("모임 닫기") { closeOpen = true }.buttonStyle(SecondaryButtonStyle())
            } else {
                Text(GroupText.closeAsk(g.name))
                TextField("", text: $closeName).textFieldStyle(.roundedBorder).groupLimit($closeName, 60).accessibilityLabel("닫을 모임 이름")
                HStack(spacing: 8) {
                    Button("그만두기") { closeOpen = false; closeName = "" }.buttonStyle(SecondaryButtonStyle())
                    Button("닫기") {
                        let typed = closeName
                        closeOpen = false
                        closeName = ""
                        Task { await model.close(confirmName: typed, groupName: g.name) }
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(model.busy || !GroupText.sameName(closeName, g.name))
                }
            }
        }
    }

    @ViewBuilder private func member(_ g: GroupInfo) -> some View {
        GroupWeeklySection(role: "member", goal: g.goal, memberCount: memberCount(g), afterMeeting: newsFold)
        // 조원 응답에는 초대 코드가 없어 inviteUrl 은 nil — 웹과 같다
        sharedSections(g, role: "member", inviteUrl: nil)
        GroupCard {
            Text(g.name).font(Bq.display(19, relativeTo: .headline)).bold()
            Text("리더: \(g.leaderNickname ?? "")").font(.subheadline).foregroundStyle(Bq.muted)
            GroupPanel { Text("서로의 암송을 들어주고 궁금한 것을 물어보는 조예요. 듣고 답하는 건 누구나 할 수 있어요 🌿") }
            Button("모임에서 나가기") { confirm = GroupConfirm(message: "모임에서 나갈까요?") { Task { await model.leave(memberId: nil) } } }
                .buttonStyle(SecondaryButtonStyle()).disabled(model.busy)
        }
    }
}

/// 모임 탭의 대표 카드(확정안) — 평범한 종이 카드에 모임 이름만 색을 넣는다(12-22 사용자 정정). 받은 데이터만 그린다(조원 이니셜은 명단이 있을 때만).
private struct GroupHeroCard: View {
    let model: GroupHomeModel
    let status: GroupStatus
    let groups: [GroupTab]
    let adding: Bool
    let pick: (String) -> Void
    let toggleAdding: () -> Void

    private var selectedIndex: Int? { groups.firstIndex { $0.id == status.selectedGroupId } }
    private var selected: GroupTab? { selectedIndex.map { groups[$0] } }
    /// 모임 이름 색 — 카드 안에서 색을 넣는 곳은 이 이름 하나뿐이다(12-22 사용자: 「생성된 모임명만 색을 넣고 나머지 프레임은 색감을 빼 달라」)
    private static let nameColor = Bq.dynamic(light: 0x47603F, dark: 0xA9BBA0)
    /// 이니셜 원 바탕 — 잎·블러시·라일락 옅은 색(라이트 값을 고정해 쓴다 — 다크 카드 위에서도 글자 대비가 유지된다)
    private static let dots: [(UInt32, UInt32)] = [(0xEEF2E7, 0x3A5036), (0xF7E7E5, 0x9B4F5B), (0xEFE9F3, 0x6C5A86), (0xFFFDF9, 0x3A5036)]

    private var hasPush: Bool { !adding && status.group?.boardPush != nil }

    @ViewBuilder private var people: some View {
        // 인원 — 리더·조원 모두 본다(12-30). 정원은 리더를 뺀 수라 둘을 나눠 적는다
        if !adding, let n = status.group?.memberCount {
            Text(GroupBoardPushText.headcount(members: n - 1, capacity: status.group?.capacity))
                .font(.subheadline).foregroundStyle(Bq.muted)
                .accessibilityIdentifier("group.headcount")
        }
        if !adding, let members = status.group?.members, !members.isEmpty {
            HStack(spacing: -8) {
                ForEach(Array(members.prefix(4).enumerated()), id: \.offset) { i, m in
                    let c = Self.dots[i % Self.dots.count]
                    Text(String(m.nickname.prefix(1)))
                        .font(.footnote.weight(.bold)).foregroundStyle(Bq.rgb(c.1))
                        .frame(width: 30, height: 30)
                        .background(Bq.rgb(c.0), in: Circle())
                        .overlay(Circle().stroke(Bq.card, lineWidth: 2))
                }
            }
            .accessibilityHidden(true)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center) {
                if let i = selectedIndex, !adding {
                    Text("내 모임 \(i + 1) / \(groups.count)").font(.subheadline.weight(.semibold)).foregroundStyle(Bq.muted)
                }
                Spacer(minLength: 8)
                if groups.count < (status.groupLimit ?? 3) {
                    Button(action: toggleAdding) {
                        // 누른 상태(추가 칸이 열림)만 이끼색으로 채운다. 평소에는 테두리 알약
                        Text(adding ? "＋ 모임 추가 닫기" : "＋ 모임 추가").font(.callout.weight(.semibold))
                            .foregroundStyle(adding ? Bq.onAccent : Bq.accentStrong)
                            .padding(.horizontal, 14).frame(minHeight: 44)
                            .background(adding ? Bq.accent : Color.clear, in: Capsule())
                            .overlay(Capsule().stroke(adding ? Color.clear : Bq.line, lineWidth: 1))
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            if !adding, let name = selected?.name ?? status.group?.name {
                Text(((selected?.role ?? status.role) == "leader" ? "👑 " : "") + name)
                    .font(Bq.display(26, relativeTo: .title)).bold().foregroundStyle(Self.nameColor)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
            }
            if hasPush {
                // 아래 칸은 「게시판 알림」 줄이 차지한다 — 잔가지는 인원 옆 빈 자리로(12-30 CI 캡처: 줄의 화살표와 겹쳤다)
                VStack(alignment: .leading, spacing: 12) { people }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .bqTwig(.trailing, size: 44, inset: 0)
            } else {
                people
            }
            // 모임이 둘 이상이면 고르기 알약 — 예전 모임 탭과 같은 단추·같은 이름
            if groups.count > 1 || adding {
                FlowLayout(spacing: 8) {
                    ForEach(groups) { tab in
                        let on = !adding && tab.id == status.selectedGroupId
                        Button { pick(tab.id) } label: {
                            Text((tab.role == "leader" ? "👑 " : "") + tab.name).font(.callout.weight(on ? .bold : .regular))
                                .foregroundStyle(on ? Bq.onAccent : Bq.accentStrong)
                                .padding(.horizontal, 14).frame(minHeight: 44)
                                .background(on ? Bq.accent : Color.clear, in: Capsule())
                                .overlay(Capsule().stroke(on ? Color.clear : Bq.line, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(on ? [.isSelected] : [])
                    }
                }
                .accessibilityElement(children: .contain)
                .accessibilityLabel("내 모임 고르기")
            }
            if !adding, let g = status.group, let push = g.boardPush {
                GroupBoardPushRow(groupName: g.name, model: model, value: push).id(g.id ?? g.name)
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        // 12-22 사용자: 프레임은 색감을 빼고 평범한 종이 카드로(바탕 card·테두리 line·약한 그림자, 다크는 기존 다크 카드)
        .background(Bq.card, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(Bq.line, lineWidth: 1))
        .shadow(color: Color.black.opacity(0.05), radius: 2, x: 0, y: 1)
        // 확정안 B — 오른쪽 아래 빈 자리 잔가지(일반용: 새순 선·블러시 꽃 점)
        .overlay(alignment: .bottomTrailing) {
            if !hasPush { Color.clear.frame(width: 76, height: 76).bqTwig(.bottomTrailing, size: 56, inset: 10).allowsHitTesting(false) }
        }
    }
}

/// 손님 로그인 — 설정 탭의 계정 칸을 그대로 띄운다(Apple 이 켜졌을 때만 로그인 수단이 보인다)
private struct GroupLoginSheet: View {
    @ObservedObject private var auth = AuthModel.shared
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            // 따로 된 로그인 화면(안드로이드 Login.kt) — 「게스트로 시작하기」·「돌아가기」는 시트를 닫는다
            LoginView(leave: { dismiss() })
                .commonDestinations()
                .navigationTitle("로그인")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("닫기") { dismiss() } } }
                .task { await auth.refresh(shared: true) }
                .onChange(of: auth.user?.nickname) { n in if n != nil { dismiss() } }
        }
    }
}

/// 닉네임 — 누르면 조원 카드. 내 이름에는 단추를 달지 않는다(내 정보는 계정 화면에).
struct GroupMemberName: View {
    let nickname: String
    var isSelf = false
    let open: (String) -> Void

    var body: some View {
        if isSelf {
            Text(nickname).foregroundStyle(Bq.title).lineLimit(1)
        } else {
            Button { open(nickname) } label: {
                Text(nickname).underline(pattern: .dot).lineLimit(1)
                .foregroundStyle(Bq.title)
                .frame(minHeight: 44)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(nickname) 정보 보기")
        }
    }
}

struct GroupMemberCardSheet: View {
    let nickname: String
    @ObservedObject var model: GroupHomeModel
    let go: ((String) -> Void)?
    @State private var result: Result<GroupMemberCard, GoldenbellNotifyError>?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    switch result {
                    case nil: Text("불러오는 중…")
                    case .failure(let e)?: Text(e.message).bold()
                    case .success(let c)?:
                        ForEach(Array(GroupText.cardRows(c).enumerated()), id: \.offset) { _, row in
                            HStack { Text(row.0); Spacer(); Text(row.1).bold() }
                        }
                        Text(GroupText.cardFootnote).font(.subheadline).foregroundStyle(Bq.muted)
                        if let go { GroupLink("내 정보 공개 설정") { dismiss(); go(AccountPrivacyFocus.path) } }
                    }
                }
                .padding(16)
            }
            .navigationTitle(nickname + (((try? result?.get())?.isLeader ?? false) == true ? " · 리더" : ""))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("닫기") { dismiss() } } }
            .task { result = await model.memberCard(nickname) }
        }
        .presentationDetents([.medium, .large])
    }
}

struct GroupProgressSection: View {
    let progress: GroupProgressBoard?
    let open: (String) -> Void

    var body: some View {
        if let p = progress, let rows = p.rows, !rows.isEmpty {
            GroupCard {
                HStack {
                    GroupCardTitle(text: "📋 이번 주 진도")
                    Spacer()
                    if p.goalLabel != nil { Text("\(p.total ?? 0)명 중 \(p.done ?? 0)명 함께").font(.subheadline) }
                }
                Text(p.goalLabel.map { "목표 · \($0)" } ?? bqCopy("이번 주 목표가 아직 없어요")).font(.subheadline).foregroundStyle(Bq.muted)
                ForEach(Array(rows.enumerated()), id: \.offset) { i, r in
                    if i > 0 { Divider() }
                    HStack(spacing: 6) {
                        Text(GroupText.progressIcon(r))
                        GroupMemberName(nickname: r.nickname, isSelf: r.isMe == true, open: open)
                        if r.role == "leader" { GroupRoleBadge(text: "리더") }
                        if r.isMe == true { GroupRoleBadge(text: "나") }
                        Spacer()
                        Text((p.goalLabel != nil && (r.goalVerses ?? 0) > 0 ? "\(r.goalVerses ?? 0)절 · " : "") + GroupText.quietLabel(r.quietDays))
                            .font(.subheadline).foregroundStyle(Bq.muted)
                    }
                }
            }
        }
    }
}

struct GroupForestSection: View {
    let forest: [GroupForestTree]
    let goal: GroupGoalProgress?
    let totals: GroupForestTotals?
    let open: (String) -> Void
    @State private var page = 0
    @Environment(\.groupPush) private var push

    var body: some View {
        if !forest.isEmpty {
            let size = GroupText.forestPageSize
            let pageCount = max(1, (forest.count + size - 1) / size)
            let pg = min(max(page, 0), pageCount - 1)
            Text("내 나무는 말씀을 심고 물 줄수록 푸르러져요 · 🌅는 새벽(4~8시) 물주기. 조원 나무는 모두 같은 그림이에요 — 누가 얼마나 했는지는 본인만 봐요.")
                .font(.subheadline).foregroundStyle(Bq.muted)
            if let t = totals {
                Text("\(GroupDate.label(t.since ?? ""))부터 우리 숲은 🍎\(t.fruits ?? 0) · 다시 물 준 구절 \(t.activeVerses ?? 0) · 새벽 \(t.dawnDays ?? 0)일 · \(t.wateredMembers ?? 0)명이 물을 줬어요.")
            }
            if let gl = goal {
                GroupPanel {
                    HStack {
                        Text("이번 주 목표 · \(gl.bookName) \(gl.chapter)장").bold()
                        Spacer()
                        Text("\(gl.planted ?? 0)/\(gl.total ?? 0)절").font(.subheadline)
                    }
                    ProgressView(value: Double(min(gl.planted ?? 0, gl.total ?? 0)), total: Double(max(1, gl.total ?? 0))).tint(Bq.accent)
                    // 목표 장에서 풀기 — 그 장 안에서 출제(bookIds·chapter, 안드로이드 Group.kt ForestSection 과 같은 문장)
                    Button(GroupText.goalQuizLabel) { push(.goalQuiz(bookId: gl.bookId, chapter: gl.chapter)) }
                        .buttonStyle(PrimaryButtonStyle())
                        .accessibilityIdentifier("group.goalQuiz")
                }
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                ForEach(Array(forest.dropFirst(pg * size).prefix(size).enumerated()), id: \.offset) { _, t in
                    VStack(spacing: 2) {
                        Text(GroupText.treeIcon(t)).font(.system(size: 26))
                        // 이름은 한 줄(넘치면 …), 「리더」는 그 아래 줄 — 좁은 칸에서 꺾이지 않게(12-30)
                        GroupMemberName(nickname: t.nickname, isSelf: t.isMe == true, open: open)
                        if t.role == "leader" { GroupRoleBadge(text: "리더") }
                        Text(t.isMe == true ? "이번 달 \(t.monthActiveVerses ?? 0)구절 · 🍎\(t.fruits ?? 0)" + ((t.monthDawnDays ?? 0) > 0 ? " · 🌅\(t.monthDawnDays ?? 0)" : "") : "함께 자라는 중")
                            .font(.caption).multilineTextAlignment(.center).foregroundStyle(Bq.muted)
                    }
                    .padding(.vertical, 10).padding(.horizontal, 4).frame(maxWidth: .infinity)
                    .background(Bq.softPanel, in: RoundedRectangle(cornerRadius: 16))
                }
            }
            GroupPager(page: pg, pageCount: pageCount, label: "모임 숲", total: forest.count, unit: "그루") { page = $0 }
        }
    }
}

struct GroupGoldenbellRecords: View {
    let records: [GroupGoldenbellRecord]
    @ObservedObject var model: GroupHomeModel
    @State private var history: GroupGoldenbellPage?
    @State private var failed = false

    private func want(_ p: Int) async {
        failed = false
        if let r = await model.goldenbellPage(p) { history = r } else { failed = true }
    }

    var body: some View {
        HStack {
            Text(history.map { "우리 모임이 함께한 판 \($0.total ?? 0)개" } ?? "우리 모임이 함께한 지난 판들이에요").font(.subheadline).foregroundStyle(Bq.muted)
            Spacer()
            GoldenbellHowToButton()
        }
        ForEach(history?.records ?? records) { r in
            GroupPanel {
                HStack {
                    Text(GroupDate.monthDay(r.playedAt)).font(.subheadline)
                    Spacer()
                    Text((r.scopeLabel.map { "\($0) · " } ?? "") + "\(r.rounds ?? 0)문제" + ((r.playerCount ?? 0) > 0 ? " · 참여 \(r.playerCount ?? 0)명" : "")).font(.subheadline)
                }
                GoldenbellPodium(players: r.players ?? [])
            }
        }
        if let h = history {
            GroupPager(page: h.page ?? 0, pageCount: h.pageCount ?? 1, label: "골든벨 기록") { p in Task { await want(p) } }
        } else {
            Button("지난 기록 전부 보기") { Task { await want(0) } }.buttonStyle(SecondaryButtonStyle())
        }
        if failed {
            HStack {
                Text("지난 기록을 불러오지 못했어요.").font(.subheadline)
                Button("다시 시도") { Task { await want(history?.page ?? 0) } }.font(.subheadline.bold())
            }
        }
    }
}

struct GroupGoalPicker: View {
    let books: [BookPublic]
    let setGoal: (Int, Int) -> Void
    @State private var bookId = 43 // 요한복음 기본
    @State private var chapter = "1"

    var body: some View {
        GroupCard("📖 이번 주 목표 장 정하기") {
            Text("조원들이 이 장의 구절로 퀴즈를 풀며 함께 숲을 채워요 (주마다 교체 가능)").foregroundStyle(Bq.muted)
            HStack(spacing: 8) {
                Picker("목표 책", selection: $bookId) {
                    if books.isEmpty { Text("요한복음").tag(43) }
                    ForEach(books) { Text($0.nameKr).tag($0.id) }
                }
                .pickerStyle(.menu)
                Spacer()
                TextField("장", text: $chapter).keyboardType(.numberPad).multilineTextAlignment(.center)
                    .textFieldStyle(.roundedBorder).frame(width: 70).accessibilityLabel("목표 장")
                    .onChange(of: chapter) { v in
                        let d = String(v.filter(\.isNumber).prefix(3))
                        if d != v { chapter = d }
                    }
                Button("정하기") { if let c = Int(chapter) { setGoal(bookId, c) } }
                    .font(.body.bold()).foregroundStyle(Bq.onAccent)
                    .padding(.horizontal, 16).frame(minHeight: 44)
                    .background(Bq.accent, in: RoundedRectangle(cornerRadius: 12))
            }
        }
    }
}

struct GroupCreateCard: View {
    let busy: Bool
    let error: String?
    let create: (String, Int) -> Void
    @State private var name = ""
    @State private var maxMembers = Double(GroupText.defaultMembers)

    var body: some View {
        let can = !busy && name.trimmingCharacters(in: .whitespaces).count >= 2
        VStack(alignment: .leading, spacing: 4) {
            Text("모임 만들기").font(Bq.display(17, relativeTo: .headline)).bold().foregroundStyle(Bq.accentStrong).accessibilityAddTraits(.isHeader)
            Text(bqCopy("교회 셀·구역·목장 이름을 그대로 쓰면 조원이 찾기 쉬워요. 만들면 카카오톡으로 보낼 초대 링크가 생겨요.")).foregroundStyle(Bq.muted)
            HStack {
                Text("몇 명까지 받을까요?").bold().foregroundStyle(Bq.accentStrong)
                Spacer()
                Text("\(Int(maxMembers))명").bold().foregroundStyle(Bq.accent)
            }
            .padding(.top, 12)
            Slider(value: $maxMembers, in: Double(GroupText.minMembers)...Double(GroupText.maxMembers), step: 1).tint(Bq.accent)
                .accessibilityLabel("조원 수").accessibilityValue("\(Int(maxMembers))명")
            Text("작은 조일수록 잘 굴러가요. 정원은 만든 뒤에도 바꿀 수 있어요.").foregroundStyle(Bq.muted)
            HStack(spacing: 8) {
                TextField("모임 이름 (예: 청년부 3조)", text: $name).textFieldStyle(.roundedBorder).groupLimit($name, 30).accessibilityLabel("모임 이름")
                Button("만들기") { create(name, Int(maxMembers)) }
                    .font(.body.bold()).foregroundStyle(Bq.onAccent)
                    .padding(.horizontal, 16).frame(minHeight: 44)
                    .background(Bq.accent.opacity(can ? 1 : 0.5), in: RoundedRectangle(cornerRadius: 12))
                    .disabled(!can)
            }
            .padding(.top, 12)
            if let error {
                Text(error).foregroundStyle(Bq.amberFg).padding(.horizontal, 12).padding(.vertical, 8).frame(maxWidth: .infinity, alignment: .leading)
                    .background(Bq.amberBg, in: RoundedRectangle(cornerRadius: 12)).padding(.top, 8)
            }
            // 모임 만들기는 무료다. 앱은 판매하지 않는다 — 웹 groupCreateHint(true)
            Text(bqCopy("모임 만들기·들어주기·답하기는 무료예요. 나눔 글쓰기·암송 부탁·절 맡기는 이용권이 있는 계정에서 열려요.")).foregroundStyle(Bq.muted).padding(.top, 12)
        }
        .bqCard()
    }
}

/// 리더의 정원 바꾸기(2026-12-11 사용자: 상한 20 으로 늘리며 이미 만든 모임도 늘릴 수 있게) — 웹 components/group/GroupCapacity.tsx
/// PATCH /api/group {maxMembers} — 지금 조원 수보다 작게는 서버가 막는다(409 BELOW_CURRENT). 슬라이더도 그 아래로는 내려가지 않는다.
struct GroupCapacityEditor: View {
    let current: Int
    let maxMembers: Int
    let saved: () async -> Void
    @State private var open = false
    @State private var value: Double = 0
    @State private var busy = false
    @State private var note: String?

    private var floor: Int { max(GroupText.minMembers, current) }
    private func clamp(_ n: Int) -> Int { min(GroupText.maxMembers, max(floor, n)) }

    var body: some View {
        if !open {
            GroupLink("정원 바꾸기") { value = Double(clamp(maxMembers)); note = nil; open = true }
        } else {
            GroupPanel {
                HStack {
                    Text("몇 명까지 받을까요?").bold().foregroundStyle(Bq.accentStrong)
                    Spacer()
                    Text("\(Int(value))명").bold().foregroundStyle(Bq.accent)
                }
                if floor < GroupText.maxMembers {
                    Slider(value: $value, in: Double(floor)...Double(GroupText.maxMembers), step: 1).tint(Bq.accent)
                        .accessibilityLabel("조원 정원").accessibilityValue("\(Int(value))명")
                }
                Text("\(GroupText.maxMembers)명까지 늘릴 수 있어요. 지금 조원(\(current)명)보다 적게는 줄일 수 없어요.").font(.subheadline).foregroundStyle(Bq.muted)
                if let note { GroupNote(text: note) }
                HStack(spacing: 8) {
                    Button(busy ? "바꾸는 중…" : "저장") { Task { await save() } }
                        .buttonStyle(.borderedProminent).tint(Bq.accent)
                        .disabled(busy || Int(value) == maxMembers)
                    Button("닫기") { open = false }.buttonStyle(.bordered).disabled(busy)
                }
            }
        }
    }

    private func save() async {
        guard !busy else { return }
        busy = true
        note = nil
        let r = await GroupApi.patch("/api/group", ["maxMembers": Int(value)])
        switch r {
        case .ok:
            open = false
            await saved()
        case .http: note = GroupApi.message(r, "정원을 바꾸지 못했어요")
        case .network: note = "연결이 끊겨 정원을 바꾸지 못했어요."
        }
        busy = false
    }
}
