import SwiftUI

// 공유 게시판(2026-12-09) — 모임 화면 「🗣️ 나눔 게시판」 바로 아래 접힘 칸. 구절과 무관한 모임 알림·공유 글, 본문 최대 1000자.
// 계약: ~/bible-quiz-artifacts/2026-12-09/group-news-contract.md — 내부 이름(group_news·/api/group/news·GroupNews*)은 그대로,
// 화면 문구만 「공유 게시판」(「모임·친구 소식」 알림 종류와 헷갈리지 않게).
// GET/POST/PATCH/DELETE /api/group/news · POST /api/group/news/report. 요청은 GroupApi(x-bq-group 헤더)로 보낸다.
// 신고 사유는 나눔 게시판(GroupBoardText.reportReasons)과 같고, 차단은 UserBlockRules.groupOutcome 규칙을 그대로 쓴다(App Store 1.2).

/// 화면 문구 — 웹·안드로이드와 글자 그대로
enum GroupNewsText {
    static let title = "📢 공유 게시판"
    static let placeholder = "모임에 공유할 내용을 적어 주세요 (1000자까지)"
    static let submit = "올리기"
    static let edit = "고치기"
    static let save = "저장"
    static let cancel = "취소"
    static let delete = "내리기"
    static let deleteConfirm = "이 글을 내릴까요?"
    static let report = "신고"
    static let edited = "(수정함)"
    /// 리더에게만 보이는 스위치(입력칸 아래·고치기 안)
    static let noticeToggle = "공지로 올리기"
    static let noticeBadge = "📌 공지"
    static let empty = "아직 공유한 글이 없어요"
    static let failed = "공유 게시판을 불러오지 못했어요"
    static let retry = "다시 시도"
    static let more = "이전 글 더 보기"
    static let tooLong = "1000자까지 쓸 수 있어요"
    /// 실패 대체 문구 — 안드로이드 GroupNewsController(post·edit·remove)와 글자 그대로
    static let postFailed = "올리지 못했어요. 잠시 후 다시 시도해 주세요."
    static let editFailed = "고치지 못했어요. 잠시 후 다시 시도해 주세요."
    static let deleteFailed = "내리지 못했어요. 잠시 후 다시 시도해 주세요."
    static let reportFailed = "신고하지 못했어요"
    static let reported = "신고했어요. 바로 가려집니다."
    /// 서버가 신고를 받았지만 가리지 않았을 때(hidden:false)
    static let reportedOnly = "신고했어요."
    static let reportUnknown = "신고 접수를 확인하지 못했어요. 다시 시도해주세요."
    /// 연결이 끊겼을 때 — 안드로이드 GroupNewsText.NETWORK
    static let network = "연결을 확인한 뒤 다시 시도해 주세요."
    /// 상태별 문구 — 안드로이드 post(NO_GROUP·공지 403)·edit(403)·remove(403)
    static let noGroup = "모임에 속해 있어야 올릴 수 있어요."
    static let leaderOnly = "공지는 리더만 올릴 수 있어요."
    static let notMineEdit = "내가 쓴 글만 고칠 수 있어요."
    static let notMineDelete = "내 글이나 리더만 내릴 수 있어요."
    static let reportAsk = "어떤 점이 문제인가요?"
    static let reportNote = "신고하면 바로 가려지고 운영자가 확인해요. 누가 신고했는지는 아무에게도 보이지 않아요."

    /// 접힘 힌트 — 글 수를 모르는 동안은 숫자 없이
    static func hint(_ count: Int?) -> String {
        switch count {
        case nil: return "모임에 알릴 내용을 함께 봐요"
        case 0?: return "아직 공유한 글이 없어요 · 먼저 남겨 보세요"
        case let n?: return "공유 글 \(n) · 내 글은 고치거나 내릴 수 있어요"
        }
    }

    /// 글자 수 「N/1000」 — 서버와 같이 앞뒤 공백을 뺀 길이
    static func counter(_ text: String) -> String { "\(GroupNewsRules.clean(text).count)/\(GroupNewsRules.max)" }

    /// 서버 오류 문구에 「소식」이 들어가면 「글」로(계약 문구 절)
    static func serverMessage(_ s: String) -> String { s.replacingOccurrences(of: "소식", with: "글") }
}

enum GroupNewsRules {
    /// 서버 group_news.content varchar(1000)
    static let max = 1000

    static func clean(_ text: String) -> String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// 올릴 수 있는가 — 공백 정리 뒤 1~1000자
    static func valid(_ text: String) -> Bool { (1...max).contains(clean(text).count) }

    static func canBlock(_ item: GroupNewsItem) -> Bool { item.mine != true }
    static func canReport(_ item: GroupNewsItem) -> Bool { item.mine != true }
    static func canEdit(_ item: GroupNewsItem) -> Bool { item.mine == true }
    static func canDelete(_ item: GroupNewsItem) -> Bool { item.canDelete == true }
}

struct GroupNewsItem: Decodable, Equatable, Identifiable {
    let id: String
    let content: String
    var author: String?
    var authorCode: String?
    var createdAt: String?
    var editedAt: String?
    var mine: Bool?
    var canDelete: Bool?
    /// 공지 — 서버가 맨 위로 정렬한다
    var notice: Bool?
}

struct GroupNewsPage: Decodable, Equatable {
    var group: Bool?
    /// 리더면 「공지로 올리기」 스위치를 보인다
    var isLeader: Bool?
    var page: Int?
    var pageSize: Int?
    var total: Int?
    var pageCount: Int?
    var news: [GroupNewsItem]?
}

struct GroupNewsReply: Decodable, Equatable { var news: GroupNewsItem? }
struct GroupNewsReportReply: Decodable, Equatable { var ok: Bool?; var hidden: Bool? }

/// 요청 — 시험은 send 를 가짜로 바꾼다(UserBlockClient 와 같은 모양)
struct GroupNewsClient {
    var send: (_ method: String, _ path: String, _ body: [String: Any]?) async -> ApiResult

    static let live = GroupNewsClient { method, path, body in await GroupApi.send(path, method: method, body: body) }

    static let path = "/api/group/news"

    func list(page: Int) async -> ApiResult { await send("GET", "\(Self.path)?page=\(max(0, page))", nil) }
    /// notice 는 리더일 때만 싣는다(nil 이면 빼고 보낸다 — 리더 아닌 사람이 notice 를 주면 서버가 403)
    func create(_ content: String, notice: Bool? = nil) async -> ApiResult {
        var body: [String: Any] = ["content": content]
        if let notice { body["notice"] = notice }
        return await send("POST", Self.path, body)
    }
    func update(_ id: String, _ content: String, notice: Bool? = nil) async -> ApiResult {
        var body: [String: Any] = ["id": id, "content": content]
        if let notice { body["notice"] = notice }
        return await send("PATCH", Self.path, body)
    }
    func remove(_ id: String) async -> ApiResult { await send("DELETE", Self.path, ["id": id]) }
    func report(_ id: String, reason: String) async -> ApiResult { await send("POST", "\(Self.path)/report", ["id": id, "reason": reason]) }

    /// 작성자 차단 — /api/blocks 에 이 글 id 를 싣는다(상대 회원 id 를 화면에 내지 않는다).
    /// 결과는 UserBlockClient.block 과 같은 갈래로 나눈다.
    func block(_ id: String) async -> UserBlockResult {
        let r = await send("POST", "/api/blocks", ["newsId": id])
        switch r {
        case .ok: return UserBlockRules.okBody(r) ? .blocked : .failed(UserBlockText.failed)
        case .http(401, _): return .loginRequired
        case .http: return .failed(GroupApi.message(r, UserBlockText.failed))
        case .network(let m): return .offline(m)
        }
    }
}

@MainActor
final class GroupNewsModel: ObservableObject {
    @Published private(set) var items: [GroupNewsItem] = []
    @Published private(set) var loaded = false
    @Published private(set) var failed = false
    @Published private(set) var total: Int?
    @Published private(set) var isLeader = false
    @Published private(set) var page = 0
    @Published private(set) var pageCount = 1
    @Published private(set) var loadingMore = false
    @Published private(set) var busy = false
    /// 글쓰기·고치기 실패 문구
    @Published var error: String?
    /// 고치기 실패 문구 — 글쓰기 칸과 섞이지 않게 그 글(editErrorId)의 편집기에만 보인다(R2 P2-5, 안드로이드는 카드마다 error)
    @Published var editError: String?
    @Published var editErrorId: String?

    /// 편집기 하나의 오류를 지운다(열기·취소)
    func clearEditError() { editError = nil; editErrorId = nil }
    /// 신고·차단·내리기 결과 안내
    @Published var notice: String?
    @Published private(set) var hiddenAuthors: [String]

    private let client: GroupNewsClient
    private let prefs: GroupBoardPrefs
    /// 닉네임 확정 창(409 NICKNAME_REQUIRED) — nil 이면 앱 공용(NicknamePromptModel.shared). 시험은 바꿔 끼운다
    private let nicknamePrompt: NicknamePromptModel?

    init(client: GroupNewsClient = .live, prefs: GroupBoardPrefs = GroupBoardPrefs(), nicknamePrompt: NicknamePromptModel? = nil) {
        self.client = client
        self.prefs = prefs
        self.nicknamePrompt = nicknamePrompt
        self.hiddenAuthors = prefs.hidden()
    }

    /// 이 기기에서 가린 작성자(차단 실패 때)는 빼고 보인다 — 나눔 게시판과 같은 기록을 쓴다
    var visible: [GroupNewsItem] {
        items.filter { item in
            guard let code = item.authorCode else { return true }
            return !hiddenAuthors.contains(code)
        }
    }

    var hasMore: Bool { page + 1 < pageCount }

    /// 첫 쪽부터 다시
    func load() async {
        let r = await client.list(page: 0)
        if let p = GroupApi.decode(GroupNewsPage.self, r) {
            items = p.news ?? []
            page = p.page ?? 0
            pageCount = max(1, p.pageCount ?? 1)
            total = p.total ?? items.count
            isLeader = p.isLeader == true
            failed = false
        } else {
            failed = true
        }
        loaded = true
    }

    /// 「이전 글 더 보기」 — 다음 쪽을 뒤에 붙인다(이미 있는 글은 거른다)
    func loadMore() async {
        guard hasMore, !loadingMore else { return }
        loadingMore = true
        let r = await client.list(page: page + 1)
        loadingMore = false
        guard let p = GroupApi.decode(GroupNewsPage.self, r) else {
            notice = GroupNewsText.failed
            return
        }
        let seen = Set(items.map(\.id))
        items += (p.news ?? []).filter { !seen.contains($0.id) }
        page = p.page ?? (page + 1)
        pageCount = max(1, p.pageCount ?? pageCount)
        if let t = p.total { total = t }
        notice = nil
    }

    /// 올리기 — 성공하면 true(입력칸을 비운다)
    func post(_ text: String, notice: Bool = false) async -> Bool {
        let content = GroupNewsRules.clean(text)
        guard GroupNewsRules.valid(content) else {
            if content.count > GroupNewsRules.max { error = GroupNewsText.tooLong }
            return false
        }
        guard !busy else { return false }
        busy = true; error = nil; self.notice = nil
        let asNotice = isLeader && notice
        // 다른 모임 글쓰기와 같이 닉네임 확정 관문을 거친다 — 정하면 같은 글을 다시 보낸다(R2 P1-2, 안드로이드 postAuthored)
        let noticeFlag: Bool? = isLeader ? notice : nil
        let r = await NicknameGate.send(prompt: nicknamePrompt) { await self.client.create(content, notice: noticeFlag) }
        busy = false
        if GroupApi.isOk(r) { await load(); return true }
        error = Self.postFailure(r, asNotice: asNotice)
        return false
    }

    /// 고치기 — 성공하면 true
    func update(_ id: String, _ text: String, notice: Bool? = nil) async -> Bool {
        let content = GroupNewsRules.clean(text)
        guard GroupNewsRules.valid(content) else {
            if content.count > GroupNewsRules.max { editError = GroupNewsText.tooLong; editErrorId = id }
            return false
        }
        guard !busy else { return false }
        busy = true; clearEditError(); self.notice = nil
        let r = await client.update(id, content, notice: isLeader ? notice : nil)
        busy = false
        if GroupApi.isOk(r) {
            // 공지를 켜고 끄면 순서가 바뀐다 — 서버 정렬을 다시 받는다
            let current = items.first(where: { $0.id == id })?.notice == true
            if isLeader, let notice, notice != current {
                await load()
            } else if let fresh = GroupApi.decode(GroupNewsReply.self, r)?.news, let i = items.firstIndex(where: { $0.id == id }) {
                items[i] = fresh
            } else {
                await load()
            }
            return true
        }
        editErrorId = id
        editError = GroupApi.status(r) == 403 ? GroupNewsText.notMineEdit : Self.failure(r, GroupNewsText.editFailed)
        return false
    }

    func remove(_ id: String) async {
        guard !busy else { return }
        busy = true; notice = nil
        let r = await client.remove(id)
        busy = false
        if GroupApi.isOk(r) { await load() } else { notice = GroupApi.status(r) == 403 ? GroupNewsText.notMineDelete : Self.failure(r, GroupNewsText.deleteFailed) }
    }

    func report(_ id: String, reason: String) async {
        let r = await client.report(id, reason: reason)
        switch r {
        case .ok:
            // 서버가 가렸을 때만 「바로 가려집니다」(안드로이드·웹 GroupNewsBoard 와 같다)
            notice = GroupApi.decode(GroupNewsReportReply.self, r)?.hidden == true ? GroupNewsText.reported : GroupNewsText.reportedOnly
            await load()
        case .http:
            notice = Self.failure(r, GroupNewsText.reportFailed)
        case .network:
            notice = GroupNewsText.reportUnknown
        }
    }

    /// 차단 — 서버 차단(계정 전체). 안드로이드 GroupNewsController.block 과 같이 실패해도 이 기기에서 가리지 않고 문구만 보인다
    /// (손님 「차단하려면 로그인이 필요해요」, 연결 끊김 「연결을 확인한 뒤 다시 시도해 주세요.」). authorCode 는 예전 호출 모양을 지키려고 받는다
    func block(_ id: String, authorCode: String? = nil) async {
        let out = UserBlockRules.newsOutcome(await client.block(id))
        notice = out.notice
        if out.reload { await load() }
    }

    /// 서버 문구는 그대로(「소식」만 「글」로), 연결이 끊기면 연결 문구(안드로이드 GroupNewsText.NETWORK)
    static func failure(_ r: ApiResult, _ fallback: String) -> String {
        if case .network = r { return GroupNewsText.network }
        return GroupNewsText.serverMessage(GroupApi.message(r, fallback))
    }

    /// 올리기 실패 — 모임 없음(NO_GROUP)·공지 403 은 안드로이드와 같은 앱 문구
    static func postFailure(_ r: ApiResult, asNotice: Bool) -> String {
        if GroupApi.code(r) == "NO_GROUP" { return GroupNewsText.noGroup }
        if asNotice, GroupApi.status(r) == 403 { return GroupNewsText.leaderOnly }
        return failure(r, GroupNewsText.postFailed)
    }
}

/// 접힘 칸 안의 내용 — 열 때만 그려지고 그때 첫 쪽을 읽는다
struct GroupNewsView: View {
    let onCount: (Int?) -> Void
    @StateObject private var model = GroupNewsModel()
    @State private var text = ""
    @State private var asNotice = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            composer
            if let n = model.notice { Text(n).font(.subheadline).foregroundStyle(Bq.muted) }
            list
        }
        .task { await model.load() }
        .onChange(of: model.total) { v in onCount(v) }
        .accessibilityIdentifier("group.news")
    }

    private var composer: some View {
        VStack(alignment: .leading, spacing: 6) {
            TextField(GroupNewsText.placeholder, text: $text, axis: .vertical)
                .lineLimit(3...8)
                .textFieldStyle(.roundedBorder)
                .groupLimit($text, GroupNewsRules.max)
                .accessibilityLabel(GroupNewsText.placeholder)
            HStack {
                Text(GroupNewsText.counter(text)).font(.subheadline).foregroundStyle(Bq.muted)
                Spacer()
            }
            if model.isLeader {
                Toggle(GroupNewsText.noticeToggle, isOn: $asNotice)
                    .font(.subheadline).tint(Bq.accent)
                    .accessibilityIdentifier("group.news.notice")
            }
            if let e = model.error { Text(e).font(.subheadline).foregroundStyle(Bq.bad) }
            Button(GroupNewsText.submit) {
                Task { if await model.post(text, notice: asNotice) { text = ""; asNotice = false } }
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(model.busy || !GroupNewsRules.valid(text))
            .accessibilityIdentifier("group.news.submit")
        }
    }

    @ViewBuilder private var list: some View {
        if !model.loaded {
            ProgressView().frame(maxWidth: .infinity)
        } else if model.failed && model.items.isEmpty {
            Text(GroupNewsText.failed).foregroundStyle(Bq.body)
            Button(GroupNewsText.retry) { Task { await model.load() } }.buttonStyle(SecondaryButtonStyle())
        } else if model.visible.isEmpty {
            Text(GroupNewsText.empty).font(.subheadline).foregroundStyle(Bq.muted)
        } else {
            ForEach(model.visible) { item in
                GroupNewsCard(model: model, item: item)
            }
        }
        if model.loaded && model.hasMore {
            Button(model.loadingMore ? "불러오는 중…" : GroupNewsText.more) { Task { await model.loadMore() } }
                .buttonStyle(SecondaryButtonStyle())
                .disabled(model.loadingMore)
        }
    }
}

struct GroupNewsCard: View {
    @ObservedObject var model: GroupNewsModel
    let item: GroupNewsItem
    @State private var editing = false
    @State private var editText = ""
    @State private var editNotice = false
    @State private var reporting = false
    @State private var confirmDelete = false
    @State private var confirmBlock = false

    var body: some View {
        card
            .confirmationDialog(UserBlockText.confirmGroup, isPresented: $confirmBlock, titleVisibility: .visible) {
                Button(UserBlockText.confirmLabel, role: .destructive) {
                    Task { await model.block(item.id, authorCode: item.authorCode) }
                }
                Button(GroupNewsText.cancel, role: .cancel) {}
            }
    }

    private var meta: String {
        let when = item.createdAt.map { GroupDate.monthDayTime($0) } ?? ""
        return [item.author ?? "", when].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    private var card: some View {
        GroupPanel {
            HStack(spacing: 6) {
                if item.notice == true {
                    Text(GroupNewsText.noticeBadge).font(.subheadline.weight(.bold)).foregroundStyle(Bq.accentStrong)
                }
                Text(meta).font(.subheadline).foregroundStyle(Bq.muted)
            }
            if editing {
                editor
            } else {
                // 공유 게시판만 링크를 허용한다(12-09) — 링크는 밑줄, 누르면 시스템 openURL(Safari)로
                Text(NewsLinks.attributed(item.content + (item.editedAt != nil ? " \(GroupNewsText.edited)" : "")))
                    .foregroundStyle(Bq.body)
                    .textSelection(.enabled)
            }
            if !editing { actions }
            if reporting { reportPanel }
        }
    }

    private var editor: some View {
        VStack(alignment: .leading, spacing: 6) {
            TextField(GroupNewsText.placeholder, text: $editText, axis: .vertical)
                .lineLimit(3...8)
                .textFieldStyle(.roundedBorder)
                .groupLimit($editText, GroupNewsRules.max)
            Text(GroupNewsText.counter(editText)).font(.subheadline).foregroundStyle(Bq.muted)
            if model.isLeader {
                Toggle(GroupNewsText.noticeToggle, isOn: $editNotice).font(.subheadline).tint(Bq.accent)
            }
            if model.editErrorId == item.id, let e = model.editError { Text(e).font(.subheadline).foregroundStyle(Bq.bad) }
            HStack(spacing: 8) {
                Button(GroupNewsText.save) {
                    Task { if await model.update(item.id, editText, notice: model.isLeader ? editNotice : nil) { editing = false } }
                }
                .buttonStyle(.bordered)
                .disabled(model.busy || !GroupNewsRules.valid(editText))
                Button(GroupNewsText.cancel) { editing = false; editText = item.content; model.clearEditError() }
                    .buttonStyle(.bordered)
                    .disabled(model.busy)
            }
        }
    }

    private var actions: some View {
        HStack(spacing: 16) {
            if GroupNewsRules.canEdit(item) {
                GroupLink(GroupNewsText.edit) { editText = item.content; editNotice = item.notice == true; editing = true; model.clearEditError() }
            }
            if GroupNewsRules.canDelete(item) {
                GroupLink(GroupNewsText.delete) { confirmDelete = true }
                    .alert(GroupNewsText.deleteConfirm, isPresented: $confirmDelete) {
                        Button(GroupNewsText.delete, role: .destructive) { Task { await model.remove(item.id) } }
                        Button(GroupNewsText.cancel, role: .cancel) {}
                    }
            }
            // 차단 — 남의 글에만(App Store 1.2)
            if GroupNewsRules.canBlock(item) {
                Button(UserBlockText.button) { confirmBlock = true }
                    .font(.subheadline).foregroundStyle(Bq.accentStrong).frame(minHeight: 44)
                    .accessibilityLabel("\(item.author ?? "이 사람") 차단")
                    .accessibilityIdentifier("group.news.block")
            }
            if GroupNewsRules.canReport(item) {
                Button(GroupNewsText.report) { reporting.toggle() }
                    .font(.subheadline).foregroundStyle(Bq.accentStrong).frame(minHeight: 44)
            }
            Spacer(minLength: 0)
        }
    }

    /// 나눔 게시판 신고(GroupCommentCard)와 같은 사유·같은 안내
    private var reportPanel: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(GroupNewsText.reportAsk).font(.subheadline)
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 6) {
                ForEach(GroupBoardText.reportReasons, id: \.0) { r in
                    Button(r.1) { reporting = false; Task { await model.report(item.id, reason: r.0) } }
                        .font(.subheadline).buttonStyle(.bordered).frame(maxWidth: .infinity)
                }
            }
            Text(GroupNewsText.reportNote).font(.subheadline).foregroundStyle(Bq.muted)
        }
        .padding(10)
        .background(Bq.card, in: RoundedRectangle(cornerRadius: 16))
    }
}


/// 글 본문을 글자·링크 조각으로 — 웹 lib/linkify.ts·안드 NewsLinks 와 같은 규칙(2026-12-09). http(s)·www 만 링크.
enum NewsLinks {
    struct Part: Equatable { let text: String; let href: String? }
    private static let url = try! NSRegularExpression(pattern: #"(https?://[^\s<>"']+|www\.[^\s<>"']+)"#, options: [.caseInsensitive])
    private static let trail = try! NSRegularExpression(pattern: #"[.,!?;:)\]」』'"…]+$"#)

    static func split(_ text: String) -> [Part] {
        let ns = text as NSString
        var out: [Part] = []; var last = 0
        for m in url.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            var raw = ns.substring(with: m.range)
            raw = trail.stringByReplacingMatches(in: raw, range: NSRange(location: 0, length: (raw as NSString).length), withTemplate: "")
            if raw.isEmpty || raw.lowercased() == "www." { continue }
            if m.range.location > last { out.append(Part(text: ns.substring(with: NSRange(location: last, length: m.range.location - last)), href: nil)) }
            out.append(Part(text: raw, href: raw.lowercased().hasPrefix("http") ? raw : "https://\(raw)"))
            last = m.range.location + (raw as NSString).length
        }
        if last < ns.length { out.append(Part(text: ns.substring(from: last), href: nil)) }
        return out
    }

    static func attributed(_ text: String) -> AttributedString {
        var result = AttributedString()
        for p in split(text) {
            var piece = AttributedString(p.text)
            if let h = p.href, let u = URL(string: h), u.scheme == "https" || u.scheme == "http", u.host != nil {
                piece.link = u
                piece.underlineStyle = .single
            }
            result += piece
        }
        return result
    }
}
