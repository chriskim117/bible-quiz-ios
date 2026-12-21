import SwiftUI

// 모임 게시판 칸 이름 옆 「(글 수) N」(12-10 사용자) — 웹 components/group/board-unread.ts·안드 GroupBoardBadges.kt 와 같은 규칙.
// 서버 요약 GET /api/group/board-summary → {group, groupId, boards:{board|news|qt|discussion|prayer:{count, latestOtherAt}}}.
// 읽음은 이 기기 UserDefaults(키 bq_board_read:{groupId}:{칸}, 값 = 그 칸을 연 순간 서버가 준 latestOtherAt).
// 서버 시각을 그대로 저장하므로 기기 시계가 틀려도 비교가 어긋나지 않는다. 처음 보는 칸은 최근 3일 안의 남의 글만 새 글.

struct GroupBoardStat: Decodable, Equatable {
    var count: Int?
    var latestOtherAt: String?
}

struct GroupBoardSummaryReply: Decodable {
    var group: Bool?
    var groupId: String?
    var boards: [String: GroupBoardStat]?
}

enum GroupBoardUnread {
    static let keys = ["board", "news", "qt", "discussion", "prayer"]
    /// 기록이 없을 때 새 글로 치는 기간
    static let freshSeconds: TimeInterval = 3 * 24 * 60 * 60

    static func readKey(groupId: String, board: String) -> String { "bq_board_read:\(groupId):\(board)" }

    /// 새 글 판정 — 남의 마지막 글이 내가 마지막으로 연 때보다 뒤면 true(웹 isBoardUnread)
    static func isUnread(latestOtherAt: String?, lastRead: String?, now: Date = Date()) -> Bool {
        guard let latestOtherAt, let latest = GroupDate.instant(latestOtherAt) else { return false }
        if let lastRead, let seen = GroupDate.instant(lastRead) { return latest > seen }
        return now.timeIntervalSince(latest) < freshSeconds
    }
}

/// 옅은 주홍 네모 「N」 — 웹 NewBadge 와 같은 색 #FF9E7A·흰 글자
struct GroupNewBadge: View {
    var body: some View {
        Text("N")
            .font(.system(size: 12, weight: .heavy))
            // 확정안 — 「새것」 자리는 블러시. 글자는 카드색이라 라이트(종이색 글자 5.6:1)·다크(진한 글자 8.9:1) 모두 읽힌다
            .foregroundStyle(Bq.card)
            .padding(.horizontal, 4)
            .frame(minWidth: 18, minHeight: 18)
            .background(Bq.bloom, in: RoundedRectangle(cornerRadius: 4))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("새 글")
    }
}

@MainActor
final class GroupBoardBadges: ObservableObject {
    static let shared = GroupBoardBadges()
    @Published private(set) var groupId: String?
    @Published private(set) var boards: [String: GroupBoardStat] = [:]
    /// 읽음을 적을 때마다 올려 화면을 다시 그리게 한다
    @Published private var marks = 0
    private var loadedAt: Date = .distantPast
    private var loading = false
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    /// 다시 받는다 — 모임 화면 진입·앱 복귀. 5초 안 중복은 건너뛴다(force 면 바로)
    func refresh(force: Bool = false) async {
        if loading { return }
        if !force && Date().timeIntervalSince(loadedAt) < 5 { return }
        loading = true
        defer { loading = false }
        let r = await GroupApi.get("/api/group/board-summary")
        guard GroupApi.isOk(r) else { return }
        let reply = GroupApi.decode(GroupBoardSummaryReply.self, r)
        loadedAt = Date()
        if reply?.group == true, let id = reply?.groupId, let b = reply?.boards {
            groupId = id
            boards = b
        } else {
            groupId = nil
            boards = [:]
        }
    }

    func count(_ board: String) -> Int? {
        guard groupId != nil else { return nil }
        return boards[board]?.count
    }

    func unread(_ board: String) -> Bool {
        _ = marks
        guard let g = groupId, let stat = boards[board] else { return false }
        return GroupBoardUnread.isUnread(latestOtherAt: stat.latestOtherAt, lastRead: defaults.string(forKey: GroupBoardUnread.readKey(groupId: g, board: board)))
    }

    /// 칸을 열었다 — 지금 본 남의 마지막 글까지 읽은 것으로 적는다
    func markRead(_ board: String) {
        guard let g = groupId, let latest = boards[board]?.latestOtherAt else { return }
        let key = GroupBoardUnread.readKey(groupId: g, board: board)
        if defaults.string(forKey: key) == latest { return }
        defaults.set(latest, forKey: key)
        marks += 1
    }
}

/// 게시판 글·답의 작성 시각 「2026년 12월 10일 14:05」 — 각주 크기(웹 PostTime)
struct GroupPostTime: View {
    let iso: String?
    var body: some View {
        let label = GroupDate.postTime(iso)
        if !label.isEmpty {
            Text(label).font(.footnote).foregroundStyle(Bq.muted)
        }
    }
}
