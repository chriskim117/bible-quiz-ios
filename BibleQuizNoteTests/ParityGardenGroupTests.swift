import XCTest
@testable import BibleQuizNote

/// iOS 화면 구성 전수 대조(2026-12-19, 안드 1.1.55 기준) — 정원·서재·여정·꾸미기·기록·모임 묶음.
/// 근거: docs/mobile/IOS-PARITY-AUDIT-20261219.md A4~A8·A15·A18·A20·A21·A22, 사용자 결정 「iOS 는 안드와 같게」
@MainActor
final class ParityGardenGroupTests: XCTestCase {

    // MARK: A4 — 정원 구절 카드 「외우기」는 새 문제(/?verse=)

    func testGardenMemorizeOpensPickedVerseNotRetry() {
        XCTAssertEqual(GardenVerseSheet.memorizePath(321), "/?verse=321")
        XCTAssertEqual(GardenRouter.action(GardenVerseSheet.memorizePath(321)), .quiz(verseId: 321, picked: true),
                       "정원 라우터가 verse 진입을 고른 절 퀴즈로 받는다(안드로이드 LoopUi go(\"/?verse=\"))")
        // 앱 전체 경로(AppRoute)도 같은 진입을 퀴즈로 받는다
        XCTAssertEqual(AppRoute.of("/?verse=321"), .quiz(.picked(verseId: 321, recite: false)))
    }

    // MARK: 구절 카드 시트 제목 「📖 」

    func testVerseCardSheetTitleHasBookIcon() {
        XCTAssertEqual(VerseCardSheet.title("요한복음 3:16"), "📖 요한복음 3:16")
    }

    // MARK: A5 — 서재·여정 → 퀴즈 링크에 back

    func testLoopReturnSuffixMatchesAndroid() {
        XCTAssertEqual(LoopReturn.suffix("library", back: "sermon-mount"), "&from=library&back=sermon-mount")
        XCTAssertEqual(LoopReturn.suffix("journey", back: nil), "&from=journey")
        XCTAssertEqual(LoopReturn.suffix("library", back: "a/b"), "&from=library", "영문·숫자·- 1~100자만 back 으로 싣는다")
        XCTAssertEqual(LoopReturn.suffix("library", back: String(repeating: "a", count: 101)), "&from=library")
    }

    func testCourseAndJourneyQuizLinksCarryBack() {
        let course = LibraryCourseModel.quizPath(12, course: "love-chapter")
        XCTAssertEqual(course, "/?retry=12&from=library&back=love-chapter")
        XCTAssertEqual(GardenRouter.action(course), .quiz(verseId: 12, from: "library"), "결과에 「← 코스로 돌아가기」가 뜬다")

        XCTAssertEqual(JourneyView.quizPath(7, key: "recite", journey: "j-1"), "/?retry=7&mode=recite&from=journey&back=j-1")
        XCTAssertEqual(JourneyView.quizPath(7, key: "quiz", journey: nil), "/?retry=7&mode=quiz&from=journey")
        XCTAssertEqual(GardenRouter.action(JourneyView.quizPath(7, key: "recite", journey: "j-1")), .quiz(verseId: 7, recite: true, from: "journey"))
    }

    // MARK: A6 — 「다음 코스 →」는 같은 서가에 다음 책이 있을 때만(안드로이드 CourseNext.pick)

    func testNextCourseFollowsAndroidPick() {
        let a = LibraryCourse(id: "a", title: "A", done: true)
        let b = LibraryCourse(id: "b", title: "B", done: true)
        let c = LibraryCourse(id: "c", title: "C", done: false)
        XCTAssertEqual(LibraryCourseModel.nextCourse(after: "a", in: [a, b]), "b", "모두 다 심었어도 다음 책이 있으면 그 책")
        XCTAssertEqual(LibraryCourseModel.nextCourse(after: "b", in: [a, b, c]), "c", "덜 심은 책이 먼저")
        XCTAssertNil(LibraryCourseModel.nextCourse(after: "a", in: [a]), "서가에 이 책뿐이면 단추가 없다")
        XCTAssertNil(LibraryCourseModel.nextCourse(after: "a", in: []))
        XCTAssertEqual(LibraryCourseModel.nextCourse(after: "z", in: [a, c]), "c", "목록에 없으면 처음부터 덜 심은 책")
    }

    // MARK: A7 — 나눔 카드 401 문구·쪽 넘김

    func testVerseNotesCopyMatchesAndroid() {
        XCTAssertEqual(VerseNotesModel.loginExpiredText, "로그인이 필요해요. 나눔을 다시 불러와 주세요.")
        XCTAssertEqual(VerseNotesModel.pageLine(page: 1, count: 3), "2 / 3")
    }

    // MARK: A18 — 쪽 넘김 「전체 N개」, 초장·돌 보기만 「모두」

    func testPagerTextMatchesAndroid() {
        XCTAssertEqual(GardenPager.text(page: 0, pages: 3, total: 1234), "1 / 3쪽  · 전체 1,234개")
        XCTAssertEqual(GardenPager.text(page: 1, pages: 2, total: 5, unit: "장"), "2 / 2쪽  · 전체 5장")
        XCTAssertEqual(GardenPager.text(page: 0, pages: 3, total: nil), "1 / 3쪽")
        XCTAssertEqual(GardenPager.text(page: 0, pages: 2, total: 12, unit: "마리", style: .every), "1 / 2쪽 · 모두 12마리", "안드로이드 Meadow.kt")
        XCTAssertEqual(GardenPager.text(page: 2, pages: 4, total: 1500, style: .every), "3 / 4쪽 · 모두 1500개", "안드로이드 StatsScreens 돌 보기(자릿점 없음)")
    }

    // MARK: A21 — 푼 문제 0개면 빈 카드만

    func testStatsEmptyShowsOnlyEmptyCard() {
        XCTAssertTrue(StatsView.showsEmptyOnly(StatsSummary()))
        XCTAssertFalse(StatsView.showsEmptyOnly(StatsSummary(total: 3, correct: 1, avgScore: 40)))
    }

    // MARK: 정원 — UI 시험용 실행 인자

    func testGardenLaunchPathOnlyAcceptsGardenScreens() {
        XCTAssertEqual(GardenView.launchPath("/stats"), "/stats")
        XCTAssertEqual(GardenView.launchPath("/library/love"), "/library/love")
        XCTAssertNil(GardenView.launchPath(nil))
        XCTAssertNil(GardenView.launchPath("stats"))
        XCTAssertNil(GardenView.launchPath("/"), "퀴즈는 정원 화면이 아니다")
        XCTAssertNil(GardenView.launchPath("/group"), "모임은 모임 탭이 연다")
    }

    // MARK: A15 — 모임 손님 로그인은 돌아올 곳(next)을 싣는다

    func testGroupGuestLoginCarriesNext() {
        XCTAssertEqual(GroupText.guestLoginPath, "/login?next=%2Fgroup")
        XCTAssertEqual(GroupText.meetingLoginPath, "/login?next=%2Fgroup%2Fmeeting")
        XCTAssertEqual(CommonRoute(path: GroupText.guestLoginPath), .login(deleted: false, next: "/group"))
        XCTAssertEqual(CommonRoute(path: GroupText.meetingLoginPath), .login(deleted: false, next: "/group/meeting"))
    }
}
