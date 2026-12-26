import XCTest
@testable import BibleQuizNote

/// M4 정원·기록·절기 — 응답 디코딩(안드로이드 계약 시험 mobile/android/app/src/test/resources/*.json 과 같은 본문)과 규칙 함수.
final class GardenTests: XCTestCase {
    private func data(_ s: String) -> Data { s.data(using: .utf8)! }

    // MARK: 응답 디코딩

    func testGardenSummaryDecodesContractAndPassesShapeCheck() throws {
        let json = """
        {"now":"2026-09-30T00:00:00.000Z","loggedIn":false,"premium":false,"guestRetentionDays":90,
         "planted":[{"id":"p1","verseId":1,"stage":1,"nextReviewAt":"2026-09-29T00:00:00.000Z","reference":"창세기 1:1","short":"창 1:1","text":"태초에 하나님이 천지를 창조하시니라"},
                    {"id":"p2","verseId":26046,"stage":4,"nextReviewAt":"2026-10-30T00:00:00.000Z","reference":"요한복음 3:16","short":"요 3:16","text":"하나님이 세상을 이처럼 사랑하사"}],
         "dueIds":["p1"],"nextReviewAt":"2026-10-30T00:00:00.000Z","stageCounts":[0,1,0,0,1],"dawn":{"streak":2,"best":5,"everWatered":true},
         "growthPolicy":{"id":"native-seven-day-v1","minimumFruitDays":7,"milestoneDays":[0,1,3,5,7],"reviewIntervalDays":[1,2,2,2,30]}}
        """
        let s = try JSONDecoder().decode(GardenSummary.self, from: data(json))
        XCTAssertTrue(Garden.valid(s))
        XCTAssertEqual(s.planted.count, 2)
        XCTAssertNil(s.dawn?.restLeft, "restLeft 가 없어도 읽혀야 한다")
        XCTAssertTrue(s.growthPolicy?.isSevenDay == true)
        XCTAssertTrue(Garden.growthSchedule(s.growthPolicy).hasPrefix("씨앗 0일 → 새싹 1일"))
        XCTAssertEqual(Garden.stageCardTitle, "단계별로 보기", "안드로이드·웹과 같은 제목 — 이름이 다르면 대조에서 빠진 기능으로 보인다")

        var broken = s
        broken.stageCounts = [0, 0, 0, 0, 1]
        XCTAssertFalse(Garden.valid(broken), "단계 수 합이 심은 수와 다르면 버린다")
    }

    func testReviewQueueDecodesWithNullPercent() throws {
        let json = """
        {"algorithm":"due-weakness-aging-v1","total":1,"items":[{"verseId":16520,"reference":"시편 23:1","stage":2,"nextReviewAt":"2026-09-29T00:00:00.000Z","reasons":["due","overdue"],"overdueDays":1,"href":"/?retry=16520"}],
         "metric":{"correct":0,"total":0,"percent":null,"since":"2026-08-31T00:00:00.000Z","until":"2026-09-30T00:00:00.000Z","gapDays":7,"mode":"recite","hintCount":0}}
        """
        let q = try JSONDecoder().decode(ReviewQueue.self, from: data(json))
        XCTAssertEqual(Garden.reasons(q.items[0]), "복습할 시간이 됐어요 · 복습을 기다리고 있어요")
        XCTAssertNil(Garden.metric(q.metric), "기록이 없으면 그리지 않는다")
        XCTAssertEqual(GardenRouter.action(q.items[0].href ?? ""), .quiz(verseId: 16520))
    }

    func testMyListPageDecodes() throws {
        let json = """
        {"kind":"due","items":[{"id":"a","reference":"시편 23:1","badge":"새싹","text":"여호와는 나의 목자시니","at":"2026-09-30T00:00:00.000Z","garden":{"verseId":16520,"stage":1,"nextReviewAt":"2026-09-29T00:00:00.000Z"}}],
         "total":1,"page":0,"pageSize":10,"nextReviewAt":null}
        """
        let p = try JSONDecoder().decode(MyListPage.self, from: data(json))
        XCTAssertTrue(p.valid)
        XCTAssertEqual(p.items.first?.garden?.verseId, 16520)
        XCTAssertEqual(GardenListKind.info("stage2").title, "자람")
        XCTAssertEqual(GardenListKind.info("solved").back, "/ranking")
    }

    func testStatsDecodesContract() throws {
        let json = """
        {"balance":150,"attendedToday":true,"attendanceDates":["2026-09-28","2026-09-30"],"summary":{"total":12,"correct":9,"avgScore":81},
         "books":[{"bookId":1,"name":"창세기","total":4,"correct":3,"avgScore":88}],
         "wrong":{"total":11,"page":1,"pageSize":10,"rows":[{"verseId":56361,"reference":"누가복음 8:42","text":"이는 자기에게 열두 살 된 외딸이 있어","stems":["외딸"],"userAnswers":["아들"],"score":50}]}}
        """
        let s = try JSONDecoder().decode(StatsReply.self, from: data(json))
        XCTAssertEqual(s.wrong?.page, 1)
        XCTAssertEqual(StatsMath.accuracy(s.summary ?? StatsSummary()), 75)
        XCTAssertEqual(StatsMath.monthCount(["2026-09-28", "2026-09-30", "2026-10-01"], year: 2026, month: 9), 2)
    }

    func testStonesSizeByDaysToRaise() throws {
        let json = """
        {"pro":true,"stones":[{"verseId":1,"reference":"창세기 1:1","text":"태초에","wrongAt":"2026-09-01T00:00:00.000Z","raisedAt":"2026-09-10T00:00:00.000Z"},
                              {"verseId":2,"reference":"창세기 1:2","text":"땅이","wrongAt":"2026-09-01T00:00:00.000Z","raisedAt":"2026-09-03T00:00:00.000Z"},
                              {"verseId":3,"reference":"창세기 1:3","text":"빛이","wrongAt":"2026-09-01T00:00:00.000Z","raisedAt":"2026-09-01T05:00:00.000Z"}],
         "total":3,"page":0,"pageSize":10}
        """
        let r = try JSONDecoder().decode(StonesReply.self, from: data(json))
        XCTAssertEqual(r.stones?.map(StatsMath.stoneSize), ["tall", "mid", "small"])
        XCTAssertEqual(StatsMath.jitter(0, 1), StatsMath.jitter(0, 1), "같은 순번은 같은 자리")
    }

    func testRankingDecodesContract() throws {
        let json = """
        {"loggedIn":true,"sheep":[{"rank":1,"nickname":"목자","value":3}],"quizzes":[{"rank":1,"nickname":"양","value":40,"me":true},{"rank":2,"nickname":"다윗","value":12,"me":false}],
         "fruits":[],"mine":{"sheep":0,"quizzes":40,"fruits":0}}
        """
        let r = try JSONDecoder().decode(RankingReply.self, from: data(json))
        XCTAssertEqual(r.quizzes?.first?.me, true)
        XCTAssertEqual(r.fruits?.count, 0)
        XCTAssertEqual(RankingText.medal(2), "🥈")
        XCTAssertEqual(RankingText.medal(7), "7")
    }

    func testMeadowDecodesSelfKey() throws {
        let json = """
        {"loggedIn":true,"userCode":"8FSZ","premium":true,"flock":{"sheep":1,"lambs":1,"flock":[{"id":"r1","grown":true,"days":3,"nickname":"양","quizzes":4,"fruits":1},{"id":"r2","grown":false,"days":0}]},
         "stage":{"label":"첫 양이 왔어요","next":{"label":"작은 무리","remaining":2}},"self":{"nickname":"목자","invited":1,"quizzes":12,"fruits":2},
         "decorations":[{"id":"d1","itemId":"grass","x":30,"y":80}]}
        """
        let m = try JSONDecoder().decode(MeadowReply.self, from: data(json))
        XCTAssertEqual(m.me?.nickname, "목자")
        XCTAssertEqual(m.stage?.next?.remaining, 2)
        let placed = MeadowLayout.place(m.flock?.flock ?? [], offset: 0)
        XCTAssertEqual(placed.count, 2)
        XCTAssertTrue(placed.allSatisfy { (63...94).contains($0.top) && (11...89).contains($0.left) })
        XCTAssertTrue(MeadowLayout.me(m.me!).isSelf)
    }

    func testDecorDecodesAndAffordHint() throws {
        let json = """
        {"premium":true,"place":"meadow","pro":false,"balance":120,"max":40,
         "items":[{"id":"grass","label":"풀","cost":30,"file":"grass.webp","fallback":"🌿","size":8,"hint":"","proOnly":false}],
         "placed":[{"id":"d1","itemId":"grass","x":30,"y":80}]}
        """
        let d = try JSONDecoder().decode(DecorReply.self, from: data(json))
        XCTAssertEqual(d.placed.first?.itemId, "grass")
        let item = DecorItem(id: "lamp", label: "등불", cost: 100)
        XCTAssertEqual(DecorText.affordHint(item, balance: 60, pro: false), "40 더 · 출석 한 번이면 열려요")
        XCTAssertEqual(DecorText.affordHint(DecorItem(id: "t", label: "나무", cost: 200), balance: 60, pro: false), "140 더 · 퀴즈 14문제")
        XCTAssertEqual(DecorText.affordHint(DecorItem(id: "p", label: "별", cost: 10, proOnly: true), balance: 60, pro: false), "프로 전용")
        XCTAssertEqual(DecorText.affordHint(item, balance: 100, pro: false), "지금 살 수 있어요")
        XCTAssertEqual(DecorText.title("stones"), "들판 꾸미기")
        XCTAssertTrue(DecorText.validToken(String(repeating: "a1", count: 24)))
        XCTAssertFalse(DecorText.validToken("../x"))
    }

    // MARK: 성탄 거실(2026-12-17, lib/xmas-room.ts · /api/season?v=2)

    func testXmasRoomDecodesAndUnknownSeasonFallsBackToGarden() throws {
        let room = """
        {"pro":true,"season":{"id":"christmas","label":"성탄절","file":"season-xmas-dark.webp","note":"벽난로 곁에서 오신 주님을 기다려요","holy":true,
         "room":{"place":"xmas","dark":"season-xmas-dark.webp","lit":"season-xmas-lit.webp"}},"next":null}
        """
        let r = try JSONDecoder().decode(SeasonReply.self, from: data(room))
        XCTAssertEqual(r.season?.id, "christmas")
        let found = try XCTUnwrap(XmasRoom.room(r))
        XCTAssertEqual(found.background(lit: false), "/kick/season-xmas-dark.webp")
        XCTAssertEqual(found.background(lit: true), "/kick/season-xmas-lit.webp")
        XCTAssertEqual(SeasonRoom(place: "xmas").background(lit: true), "/kick/season-xmas-lit.webp", "그림 이름이 빠져도 기본 그림")

        // room 이 없으면 지금 정원 그대로 — 옛 응답·다른 절기
        let garden = #"{"pro":true,"season":{"id":"advent","label":"대림절","file":"season-advent.webp","note":"등을 하나씩 켜며 기다려요","holy":true},"next":null}"#
        let g = try JSONDecoder().decode(SeasonReply.self, from: data(garden))
        XCTAssertNil(g.season?.room)
        XCTAssertNil(XmasRoom.room(g))
        // 모르는 장소의 room 은 거실로 그리지 않는다
        let other = #"{"pro":true,"season":{"id":"christmas","label":"성탄절","room":{"place":"barn"}}}"#
        let o = try JSONDecoder().decode(SeasonReply.self, from: data(other))
        XCTAssertNil(XmasRoom.room(o))
        XCTAssertNil(XmasRoom.room(nil))
    }

    func testXmasLightsTurnRoomOnAndAreNotDrawn() throws {
        let off = [DecorPlaced(id: "a", itemId: "xmas-star", x: 49.5, y: 10.5)]
        XCTAssertFalse(XmasRoom.lightsOn(off))
        XCTAssertFalse(XmasRoom.lightsOn([]))
        XCTAssertTrue(XmasRoom.lightsOn(off + [DecorPlaced(id: "b", itemId: "xmas-lights", x: 50, y: 50)]))
        let json = #"{"id":"xmas-lights","label":"전구 줄","cost":400,"file":"xmas-lights.png","fallback":"✨","size":6,"hint":"트리에 불이 들어와요","kind":"lights","xmas":true,"proOnly":false}"#
        let item = try JSONDecoder().decode(DecorItem.self, from: data(json))
        XCTAssertEqual(item.kind, "lights", "전구 줄은 그림 대신 배경을 바꾼다")
        XCTAssertEqual(XmasRoom.sparkles.count, 14, "lib/xmas-room.ts XMAS_SPARKLES 와 같은 수")
        XCTAssertEqual(XmasRoom.caption(count: 0, lit: false, note: "n"), "벽난로 불빛만 비치는 고요한 밤이에요. 트리를 꾸며 보세요.")
        XCTAssertEqual(XmasRoom.caption(count: 2, lit: true, note: "n"), "기쁘다 구주 오셨네 — 트리에 불이 켜졌어요.")
        XCTAssertEqual(XmasRoom.caption(count: 2, lit: false, note: "n"), "n")
    }

    func testXmasViewCropsAroundTheTree() throws {
        // lib/xmas-room.ts XMAS_ROOM.view 와 같은 기본값, 말이 안 되는 값은 기본값으로
        XCTAssertEqual(XmasRoom.view(nil).x, 10); XCTAssertEqual(XmasRoom.view(nil).w, 80)
        XCTAssertEqual(XmasRoom.view(SeasonRoom(place: "xmas", view: SeasonView(x: 5, w: 90))).w, 90)
        XCTAssertEqual(XmasRoom.view(SeasonRoom(place: "xmas", view: SeasonView(x: 30, w: 80))).x, 10, "오른쪽이 그림 밖")
        XCTAssertEqual(XmasRoom.view(SeasonRoom(place: "xmas", view: SeasonView(x: 0, w: 20))).w, 80, "너무 좁다")
        let r = try JSONDecoder().decode(SeasonReply.self, from: Data(#"{"pro":true,"season":{"id":"christmas","room":{"place":"xmas","dark":"a","lit":"b","view":{"x":10,"w":80}}}}"#.utf8))
        XCTAssertEqual(r.season?.room?.view, SeasonView(x: 10, w: 80))
    }

    func testXmasSlotsLeftAndFullItem() {
        // lib/xmas-room.ts XMAS_SLOTS 의 자리 수 — 12-18 개편: 6종·11자리
        let counts = XmasRoom.slots.mapValues(\.count)
        XCTAssertEqual(counts, ["xmas-lights": 1, "xmas-star": 1, "xmas-ball-red": 3,
                                "xmas-bell": 2, "xmas-gift": 2, "xmas-stocking": 2])
        let placed = [
            DecorPlaced(id: "1", itemId: "xmas-ball-red", x: 45, y: 26),
            DecorPlaced(id: "2", itemId: "xmas-ball-red", x: 56, y: 40),
            DecorPlaced(id: "3", itemId: "xmas-star", x: 49.5, y: 10.5),
        ]
        XCTAssertEqual(XmasRoom.slotsLeft("xmas-ball-red", placed: placed), 1)
        XCTAssertEqual(XmasRoom.slotsLeft("xmas-star", placed: placed), 0)
        XCTAssertEqual(XmasRoom.slotsLeft("xmas-bell", placed: placed), 2)
        XCTAssertEqual(XmasRoom.slotsLeft("grass", placed: placed), 0, "거실 밖 아이템은 자리가 없다")

        let star = DecorItem(id: "xmas-star", label: "금빛 별", cost: 500)
        XCTAssertEqual(DecorText.itemStatus(star, balance: 9999, pro: true, left: 0), "다 걸었어요")
        XCTAssertEqual(DecorText.itemStatus(star, balance: 9999, pro: true, left: 1), "지금 살 수 있어요")
        XCTAssertEqual(DecorText.itemStatus(star, balance: 9999, pro: true, left: nil), "지금 살 수 있어요", "다른 장소는 자리를 세지 않는다")
        // 안드로이드 Decor.kt 「n자리 남음 · {hint}」 — 장식 설명을 붙인다(2026-12-19)
        XCTAssertEqual(DecorText.slotLine(2, hint: "트리 꼭대기에 걸어요"), "2자리 남음 · 트리 꼭대기에 걸어요")
        XCTAssertEqual(DecorText.slotLine(0, hint: "x"), "")
        XCTAssertEqual(DecorText.title("xmas"), "트리 꾸미기")
        XCTAssertEqual(DecorText.hint("xmas"), "달란트로 트리를 꾸며요. 전구 줄부터 걸면 불이 들어와요.")
        XCTAssertEqual(DecorText.bought(star, place: "xmas"), "금빛 별을(를) 걸었어요")
        XCTAssertEqual(DecorText.bought(star, place: "garden"), "금빛 별 장식을 놓았어요")
    }

    /// 꾸미기 설명 줄이기(2026-12-24) — 첫 줄만 보이고 나머지는 「자세히」, 기본 접힘
    func testDecorDetailFoldedByDefault() {
        XCTAssertFalse(DecorText.detailOpenDefault, "처음에는 접혀 있다")
        XCTAssertEqual(DecorText.detailToggleLabel(open: false), "자세히")
        XCTAssertEqual(DecorText.detailToggleLabel(open: true), "접기")
        XCTAssertEqual(DecorText.lead("garden"), "달란트로 정원에 풀과 꽃을 심을 수 있어요.")
        XCTAssertEqual(DecorText.lead("meadow"), "출석과 퀴즈로 모은 달란트로 초장에 풀과 꽃을 심을 수 있어요.")
        XCTAssertEqual(DecorText.lead("stones"), "달란트로 들판에 풀과 꽃을 심을 수 있어요.")
        XCTAssertEqual(DecorText.detail("garden", affordable: 3),
                       "출석 +50 · 퀴즈 1문제 +10 — 보통 하루 150쯤 모여요. 지금 살 수 있는 것 3개. 새 장식은 크기와 간격에 맞춰 놓여요. 많이 놓으면 일부 겹칠 수 있어요.")
        XCTAssertEqual(DecorText.detail(XmasRoom.place, affordable: 0),
                       "출석 +50 · 퀴즈 1문제 +10 — 보통 하루 150쯤 모여요. 지금 살 수 있는 것 0개. 장식은 트리의 정해진 자리에 걸려요.")
        for place in ["garden", "season", "meadow", "stones", XmasRoom.place] {
            XCTAssertFalse(DecorText.lead(place).contains("하루 150"), "첫 줄에 긴 설명이 섞이지 않는다 — \(place)")
        }
    }

    func testDecorShareDecodesAndNextPathIsLocal() throws {
        let s = try JSONDecoder().decode(DecorShareInfo.self, from: data(#"{"place":"garden","placeName":"말씀의 절기 정원"}"#))
        XCTAssertEqual(s.placeName, "말씀의 절기 정원")
        XCTAssertEqual(DecorShareText.safeNext("/garden"), "/garden")
        XCTAssertNil(DecorShareText.safeNext("//evil.example"))
        XCTAssertNil(DecorShareText.safeNext("https://evil.example"))
    }

    func testLibraryDecodesContract() throws {
        let shelf = """
        {"premium":true,"trial":false,"totalCourses":120,"shelves":[{"id":"first","label":"처음 여는 말씀","note":"성경을 처음 여는 사람이 먼저 만나면 좋은 본문"},{"id":"jesus","label":"예수의 말씀","note":"복음서"}],
         "shelf":"jesus","courses":[{"id":"sermon-mount","title":"산상수훈","summary":"복 있는 사람","refs":["마태복음 5"],"total":48,"planted":3,"done":false}]}
        """
        let l = try JSONDecoder().decode(LibraryReply.self, from: data(shelf))
        XCTAssertEqual(l.courses.first?.id, "sermon-mount")
        let course = """
        {"course":{"id":"creation","title":"태초에","summary":"하나님이 말씀으로 세상을 지으신 첫날부터","refs":["창세기 1"],"shelf":"first","shelfLabel":"처음 여는 말씀"},
         "canRead":true,"trialUsage":false,
         "verses":[{"id":23236,"reference":"마태복음 5:3","text":"심령이 가난한 자는 복이 있나니","heading":"복이 있는 사람","planted":true},
                   {"id":23237,"reference":"마태복음 5:4","text":"애통하는 자는 복이 있나니","footnotes":[{"marker":"1)","text":"또는"}],"planted":false}],
         "progress":{"total":2,"planted":1,"done":false,"nextVerseId":23237}}
        """
        let c = try JSONDecoder().decode(LibraryCourseReply.self, from: data(course))
        XCTAssertEqual(c.verses[1].footnotes?.first?.marker, "1)")
        XCTAssertEqual(c.progress?.nextVerseId, 23237)
        XCTAssertEqual(LibraryText.spine("sermon-mount"), LibraryText.spine("sermon-mount"))
    }

    func testTrialStatusDecodes() throws {
        let json = """
        {"loginRequired":false,"expectedActor":"a","paid":false,"available":true,"durationDays":7,"courses":[{"id":"creation","title":"태초에","summary":"첫날"}],
         "enrollment":{"startedAt":"2026-10-02T06:00:00.000Z","expiresAt":"2026-10-09T06:00:00.000Z","active":true}}
        """
        let t = try JSONDecoder().decode(TrialStatus.self, from: data(json))
        XCTAssertTrue(TrialText.canOpen(t))
        XCTAssertEqual(TrialText.expiry("2026-10-09T06:00:00.000Z"), "2026. 10. 9. 오후 3:00:00")
    }

    func testJourneyDecodesContract() throws {
        let json = """
        {"expectedActor":"actor-token","journey":{"id":"11111111-1111-4111-8111-111111111111","sessionId":"s1","dateKst":"2026-09-30","definitionVersion":"1",
          "planSnapshot":{"verseId":16520,"reference":"시편 23:1","bookId":19,"chapter":23,"verse":1},"startedAt":"2026-09-30T00:00:00.000Z","completedAt":null,
          "steps":[{"id":"st1","journeyId":"j","stepKey":"read","status":"done","updatedAt":"2026-09-30T00:01:00.000Z"},{"id":"st2","journeyId":"j","stepKey":"understand","status":"skipped","updatedAt":"2026-09-30T00:02:00.000Z"}]},
         "recommendation":null,"previous":[{"id":"22222222-2222-4222-8222-222222222222","dateKst":"2026-09-29","planSnapshot":{"verseId":16519,"reference":"시편 22:31","bookId":19,"chapter":22,"verse":31}}],
         "journalEnabled":true}
        """
        let j = try JSONDecoder().decode(JourneyReply.self, from: data(json))
        XCTAssertEqual(j.journey?.steps?.count, 2)
        XCTAssertNil(j.recommendation)
        XCTAssertEqual(JourneyText.statusLabel("skipped"), "건너뜀")
        XCTAssertNil(JourneyText.doneButton("quiz"), "퀴즈는 채점이 완료한다")
    }

    func testJournalAnchorAndPayload() throws {
        let a = try JSONDecoder().decode(JournalAnchorReply.self, from: data(#"{"anchor":{"bookId":19,"chapter":23,"verseStart":1,"verseEnd":1},"reference":"시편 23:1"}"#))
        XCTAssertEqual(a.anchor?.chapter, 23)
        let p = try JSONDecoder().decode(JournalPayload.self, from: data(#"{"title":"제목"}"#))
        XCTAssertEqual(p.prayerStatus, "praying")
        XCTAssertEqual(Set(p.json.keys), ["answers", "prayer", "prayerStatus", "reflection", "title"])
        XCTAssertEqual(JournalText.withAnswer(p, "   ").answers.count, 0)
        XCTAssertEqual(JournalText.withAnswer(p, " 응답 ").answers.first?.note, "응답")
        var full = p
        for _ in 0..<20 { full = JournalText.withAnswer(full, "메모") }
        XCTAssertEqual(JournalText.withAnswer(full, "하나 더").answers.count, 20)
        XCTAssertEqual(JournalText.error("NOPE"), JournalText.error("JOURNAL_UNAVAILABLE"))
    }

    func testSeasonDetailAndAdventDecode() throws {
        let season = """
        {"season":{"id":"lent-2027","name":"사순절","color":"purple","status":"upcoming","startsOn":"2027-02-10","endsOn":"2027-03-27","daysUntil":75,"openCount":0,"total":40,
                   "href":"/seasons/lent-2027","line":"D-75","emoji":"✝️","about":"부활을 준비하는 40일","practice":["절제"],"fact":"재의 수요일","colorMeaning":"회개"},
         "next":null,"planted":0,"items":[{"day":1,"ref":"요엘 2:12","opensOn":"2027-02-10"}]}
        """
        let s = try JSONDecoder().decode(ChurchSeasonReply.self, from: data(season))
        XCTAssertEqual(SeasonText.range(s.season), "2월 10일 ~ 3월 27일")
        XCTAssertTrue(SeasonText.validId("lent-2027"))
        XCTAssertFalse(SeasonText.validId("../x"))
        let advent = """
        {"phase":"open","openCount":3,"total":25,"daysLeft":22,"planted":1,"items":[{"day":1,"ref":"이사야 9:6","verse":{"id":17950,"reference":"이사야 9:6","text":"이는 한 아기가","planted":true}},{"day":4,"ref":"미가 5:2"}]}
        """
        let a = try JSONDecoder().decode(AdventReply.self, from: data(advent))
        XCTAssertEqual(a.items?.first?.verse?.planted, true)
        XCTAssertNil(a.items?[1].verse)
    }

    func testGiftPassDecodeAndCode() throws {
        let v = try JSONDecoder().decode(GiftPassInfo.self, from: data(#"{"days":30,"planLabel":"베이직 월간","purchaser":{"nickname":"보낸이"},"status":"available","expiresAt":"2027-11-27T00:00:00.000Z"}"#))
        XCTAssertEqual(GiftPassText.title(v), "보낸이님이\n말씀 더 깊이 30일 구독을 선물했어요")
        XCTAssertEqual(GiftPassText.normalize("abcd efgh ijkl"), "ABCD-EFGH-IJKL")
        XCTAssertTrue(GiftPassText.valid(GiftPassText.normalize("abcdefghijkl")))
        XCTAssertEqual(GiftPassText.normalize(" short "), "short")
        let r = try JSONDecoder().decode(RedeemReply.self, from: data(#"{"error":"본인 구매","code":"SELF_REDEEM","canConfirmSelf":true}"#))
        XCTAssertEqual(r.canConfirmSelf, true)
        XCTAssertEqual(RedeemText.nextChargeLine(nil), "")
    }

    func testCertDecodeAndJosa() throws {
        let json = """
        {"expectedActor":"abc","exam":{"examId":"e1","bookId":19,"chapter":23,"status":"active","idx":1,"total":6,"mistakes":0,
          "question":{"verseId":16521,"reference":"시편 23:2","maskedText":"그가 나를 푸른 ____에 누이시며","blanks":[{"index":3,"suffix":"에"}],"options":[["풀밭","물가","산","들"]]},
          "lastAnswer":{"idx":0,"correct":true,"mistakes":0,"result":"next","answerStems":["목자"]}}}
        """
        let r = try JSONDecoder().decode(CertResume.self, from: data(json))
        XCTAssertEqual(r.exam?.question?.options?.first?.count, 4)
        XCTAssertEqual(CertJosa.with("성도들", "의"), "성도들의")
        XCTAssertEqual(CertJosa.with("하나님", "이"), "하나님이")
        XCTAssertEqual(CertJosa.with("예수", "이"), "예수가")
        XCTAssertEqual(CertJosa.with("길", "으로"), "길로")
        XCTAssertEqual(CertJosa.with("말씀", "을,"), "말씀을")
        XCTAssertEqual(CertJosa.masked("이 ____의 옳은 ____, 하더라"), "이 [ ? ] 옳은 [ ? ], 하더라")
        let list = try JSONDecoder().decode(CertList.self, from: data(#"{"page":0,"pageCount":1,"total":1,"usage":{"premium":false,"period":"month","used":1,"limit":1,"remaining":0},"certs":[{"certNo":12,"bookId":19,"chapter":23,"label":"시편 23편","date":"2026-11-27"}]}"#))
        XCTAssertEqual(CertArt.fileName(list.certs[0]), "암송인증서-12.png")
        let image = CertArt.draw(list.certs[0], nickname: "목자", userCode: "8FSZ")
        XCTAssertEqual(image.size.width, 640)
        XCTAssertNotNil(image.pngData())
    }

    func testDeeperRulesAndDecode() throws {
        let st = try JSONDecoder().decode(DeeperStatus.self, from: data(#"{"balance":0,"premium":false,"commentary":{"cached":false,"unlocked":false,"canOpenToday":true,"openedToday":0,"remainingToday":0,"cost":30},"commentaryDailyVerses":5}"#))
        XCTAssertEqual(DeeperText.lockedNotice(st)?.hasPrefix("이 구절은 아직 해설이 준비되지 않았어요"), true)
        let premium = try JSONDecoder().decode(DeeperStatus.self, from: data(#"{"balance":0,"premium":true,"commentary":{"cached":true,"unlocked":false,"canOpenToday":true,"openedToday":1,"remainingToday":4,"cost":30},"commentaryDailyVerses":5}"#))
        XCTAssertNil(DeeperText.lockedNotice(premium))
        XCTAssertEqual(DeeperText.openLabel(premium, opening: false), "해설 카드 열기 · 구독 무료")
        // 달란트는 꾸미기 전용(2026-12-09) — 무료 회원은 달란트가 넉넉해도 해설을 달란트로 열지 않는다
        let rich = DeeperStatus(balance: 500, premium: false, commentary: DeeperCommentaryStatus(cached: true, unlocked: false, cost: 30))
        XCTAssertEqual(DeeperText.lockedNotice(rich), "해설 카드는 구독 회원부터 열려요.")
        XCTAssertFalse(DeeperText.openLabel(rich, opening: false).contains("달란트"))
        let notes = try JSONDecoder().decode(NotesPage.self, from: data(#"{"canWrite":false,"writeAccess":"login_required","page":0,"pageCount":1,"total":1,"notes":[{"id":"n1","nickname":"양","content":"은혜","mine":false,"reactions":{"amen":2,"grace":0,"pray":1},"myReaction":null}]}"#))
        XCTAssertEqual(notes.notes.first?.reactions?.amen, 2)
    }

    // MARK: 규칙 함수

    func testWaitLabelMatchesWebClock() {
        let at = "2026-09-30T00:00:00.000Z"
        let t = GardenDate.millis(at)!
        XCTAssertEqual(Garden.waitLabel(at, now: 0), "물 줄 시각 확인 중…")
        XCTAssertEqual(Garden.waitLabel(at, now: t + 1), "지금 물을 줄 수 있어요")
        XCTAssertEqual(Garden.waitLabel(at, now: t - 30_000), "30초 후 물주기")
        XCTAssertEqual(Garden.waitLabel(at, now: t - 125 * 60_000), "2시간 5분 후 물주기")
        XCTAssertEqual(Garden.waitLabel(at, now: t - 26 * 3_600_000), "1일 2시간 후 물주기")
        XCTAssertTrue(Garden.isDue(at, now: t))
        XCTAssertFalse(Garden.isDue(at, now: 0))
        XCTAssertEqual(GardenDate.kst(at), "9. 30. 오전 9:00")
        XCTAssertEqual(GardenDate.label("2026-09-01"), "2026년 9월 1일")
    }

    func testRouterMapsAndroidPaths() {
        XCTAssertEqual(GardenRouter.action("/?retry=12"), .quiz(verseId: 12))
        XCTAssertEqual(GardenRouter.action("/?verse=31085"), .quiz(verseId: 31085, picked: true), "고른 절은 새 문제 한도(pickedVerseId) — 안드로이드 QuizEntry.parse")
        XCTAssertEqual(GardenRouter.action("/?new=1"), .newQuiz)
        XCTAssertEqual(GardenRouter.action("/garden#faith-tree"), .gardenRoot)
        XCTAssertEqual(GardenRouter.action("/stats#wrong"), .push(.stats))
        XCTAssertEqual(GardenRouter.action("/list?kind=due"), .push(.list(kind: "due")))
        XCTAssertEqual(GardenRouter.action("/library/trial"), .push(.trial))
        XCTAssertEqual(GardenRouter.action("/library/sermon-mount"), .push(.course(id: "sermon-mount")))
        XCTAssertEqual(GardenRouter.action("/library?shelf=jesus"), .push(.library(shelf: "jesus")))
        XCTAssertEqual(GardenRouter.action("/bible/19/23"), .push(.chapter(bookId: 19, chapter: 23)))
        XCTAssertEqual(GardenRouter.action("/account/journal?verseId=5"), .push(.journal(verseId: 5)))
        XCTAssertEqual(GardenRouter.action("/journey?id=abc"), .push(.journey(id: "abc")))
        XCTAssertEqual(GardenRouter.action("/seasons/lent-2027"), .push(.season(id: "lent-2027")))
        XCTAssertEqual(GardenRouter.action("/gift-pass/ABCD-EFGH-IJKL?ref=T009"), .push(.giftPass(code: "ABCD-EFGH-IJKL", ref: "T009")), "받은 선물권 화면(2026-12-19 되살림)")
        XCTAssertEqual(GardenRouter.action("/gift-pass/preview"), .unknown, "맛보기는 웹")
        XCTAssertEqual(GardenRouter.action("/login?next=%2Flibrary%2Ftrial"), .login)
        XCTAssertEqual(GardenRouter.action("/group"), .group)
    }

    func testAdventLineFollowsKoreanCalendar() {
        func day(_ y: Int, _ m: Int, _ d: Int) -> Date {
            GardenDate.kstCalendar.date(from: DateComponents(year: y, month: m, day: d, hour: 12))!
        }
        XCTAssertNil(SeasonAdvent.line(today: day(2026, 11, 28)), "2026 대림절 첫 주일은 11월 29일")
        XCTAssertEqual(SeasonAdvent.line(today: day(2026, 11, 29)), "오늘 1번째 말씀 · 성탄까지 26일")
        XCTAssertEqual(SeasonAdvent.line(today: day(2026, 12, 3)), "오늘 3번째 말씀 · 성탄까지 22일")
        XCTAssertEqual(SeasonAdvent.line(today: day(2026, 12, 25)), "오늘은 성탄절")
        XCTAssertEqual(SeasonAdvent.line(today: day(2026, 12, 26)), "25절 모두 열렸어요")
    }

    func testRecordExportGuard() {
        XCTAssertTrue(RecordExportText.valid("성경 퀴즈 노트 — 내 기록 사본\n심은 말씀 3\n푼 문제 5\n출석한 날 2"))
        XCTAssertFalse(RecordExportText.valid("<html>"))
        XCTAssertEqual(RecordExportText.failure(status: 404), "아직 내려받을 기록이 없어요. 문제를 푼 뒤 다시 시도해 주세요.")
    }
}
