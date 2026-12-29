import SwiftUI

// 모임 화면의 「이번 주 모임」 — 안드로이드 GroupMeeting.kt(웹 components/group/WeeklyPlan·MeetingCard·QtCard·DiscussionCard·PrayerList·EditMine·HideMine).
// 모임 시간 화면(GroupMeetingView)도 이 모델을 쓴다.

enum GroupLimits {
    /// lib/peer.ts
    static let commentMax = 120
    /// lib/meeting.ts
    static let prayerDailyLimit = 3
}

/// 구독하지 않은 리더 — 편집은 열지 않는다. 앱은 판매하지 않으므로 구매 권유 없이 설명만(웹 WEEKLY_PLAN_LEADER_SUBSCRIBE 와 같은 문장)
var groupWeeklyPlanLeaderSubscribe: String { bqCopy("리더님, 이번 주 계획(목표 장·나눔 질문·암송 구절)은 구독 중인 리더가 정할 수 있어요. 함께 읽기와 QT 답변은 지금처럼 무료예요.") }

/// 모임 약속 — lib/meeting.ts nextMeetingAt·meetingWhenLabel·meetingInDays·meetingSchedulePreview 이식(안드로이드 MeetingClock).
/// 두 언어의 문장이 같은지는 meeting-preview-cases.json(웹이 만든 기대값)을 시험이 대조한다.
enum GroupMeetingClock {
    static let weekdayLabels = ["일", "월", "화", "수", "목", "금", "토"]
    static let repeats: [(String, String)] = [("weekly", "매주"), ("biweekly", "격주"), ("nth:1", "매월 첫째 주"), ("nth:2", "매월 둘째 주"),
                                              ("nth:3", "매월 셋째 주"), ("nth:4", "매월 넷째 주"), ("nth:-1", "매월 마지막 주")]
    static let kst = TimeZone(identifier: "Asia/Seoul")!

    struct Schedule: Equatable, Decodable {
        var weekday: Int
        var time: String
        var interval: Int?
        var anchor: String?
        var nthWeek: Int?
    }

    static var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = kst
        c.locale = Locale(identifier: "ko_KR")
        return c
    }

    /// 시각 고르기 상자 글자 — 「오전 05:00」
    static func timeLabel(_ hhmm: String) -> String {
        let p = hhmm.split(separator: ":").map { Int($0) ?? 0 }
        let h = p.first ?? 0, m = p.count > 1 ? p[1] : 0
        let h12 = h % 12 == 0 ? 12 : h % 12
        return "\(h < 12 ? "오전" : "오후") " + String(format: "%02d:%02d", h12, m)
    }

    /// 웹 scheduleOf — 격주의 기준은 돌아오는 그 요일(한국 날짜)
    static func scheduleOf(weekday: Int, time: String, repeat rep: String, now: Date = Date()) -> Schedule {
        if rep == "biweekly" { return Schedule(weekday: weekday, time: time, interval: 2, anchor: nextWeekdayDate(weekday, now: now)) }
        if rep.hasPrefix("nth:"), let n = Int(rep.dropFirst(4)) { return Schedule(weekday: weekday, time: time, nthWeek: n) }
        return Schedule(weekday: weekday, time: time)
    }

    private static func dow(_ d: Date) -> Int { calendar.component(.weekday, from: d) - 1 }

    private static func ymd(_ d: Date) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: d)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    static func nextWeekdayDate(_ weekday: Int, now: Date) -> String {
        let days = (weekday - dow(now) + 7) % 7
        return ymd(calendar.date(byAdding: .day, value: days, to: now)!)
    }

    private static func hm(_ time: String) -> (Int, Int) {
        let p = time.split(separator: ":").map { Int($0) ?? 0 }
        return (p.first ?? 0, p.count > 1 ? p[1] : 0)
    }

    private static func at(year: Int, month: Int, day: Int, time: String) -> Date {
        let (h, m) = hm(time)
        return calendar.date(from: DateComponents(year: year, month: month, day: day, hour: h, minute: m))!
    }

    private static func at(_ date: Date, time: String) -> Date {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return at(year: c.year!, month: c.month!, day: c.day!, time: time)
    }

    static func nextMeetingAt(_ s: Schedule, now: Date) -> Date {
        let cal = calendar
        if let nth = s.nthWeek {
            let today = cal.dateComponents([.year, .month], from: now)
            let firstOfMonth = cal.date(from: DateComponents(year: today.year, month: today.month, day: 1))!
            for i in 0..<12 {
                let month = cal.date(byAdding: .month, value: i, to: firstOfMonth)!
                let mc = cal.dateComponents([.year, .month], from: month)
                let dayCount = cal.range(of: .day, in: .month, for: month)!.count
                var day: Int?
                if nth == -1 {
                    for d in stride(from: dayCount, through: 1, by: -1) where dow(at(year: mc.year!, month: mc.month!, day: d, time: "12:00")) == s.weekday { day = d; break }
                } else {
                    let firstDow = dow(at(year: mc.year!, month: mc.month!, day: 1, time: "12:00"))
                    let first = 1 + (s.weekday - firstDow + 7) % 7
                    let d = first + (nth - 1) * 7
                    if d <= dayCount { day = d }
                }
                guard let day else { continue }
                let candidate = at(year: mc.year!, month: mc.month!, day: day, time: s.time)
                if candidate > now { return candidate }
            }
        }
        let (hh, mm) = hm(s.time)
        let nowC = cal.dateComponents([.hour, .minute], from: now)
        var days = (s.weekday - dow(now) + 7) % 7
        if days == 0 && hh * 60 + mm <= (nowC.hour ?? 0) * 60 + (nowC.minute ?? 0) { days = 7 }
        let first = at(cal.date(byAdding: .day, value: days, to: now)!, time: s.time)
        let n = s.interval ?? 1
        guard n > 1, let anchor = s.anchor else { return first }
        let p = anchor.split(separator: "-").compactMap { Int($0) }
        guard p.count == 3 else { return first }
        let anchorAt = at(year: p[0], month: p[1], day: p[2], time: s.time)
        let weeksApart = Int((first.timeIntervalSince(anchorAt) / (7 * 86_400)).rounded())
        let off = ((weeksApart % n) + n) % n
        return off == 0 ? first : cal.date(byAdding: .weekOfYear, value: n - off, to: first)!
    }

    /// 「9월 16일 (수) 오전 5:00」
    static func whenLabel(_ d: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "ko_KR")
        f.calendar = calendar
        f.timeZone = kst
        f.dateFormat = "M월 d일 (E) a h:mm"
        return f.string(from: d)
    }

    static func inDays(_ at: Date, now: Date) -> Int {
        let cal = calendar
        return cal.dateComponents([.day], from: cal.startOfDay(for: now), to: cal.startOfDay(for: at)).day ?? 0
    }

    static func inDaysLabel(_ days: Int) -> String { days <= 0 ? "오늘" : days == 1 ? "내일" : "\(days)일 뒤" }

    static func preview(_ s: Schedule, now: Date = Date()) -> String {
        let at = nextMeetingAt(s, now: now)
        return "이대로 저장하면 다음 모임은 \(whenLabel(at)) · \(inDaysLabel(inDays(at, now: now)))"
    }

    static func json(_ s: Schedule) -> [String: Any] {
        var d: [String: Any] = ["weekday": s.weekday, "time": s.time]
        if let v = s.interval { d["interval"] = v }
        if let v = s.anchor { d["anchor"] = v }
        if let v = s.nthWeek { d["nthWeek"] = v }
        return d
    }
}

/// 이번 주 모임 카드들이 같이 쓰는 상태 — 안드로이드 WeeklyController
@MainActor
final class GroupWeeklyModel: ObservableObject {
    @Published var plan: GroupWeeklyPlanView?
    @Published var planNote: String?
    @Published var planEditorEpoch = 0
    @Published var meeting: GroupMeetingState?
    @Published var meetingLoaded = false
    @Published var meetingFailed = false
    @Published var meetingNote: String?
    @Published var savedNotice: String?
    /// 구절 토론·기도 제목 칸의 지금 쪽 — 칸마다 서버가 거른다(?board=, 12-11). 예전엔 「이번 달 모든 종류 첫 20개」 하나를 나눠 걸러
    /// 지난달 기도 제목이 목록에서 빠지고 칸 이름 옆 글 수와 어긋났다(사용자 신고).
    @Published var discussions: GroupBoardList?
    @Published var prayers: GroupBoardList?
    @Published var busy = false

    // 늦게 온 앞 응답이 최신 화면을 덮지 않는다
    private var planRequest = 0
    private var meetingRequest = 0
    private var boardRequest: [String: Int] = [:]

    func loadAll() async {
        async let a: Void = loadPlan()
        async let b: Void = loadMeeting()
        async let c: Void = loadBoards()
        _ = await (a, b, c)
        // 칸 이름 옆 글 수 — 모임 화면(GroupHomeView)이 진입 때 막 받았으면(5초 안) 다시 묻지 않는다(12-15: board-summary 가 두 번 나갔다)
        await GroupBoardBadges.shared.refresh()
    }

    private var planSnapshotKey: String { "weeklyplan-" + (GroupSelection.id ?? "default") }
    private var snapshotOwner: String? { CommentaryStore.owner(origin: ApiClient.shared.origin) }

    func loadPlan(resetEditor: Bool = false) async {
        planRequest += 1
        let my = planRequest
        let key = planSnapshotKey
        // 지난 응답을 먼저 그린다 — 모임 화면(GroupHomeView)과 같은 저장소(12-15 사용자: 계획 카드만 늦게 떴다, 안드로이드 WeeklyController 와 같다)
        if plan == nil, let owner = snapshotOwner, let data = ScreenSnapshotStore.shared.get(owner: owner, key: key),
           let v = ApiClient.decode(GroupWeeklyPlanView.self, data) { plan = v }
        let r = await GroupApi.get("/api/group/weekly-plan")
        guard my == planRequest else { return }
        switch r {
        case .ok(_, let data):
            if let v = GroupApi.decode(GroupWeeklyPlanView.self, r) {
                plan = v
                planNote = nil
                if resetEditor { planEditorEpoch += 1 }
                if key == planSnapshotKey, let owner = snapshotOwner { ScreenSnapshotStore.shared.put(owner: owner, key: key, data: data) }
            } else { planNote = "계획을 불러오지 못했어요. 잠시 후 다시 확인해 주세요." }
        case .http: plan = nil
        case .network: planNote = "계획을 불러오지 못했어요. 잠시 후 다시 확인해 주세요."
        }
    }

    /// 마지막으로 받은 모임 상태의 버전(ETag) — 같으면 서버가 304 를 주고 화면은 그대로 둔다(2026-12-01)
    private var meetingEtag: String?

    func loadMeeting() async {
        meetingRequest += 1
        let my = meetingRequest
        let versioned = await GroupApi.getVersioned("/api/group/meeting", etag: meeting == nil ? nil : meetingEtag)
        guard my == meetingRequest else { return }
        guard case .fresh(let r, let etag) = versioned else {
            meetingLoaded = true
            meetingFailed = false
            return
        }
        let v = GroupApi.decode(GroupMeetingState.self, r)
        meetingFailed = v == nil
        meetingLoaded = true
        // 연결 끊김·5xx 는 일시 실패 — 지난 상태를 지우지 않는다. 지우면 따라가기 폴링 조건(session·member)이 거짓이 되어
        // 폴링이 멈추고 다시 붙지 않았다(R2 P1-1). 간격 늘리기(GroupPollBackoff)는 meetingFailed 로 돈다
        if v == nil, GroupMeetingSteps.keepOnFailure(r), meeting != nil { return }
        meetingEtag = v == nil ? nil : etag
        meeting = v
    }

    /// 토론·기도 두 칸을 지금 쪽으로 다시 받고 칸 이름 옆 글 수도 갱신한다
    func loadComments() async {
        await loadBoards()
        await GroupBoardBadges.shared.refresh(force: true)
    }

    /// 토론·기도 두 칸만 지금 쪽으로(글 수는 부른 쪽이 갱신한다)
    private func loadBoards() async {
        async let d: Void = loadBoard("discussion", page: discussions?.page ?? 0)
        async let p: Void = loadBoard("prayer", page: prayers?.page ?? 0)
        _ = await (d, p)
    }

    /// 한 칸의 한 쪽(서버 5개) — 쪽 번호는 서버가 가둔 값을 따른다
    func loadBoard(_ board: String, page: Int) async {
        let my = (boardRequest[board] ?? 0) + 1
        boardRequest[board] = my
        let p = GroupApi.decode(GroupCommentsPage.self, await GroupApi.get("/api/group/comments?board=\(board)&page=\(max(0, page))"))
        guard my == boardRequest[board] else { return }
        let prev = board == "prayer" ? prayers : discussions
        let next = p.map { GroupBoardList(comments: $0.comments ?? [], page: $0.page ?? page, pageCount: max(1, $0.pageCount ?? 1), total: $0.total ?? ($0.comments ?? []).count) }
            ?? prev ?? GroupBoardList(comments: [], page: 0, pageCount: 1, total: 0)
        if board == "prayer" { prayers = next } else { discussions = next }
    }

    /// 칸 하나만 지금 쪽으로 다시 받고 글 수 갱신(글 남기기·반응·고치기·내리기 뒤)
    func reloadBoard(_ board: String) async {
        await loadBoard(board, page: (board == "prayer" ? prayers : discussions)?.page ?? 0)
        await GroupBoardBadges.shared.refresh(force: true)
    }

    func answers(_ commentId: String, page: Int) async -> GroupAnswersPage? {
        GroupApi.decode(GroupAnswersPage.self, await GroupApi.get("/api/group/comments/answers?commentId=\(GroupApi.enc(commentId))&page=\(page)"))
    }

    /// 모임 시작 — 이미 열려 있으면(SESSION_OPEN) 그 모임으로 간다
    func start(onOpen: @escaping () -> Void) async {
        guard !busy else { return }
        busy = true
        meetingNote = nil
        let r = await GroupApi.post("/api/group/meeting", ["action": "start"])
        if GroupApi.isOk(r) || GroupApi.code(r) == "SESSION_OPEN" { onOpen() }
        else if GroupApi.isNetwork(r) { meetingNote = "연결이 끊겼어요. 잠시 후 다시 시도해 주세요." }
        else { meetingNote = GroupApi.message(r, "모임을 시작하지 못했어요") }
        busy = false
    }

    func saveSchedule(_ s: GroupMeetingClock.Schedule) async {
        guard !busy else { return }
        busy = true
        let r = await GroupApi.post("/api/group/meeting", ["action": "schedule", "schedule": GroupMeetingClock.json(s)])
        switch r {
        case .ok:
            if let n = GroupApi.decode(GroupScheduleSaved.self, r)?.scheduleNotice { savedNotice = n }
            await loadMeeting()
        case .http: meetingNote = "모임 시각을 저장하지 못했어요. 다시 시도해 주세요."
        case .network: meetingNote = "연결이 끊겨 모임 시각을 저장하지 못했어요."
        }
        busy = false
    }

    func savePlan(base: GroupPlanSnapshot, title: String, questions: [String], verseIds: [Int]) async -> Bool {
        guard !busy else { return false }
        busy = true
        planNote = nil
        defer { busy = false }
        let body: [String: Any] = ["goalId": base.goalId, "revision": base.revision ?? 0,
                                   "plan": ["title": title, "questions": questions, "recitationVerseIds": verseIds] as [String: Any]]
        let r = await GroupApi.post("/api/group/weekly-plan", body)
        switch r {
        case .ok:
            await loadPlan()
            planNote = "이번 주 계획을 저장했어요. 이미 열린 모임과 오늘의 QT는 이전 본문·질문을 유지해요."
            return true
        case .http: planNote = GroupApi.message(r, "저장하지 못했어요")
        case .network: planNote = "연결이 끊겨 저장 결과를 확인하지 못했어요. 새로 불러와 확인해 주세요."
        }
        return false
    }

    /// 글 쓰기(prayer·discussion·answer…) — 성공이면 nil, 실패면 문장. 429 는 limitText
    func post(_ body: [String: Any], fallback: String, limitText: String? = nil) async -> String? {
        // 409 NICKNAME_REQUIRED → 닉네임 확정 창, 정하면 같은 글을 다시 보낸다(NicknamePrompt.swift)
        let r = await NicknameGate.send({ await GroupApi.post("/api/group/comments", body) })
        switch r {
        case .ok: return nil
        case .http(let status, _): return GroupApi.message(r, status == 429 && limitText != nil ? limitText! : fallback)
        case .network: return "연결이 끊겼어요. 잠시 후 다시 시도해 주세요."
        }
    }

    func react(_ commentId: String, kind: String) async -> Bool {
        GroupApi.isOk(await GroupApi.post("/api/group/comments/react", ["commentId": commentId, "kind": kind]))
    }

    func setGoal(bookId: Int, chapter: Int) async -> String? {
        let r = await GroupApi.post("/api/group/goal", ["bookId": bookId, "chapter": chapter])
        switch r {
        case .ok: return nil
        case .http: return GroupApi.message(r, "목표 장을 정하지 못했어요")
        case .network: return "연결이 끊겨 목표 장을 정하지 못했어요."
        }
    }

    func chapter(bookId: Int, chapter: Int) async -> [Verse]? {
        GroupApi.decode(Chapter.self, await ApiClient.shared.get("/api/bible/\(bookId)/\(chapter)"))?.verses
    }

    func qt() async -> GroupQtView? { GroupApi.decode(GroupQtView.self, await GroupApi.get("/api/group/qt")) }

    func qtAnswer(_ content: String) async -> String? {
        let r = await NicknameGate.send({ await GroupApi.post("/api/group/qt/answer", ["content": content]) })
        switch r {
        case .ok: return nil
        case .http(let status, _): return GroupApi.message(r, status == 429 ? "오늘은 더 쓸 수 없어요. 내일 다시 나눠 주세요" : "응답을 남기지 못했어요")
        case .network: return "연결이 끊겼어요. 잠시 후 다시 시도해 주세요."
        }
    }
}

/// 내 글 고치기·내리기 — 성공 nil(웹 EditMine·HideMine)
enum GroupMineApi {
    static func edit(_ id: String, _ content: String) async -> String? {
        let r = await GroupApi.patch("/api/group/comments", ["id": id, "content": content])
        switch r {
        case .ok: return nil
        case .http: return GroupApi.message(r, "고치지 못했어요. 잠시 후 다시 시도해 주세요.")
        case .network: return "연결을 확인한 뒤 다시 시도해 주세요."
        }
    }

    static func hide(_ id: String) async -> String? {
        let r = await GroupApi.delete("/api/group/comments?id=" + GroupApi.enc(id))
        switch r {
        case .ok: return nil
        case .http:
            switch GroupApi.code(r) {
            case "NOT_FOUND": return "우리 조의 글이 아니에요."
            case "NOT_MINE": return "내가 쓴 글만 내릴 수 있어요."
            case "NO_GROUP": return "모임에 속해 있어야 내릴 수 있어요."
            default: return GroupApi.message(r, "내리지 못했어요. 잠시 후 다시 시도해 주세요.")
            }
        case .network: return "연결을 확인한 뒤 다시 시도해 주세요."
        }
    }
}

// MARK: 화면

/// 모임 화면 위쪽 — 이번 주 말씀 계획 + 이번 주 모임 + 큐티·토론·기도 접힘
struct GroupWeeklySection: View {
    let role: String
    let goal: GroupGoalProgress?
    let memberCount: Int
    /// 「이번 주 모임」 바로 아래·「큐티 나눔」 위에 놓을 칸 — 공유 게시판(12-10 사용자)
    var afterMeeting: AnyView? = nil
    @StateObject private var model = GroupWeeklyModel()
    @State private var qtOpen = false
    @State private var discussionOpen = false
    @State private var prayerOpen = false
    @Environment(\.groupPush) private var push

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            GroupWeeklyPlanCard(model: model, openQt: { qtOpen = true })
            GroupMeetingCard(model: model, role: role)
            if let afterMeeting { afterMeeting }
            GroupFold(title: "📖 큐티 나눔", hint: "이번 주 목표 장 본문에 응답을 남겨요", open: $qtOpen, board: "qt") {
                GroupQtSection(model: model, role: role) { Task { await model.loadComments() } }.bqSwitchNote("groupPosts")
            }
            GroupFold(title: "💬 구절 토론", hint: "궁금한 구절을 묻고 답해요", open: $discussionOpen, board: "discussion") {
                GroupDiscussionSection(model: model, role: role).bqSwitchNote("groupPosts")
            }
            GroupFold(title: "🙏 기도 제목", hint: "우리 모임 사람만 볼 수 있어요", open: $prayerOpen, board: "prayer") {
                GroupPrayerSection(model: model, memberCount: memberCount).bqSwitchNote("groupPosts")
            }
        }
        .task(id: "\(goal?.bookId ?? 0):\(goal?.chapter ?? 0)") { await model.loadAll() }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willEnterForegroundNotification)) { _ in
            Task { await model.loadMeeting(); await model.loadComments() }
        }
    }
}

struct GroupWeeklyPlanCard: View {
    @ObservedObject var model: GroupWeeklyModel
    let openQt: () -> Void
    @State private var editing = false
    @Environment(\.groupPush) private var push

    var body: some View {
        if let view = model.plan {
            VStack(alignment: .leading, spacing: 8) {
                GroupCardTitle(text: "이번 주 말씀 계획")
                if let plan = view.snapshot {
                    Text(plan.title ?? "").font(.body.bold()).foregroundStyle(Bq.title)
                    Text("\(plan.goal.bookName ?? "") \(plan.goal.chapter)장 · 계획 \((plan.revision ?? 0) + 1)").font(.subheadline).foregroundStyle(Bq.muted)
                    ForEach(Array((plan.questions ?? []).enumerated()), id: \.offset) { i, q in
                        Text("\(i + 1). \(q.question)").foregroundStyle(Bq.body)
                    }
                    FlowLayout(spacing: 8) {
                        smallButton("함께 읽기") { push(.chapter(bookId: plan.goal.bookId, chapter: plan.goal.chapter)) }
                        smallButton(bqCopy("무료 QT 답변"), action: openQt)
                        ForEach(plan.recitationVerseIds ?? [], id: \.self) { id in
                            smallButton("암송 \(plan.verses?.first(where: { $0.id == id })?.verse.description ?? "")절") { push(.quiz(verseId: id, recite: true, from: "weekly-plan")) }
                        }
                    }
                    if view.canEdit == true {
                        GroupLink(editing ? "편집 닫기" : "이번 주 계획 편집") { editing.toggle() }
                    } else {
                        Text(view.leaderNeedsSubscription == true ? groupWeeklyPlanLeaderSubscribe : bqCopy("함께 읽기와 QT 답변은 무료예요. 계획 편집은 구독 중인 리더가 할 수 있어요."))
                            .font(.subheadline).foregroundStyle(Bq.muted)
                        if view.leaderNeedsSubscription == true { SubscribeCta(from: "weekly-plan") }
                    }
                    if editing && view.canEdit == true {
                        GroupPlanEditor(model: model, plan: plan) { editing = false }
                            .id("\(plan.goalId):\(plan.revision ?? 0):\(model.planEditorEpoch)")
                    }
                } else {
                    Text(view.leaderNeedsSubscription == true ? groupWeeklyPlanLeaderSubscribe
                         : view.canEdit == true ? "먼저 기존 주간 목표 장을 정해 주세요." : "리더가 이번 주 목표 장을 정하면 여기에 계획이 열려요.")
                        .foregroundStyle(Bq.muted)
                    if view.leaderNeedsSubscription == true { SubscribeCta(from: "weekly-plan") }
                }
                if let n = model.planNote { Text(n).font(.subheadline).foregroundStyle(Bq.body) }
            }
            // 확정안 — 계획이 아직 없으면 「곧 열릴 자리」 점선 카드
            .bqDashedCard(view.snapshot == nil)
        } else if let n = model.planNote {
            GroupNote(text: n)
        }
    }

    private func smallButton(_ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label).font(.callout).foregroundStyle(Bq.accentStrong).padding(.horizontal, 12).frame(minHeight: 40)
                .overlay(Capsule().stroke(Bq.line, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }
}

struct GroupPlanEditor: View {
    @ObservedObject var model: GroupWeeklyModel
    let plan: GroupPlanSnapshot
    let done: () -> Void
    @State private var title: String
    @State private var questions: [String]
    @State private var selected: [Int]

    init(model: GroupWeeklyModel, plan: GroupPlanSnapshot, done: @escaping () -> Void) {
        self.model = model
        self.plan = plan
        self.done = done
        _title = State(initialValue: plan.title ?? "")
        _questions = State(initialValue: (plan.questions ?? []).map(\.question))
        _selected = State(initialValue: plan.recitationVerseIds ?? [])
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField("계획 제목", text: $title).textFieldStyle(.roundedBorder).groupLimit($title, 80)
            ForEach(questions.indices, id: \.self) { i in
                TextField("나눔 질문 \(i + 1)", text: Binding(get: { questions[i] }, set: { questions[i] = String($0.prefix(200)) }), axis: .vertical)
                    .textFieldStyle(.roundedBorder)
            }
            Text("함께 암송할 구절 (1~7개)").font(.body.bold())
            ScrollView {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(plan.verses ?? []) { v in
                        let on = selected.contains(v.id)
                        Button {
                            if on { selected.removeAll { $0 == v.id } } else { selected.append(v.id) }
                        } label: {
                            HStack(alignment: .top, spacing: 8) {
                                Image(systemName: on ? "checkmark.square.fill" : "square").foregroundStyle(Bq.accent)
                                Text("\(v.verse)절 · \(v.text ?? "")").font(.subheadline).foregroundStyle(Bq.body).multilineTextAlignment(.leading)
                            }
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        }
                        .buttonStyle(.plain)
                        .accessibilityValue(on ? "선택됨" : "선택 안 됨")
                    }
                }
            }
            .frame(maxHeight: 260)
            Text("저장하면 모임 구성원에게 공개돼요. 오늘 이미 열린 QT와 진행 중 모임은 바뀌지 않아요.").font(.subheadline).foregroundStyle(Bq.muted)
            Button(model.busy ? "저장 중…" : "계획 저장·공개") {
                Task { if await model.savePlan(base: plan, title: title, questions: questions, verseIds: selected) { done() } }
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(model.busy || selected.isEmpty || selected.count > 7)
            Button("저장된 계획 다시 불러오기") { Task { await model.loadPlan(resetEditor: true) } }
                .buttonStyle(SecondaryButtonStyle())
                .disabled(model.busy)
        }
    }
}

/// 이번 주 모임의 세 순서 — 번호 원 색은 잎·블러시·라일락 옅은 면(확정안 모임 탭)
enum GroupWeekOrder {
    struct Step {
        let label: String
        let tone: BqTone
    }
    static let all: [Step] = [Step(label: "큐티 응답", tone: .word), Step(label: "구절 토론", tone: .bloom), Step(label: "기도 제목", tone: .lilac)]
}

struct GroupMeetingCard: View {
    @ObservedObject var model: GroupWeeklyModel
    let role: String
    @Environment(\.groupPush) private var push

    var body: some View {
        let view = model.meeting
        let session = view?.session
        let notice = model.savedNotice ?? ((view?.scheduleNotice ?? "").isEmpty ? nil : view?.scheduleNotice)
        VStack(alignment: .leading, spacing: 8) {
            Text("이번 주 모임").font(Bq.display(19, relativeTo: .headline)).bold().foregroundStyle(Bq.title).accessibilityAddTraits(.isHeader)
            // 확정안 — 모임 순서를 번호 원 세 개로(아래 문장의 세 순서 그대로)
            HStack(alignment: .top, spacing: 8) {
                ForEach(Array(GroupWeekOrder.all.enumerated()), id: \.offset) { i, step in
                    VStack(spacing: 6) {
                        Text("\(i + 1)").font(.callout.weight(.bold)).foregroundStyle(step.tone.ink)
                            .frame(width: 32, height: 32)
                            .background(step.tone.fill, in: Circle())
                        Text(step.label).font(.footnote.weight(.semibold)).foregroundStyle(Bq.body)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .padding(.vertical, 4)
            .accessibilityElement(children: .combine)
            Text(bqCopy("큐티 응답·구절 토론·기도 제목은 누구나 무료예요. 모임 시간에는 순서를 따라가요.")).foregroundStyle(Bq.muted)
            if let session {
                Text("지금 모임 진행 중 · \(session.stepLabel ?? "")").font(.body.bold())
                Button(role == "leader" ? "모임 진행하기" : "모임 시간 따라가기") { push(.meeting) }.buttonStyle(PrimaryButtonStyle())
            } else if role == "leader" {
                Button(model.busy ? "시작하는 중…" : "모임 시작") { Task { await model.start { push(.meeting) } } }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(model.busy || !model.meetingLoaded)
                if let notice { Text(notice).foregroundStyle(Bq.muted) }
                if view?.schedule == nil && model.meetingLoaded { GroupScheduleForm(model: model) }
                if view?.goal == nil && model.meetingLoaded {
                    Text("이번 주 목표 장을 정하면 함께 읽기·큐티가 열려요. 아래 「📖 이번 주 목표 장 정하기」에서 정해요.").foregroundStyle(Bq.muted)
                }
                if let last = view?.last, let s = last.summary {
                    Text("지난 모임 \(GroupDate.monthDay(last.startedAt ?? "")) · 참석 \(s.attended ?? 0)명 · 큐티 \(s.qtAnswers ?? 0) · 토론 답 \(s.discussionAnswers ?? 0) · 기도 \(s.prayers ?? 0)")
                        .font(.subheadline).foregroundStyle(Bq.muted)
                }
            } else {
                Text("리더가 모임을 시작하면 여기에 ‘모임 시간 따라가기’ 단추가 생겨요.").font(.subheadline).foregroundStyle(Bq.muted)
                if let notice { Text(notice).font(.subheadline).foregroundStyle(Bq.muted) }
                if let last = view?.last, let s = last.summary {
                    Text("지난 모임 \(GroupDate.monthDay(last.startedAt ?? "")) · 참석 \(s.attended ?? 0)명").font(.subheadline).foregroundStyle(Bq.muted)
                }
            }
            if model.meetingFailed {
                HStack {
                    Text("모임 상태를 불러오지 못했어요.").font(.subheadline)
                    Button("다시 시도") { Task { await model.loadMeeting() } }.font(.subheadline.bold())
                }
            }
            if let n = model.meetingNote { GroupNote(text: n) }
        }
        .bqCard()
        if let snap = session?.planSnapshot {
            GroupOwnFold(title: "진행 중 모임의 말씀·질문", hint: "모임을 시작할 때 정한 내용이에요. 주간 계획을 고쳐도 이 모임에서는 유지돼요.") {
                Text(snap.title ?? "").font(.body.bold())
                ForEach(Array((snap.questions ?? []).enumerated()), id: \.offset) { _, q in Text("• \(q.question)") }
                ForEach(snap.verses ?? []) { v in Text("\(v.verse)절 \(v.text ?? "")").font(Bq.display(16, relativeTo: .body)) }
            }
        }
    }
}

struct GroupScheduleForm: View {
    @ObservedObject var model: GroupWeeklyModel
    @State private var weekday = 3
    @State private var time = GroupScheduleForm.date(hour: 5, minute: 0)
    @State private var rep = "weekly"

    static func date(hour: Int, minute: Int) -> Date {
        GroupMeetingClock.calendar.date(bySettingHour: hour, minute: minute, second: 0, of: Date()) ?? Date()
    }

    private var hhmm: String {
        let c = GroupMeetingClock.calendar.dateComponents([.hour, .minute], from: time)
        return String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Picker("모임 요일", selection: $weekday) {
                    ForEach(0..<7, id: \.self) { i in Text("\(GroupMeetingClock.weekdayLabels[i])요일").tag(i) }
                }
                .pickerStyle(.menu)
                DatePicker("모임 시각", selection: $time, displayedComponents: .hourAndMinute)
                    .labelsHidden()
                    .environment(\.timeZone, GroupMeetingClock.kst)
            }
            HStack(spacing: 8) {
                Picker("모임 주기", selection: $rep) {
                    ForEach(GroupMeetingClock.repeats, id: \.0) { item in Text(item.1).tag(item.0) }
                }
                .pickerStyle(.menu)
                Button("저장") { Task { await model.saveSchedule(GroupMeetingClock.scheduleOf(weekday: weekday, time: hhmm, repeat: rep)) } }
                    .padding(.horizontal, 14).frame(minHeight: 44)
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(Bq.line, lineWidth: 1))
                    .disabled(model.busy)
            }
            // 고르는 중에도 다음 모임을 되읽어 준다(H04)
            Text(GroupMeetingClock.preview(GroupMeetingClock.scheduleOf(weekday: weekday, time: hhmm, repeat: rep))).font(.subheadline).foregroundStyle(Bq.muted)
        }
    }
}

struct GroupQtSection: View {
    @ObservedObject var model: GroupWeeklyModel
    let role: String
    let onChanged: () -> Void
    @State private var view: GroupQtView?
    @State private var loaded = false
    @State private var content = ""
    @State private var busy = false
    @State private var note: String?
    @State private var page = 0
    @Environment(\.groupPush) private var push

    private func load() async {
        view = await model.qt()
        loaded = true
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("📖 오늘의 큐티" + (view?.range.map { " · \($0.label)" } ?? "")).font(Bq.display(18, relativeTo: .headline)).bold()
            if !loaded {
                Text("불러오는 중…")
            } else if let v = view {
                if let goal = v.goal, let range = v.range {
                    loadedBody(v, goal: goal, range: range)
                } else {
                    Text(v.error ?? bqCopy("이번 주 목표 장이 아직 없어요."))
                    Text(role == "leader" ? "아래 「📖 이번 주 목표 장 정하기」에서 정하면 매일 구간이 열려요." : "리더가 목표 장을 정하면 매일 구간이 열려요.")
                        .font(.subheadline).foregroundStyle(Bq.muted)
                }
            } else {
                Text("큐티를 불러오지 못했어요.")
                Button("다시 시도") { Task { await load() } }
            }
        }
        .task { await load() }
    }

    @ViewBuilder
    private func loadedBody(_ v: GroupQtView, goal: GroupQtGoal, range: GroupQtRange) -> some View {
        if let cy = v.cycle {
            Text("이 구간은 한국 시간 자정에 바뀌어요 — 다음 구간은 \(GroupDate.label(cy.nextRangeAt))에 열려요. " + (cy.nextRange.map { "내일은 \($0.label) 구간이에요." } ?? "다음 주 목표 장은 리더가 정해요."))
                .font(.subheadline).foregroundStyle(Bq.muted)
        }
        ForEach(v.verses ?? []) { verse in
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(verse.label).bold().fixedSize().frame(minWidth: 28, alignment: .leading)
                Text(verse.text).font(Bq.display(16, relativeTo: .body)).foregroundStyle(Bq.body)
            }
        }
        Divider()
        ForEach(Array((v.questions ?? []).enumerated()), id: \.offset) { _, q in Text("\(q.label ?? "") \(q.question)") }
        Divider()
        if let mine = v.mine {
            GroupPanel {
                Text("내 응답 · 오늘은 한 번만 남길 수 있어요").font(.subheadline).foregroundStyle(Bq.muted)
                Text(mine.content)
            }
        } else {
            Text("내 응답 · 하루 한 번, \(GroupLimits.commentMax)자까지").font(.body.bold())
            TextField("눈에 띈 것, 보이는 하나님, 오늘의 실천 한 가지", text: $content, axis: .vertical)
                .lineLimit(2...6).textFieldStyle(.roundedBorder).disabled(busy).groupLimit($content, GroupLimits.commentMax)
            HStack {
                Text("\(content.count)/\(GroupLimits.commentMax)").font(.subheadline).foregroundStyle(Bq.muted)
                Spacer()
                Button(busy ? "남기는 중…" : "응답 남기기") {
                    busy = true
                    note = nil
                    Task {
                        if let err = await model.qtAnswer(content) { note = err } else {
                            content = ""
                            note = "응답을 남겼어요 🌿"
                            await load()
                            onChanged()
                        }
                        busy = false
                    }
                }
                .buttonStyle(.borderedProminent).tint(Bq.accent)
                .disabled(busy || content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        if let note { GroupNote(text: note) }
        Divider()
        let answers = v.answers ?? []
        Text("조원 응답 · 전체 \(answers.count)").font(.body.bold())
        if answers.isEmpty {
            Text(bqCopy("아직 응답이 없어요. 첫 응답을 남겨 보세요.")).font(.subheadline).foregroundStyle(Bq.muted)
        } else {
            let per = 5 // 12-10 사용자: 모임 게시판은 모두 5개씩
            let pages = max(1, (answers.count + per - 1) / per)
            let pg = min(max(page, 0), pages - 1)
            ForEach(Array(answers.dropFirst(pg * per).prefix(per))) { a in
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(a.author)\(a.mine == true ? " (나)" : "")  \(a.content)")
                    GroupPostTime(iso: a.createdAt)
                }
            }
            GroupPager(page: pg, pageCount: pages, label: "큐티 응답", total: answers.count) { page = $0 }
        }
        GroupLink("\(goal.bookName) \(goal.chapter)장 전체 읽기") { push(.chapter(bookId: range.bookId, chapter: range.chapter)) }
    }
}

private let groupQuestionChips = ["이 절에서 하나님은 어떤 분으로 보이나요", "이 말씀이 이번 주 내 삶의 어디를 건드리나요", "이 절에서 이해되지 않는 것은 무엇인가요"]

/// 구절 토론 열기의 절 목록 — 어느 장 것인지
enum GroupDiscussionRules {
    static func chapterKey(bookId: Int, chapter: Int) -> String { "\(bookId):\(chapter)" }
}

struct GroupDiscussionSection: View {
    @ObservedObject var model: GroupWeeklyModel
    let role: String
    @State private var opening = false
    @State private var verses: [Verse]?
    @State private var verseId: Int?
    /// verses 를 받은 장(「책:장」) — 목표 장이 바뀌었는지 가른다
    @State private var versesKey: String?
    @State private var question = ""
    @State private var busy = false
    @State private var note: String?
    @State private var answering: String?
    @State private var answer = ""
    @State private var books: [BookPublic] = []
    @State private var goalBook = 1
    @State private var goalChapter = "1"

    /// 토론마다 넘겨 본 답 쪽 — 없으면 목록에 실려 온 첫 쪽(5개)
    @State private var answerPages: [String: GroupAnswersPage] = [:]
    private var list: GroupBoardList? { model.discussions }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("💬 구절 토론 · 전체 \(list?.total ?? 0)").font(Bq.display(18, relativeTo: .headline)).bold()
                Spacer()
                if role == "leader" {
                    Button(opening ? "닫기" : "토론 열기") { opening.toggle(); note = nil }
                        .buttonStyle(.bordered).tint(Bq.accent)
                }
            }
            if role == "leader" && opening { opener }
            if let note { GroupNote(text: note) }
            if list != nil && list?.total == 0 {
                Text(role == "leader" ? bqCopy("아직 연 토론이 없어요. 위 ‘토론 열기’를 누르면 이번 주 목표 장의 절을 골라 바로 열 수 있어요. 성경 읽기 화면에서 절을 눌러 여는 방법도 있어요.") : "리더가 토론을 열면 여기에 보여요.")
                    .font(.subheadline).foregroundStyle(Bq.muted)
            }
            // 서버 쪽(5개)이 곧 화면 쪽이다(12-10 사용자: 모임 게시판은 모두 5개씩)
            ForEach(list?.comments ?? []) { d in item(d) }
            GroupPager(page: list?.page ?? 0, pageCount: list?.pageCount ?? 1, label: "구절 토론", total: list?.total ?? 0) { p in
                answerPages = [:]
                Task { await model.loadBoard("discussion", page: p) }
            }
        }
        .task(id: "\(opening):\(model.meeting?.goal?.bookId ?? 0):\(model.meeting?.goal?.chapter ?? 0)") { await prepareOpener() }
    }

    private func prepareOpener() async {
        guard opening else { return }
        if let goal = model.meeting?.goal {
            // 목표 장이 바뀌면 예전 장의 절·고른 절을 버리고 다시 받는다(R2 P2-4)
            let key = GroupDiscussionRules.chapterKey(bookId: goal.bookId, chapter: goal.chapter)
            if verses == nil || versesKey != key {
                verses = nil
                verseId = nil
                let list = await model.chapter(bookId: goal.bookId, chapter: goal.chapter) ?? []
                guard model.meeting?.goal.map({ GroupDiscussionRules.chapterKey(bookId: $0.bookId, chapter: $0.chapter) }) == key else { return }
                verses = list
                versesKey = key
                verseId = list.first?.id
            }
        } else if books.isEmpty {
            books = await GroupApi.books()
        }
    }

    @ViewBuilder private var opener: some View {
        GroupPanel {
            if model.meeting?.goal == nil {
                Text(bqCopy("토론은 이번 주 목표 장의 절로 열어요. 아직 안 정했으면 여기서 바로 정하세요.")).font(.subheadline)
                HStack(spacing: 8) {
                    Picker("목표 책", selection: $goalBook) { ForEach(books) { Text($0.nameKr).tag($0.id) } }
                        .pickerStyle(.menu).disabled(books.isEmpty || busy)
                    TextField("장", text: $goalChapter).keyboardType(.numberPad).textFieldStyle(.roundedBorder).frame(width: 64)
                        .accessibilityLabel("목표 장")
                    Button(busy ? "정하는 중…" : "정하기") {
                        guard let ch = Int(goalChapter) else { return }
                        busy = true
                        note = nil
                        Task {
                            note = await model.setGoal(bookId: goalBook, chapter: ch)
                            if note == nil { await model.loadMeeting() }
                            busy = false
                        }
                    }
                    .disabled(busy || books.isEmpty || (Int(goalChapter) ?? 0) <= 0)
                }
                if books.isEmpty { Text("책 목록을 불러오는 중…").font(.subheadline) }
            } else if let vs = verses {
                Text("토론할 절").font(.body.bold())
                Picker("토론할 절", selection: $verseId) {
                    ForEach(vs) { v in Text("\(v.label ?? "\(v.verse)")절 · \(clip(v.text))").tag(Optional(v.id)) }
                }
                .pickerStyle(.menu)
                Text("리더의 질문 · \(GroupLimits.commentMax)자까지").font(.body.bold())
                FlowLayout(spacing: 8) {
                    ForEach(groupQuestionChips, id: \.self) { q in
                        Button(q) { question = q }.font(.footnote).buttonStyle(.bordered).tint(Bq.accent)
                    }
                }
                TextField("예: 이 절에서 하나님은 어떤 분으로 보이나요", text: $question, axis: .vertical)
                    .textFieldStyle(.roundedBorder).disabled(busy).groupLimit($question, GroupLimits.commentMax)
                Text("🔒 이 모임 사람만 봐요 · 밖에서는 보이지 않아요. 답은 조원 누구나 남길 수 있어요.").font(.subheadline).foregroundStyle(Bq.muted)
                HStack {
                    Text("\(question.count)/\(GroupLimits.commentMax)").font(.subheadline)
                    Spacer()
                    Button(busy ? "여는 중…" : "이 절로 토론 열기") {
                        guard let id = verseId else { return }
                        busy = true
                        note = nil
                        Task {
                            if let err = await model.post(["kind": "discussion", "verseId": id, "content": question], fallback: "토론을 열지 못했어요") { note = err } else {
                                question = ""
                                opening = false
                                note = "토론을 열었어요. 조원이 답을 남길 수 있어요."
                                answerPages = [:]
                                await model.reloadBoard("discussion")
                            }
                            busy = false
                        }
                    }
                    .buttonStyle(.borderedProminent).tint(Bq.accent)
                    .disabled(busy || verseId == nil || question.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            } else {
                Text("절을 불러오는 중…").font(.subheadline)
            }
        }
    }

    private func clip(_ s: String) -> String { s.count > 28 ? String(s.prefix(28)) + "…" : s }

    private func loadAnswers(_ commentId: String, page: Int) async {
        if let a = await model.answers(commentId, page: page) { answerPages[commentId] = a }
        else { note = "답을 더 불러오지 못했어요. 잠시 후 다시 시도해 주세요." }
    }

    private func item(_ d: GroupComment) -> some View {
        GroupPanel {
            Text("\(d.reference ?? "") · \(d.author ?? "")").font(.subheadline).foregroundStyle(Bq.muted)
            GroupPostTime(iso: d.createdAt)
            Text(d.content).bold()
            let shown = answerPages[d.id] ?? GroupAnswersPage(answers: d.answers, page: d.answersMeta?.page, pageCount: d.answersMeta?.pageCount, total: d.answersMeta?.total)
            ForEach(shown.answers ?? []) { a in
                VStack(alignment: .leading, spacing: 0) {
                    Text("│ \(a.author)  \(a.content)")
                    GroupPostTime(iso: a.createdAt).padding(.leading, 10)
                }
            }
            // 답이 5개를 넘으면 이 자리에서 넘긴다 — 예전엔 「나머지는 나눔 목록에서」였는데 나눔 칸은 이제 나눔·질문만 보인다(12-11)
            if (shown.pageCount ?? 1) > 1 {
                if answerPages[d.id] != nil {
                    GroupPager(page: shown.page ?? 0, pageCount: shown.pageCount ?? 1, label: "답") { p in Task { await loadAnswers(d.id, page: p) } }
                } else {
                    GroupLink("답 \(shown.total ?? 0)개 중 나머지 보기") { Task { await loadAnswers(d.id, page: 1) } }
                }
            }
            if answering == d.id {
                HStack(spacing: 8) {
                    TextField("한 줄로 답해주세요", text: $answer).textFieldStyle(.roundedBorder).disabled(busy)
                        .groupLimit($answer, GroupLimits.commentMax).accessibilityLabel("이 토론에 답하기")
                    Button("답 남기기") {
                        busy = true
                        note = nil
                        Task {
                            if let err = await model.post(["kind": "answer", "parentId": d.id, "content": answer], fallback: "답을 남기지 못했어요") { note = err } else {
                                answer = ""
                                answering = nil
                                answerPages[d.id] = nil
                                await model.reloadBoard("discussion")
                            }
                            busy = false
                        }
                    }
                    .disabled(busy || answer.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            } else {
                GroupLink("답하기") { answering = d.id; answer = "" }
            }
        }
    }
}

struct GroupPrayerSection: View {
    @ObservedObject var model: GroupWeeklyModel
    let memberCount: Int
    @State private var content = ""
    @State private var busy = false
    @State private var note: String?

    private var list: GroupBoardList? { model.prayers }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("🙏 기도 제목 · 전체 \(list?.total ?? 0)").font(Bq.display(18, relativeTo: .headline)).bold()
            TextField("함께 기도할 제목을 한 줄로", text: $content).textFieldStyle(.roundedBorder).disabled(busy)
                .groupLimit($content, GroupLimits.commentMax).accessibilityLabel("기도 제목")
            Text("🔒 \(memberCount > 0 ? "이 모임 \(memberCount)명만 봐요" : "이 모임 사람만 봐요") · 밖에서는 보이지 않아요. 남긴 뒤에도 내리기로 가릴 수 있어요.")
                .font(.subheadline).foregroundStyle(Bq.muted)
            HStack {
                Text("\(content.count)/\(GroupLimits.commentMax) · 하루 \(GroupLimits.prayerDailyLimit)건").font(.subheadline).foregroundStyle(Bq.muted)
                Spacer()
                Button(busy ? "남기는 중…" : "기도 제목 남기기") {
                    busy = true
                    note = nil
                    Task {
                        if let err = await model.post(["kind": "prayer", "content": content], fallback: "기도 제목을 남기지 못했어요",
                                                      limitText: "오늘은 더 쓸 수 없어요. 기도 제목은 하루 \(GroupLimits.prayerDailyLimit)건까지예요") { note = err } else {
                            content = ""
                            note = "기도 제목을 남겼어요 🙏"
                            await model.reloadBoard("prayer")
                        }
                        busy = false
                    }
                }
                .buttonStyle(.borderedProminent).tint(Bq.accent)
                .disabled(busy || content.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            if let note { GroupNote(text: note) }
            if list != nil && list?.total == 0 {
                Text(bqCopy("아직 기도 제목이 없어요. 첫 제목을 남겨 보세요.")).font(.subheadline).foregroundStyle(Bq.muted)
            } else {
                // 서버 쪽(5개)이 곧 화면 쪽 — 지난달 제목도 쪽을 넘겨 닿는다(12-11)
                ForEach(list?.comments ?? []) { p in row(p) }
                GroupPager(page: list?.page ?? 0, pageCount: list?.pageCount ?? 1, label: "기도 제목", total: list?.total ?? 0) { p in
                    Task { await model.loadBoard("prayer", page: p) }
                }
            }
        }
    }

    private func row(_ p: GroupComment) -> some View {
        let count = p.reactions?["pray"] ?? 0
        let mine = p.myReaction == "pray"
        return GroupPanel {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text((p.author ?? "") + (p.mine == true ? " (나)" : "")).font(.subheadline).foregroundStyle(Bq.muted)
                    GroupPostTime(iso: p.createdAt)
                    Text(p.content + (p.editedAt != nil ? " (수정함)" : ""))
                    if p.mine == true {
                        GroupMineActions(id: p.id, content: p.content) { Task { await model.reloadBoard("prayer") } }
                    }
                }
                Spacer()
                Button("🙏 \(count)") {
                    busy = true
                    Task {
                        if await model.react(p.id, kind: "pray") { await model.reloadBoard("prayer") } else { note = "반응을 저장하지 못했어요. 잠시 후 다시 시도해 주세요." }
                        busy = false
                    }
                }
                .buttonStyle(.bordered).tint(mine ? Bq.accentStrong : Bq.muted)
                .disabled(busy)
                .accessibilityLabel("함께 기도했어요 \(count)명")
                .accessibilityValue(mine ? "눌림" : "안 눌림")
            }
        }
    }
}

/// 내가 쓴 글 — 고치기·내리기(웹 EditMine·HideMine)
struct GroupMineActions: View {
    let id: String
    let content: String
    let reload: () -> Void
    @State private var mode: String?
    @State private var text = ""
    @State private var busy = false
    @State private var note: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            switch mode {
            case "edit"?:
                TextField("글 고치기", text: $text, axis: .vertical).lineLimit(3...6).textFieldStyle(.roundedBorder)
                    .groupLimit($text, GroupLimits.commentMax)
                Text("\(text.trimmingCharacters(in: .whitespacesAndNewlines).count)/\(GroupLimits.commentMax) · 고치면 글에 「(수정함)」이 붙어요.")
                    .font(.subheadline).foregroundStyle(Bq.muted)
                HStack(spacing: 8) {
                    Button(busy ? "고치는 중…" : "고치기") {
                        let next = text.trimmingCharacters(in: .whitespacesAndNewlines)
                        if next.isEmpty || next == content.trimmingCharacters(in: .whitespacesAndNewlines) { mode = nil; return }
                        busy = true
                        note = nil
                        Task {
                            if let err = await GroupMineApi.edit(id, next) { note = err } else { mode = nil; reload() }
                            busy = false
                        }
                    }
                    .buttonStyle(.bordered).disabled(busy || text.trimmingCharacters(in: .whitespaces).isEmpty)
                    Button("그대로 둘게요") { mode = nil; text = content; note = nil }.buttonStyle(.bordered).disabled(busy)
                }
            case "hide"?:
                Text("내리면 다른 사람에게 보이지 않아요. 달린 답글은 남아요.").font(.subheadline).foregroundStyle(Bq.muted)
                HStack(spacing: 8) {
                    Button(busy ? "내리는 중…" : "내리기") {
                        busy = true
                        note = nil
                        Task {
                            if let err = await GroupMineApi.hide(id) { note = err } else { mode = nil; reload() }
                            busy = false
                        }
                    }
                    .buttonStyle(.bordered).disabled(busy)
                    Button("그대로 둘게요") { mode = nil }.buttonStyle(.bordered).disabled(busy)
                }
            default:
                HStack(spacing: 16) {
                    GroupLink("고치기") { text = content; mode = "edit" }
                    GroupLink("내리기") { mode = "hide" }
                }
            }
            if let note { Text(note).foregroundStyle(Bq.bad) }
        }
    }
}
