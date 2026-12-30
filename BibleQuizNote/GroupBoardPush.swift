import SwiftUI

// 게시판별 알림(2026-12-30 시안 A) — 모임 첫 화면 이름 카드의 한 줄 「게시판 알림 · 5개 중 4개 받는 중」.
// 누르면 창이 올라와 칸마다, 또는 한꺼번에 켜고 끈다. 이 모임에만 적용된다. 웹 components/group/BoardPush.tsx·안드로이드 GroupBoardPush.kt 와 같다.
// 읽기 GET /api/group 의 group.boardPush, 저장 PUT /api/group/news/push {"boards":{칸:켜짐}}(보낸 칸만). 문구는 lib/group/board-push.test.ts 가 잠근다.

struct GroupBoardPush: Decodable, Equatable {
    var news = true
    var board = true
    var prayer = true
    var discussion = true
    var reply = true

    init(news: Bool = true, board: Bool = true, prayer: Bool = true, discussion: Bool = true, reply: Bool = true) {
        self.news = news; self.board = board; self.prayer = prayer; self.discussion = discussion; self.reply = reply
    }
    enum CodingKeys: String, CodingKey { case news, board, prayer, discussion, reply }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        news = try c.decodeIfPresent(Bool.self, forKey: .news) ?? true
        board = try c.decodeIfPresent(Bool.self, forKey: .board) ?? true
        prayer = try c.decodeIfPresent(Bool.self, forKey: .prayer) ?? true
        discussion = try c.decodeIfPresent(Bool.self, forKey: .discussion) ?? true
        reply = try c.decodeIfPresent(Bool.self, forKey: .reply) ?? true
    }

    /// 칸 → 받는가. 모르는 칸(qt 등)은 nil
    subscript(key: String) -> Bool? {
        switch key {
        case "news": return news
        case "board": return board
        case "prayer": return prayer
        case "discussion": return discussion
        case "reply": return reply
        default: return nil
        }
    }
    func with(_ change: [String: Bool]) -> GroupBoardPush {
        GroupBoardPush(news: change["news"] ?? news, board: change["board"] ?? board, prayer: change["prayer"] ?? prayer,
                       discussion: change["discussion"] ?? discussion, reply: change["reply"] ?? reply)
    }
}

struct GroupBoardPushReply: Decodable, Equatable { var boards: GroupBoardPush? }

enum GroupBoardPushText {
    static let path = "/api/group/news/push"
    static let title = "게시판 알림"
    static let all = "이 모임 알림 모두 받기"
    static let foot = "10분 안의 글은 한 번으로 묶고, 밤 9시부터 아침 8시까지의 글은 아침에 알려 드려요. 이 기기의 알림이 꺼져 있으면 오지 않아요."
    static let failed = "저장하지 못했어요. 잠시 뒤 다시 눌러 주세요."
    static let boards: [(key: String, title: String, body: String)] = [
        ("news", "공유 게시판", "모임 알림과 공유 글"),
        ("board", "나눔 게시판", "나눔과 질문"),
        ("prayer", "기도 제목", "글 내용은 알림에 보이지 않아요"),
        ("discussion", "구절 토론", "새로 열린 토론"),
        ("reply", "내 글에 달린 답", "내 질문과 내가 연 토론·큐티에 달린 답"),
    ]

    static func onCount(_ p: GroupBoardPush) -> Int { boards.filter { p[$0.key] == true }.count }
    static func summary(_ p: GroupBoardPush) -> String {
        let n = onCount(p)
        if n == boards.count { return "\(n)개 모두 받는 중" }
        return n == 0 ? "모두 꺼짐" : "\(boards.count)개 중 \(n)개 받는 중"
    }
    static func allBoards(_ on: Bool) -> [String: Bool] { Dictionary(uniqueKeysWithValues: boards.map { ($0.key, on) }) }
    static func body(_ change: [String: Bool]) -> [String: Any] { ["boards": change] }
    /// 모임 인원 — 리더는 정원에 들지 않는다. 정원을 모르면(옛 서버) 조원 수만
    static func headcount(members: Int, capacity: Int?) -> String { "리더 1명 · 조원 \(members)" + (capacity.map { " / \($0)" } ?? "") + "명" }
}

private struct GroupBoardPushKey: EnvironmentKey { static let defaultValue: GroupBoardPush? = nil }
extension EnvironmentValues {
    /// 모임 화면이 담아 준다 — 게시판 접힘 칸(GroupFold)이 「꺼짐」을 그린다. 옛 서버면 nil
    var groupBoardPush: GroupBoardPush? {
        get { self[GroupBoardPushKey.self] }
        set { self[GroupBoardPushKey.self] = newValue }
    }
}

/// 게시판 이름 옆 「🔕 꺼짐」 — 이 게시판의 알림을 껐을 때만
struct GroupBoardPushOff: View {
    let board: String?
    @Environment(\.groupBoardPush) private var push

    var body: some View {
        if let board, push?[board] == false {
            Text("🔕 꺼짐").font(.footnote).foregroundStyle(Bq.muted).lineLimit(1).fixedSize()
                .accessibilityLabel("알림 꺼짐")
        }
    }
}

/// 이름 곁의 「리더」·「나」
struct GroupRoleBadge: View {
    let text: String
    var body: some View {
        Text(text).font(.footnote.weight(.bold)).foregroundStyle(Bq.accentStrong).lineLimit(1).fixedSize()
            .padding(.horizontal, 9).padding(.vertical, 1)
            .background(Bq.leaf, in: Capsule())
    }
}

/// 이름 카드 안의 한 줄 — 누르면 창이 열린다
struct GroupBoardPushRow: View {
    let groupName: String
    @ObservedObject var model: GroupHomeModel
    let value: GroupBoardPush
    @State private var open = false

    var body: some View {
        Button { open = true } label: {
            HStack(spacing: 12) {
                BqIconCircle(systemName: "bell", tone: .garden)
                VStack(alignment: .leading, spacing: 2) {
                    Text(GroupBoardPushText.title).font(.callout.bold()).foregroundStyle(Bq.title)
                    Text(GroupBoardPushText.summary(value)).font(.subheadline).foregroundStyle(Bq.muted)
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.body.weight(.semibold)).foregroundStyle(Bq.muted).accessibilityHidden(true)
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: 60)
            .background(Bq.leaf, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("group.boardPush")
        .sheet(isPresented: $open) { GroupBoardPushSheet(groupName: groupName, model: model) }
    }
}

struct GroupBoardPushSheet: View {
    let groupName: String
    @ObservedObject var model: GroupHomeModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                if let value = model.status?.group?.boardPush {
                    VStack(alignment: .leading, spacing: 0) {
                        Text("「\(groupName)」 모임에만 적용돼요 · \(GroupBoardPushText.summary(value))")
                            .font(.subheadline).foregroundStyle(Bq.muted)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.bottom, 10)
                        // 하나라도 꺼져 있으면 「모두 받기」는 꺼짐이다 — 누르면 모두 켜고, 모두 켜져 있을 때 누르면 모두 끈다
                        let every = GroupBoardPushText.onCount(value) == GroupBoardPushText.boards.count
                        row(GroupBoardPushText.all, nil, every, "all") { GroupBoardPushText.allBoards(!every) }
                            .padding(.horizontal, 14)
                            .background(Bq.leaf, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                            .padding(.bottom, 4)
                        ForEach(GroupBoardPushText.boards, id: \.key) { b in
                            if b.key != GroupBoardPushText.boards.first?.key { Divider() }
                            let on = value[b.key] == true
                            row(b.title, b.body, on, b.key) { [b.key: !on] }.padding(.horizontal, 14)
                        }
                        if model.boardPushFailed {
                            Text(GroupBoardPushText.failed).font(.callout.bold()).foregroundStyle(Bq.body)
                                .fixedSize(horizontal: false, vertical: true)
                                .padding(.top, 8)
                                .accessibilityIdentifier("group.boardPush.failed")
                        }
                        Text(GroupBoardPushText.foot).font(.footnote).foregroundStyle(Bq.muted)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.top, 10)
                    }
                    .padding(16)
                }
            }
            .background(Bq.page.ignoresSafeArea())
            .navigationTitle(GroupBoardPushText.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("닫기") { dismiss() }.accessibilityIdentifier("group.boardPush.close") } }
        }
        .presentationDetents([.large])
    }

    private func row(_ title: String, _ body: String?, _ on: Bool, _ id: String, _ change: @escaping () -> [String: Bool]) -> some View {
        Toggle(isOn: Binding(get: { on }, set: { _ in model.setBoardPush(change()) })) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.callout.weight(.semibold)).foregroundStyle(Bq.title)
                if let body { Text(body).font(.footnote).foregroundStyle(Bq.muted) }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .tint(Bq.accent)
        .padding(.vertical, 6)
        .frame(minHeight: 60)
        .accessibilityIdentifier("group.boardPush.\(id)")
    }
}
