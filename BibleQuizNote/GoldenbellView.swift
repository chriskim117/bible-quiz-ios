import SwiftUI
import UIKit

// 말씀 골든벨(/goldenbell, ?code=) — 안드로이드 Goldenbell.kt(웹 app/goldenbell/page.tsx·GoldenbellInvite). 응답은 lib/goldenbell.ts publicState.
// 방은 1.5초마다 새로 읽는다(웹과 같다). 실패하는 동안은 GroupPollBackoff 로 간격을 늘린다.
// 이어 들어가기용 방 코드는 앱 프로세스 동안만 둔다(웹 sessionStorage).

struct GoldenbellQuestion: Decodable, Equatable {
    var reference: String?
    var maskedText: String?
    var suffix: String?
    var options: [String]?
    var secondsLeft: Int?
    var correctIndex: Int?
    var correctStem: String?
}

struct GoldenbellPlayerRow: Decodable, Equatable {
    let name: String
    var score: Int?
    var answered: Bool?
}

struct GoldenbellLeaderGroup: Decodable, Equatable, Identifiable {
    let id: String
    let name: String
    var memberCount: Int?
}

struct GoldenbellRoom: Decodable, Equatable {
    let code: String
    var role: String?
    var myChoice: Int?
    var version: Int?
    var state: String?
    var askedVerseIds: [Int]?
    var round: Int?
    var scopeLabel: String?
    var players: [GoldenbellPlayerRow]?
    var question: GoldenbellQuestion?
    var canNotify: Bool?
    var notifiedAt: String?
    var leaderGroups: [GoldenbellLeaderGroup]?

    var stateValue: String { state ?? "lobby" }
}

struct GoldenbellActReply: Decodable { var code: String?; var scopeLabel: String?; var state: GoldenbellRoom? }
struct GoldenbellRecordsReply: Decodable { var group: Bool?; var records: [GroupGoldenbellRecord]? }
struct GoldenbellNotifyReply: Decodable, Equatable { var sent: Int?; var noPush: Int?; var notifiedAt: String? }

enum GoldenbellText {
    /// 폴링이 연결 실패를 받았을 때 — 다음 폴링이 성공하면 걷힌다
    static let unstable = "연결이 불안정해요. 새로고침 해주세요."
    static let pollMs = 1500
    /// 다른 기기에서 이미 보냈을 때(409 ALREADY_NOTIFIED) — 보낸 시각은 모른다
    static let alreadyNotified = "이미 알림을 보냈어요"

    static func validCode(_ c: String) -> Bool { c.count == 6 && c.allSatisfy { $0.isASCII && $0.isNumber } }

    /// 웹 GoldenbellInvite 의 참여 링크 — 본 사이트 주소로 보낸다(받는 사람은 앱이 없을 수 있다)
    static func inviteLink(_ code: String) -> String { "https://biblequiznote.com/goldenbell?code=\(code)" }

    static func notifyResult(_ r: GoldenbellNotifyReply) -> String {
        "\(r.sent ?? 0)명에게 알림을 보냈어요" + ((r.noPush ?? 0) > 0 ? " · 알림을 켜지 않은 \(r.noPush ?? 0)명은 아래 링크로 초대해 주세요" : "")
    }

    /// 같은 방의 옛 응답(버전이 낮은 것)은 버린다 — 폴링과 답 제출이 엇갈려도 뒤로 가지 않는다
    static func newer(_ prev: GoldenbellRoom?, _ next: GoldenbellRoom) -> Bool {
        guard let prev else { return true }
        return prev.code != next.code || (prev.version ?? 0) <= (next.version ?? 0)
    }

    /// 빈칸 자리 표시 — 「____의」 → 「［ ? ］의」
    static func masked(_ text: String) -> String {
        text.split(separator: " ", omittingEmptySubsequences: false).map { t -> String in
            t.hasPrefix(blankPlaceholder) ? "［ ? ］" + t.dropFirst(blankPlaceholder.count) : String(t)
        }.joined(separator: " ")
    }
}

/// 이어 들어가기 — 웹 sessionStorage 「bq-goldenbell-room」 자리. 앱을 완전히 닫으면 잊는다.
enum GoldenbellResume { @MainActor static var room: String? }

@MainActor
final class GoldenbellModel: ObservableObject {
    @Published var gb: GoldenbellRoom?
    @Published var role = "none"
    @Published var code = ""
    @Published var myChoice: Int?
    @Published var answerPending = false
    @Published var busy = false
    @Published var notice: String?
    @Published var limitHit = false
    @Published var records: [GroupGoldenbellRecord]?
    @Published var subscribed: Bool?

    private var poll: Task<Void, Never>?
    private var generation = 0
    private var answerGeneration = 0
    private var inFlight: Int?
    /// 마지막으로 받은 방 상태의 버전(방 코드, ETag) — 같으면 서버가 304 를 주고 화면은 그대로 둔다(2026-12-01)
    private var stateEtag: (code: String, etag: String)?
    private var started = false

    func start() async {
        guard !started else { return }
        started = true
        if let room = GoldenbellResume.room, GoldenbellText.validCode(room) { connect(room, mine: generation) }
        async let me = ApiClient.shared.get("/api/auth/me")
        async let rec = GroupApi.get("/api/goldenbell/records")
        // 조회 실패는 「모름」(nil)으로 둔다 — 구독 회원에게 「구독부터」를 보이지 않는다(2026-12-06). 무료면 만들 때 서버가 403 으로 막는다
        if let m = GroupApi.decode(MeResponse.self, await me) { subscribed = m.user?.plan != nil }
        if let r = GroupApi.decode(GoldenbellRecordsReply.self, await rec), r.group == true { records = r.records ?? [] }
    }

    private func apply(_ next: GoldenbellRoom, mine: Int) {
        guard mine == generation, GoldenbellText.newer(gb, next) else { return }
        let previous = gb
        let newQuestion = previous?.code != next.code || previous?.round != next.round
        let invalidate = newQuestion || (previous?.stateValue == "question" && next.stateValue != "question")
        if invalidate { answerGeneration += 1; answerPending = false }
        gb = next
        code = next.code
        role = next.role ?? "none"
        myChoice = next.myChoice
        if newQuestion { notice = nil }
    }

    private func isCurrent(_ mine: Int, _ answerRequest: Int? = nil) -> Bool {
        mine == generation && (answerRequest == nil || answerRequest == answerGeneration)
    }

    /// 서버가 실패(5xx·연결 실패)를 줬으면 false — 폴링 간격을 늘리는 데만 쓴다
    @discardableResult
    private func refresh(_ code: String, mine: Int) async -> Bool {
        if mine != generation || inFlight == mine { return true }
        inFlight = mine
        defer { if inFlight == mine { inFlight = nil } }
        let known = (stateEtag?.code == code && gb?.code == code) ? stateEtag?.etag : nil
        let versioned = await GroupApi.getVersioned("/api/goldenbell/state?code=\(code)", etag: known)
        if mine != generation { return true }
        guard case .fresh(let r, let etag) = versioned else {
            // 바뀐 것 없음 — 연결은 살아 있다
            if notice == GoldenbellText.unstable { notice = nil }
            return true
        }
        if case .ok = r, let etag { stateEtag = (code, etag) } else { stateEtag = nil }
        switch r {
        case .ok:
            if let s = GroupApi.decode(GoldenbellRoom.self, r), s.code == code {
                // 연결이 돌아왔다 — 앞서 띄운 「연결이 불안정해요」만 걷는다
                if notice == GoldenbellText.unstable { notice = nil }
                apply(s, mine: mine)
                if gb?.stateValue == "ended" { stopPolling() }
            }
            return true
        case .http(let status, _):
            if status == 404 {
                leave()
                notice = "방이 닫혔어요. 새 방에 참여해주세요."
            }
            return status < 500
        case .network:
            notice = GoldenbellText.unstable
            return false
        }
    }

    private func stopPolling() { poll?.cancel(); poll = nil }

    private func connect(_ code: String, mine: Int) {
        guard mine == generation else { return }
        stopPolling()
        GoldenbellResume.room = code
        poll = Task { [weak self] in
            var failures = 0
            while !Task.isCancelled {
                guard let self, mine == self.generation else { return }
                failures = await self.refresh(code, mine: mine) ? 0 : failures + 1
                try? await Task.sleep(nanoseconds: UInt64(GroupPollBackoff.delayMs(base: GoldenbellText.pollMs, failures: failures)) * 1_000_000)
            }
        }
    }

    /// 화면이 가려지면 폴링을 멈추고, 돌아오면 다시 붙는다(백그라운드에서 서버를 두드리지 않는다)
    func pause() { stopPolling() }
    func resume() {
        if role != "none" && !code.isEmpty && gb?.stateValue != "ended" && poll == nil { connect(code, mine: generation) }
    }

    private func act(_ body: [String: Any], mine: Int, answerRequest: Int? = nil) async -> (Bool, ApiResult?) {
        guard isCurrent(mine, answerRequest) else { return (false, nil) }
        let r = await GroupApi.post("/api/goldenbell", body)
        guard isCurrent(mine, answerRequest) else { return (false, nil) }
        let roomCode = body["code"] as? String
        switch r {
        case .ok:
            limitHit = false
            if let c = roomCode, (body["action"] as? String) != "join" { await refresh(c, mine: mine) }
            return (true, r)
        case .http(let status, _):
            notice = GroupApi.message(r, "실패했어요")
            if status == 403 && GroupApi.code(r) == "PREMIUM_REQUIRED" { limitHit = true }
            return (false, nil)
        case .network:
            notice = "연결이 끊겼어요. 접수 상태를 확인한 뒤 다시 시도해주세요."
            if let c = roomCode { await refresh(c, mine: mine) }
            return (false, nil)
        }
    }

    private func beginRoom() -> Int {
        leave()
        busy = true
        limitHit = false
        return generation
    }

    func create(useGoal: Bool) async {
        guard !busy else { return }
        let mine = beginRoom()
        defer { if mine == generation { busy = false } }
        let (ok, r) = await act(["action": "create", "useGoal": useGoal], mine: mine)
        guard mine == generation, ok, let r, let d = GroupApi.decode(GoldenbellActReply.self, r), let c = d.code else { return }
        code = c
        role = "leader"
        if let s = d.state { apply(s, mine: mine) }
        connect(c, mine: mine)
        if useGoal && d.scopeLabel == nil { notice = "이번 주 모임 목표 장이 없어 전체 성경에서 출제해요" }
    }

    func join(code c: String, name: String) async {
        guard !busy else { return }
        guard GoldenbellText.validCode(c) else { notice = "6자리 참여 코드를 입력해주세요"; return }
        let mine = beginRoom()
        defer { if mine == generation { busy = false } }
        let (ok, r) = await act(["action": "join", "code": c, "name": name.trimmingCharacters(in: .whitespaces)], mine: mine)
        guard mine == generation, ok else { return }
        code = c
        role = "player"
        if let r, let s = GroupApi.decode(GoldenbellActReply.self, r)?.state { apply(s, mine: mine) }
        connect(c, mine: mine)
    }

    func answer(_ i: Int) async {
        guard let room = gb, role == "player", room.stateValue == "question", myChoice == nil, !answerPending else { return }
        let mine = generation
        answerGeneration += 1
        let req = answerGeneration
        answerPending = true
        notice = nil
        let (ok, r) = await act(["action": "answer", "code": code, "choice": i, "round": room.round ?? 0], mine: mine, answerRequest: req)
        if ok, isCurrent(mine, req), let r, let s = GroupApi.decode(GoldenbellActReply.self, r)?.state { apply(s, mine: mine) }
        if isCurrent(mine, req) { answerPending = false }
    }

    func leader(_ action: String) async {
        guard role == "leader", !busy else { return }
        let mine = generation
        busy = true
        notice = nil
        _ = await act(["action": action, "code": code], mine: mine)
        if mine == generation { busy = false }
    }

    func leave() {
        // 걸려 있는 동작과 폴링을 함께 무효로 — 늦게 끝난 응답이 방을 다시 열거나 새 방을 덮지 않는다
        generation += 1
        answerGeneration += 1
        GoldenbellResume.room = nil
        stopPolling()
        role = "none"
        code = ""
        gb = nil
        notice = nil
        myChoice = nil
        answerPending = false
        busy = false
    }

    /// 모임 멤버에게 알리기 — 이미 보냈으면(409 ALREADY_NOTIFIED) 보낸 시각만 돌려준다(sent = -1)
    func notify(groupId: String) async -> Result<GoldenbellNotifyReply, GoldenbellNotifyError> {
        let r = await GroupApi.post("/api/goldenbell/notify", ["code": code, "groupId": groupId])
        switch r {
        case .ok: return .success(GroupApi.decode(GoldenbellNotifyReply.self, r) ?? GoldenbellNotifyReply())
        case .http(let status, _):
            if status == 409 && GroupApi.code(r) == "ALREADY_NOTIFIED" {
                // 서버 409 에는 보낸 시각이 없다 — 지금 시각을 지어내지 않는다(R2 P2-7). 화면은 「이미 알림을 보냈어요」만
                return .success(GoldenbellNotifyReply(sent: -1, noPush: 0, notifiedAt: nil))
            }
            return .failure(GoldenbellNotifyError(message: GroupApi.message(r, "알림을 보내지 못했어요. 잠시 후 다시 시도해 주세요.")))
        case .network: return .failure(GoldenbellNotifyError(message: "알림을 보내지 못했어요. 잠시 후 다시 시도해 주세요."))
        }
    }
}

struct GoldenbellNotifyError: Error { let message: String }

/// 골든벨 진행 방법 — 펼치는 안내(모임 화면의 「ℹ️ 이렇게 진행돼요」)
struct GoldenbellHowToButton: View {
    @State private var open = false
    var body: some View {
        Button("ℹ️ 이렇게 진행돼요") { open = true }
            .font(.subheadline.bold()).buttonStyle(.bordered).tint(Bq.accent)
            .sheet(isPresented: $open) {
                NavigationStack {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("모임·수련회에서 다 같이 푸는 실시간 성경 퀴즈쇼예요.")
                            GoldenbellSteps()
                        }
                        .padding(16)
                    }
                    .navigationTitle("🔔 말씀 골든벨, 이렇게 진행돼요")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar { ToolbarItem(placement: .confirmationAction) { Button("알겠어요") { open = false } } }
                }
            }
    }
}

struct GoldenbellSteps: View {
    var body: some View {
        ForEach(Array(GroupText.goldenbellSteps.enumerated()), id: \.offset) { i, step in
            HStack(alignment: .top, spacing: 8) {
                Text(step.0)
                Text("\(i + 1).").bold()
                Text(step.1)
            }
            .foregroundStyle(Bq.body)
        }
    }
}

struct GoldenbellView: View {
    var startCode: String?
    @StateObject private var model = GoldenbellModel()
    @Environment(\.scenePhase) private var phase

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if model.role == "none" { GoldenbellLobby(model: model, startCode: startCode) } else { GoldenbellRoomView(model: model) }
                CopyrightFooter()
            }
            .padding(16)
        }
        .background(Bq.page.ignoresSafeArea())
        .navigationTitle("말씀 골든벨")
        .navigationBarTitleDisplayMode(.inline)
        .task { await model.start() }
        .onAppear { model.resume() }
        .onDisappear { model.pause() }
        .onChange(of: phase) { p in if p == .active { model.resume() } else if p == .background { model.pause() } }
    }
}

private struct GoldenbellAmberNote: View {
    let text: String
    var body: some View {
        Text(text).multilineTextAlignment(.center).foregroundStyle(Bq.amberFg)
            .padding(12).frame(maxWidth: .infinity)
            .background(Bq.amberBg, in: RoundedRectangle(cornerRadius: 16))
    }
}

struct GoldenbellLobby: View {
    @ObservedObject var model: GoldenbellModel
    var startCode: String?
    @State private var joinCode = ""
    @State private var name = ""
    @State private var useGoal = false
    @State private var explain = false
    @Environment(\.groupGo) private var go

    var body: some View {
        VStack(spacing: 8) {
            Text("🔔 말씀 골든벨").font(Bq.display(26, relativeTo: .largeTitle)).bold().foregroundStyle(Bq.title).accessibilityAddTraits(.isHeader)
            Text("모임·수련회에서 다 같이 푸는 실시간 성경 퀴즈쇼").foregroundStyle(Bq.muted).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .onAppear { if joinCode.isEmpty, let c = startCode, GoldenbellText.validCode(c) { joinCode = c } }
        // 첫 진입엔 펼친 채 「알겠어요」, 닫은 뒤로는 제목 줄 「펼치기 ▾」 한 줄로 접는다
        // 공용 첫 진입 안내(goldenbell.guide) — 처음 보인 순간 본 것으로 적고, 환영 안내 전에는 펼친 채 「알겠어요」 없이 둔다(안드로이드와 같다)
        FirstVisitGate(.goldenbellGuide) { firstVisit in
            GroupCard {
                let open = firstVisit || explain || !Onboarding.shared.introSeen
                Button { if !firstVisit { explain.toggle() } } label: {
                    HStack {
                        GroupCardTitle(text: "이렇게 진행돼요")
                        Spacer()
                        if !firstVisit { Text(open ? "접기 ▴" : "펼치기 ▾").foregroundStyle(Bq.muted) }
                    }
                }
                .buttonStyle(.plain)
                if open { GoldenbellSteps() }
                if firstVisit { Button("알겠어요") { Onboarding.shared.dismiss(.goldenbellGuide) }.buttonStyle(SecondaryButtonStyle()) }
            }
        }
        if let n = model.notice { GoldenbellAmberNote(text: n) }
        GroupCard("참여하기") {
            TextField("참여 코드 6자리", text: $joinCode)
                .keyboardType(.numberPad)
                .font(.system(.title2, design: .monospaced)).multilineTextAlignment(.center)
                .textFieldStyle(.roundedBorder)
                .onChange(of: joinCode) { v in
                    let d = String(v.filter(\.isNumber).prefix(6))
                    if d != v { joinCode = d }
                }
                .accessibilityLabel("참여 코드")
            TextField("내 이름 (별명도 좋아요)", text: $name).textFieldStyle(.roundedBorder).groupLimit($name, 10).accessibilityLabel("내 이름")
            Button("입장하기") { Task { await model.join(code: joinCode, name: name) } }
                .buttonStyle(PrimaryButtonStyle()).disabled(model.busy)
            // 안드로이드 Goldenbell.kt 참여하기 카드 — 알림 안내 한 줄 + 기기 알림 켜기(PushToggleStandalone)
            Text("알림을 켜면 진행자가 골든벨을 열 때 바로 알려드려요.").font(.subheadline).foregroundStyle(Bq.body)
            PushToggleStandalone()
        }
        GroupCard {
            Text("진행자로 방 만들기").bold().frame(maxWidth: .infinity)
            Text(model.subscribed == true ? "구독 이용 중 — 바로 방을 만들 수 있어요" : "방 만들기는 베이직 구독부터예요")
                .font(.subheadline).foregroundStyle(Bq.muted).frame(maxWidth: .infinity)
            // 앱은 판매하지 않는다 — 한도 문장만(SubscriptionLimitNotice goldenbell 본문)
            if model.limitHit { GroupNote(text: "골든벨 방 열기는 베이직 구독부터예요. 참여는 코드만 있으면 돼요.") }
            if model.subscribed == false || model.limitHit { SubscribeCta(from: "goldenbell").frame(maxWidth: .infinity) }
            Toggle("이번 주 모임 목표 장에서만 출제", isOn: $useGoal).tint(Bq.accent)
            Button("새 골든벨 열기") { Task { await model.create(useGoal: useGoal) } }
                .buttonStyle(SecondaryButtonStyle()).disabled(model.busy)
        }
        if let records = model.records, !records.isEmpty {
            GroupCard("🏆 지난 입상 기록") {
                Text("우리 모임이 함께한 골든벨의 1·2·3위예요").font(.subheadline).foregroundStyle(Bq.muted)
                ForEach(records) { r in
                    GroupPanel {
                        Text(GroupDate.monthDayTime(r.playedAt) + " · " + (r.scopeLabel ?? "전체 성경") + " · \(r.rounds ?? 0)문제 · 참여 \(r.playerCount ?? 0)명")
                            .font(.subheadline).foregroundStyle(Bq.muted)
                        GoldenbellPodium(players: r.players ?? [])
                    }
                }
            }
        }
        if let go { GroupLink("퀴즈로 돌아가기", color: Bq.muted) { go("/") }.frame(maxWidth: .infinity) }
    }
}

struct GoldenbellPodium: View {
    let players: [GroupGbPlayer]
    var body: some View {
        ForEach(Array(players.prefix(3).enumerated()), id: \.offset) { i, p in
            HStack {
                Text(["🥇", "🥈", "🥉"][i] + " " + p.name).lineLimit(1)
                Spacer()
                Text("\(p.score ?? 0)점").font(.subheadline)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(i + 1)위 \(p.name) \(p.score ?? 0)점")
        }
    }
}

struct GoldenbellRoomView: View {
    @ObservedObject var model: GoldenbellModel
    @Environment(\.groupPush) private var push
    @Environment(\.groupGo) private var go

    var body: some View {
        let gb = model.gb
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 2) {
                Text("🔔 말씀 골든벨").font(Bq.display(19, relativeTo: .headline)).bold()
                Text("참여 코드 \(model.code)" + (gb.map { " · \(($0.players ?? []).count)명 · \($0.round ?? 0)라운드" } ?? "") + (gb?.scopeLabel.map { " · 📖 \($0)" } ?? ""))
                    .font(.subheadline).foregroundStyle(Bq.muted)
            }
            Spacer()
            if model.role == "leader", let g = gb, g.stateValue != "ended" {
                GroupLink("종료") { Task { await model.leader("end") } }.disabled(model.busy)
            }
        }
        if let n = model.notice { GoldenbellAmberNote(text: n) }
        if let g = gb, g.stateValue == "lobby" {
            GroupCard {
                Text(model.role == "leader" ? "참가자가 코드로 입장하면 시작을 눌러주세요" : "곧 시작해요! 진행자를 기다리는 중…")
                    .multilineTextAlignment(.center).frame(maxWidth: .infinity)
                if model.role == "leader" {
                    Button(model.busy ? "문제 만드는 중…" : "골든벨 시작") { Task { await model.leader("start") } }
                        .buttonStyle(PrimaryButtonStyle()).disabled(model.busy)
                    GoldenbellInvite(model: model, room: g)
                }
            }
        }
        if let g = gb, let q = g.question, g.stateValue != "lobby" { question(g, q) }
        if gb?.stateValue == "ended" { GroupLink("골든벨 나가기") { model.leave() } }
        if let g = gb, !(g.players ?? []).isEmpty { board(g) }
    }

    @ViewBuilder private func question(_ g: GoldenbellRoom, _ q: GoldenbellQuestion) -> some View {
        GroupCard {
            HStack {
                Text(q.reference ?? "").font(.subheadline).foregroundStyle(Bq.muted)
                Spacer()
                if g.stateValue == "question" {
                    Text("⏱ \(q.secondsLeft ?? 0)s").font(.system(.body, design: .monospaced).bold()).foregroundStyle(Bq.rgb(0x96803E))
                }
            }
            Text(GoldenbellText.masked(q.maskedText ?? "")).font(Bq.display(19, relativeTo: .body)).foregroundStyle(Bq.title).lineSpacing(6)
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                ForEach(Array((q.options ?? []).enumerated()), id: \.offset) { i, opt in
                    let correct = g.stateValue != "question" && q.correctIndex == i
                    let mine = model.myChoice == i
                    let enabled = model.role == "player" && g.stateValue == "question" && model.myChoice == nil && !model.answerPending
                    Button { Task { await model.answer(i) } } label: {
                        Text(opt + (correct ? " ✓" : "")).fontWeight(correct || mine ? .bold : .medium).multilineTextAlignment(.center)
                            .foregroundStyle(Bq.body)
                            .padding(10).frame(maxWidth: .infinity, minHeight: 52)
                            .background(correct ? Bq.line : Bq.card, in: RoundedRectangle(cornerRadius: 16))
                            .overlay(RoundedRectangle(cornerRadius: 16).stroke(correct || mine ? Bq.accent : Bq.line, lineWidth: 2))
                    }
                    .buttonStyle(.plain).disabled(!enabled)
                    .accessibilityValue(correct ? "정답" : mine ? "내가 고름" : "")
                }
            }
            if model.answerPending { Text("답을 보내는 중…").frame(maxWidth: .infinity) }
            if model.role == "player" && g.stateValue == "question" && model.myChoice != nil { Text("제출 완료! 결과를 기다려요").frame(maxWidth: .infinity) }
            if model.role == "leader" {
                HStack {
                    let players = g.players ?? []
                    Text("제출 \(players.filter { $0.answered == true }.count)/\(players.count)").font(.subheadline)
                    Spacer()
                    if g.stateValue == "question" {
                        Button("정답 공개") { Task { await model.leader("reveal") } }.buttonStyle(.borderedProminent).tint(Bq.accent).disabled(model.busy)
                    } else if g.stateValue == "reveal" {
                        Button(model.busy ? "문제 만드는 중…" : "다음 문제") { Task { await model.leader("start") } }.buttonStyle(.borderedProminent).tint(Bq.accent).disabled(model.busy)
                    }
                }
            }
        }
    }

    @ViewBuilder private func board(_ g: GoldenbellRoom) -> some View {
        let ended = g.stateValue == "ended"
        GroupCard(ended ? "🏆 최종 결과" : "점수판") {
            ForEach(Array((g.players ?? []).enumerated()), id: \.offset) { i, p in
                HStack {
                    Text((i == 0 && ended ? "👑 " : "\(i + 1). ") + p.name + (g.stateValue == "question" && p.answered == true ? "  제출✓" : ""))
                    Spacer()
                    Text("\(p.score ?? 0)").bold()
                }
                .padding(.horizontal, 12).padding(.vertical, 8)
                .background(Bq.softPanel, in: RoundedRectangle(cornerRadius: 12))
            }
            if ended {
                let last = g.askedVerseIds?.last
                Button(last != nil ? "마지막으로 나온 말씀 다시 풀기" : "개인 성경 퀴즈로 돌아가기") {
                    model.leave()
                    // 안드로이드: 마지막 말씀이 없으면 퀴즈로(go("/")) — 모임 탭 밖 길이 없으면 로비에 남는다
                    if let last { push(.quiz(verseId: last)) } else { go?("/") }
                }
                .buttonStyle(PrimaryButtonStyle())
            }
        }
    }
}

struct GoldenbellInvite: View {
    @ObservedObject var model: GoldenbellModel
    let room: GoldenbellRoom
    @State private var groupId = ""
    @State private var busy = false
    @State private var notified: String?
    @State private var alreadyNotified = false
    @State private var result: String?
    @State private var msg: String?
    @State private var share: BqShareRequest?

    var body: some View {
        let groups = room.leaderGroups ?? []
        let link = GoldenbellText.inviteLink(model.code)
        VStack(alignment: .leading, spacing: 8) {
            if room.canNotify == true {
                if let n = notified ?? room.notifiedAt {
                    Text("알림 보냄 · \(GroupDate.hhmm(n))").fontWeight(.medium)
                } else if alreadyNotified {
                    Text(GoldenbellText.alreadyNotified).fontWeight(.medium)
                } else {
                    if groups.count > 1 {
                        Picker("알릴 모임", selection: $groupId) {
                            ForEach(groups) { g in Text("\(g.name) (\(g.memberCount ?? 0)명)").tag(g.id) }
                        }
                        .pickerStyle(.menu)
                    }
                    Button(busy ? "보내는 중…" : "모임 멤버에게 알리기") {
                        let gid = groups.count > 1 ? groupId : (groups.first?.id ?? groupId)
                        guard !gid.isEmpty else { result = "알림을 보낼 모임을 골라 주세요."; return }
                        busy = true
                        result = nil
                        Task {
                            switch await model.notify(groupId: gid) {
                            case .success(let r):
                                if (r.sent ?? 0) >= 0 {
                                    notified = r.notifiedAt ?? ISO8601DateFormatter().string(from: Date())
                                    result = GoldenbellText.notifyResult(r)
                                } else if let at = r.notifiedAt {
                                    notified = at
                                } else {
                                    alreadyNotified = true
                                }
                            case .failure(let e): result = e.message
                            }
                            busy = false
                        }
                    }
                    .buttonStyle(PrimaryButtonStyle()).disabled(busy)
                }
            }
            if let result { Text(result) }
            HStack(spacing: 8) {
                // 카카오톡은 공유 시트에서 고른다(앱 안에서 카카오 SDK 를 싣지 않는다)
                Button("공유") { share = .goldenbell(code: model.code, link: link, origin: ApiClient.shared.origin.absoluteString) }.buttonStyle(.bordered)
                Button("링크 복사") {
                    UIPasteboard.general.string = link
                    msg = "링크를 복사했어요. 카카오톡으로 붙여 넣어 주세요."
                }
                .buttonStyle(.bordered)
            }
            Text(link).font(.system(.footnote, design: .monospaced)).textSelection(.enabled)
            if let msg { Text(msg).font(.subheadline) }
        }
        .onAppear { if groupId.isEmpty { groupId = groups.first?.id ?? "" } }
        .bqShareHost($share)
    }
}
