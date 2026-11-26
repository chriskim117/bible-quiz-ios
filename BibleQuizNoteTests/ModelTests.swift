import XCTest
@testable import BibleQuizNote

/// 응답 모양 시험 — 2026-11-27 운영 앱 호스트(play.biblequiznote.com)에서 받은 실제 응답을 줄인 것.
final class ModelTests: XCTestCase {
    func testQuizDecodesRealIssueResponse() throws {
        let json = """
        {"attemptId":"cmwy2hdfk000002m59ulrclz7","reference":{"bookId":66,"bookName":"요한계시록","abbrev":"계","chapter":19,"verse":8,"verseEnd":8},
         "maskedText":"그에게 빛나고 깨끗한 세마포 옷을 입도록 허락하셨으니 이 세마포 옷은 ____의 옳은 ____ 하더라",
         "blanks":[{"index":10,"suffix":"의"},{"index":12,"suffix":""}],
         "choices":[["배들","성도들","두루마리","당신"],["아니하리로다","피하리로다","자로다","행실이로다"]],"todayCount":1,"futureField":true}
        """.data(using: .utf8)!
        let quiz = try JSONDecoder().decode(Quiz.self, from: json)
        XCTAssertEqual(quiz.reference.label, "요한계시록 19:8")
        XCTAssertEqual(quiz.choices?.count, 2)
        XCTAssertEqual(quiz.todayCount, 1)
    }

    func testTokenizeNumbersHolesAndKeepsTail() {
        let tokens = tokenize("이 세마포 옷은 ____의 옳은 ____ 하더라")
        XCTAssertEqual(tokens, [.word("이"), .word("세마포"), .word("옷은"), .hole(no: 0, tail: "의"), .word("옳은"), .hole(no: 1, tail: ""), .word("하더라")])
    }

    func testTokenizeIgnoresDoubleSpaces() {
        XCTAssertEqual(tokenize("  ____,  끝 "), [.hole(no: 0, tail: ","), .word("끝")])
    }

    func testReferenceRangeLabel() {
        let r = Reference(bookId: 1, bookName: "창세기", chapter: 1, verse: 1, verseEnd: 3)
        XCTAssertEqual(r.label, "창세기 1:1-3")
    }

    func testGradeDecodes() throws {
        let json = """
        {"score":50,"isCorrect":false,"feedback":"","verseText":"본문","verseId":45318,
         "blanks":[{"index":1,"word":"성도들의","stem":"성도들","suffix":"의","userAnswer":"배들","correct":false}],
         "talents":{"earned":0,"balance":3,"canEarn":true},"garden":null}
        """.data(using: .utf8)!
        let g = try JSONDecoder().decode(Grade.self, from: json)
        XCTAssertFalse(g.isCorrect)
        XCTAssertEqual(g.blanks?.first?.stem, "성도들")
    }

    func testChapterDecodesRealResponse() throws {
        let json = """
        {"book":{"id":1,"nameKr":"창세기","abbrev":"창"},"chapter":1,"chapterCount":50,"prev":null,"next":{"bookId":1,"chapter":2},
         "verses":[{"id":31085,"verse":1,"verseEnd":null,"label":"1","text":"태초에 하나님이 천지를 창조하시니라","heading":"천지 창조","footnotes":[],"narratable":true,"quizzable":false}]}
        """.data(using: .utf8)!
        let c = try JSONDecoder().decode(Chapter.self, from: json)
        XCTAssertEqual(c.chapterCount, 50)
        XCTAssertNil(c.prev)
        XCTAssertEqual(c.next, ChapterRef(bookId: 1, chapter: 2))
        XCTAssertEqual(c.verses.first?.heading, "천지 창조")
    }

    func testSeasonLeadMatchesWeb() throws {
        let json = """
        {"today":"2026-11-27","slots":[{"id":"advent-2026","name":"대림절","emoji":"🕯️","color":"purple","status":"upcoming","line":"D-2"},
                                        {"id":"christmas-2026","name":"성탄절","emoji":"🎄","color":"white","status":"upcoming","line":"D-28"}]}
        """.data(using: .utf8)!
        let s = try JSONDecoder().decode(SeasonSlots.self, from: json)
        XCTAssertEqual(s.slots[0].lead(position: 0), "다가올 절기")
        XCTAssertEqual(s.slots[1].lead(position: 1), "그다음")
        let now = SeasonSlot(id: "a", name: "대림절", emoji: "🕯️", status: "now", line: "오늘 1번째 말씀")
        XCTAssertEqual(now.lead(position: 0), "지금")
    }

    func testRetryRule() {
        XCTAssertEqual(QuizRetry.delaySeconds(status: 429, attempt: 0), 1)
        XCTAssertEqual(QuizRetry.delaySeconds(status: 429, attempt: 1), 2)
        XCTAssertNil(QuizRetry.delaySeconds(status: 429, attempt: 2))
        XCTAssertNil(QuizRetry.delaySeconds(status: 500, attempt: 0))
    }

    func testApiErrorDecodes() throws {
        let e = try JSONDecoder().decode(ApiError.self, from: #"{"error":"오늘은 끝","code":"DAILY_LIMIT"}"#.data(using: .utf8)!)
        XCTAssertEqual(e.code, "DAILY_LIMIT")
    }
}
