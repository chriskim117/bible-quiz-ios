import XCTest
@testable import BibleQuizNote

/// 퀴즈 화면 1.1.31 동등 — 안드로이드 NativeRoutes.kt QuizEntry.parse · QuizViewModel · QuizScreen Result · ReciteDrafts.kt ·
/// ResultCards.kt AskToListenCard · NativeQuizListen.kt · Copyright.kt 와 같은 규칙·문장
@MainActor
final class QuizParityTests: XCTestCase {
    private func items(_ query: String) -> [URLQueryItem] { URLComponents(string: "/?" + query)?.queryItems ?? [] }

    // MARK: 1. 오늘의 퀴즈 알림

    func testDailyQuizRoute() {
        // 서버 lib/jobs/send-daily-quiz.ts 가 싣는 모양 그대로
        XCTAssertEqual(AppRoute.of("/?dailyQuiz=31102&new=2026-12-03"), .quiz(.daily(verseId: 31102)))
        XCTAssertEqual(AppRoute.of("/?dailyQuiz=31102&mode=quiz"), .quiz(.daily(verseId: 31102)), "mode=quiz 는 충돌이 아니다")
        // 틀린 링크는 다른 문제로 바꾸지 않고 오류 문장
        let bad = QuizEntry.invalid(message: QuizEntry.dailyError)
        XCTAssertEqual(QuizEntry.dailyError, "오늘의 퀴즈 링크를 확인하지 못했어요. 받은 알림을 다시 열어 주세요.")
        for q in ["dailyQuiz=abc", "dailyQuiz=0", "dailyQuiz=-3", "dailyQuiz=", "dailyQuiz=1.5", "dailyQuiz=99999999999",
                  "dailyQuiz=3&dailyQuiz=4", "dailyQuiz=3&retry=4", "dailyQuiz=3&verse=4", "dailyQuiz=3&goalBook=1",
                  "dailyQuiz=3&goalChapter=1", "dailyQuiz=3&mode=recite"] {
            XCTAssertEqual(QuizEntry.parse(items(q)), bad, q)
            XCTAssertEqual(AppRoute.of("/?" + q), .quiz(bad), q)
        }
        XCTAssertEqual(QuizEntry.parse(items("dailyQuiz=3&retry=")), .daily(verseId: 3), "빈 값은 충돌로 세지 않는다(웹과 같다)")
        // 알림 경로는 PushPath 를 통과한다(앱 안 경로)
        XCTAssertEqual(PushPath.internalPath("/?dailyQuiz=31102&new=2026-12-03"), "/?dailyQuiz=31102&new=2026-12-03")
        XCTAssertEqual(PushPath.url(from: ["url": "/?dailyQuiz=5&new=2026-12-03"]), "/?dailyQuiz=5&new=2026-12-03")
        // 유니버설 링크도 같은 길
        let url = URL(string: "https://play.biblequiznote.com/?dailyQuiz=7&new=2026-12-03")!
        XCTAssertEqual(BibleDeepLink.path(from: url).map(AppRoute.of), .quiz(.daily(verseId: 7)))
    }

    func testDailyQuizModelAndBody() {
        let m = QuizModel(entry: .daily(verseId: 9), drafts: nil)
        XCTAssertEqual(m.mode, "quiz", "오늘의 퀴즈는 빈칸 문제다")
        let body = QuizRequest.body(mode: "quiz", entry: .daily(verseId: 9), scope: .book(id: 1, name: "창세기"), resume: true)
        XCTAssertEqual(body["dailyVerseId"] as? Int, 9)
        XCTAssertNil(body["bookIds"], "서버는 dailyVerseId 와 범위를 함께 받지 않는다")
        XCTAssertNil(body["resume"], "진입이 있으면 이어 풀기를 청하지 않는다")
        // 틀린 링크는 출제하지 않고 문장만
        let bad = QuizModel(entry: .invalid(message: QuizEntry.dailyError), drafts: nil)
        XCTAssertEqual(bad.state, .failed(QuizEntry.dailyError))
        XCTAssertFalse(QuizEntry.daily(verseId: 1).fixesMode)
        XCTAssertTrue(QuizEntry.retry(verseId: 1).fixesMode)
    }

    func testOtherQuizKeys() {
        // 기존 진입은 그대로
        XCTAssertEqual(AppRoute.of("/?retry=5"), .quiz(.retry(verseId: 5)))
        XCTAssertEqual(AppRoute.of("/?retry=5&mode=recite"), .quiz(.recite(verseId: 5)))
        XCTAssertEqual(AppRoute.of("/?retry=5&verse=6"), .quiz(.retry(verseId: 5)), "다시 풀기가 고른 절보다 먼저다")
        // 퀴즈 열쇠만 있고 문제를 집지 않으면 평소 출제(오답 노트 「새 문제」 /?new=1)
        XCTAssertEqual(AppRoute.of("/?new=1"), .quiz(nil))
        XCTAssertEqual(AppRoute.of("/?mode=recite"), .quiz(nil))
        // 퀴즈 열쇠가 없으면 홈
        XCTAssertEqual(AppRoute.of("/?ref=AB12CD34"), .tab(.home))
        XCTAssertEqual(AppRoute.of("/?login=ok"), .tab(.home))
        XCTAssertEqual(QuizEntry.routeKeys, ["retry", "verse", "mode", "goalBook", "goalChapter", "dailyQuiz", "new", "from", "back"])
    }

    // MARK: 2. 모임 목표 장

    func testGoalChapterQuiz() {
        XCTAssertEqual(QuizEntry.goalPath(bookId: 43, chapter: 3), "/?goalBook=43&goalChapter=3")
        XCTAssertEqual(AppRoute.of(QuizEntry.goalPath(bookId: 43, chapter: 3)), .quiz(.goal(bookId: 43, chapter: 3)))
        XCTAssertEqual(AppRoute.of("/?goalBook=43"), .quiz(nil), "장이 없으면 목표가 아니다")
        XCTAssertEqual(AppRoute.of("/?goalBook=43&goalChapter=0"), .quiz(nil))
        XCTAssertEqual(AppRoute.of("/?goalBook=43&goalChapter=3&verse=9"), .quiz(.picked(verseId: 9, recite: false)), "고른 절이 목표보다 먼저다")
        let body = QuizRequest.body(mode: "recite", entry: .goal(bookId: 43, chapter: 3), scope: .testament("OT"), resume: true)
        XCTAssertEqual(body["bookIds"] as? [Int], [43])
        XCTAssertEqual(body["chapter"] as? Int, 3)
        XCTAssertEqual(body["mode"] as? String, "recite")
        XCTAssertNil(body["testament"])
        XCTAssertEqual(GroupText.goalQuizLabel, "목표 장에서 풀어 물주기")
        XCTAssertNotEqual(GroupRoute.goalQuiz(bookId: 43, chapter: 3), GroupRoute.chapter(bookId: 43, chapter: 3))
    }

    // MARK: 3. 출제 범위

    func testScopeBody() {
        XCTAssertEqual(QuizScope.all.label, "전체 성경")
        XCTAssertEqual(QuizScope.testament("OT").label, "구약")
        XCTAssertEqual(QuizScope.testament("NT").label, "신약")
        XCTAssertEqual(QuizScope.book(id: 19, name: "시편").label, "시편")
        XCTAssertEqual(QuizScope.booksFailedNotice, "책 목록을 불러오지 못했어요. 전체 성경으로는 풀 수 있어요.")
        XCTAssertEqual(QuizScope.booksRetry, "책 목록 다시 불러오기")

        let all = QuizRequest.body(mode: "quiz", entry: nil, scope: .all, resume: true)
        XCTAssertEqual(all["mode"] as? String, "quiz")
        XCTAssertEqual(all["resume"] as? Bool, true)
        XCTAssertNil(all["testament"]); XCTAssertNil(all["bookIds"])
        XCTAssertEqual(QuizRequest.body(mode: "quiz", entry: nil, scope: .testament("NT"), resume: false)["testament"] as? String, "NT")
        XCTAssertEqual(QuizRequest.body(mode: "quiz", entry: nil, scope: .book(id: 19, name: "시편"), resume: false)["bookIds"] as? [Int], [19])
        XCTAssertNil(QuizRequest.body(mode: "recite", entry: nil, scope: .all, resume: true)["resume"], "암송은 이어 풀기가 없다")
        let retry = QuizRequest.body(mode: "quiz", entry: .retry(verseId: 4), scope: .book(id: 19, name: "시편"), resume: false)
        XCTAssertEqual(retry["verseId"] as? Int, 4)
        XCTAssertNil(retry["bookIds"])
    }

    // MARK: 4. 결과 화면 문구

    func testResultTalentsAndScore() {
        XCTAssertEqual(QuizResultCopy.score(80), "80/100")
        XCTAssertEqual(QuizResultCopy.score(100), "100/100")
        let earned = QuizResultCopy.talents(Talents(earned: 10, balance: 1234, canEarn: true))
        XCTAssertEqual(earned?.badge, "+10 달란트 적립 · 보유 1,234")
        XCTAssertNil(earned?.notice)
        XCTAssertEqual(QuizResultCopy.talents(Talents(earned: 0, balance: 50, canEarn: true))?.badge, "보유 달란트 50")
        // 무료 회원 — 가진 것이 있으면 보유와 안내, 없으면 그리지 않는다
        let free = QuizResultCopy.talents(Talents(earned: 0, balance: 300, canEarn: false))
        XCTAssertEqual(free?.badge, "보유 달란트 300")
        XCTAssertEqual(free?.notice, "달란트는 구독 회원부터 모여요 · 친구 초대·오류 제보 보상은 누구나 받아요")
        XCTAssertNil(QuizResultCopy.talents(Talents(earned: 0, balance: 0, canEarn: false)))
        XCTAssertEqual(QuizResultCopy.talents(nil)?.badge, "보유 달란트 0", "응답에 없으면 안드로이드 기본값(0·모름)과 같다")
        XCTAssertEqual(QuizResultCopy.grouped(1234567), "1,234,567")
        XCTAssertEqual(QuizResultCopy.grouped(999), "999")
        XCTAssertEqual(QuizResultCopy.grouped(1000), "1,000")
        // canEarn 은 응답에서 읽힌다
        let json = #"{"score":100,"isCorrect":true,"verseText":"t","verseId":1,"talents":{"earned":0,"balance":0,"canEarn":false}}"#
        let g = ApiClient.decode(Grade.self, Data(json.utf8))
        XCTAssertEqual(g?.talents?.canEarn, false)
        XCTAssertNil(QuizResultCopy.talents(g?.talents))
        let quiz = #"{"attemptId":"a","reference":{"bookId":1,"bookName":"창세기","chapter":1,"verse":1},"maskedText":"x","verseRevision":"r1"}"#
        XCTAssertEqual(ApiClient.decode(Quiz.self, Data(quiz.utf8))?.verseRevision, "r1")
    }

    func testGardenLine() {
        XCTAssertNil(QuizResultCopy.gardenLine(nil))
        XCTAssertNil(QuizResultCopy.gardenLine(GradeGarden(event: "none")))
        XCTAssertEqual(QuizResultCopy.gardenLine(GradeGarden(event: "planted"))?.text, "🌱 이 말씀이 정원에 심겼어요 · 내일 물 주러 오세요")
        XCTAssertEqual(QuizResultCopy.gardenLine(GradeGarden(event: "planted"))?.path, "/garden")
        XCTAssertEqual(QuizResultCopy.gardenLine(GradeGarden(event: "grown", stage: 2))?.text, "🌿 말씀이 자랐어요 — 자람")
        let fruit = QuizResultCopy.gardenLine(GradeGarden(event: "grown", stage: 4))
        XCTAssertEqual(fruit?.text, "🍎 믿음의 나무에 열매 하나가 맺혔어요! 보러 가기")
        XCTAssertEqual(fruit?.path, "/garden#faith-tree")
        XCTAssertEqual(QuizResultCopy.gardenLine(GradeGarden(event: "watered"))?.text, "💧 복습했어요 · 정원에서 다음 물주기 시각 확인하기")
        XCTAssertEqual(QuizResultCopy.gardenLine(GradeGarden(event: "replant"))?.text, "🌧 성장 단계는 그대로예요 · 정원에서 다시 복습해 보세요")
        // 정원 링크는 앱 안 경로로 열린다
        XCTAssertEqual(AppRoute.of("/garden"), .tab(.garden))
        XCTAssertEqual(AppRoute.of("/garden#faith-tree"), .tab(.garden))
        XCTAssertNotNil(PushPath.internalPath("/garden#faith-tree"))
    }

    func testTypedShownOnlyForImperfectRecite() {
        XCTAssertTrue(QuizResultCopy.showsTyped(recite: true, score: 70, typed: "태초에"))
        XCTAssertFalse(QuizResultCopy.showsTyped(recite: true, score: 100, typed: "태초에"))
        XCTAssertFalse(QuizResultCopy.showsTyped(recite: false, score: 0, typed: "x"))
        XCTAssertFalse(QuizResultCopy.showsTyped(recite: true, score: 10, typed: ""))
    }

    func testAutoListen() {
        XCTAssertEqual(QuizListen.autoDelayMs(correct: true), 900)
        XCTAssertEqual(QuizListen.autoDelayMs(correct: false), 400)
        XCTAssertEqual(QuizListen.toggleLabel(on: true), "자동 낭독 끄기")
        XCTAssertEqual(QuizListen.toggleLabel(on: false), "자동 낭독 켜기")
        XCTAssertEqual(SoundPrefs.ttsKey, "sound.tts", "결과 화면의 스위치는 설정의 자동 낭독과 같은 값이다")
    }

    // MARK: 7. 고지

    func testNarrationNotice() {
        XCTAssertEqual(Copyright.narration, "낭독은 자동 생성된 음성입니다")
        XCTAssertEqual(Copyright.short, "성경전서 개역개정판 · 재단법인 대한성서공회")
    }

    // MARK: 5. 암송 부탁

    func testAskAccessParsing() {
        XCTAssertEqual(AskRules.access(from: Data(#"{"group":true,"premium":false,"asked":false}"#.utf8)),
                       RecitationAccess(group: true, premium: false, asked: false))
        XCTAssertNil(AskRules.access(from: Data(#"{"group":true,"premium":false}"#.utf8)), "셋 중 하나라도 없으면 모른다")
        XCTAssertNil(AskRules.access(from: Data(#"{"group":1,"premium":0,"asked":0}"#.utf8)), "숫자는 참/거짓이 아니다")
        XCTAssertNil(AskRules.access(from: Data("x".utf8)))
        XCTAssertEqual(AskRules.path(attemptId: "abc-123"), "/api/recitation?attemptId=abc-123")
        XCTAssertEqual(AskRules.path(attemptId: "a&b=c"), "/api/recitation?attemptId=a%26b%3Dc")
    }

    func testAskRulesAndCopy() {
        var s = AskState(access: RecitationAccess(group: true, premium: true, asked: false))
        XCTAssertTrue(AskRules.canAsk(s))
        s.sending = true; XCTAssertFalse(AskRules.canAsk(s)); s.sending = false
        s.access?.premium = false; XCTAssertFalse(AskRules.canAsk(s), "부탁은 구독 회원 기능")
        s.access = RecitationAccess(group: false, premium: true, asked: false); XCTAssertFalse(AskRules.canAsk(s), "조원만")
        s.access = RecitationAccess(group: true, premium: true, asked: true); XCTAssertFalse(AskRules.canAsk(s), "이미 부탁했다")
        XCTAssertFalse(AskRules.canAsk(AskState()))

        XCTAssertEqual(AskRules.askButtonLabel(AskState()), "우리 조에 들어봐 달라고 하기")
        XCTAssertEqual(AskRules.askButtonLabel(AskState(sending: true)), "부탁하는 중…")
        XCTAssertEqual(AskRules.askButtonLabel(AskState(checking: true)), "부탁 상태 확인 중…")
        XCTAssertEqual(AskRules.askedLine(nil), "우리 조에 부탁했어요.")
        XCTAssertEqual(AskRules.askedLine(AskNotified(sent: 2, noPush: 1, total: 3)), "우리 조에 부탁했어요. 조원 3명 중 2명에게 알렸어요 · 1명은 알림을 켜지 않았어요.")
        XCTAssertEqual(AskRules.askedLine(AskNotified(sent: 3, noPush: 0, total: 3)), "우리 조에 부탁했어요. 조원 3명 중 3명에게 알렸어요.")
        XCTAssertEqual(AskRules.feedbackLink, "모임에서 받은 피드백 확인하기")
        XCTAssertEqual(AskRules.premiumOnly, "부탁하기는 구독 회원 기능이에요 · 다른 조원 암송 들어주기는 무료예요")
        XCTAssertEqual(AskRules.joinFirst, "먼저 모임에 참여해 주세요 · 모임 만들기·참여하기")

        // 모호한 쓰기(네트워크·409·5xx)는 다시 보내지 않고 접수 여부를 읽는다
        XCTAssertTrue(AskRules.ambiguous(.network(message: "x")))
        XCTAssertTrue(AskRules.ambiguous(.http(status: 409, error: nil)))
        XCTAssertTrue(AskRules.ambiguous(.http(status: 503, error: nil)))
        XCTAssertFalse(AskRules.ambiguous(.http(status: 403, error: nil)))
        XCTAssertFalse(AskRules.ambiguous(.ok(status: 200, data: Data())))
        XCTAssertEqual(AskRules.noticeAfterRecheck(nil), "부탁 접수 상태를 확인하지 못했어요. 다시 확인해 주세요.")
        XCTAssertNil(AskRules.noticeAfterRecheck(RecitationAccess(group: true, premium: true, asked: true)))
        XCTAssertEqual(AskRules.noticeAfterRecheck(RecitationAccess(group: true, premium: true, asked: false)), "부탁이 접수되지 않았어요. 다시 시도해 주세요.")
        // 알림 결과 응답(notified 필드가 빠져도 0)
        XCTAssertEqual(ApiClient.decode(AskNotified.self, Data(#"{"sent":1}"#.utf8)), AskNotified(sent: 1, noPush: 0, total: 0))
    }

    // MARK: 6. 암송 임시 저장

    private func drafts(_ name: String, clock: @escaping () -> Int64) -> ReciteDrafts {
        let d = UserDefaults(suiteName: name)!
        d.removePersistentDomain(forName: name)
        return ReciteDrafts(defaults: d, now: clock)
    }

    func testDraftSaveLoadAndRevision() {
        var t: Int64 = 1_800_000_000_000
        let store = drafts("quiz-drafts-rev", clock: { t })
        let v = ReciteDrafts.Verse(bookId: 1, chapter: 1, verse: 1, verseEnd: nil, revision: "r1")
        XCTAssertEqual(store.load(user: nil, verse: v), .none)
        store.save(user: nil, verse: v, text: "태초에")
        XCTAssertEqual(store.load(user: nil, verse: v), .found(text: "태초에", at: t))
        // 계정별로 나뉜다 — 손님 초안을 로그인한 사람에게 보이지 않는다
        XCTAssertEqual(store.load(user: "ABCD1234", verse: v), .none)
        store.save(user: "ABCD1234", verse: v, text: "내 초안")
        XCTAssertEqual(store.load(user: "ABCD1234", verse: v), .found(text: "내 초안", at: t))
        XCTAssertEqual(store.load(user: nil, verse: v), .found(text: "태초에", at: t))
        // 판이 바뀌면 묻는다(changed), 판을 모르면 묻기만 한다
        var v2 = v; v2.revision = "r2"
        XCTAssertEqual(store.load(user: nil, verse: v2), .stale(text: "태초에", at: t, changed: true))
        var v3 = v; v3.revision = nil
        XCTAssertEqual(store.load(user: nil, verse: v3), .stale(text: "태초에", at: t, changed: false))
        // 범위 절은 따로
        let range = ReciteDrafts.Verse(bookId: 1, chapter: 1, verse: 1, verseEnd: 2, revision: "r1")
        XCTAssertEqual(store.load(user: nil, verse: range), .none)
        // 빈 글은 지운다
        store.save(user: nil, verse: v, text: "   ")
        XCTAssertEqual(store.load(user: nil, verse: v), .none)
        // 지우기
        store.discard(user: "ABCD1234", verse: v)
        XCTAssertEqual(store.load(user: "ABCD1234", verse: v), .none)
        t += 1
    }

    func testDraftLimits() {
        var t: Int64 = 1_800_000_000_000
        let store = drafts("quiz-drafts-limits", clock: { t })
        let v = ReciteDrafts.Verse(bookId: 1, chapter: 1, verse: 1, revision: "r")
        // 4,000자를 넘으면 저장하지 않는다
        store.save(user: nil, verse: v, text: String(repeating: "가", count: 4001))
        XCTAssertEqual(store.load(user: nil, verse: v), .none)
        store.save(user: nil, verse: v, text: String(repeating: "가", count: 4000))
        XCTAssertEqual(store.count, 1)
        // 7일이 지나면 버린다
        t += ReciteDrafts.ttlMs
        XCTAssertEqual(store.load(user: nil, verse: v), .none)
        XCTAssertEqual(store.count, 0)
        // 최신 20개까지만
        for i in 1...25 {
            t += 1000
            store.save(user: nil, verse: ReciteDrafts.Verse(bookId: 1, chapter: 1, verse: i, revision: "r"), text: "절 \(i)")
        }
        XCTAssertEqual(store.count, 20)
        XCTAssertEqual(store.load(user: nil, verse: ReciteDrafts.Verse(bookId: 1, chapter: 1, verse: 5, revision: "r")), .none, "오래된 것부터 빠진다")
        XCTAssertEqual(store.load(user: nil, verse: ReciteDrafts.Verse(bookId: 1, chapter: 1, verse: 25, revision: "r")), .found(text: "절 25", at: t))
        XCTAssertEqual(ReciteDrafts.maxDrafts, 20)
        XCTAssertEqual(ReciteDrafts.maxChars, 4000)
        XCTAssertEqual(ReciteDrafts.ttlMs, 7 * 24 * 60 * 60 * 1000)
    }

    func testDraftAgeAndCopy() {
        XCTAssertEqual(ReciteDrafts.describeAge(at: 0, now: 30_000), "방금 전")
        XCTAssertEqual(ReciteDrafts.describeAge(at: 0, now: 3 * 60_000), "3분 전")
        XCTAssertEqual(ReciteDrafts.describeAge(at: 0, now: 2 * 3_600_000), "2시간 전")
        XCTAssertEqual(ReciteDrafts.describeAge(at: 0, now: 3 * 86_400_000), "3일 전")
        XCTAssertEqual(ReciteDrafts.describeAge(at: 10, now: 0), "방금 전", "미래 시각은 0 으로")
        XCTAssertEqual(DraftNotice.restored(age: "3분 전").message, "3분 전에 쓰다 만 내용을 불러왔어요. 이 기기에만 저장돼요.")
        XCTAssertEqual(DraftNotice.offer(text: "x", age: "1시간 전", stale: true).message, "1시간 전에 쓰던 내용이 있는데, 그 사이 말씀 본문이 바뀌었어요.")
        XCTAssertEqual(DraftNotice.offer(text: "x", age: "1시간 전", stale: false).message, "1시간 전에 쓰던 내용이 있어요.")
        XCTAssertEqual(DraftNotice.discardLabel, "지우고 새로 쓰기")
    }

    func testDraftIgnoresFutureAndBrokenData() {
        let name = "quiz-drafts-broken"
        let d = UserDefaults(suiteName: name)!
        d.removePersistentDomain(forName: name)
        let now: Int64 = 1_800_000_000_000
        d.set("not json", forKey: ReciteDrafts.defaultsKey)
        let store = ReciteDrafts(defaults: d, now: { now })
        let v = ReciteDrafts.Verse(bookId: 2, chapter: 3, verse: 4, revision: "r")
        XCTAssertEqual(store.load(user: nil, verse: v), .none, "깨진 저장값은 비운 것으로")
        // 5분보다 먼 미래 시각의 초안은 믿지 않는다
        d.set(#"{"guest|2:3:4":{"text":"x","at":\#(now + ReciteDrafts.futureSkewMs + 1),"rev":"r"}}"#, forKey: ReciteDrafts.defaultsKey)
        XCTAssertEqual(store.load(user: nil, verse: v), .none)
        d.set(#"{"guest|2:3:4":{"text":"x","at":\#(now + 1000),"rev":"r"}}"#, forKey: ReciteDrafts.defaultsKey)
        XCTAssertEqual(store.load(user: nil, verse: v), .found(text: "x", at: now + 1000))
    }

    // MARK: 추가 ① 고른 절(pickedVerseId)

    func testPickedVerseEntry() {
        XCTAssertEqual(AppRoute.of("/?verse=7"), .quiz(.picked(verseId: 7, recite: false)))
        XCTAssertEqual(AppRoute.of("/?verse=7&mode=recite"), .quiz(.picked(verseId: 7, recite: true)))
        XCTAssertEqual(AppRoute.of("/?mode=quiz&verse=7&ref=AB12&s=story"), .quiz(.picked(verseId: 7, recite: false)))
        XCTAssertEqual(AppRoute.of("/?retry=7"), .quiz(.retry(verseId: 7)), "다시 풀기는 그대로")
        XCTAssertEqual(AppRoute.of("/?verse=0"), .quiz(nil))
        let body = QuizRequest.body(mode: "quiz", entry: .picked(verseId: 7, recite: false), scope: .testament("OT"), resume: true)
        XCTAssertEqual(body["pickedVerseId"] as? Int, 7)
        XCTAssertNil(body["verseId"], "다시 풀기 한도로 보내지 않는다")
        XCTAssertNil(body["testament"]); XCTAssertNil(body["resume"])
        XCTAssertEqual(QuizModel(entry: .picked(verseId: 7, recite: true), drafts: nil).mode, "recite")
        XCTAssertEqual(QuizModel(entry: .picked(verseId: 7, recite: false), drafts: nil).mode, "quiz")
        XCTAssertTrue(QuizEntry.picked(verseId: 1, recite: false).fixesMode)
        XCTAssertEqual(GardenRouter.action("/?verse=12&mode=recite"), .quiz(verseId: 12, recite: true, picked: true))
        XCTAssertEqual(GardenRouter.action("/?retry=12&verse=13"), .quiz(verseId: 12), "정원에서도 다시 풀기가 먼저")
    }

    // MARK: 추가 ② 힌트 409

    func testHintConflict() {
        let limit = ReciteHintRules.conflict(error: "HINT_LIMIT", limit: 4)
        XCTAssertTrue(limit.closed)
        XCTAssertEqual(limit.note, "힌트는 여기까지예요(4회). 남은 부분은 기억을 더듬어 써 보세요.")
        let retry = ReciteHintRules.conflict(error: "RETRY", limit: 4)
        XCTAssertFalse(retry.closed, "겹친 요청은 닫지 않는다")
        XCTAssertEqual(retry.note, "다시 한 번 눌러 주세요.")
        let graded = ReciteHintRules.conflict(error: "ALREADY_GRADED", limit: 4)
        XCTAssertTrue(graded.closed)
        XCTAssertEqual(graded.note, "이미 채점한 문제예요.")
        XCTAssertEqual(ReciteHintRules.conflict(error: nil, limit: 4).note, "이미 채점한 문제예요.")
        XCTAssertEqual(ReciteHintRules.buttonLabel(busy: false, count: 1, limit: 4), "다음 어절 힌트 · 한도는 어절 절반 (1/4)")
        XCTAssertEqual(ReciteHintRules.buttonLabel(busy: false, count: 0, limit: 0), "다음 어절 힌트 · 한도는 어절 절반 (0/?)")
        XCTAssertEqual(ReciteHintRules.buttonLabel(busy: true, count: 1, limit: 4), "힌트 받는 중…")
    }

    // MARK: 추가 ③ 답 비교 줄 조사

    private struct JosaCase: Decodable { let stem: String; let suffix: String; let withJosa: String; let punct: String }

    func testJosaMatchesWebFixture() throws {
        let url = try XCTUnwrap(Bundle(for: QuizParityTests.self).url(forResource: "JosaCases", withExtension: "json"))
        let cases = try JSONDecoder().decode([JosaCase].self, from: Data(contentsOf: url))
        XCTAssertGreaterThan(cases.count, 500)
        let wrong = cases.filter { CertJosa.with($0.stem, $0.suffix) != $0.withJosa || CertJosa.split($0.suffix).punct != $0.punct }
        XCTAssertEqual(wrong.map { "\($0.stem)+\($0.suffix)" }, [], "웹 lib/josa.ts 기대값(안드로이드 josa-cases.json)과 다르다")
    }

    func testAnswerLines() {
        let right = GradedBlank(index: 9, word: "하나님이", stem: "하나님", suffix: "이", userAnswer: "하나님", correct: true)
        let wrong = GradedBlank(index: 2, word: "다윗에게", stem: "다윗", suffix: "에게", userAnswer: "사람", correct: false)
        XCTAssertEqual(QuizAnswerLine.line(0, right), "빈칸 1: ✓ 하나님이")
        XCTAssertEqual(QuizAnswerLine.line(1, wrong), "빈칸 2: 사람에게 → 다윗에게")
        let josa = GradedBlank(index: 0, word: "여호와를", stem: "여호와", suffix: "를", userAnswer: "하나님", correct: false)
        XCTAssertEqual(QuizAnswerLine.line(0, josa), "빈칸 1: 하나님을 → 여호와를", "받침에 맞춰 조사를 바꾼다")
        let none = GradedBlank(index: 0, word: "땅이", stem: "땅", suffix: "이", userAnswer: nil, correct: false)
        XCTAssertEqual(QuizAnswerLine.line(0, none), "빈칸 1: (고르지 않음) → 땅이")
        XCTAssertFalse(QuizAnswerLine.shows(Grade(score: 100, isCorrect: true, verseText: "", verseId: 1)))
        XCTAssertTrue(QuizAnswerLine.shows(Grade(score: 50, isCorrect: false, verseText: "", verseId: 1)))
        XCTAssertTrue(QuizAnswerLine.shows(Grade(score: 90, isCorrect: true, verseText: "", verseId: 1)))
    }

    // MARK: 추가 ④ 한도 화면 구독 안내

    func testLimitSubscribe() {
        XCTAssertEqual(QuizLimitCopy.subscribeLine, "구독하면 하루 50구절까지 풀 수 있어요.")
        XCTAssertEqual(QuizLimitCopy.gardenAction, "그동안 심은 말씀 정원 둘러보기")
        XCTAssertTrue(QuizLimitCopy.isFree(plan: nil), "손님·플랜 없음은 무료")
        XCTAssertTrue(QuizLimitCopy.isFree(plan: ""))
        XCTAssertFalse(QuizLimitCopy.isFree(plan: "premium"))
        XCTAssertTrue(QuizLimitCopy.showsSubscribe(free: true, available: true))
        XCTAssertFalse(QuizLimitCopy.showsSubscribe(free: true, available: false), "앱 안 결제가 꺼지면 안내도 없다")
        XCTAssertFalse(QuizLimitCopy.showsSubscribe(free: false, available: true), "구독 회원의 50구절 한도엔 권하지 않는다")
        XCTAssertFalse(QuizLimitCopy.showsSubscribe(free: nil, available: true), "모르면 권하지 않는다")
        XCTAssertEqual(SubscribeGate.identifier("quiz"), "subscribe-cta.quiz")
        XCTAssertEqual(SubscribeGate.identifier("recitation"), "subscribe-cta.recitation")
    }

    // MARK: 추가 ⑤ 퀴즈 바닥 약관 링크

    func testFooterLegalLinks() {
        XCTAssertEqual(QuizFooter.links.map { $0.label }, ["이용약관", "개인정보처리방침"])
        XCTAssertEqual(QuizFooter.links.map { $0.document }, ["terms", "privacy"])
        for link in QuizFooter.links {
            XCTAssertTrue(CommonRoute.legalDocuments.contains(link.document), "앱 안 약관 문서(native-legal.json)로 연다")
            XCTAssertEqual(CommonRoute(path: "/" + link.document), .legal(document: link.document, anchor: nil))
        }
    }
}
