import XCTest
@testable import BibleQuizNote

/// 모임(우리 모임·이번 주 모임·나눔 게시판) 응답 디코딩과 문장 규칙 — 안드로이드 GroupTest 와 같은 기대값.
final class GroupTests: XCTestCase {
    func testStatusDecodesMultiGroupResponse() throws {
        let json = """
        {"role":"leader","loggedIn":true,"groupLimit":3,"selectedGroupId":"cmgroup0001aa",
         "groups":[{"id":"cmgroup0001aa","name":"청년부 3조","role":"leader"},{"id":"cmgroup0002bb","name":"수요 기도회","role":"member"}],
         "group":{"id":"cmgroup0001aa","name":"청년부 3조","inviteCode":"ab12cd","maxMembers":8,
           "members":[{"id":"m1","nickname":"양1","joinedAt":"2026-11-01T00:00:00.000Z"}],
           "forest":[{"nickname":"나","role":"leader","isMe":true,"totalPlanted":4,"fruits":3,"monthActiveVerses":2,"monthDawnDays":1},
                     {"nickname":"양1","role":"member","isMe":false,"growing":true}],
           "forestTotals":{"trees":2,"fruits":3,"activeVerses":5,"dawnDays":1,"wateredMembers":2,"since":"2026-11-01"},
           "goal":{"bookId":43,"bookName":"요한복음","chapter":3,"planted":2,"total":36},
           "progress":{"goalLabel":"요한복음 3장","done":1,"total":2,"rows":[{"nickname":"나","role":"leader","isMe":true,"goalVerses":2,"quietDays":0}]},
           "goldenbell":[{"id":"gb1","scopeLabel":null,"rounds":5,"playerCount":7,"playedAt":"2026-11-20T11:05:00.000Z","players":[{"name":"하늘","score":4200}]}],
           "futureField":1}}
        """.data(using: .utf8)!
        let s = try JSONDecoder().decode(GroupStatus.self, from: json)
        XCTAssertTrue(s.isIn)
        XCTAssertEqual(s.groups?.count, 2)
        XCTAssertEqual(s.group?.goal?.bookName, "요한복음")
        XCTAssertEqual(GroupText.treeIcon(s.group!.forest![0]), "🌳")
        XCTAssertEqual(GroupText.treeIcon(s.group!.forest![1]), "🌿")
        XCTAssertEqual(s.group?.goldenbell?.first?.players?.first?.score, 4200)
    }

    func testGuestStatusIsNotIn() throws {
        let s = try JSONDecoder().decode(GroupStatus.self, from: #"{"role":"none","loggedIn":false}"#.data(using: .utf8)!)
        XCTAssertFalse(s.isIn)
        XCTAssertEqual(s.roleValue, "none")
        XCTAssertNil(s.groups)
    }

    func testMemberCardRows() throws {
        let json = #"{"nickname":"양1","isLeader":false,"joinedAt":"2026-09-01T03:00:00.000Z","activeDays":1234,"lastActiveDay":"2026-11-26","lastActiveShared":true,"talents":15,"quizzes":42,"subscription":null}"#
        let c = try JSONDecoder().decode(GroupMemberCard.self, from: json.data(using: .utf8)!)
        let rows = GroupText.cardRows(c)
        XCTAssertEqual(rows.map(\.0), ["가입일", "접속한 날", "마지막 접속", "달란트", "푼 퀴즈", "구독"])
        XCTAssertEqual(rows[0].1, "2026년 9월 1일")
        XCTAssertEqual(rows[1].1, "1,234일")
        XCTAssertEqual(rows[2].1, "2026년 11월 26일")
        XCTAssertEqual(rows[5].1, "구독하지 않음")
        var hidden = c
        hidden.lastActiveShared = false
        XCTAssertEqual(GroupText.cardRows(hidden)[2].1, "비공개")
    }

    func testTextRules() {
        XCTAssertEqual(GroupText.quietLabel(nil), "아직 시작 전")
        XCTAssertEqual(GroupText.quietLabel(0), "오늘 다녀감")
        XCTAssertEqual(GroupText.quietLabel(1), "어제 다녀감")
        XCTAssertEqual(GroupText.quietLabel(5), "5일째 소식 없음")
        XCTAssertEqual(GroupText.boardHint(nil), "나눔 글·질문 · 내 글은 고치거나 내릴 수 있어요")
        XCTAssertEqual(GroupText.boardHint(3), "나눔 글 3 · 내 글은 고치거나 내릴 수 있어요")
        XCTAssertTrue(GroupText.sameName("  청년부   3조 ", "청년부 3조"))
        XCTAssertFalse(GroupText.sameName("청년부 4조", "청년부 3조"))
        XCTAssertEqual(GroupText.limitLine(limit: 3, count: 2), "모임은 3개까지 함께할 수 있어요 · 지금 2개")
        XCTAssertEqual(GroupText.progressIcon(GroupProgressRow(nickname: "a", goalVerses: 0, quietDays: 4)), "🕯️")
    }

    func testSelectionHeaderIsSentOnlyWhenValid() {
        XCTAssertTrue(GroupSelection.valid("cmgroup0001aa"))
        XCTAssertFalse(GroupSelection.valid("short"))
        XCTAssertFalse(GroupSelection.valid("has space here"))
        let api = ApiClient(origin: URL(string: "https://play.biblequiznote.com")!)
        let req = GroupApi.makeRequest("/api/group", method: "DELETE", body: ["confirmName": "청년부 3조"], api: api, selected: "cmgroup0001aa")
        XCTAssertEqual(req.value(forHTTPHeaderField: "x-bq-group"), "cmgroup0001aa")
        XCTAssertEqual(req.value(forHTTPHeaderField: "Origin"), "https://play.biblequiznote.com")
        XCTAssertEqual(req.httpMethod, "DELETE")
        XCTAssertNotNil(req.httpBody)
        let none = GroupApi.makeRequest("/api/group", method: "GET", body: nil, api: api, selected: nil)
        XCTAssertNil(none.value(forHTTPHeaderField: "x-bq-group"))
    }

    func testPollBackoff() {
        XCTAssertEqual(GroupPollBackoff.delayMs(base: 1500, failures: 0), 1500)
        XCTAssertEqual(GroupPollBackoff.delayMs(base: 1500, failures: 1), 3000)
        XCTAssertEqual(GroupPollBackoff.delayMs(base: 1500, failures: 3), 12000)
        XCTAssertEqual(GroupPollBackoff.delayMs(base: 1500, failures: 20), 15000)
        XCTAssertEqual(GroupPollBackoff.delayMs(base: 3000, failures: 2), 12000)
    }

    func testMeetingDecodes() throws {
        let json = """
        {"role":"member","goal":{"bookId":43,"chapter":3},"steps":[{"key":"attend","label":"참석"},{"key":"read","label":"함께 읽기"}],
         "session":{"id":"s1","step":"qt","stepLabel":"큐티 나눔","bookId":43,"chapter":3,"startedAt":"2026-11-27T10:00:00.000Z","expiresAt":"2026-11-27T13:00:00.000Z",
           "attendCode":null,"attendance":[{"who":"양1","checkedAt":"2026-11-27T10:01:00.000Z"}],"counts":{"attended":1,"qtAnswers":0,"discussionAnswers":0,"prayers":0},
           "mine":{"attended":true}},
         "last":null,"history":[],"schedule":null,"scheduleNotice":""}
        """.data(using: .utf8)!
        let v = try JSONDecoder().decode(GroupMeetingState.self, from: json)
        XCTAssertEqual(v.session?.mine?.attended, true)
        XCTAssertEqual(GroupMeetingSteps.next("prayer"), "done")
        XCTAssertNil(GroupMeetingSteps.next("done"))
        XCTAssertEqual(GroupMeetingSteps.state(1, current: "qt"), "done")
        XCTAssertEqual(GroupMeetingSteps.state(2, current: "qt"), "current")
    }

    func testCommentsAndBoardDecode() throws {
        let json = """
        {"group":true,"total":1,"page":0,"pageCount":1,"counts":{"notes":1,"answered":0,"heard":2},
         "comments":[{"id":"c1","kind":"question","content":"질문","createdAt":"2026-11-27T01:00:00.000Z","editedAt":null,"verseId":45318,"reference":"요 3:16",
           "author":"양1","authorCode":"AB12CD34","mine":false,"answers":[{"id":"a1","content":"답","author":"양2","createdAt":"2026-11-27T02:00:00.000Z"}],
           "answersMeta":{"page":0,"pageSize":3,"total":1,"pageCount":1},"reactions":{"amen":2},"myReaction":null}]}
        """.data(using: .utf8)!
        let p = try JSONDecoder().decode(GroupBoardPage.self, from: json)
        let list = p.comments ?? []
        XCTAssertEqual(list.first?.reactions?["amen"], 2)
        let before = GroupBoardText.millis("2026-11-27T00:30:00.000Z")!
        XCTAssertEqual(GroupBoardText.countNew(list, readAt: before), 2)
        XCTAssertEqual(GroupBoardText.countNew(list, readAt: nil), 0)
        XCTAssertEqual(GroupBoardText.newest(list), GroupBoardText.millis("2026-11-27T02:00:00.000Z"))
        XCTAssertEqual(GroupBoardText.monthTabLabel(newCount: 120, onMonth: false), "이번 달 나눔 · 새 소식 99+")
        XCTAssertEqual(GroupBoardText.monthTabLabel(newCount: 3, onMonth: true), "이번 달 나눔")
    }

    func testRelayAndRecitationDecode() throws {
        let relay = try JSONDecoder().decode(GroupRelayReply.self, from: #"{"premium":false,"relay":{"id":"r1","title":"시편 23편","slots":[{"id":"s1","verseId":1,"verseNo":1,"who":null,"mine":false,"done":false,"stalled":false}],"total":6,"done":0,"open":6,"iHaveSlot":false,"stalled":0,"staleDays":7,"canReclaim":false}}"#.data(using: .utf8)!)
        XCTAssertEqual(relay.relay?.slots?.count, 1)
        let rec = try JSONDecoder().decode(GroupRecitationBoard.self, from: #"{"pending":[{"id":"p1","who":"양1","score":88,"reference":"요 3:16","diff":[{"text":"하나님이","same":true},{"text":"세상을","said":"세상","same":false}]}],"mine":[],"pendingMeta":{"page":0,"pageCount":1,"total":1},"mineMeta":{"page":0,"pageCount":1,"total":0}}"#.data(using: .utf8)!)
        XCTAssertEqual(rec.pending?.first?.diff?.last?.same, false)
    }

    func testHiddenAuthorsStayOnThisDevice() {
        let d = UserDefaults(suiteName: "group-tests")!
        d.removePersistentDomain(forName: "group-tests")
        let prefs = GroupBoardPrefs(defaults: d)
        XCTAssertTrue(prefs.hide("AB12CD34"))
        XCTAssertFalse(prefs.hide("bad code!"))
        XCTAssertEqual(prefs.hidden(), ["AB12CD34"])
        prefs.show("AB12CD34")
        XCTAssertEqual(prefs.hidden(), [])
    }

    func testDateLabels() {
        XCTAssertEqual(GroupDate.label("2026-09-01"), "2026년 9월 1일")
        XCTAssertEqual(GroupDate.label("2026-08-31T16:00:00.000Z"), "2026년 9월 1일")
        XCTAssertEqual(GroupDate.monthDay("2026-09-27T03:00:00Z"), "9월 27일")
        XCTAssertEqual(GroupMeetingClock.timeLabel("05:00"), "오전 05:00")
        XCTAssertEqual(GroupMeetingClock.timeLabel("12:30"), "오후 12:30")
    }

    private struct PreviewCase: Decodable {
        let now: String
        let schedule: GroupMeetingClock.Schedule
        let preview: String
    }

    /// 웹 lib/meeting.ts 가 만든 기대값(안드로이드 시험과 같은 meeting-preview-cases.json)을 전수 대조한다
    func testMeetingPreviewMatchesWeb() throws {
        let cases = try JSONDecoder().decode([PreviewCase].self, from: Self.previewCases.data(using: .utf8)!)
        XCTAssertEqual(cases.count, 66)
        for c in cases {
            let now = GroupDate.instant(c.now)!
            XCTAssertEqual(GroupMeetingClock.preview(c.schedule, now: now), c.preview, "\(c.now) \(c.schedule)")
        }
    }

    static let previewCases = #"""
[{"now":"2026-09-30T10:00:00Z","schedule":{"weekday":3,"time":"05:00"},"preview":"이대로 저장하면 다음 모임은 10월 7일 (수) 오전 5:00 · 7일 뒤"},{"now":"2026-09-30T10:00:00Z","schedule":{"weekday":0,"time":"11:00"},"preview":"이대로 저장하면 다음 모임은 10월 4일 (일) 오전 11:00 · 4일 뒤"},{"now":"2026-09-30T10:00:00Z","schedule":{"weekday":2,"time":"06:00"},"preview":"이대로 저장하면 다음 모임은 10월 6일 (화) 오전 6:00 · 6일 뒤"},{"now":"2026-09-30T10:00:00Z","schedule":{"weekday":6,"time":"23:30"},"preview":"이대로 저장하면 다음 모임은 10월 3일 (토) 오후 11:30 · 3일 뒤"},{"now":"2026-09-30T10:00:00Z","schedule":{"weekday":3,"time":"05:00","interval":2,"anchor":"2026-09-16"},"preview":"이대로 저장하면 다음 모임은 10월 14일 (수) 오전 5:00 · 14일 뒤"},{"now":"2026-09-30T10:00:00Z","schedule":{"weekday":3,"time":"05:00","interval":2,"anchor":"2026-09-23"},"preview":"이대로 저장하면 다음 모임은 10월 7일 (수) 오전 5:00 · 7일 뒤"},{"now":"2026-09-30T10:00:00Z","schedule":{"weekday":5,"time":"20:00","interval":2,"anchor":"2026-01-02"},"preview":"이대로 저장하면 다음 모임은 10월 9일 (금) 오후 8:00 · 9일 뒤"},{"now":"2026-09-30T10:00:00Z","schedule":{"weekday":3,"time":"05:00","nthWeek":1},"preview":"이대로 저장하면 다음 모임은 10월 7일 (수) 오전 5:00 · 7일 뒤"},{"now":"2026-09-30T10:00:00Z","schedule":{"weekday":0,"time":"14:00","nthWeek":3},"preview":"이대로 저장하면 다음 모임은 10월 18일 (일) 오후 2:00 · 18일 뒤"},{"now":"2026-09-30T10:00:00Z","schedule":{"weekday":5,"time":"19:30","nthWeek":5},"preview":"이대로 저장하면 다음 모임은 10월 30일 (금) 오후 7:30 · 30일 뒤"},{"now":"2026-09-30T10:00:00Z","schedule":{"weekday":1,"time":"07:00","nthWeek":-1},"preview":"이대로 저장하면 다음 모임은 10월 26일 (월) 오전 7:00 · 26일 뒤"},{"now":"2026-09-29T19:30:00Z","schedule":{"weekday":3,"time":"05:00"},"preview":"이대로 저장하면 다음 모임은 9월 30일 (수) 오전 5:00 · 오늘"},{"now":"2026-09-29T19:30:00Z","schedule":{"weekday":0,"time":"11:00"},"preview":"이대로 저장하면 다음 모임은 10월 4일 (일) 오전 11:00 · 4일 뒤"},{"now":"2026-09-29T19:30:00Z","schedule":{"weekday":2,"time":"06:00"},"preview":"이대로 저장하면 다음 모임은 10월 6일 (화) 오전 6:00 · 6일 뒤"},{"now":"2026-09-29T19:30:00Z","schedule":{"weekday":6,"time":"23:30"},"preview":"이대로 저장하면 다음 모임은 10월 3일 (토) 오후 11:30 · 3일 뒤"},{"now":"2026-09-29T19:30:00Z","schedule":{"weekday":3,"time":"05:00","interval":2,"anchor":"2026-09-16"},"preview":"이대로 저장하면 다음 모임은 9월 30일 (수) 오전 5:00 · 오늘"},{"now":"2026-09-29T19:30:00Z","schedule":{"weekday":3,"time":"05:00","interval":2,"anchor":"2026-09-23"},"preview":"이대로 저장하면 다음 모임은 10월 7일 (수) 오전 5:00 · 7일 뒤"},{"now":"2026-09-29T19:30:00Z","schedule":{"weekday":5,"time":"20:00","interval":2,"anchor":"2026-01-02"},"preview":"이대로 저장하면 다음 모임은 10월 9일 (금) 오후 8:00 · 9일 뒤"},{"now":"2026-09-29T19:30:00Z","schedule":{"weekday":3,"time":"05:00","nthWeek":1},"preview":"이대로 저장하면 다음 모임은 10월 7일 (수) 오전 5:00 · 7일 뒤"},{"now":"2026-09-29T19:30:00Z","schedule":{"weekday":0,"time":"14:00","nthWeek":3},"preview":"이대로 저장하면 다음 모임은 10월 18일 (일) 오후 2:00 · 18일 뒤"},{"now":"2026-09-29T19:30:00Z","schedule":{"weekday":5,"time":"19:30","nthWeek":5},"preview":"이대로 저장하면 다음 모임은 10월 30일 (금) 오후 7:30 · 30일 뒤"},{"now":"2026-09-29T19:30:00Z","schedule":{"weekday":1,"time":"07:00","nthWeek":-1},"preview":"이대로 저장하면 다음 모임은 10월 26일 (월) 오전 7:00 · 26일 뒤"},{"now":"2026-09-29T20:30:00Z","schedule":{"weekday":3,"time":"05:00"},"preview":"이대로 저장하면 다음 모임은 10월 7일 (수) 오전 5:00 · 7일 뒤"},{"now":"2026-09-29T20:30:00Z","schedule":{"weekday":0,"time":"11:00"},"preview":"이대로 저장하면 다음 모임은 10월 4일 (일) 오전 11:00 · 4일 뒤"},{"now":"2026-09-29T20:30:00Z","schedule":{"weekday":2,"time":"06:00"},"preview":"이대로 저장하면 다음 모임은 10월 6일 (화) 오전 6:00 · 6일 뒤"},{"now":"2026-09-29T20:30:00Z","schedule":{"weekday":6,"time":"23:30"},"preview":"이대로 저장하면 다음 모임은 10월 3일 (토) 오후 11:30 · 3일 뒤"},{"now":"2026-09-29T20:30:00Z","schedule":{"weekday":3,"time":"05:00","interval":2,"anchor":"2026-09-16"},"preview":"이대로 저장하면 다음 모임은 10월 14일 (수) 오전 5:00 · 14일 뒤"},{"now":"2026-09-29T20:30:00Z","schedule":{"weekday":3,"time":"05:00","interval":2,"anchor":"2026-09-23"},"preview":"이대로 저장하면 다음 모임은 10월 7일 (수) 오전 5:00 · 7일 뒤"},{"now":"2026-09-29T20:30:00Z","schedule":{"weekday":5,"time":"20:00","interval":2,"anchor":"2026-01-02"},"preview":"이대로 저장하면 다음 모임은 10월 9일 (금) 오후 8:00 · 9일 뒤"},{"now":"2026-09-29T20:30:00Z","schedule":{"weekday":3,"time":"05:00","nthWeek":1},"preview":"이대로 저장하면 다음 모임은 10월 7일 (수) 오전 5:00 · 7일 뒤"},{"now":"2026-09-29T20:30:00Z","schedule":{"weekday":0,"time":"14:00","nthWeek":3},"preview":"이대로 저장하면 다음 모임은 10월 18일 (일) 오후 2:00 · 18일 뒤"},{"now":"2026-09-29T20:30:00Z","schedule":{"weekday":5,"time":"19:30","nthWeek":5},"preview":"이대로 저장하면 다음 모임은 10월 30일 (금) 오후 7:30 · 30일 뒤"},{"now":"2026-09-29T20:30:00Z","schedule":{"weekday":1,"time":"07:00","nthWeek":-1},"preview":"이대로 저장하면 다음 모임은 10월 26일 (월) 오전 7:00 · 26일 뒤"},{"now":"2026-03-30T21:00:00Z","schedule":{"weekday":3,"time":"05:00"},"preview":"이대로 저장하면 다음 모임은 4월 1일 (수) 오전 5:00 · 내일"},{"now":"2026-03-30T21:00:00Z","schedule":{"weekday":0,"time":"11:00"},"preview":"이대로 저장하면 다음 모임은 4월 5일 (일) 오전 11:00 · 5일 뒤"},{"now":"2026-03-30T21:00:00Z","schedule":{"weekday":2,"time":"06:00"},"preview":"이대로 저장하면 다음 모임은 4월 7일 (화) 오전 6:00 · 7일 뒤"},{"now":"2026-03-30T21:00:00Z","schedule":{"weekday":6,"time":"23:30"},"preview":"이대로 저장하면 다음 모임은 4월 4일 (토) 오후 11:30 · 4일 뒤"},{"now":"2026-03-30T21:00:00Z","schedule":{"weekday":3,"time":"05:00","interval":2,"anchor":"2026-09-16"},"preview":"이대로 저장하면 다음 모임은 4월 1일 (수) 오전 5:00 · 내일"},{"now":"2026-03-30T21:00:00Z","schedule":{"weekday":3,"time":"05:00","interval":2,"anchor":"2026-09-23"},"preview":"이대로 저장하면 다음 모임은 4월 8일 (수) 오전 5:00 · 8일 뒤"},{"now":"2026-03-30T21:00:00Z","schedule":{"weekday":5,"time":"20:00","interval":2,"anchor":"2026-01-02"},"preview":"이대로 저장하면 다음 모임은 4월 10일 (금) 오후 8:00 · 10일 뒤"},{"now":"2026-03-30T21:00:00Z","schedule":{"weekday":3,"time":"05:00","nthWeek":1},"preview":"이대로 저장하면 다음 모임은 4월 1일 (수) 오전 5:00 · 내일"},{"now":"2026-03-30T21:00:00Z","schedule":{"weekday":0,"time":"14:00","nthWeek":3},"preview":"이대로 저장하면 다음 모임은 4월 19일 (일) 오후 2:00 · 19일 뒤"},{"now":"2026-03-30T21:00:00Z","schedule":{"weekday":5,"time":"19:30","nthWeek":5},"preview":"이대로 저장하면 다음 모임은 5월 29일 (금) 오후 7:30 · 59일 뒤"},{"now":"2026-03-30T21:00:00Z","schedule":{"weekday":1,"time":"07:00","nthWeek":-1},"preview":"이대로 저장하면 다음 모임은 4월 27일 (월) 오전 7:00 · 27일 뒤"},{"now":"2026-12-31T14:59:00Z","schedule":{"weekday":3,"time":"05:00"},"preview":"이대로 저장하면 다음 모임은 1월 6일 (수) 오전 5:00 · 6일 뒤"},{"now":"2026-12-31T14:59:00Z","schedule":{"weekday":0,"time":"11:00"},"preview":"이대로 저장하면 다음 모임은 1월 3일 (일) 오전 11:00 · 3일 뒤"},{"now":"2026-12-31T14:59:00Z","schedule":{"weekday":2,"time":"06:00"},"preview":"이대로 저장하면 다음 모임은 1월 5일 (화) 오전 6:00 · 5일 뒤"},{"now":"2026-12-31T14:59:00Z","schedule":{"weekday":6,"time":"23:30"},"preview":"이대로 저장하면 다음 모임은 1월 2일 (토) 오후 11:30 · 2일 뒤"},{"now":"2026-12-31T14:59:00Z","schedule":{"weekday":3,"time":"05:00","interval":2,"anchor":"2026-09-16"},"preview":"이대로 저장하면 다음 모임은 1월 6일 (수) 오전 5:00 · 6일 뒤"},{"now":"2026-12-31T14:59:00Z","schedule":{"weekday":3,"time":"05:00","interval":2,"anchor":"2026-09-23"},"preview":"이대로 저장하면 다음 모임은 1월 13일 (수) 오전 5:00 · 13일 뒤"},{"now":"2026-12-31T14:59:00Z","schedule":{"weekday":5,"time":"20:00","interval":2,"anchor":"2026-01-02"},"preview":"이대로 저장하면 다음 모임은 1월 1일 (금) 오후 8:00 · 내일"},{"now":"2026-12-31T14:59:00Z","schedule":{"weekday":3,"time":"05:00","nthWeek":1},"preview":"이대로 저장하면 다음 모임은 1월 6일 (수) 오전 5:00 · 6일 뒤"},{"now":"2026-12-31T14:59:00Z","schedule":{"weekday":0,"time":"14:00","nthWeek":3},"preview":"이대로 저장하면 다음 모임은 1월 17일 (일) 오후 2:00 · 17일 뒤"},{"now":"2026-12-31T14:59:00Z","schedule":{"weekday":5,"time":"19:30","nthWeek":5},"preview":"이대로 저장하면 다음 모임은 1월 29일 (금) 오후 7:30 · 29일 뒤"},{"now":"2026-12-31T14:59:00Z","schedule":{"weekday":1,"time":"07:00","nthWeek":-1},"preview":"이대로 저장하면 다음 모임은 1월 25일 (월) 오전 7:00 · 25일 뒤"},{"now":"2027-02-27T15:00:00Z","schedule":{"weekday":3,"time":"05:00"},"preview":"이대로 저장하면 다음 모임은 3월 3일 (수) 오전 5:00 · 3일 뒤"},{"now":"2027-02-27T15:00:00Z","schedule":{"weekday":0,"time":"11:00"},"preview":"이대로 저장하면 다음 모임은 2월 28일 (일) 오전 11:00 · 오늘"},{"now":"2027-02-27T15:00:00Z","schedule":{"weekday":2,"time":"06:00"},"preview":"이대로 저장하면 다음 모임은 3월 2일 (화) 오전 6:00 · 2일 뒤"},{"now":"2027-02-27T15:00:00Z","schedule":{"weekday":6,"time":"23:30"},"preview":"이대로 저장하면 다음 모임은 3월 6일 (토) 오후 11:30 · 6일 뒤"},{"now":"2027-02-27T15:00:00Z","schedule":{"weekday":3,"time":"05:00","interval":2,"anchor":"2026-09-16"},"preview":"이대로 저장하면 다음 모임은 3월 3일 (수) 오전 5:00 · 3일 뒤"},{"now":"2027-02-27T15:00:00Z","schedule":{"weekday":3,"time":"05:00","interval":2,"anchor":"2026-09-23"},"preview":"이대로 저장하면 다음 모임은 3월 10일 (수) 오전 5:00 · 10일 뒤"},{"now":"2027-02-27T15:00:00Z","schedule":{"weekday":5,"time":"20:00","interval":2,"anchor":"2026-01-02"},"preview":"이대로 저장하면 다음 모임은 3월 12일 (금) 오후 8:00 · 12일 뒤"},{"now":"2027-02-27T15:00:00Z","schedule":{"weekday":3,"time":"05:00","nthWeek":1},"preview":"이대로 저장하면 다음 모임은 3월 3일 (수) 오전 5:00 · 3일 뒤"},{"now":"2027-02-27T15:00:00Z","schedule":{"weekday":0,"time":"14:00","nthWeek":3},"preview":"이대로 저장하면 다음 모임은 3월 21일 (일) 오후 2:00 · 21일 뒤"},{"now":"2027-02-27T15:00:00Z","schedule":{"weekday":5,"time":"19:30","nthWeek":5},"preview":"이대로 저장하면 다음 모임은 4월 30일 (금) 오후 7:30 · 61일 뒤"},{"now":"2027-02-27T15:00:00Z","schedule":{"weekday":1,"time":"07:00","nthWeek":-1},"preview":"이대로 저장하면 다음 모임은 3월 29일 (월) 오전 7:00 · 29일 뒤"}]
"""#
}
