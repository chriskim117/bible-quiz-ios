import XCTest
@testable import BibleQuizNote

/// 골든벨 방 상태(lib/goldenbell.ts publicState) 디코딩과 규칙 — 안드로이드 Goldenbell.kt 와 같은 기대값.
final class GoldenbellTests: XCTestCase {
    func testRoomDecodes() throws {
        let json = """
        {"code":"123456","role":"player","myChoice":null,"version":7,"state":"question","askedVerseIds":[45318],"round":2,"scopeLabel":"요한복음 3장",
         "players":[{"name":"하늘","score":900,"answered":true},{"name":"바다","score":0,"answered":false}],
         "question":{"reference":"요 3:16","maskedText":"하나님이 ____을 이처럼 사랑하사","suffix":"을","options":["세상","사람","땅","하늘"],"secondsLeft":14,"correctIndex":null},
         "canNotify":false,"notifiedAt":null,"leaderGroups":[],"extra":true}
        """.data(using: .utf8)!
        let room = try JSONDecoder().decode(GoldenbellRoom.self, from: json)
        XCTAssertEqual(room.stateValue, "question")
        XCTAssertEqual(room.question?.options?.count, 4)
        XCTAssertNil(room.myChoice)
        XCTAssertEqual(GoldenbellText.masked(room.question?.maskedText ?? ""), "하나님이 ［ ? ］을 이처럼 사랑하사")
    }

    func testNewerDropsOlderVersionOfSameRoom() throws {
        let a = try JSONDecoder().decode(GoldenbellRoom.self, from: #"{"code":"123456","version":5}"#.data(using: .utf8)!)
        let b = try JSONDecoder().decode(GoldenbellRoom.self, from: #"{"code":"123456","version":4}"#.data(using: .utf8)!)
        let other = try JSONDecoder().decode(GoldenbellRoom.self, from: #"{"code":"654321","version":1}"#.data(using: .utf8)!)
        XCTAssertTrue(GoldenbellText.newer(nil, a))
        XCTAssertFalse(GoldenbellText.newer(a, b))
        XCTAssertTrue(GoldenbellText.newer(b, a))
        XCTAssertTrue(GoldenbellText.newer(a, other))
    }

    func testCodeAndTexts() {
        XCTAssertTrue(GoldenbellText.validCode("012345"))
        XCTAssertFalse(GoldenbellText.validCode("12345"))
        XCTAssertFalse(GoldenbellText.validCode("12345a"))
        XCTAssertEqual(GoldenbellText.inviteLink("123456"), "https://biblequiznote.com/goldenbell?code=123456")
        XCTAssertEqual(GoldenbellText.notifyResult(GoldenbellNotifyReply(sent: 5, noPush: 2)), "5명에게 알림을 보냈어요 · 알림을 켜지 않은 2명은 아래 링크로 초대해 주세요")
        XCTAssertEqual(GoldenbellText.notifyResult(GoldenbellNotifyReply(sent: 3, noPush: 0)), "3명에게 알림을 보냈어요")
    }

    func testRecordsDecode() throws {
        let r = try JSONDecoder().decode(GoldenbellRecordsReply.self, from: #"{"group":true,"records":[{"id":"g1","scopeLabel":null,"rounds":10,"playerCount":12,"playedAt":"2026-09-27T11:05:00.000Z","players":[{"name":"하늘","score":4200}]}]}"#.data(using: .utf8)!)
        XCTAssertEqual(r.records?.first?.rounds, 10)
        XCTAssertEqual(GroupDate.monthDayTime(r.records!.first!.playedAt), "9월 27일 오후 8:05")
    }
}
