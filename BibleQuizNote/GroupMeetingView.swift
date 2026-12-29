import SwiftUI

// 모임 시간(/group/meeting) — 안드로이드 GroupMeetingScreen.kt. 리더는 진행(웹 MeetingConsole), 조원은 따라가기(MeetingFollow, 3초마다 새로 읽기).
// 서버 GET /api/group/meeting 이 역할을 준다. 큐티·토론·기도 단계는 모임 화면과 같은 조각(GroupWeekly.swift)을 쓴다.

enum GroupMeetingSteps {
    static let order = ["attend", "read", "qt", "discussion", "prayer", "done"]
    static let attendCodeLength = 4
    static let followPollMs = 3000

    /// 모임 상태 읽기 실패가 일시적인가(연결 끊김·5xx) — 그렇다면 지난 상태를 두고 실패 표시만 한다(R2 P1-1, 안드로이드 MeetingSteps.keepOnFailure)
    static func keepOnFailure(_ r: ApiResult) -> Bool {
        switch r {
        case .network: return true
        case .http(let status, _): return status >= 500
        case .ok: return false
        }
    }
    /// 목표 장이 없을 때 진행 화면 한 줄·단추 — 안드로이드 GroupMeetingScreen Console 과 글자 그대로
    static let noGoalLine = "이번 주 목표 장이 없으면 함께 읽기·큐티 단계가 비어요."
    static let setGoalLink = "목표 장 정하기"

    static func next(_ step: String) -> String? {
        guard let i = order.firstIndex(of: step), i < order.count - 1 else { return nil }
        return order[i + 1]
    }

    /// 순서 막대의 칸 상태 — 지난 칸 done, 지금 current, 남은 칸 todo
    static func state(_ index: Int, current: String?) -> String {
        let idx = current.flatMap { order.firstIndex(of: $0) } ?? -1
        return index < idx ? "done" : index == idx ? "current" : "todo"
    }

    static func notifyNote(_ r: GroupNotifyReply) -> String {
        "조원에게 알렸어요 · 보냄 \(r.sent ?? 0)명" + ((r.noPush ?? 0) > 0 ? " · 알림을 켜지 않은 \(r.noPush ?? 0)명은 참석 코드를 직접 알려 주세요" : "")
    }
}

/// 모임 시간 화면의 동작 — 성공이면 결과, 실패면 문장
private func groupMeetingAct(_ body: [String: Any], fallback: String) async -> (ApiResult?, String?) {
    let r = await GroupApi.post("/api/group/meeting", body)
    switch r {
    case .ok: return (r, nil)
    case .http: return (nil, GroupApi.message(r, fallback))
    case .network: return (nil, "연결이 끊겼어요. 잠시 후 다시 시도해 주세요.")
    }
}

struct GroupMeetingView: View {
    @StateObject private var c = GroupWeeklyModel()
    @State private var books: [BookPublic] = []
    @State private var noGroup = false
    @State private var notLoggedIn = false
    @State private var visible = false
    /// 앱이 활성일 때만 따라가기 폴링을 돌린다 — 홈 화면·잠금이면 멈추고, 돌아오면 willEnterForeground 가 바로 한 번 읽는다(2026-12-01)
    @Environment(\.scenePhase) private var phase
    @Environment(\.groupPush) private var push
    @Environment(\.groupGo) private var go
    /// 로그인하고 돌아오면(/login?next=%2Fgroup%2Fmeeting) 모임 상태를 다시 읽는다
    @ObservedObject private var auth: AuthModel = .shared
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("모임 시간").font(Bq.display(26, relativeTo: .largeTitle)).bold().foregroundStyle(Bq.title).accessibilityAddTraits(.isHeader)
                OnboardingHint("meeting.first", present: c.meetingLoaded && !noGroup)
                content
                CopyrightFooter()
            }
            .padding(16)
        }
        .background(Bq.page.ignoresSafeArea())
        .navigationTitle("모임 시간")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            visible = true
            // 책 목록을 모임 상태 뒤에 세우지 않는다 — 함께 보낸다(12-15 반응 시간)
            async let b = GroupApi.books()
            await c.loadAll()
            books = await b
        }
        .onDisappear { visible = false }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willEnterForegroundNotification)) { _ in
            Task { await c.loadMeeting(); await c.loadComments() }
        }
        // 비로그인·모임 없음은 둘 다 200 role:none — 로그인 여부는 /api/auth/me 로 가른다(웹과 같다)
        .onChange(of: auth.user?.userCode) { _ in Task { await c.loadMeeting() } }
        .task(id: "\(c.meeting?.role ?? ""):\(auth.user?.userCode ?? "")") {
            guard c.meeting?.role == "none" else { noGroup = false; return }
            let me = GroupApi.decode(MeResponse.self, await ApiClient.shared.get("/api/auth/me"))
            notLoggedIn = me?.user == nil
            if me?.user == nil {
                // 안드로이드 GroupMeetingScreen 과 같이 손님은 로그인 화면으로 — 마치면 모임 시간으로 돌아온다(/login?next=)
                if let go { go(GroupText.meetingLoginPath) }
            }
            noGroup = true
        }
        // 조원은 모임이 열려 있는 동안 3초마다 새로 읽는다 — 리더가 단계를 넘기면 따라간다. 실패하는 동안은 간격을 늘린다(O3-46)
        .task(id: following) {
            guard following else { return }
            var failures = 0
            while following && !Task.isCancelled {
                try? await Task.sleep(nanoseconds: UInt64(GroupPollBackoff.delayMs(base: GroupMeetingSteps.followPollMs, failures: failures)) * 1_000_000)
                if Task.isCancelled || !visible || phase != .active { break }
                await c.loadMeeting()
                failures = c.meetingFailed ? failures + 1 : 0
            }
        }
    }

    private var following: Bool { visible && phase == .active && c.meeting?.session != nil && c.meeting?.role == "member" }

    @ViewBuilder private var content: some View {
        if !c.meetingLoaded {
            JesusLoadingView()
        } else if noGroup {
            GroupCard {
                if notLoggedIn {
                    Text("모임 시간은 로그인한 뒤 모임에 들어가면 함께할 수 있어요.")
                } else {
                    Text(bqCopy("아직 모임이 없어요. 모임을 만들거나 리더의 초대 링크로 참여하면 모임 시간을 함께할 수 있어요."))
                }
                GroupLink("모임 만들기·참여하기") { dismiss() }
            }
        } else if let view = c.meeting {
            if view.role == "leader" { GroupMeetingConsole(c: c, view: view, books: books) }
            else if view.role == "member" { GroupMeetingFollow(c: c, view: view, books: books) }
        } else {
            GroupCard {
                Text("모임 상태를 불러오지 못했어요")
                GroupLink("다시 시도") { Task { await c.loadMeeting() } }
            }
        }
    }
}

struct GroupStepBar: View {
    let steps: [GroupMeetingStep]
    let current: String?

    var body: some View {
        FlowLayout(spacing: 6) {
            ForEach(Array(steps.enumerated()), id: \.offset) { i, s in
                let state = GroupMeetingSteps.state(i, current: current)
                Text((state == "done" ? "✓" : "\(i + 1)") + " " + s.label)
                    .font(.subheadline.bold())
                    .foregroundStyle(state == "current" ? Bq.onAccent : Bq.body)
                    .padding(.horizontal, 12).padding(.vertical, 9)
                    .background(state == "current" ? Bq.accent : state == "done" ? Bq.line : Bq.card, in: Capsule())
                    .overlay(Capsule().stroke(Bq.line, lineWidth: 1))
                    .accessibilityValue(state == "current" ? "지금 단계" : state == "done" ? "지남" : "남음")
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("모임 순서")
    }
}

struct GroupSummaryCard: View {
    let title: String
    let s: GroupMeetingSummary
    var startedAt: String?

    var body: some View {
        GroupCard {
            Text(title + (startedAt.map { " · \(GroupDate.monthDay($0))" } ?? "")).font(Bq.display(19, relativeTo: .headline)).bold()
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                ForEach([("참석", "\(s.attended ?? 0)명"), ("큐티 응답", "\(s.qtAnswers ?? 0)"), ("토론 답", "\(s.discussionAnswers ?? 0)"), ("기도 제목", "\(s.prayers ?? 0)")], id: \.0) { k, v in
                    GroupPanel {
                        Text(k).font(.subheadline).foregroundStyle(Bq.muted)
                        Text(v).bold()
                    }
                }
            }
        }
    }
}

struct GroupHistoryList: View {
    let history: [GroupMeetingHistoryItem]
    var body: some View {
        if !history.isEmpty {
            GroupCard("지난 모임 기록") {
                ForEach(history) { h in
                    HStack(alignment: .firstTextBaseline) {
                        Text(GroupDate.monthDay(h.startedAt ?? ""))
                        Spacer()
                        Text(h.summary.map { "참석 \($0.attended ?? 0) · 큐티 \($0.qtAnswers ?? 0) · 토론 \($0.discussionAnswers ?? 0) · 기도 \($0.prayers ?? 0)" } ?? "요약 없음")
                            .font(.subheadline).foregroundStyle(Bq.muted)
                    }
                }
            }
        }
    }
}

/// 단계별 내용 — 함께 읽기는 앱 성경으로, 큐티·토론·기도는 모임 화면과 같은 조각
struct GroupStepContent: View {
    let step: String
    let session: GroupMeetingSession
    let role: String
    @ObservedObject var c: GroupWeeklyModel
    let books: [BookPublic]
    @Environment(\.groupPush) private var push

    var body: some View {
        switch step {
        case "read":
            GroupCard {
                Text("이번 주 목표 장을 함께 읽어요. 절을 누르면 읽어 드려요.")
                let name = books.first { $0.id == session.bookId }?.nameKr
                Button(name.map { "\($0) \(session.chapter ?? 0)장 열기" } ?? "\(session.chapter ?? 0)장 열기") {
                    push(.chapter(bookId: session.bookId ?? 0, chapter: session.chapter ?? 0))
                }
                .buttonStyle(PrimaryButtonStyle())
            }
        case "qt": GroupCard { GroupQtSection(model: c, role: role) { Task { await c.loadComments() } }.bqSwitchNote("groupPosts") }
        case "discussion": GroupCard { GroupDiscussionSection(model: c, role: role).bqSwitchNote("groupPosts") }
        case "prayer": GroupCard { GroupPrayerSection(model: c, memberCount: 0).bqSwitchNote("groupPosts") }
        default: EmptyView()
        }
    }
}

struct GroupMeetingConsole: View {
    @ObservedObject var c: GroupWeeklyModel
    let view: GroupMeetingState
    let books: [BookPublic]
    @State private var busy = false
    @State private var note: String?
    @State private var ended: GroupMeetingSummary?
    /// 「목표 장 정하기」 — 모임 시간 화면을 닫아 우리 모임(목표 장 카드)으로 돌아간다(안드로이드 go("/group"))
    @Environment(\.dismiss) private var dismiss

    private func act(_ body: [String: Any], _ fallback: String, then: @escaping (ApiResult) async -> Void) {
        guard !busy else { return }
        busy = true
        note = nil
        Task {
            let (ok, err) = await groupMeetingAct(body, fallback: fallback)
            if let ok { await then(ok) } else { note = err }
            busy = false
        }
    }

    var body: some View {
        let steps = view.steps ?? []
        if let session = view.session {
            let upcoming = GroupMeetingSteps.next(session.step)
            GroupCard {
                GroupStepBar(steps: steps, current: session.step)
                Text(session.stepLabel ?? "").font(Bq.display(23, relativeTo: .title2)).bold().accessibilityAddTraits(.isHeader)
                if session.step == "attend" {
                    Text("조원에게 이 코드를 보여 주세요.")
                    Text(session.attendCode.map { $0.map(String.init).joined(separator: " ") } ?? "- - - -")
                        .font(.system(size: 40, weight: .bold, design: .monospaced))
                        .accessibilityLabel("참석 코드 \(session.attendCode ?? "")")
                    if session.notifiedAt != nil {
                        Button("알림 보냄 ✓") {}.buttonStyle(SecondaryButtonStyle()).disabled(true)
                    } else {
                        Button("조원에게 알림") { notify() }.buttonStyle(PrimaryButtonStyle()).disabled(busy)
                    }
                } else if let code = session.attendCode {
                    Text("참석 코드 \(code) · 늦게 온 조원도 넣을 수 있어요").font(.subheadline).foregroundStyle(Bq.muted)
                }
                GroupPanel {
                    Text("참석 \(session.counts?.attended ?? 0)명").bold()
                    let who = (session.attendance ?? []).map(\.who)
                    if !who.isEmpty { Text(who.joined(separator: " · ")).font(.subheadline) }
                }
                if let note { GroupNote(text: note) }
                if let upcoming {
                    Button(busy ? "넘기는 중…" : upcoming == "done" ? "모임 마치기" : "다음 단계 · \(steps.first { $0.key == upcoming }?.label ?? "")") {
                        if upcoming == "done" {
                            act(["action": "end"], "모임을 마치지 못했어요") { r in
                                ended = GroupApi.decode(GroupEndReply.self, r)?.summary
                                await c.loadMeeting()
                            }
                        } else {
                            act(["action": "step", "step": upcoming], "다음 단계로 넘기지 못했어요") { _ in await c.loadMeeting() }
                        }
                    }
                    .buttonStyle(PrimaryButtonStyle()).disabled(busy)
                }
            }
            if session.step != "attend" { GroupStepContent(step: session.step, session: session, role: "leader", c: c, books: books) }
        } else {
            if let ended { GroupSummaryCard(title: "모임을 마쳤어요", s: ended) }
            else if let last = view.last, let s = last.summary { GroupSummaryCard(title: "지난 모임", s: s, startedAt: last.startedAt) }
            GroupCard {
                GroupStepBar(steps: steps, current: nil)
                Text("참석 → 함께 읽기 → 큐티 나눔 → 구절 토론 → 기도 제목 → 마침 순서로 진행해요.")
                Button(busy ? "시작하는 중…" : "모임 시작") {
                    act(["action": "start"], "모임을 시작하지 못했어요") { _ in ended = nil; await c.loadMeeting() }
                }
                .buttonStyle(PrimaryButtonStyle()).disabled(busy)
                if view.goal == nil {
                    // 안드로이드 GroupMeetingScreen Console — 한 줄 + 「목표 장 정하기」(우리 모임으로 돌아가 목표 장 카드에서 정한다)
                    HStack(alignment: .center, spacing: 8) {
                        Text(GroupMeetingSteps.noGoalLine).font(.subheadline).foregroundStyle(Bq.muted)
                        Spacer(minLength: 0)
                        GroupLink(GroupMeetingSteps.setGoalLink) { dismiss() }.font(.subheadline)
                    }
                }
                if let note { GroupNote(text: note) }
            }
            GroupHistoryList(history: view.history ?? [])
        }
    }

    private func notify() {
        guard !busy else { return }
        busy = true
        note = nil
        Task {
            let r = await GroupApi.post("/api/group/meeting/notify")
            switch r {
            case .ok: note = GroupMeetingSteps.notifyNote(GroupApi.decode(GroupNotifyReply.self, r) ?? GroupNotifyReply())
            case .http: note = GroupApi.code(r) == "ALREADY_NOTIFIED" ? "이미 알림을 보냈어요." : GroupApi.message(r, "알림을 보내지 못했어요")
            case .network: note = "연결이 끊겼어요. 잠시 후 다시 시도해 주세요."
            }
            if !GroupApi.isNetwork(r) { await c.loadMeeting() }
            busy = false
        }
    }
}

struct GroupMeetingFollow: View {
    @ObservedObject var c: GroupWeeklyModel
    let view: GroupMeetingState
    let books: [BookPublic]
    @State private var busy = false
    @State private var error: String?
    @State private var note: String?
    @State private var late = false

    private func attend(_ code: String) {
        guard !busy else { return }
        busy = true
        error = nil
        Task {
            let r = await GroupApi.post("/api/group/meeting/attend", ["code": code])
            switch r {
            case .ok:
                note = "참석했어요 ✓"
                await c.loadMeeting()
            case .http:
                if GroupApi.code(r) == "ALREADY_CHECKED" { note = "참석했어요 ✓"; await c.loadMeeting() }
                else { error = GroupApi.message(r, "참석 코드를 확인해 주세요") }
            case .network: error = "연결이 끊겼어요. 잠시 후 다시 시도해 주세요."
            }
            busy = false
        }
    }

    var body: some View {
        let steps = view.steps ?? []
        if let session = view.session {
            let attended = session.mine?.attended == true
            let who = (session.attendance ?? []).map(\.who)
            GroupCard {
                GroupStepBar(steps: steps, current: session.step)
                Text(session.stepLabel ?? "").font(Bq.display(23, relativeTo: .title2)).bold().accessibilityAddTraits(.isHeader)
                    .accessibilityAddTraits(.updatesFrequently)
                Text("리더가 단계를 넘기면 자동으로 바뀌어요.").font(.subheadline).foregroundStyle(Bq.muted)
                if session.step == "attend" {
                    if attended {
                        GroupPanel { Text("참석했어요 ✓").font(.title3.bold()) }
                    } else {
                        GroupAttendCodeInput(busy: busy, error: error, submit: attend)
                    }
                } else if !attended {
                    GroupLink(bqCopy("아직 참석 코드를 안 넣었어요")) { late.toggle() }
                    if late { GroupAttendCodeInput(busy: busy, error: error, submit: attend) }
                }
                Text("참석 \(session.counts?.attended ?? 0)명" + (who.isEmpty ? "" : " · " + who.joined(separator: " · "))).font(.subheadline).foregroundStyle(Bq.muted)
                if let note { GroupNote(text: note) }
            }
            if session.step != "attend" { GroupStepContent(step: session.step, session: session, role: "member", c: c, books: books) }
        } else {
            GroupCard {
                GroupStepBar(steps: steps, current: nil)
                Text("지금 진행 중인 모임이 없어요. 리더가 시작하면 이 화면이 순서를 따라가요.")
            }
            if let last = view.last, let s = last.summary { GroupSummaryCard(title: "지난 모임", s: s, startedAt: last.startedAt) }
            GroupHistoryList(history: view.history ?? [])
        }
    }
}

/// 참석 코드 네 자리 — 숫자판(웹 AttendCodeInput). 누르면 넣은 코드를 비우고 보낸다.
struct GroupAttendCodeInput: View {
    let busy: Bool
    let error: String?
    let submit: (String) -> Void
    @State private var code = ""

    var body: some View {
        let n = GroupMeetingSteps.attendCodeLength
        VStack(spacing: 8) {
            Text("리더 화면의 참석 코드 \(n)자리를 눌러 주세요.").frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 8) {
                ForEach(0..<n, id: \.self) { i in
                    let chars = Array(code)
                    Text(i < chars.count ? String(chars[i]) : "")
                        .font(.system(size: 28, weight: .bold, design: .monospaced))
                        .frame(width: 48, height: 56)
                        .background(Bq.card, in: RoundedRectangle(cornerRadius: 12))
                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Bq.line, lineWidth: 1))
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("입력한 참석 코드 \(code.count)자리")
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                ForEach(["1", "2", "3", "4", "5", "6", "7", "8", "9", "back", "0", "ok"], id: \.self) { k in key(k, n: n) }
            }
            .frame(maxWidth: 360)
            if let error { Text(error).foregroundStyle(Bq.bad).multilineTextAlignment(.center) }
        }
    }

    @ViewBuilder private func key(_ k: String, n: Int) -> some View {
        switch k {
        case "back":
            Button { code = String(code.dropLast()) } label: { Text("⌫").font(.title2).frame(maxWidth: .infinity, minHeight: 56) }
                .buttonStyle(.bordered).disabled(busy || code.isEmpty).accessibilityLabel("지우기")
        case "ok":
            Button { let c = code; code = ""; submit(c) } label: { Text(busy ? "확인 중…" : "참석했어요").font(.callout.bold()).frame(maxWidth: .infinity, minHeight: 56) }
                .buttonStyle(.borderedProminent).tint(Bq.accent).disabled(busy || code.count != n)
        default:
            Button { if code.count < n { code += k } } label: { Text(k).font(.title.bold()).frame(maxWidth: .infinity, minHeight: 56) }
                .buttonStyle(.bordered).disabled(busy)
        }
    }
}
