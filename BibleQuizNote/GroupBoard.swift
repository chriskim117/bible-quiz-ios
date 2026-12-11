import SwiftUI

// 나눔 게시판 — 안드로이드 GroupBoard.kt(웹 components/GroupBoard.tsx·GroupComposer.tsx). 응답: /api/group/comments·/api/recitation·/api/relay.
// 앱은 판매하지 않으므로 구독 단추는 없고 한도 문장(SubscriptionLimitNotice 본문)만 둔다.

struct GroupBoardCounts: Decodable, Equatable { var notes: Int?; var answered: Int?; var heard: Int? }

struct GroupBoardPage: Decodable, Equatable {
    var comments: [GroupComment]?
    var counts: GroupBoardCounts?
    var page: Int?
    var pageCount: Int?
    var total: Int?
}

struct GroupAnswersPage: Decodable, Equatable {
    var answers: [GroupBoardAnswer]?
    var page: Int?
    var pageCount: Int?
    var total: Int?
}

struct GroupDiffToken: Decodable, Equatable {
    let text: String
    var said: String?
    var same: Bool?
}

struct GroupPendingRecitation: Decodable, Equatable, Identifiable {
    let id: String
    let who: String
    var score: Int?
    var reference: String?
    var diff: [GroupDiffToken]?
    var hintCount: Int?
}

struct GroupMyRecitation: Decodable, Equatable, Identifiable {
    let id: String
    var score: Int?
    var reference: String?
    var verdict: String?
    var note: String?
    var reviewer: String?
}

struct GroupPageMeta: Decodable, Equatable {
    var page: Int?
    var pageCount: Int?
    var total: Int?
}

struct GroupRecitationBoard: Decodable, Equatable {
    var pending: [GroupPendingRecitation]?
    var mine: [GroupMyRecitation]?
    var pendingMeta: GroupPageMeta?
    var mineMeta: GroupPageMeta?
}

struct GroupRelaySlot: Decodable, Equatable, Identifiable {
    let id: String
    var verseId: Int?
    var verseNo: Int?
    var who: String?
    var mine: Bool?
    var done: Bool?
    var stalled: Bool?
}

struct GroupRelay: Decodable, Equatable {
    let id: String
    var title: String?
    var slots: [GroupRelaySlot]?
    var total: Int?
    var done: Int?
    var open: Int?
    var iHaveSlot: Bool?
    var stalled: Int?
    var staleDays: Int?
    var canReclaim: Bool?
}

struct GroupRelayReply: Decodable, Equatable { var premium: Bool?; var relay: GroupRelay? }
struct GroupReportReply: Decodable { var hidden: Bool? }

/// GET /api/mylist?kind=planted — 나눔에 붙일 심은 말씀
struct GroupGardenRef: Decodable, Equatable { let verseId: Int; var stage: Int?; var nextReviewAt: String? }
struct GroupMyListItem: Decodable, Equatable, Identifiable {
    let id: String
    let reference: String
    var text: String?
    var garden: GroupGardenRef?
}
struct GroupMyListPage: Decodable, Equatable {
    var items: [GroupMyListItem]?
    var total: Int?
    var page: Int?
    var pageSize: Int?
}

enum GroupBoardText {
    /// 한 번에 보이는 글 — 서버 한 쪽(20)을 5개씩 나눠 본다(12-10 사용자: 모임 게시판은 모두 5개씩)
    static let view = 5
    /// lib/pagination COMMENTS_PER_PAGE
    static let serverPage = 20
    static let feedbackNoteMax = 60
    static let relayMin = 3
    static let relayMax = 15
    static let kindBadge = ["question": "❓", "qt": "📖 큐티 응답", "discussion": "💬 구절 토론", "prayer": "🙏 기도 제목"]
    static let reactions: [(String, String, String)] = [("amen", "🙏", "아멘"), ("grace", "🌿", "은혜예요"), ("pray", "💧", "기도할게요")]
    static let answerable: Set<String> = ["question", "qt", "discussion"]
    static let verdicts: [(String, String)] = [("good", "잘 외웠어요"), ("almost", "거의 다 왔어요"), ("again", "한 번 더 해볼까요")]
    static let reportReasons: [(String, String)] = [("abuse", "욕설·비방"), ("sexual", "성적인 내용"), ("spam", "광고·스팸"), ("cult", "이단·포교 의심"), ("etc", "그 밖에")]
    // components/SubscriptionLimitNotice TEXT — 앱은 판매하지 않아 문장만 쓴다
    static let limitGroupPost = "나눔·질문 글쓰기는 구독에 포함돼요. 들어주기와 답하기는 지금도 무료예요."
    static let limitRelay = "함께 외우기에서 절 맡기는 구독에 포함돼요. 들어주기는 무료로 참여할 수 있어요."
    static let networkRetry = "연결이 끊겼어요. 새 소식 확인하기로 접수 상태를 확인한 뒤 다시 시도해주세요."
    /// 나눔 글쓰기 실패 — 연결 끊김일 때만 접수 확인 안내(입력 보존). 서버가 거절했으면 nil(위 notice 에 서버 문장이 뜬다, R2 P2-2)
    static let postUnknown = "저장을 확인하지 못했어요. 입력은 보존했으니 새 소식 확인하기로 접수 여부를 확인해 주세요."
    static func postFailureLine(network: Bool) -> String? { network ? postUnknown : nil }

    static func millis(_ iso: String?) -> Double? {
        guard let iso, let d = GroupDate.instant(iso) else { return nil }
        return d.timeIntervalSince1970 * 1000
    }

    /// 새 소식 수(lib/group-unread countNew) — 내 글은 세지 않고, 본 적이 없으면 0
    static func countNew(_ comments: [GroupComment], readAt: Double?) -> Int {
        guard let readAt else { return 0 }
        var n = 0
        for c in comments {
            if c.mine != true && (millis(c.createdAt) ?? 0) > readAt { n += 1 }
            for a in c.answers ?? [] where (millis(a.createdAt) ?? 0) > readAt { n += 1 }
        }
        return n
    }

    static func newest(_ comments: [GroupComment]) -> Double {
        comments.flatMap { c in [c.createdAt] + (c.answers ?? []).map(\.createdAt) }.compactMap(millis).max() ?? 0
    }

    static func monthTabLabel(newCount: Int, onMonth: Bool) -> String {
        "이번 달 나눔" + (newCount > 0 && !onMonth ? " · 새 소식 \(newCount > 99 ? "99+" : "\(newCount)")" : "")
    }
}

/// 이 기기에만 두는 게시판 기록 — 웹 lib/group-unread·lib/hidden-authors 와 같은 규칙(읽은 때·가린 작성자)
struct GroupBoardPrefs {
    var defaults: UserDefaults = .standard
    private static let readKey = "group.readAt"
    private static let hiddenKey = "group.hiddenAuthors"

    static func validCode(_ c: String) -> Bool {
        (1...64).contains(c.count) && c.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_" || $0 == "-") }
    }

    func readAt(now: Double = Date().timeIntervalSince1970 * 1000) -> Double? {
        let v = defaults.double(forKey: Self.readKey)
        return v > 0 && v <= now + 5 * 60_000 ? v : nil
    }
    func markRead(_ at: Double) { defaults.set(at, forKey: Self.readKey) }

    func hidden() -> [String] {
        Array((defaults.stringArray(forKey: Self.hiddenKey) ?? []).filter(Self.validCode).prefix(100))
    }
    @discardableResult func hide(_ c: String) -> Bool {
        guard Self.validCode(c) else { return false }
        save([c] + hidden().filter { $0 != c })
        return true
    }
    func show(_ c: String) { save(hidden().filter { $0 != c }) }
    func showAll() { save([]) }
    private func save(_ list: [String]) { defaults.set(Array(list.prefix(100)), forKey: Self.hiddenKey) }
}

@MainActor
final class GroupBoardModel: ObservableObject {
    @Published var comments: [GroupComment]?
    @Published var counts: GroupBoardCounts?
    @Published var scope = "month"
    @Published var page = GroupPageMeta(page: 0, pageCount: 1, total: 0)
    @Published var sub = 0
    @Published var recitation: GroupRecitationBoard?
    @Published var relay: GroupRelay?
    @Published var relayReady = false
    @Published var premium = false
    @Published var loadError = false
    @Published var busy = false
    @Published var notice: String?
    @Published var limitHit = false
    @Published var newCount = 0
    @Published var tab = "month"
    @Published var hidden: [String] = []
    @Published var answerPages: [String: GroupAnswersPage] = [:]

    private let prefs = GroupBoardPrefs()
    private var seq = 0
    private var readAt: Double?
    var onCount: (Int) -> Void = { _ in }

    init() {
        hidden = prefs.hidden()
        readAt = prefs.readAt()
    }

    private var pendingPage: Int { recitation?.pendingMeta?.page ?? 0 }
    private var minePage: Int { recitation?.mineMeta?.page ?? 0 }

    func load(comments cpage: Int = 0, pending: Int = 0, mine: Int = 0, scope scopeName: String? = nil) async {
        seq += 1
        let my = seq
        let sc = scopeName ?? scope
        async let c = GroupApi.get("/api/group/comments?board=board&scope=\(sc)&page=\(cpage)")
        async let r = GroupApi.get("/api/recitation?pendingPage=\(pending)&minePage=\(mine)")
        async let rl = GroupApi.get("/api/relay")
        let cp = GroupApi.decode(GroupBoardPage.self, await c)
        let rp = GroupApi.decode(GroupRecitationBoard.self, await r)
        let rr = GroupApi.decode(GroupRelayReply.self, await rl)
        guard my == seq else { return } // 낡은 응답은 최신 화면을 덮지 않는다
        loadError = cp == nil || rp == nil || rr == nil
        scope = sc
        if let cp {
            let list = cp.comments ?? []
            newCount = GroupBoardText.countNew(list, readAt: readAt)
            if tab == "month" {
                let n = GroupBoardText.newest(list)
                if n > 0 { readAt = n; prefs.markRead(n) }
            }
            onCount(cp.total ?? 0)
            comments = list
            counts = cp.counts
            page = GroupPageMeta(page: cp.page ?? 0, pageCount: cp.pageCount ?? 1, total: cp.total ?? 0)
            answerPages = [:]
        }
        if let rp { recitation = rp }
        if let rr { relay = rr.relay; premium = rr.premium == true; relayReady = true }
    }

    func reload() async { await load(comments: page.page ?? 0, pending: pendingPage, mine: minePage) }

    /// 전체 쪽 번호(4개씩) → 서버 쪽(20개씩)과 그 안의 조각
    func goBoard(_ g: Int) async {
        let subs = (GroupBoardText.serverPage + GroupBoardText.view - 1) / GroupBoardText.view
        let sp = g / subs
        sub = g % subs
        if sp != (page.page ?? 0) { await load(comments: sp, pending: pendingPage, mine: minePage) }
    }

    func changeScope(_ next: String) async { sub = 0; await load(comments: 0, pending: pendingPage, mine: minePage, scope: next) }
    func goPending(_ p: Int) async { await load(comments: page.page ?? 0, pending: p, mine: minePage) }
    func goMine(_ p: Int) async { await load(comments: page.page ?? 0, pending: pendingPage, mine: p) }

    func loadAnswers(_ commentId: String, page p: Int) async {
        let gen = seq
        let d = GroupApi.decode(GroupAnswersPage.self, await GroupApi.get("/api/group/comments/answers?commentId=\(GroupApi.enc(commentId))&page=\(p)"))
        guard gen == seq else { return }
        if let d { answerPages[commentId] = d } else { notice = "답을 더 불러오지 못했어요. 잠시 후 다시 시도해 주세요." }
    }

    @Published var hideFailed = false
    func hide(_ code: String) { hideFailed = !prefs.hide(code); hidden = prefs.hidden() }
    func unhide(_ code: String) { prefs.show(code); hidden = prefs.hidden() }
    func unhideAll() { prefs.showAll(); hidden = prefs.hidden() }

    /// 마지막 글쓰기 실패가 연결 끊김이었는가 — 그때만 「접수 여부를 확인해 주세요」를 보인다(R2 P2-2). 서버 거절은 notice(서버 문장)만
    @Published private(set) var lastPostNetworkFailure = false

    func post(_ body: [String: Any], firstPage: Bool = false) async -> Bool {
        busy = true
        notice = nil
        lastPostNetworkFailure = false
        // 409 NICKNAME_REQUIRED → 닉네임 확정 창, 정하면 같은 글을 다시 보낸다(NicknamePrompt.swift)
        let r = await NicknameGate.send({ await GroupApi.post("/api/group/comments", body) })
        switch r {
        case .ok:
            limitHit = false
            if firstPage { await load(comments: 0, pending: pendingPage, mine: minePage) } else { await reload() }
        case .http(let status, _):
            notice = GroupApi.message(r, "남기지 못했어요")
            if status == 403 && GroupApi.code(r) == "PREMIUM_REQUIRED" { limitHit = true }
        case .network:
            notice = GroupBoardText.networkRetry
            lastPostNetworkFailure = true
        }
        busy = false
        return GroupApi.isOk(r)
    }

    func react(_ commentId: String, kind: String) async {
        if GroupApi.isOk(await GroupApi.post("/api/group/comments/react", ["commentId": commentId, "kind": kind])) { await reload() }
        else { notice = "반응을 확인하지 못했어요. 새 소식을 확인해주세요." }
    }

    /// 사용자 차단(App Store 1.2) — 계정 전체에 적용, 서버가 그 사람의 글·답을 내 목록에서 뺀다.
    /// 실패(손님·연결 끊김)하면 웹처럼 이 기기에서만 가린다 — 누른 사람의 기대(눈앞에서 치우기)는 지킨다
    func block(_ commentId: String, authorCode: String?, client: UserBlockClient = .live) async {
        let out = UserBlockRules.groupOutcome(await client.block(.comment(commentId)))
        notice = out.notice
        if out.hideLocally, let code = authorCode { hide(code) }
        if out.reload { await reload() }
    }

    /// 사용자 글 신고 — 신고되면 서버가 바로 가린다(hidden)
    func report(_ commentId: String, reason: String) async {
        let r = await GroupApi.post("/api/group/comments/report", ["commentId": commentId, "reason": reason])
        switch r {
        case .ok: notice = GroupApi.decode(GroupReportReply.self, r)?.hidden == true ? "신고했어요. 바로 가려집니다." : "신고했어요."
        case .http: notice = GroupApi.message(r, "신고하지 못했어요")
        case .network:
            notice = "신고 접수를 확인하지 못했어요. 다시 시도해주세요."
            return
        }
        await reload()
    }

    func review(_ id: String, verdict: String, note: String) async {
        busy = true
        var body: [String: Any] = ["id": id, "verdict": verdict]
        if !note.isEmpty { body["note"] = note }
        let r = await GroupApi.patch("/api/recitation", body)
        switch r {
        case .ok: notice = "들어주셨어요. 고마워요 🌿"
        case .http: notice = GroupApi.message(r, "저장하지 못했어요")
        case .network: notice = GroupBoardText.networkRetry
        }
        await reload()
        busy = false
    }

    func relayStart(bookId: Int, chapter: Int) async {
        busy = true
        notice = nil
        let r = await GroupApi.post("/api/relay", ["bookId": bookId, "chapter": chapter])
        switch r {
        case .ok: await reload()
        case .http: notice = GroupApi.message(r, "시작하지 못했어요")
        case .network: notice = GroupBoardText.networkRetry
        }
        busy = false
    }

    func slot(_ slotId: String, action: String) async {
        busy = true
        notice = nil
        let r = await GroupApi.patch("/api/relay", ["slotId": slotId, "action": action])
        if GroupApi.isNetwork(r) { notice = GroupBoardText.networkRetry } else {
            if case .http = r { notice = GroupApi.message(r, "바꾸지 못했어요") }
            await reload()
        }
        busy = false
    }

    /// 멈춘 자리 비우기(리더) — 서버 code 를 사람 말로
    func reclaim(_ s: GroupRelaySlot, staleDays: Int?) async {
        busy = true
        notice = nil
        let r = await GroupApi.patch("/api/relay", ["slotId": s.id, "action": "reclaim"])
        switch r {
        case .ok:
            notice = "\(s.verseNo ?? 0)절을 비웠어요. 이제 누구나 맡을 수 있어요."
            await reload()
        case .http:
            switch GroupApi.code(r) {
            case "OWN_SLOT": notice = "내가 맡은 자리예요. 아래 '내려놓기' 로 비울 수 있어요."
            case "LEADER_ONLY": notice = "멈춘 자리는 조 리더가 비울 수 있어요. 리더에게 알려주세요."
            case "GONE":
                notice = "이미 비었거나 통과한 자리예요. 현황을 다시 읽었어요."
                await reload()
            case "NOT_STALE": notice = staleDays.map { "맡은 지 \($0)일이 지난 자리만 비울 수 있어요. 조금 더 기다려 주세요." } ?? "아직 비울 수 있는 때가 아니에요. 조금 더 기다려 주세요."
            default: notice = GroupApi.message(r, "비우지 못했어요. 잠시 후 다시 시도해 주세요.")
            }
        case .network: notice = "연결이 끊겨 결과를 확인하지 못했어요. 새 소식 확인하기로 현황을 확인해 주세요."
        }
        busy = false
    }

    func planted(_ p: Int) async -> GroupMyListPage? {
        GroupApi.decode(GroupMyListPage.self, await GroupApi.get("/api/mylist?kind=planted&page=\(p)"))
    }
}

// MARK: 화면

struct GroupBoardView: View {
    let role: String
    let memberCount: Int
    let inviteUrl: String?
    let goal: GroupGoalProgress?
    let onCount: (Int) -> Void
    @StateObject private var b = GroupBoardModel()

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let comments = b.comments {
                loaded(comments)
            } else if b.loadError {
                Text("모임 소식을 불러오지 못했어요.")
                Button("새 소식 확인하기") { Task { await b.load() } }.buttonStyle(SecondaryButtonStyle())
            } else {
                Text("모임 소식을 불러오는 중…").foregroundStyle(Bq.muted)
            }
        }
        .task {
            b.onCount = onCount
            await b.load()
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willEnterForegroundNotification)) { _ in Task { await b.reload() } }
    }

    @ViewBuilder
    private func loaded(_ comments: [GroupComment]) -> some View {
        GroupLink("새 소식 확인하기") { Task { await b.reload() } }
        if b.loadError { GroupNote(text: "모임 소식을 불러오지 못했어요. 마지막으로 확인한 내용은 유지됩니다.") }
        FlowLayout(spacing: 6) {
            ForEach(["month", "listen", "relay"], id: \.self) { t in
                GroupPill(label: tabLabel(t), on: b.tab == t) { b.tab = t }
                    .accessibilityAddTraits(.isButton)
            }
        }
        if let n = b.notice { GroupNote(text: n) }
        if b.limitHit { GroupNote(text: GroupBoardText.limitGroupPost); SubscribeCta(from: "group_post") }
        if !b.hidden.isEmpty {
            GroupPanel {
                Text("이 기기에서 \(b.hidden.count)명의 글을 가리고 있어요. 글이 지워진 것은 아니고, 다른 사람에게는 그대로 보여요.").font(.subheadline)
                FlowLayout(spacing: 8) {
                    Button("모두 다시 보기") { b.unhideAll() }.font(.subheadline.bold())
                    ForEach(Array(b.hidden.enumerated()), id: \.element) { i, code in
                        Button("\(i + 1)번째만 다시 보기") { b.unhide(code) }.font(.subheadline)
                    }
                }
            }
        }
        if b.hideFailed { GroupNote(text: "가리기를 이 기기에 저장하지 못했어요. 지금 화면에서는 가려지지만 다음에 열면 다시 보일 수 있어요.") }
        // 구독 여부는 /api/relay 답이 온 뒤에만 안다 — 답 전·실패 때는 구독 회원에게 잠금을 보이지 않는다(2026-12-06)
        if b.relayReady && !b.premium {
            GroupPanel {
                Text("무료 회원도 지금 바로 할 수 있어요").bold()
                ForEach(["조원의 암송을 들어주고 한 줄 남기기", "올라온 질문에 답하기", "오늘의 큐티 응답 · 구절 토론에 답하기 · 기도 제목 남기기 · 모임 참석", "모임 현황과 함께 외우기 보기"], id: \.self) {
                    Text("· \($0)").font(.subheadline)
                }
                Text("이용권이 있는 계정은 더 할 수 있어요").bold()
                ForEach(["나눔과 질문 새로 쓰기", "내 암송을 들어달라고 부탁하기", "함께 외우기에서 절 맡기"], id: \.self) { Text("· \($0)").font(.subheadline) }
                Text(GroupBoardText.limitGroupPost).font(.subheadline).foregroundStyle(Bq.muted)
                SubscribeCta(from: "group_post")
            }
        }
        if (b.tab == "listen" && b.recitation == nil) || (b.tab == "relay" && !b.relayReady) {
            Text(b.loadError ? "이 소식을 불러오지 못했어요. 새 소식 확인하기로 다시 시도해 주세요." : "소식을 불러오는 중…")
        } else if b.tab == "relay" {
            GroupRelayTab(b: b, goal: goal, role: role, inviteUrl: inviteUrl)
        } else if b.tab == "month" {
            monthTab(comments)
        } else {
            GroupListenTab(b: b)
        }
    }

    private func tabLabel(_ t: String) -> String {
        switch t {
        case "month": return GroupBoardText.monthTabLabel(newCount: b.newCount, onMonth: b.tab == "month")
        case "listen":
            let n = b.recitation?.pending?.count ?? 0
            return "들어주기" + (n > 0 ? " \(n)" : "")
        default: return "함께 외우기"
        }
    }

    @ViewBuilder
    private func monthTab(_ comments: [GroupComment]) -> some View {
        if let c = b.counts {
            GroupPanel {
                HStack {
                    ForEach([(c.notes ?? 0, "한 줄 나눔"), (c.heard ?? 0, "들어준 암송"), (c.answered ?? 0, "주고받은 답")], id: \.1) { n, l in
                        VStack(alignment: .leading) {
                            Text("\(n)").font(Bq.display(22, relativeTo: .title2)).bold()
                            Text(l).font(.subheadline).foregroundStyle(Bq.muted)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
        }
        if comments.isEmpty {
            GroupPanel {
                Text((b.scope == "all" ? "아직 남은 나눔이 없어요." : "이번 달 첫 나눔을 기다리고 있어요.") + "\n말씀을 풀고 나서 마음에 남은 한 줄을 남겨보세요.")
                    .multilineTextAlignment(.center).frame(maxWidth: .infinity)
            }
        }
        GroupComposer(b: b, memberCount: memberCount)
        HStack {
            Text("\(b.scope == "all" ? "전체 기록" : "이번 달") \(b.page.total ?? 0)개").font(.subheadline).foregroundStyle(Bq.muted)
            Spacer()
            GroupLink(b.scope == "all" ? "이번 달만 보기" : "지난 기록 보기") { Task { await b.changeScope(b.scope == "all" ? "month" : "all") } }
        }
        let subs = max(1, (comments.count + GroupBoardText.view - 1) / GroupBoardText.view)
        let sub = min(b.sub, subs - 1)
        let visible = comments.filter { c in c.authorCode == nil || !b.hidden.contains(c.authorCode!) }
        // 새로 읽은 목록이 글을 넣고 빼도 열린 답·고치기는 그 글에 붙어 있는다(위치가 아니라 id 로)
        ForEach(Array(visible.dropFirst(sub * GroupBoardText.view).prefix(GroupBoardText.view))) { c in
            GroupCommentCard(b: b, c: c).id(c.id)
        }
        let perServer = (GroupBoardText.serverPage + GroupBoardText.view - 1) / GroupBoardText.view
        GroupPager(page: (b.page.page ?? 0) * perServer + sub, pageCount: max(1, ((b.page.total ?? 0) + GroupBoardText.view - 1) / GroupBoardText.view),
                   label: "나눔", total: b.page.total) { g in Task { await b.goBoard(g) } }
    }
}

struct GroupCommentCard: View {
    @ObservedObject var b: GroupBoardModel
    let c: GroupComment
    @State private var answering = false
    @State private var answerText = ""
    @State private var reporting = false
    @State private var confirmBlock: BlockAsk?

    struct BlockAsk: Equatable { let commentId: String; let authorCode: String? }

    var body: some View {
        card
            .confirmationDialog(UserBlockText.confirmGroup, isPresented: Binding(get: { confirmBlock != nil }, set: { if !$0 { confirmBlock = nil } }),
                                titleVisibility: .visible, presenting: confirmBlock) { ask in
                Button(UserBlockText.confirmLabel, role: .destructive) { Task { await b.block(ask.commentId, authorCode: ask.authorCode) } }
                Button("취소", role: .cancel) {}
            }
    }

    private var card: some View {
        GroupPanel {
            HStack {
                Text((GroupBoardText.kindBadge[c.kind].map { "\($0) " } ?? "") + (c.author ?? "")).font(.subheadline).foregroundStyle(Bq.muted)
                Spacer()
                if c.kind != "prayer" { Text(c.reference ?? "").font(.subheadline).foregroundStyle(Bq.muted) }
            }
            GroupPostTime(iso: c.createdAt)
            Text(c.content + (c.editedAt != nil ? " (수정함)" : "")).foregroundStyle(Bq.body)
            answers
            FlowLayout(spacing: 4) {
                ForEach(GroupBoardText.reactions, id: \.0) { r in
                    let count = c.reactions?[r.0] ?? 0
                    let mine = c.myReaction == r.0
                    Button { Task { await b.react(c.id, kind: r.0) } } label: {
                        Text("\(r.1) \(count)").fontWeight(mine ? .bold : .regular).frame(minWidth: 44, minHeight: 44)
                    }
                    .accessibilityLabel("\(r.2) \(count)명" + (mine ? ", 내가 누름" : ""))
                    .accessibilityValue(mine ? "눌림" : "안 눌림")
                }
                if GroupBoardText.answerable.contains(c.kind) {
                    Button("답하기") { answering.toggle(); answerText = "" }.font(.body.bold()).frame(minHeight: 44)
                }
                // 차단 — 서버 차단(계정 전체). 실패할 때만 이 기기에서 가린다(GroupBoardModel.block)
                if UserBlockRules.canBlock(comment: c) {
                    Button(UserBlockText.button) { confirmBlock = BlockAsk(commentId: c.id, authorCode: c.authorCode) }
                        .font(.subheadline).frame(minHeight: 44)
                        .accessibilityLabel("\(c.author ?? "이 사람") 차단")
                        .accessibilityIdentifier("group.block")
                }
                if c.mine != true {
                    Button("신고") { reporting.toggle() }.font(.subheadline).frame(minHeight: 44)
                }
            }
            .foregroundStyle(Bq.accentStrong)
            if c.mine == true { GroupMineActions(id: c.id, content: c.content) { Task { await b.reload() } } }
            if reporting {
                VStack(alignment: .leading, spacing: 6) {
                    Text("어떤 점이 문제인가요?").font(.subheadline)
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 6) {
                        ForEach(GroupBoardText.reportReasons, id: \.0) { r in
                            Button(r.1) { reporting = false; Task { await b.report(c.id, reason: r.0) } }
                                .font(.subheadline).buttonStyle(.bordered).frame(maxWidth: .infinity)
                        }
                    }
                    Text("신고하면 바로 가려지고 운영자가 확인해요. 누가 신고했는지는 아무에게도 보이지 않아요.").font(.subheadline).foregroundStyle(Bq.muted)
                }
                .padding(10)
                .background(Bq.card, in: RoundedRectangle(cornerRadius: 16))
            }
            if answering {
                HStack(spacing: 8) {
                    TextField("한 줄로 답해주세요", text: $answerText).textFieldStyle(.roundedBorder).groupLimit($answerText, 120)
                        .accessibilityLabel("이 질문에 답하기")
                    Button("남기기") {
                        Task {
                            if await b.post(["kind": "answer", "verseId": c.verseId ?? 0, "parentId": c.id, "content": answerText]) {
                                answering = false
                                answerText = ""
                            }
                        }
                    }
                    .disabled(b.busy || answerText.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }

    @ViewBuilder private var answers: some View {
        let shown = b.answerPages[c.id] ?? GroupAnswersPage(answers: c.answers, page: c.answersMeta?.page, pageCount: c.answersMeta?.pageCount, total: c.answersMeta?.total)
        if (shown.total ?? 0) > 0 {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(shown.answers ?? []) { a in
                    HStack {
                        Text(a.author).font(.subheadline).foregroundStyle(Bq.muted)
                        GroupPostTime(iso: a.createdAt)
                        Spacer()
                        // 답에는 mine 이 없다 — 작성자 코드가 내 회원 코드와 다를 때만(서버 계약: 답도 commentId 로 차단)
                        if UserBlockRules.canBlock(answerAuthor: a.authorCode, myCode: AuthModel.shared.user?.userCode) {
                            Button(UserBlockText.button) { confirmBlock = BlockAsk(commentId: a.id, authorCode: a.authorCode) }
                                .font(.subheadline).foregroundStyle(Bq.accentStrong).frame(minHeight: 44)
                                .accessibilityLabel("\(a.author) 차단")
                        }
                    }
                    Text(a.content)
                }
                if (shown.pageCount ?? 1) > 1 {
                    if b.answerPages[c.id] != nil {
                        GroupPager(page: shown.page ?? 0, pageCount: shown.pageCount ?? 1, label: "답") { p in Task { await b.loadAnswers(c.id, page: p) } }
                    } else {
                        GroupLink("답 \(shown.total ?? 0)개 중 나머지 보기") { Task { await b.loadAnswers(c.id, page: 1) } }
                    }
                }
            }
            .padding(.leading, 10)
        }
    }
}

struct GroupComposer: View {
    @ObservedObject var b: GroupBoardModel
    let memberCount: Int
    @State private var open = false
    @State private var kind = "note"
    @State private var content = ""
    @State private var picked: GroupMyListItem?
    @State private var verses: [GroupMyListItem]?
    @State private var page = GroupPageMeta(page: 0, pageCount: 1, total: 0)
    @State private var loading = false
    @State private var saving = false
    @State private var error: String?
    @Environment(\.groupGo) private var go

    private func loadVerses(_ p: Int) async {
        loading = true
        error = nil
        if let d = await b.planted(p) {
            verses = (d.items ?? []).filter { $0.garden != nil }
            let size = max(1, d.pageSize ?? 10)
            page = GroupPageMeta(page: d.page ?? 0, pageCount: max(1, ((d.total ?? 0) + size - 1) / size), total: d.total)
        } else {
            error = "심은 말씀을 불러오지 못했어요. 잠시 후 다시 시도해 주세요."
            verses = nil
        }
        loading = false
    }

    var body: some View {
        if !open {
            Button("✍️ 나눔·질문 남기기") {
                open = true
                if (b.premium || !b.relayReady) && verses == nil { Task { await loadVerses(0) } }
            }
            .buttonStyle(SecondaryButtonStyle())
        } else if b.relayReady && !b.premium {
            // 구독 여부를 모르면(답 전·실패) 쓰기 칸을 연다 — 무료면 서버가 PREMIUM_REQUIRED 로 막고 그 문장을 보인다
            GroupCard {
                Text("나눔·질문 남기기").bold()
                GroupNote(text: GroupBoardText.limitGroupPost)
                SubscribeCta(from: "group_post")
                GroupLink("닫기") { open = false }
            }
        } else {
            GroupCard { form }
        }
    }

    @ViewBuilder private var form: some View {
        HStack(spacing: 6) {
            ForEach([("note", "나눔"), ("question", "질문")], id: \.0) { k, l in GroupPill(label: l, on: kind == k) { kind = k }.disabled(saving) }
            Spacer()
            Button("닫기") { open = false }.disabled(saving)
        }
        Text(kind == "note" ? "말씀을 풀고 나서 마음에 남은 한 줄을 남겨요." : "조원들에게 묻고 싶은 것을 남겨요. 답은 누구나 달 수 있어요.").font(.subheadline).foregroundStyle(Bq.muted)
        Text("어떤 말씀인가요").bold()
        if loading { Text("심은 말씀을 불러오고 있어요…").font(.subheadline) }
        if let vs = verses, vs.isEmpty, !loading {
            Text("아직 심은 말씀이 없어요.").font(.subheadline)
            if let go { GroupLink("퀴즈에서 한 구절 심고 와서 남겨보세요") { go("/") } }
        }
        if let vs = verses, !vs.isEmpty {
            ForEach(vs) { v in
                let on = picked?.garden?.verseId == v.garden?.verseId
                Button { picked = v } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(v.reference).font(.subheadline.bold())
                        Text(v.text ?? "").font(Bq.display(15, relativeTo: .subheadline)).lineLimit(2)
                    }
                    .foregroundStyle(Bq.body)
                    .padding(10).frame(maxWidth: .infinity, alignment: .leading)
                    .background(on ? Bq.line : Bq.softPanel, in: RoundedRectangle(cornerRadius: 16))
                }
                .buttonStyle(.plain).disabled(saving || loading)
                .accessibilityAddTraits(on ? [.isSelected] : [])
            }
            GroupPager(page: page.page ?? 0, pageCount: page.pageCount ?? 1, label: "심은 말씀") { p in Task { await loadVerses(p) } }
        }
        GroupPanel {
            Text("🔒 \(memberCount > 0 ? "우리 조 \(memberCount)명만 봐요" : "우리 조 사람만 봐요") · 밖에서는 보이지 않아요. 남긴 뒤에도 내리기로 언제든 가릴 수 있어요.").font(.subheadline)
        }
        TextField(kind == "note" ? "마음에 남은 한 줄" : "묻고 싶은 것", text: $content, axis: .vertical)
            .lineLimit(3...6).textFieldStyle(.roundedBorder).disabled(saving).groupLimit($content, 120)
        HStack {
            Text("\(content.count)/120").font(.subheadline).foregroundStyle(Bq.muted)
            Spacer()
            Button(saving ? "남기는 중…" : "남기기") {
                guard let v = picked?.garden?.verseId else { return }
                saving = true
                error = nil
                Task {
                    let ok = await b.post(["kind": kind, "verseId": v, "content": content.trimmingCharacters(in: .whitespacesAndNewlines)], firstPage: true)
                    saving = false
                    if ok { content = ""; picked = nil; open = false }
                    else { error = GroupBoardText.postFailureLine(network: b.lastPostNetworkFailure) }
                }
            }
            .buttonStyle(.borderedProminent).tint(Bq.accent)
            .disabled(saving || picked == nil || content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        if picked == nil, let vs = verses, !vs.isEmpty { Text("말씀을 하나 골라주세요.").font(.subheadline) }
        if error != nil && verses == nil && !loading { Button("말씀 다시 불러오기") { Task { await loadVerses(page.page ?? 0) } }.disabled(saving) }
        if let error { Text(error).foregroundStyle(Bq.bad) }
    }
}

struct GroupListenTab: View {
    @ObservedObject var b: GroupBoardModel

    var body: some View {
        if let r = b.recitation {
            let pending = r.pending ?? []
            if pending.isEmpty {
                GroupPanel {
                    Text("지금은 들어줄 암송이 없어요.\n조원이 부탁하면 여기에 뜨고 알려드릴게요.").multilineTextAlignment(.center).frame(maxWidth: .infinity)
                }
            }
            // 다른 들어주기가 카드를 빼도 적던 한 줄은 그 부탁에 붙어 있는다
            ForEach(pending) { p in
                GroupListenCard(item: p, busy: b.busy) { v, note in Task { await b.review(p.id, verdict: v, note: note) } }.id(p.id)
            }
            GroupPager(page: r.pendingMeta?.page ?? 0, pageCount: r.pendingMeta?.pageCount ?? 1, label: "들어줄 암송") { p in Task { await b.goPending(p) } }
            let mine = r.mine ?? []
            if !mine.isEmpty {
                GroupCard {
                    Text("내가 부탁한 암송 · \(r.mineMeta?.total ?? mine.count)개").bold()
                    ForEach(mine) { m in
                        HStack {
                            Text(m.reference ?? "").font(.subheadline)
                            Spacer()
                            Text("\(m.score ?? 0)점").font(.subheadline)
                        }
                        let verdict = GroupBoardText.verdicts.first { $0.0 == m.verdict }?.1
                        Text(verdict.map { "\(m.reviewer ?? "")님: \($0)" + (m.note.map { " — \($0)" } ?? "") } ?? "아직 아무도 듣지 않았어요")
                            .fontWeight(verdict != nil ? .medium : .regular)
                    }
                    GroupPager(page: r.mineMeta?.page ?? 0, pageCount: r.mineMeta?.pageCount ?? 1, label: "내가 부탁한 암송") { p in Task { await b.goMine(p) } }
                }
            }
        }
    }
}

struct GroupListenCard: View {
    let item: GroupPendingRecitation
    let busy: Bool
    let onReview: (String, String) -> Void
    @State private var note = ""

    static func diffText(_ diff: [GroupDiffToken]) -> AttributedString {
        var out = AttributedString()
        for t in diff {
            var piece = AttributedString(t.text)
            if t.same == false {
                piece.backgroundColor = Bq.rgb(0xFDE68A)
                piece.foregroundColor = Bq.rgb(0x78350F)
            }
            out += piece
            out += AttributedString(" ")
        }
        return out
    }

    var body: some View {
        GroupPanel {
            HStack {
                Text("\(item.who)님의 암송").bold()
                Spacer()
                Text(item.reference ?? "").font(.subheadline).foregroundStyle(Bq.muted)
            }
            Text(Self.diffText(item.diff ?? [])).font(Bq.display(17, relativeTo: .body)).lineSpacing(6)
            Text("원문과 다른 곳을 표시해 뒀어요. 읽어보고 골라주세요. (유사도 \(item.score ?? 0)점)" + ((item.hintCount ?? 0) > 0 ? " · 힌트 \(item.hintCount!)회" : ""))
                .font(.subheadline).foregroundStyle(Bq.muted)
            TextField("한 줄 남기기 (선택)", text: $note).textFieldStyle(.roundedBorder).groupLimit($note, GroupBoardText.feedbackNoteMax)
                .accessibilityLabel("들어주고 한 줄 남기기 (선택)")
            FlowLayout(spacing: 6) {
                ForEach(GroupBoardText.verdicts, id: \.0) { v in
                    if v.0 == "good" {
                        Button(v.1) { onReview(v.0, note) }.buttonStyle(.borderedProminent).tint(Bq.accent).disabled(busy)
                    } else {
                        Button(v.1) { onReview(v.0, note) }.buttonStyle(.bordered).tint(Bq.accent).disabled(busy)
                    }
                }
            }
            Text("들어주면 내 초장에 기록이 남아요. 남의 암송을 원문과 맞춰 읽는 것도 내 암송 연습이니까요.").font(.subheadline).foregroundStyle(Bq.muted)
        }
    }
}

struct GroupRelayTab: View {
    @ObservedObject var b: GroupBoardModel
    let goal: GroupGoalProgress?
    let role: String
    let inviteUrl: String?
    @State private var confirm: GroupRelaySlot?
    @State private var books: [BookPublic] = []
    @State private var bookId: Int?
    @State private var chapter: String?
    @State private var share: BqShareRequest?
    @Environment(\.groupPush) private var push

    private var fits: Bool {
        guard let g = goal else { return false }
        return (GroupBoardText.relayMin...GroupBoardText.relayMax).contains(g.total ?? 0)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let relay = b.relay { running(relay) } else { starter }
        }
        .bqShareHost($share)
        .alert("", isPresented: Binding(get: { confirm != nil }, set: { if !$0 { confirm = nil } }), presenting: confirm) { s in
            Button("비우기", role: .destructive) { Task { await b.reclaim(s, staleDays: b.relay?.staleDays) } }
            Button("취소", role: .cancel) {}
        } message: { s in
            Text("\(s.verseNo ?? 0)절은 \(s.who ?? "맡은 사람")님이 맡은 자리예요. 비우면 그 사람의 자리가 사라지고 아무나 다시 맡을 수 있어요. 비울까요?")
        }
    }

    @ViewBuilder private var starter: some View {
        let selBook = Binding(get: { bookId ?? (fits ? goal!.bookId : 19) }, set: { bookId = $0 })
        let selChapter = Binding(get: { chapter ?? (fits ? "\(goal!.chapter)" : "23") }, set: { chapter = String($0.filter(\.isNumber).prefix(3)) })
        GroupCard {
            Text("한 장을 나눠서 함께 외워요").bold()
            Text("한 사람이 한 절씩 맡아요. 전원이 통과하면 우리 조 숲에 나무가 한 그루 서요. \(GroupBoardText.relayMin)~\(GroupBoardText.relayMax)절인 장을 고를 수 있어요.")
                .font(.subheadline).foregroundStyle(Bq.muted)
            if let g = goal, !fits {
                GroupNote(text: "이번 주 목표 장은 \(g.bookName) \(g.chapter)장이고 절이 \(g.total ?? 0)개예요. 함께 외우기는 \(GroupBoardText.relayMin)~\(GroupBoardText.relayMax)절인 장만 나눌 수 있어서 지금은 맡을 칸이 없어요.\n"
                          + (role == "leader" ? "아래 「📖 이번 주 목표 장 정하기」에서 목표 장을 바꾸거나 아래에서 다른 장을 골라 시작하세요."
                             : "리더에게 \(GroupBoardText.relayMin)~\(GroupBoardText.relayMax)절인 장으로 바꿔 달라고 부탁하거나, 아래에서 다른 장을 골라 시작할 수 있어요."))
            }
            if let g = goal, fits {
                Text("이번 주 목표 장(\(g.bookName) \(g.chapter)장 · \(g.total ?? 0)절)을 미리 골라 뒀어요. ‘시작’ 을 누르면 절을 나눠요.").font(.subheadline)
            }
            HStack(spacing: 8) {
                Picker("책", selection: selBook) {
                    if books.isEmpty { Text("시편").tag(19) }
                    ForEach(books) { Text($0.nameKr).tag($0.id) }
                }
                .pickerStyle(.menu)
                TextField("장", text: selChapter).keyboardType(.numberPad).textFieldStyle(.roundedBorder).frame(width: 64).accessibilityLabel("장")
                Button("시작") {
                    if let ch = Int(selChapter.wrappedValue), ch > 0 { Task { await b.relayStart(bookId: selBook.wrappedValue, chapter: ch) } }
                }
                .buttonStyle(.borderedProminent).tint(Bq.accent).disabled(b.busy)
            }
        }
        .task { if books.isEmpty { books = await GroupApi.books() } }
    }

    @ViewBuilder private func running(_ relay: GroupRelay) -> some View {
        GroupCard {
            HStack {
                Text(relay.title ?? "").bold()
                Spacer()
                Text("\(relay.done ?? 0) / \(relay.total ?? 0)절").font(.subheadline.bold())
            }
            ProgressView(value: Double(relay.done ?? 0), total: Double(max(1, relay.total ?? 0))).tint(Bq.accent)
            Text("맡은 절을 암송 모드로 외우고 들어봐 달라고 하면, 조원이 “잘 외웠어요”를 줄 때 그 자리가 채워져요.").font(.subheadline).foregroundStyle(Bq.muted)
        }
        GroupCard {
            if !b.premium {
                GroupNote(text: GroupBoardText.limitRelay)
                SubscribeCta(from: "relay")
                GroupLink("암송 들어주기로 무료 참여하기") { b.tab = "listen" }
            }
            if relay.canReclaim == true && (relay.stalled ?? 0) > 0 {
                GroupNote(text: "맡은 지 \(relay.staleDays.map(String.init) ?? "여러")일이 지나도록 멈춰 있는 자리가 \(relay.stalled ?? 0)곳 있어요. 리더는 그 자리를 비워 다른 사람이 맡게 할 수 있어요.")
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 3), spacing: 6) {
                ForEach(relay.slots ?? []) { s in tile(s, relay: relay) }
            }
        }
        if (relay.open ?? 0) > 0 {
            GroupPanel {
                Text("\(relay.open ?? 0)자리가 비었어요").bold()
                Text("함께 외울 사람을 부르면 이번 장을 마칠 수 있어요.").font(.subheadline)
                Button("친구 초대하고 자리 채우기") {
                    if let u = inviteUrl { share = .relayInvite(url: u, origin: ApiClient.shared.origin.absoluteString) }
                }
                .buttonStyle(PrimaryButtonStyle()).disabled(inviteUrl == nil)
            }
        }
    }

    private func tile(_ s: GroupRelaySlot, relay: GroupRelay) -> some View {
        let mine = s.mine == true, done = s.done == true, stalled = s.stalled == true
        let disabled = b.busy || (s.who != nil && !mine) || done || (!mine && (!b.premium || relay.iHaveSlot == true))
        return VStack(spacing: 2) {
            Button { Task { await b.slot(s.id, action: mine ? "release" : "claim") } } label: {
                VStack(spacing: 2) {
                    Text("\(s.verseNo ?? 0)절").bold()
                    Text(done ? "통과 ✓" : mine ? "내려놓기" : s.who ?? "빈자리").font(.footnote).lineLimit(1)
                    if stalled && !done { Text("오래 멈춤").font(.caption).foregroundStyle(Bq.rgb(0xB45309)).multilineTextAlignment(.center) }
                }
                .foregroundStyle(done ? Bq.onAccent : Bq.body)
                .padding(6).frame(maxWidth: .infinity, minHeight: 56)
                .background(done ? Bq.accent : mine ? Bq.line : Bq.softPanel, in: RoundedRectangle(cornerRadius: 12))
            }
            .buttonStyle(.plain).disabled(disabled)
            if mine && !done {
                Button { push(.quiz(verseId: s.verseId ?? 0, recite: true, from: "relay")) } label: { Text("이 절 암송하기").font(.footnote).underline().frame(maxWidth: .infinity, minHeight: 44) }
                    .buttonStyle(.plain)
            }
            if relay.canReclaim == true && stalled && !mine && !done {
                Button { confirm = s } label: { Text("이 자리 비우기").font(.footnote).underline().foregroundStyle(Bq.rgb(0xB45309)).frame(maxWidth: .infinity, minHeight: 44) }
                    .buttonStyle(.plain).disabled(b.busy)
            }
        }
    }
}
