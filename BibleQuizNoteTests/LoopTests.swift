import XCTest
@testable import BibleQuizNote

/// 말씀 순환(2026-12-01) — 웹 lib/loop-copy.ts·lib/share/short-link.ts·app/api/journal/line 과 같은 문장·규칙·계약
@MainActor
final class LoopTests: XCTestCase {
    // MARK: 문장(글자 그대로)

    func testCopyMatchesWeb() {
        XCTAssertEqual(LoopCopy.onboardingTitle, "성경 퀴즈 노트에 오신 것을 환영해요 🌿")
        XCTAssertEqual(LoopCopy.onboardingLead, "한 구절이 이렇게 자라요")
        XCTAssertEqual(LoopCopy.steps.map(\.title), ["만나기", "심기", "깊이 보기", "내 말로", "나누기", "돌보기", "열매", "건네기"])
        XCTAssertEqual(LoopCopy.steps.map(\.icon), ["🎬", "✏️", "🌱", "💬", "👥", "💧", "🍎", "🎁"])
        XCTAssertEqual(LoopCopy.steps[1].body, "맞히면 정원에")
        XCTAssertEqual(LoopCopy.steps[7].body, "카드로 친구에게")
        XCTAssertEqual(LoopCopy.onboardingCta, "첫 구절 심으러 가기")
        XCTAssertEqual(OnboardingIntroView.limitLine(true), "하루 10구절씩 무료예요.")
        XCTAssertEqual(OnboardingIntroView.limitLine(false), "구독 중이라 하루 50구절까지 풀 수 있어요.")
        XCTAssertNil(OnboardingIntroView.limitLine(nil))

        // 구절 카드 다섯 줄 — 늘리지 않는다(거미줄 금지)
        XCTAssertEqual(VerseCardAction.allCases.map(\.rawValue), ["memorize", "commentary", "line", "notes", "give"])
        XCTAssertEqual(VerseCardAction.allCases.map(\.label), ["외우기", "해설", "내 말로 한 줄", "이 구절 나눔", "건네기"])
        XCTAssertEqual(VerseCardAction.allCases.map(\.go), ["퀴즈", "열기", "쓰기", "보기", "카드·선물"])
        XCTAssertEqual(VerseCardAction.allCases.map(\.icon), ["✏️", "🌱", "💬", "👥", "🎁"])
        XCTAssertEqual(LoopCopy.verseCardMore, "이 구절 더 보기")
        // 정원 그림 아래 설명·단추(2026-12-02) — 안드로이드 LoopTest.gardenIntroMatchesIos 가 이 파일과 글자를 맞춘다
        XCTAssertEqual(LoopCopy.gardenIntroCta, "말씀 서재 둘러보기")
        // 12-02 서재 그림 설명으로 바뀌었다(3dbe5c52) — 시험만 옛 문장에 머물러 있었다
        XCTAssertTrue(LoopCopy.gardenIntro.hasPrefix("산상수훈·사랑장처럼 한 본문을 한 권씩"))

        XCTAssertEqual(LoopCopy.lineTitle, "이 말씀, 내 말로 한 줄")
        XCTAssertEqual(LoopCopy.linePlaceholder, "이 말씀이 오늘 나에게 하는 말")
        XCTAssertEqual(LoopCopy.lineShare, "나눔에도 올리기")
        XCTAssertEqual(LoopCopy.lineSave, "남기기")
        XCTAssertEqual(LoopCopy.lineSaved, "내 묵상 기록에 남겼어요.")
        XCTAssertEqual(LoopCopy.lineShared, "나눔에도 올렸어요.")
        XCTAssertEqual(LoopCopy.lineGuest, "로그인하면 내 말로 한 줄을 남길 수 있어요.")
        XCTAssertEqual(LoopCopy.lineMax, 300)

        XCTAssertEqual(LoopCopy.nextStepLabel[.commentary], "🌱 이 말씀 해설 보기")
        XCTAssertEqual(LoopCopy.nextStepLabel[.line], "💬 이 말씀, 내 말로 한 줄")
        XCTAssertEqual(LoopCopy.nextStepLabel[.next], "다음 문제")
        XCTAssertEqual(LoopCopy.nextStepLabel[.give], "🎁 이 열매를 카드로 건네기")
        XCTAssertNil(LoopCopy.nextStepLabel[.back])

        XCTAssertEqual(LoopCopy.returnKeys, ["relay", "weekly-plan", "journey", "library"])
        XCTAssertEqual(Set(LoopCopy.returnLabel.keys), Set(LoopCopy.returnKeys))
        XCTAssertEqual(LoopCopy.returnLabel["relay"], "← 맡은 릴레이로 돌아가기")
        XCTAssertEqual(LoopCopy.returnLabel["weekly-plan"], "← 이번 주 계획으로 돌아가기")
        XCTAssertEqual(LoopCopy.returnLabel["journey"], "← 여정으로 돌아가기")
        XCTAssertEqual(LoopCopy.returnLabel["library"], "← 코스로 돌아가기")
        XCTAssertEqual(LoopCopy.courseDoneCert, "🏅 암송 인증 도전")
        XCTAssertEqual(LoopCopy.courseDoneNext, "다음 코스 →")
        XCTAssertEqual(LoopCopy.journalToNote, "이 구절 나눔으로 올리기")
    }

    // MARK: 다음 한 걸음

    func testNextStepFrontRuleWins() {
        func step(from: String? = nil, event: String? = nil, fruit: Bool = false, opened: Bool = false, correct: Bool = true) -> NextStepKind {
            LoopRules.nextStep(from: from, gardenEvent: event, fruit: fruit, commentaryOpened: opened, correct: correct)
        }
        XCTAssertEqual(step(from: "relay", fruit: true), .back)
        XCTAssertEqual(step(from: "모르는값"), .next)
        XCTAssertEqual(step(event: "planted", correct: false), .next)
        XCTAssertEqual(step(fruit: true, opened: true), .give)
        XCTAssertEqual(step(event: "planted", opened: true), .line)
        XCTAssertEqual(step(event: "planted"), .commentary)
        XCTAssertEqual(step(event: "grown"), .next)
        XCTAssertEqual(LoopRules.cardAction(.commentary), .commentary)
        XCTAssertEqual(LoopRules.cardAction(.line), .line)
        XCTAssertEqual(LoopRules.cardAction(.give), .give)
        XCTAssertNil(LoopRules.cardAction(.next))
        XCTAssertNil(LoopRules.cardAction(.back))
    }

    func testResultStepFromGrade() {
        func grade(_ correct: Bool, _ event: String?, _ stage: Int?) -> Grade {
            Grade(score: correct ? 100 : 0, isCorrect: correct, verseText: "본문", verseId: 7, garden: GradeGarden(event: event, stage: stage))
        }
        XCTAssertEqual(QuizView.step(from: nil, grade: grade(true, "grown", 4), commentaryOpened: false), .give, "열매가 맺혔으면 건네기")
        XCTAssertEqual(QuizView.step(from: nil, grade: grade(true, "planted", 0), commentaryOpened: false), .commentary)
        XCTAssertEqual(QuizView.step(from: nil, grade: grade(true, "planted", 0), commentaryOpened: true), .line)
        XCTAssertEqual(QuizView.step(from: nil, grade: grade(false, "replant", 4), commentaryOpened: true), .next, "틀리면 다음 문제")
        XCTAssertEqual(QuizView.step(from: "journey", grade: grade(true, "grown", 4), commentaryOpened: true), .back)
        // 서버 응답의 stage·nextReviewAt 을 읽는다
        let json = #"{"score":100,"isCorrect":true,"verseText":"t","verseId":3,"garden":{"event":"grown","stage":4,"nextReviewAt":"2026-12-31T00:00:00.000Z"}}"#
        let g = try? JSONDecoder().decode(Grade.self, from: Data(json.utf8))
        XCTAssertEqual(g?.garden?.stage, 4)
        XCTAssertEqual(g?.garden?.nextReviewAt, "2026-12-31T00:00:00.000Z")
    }

    // MARK: 들어온 곳 유지

    func testFromKeptThroughRoutesAndModel() {
        XCTAssertEqual(LoopRules.from("relay"), "relay")
        XCTAssertNil(LoopRules.from("evil"))
        XCTAssertNil(LoopRules.from(nil))
        XCTAssertEqual(GardenRouter.action("/?retry=12&mode=quiz&from=journey"), .quiz(verseId: 12, recite: false, from: "journey"))
        XCTAssertEqual(GardenRouter.action("/?retry=12&mode=recite&from=relay"), .quiz(verseId: 12, recite: true, from: "relay"))
        XCTAssertEqual(GardenRouter.action("/?retry=12&from=library"), .quiz(verseId: 12, from: "library"))
        XCTAssertEqual(GardenRouter.action("/?retry=12&from=nope"), .quiz(verseId: 12), "모르는 표지는 버린다")
        XCTAssertEqual(GardenRouter.action("/?retry=12"), .quiz(verseId: 12))
        // 모델은 from 을 한 번 받아 끝까지 쥔다(다음 문제로 넘어가도 같은 돌아가기)
        let m = QuizModel(entry: .recite(verseId: 5), from: "weekly-plan")
        XCTAssertEqual(m.from, "weekly-plan")
        XCTAssertEqual(m.mode, "recite")
        XCTAssertNil(QuizModel(entry: .retry(verseId: 5), from: "x").from)
        XCTAssertNil(QuizModel(entry: nil).from)
        XCTAssertNotEqual(GroupRoute.quiz(verseId: 1, recite: true, from: "relay"), GroupRoute.quiz(verseId: 1, recite: true))
    }

    // MARK: 짧은 주소 /v/

    func testShortCodeMatchesWeb() {
        XCTAssertEqual(ShortLink.verse(verseId: 45318, ref: nil).code, "yyu")
        XCTAssertEqual(ShortLink.verse(verseId: 45318, ref: "MD8CUBU8").code, "yyu-MD8CUBU8")
        XCTAssertEqual(ShortLink.verse(verseId: 45318, ref: "md8cubu8").code, "yyu-MD8CUBU8")
        XCTAssertEqual(ShortLink.verse(verseId: 45318, ref: "x").code, "yyu", "규칙에 맞지 않는 코드는 붙이지 않는다")
        XCTAssertEqual(ShortLink.invite(ref: "MD8CUBU8").code, "i-MD8CUBU8")
        XCTAssertEqual(ShortLink.verse(verseId: 31085, ref: nil).code, "nzh")
        XCTAssertEqual(ShortLink.parse("o0h"), .verse(verseId: 31121, ref: nil))
        XCTAssertEqual(ShortLink.parse("o0h-md8cubu8"), .verse(verseId: 31121, ref: "MD8CUBU8"))
        XCTAssertEqual(ShortLink.parse("i-MD8CUBU8"), .invite(ref: "MD8CUBU8"))
        for bad in ["", "i", "a-b-c", "o0h-x", "ABC", "zzzzz", String(repeating: "1", count: 25)] { XCTAssertNil(ShortLink.parse(bad), bad) }
        XCTAssertEqual(ShortLink.verseURL(origin: "https://play.biblequiznote.com", verseId: 45318, userCode: "MD8CUBU8"),
                       "https://play.biblequiznote.com/v/yyu-MD8CUBU8")
        XCTAssertEqual(ShortLink.appPath("/v/yyu-MD8CUBU8"), "/?verse=45318&ref=MD8CUBU8&s=story")
        XCTAssertEqual(ShortLink.appPath("/v/i-MD8CUBU8"), "/?ref=MD8CUBU8&s=story")
        XCTAssertNil(ShortLink.appPath("/bible/1/1"))
        XCTAssertEqual(AppRoute.of("/v/yyu"), .quiz(.picked(verseId: 45318, recite: false)), "앱이 받은 짧은 주소는 그 절 퀴즈(고른 절)")
        let cert = CertItem(certNo: 1, bookId: 19, chapter: 23, label: "시편 23편", date: "2026-12-01")
        XCTAssertEqual(CertArt.shareText(cert, origin: "https://o", firstVerseId: 45318, userCode: "MD8CUBU8"),
                       "🏅 시편 23편 암송 인증 — 성경 퀴즈 노트\nhttps://o/v/yyu-MD8CUBU8")
        XCTAssertEqual(CertArt.shareText(cert, origin: "https://o", firstVerseId: nil, userCode: "MD8CUBU8"), "🏅 시편 23편 암송 인증 — 성경 퀴즈 노트")
    }

    // MARK: 내 말로 한 줄 — 요청 모양·응답 해석

    func testLineRequestShape() {
        let b = JournalLine.body(verseId: 9, text: "  오늘   나를\n붙드시는 말씀 ", share: false)
        XCTAssertEqual(b["verseId"] as? Int, 9)
        XCTAssertEqual(b["text"] as? String, "오늘 나를 붙드시는 말씀")
        XCTAssertNil(b["share"], "끄면 싣지 않는다(서버 스키마 strict)")
        XCTAssertEqual(JournalLine.body(verseId: 9, text: "a", share: true)["share"] as? Bool, true)
        XCTAssertEqual((JournalLine.body(verseId: 9, text: String(repeating: "가", count: 400), share: false)["text"] as? String)?.count, 300)
        XCTAssertEqual(Set(JournalLine.body(verseId: 1, text: "a", share: true).keys), ["verseId", "text", "share"])
        XCTAssertEqual(JournalLine.path, "/api/journal/line")
    }

    func testLineResponseParsing() {
        func parse(_ status: Int, _ json: String) -> JournalLine.Outcome { JournalLine.parse(status: status, data: Data(json.utf8)) }
        let saved = parse(201, #"{"entry":{"id":"e1","title":"요한복음 3:16 묵상"},"reference":"요한복음 3:16","share":null}"#)
        XCTAssertEqual(saved, .saved(entryId: "e1", reference: "요한복음 3:16", share: nil))
        XCTAssertEqual(JournalLine.message(saved), "내 묵상 기록에 남겼어요.")
        let shared = parse(201, #"{"entry":{"id":"e1","title":"t"},"reference":"r","share":{"ok":true,"id":"n1","hidden":false}}"#)
        XCTAssertEqual(shared, .saved(entryId: "e1", reference: "r", share: .shared(id: "n1", hidden: false)))
        XCTAssertEqual(JournalLine.message(shared), "내 묵상 기록에 남겼어요. 나눔에도 올렸어요.")
        let blocked = parse(201, #"{"entry":{"id":"e1","title":"t"},"reference":"r","share":{"ok":false,"code":"PREMIUM_REQUIRED","error":"나눔 글쓰기는 구독 회원의 기능이에요"}}"#)
        XCTAssertEqual(blocked, .saved(entryId: "e1", reference: "r", share: .failed(code: "PREMIUM_REQUIRED", error: "나눔 글쓰기는 구독 회원의 기능이에요")))
        XCTAssertEqual(JournalLine.message(blocked), "내 묵상 기록에 남겼어요. 나눔 글쓰기는 구독 회원의 기능이에요")
        let nick = parse(201, #"{"entry":{"id":"e1","title":"t"},"reference":"r","share":{"ok":false,"code":"NICKNAME_REQUIRED","error":"닉네임"}}"#)
        if case .saved(_, _, .failed(let code, _)?) = nick { XCTAssertEqual(code, NicknamePromptCopy.requiredCode) } else { XCTFail("닉네임 미확정") }
        XCTAssertEqual(parse(401, #"{"error":"LOGIN_REQUIRED"}"#), .guest)
        XCTAssertEqual(JournalLine.message(.guest), LoopCopy.lineGuest)
        XCTAssertEqual(parse(403, #"{"error":"JOURNAL_DISABLED"}"#), .disabled)
        XCTAssertEqual(parse(400, #"{"error":"INVALID_REQUEST","message":"한 줄을 적어 주세요"}"#), .failed("한 줄을 적어 주세요"))
        XCTAssertEqual(parse(201, #"{"nope":1}"#), .failed(JournalLine.failedText), "모양이 다르면 남겼다고 말하지 않는다")
        XCTAssertEqual(parse(500, "x"), .failed(JournalLine.failedText))
    }

    // MARK: 코스 완주 → 다음 코스

    func testNextCourseAfterDone() {
        let cs = [LibraryCourse(id: "a", title: "A", done: true), LibraryCourse(id: "b", title: "B", done: true),
                  LibraryCourse(id: "c", title: "C", done: false), LibraryCourse(id: "d", title: "D")]
        XCTAssertEqual(LibraryCourseModel.nextCourse(after: "b", in: cs), "c")
        XCTAssertEqual(LibraryCourseModel.nextCourse(after: "d", in: cs), "c", "뒤에 없으면 앞에서")
        XCTAssertNil(LibraryCourseModel.nextCourse(after: "a", in: [LibraryCourse(id: "a", title: "A", done: true)]))
    }

    // MARK: 구절 카드의 정원 상태 한 줄

    func testVerseCardGardenStatus() {
        XCTAssertEqual(VerseCardModel.status(stage: nil, nextReviewAt: nil), "아직 정원에 심지 않은 구절이에요. 맞히면 심겨요.")
        XCTAssertEqual(VerseCardModel.status(stage: 4, nextReviewAt: nil), "🍎 열매까지 자랐어요")
        XCTAssertEqual(VerseCardModel.status(stage: 1, nextReviewAt: "2020-01-01T00:00:00.000Z", now: 1_800_000_000_000), "🌱 새싹 · 💧 물 줄 때")
        XCTAssertEqual(VerseCardTarget(verseId: 3, reference: "r", text: "t", expand: .give).id, "3-give")
    }
}
