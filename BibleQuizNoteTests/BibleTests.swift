import XCTest
@testable import BibleQuizNote

/// 성경 탭 계약 — 응답 모양은 서버 app/api/**/route.ts 와 lib/bible-reader.ts, 규칙은 안드로이드 BibleIndex.kt·NativeContent.kt·TodayVerse.kt 와 같다.
final class BibleTests: XCTestCase {
    private func data(_ s: String) -> Data { s.data(using: .utf8)! }

    // MARK: 응답 디코딩

    func testShelvesDecode() throws {
        let json = """
        [{"testament":"OT","books":[{"id":1,"nameKr":"창세기","abbrev":"창","order":1,"chapters":50}]},
         {"testament":"NT","books":[{"id":40,"nameKr":"마태복음","abbrev":"마","order":40,"chapters":28,"extra":1}]}]
        """
        let shelves = try JSONDecoder().decode([BibleShelf].self, from: data(json))
        XCTAssertEqual(shelves.count, 2)
        XCTAssertEqual(shelves[0].books[0].chapters, 50)
        XCTAssertEqual(shelves[1].books[0].shortName, "마")
    }

    func testChapterDecodesFootnotesAndFlags() throws {
        let json = """
        {"book":{"id":1,"nameKr":"창세기","abbrev":"창"},"chapter":1,"chapterCount":50,"prev":null,"next":{"bookId":1,"chapter":2},
         "verses":[{"id":1,"verse":1,"verseEnd":null,"label":"1","text":"태초에 하나님이 천지를 창조하시니라","heading":"천지 창조",
                    "footnotes":[{"marker":"1)","text":"또는 하늘과 땅"}],"narratable":true,"quizzable":true},
                   {"id":2,"verse":2,"label":"2","text":"(없음)","narratable":true},
                   {"id":3,"verse":3,"label":"3","text":"하나님이 이르시되","narratable":false,"quizzable":false}],
         "endHeading":null}
        """
        let c = try JSONDecoder().decode(BibleChapterView.self, from: data(json))
        XCTAssertNil(c.prev)
        XCTAssertEqual(c.next, ChapterRef(bookId: 1, chapter: 2))
        XCTAssertEqual(c.verses[0].footnotes?.first?.marker, "1)")
        XCTAssertTrue(c.verses[0].speakable)
        XCTAssertFalse(c.verses[1].speakable, "본문 없는 절은 소리가 없다")
        XCTAssertFalse(c.verses[2].speakable)
        XCTAssertFalse(c.verses[2].canQuiz)
        XCTAssertTrue(c.verses[1].canQuiz, "옛 서버(quizzable 없음)는 참")
    }

    func testFeaturesDefaultOff() throws {
        let f = try JSONDecoder().decode(BibleFeatures.self, from: data(#"{"topics":true,"marks":true,"readingPlan":false,"playBilling":true}"#))
        XCTAssertTrue(f.topicsOn)
        XCTAssertTrue(f.marksOn)
        XCTAssertFalse(f.readingPlanOn)
        XCTAssertFalse(f.parallelOn)
        XCTAssertFalse(BibleFeatures.off.contentOn)
    }

    func testMarksDecode() throws {
        let chapter = try JSONDecoder().decode(BibleChapterMarks.self, from: data(#"{"marks":[{"verse":3,"color":"green"}]}"#))
        XCTAssertEqual(chapter.marks?.first, BibleChapterMark(verse: 3, color: "green"))
        let page = try JSONDecoder().decode(BibleMarksPage.self, from: data("""
        {"items":[{"bookId":43,"chapter":3,"verse":16,"color":"yellow","updatedAt":"2026-11-13T01:02:03.000Z","verseId":26137,
                   "reference":"요한복음 3:16","text":"하나님이 세상을 이처럼 사랑하사"},
                  {"bookId":1,"chapter":1,"verse":40,"color":"blue","updatedAt":"2026-11-13T01:02:03.000Z","verseId":null,"reference":"1:40","text":""}],
         "total":41,"page":0,"pageSize":20,"colors":["yellow","green","blue"]}
        """))
        XCTAssertEqual(page.list.count, 2)
        XCTAssertNil(page.list[1].verseId)
        XCTAssertEqual(page.pageCount, 3)
        XCTAssertEqual(page.list[0].id, "43:3:16")
    }

    func testReadingPlanDecode() throws {
        let none = try JSONDecoder().decode(BiblePlanReply.self, from: data("""
        {"plan":null,"choices":[{"id":"bible-1y","title":"1년 성경 일독","days":365,"desc":"창세기부터 요한계시록까지","chapters":1189}]}
        """))
        XCTAssertNil(none.plan)
        XCTAssertEqual(none.choices?.first?.chapters, 1189)
        XCTAssertEqual(BiblePlanText.grouped(1189), "1,189")
        let going = try JSONDecoder().decode(BiblePlanReply.self, from: data("""
        {"plan":"bible-1y","title":"1년 성경 일독","startDate":"2026-11-01","totalDays":365,"doneCount":3,"doneDays":[1,2,3],"day":4,
         "chapters":[{"bookId":1,"chapter":10,"label":"창세기 10장"}],"behind":22,"choices":[]}
        """))
        XCTAssertEqual(going.day, 4)
        XCTAssertEqual(going.chapters?.first?.label, "창세기 10장")
        XCTAssertEqual(BiblePlanText.percent(done: 3, total: 365), 0)
        XCTAssertEqual(BiblePlanText.percent(done: 200, total: 365), 54)
        let finished = try JSONDecoder().decode(BiblePlanReply.self, from: data(#"{"plan":"nt-90","title":"신약 90일","totalDays":90,"doneCount":90,"day":null,"chapters":[],"behind":0}"#))
        XCTAssertNil(finished.day)
    }

    func testScriptureDecode() throws {
        let topics = try JSONDecoder().decode(BibleScriptureTopicsReply.self, from: data(#"{"topics":[{"slug":"anxiety","label":"불안"}]}"#))
        XCTAssertEqual(topics.topics?.first?.label, "불안")
        let search = try JSONDecoder().decode(BibleScriptureSearchReply.self, from: data("""
        {"results":[{"id":"c1","title":"염려를 맡기기","summary":"요약","reference":"베드로전서 5:7",
                     "passage":{"id":60123,"text":"너희 염려를 다 주께 맡기라","bookId":60,"chapter":5,"verse":7,"verseEnd":null}}]}
        """))
        XCTAssertEqual(search.results?.first?.passage.bookId, 60)
        XCTAssertEqual(BibleTopicsPaging.pageCount(0), 1)
        XCTAssertEqual(BibleTopicsPaging.pageCount(11), 3)
    }

    func testQtDecodeAndPath() throws {
        let reply = try JSONDecoder().decode(BibleQtReply.self, from: data("""
        {"qt":{"id":"0f8fad5b-d9cb-469f-a165-70867728950e","version":2,"dateKst":"2026-11-27","isLatestFallback":false,"title":"오늘의 QT",
               "summary":"요약","authorName":"작성자","reviewerName":"검수자","reviewedAt":"2026-11-26T03:00:00.000Z",
               "sources":[{"label":"대한성서공회","url":"https://www.bskorea.or.kr"},{"label":"자료"}],"fullAccess":false}}
        """))
        XCTAssertNil(reply.qt?.payload)
        XCTAssertEqual(reply.qt?.sources?.count, 2)
        XCTAssertEqual(BibleKoreanDate.label("2026-11-26T03:00:00.000Z"), "2026년 11월 26일")
        XCTAssertEqual(BibleKoreanDate.label("2026-09-01"), "2026년 9월 1일")
        XCTAssertNil(try JSONDecoder().decode(BibleQtReply.self, from: data(#"{"qt":null}"#)).qt)
        XCTAssertEqual(BibleContentRules.qtPath(nil), "/api/content/qt/today")
        XCTAssertEqual(BibleContentRules.qtPath("0f8fad5b-d9cb-469f-a165-70867728950e"), "/api/content/qt/0f8fad5b-d9cb-469f-a165-70867728950e")
        XCTAssertNil(BibleContentRules.qtPath("../admin"))
        XCTAssertNotNil(BibleContentRules.validSource("https://www.bskorea.or.kr"))
        XCTAssertNil(BibleContentRules.validSource("javascript:alert(1)"))
    }

    func testParallelDecodeAlignAndGuard() throws {
        let p = try JSONDecoder().decode(BibleParallel.self, from: data("""
        {"editionId":"ed-1","translation":"새번역","copyrightNotice":"© 대한성서공회",
         "passages":[{"verseStart":1,"verseEnd":2,"text":"첫째 둘째"},{"verseStart":3,"verseEnd":3,"text":"셋째"}],
         "canonical":[{"id":10,"verse":1,"text":"하나"},{"id":11,"verse":2,"verseEnd":3,"text":"둘셋"},{"id":12,"verse":4,"text":"넷"}]}
        """))
        let rows = BibleContentRules.align(p.canonical, p.passages)
        XCTAssertEqual(rows.map { $0.passages.count }, [1, 2, 0])
        XCTAssertTrue(BibleContentRules.canShow(p, requested: "ed-1"))
        XCTAssertFalse(BibleContentRules.canShow(p, requested: "ed-2"), "다른 판본의 답은 보이지 않는다")
        XCTAssertEqual(BibleContentRules.parallelPath(editionId: "a b", bookId: 1, chapter: 1), "/api/bible/parallel?editionId=a%20b&bookId=1&chapter=1")
        XCTAssertNil(BibleContentRules.parallelPath(editionId: "x", bookId: 67, chapter: 1))
        let editions = try JSONDecoder().decode(BibleLicensedEditionReply.self, from: data(#"{"bookId":1,"chapter":1,"editions":[{"id":"ed-1","translation":"새번역"}]}"#))
        XCTAssertTrue(BibleContentRules.validEditions(editions, bookId: 1, chapter: 1))
        XCTAssertFalse(BibleContentRules.validEditions(editions, bookId: 1, chapter: 2))
    }

    // MARK: 경로

    func testRouteParse() {
        XCTAssertEqual(BibleRoute.parse("/bible"), [])
        XCTAssertEqual(BibleRoute.parse("/bible/43"), [.book(43)])
        XCTAssertEqual(BibleRoute.parse("/bible/43/3"), [.chapter(ChapterRef(bookId: 43, chapter: 3))])
        XCTAssertEqual(BibleRoute.parse("/bible/marks"), [.marks])
        XCTAssertEqual(BibleRoute.parse("/bible/plan"), [.plan])
        XCTAssertEqual(BibleRoute.parse("/bible/topics"), [.topics])
        XCTAssertEqual(BibleRoute.parse("/bible/qt"), [.qt(nil)])
        XCTAssertEqual(BibleRoute.parse("/bible/qt/abc"), [.qt("abc")])
        XCTAssertEqual(BibleRoute.parse("/bible/parallel?editionId=ed%201&bookId=1&chapter=2"), [.parallel(editionId: "ed 1", bookId: 1, chapter: 2)])
        XCTAssertNil(BibleRoute.parse("/bible/parallel?editionId=&bookId=1&chapter=2"))
        XCTAssertNil(BibleRoute.parse("/bible/67"))
        XCTAssertNil(BibleRoute.parse("/?verse=3"))
        XCTAssertNil(BibleRoute.parse("/account/journal?verseId=3"))
    }

    func testDeepLink() {
        XCTAssertEqual(BibleDeepLink.path(from: URL(string: "biblequiznote://open/bible/43/3")!), "/bible/43/3")
        XCTAssertEqual(BibleDeepLink.path(from: URL(string: "https://play.biblequiznote.com/bible/1/1")!), "/bible/1/1")
        XCTAssertNil(BibleDeepLink.path(from: URL(string: "com.biblequiznote.app://auth?code=1")!))
        XCTAssertNil(BibleDeepLink.path(from: URL(string: "https://evil.example.com/bible/1/1")!))
    }

    // MARK: 권 찾기 — 웹 lib/book-search.ts 가 만든 사례(안드로이드와 같은 파일)

    private struct SearchCases: Decodable {
        struct Book: Decodable { let id: Int; let nameKr: String; let abbrev: String }
        struct Case: Decodable { let q: String; let ids: [Int]; let target: Int? }
        let books: [Book]
        let cases: [Case]
    }

    func testBookSearchMatchesWebCases() throws {
        let url = try XCTUnwrap(Bundle(for: BibleTests.self).url(forResource: "BibleBookSearchCases", withExtension: "json"))
        let file = try JSONDecoder().decode(SearchCases.self, from: Data(contentsOf: url))
        let books = file.books.map { BibleShelfBook(id: $0.id, nameKr: $0.nameKr, abbrev: $0.abbrev, order: $0.id, chapters: 1) }
        XCTAssertGreaterThan(file.cases.count, 10)
        for c in file.cases {
            let got = BibleBookSearch.search(books, c.q)
            XCTAssertEqual(got.map { $0.id }, c.ids, "q=\(c.q)")
            XCTAssertEqual(got.first?.id, c.target, "q=\(c.q)")
        }
    }

    func testChosung() {
        XCTAssertEqual(BibleBookSearch.chosungOf("요한복음"), "ㅇㅎㅂㅇ")
        XCTAssertEqual(BibleBookSearch.chosungOf("1서"), "1ㅅ")
    }

    // MARK: 낭독 신고·절 링크

    func testTtsAwkwardBodyMatchesServerShape() {
        let b = BibleTtsAwkward.body(bookName: "창세기", bookId: 1, chapter: 1, verseLabel: "1", verseId: 31085)
        XCTAssertEqual(b["kind"] as? String, "narration")
        XCTAssertEqual(b["message"] as? String, "낭독이 어색해요: 창세기 1:1")
        XCTAssertEqual(b["path"] as? String, "/bible/1/1#verse-1")
        XCTAssertEqual(b["clientHint"] as? String, "tts-awkward:31085")
    }

    func testVerseActionLinks() {
        XCTAssertEqual(BibleVerseActions.links(verseId: 5, journal: true, quizzable: true).map { $0.1 }, ["/?verse=5", "/account/journal?verseId=5"])
        XCTAssertEqual(BibleVerseActions.links(verseId: 5, journal: false, quizzable: false).count, 0)
    }

    func testListeningStatus() {
        XCTAssertEqual(BibleListening.status(gap: true, playing: false, round: 2, repeats: 3, sleepLabel: nil), "따라 말해 보세요 · 2/3회")
        XCTAssertEqual(BibleListening.status(gap: false, playing: true, round: 1, repeats: 1, sleepLabel: "오후 11:30"), "듣는 중 · 1/1회 · 오후 11:30 종료")
    }

    // MARK: 오늘의 말씀 위젯

    func testTodayVersePicksByKoreanDate() {
        XCTAssertEqual(TodayVerse.verses.count, 60)
        // 2026-11-27 00:30 KST = 2026-11-26 15:30 UTC — 한국 날짜로 센다
        let d = ISO8601DateFormatter().date(from: "2026-11-26T15:30:00Z")!
        let day = TodayVerse.day(d)
        XCTAssertEqual(day.label, "2026-11-27")
        XCTAssertEqual(day.epochDay, 20784)
        XCTAssertEqual(TodayVerse.pick(epochDay: day.epochDay), TodayVerse.Ref(bookId: 60, chapter: 5, verse: 7))
        XCTAssertEqual(TodayVerse.pick(epochDay: -1), TodayVerse.verses[59])
        XCTAssertEqual(TodayVerse.nextMidnight(after: d), ISO8601DateFormatter().date(from: "2026-11-27T15:00:00Z")!)
    }

    func testTodayVerseShownFindsJoinedVerse() throws {
        let reply = try JSONDecoder().decode(TodayVerse.ChapterReply.self, from: data("""
        {"book":{"id":60,"nameKr":"베드로전서"},"chapter":5,"chapterCount":14,
         "verses":[{"id":1,"verse":6,"label":"6","text":"그러므로"},{"id":2,"verse":7,"verseEnd":8,"label":"7-8","text":" 너희 염려를 다 주께 맡기라 "}]}
        """))
        let s = try XCTUnwrap(TodayVerse.shown(date: "2026-11-27", ref: TodayVerse.Ref(bookId: 60, chapter: 5, verse: 8), reply: reply))
        XCTAssertEqual(s.reference, "베드로전서 5:7-8")
        XCTAssertEqual(s.text, "너희 염려를 다 주께 맡기라")
        XCTAssertEqual(TodayVerse.openURL(s).absoluteString, "biblequiznote://open/bible/60/5")
        XCTAssertEqual(BibleDeepLink.path(from: TodayVerse.openURL(s)), "/bible/60/5")
    }
}
