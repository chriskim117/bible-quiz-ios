import Foundation

// 응답 모양 — 서버 app/api/group(계약 group.json)·lib/meeting-server.ts·components/group/meeting-types.ts,
// 안드로이드 Group.kt·GroupMeeting.kt·GroupBoard.kt 의 데이터 클래스와 같다. 모르는 필드는 무시하고, 없어도 되는 필드는 옵셔널.

// MARK: 우리 모임(GET /api/group)

struct GroupForestTree: Decodable, Equatable {
    let nickname: String
    var role: String?
    var isMe: Bool?
    var totalPlanted: Int?
    /// 아래 셋은 내 것에만 온다(서버가 남의 숫자 칸을 보내지 않는다, 2026-09-15 계약)
    var fruits: Int?
    var monthActiveVerses: Int?
    var monthDawnDays: Int?
    /// 남의 항목에만 온다
    var growing: Bool?
}

struct GroupForestTotals: Decodable, Equatable {
    var trees: Int?
    var fruits: Int?
    var activeVerses: Int?
    var dawnDays: Int?
    var wateredMembers: Int?
    var since: String?
}

struct GroupGoalProgress: Decodable, Equatable {
    let bookId: Int
    let bookName: String
    let chapter: Int
    var planted: Int?
    var total: Int?
}

struct GroupProgressRow: Decodable, Equatable {
    let nickname: String
    var role: String?
    var isMe: Bool?
    var goalVerses: Int?
    var quietDays: Int?
}

struct GroupProgressBoard: Decodable, Equatable {
    var goalLabel: String?
    var done: Int?
    var total: Int?
    var rows: [GroupProgressRow]?
}

struct GroupGbPlayer: Decodable, Equatable {
    let name: String
    var score: Int?
}

struct GroupGoldenbellRecord: Decodable, Equatable, Identifiable {
    let id: String
    var scopeLabel: String?
    var rounds: Int?
    var playerCount: Int?
    let playedAt: String
    var players: [GroupGbPlayer]?
}

struct GroupGoldenbellPage: Decodable, Equatable {
    var records: [GroupGoldenbellRecord]?
    var page: Int?
    var pageCount: Int?
    var total: Int?
}

struct GroupMemberRow: Decodable, Equatable, Identifiable {
    let id: String
    let nickname: String
    var joinedAt: String?
}

struct GroupInfo: Decodable, Equatable {
    var id: String?
    let name: String
    var inviteCode: String?
    var maxMembers: Int?
    /// 이 모임 인원(리더 포함) — 조원도 받는다(12-11). 옛 서버면 없다 → 명단+1
    var memberCount: Int?
    /// 조원 정원(리더 제외) — 조원도 받는다(12-30)
    var capacity: Int?
    /// 게시판별 알림(12-30) — 옛 서버면 없다 → 한 줄을 숨기고 공유 게시판의 종 단추를 보인다
    var boardPush: GroupBoardPush?
    var members: [GroupMemberRow]?
    var leaderNickname: String?
    var forest: [GroupForestTree]?
    var forestTotals: GroupForestTotals?
    var goal: GroupGoalProgress?
    var progress: GroupProgressBoard?
    var goldenbell: [GroupGoldenbellRecord]?
}

/// 내 모임 하나(고르기 탭) — 2026-11-26 부터 합쳐 groupLimit(3) 개까지
struct GroupTab: Decodable, Equatable, Identifiable {
    let id: String
    let name: String
    var role: String?
}

struct GroupStatus: Decodable, Equatable {
    var role: String?
    var loggedIn: Bool?
    var group: GroupInfo?
    var groups: [GroupTab]?
    var groupLimit: Int?
    var selectedGroupId: String?

    var roleValue: String { role ?? "none" }
    var isIn: Bool { loggedIn == true && group != nil && (roleValue == "leader" || roleValue == "member") }
}

struct GroupSubscriptionFlag: Decodable, Equatable { var active: Bool? }

struct GroupMemberCard: Decodable, Equatable {
    let nickname: String
    var isLeader: Bool?
    var joinedAt: String?
    var activeDays: Int?
    var lastActiveDay: String?
    var lastActiveShared: Bool?
    var talents: Int?
    var quizzes: Int?
    var subscription: GroupSubscriptionFlag?
}

struct GroupJoinReply: Decodable { var name: String?; var id: String? }
struct GroupCreateReply: Decodable { var id: String?; var name: String? }
struct GroupRotateReply: Decodable, Equatable { var inviteCode: String?; var inviteExpiresAt: String? }

// MARK: 이번 주 모임(/api/group/weekly-plan·meeting·qt·comments)

struct GroupPlanVerse: Decodable, Equatable, Identifiable {
    let id: Int
    let verse: Int
    var verseEnd: Int?
    var text: String?
}

struct GroupPlanQuestion: Decodable, Equatable {
    let key: String
    var label: String?
    let question: String
}

struct GroupPlanGoal: Decodable, Equatable {
    let bookId: Int
    let chapter: Int
    var bookName: String?
}

struct GroupPlanSnapshot: Decodable, Equatable {
    let goalId: String
    var revision: Int?
    var title: String?
    let goal: GroupPlanGoal
    var verses: [GroupPlanVerse]?
    var questions: [GroupPlanQuestion]?
    var recitationVerseIds: [Int]?
}

struct GroupWeeklyPlanView: Decodable, Equatable {
    var snapshot: GroupPlanSnapshot?
    var canEdit: Bool?
    var leaderNeedsSubscription: Bool?
}

struct GroupMeetingCounts: Decodable, Equatable {
    var attended: Int?
    var qtAnswers: Int?
    var discussionAnswers: Int?
    var prayers: Int?
}

struct GroupMeetingSummary: Decodable, Equatable {
    var attended: Int?
    var qtAnswers: Int?
    var discussionAnswers: Int?
    var prayers: Int?
    var total: Int?
}

struct GroupAttendance: Decodable, Equatable {
    let who: String
    var checkedAt: String?
}

struct GroupMeetingMine: Decodable, Equatable { var attended: Bool? }

struct GroupMeetingSession: Decodable, Equatable {
    let id: String
    let step: String
    var stepLabel: String?
    var bookId: Int?
    var chapter: Int?
    var startedAt: String?
    var expiresAt: String?
    var endedAt: String?
    var attendCode: String?
    var attendance: [GroupAttendance]?
    var counts: GroupMeetingCounts?
    var notifiedAt: String?
    var planSnapshot: GroupPlanSnapshot?
    var mine: GroupMeetingMine?
}

struct GroupMeetingHistoryItem: Decodable, Equatable, Identifiable {
    let id: String
    var bookId: Int?
    var chapter: Int?
    var startedAt: String?
    var endedAt: String?
    var summary: GroupMeetingSummary?
}

struct GroupMeetingStep: Decodable, Equatable {
    let key: String
    let label: String
}

struct GroupSchedule: Decodable, Equatable {
    var weekday: Int?
    var time: String?
    var label: String?
    var nextAt: String?
    var nextLabel: String?
    var inDays: Int?
}

struct GroupMeetingGoal: Decodable, Equatable {
    let bookId: Int
    let chapter: Int
}

struct GroupMeetingState: Decodable, Equatable {
    var role: String?
    var goal: GroupMeetingGoal?
    var steps: [GroupMeetingStep]?
    var session: GroupMeetingSession?
    var last: GroupMeetingHistoryItem?
    var history: [GroupMeetingHistoryItem]?
    var schedule: GroupSchedule?
    var scheduleNotice: String?
}

struct GroupQtVerse: Decodable, Equatable, Identifiable {
    let id: Int
    let label: String
    let text: String
}

struct GroupQtRange: Decodable, Equatable {
    let bookId: Int
    let chapter: Int
    var fromVerse: Int?
    var toVerse: Int?
    let label: String
}

struct GroupQtAnswer: Decodable, Equatable, Identifiable {
    let id: String
    let content: String
    let author: String
    var createdAt: String?
    var mine: Bool?
}

struct GroupQtMine: Decodable, Equatable { let id: String; let content: String }
struct GroupNextRange: Decodable, Equatable { let label: String }
struct GroupQtCycle: Decodable, Equatable { let nextRangeAt: String; var nextRange: GroupNextRange? }
struct GroupQtGoal: Decodable, Equatable { let bookId: Int; let chapter: Int; let bookName: String }

struct GroupQtView: Decodable, Equatable {
    var goal: GroupQtGoal?
    var code: String?
    var error: String?
    var range: GroupQtRange?
    var verses: [GroupQtVerse]?
    var questions: [GroupPlanQuestion]?
    var cycle: GroupQtCycle?
    var answers: [GroupQtAnswer]?
    var mine: GroupQtMine?
}

struct GroupBoardAnswer: Decodable, Equatable, Identifiable {
    let id: String
    let content: String
    let author: String
    var authorCode: String?
    var createdAt: String?
}

struct GroupAnswersMeta: Decodable, Equatable {
    var page: Int?
    var pageSize: Int?
    var total: Int?
    var pageCount: Int?
}

struct GroupComment: Decodable, Equatable, Identifiable {
    let id: String
    let kind: String
    let content: String
    var createdAt: String?
    var editedAt: String?
    var verseId: Int?
    var reference: String?
    var author: String?
    var authorCode: String?
    var mine: Bool?
    var answers: [GroupBoardAnswer]?
    var answersMeta: GroupAnswersMeta?
    var reactions: [String: Int]?
    var myReaction: String?
}

struct GroupCommentsPage: Decodable, Equatable {
    var group: Bool?
    var comments: [GroupComment]?
    var page: Int?
    var total: Int?
    var pageCount: Int?
}

/// 게시판 한 칸의 지금 쪽(구절 토론·기도 제목, 서버 5개씩) — GET /api/group/comments?board=
struct GroupBoardList: Equatable {
    var comments: [GroupComment]
    var page: Int
    var pageCount: Int
    var total: Int
}

struct GroupScheduleSaved: Decodable { var scheduleNotice: String? }
struct GroupEndReply: Decodable { var summary: GroupMeetingSummary? }
struct GroupNotifyReply: Decodable, Equatable { var sent: Int?; var noPush: Int? }

// MARK: 문장 규칙 — 웹 app/group/page.tsx 와 안드로이드 GroupText

enum GroupText {
    /// 손님 로그인 — 마치면 모임으로(안드로이드 Group.kt), 모임 시간 손님은 모임 시간으로(GroupMeetingScreen.kt)
    static let guestLoginPath = "/login?next=%2Fgroup"
    static let meetingLoginPath = "/login?next=%2Fgroup%2Fmeeting"
    static let minMembers = 3
    static let maxMembers = 20 // 12-11 사용자: 상한 10→20, 만든 뒤에도 리더가 바꾼다
    static let defaultMembers = 8
    static let forestPageSize = 6

    /// 남의 나무는 한 그림(🌿) — 그림이 활동량을 말하면 숫자를 지운 뜻이 없다. 내 나무만 사실대로 자란다.
    static func treeIcon(_ t: GroupForestTree) -> String {
        if t.isMe != true { return "🌿" }
        if (t.fruits ?? 0) >= 3 { return "🌳" }
        if (t.monthActiveVerses ?? 0) >= 3 { return "🌿" }
        if (t.monthActiveVerses ?? 0) >= 1 { return "🌱" }
        return "🍂"
    }

    static func quietLabel(_ quietDays: Int?) -> String {
        switch quietDays {
        case nil: return "아직 시작 전"
        case 0?: return "오늘 다녀감"
        case 1?: return "어제 다녀감"
        case let n?: return "\(n)일째 소식 없음"
        }
    }

    static func progressIcon(_ r: GroupProgressRow) -> String {
        if (r.goalVerses ?? 0) > 0 { return "✅" }
        if let q = r.quietDays, q >= 3 { return "🕯️" }
        return "⬜"
    }

    /// 나눔 게시판 접힘 표지 — 글 수를 모르는 동안은 숫자 없이
    static func boardHint(_ count: Int?) -> String {
        switch count {
        case nil: return "나눔 글·질문 · 내 글은 고치거나 내릴 수 있어요"
        case 0?: return bqCopy("아직 나눔 글이 없어요 · 먼저 남겨 보세요")
        case let n?: return "나눔 글 \(n) · 내 글은 고치거나 내릴 수 있어요"
        }
    }

    static func limitLine(limit: Int, count: Int) -> String { "모임은 \(limit)개까지 함께할 수 있어요 · 지금 \(count)개" }
    static func transferConfirm(_ nickname: String) -> String { "\(nickname)님에게 리더를 넘길까요? 넘기면 나는 이 모임의 조원이 되고, 목표 정하기·초대·모임 진행은 새 리더가 해요." }
    static func transferDone(_ nickname: String) -> String { "\(nickname)님이 이제 리더예요. 나는 조원으로 함께해요." }
    static var closeBody: String { bqCopy("닫으면 나와 조원 모두의 화면에서 이 모임이 사라지고 초대 링크도 더는 쓸 수 없어요. 다시 열 수 없어요. 모임을 이어 가고 싶다면 위 조원 목록에서 「리더 넘기기」를 해 주세요.") }
    static func closeAsk(_ groupName: String) -> String { "확인을 위해 모임 이름 「\(groupName)」을 그대로 적어 주세요" }
    static func closeDone(_ groupName: String) -> String { "\"\(groupName)\" 모임을 닫았어요." }

    /// 서버(DELETE /api/group)와 같은 비교 — 공백은 하나로 본다
    static func sameName(_ a: String, _ b: String) -> Bool { norm(a) == norm(b) }
    private static func norm(_ s: String) -> String {
        s.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    }

    static func inviteText(_ groupName: String?) -> String {
        if let n = groupName, !n.isEmpty { return "\(n)에 초대합니다" }
        return bqCopy("모임에 초대합니다")
    }

    /// 조원 카드 여섯 줄 — 마지막 접속은 공개+기록/공개+없음/비공개 셋을 가른다(줄을 지우지 않는다)
    static func cardRows(_ c: GroupMemberCard) -> [(String, String)] {
        let last: String
        if c.lastActiveShared == false { last = "비공개" }
        else if let d = c.lastActiveDay { last = GroupDate.label(d) }
        else { last = "기록 없음" }
        return [
            ("가입일", GroupDate.label(c.joinedAt ?? "")),
            ("접속한 날", "\(GroupDate.number(c.activeDays ?? 0))일"),
            ("마지막 접속", last),
            ("달란트", GroupDate.number(c.talents ?? 0)),
            ("푼 퀴즈", "\(GroupDate.number(c.quizzes ?? 0))개"),
            ("구독", c.subscription != nil ? "구독 중" : "구독하지 않음"),
        ]
    }

    static let cardFootnote = "여기 적힌 여섯 가지가 보이는 전부예요 — 가입일·접속한 날 수·마지막 접속일·달란트·푼 문제 수·구독 여부. 구독 상품 이름과 결제 상태는 보이지 않아요. 마지막 접속일은 내 계정에서 보이지 않게 할 수 있어요. 이메일·전화번호·이름도 아무에게도 보이지 않고, 접속 기록은 날짜만 남겨요. 같은 모임 사람에게만 보여요."

    /// 웹 GOLDENBELL_STEPS(components/GoldenbellHowTo.tsx)
    static var goldenbellSteps: [(String, String)] { [
        ("🔑", bqCopy("진행자가 방을 열면 6자리 참여 코드가 나와요. (로그인한 회원이면 누구나 무료로 열 수 있어요)")),
        ("📱", "참가자는 코드와 이름을 넣고 자기 폰으로 입장해요. 한 방에 최대 300명까지 함께해요."),
        ("❓", "진행자가 시작을 누르면 사지선다 문제가 나와요. 한 문제는 20초예요."),
        ("⚡", "참가자는 보기 하나를 골라요. 제출은 한 번뿐이고, 빨리 맞힐수록 점수가 높아요."),
        ("✅", "진행자가 '정답 공개'를 누르면 점수가 반영돼요. '다음 문제'로 계속 이어 가요."),
        ("🏆", "종료하면 1·2·3위 입상자가 기록으로 남아요."),
    ] }

}
