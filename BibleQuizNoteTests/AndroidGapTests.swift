import UIKit
import XCTest
@testable import BibleQuizNote

/// 안드로이드(정답 기준)와 어긋났던 자리를 맞춘 뒤 잠그는 시험 — 2026-12-09 대조.
/// 문구는 안드로이드 문자열을 글자 그대로 적는다(그쪽이 바뀌면 여기도 같이 바뀌어야 한다).
final class AndroidGapTests: XCTestCase {

    // MARK: 묶음 그림 — 안드로이드 BundledArtTest 와 같은 취지: 목록의 그림이 모두 앱 번들에서 열린다

    /// 시험 호스트가 앱이라 Bundle.main 이 앱 번들이다(KakaoTalkLoginTests 도 Bundle.main 의 Info.plist 를 읽는다)
    func testBundledArtAllLoadFromAppBundle() {
        XCTAssertEqual(BundledArt.files.count, 19, "목록이 바뀌면 이 숫자와 Resources/Art 를 같이 고친다")
        for (path, name) in BundledArt.files.sorted(by: { $0.key < $1.key }) {
            XCTAssertNotNil(BundledArt.image(path), "\(path) → \(name).webp 를 앱 번들에서 열지 못했다")
        }
        XCTAssertNil(BundledArt.image("/kick/없는그림.webp"), "목록에 없는 경로는 nil")
    }

    // MARK: 인증서 무료 안내 — 안드로이드 Cert.kt: 이번 달 도전이 남았을 때와 다음 달 두 갈래

    func testCertFreeNoticeTwoBranches() {
        XCTAssertEqual(CertUsage.freeNotice(CertUsage(period: "month", used: 0, limit: 1, remaining: 1)),
                       "암송 인증은 무료로 한 달에 1번이에요. 이번 달 도전이 남아 있어요.")
        XCTAssertEqual(CertUsage.freeNotice(CertUsage(period: "month", used: 1, limit: 1, remaining: 0)),
                       "암송 인증은 무료로 한 달에 1번이에요. 다음 달에 다시 도전할 수 있어요.")
        XCTAssertEqual(CertUsage.freeNotice(nil), "암송 인증은 무료로 한 달에 1번이에요. 다음 달에 다시 도전할 수 있어요.", "모르면 남은 횟수 0 으로 본다(안드로이드 ?: 0)")
    }

    // MARK: 로그인 오류 문구 — 안드로이드 LoginText.ERROR_MESSAGES 9개, 표는 하나(AccountLink)

    func testLoginErrorTextMatchesAndroidTable() {
        let android: [String: String] = [
            "link_required": "다른 로그인 수단은 아래의 연결 버튼으로 추가해 주세요.",
            "handoff_expired": "링크가 만료됐어요. 다시 로그인해 주세요.",
            "link_expired": "계정 확인이 만료됐거나 현재 회원과 일치하지 않습니다. 기존 로그인 수단으로 다시 확인해 주세요.",
            "login_switch_limit": "짧은 시간에 로그인이 반복됐습니다. 계정 보호를 위해 10분 후 다시 시도해 주세요.",
            "not_configured": "아직 준비 중인 로그인 수단이에요. 조금만 기다려 주세요!",
            "blocked": "이 계정은 이용이 제한되어 로그인할 수 없어요. 이의가 있거나 자동결제 해지가 필요하면 로그인 없이 쓰는 고객지원(/support)으로 알려 주세요.",
            "oauth_failed": "로그인에 실패했어요. 잠시 후 다시 시도해 주세요.",
            "link_conflict": "그 계정은 이미 다른 사용자에 연결돼 있어요. 계정 복구가 필요하면 로그인 없이도 되는 고객지원(/support)으로 알려주세요.",
            "already_linked": "이미 같은 종류의 계정이 연결돼 있어요.",
        ]
        XCTAssertEqual(AccountLink.errorMessages, android)
        for (code, text) in android {
            XCTAssertEqual(LoginOutcome.errorText(code), text, code)
        }
        XCTAssertEqual(LoginOutcome.errorText("모르는_코드"), "문제가 생겼어요. 다시 시도해 주세요.")
        XCTAssertEqual(LoginOutcome.errorText("cancelled"), "로그인을 취소했어요.", "기기에서 창을 닫은 경우만 iOS 문장")
        XCTAssertEqual(LoginOutcome.message(for: "/login?error=oauth_failed").text, android["oauth_failed"])
    }

    // MARK: 홈 절기 줄 — href 디코드와 누를 경로

    func testSeasonSlotDecodesHrefAndFallsBack() throws {
        let json = """
        {"today":"2026-12-09","slots":[{"id":"advent-2026","name":"대림절","emoji":"🕯️","status":"now","line":"오늘 11번째 말씀","href":"/advent"},
                                        {"id":"christmas-2026","name":"성탄절","emoji":"🎄","status":"upcoming","line":"D-16"},
                                        {"id":"epiphany-2027","name":"주현절","emoji":"⭐","status":"upcoming","line":"D-28","href":"  "}]}
        """.data(using: .utf8)!
        let s = try JSONDecoder().decode(SeasonSlots.self, from: json)
        XCTAssertEqual(s.slots[0].href, "/advent")
        XCTAssertEqual(s.slots[0].path, "/advent", "대림절은 전용 화면")
        XCTAssertNil(s.slots[1].href, "옛 응답엔 href 가 없을 수 있다")
        XCTAssertEqual(s.slots[1].path, "/seasons/christmas-2026", "없으면 서버 기본값과 같은 /seasons/<id>")
        XCTAssertEqual(s.slots[2].path, "/seasons/epiphany-2027", "빈 href 는 없는 것으로")
        if case .push = GardenRouter.action(s.slots[0].path) {} else { XCTFail("/advent 는 정원 스택 화면으로 열린다") }
        if case .push = GardenRouter.action(s.slots[1].path) {} else { XCTFail("/seasons/<id> 는 정원 스택 화면으로 열린다") }
    }

    // MARK: 퀴즈 「다음 문제」 확인 — 안드로이드 QuizScreen confirmSkip

    func testQuizSkipConfirmRuleAndCopy() {
        XCTAssertFalse(QuizSkip.needsConfirm(answers: [nil, nil]))
        XCTAssertFalse(QuizSkip.needsConfirm(answers: ["  "]), "빈 글자는 쓴 것이 아니다")
        XCTAssertTrue(QuizSkip.needsConfirm(answers: [nil, "성도들"]))
        XCTAssertEqual(QuizSkip.message(recite: false), "아직 제출하지 않았어요. 고른 보기는 사라져요. 다음 문제로 넘어갈까요?")
        XCTAssertEqual(QuizSkip.message(recite: true), "아직 제출하지 않았어요. 쓰던 암송은 이 구절에 남겨 두지만 화면에서는 사라져요. 다음 문제로 넘어갈까요?")
        XCTAssertEqual(QuizSkip.confirmLabel, "넘어가기")
        XCTAssertEqual(QuizSkip.dismissLabel, "계속 풀기")
    }

    // MARK: 탈퇴 확인 — 「탈퇴」를 직접 입력해야 열린다

    func testWithdrawConfirmWordAndCopy() {
        XCTAssertFalse(WithdrawCopy.ready(typed: ""))
        XCTAssertFalse(WithdrawCopy.ready(typed: "탈퇴하기"))
        XCTAssertTrue(WithdrawCopy.ready(typed: " 탈퇴 "))
        XCTAssertEqual(WithdrawCopy.counter(""), "0/500")
        XCTAssertEqual(WithdrawCopy.confirmMessage(nil),
                       "탈퇴하면 모든 기기에서 로그아웃되고, 30일이 지나면 계정이 삭제돼요.\n\n30일이 지나면 주기적으로 실행되는 삭제 작업이 계정·구독·나눔을 지워요. 그 뒤로는 되살릴 수 없어요.")
        XCTAssertEqual(WithdrawCopy.lines([]), [], "서버가 빈 목록을 주면 그대로(안드로이드 me.deletion ?: 기본)")
    }

    // MARK: 초대 받은 말씀 낭독 단추

    func testInviteListenLabel() {
        XCTAssertEqual(InviteText.listenLabel(loading: true, playing: true), "불러오기 취소", "iOS 는 받는 동안에도 playing 이 참이다")
        XCTAssertEqual(InviteText.listenLabel(loading: false, playing: true), "⏸ 낭독 멈추기")
        XCTAssertEqual(InviteText.listenLabel(loading: false, playing: false), "▶ 말씀 낭독 듣기")
        XCTAssertEqual(InviteText.audioFailed, "음원을 불러오지 못했어요. 연결을 확인하고 다시 들어 주세요.")
    }

    // MARK: 이용권 화면 「지금 로그인한 계정」

    func testAccessAccountLines() {
        XCTAssertEqual(AccessAccount.name(nickname: "은혜", userCode: "MD8CUBU8"), "은혜 · 내 코드 MD8CUBU8")
        XCTAssertEqual(AccessAccount.name(nickname: nil, userCode: " "), "닉네임 없음")
        XCTAssertEqual(AccessAccount.providers(MeResponse.Providers(kakao: true, google: true, apple: false)), "로그인 수단: 카카오·구글")
        XCTAssertEqual(AccessAccount.providers(nil), "로그인 수단: 확인할 수 없음")
    }

    // MARK: 묵상 → 나눔 확인·복사 문구, 내 말로 한 줄

    func testJournalAndLineCopy() {
        XCTAssertEqual(JournalText.noteConfirm(reference: "요한복음 3:16"), "이 복사본을 요한복음 3:16 나눔에 닉네임으로 올릴까요? 모두가 볼 수 있어요.")
        XCTAssertEqual(JournalText.noteConfirm(reference: nil), "이 복사본을 이 구절 나눔에 닉네임으로 올릴까요? 모두가 볼 수 있어요.")
        XCTAssertEqual(JournalText.copied, "검토한 복사본을 복사했습니다. 공개 나눔은 성경 화면에서 직접 작성해 주세요.")
        XCTAssertEqual(JournalLine.failedText, "남기지 못했어요. 쓴 글은 그대로 있어요. 잠시 후 다시 시도해 주세요.")
        let hidden = JournalLine.Outcome.saved(entryId: "e", reference: nil, share: .shared(id: "n", hidden: true))
        XCTAssertEqual(JournalLine.message(hidden), LoopCopy.lineSaved + " " + LoopCopy.lineShared + " 다만 숨김 처리되어 공개되지 않아요.")
    }
}

/// 구조 맞춤 3건(2026-12-09) — 홈 안 퀴즈, 내 계정·로그인 분리, 글자 크기 세 칸
final class AndroidStructureTests: XCTestCase {

    // MARK: 홈 안 퀴즈 — 진입 경로와 첫 카드 따라가기

    func testQuizEntryRoutesStayQuizAndReciteOpensRecite() {
        XCTAssertEqual(AppRoute.of("/quiz"), .quiz(nil))
        XCTAssertEqual(AppRoute.of("/recite"), .quiz(nil))
        XCTAssertEqual(AppRoute.of("/?retry=45318"), .quiz(.of(verseId: 45318, recite: false)))
        XCTAssertEqual(AppRoute.of("/"), .tab(.home), "「/」는 홈 탭 — 퀴즈가 홈 안에 있다")
        XCTAssertTrue(QuizLaunch.opensRecite("/recite"))
        XCTAssertTrue(QuizLaunch.opensRecite("/recite?x=1"))
        XCTAssertFalse(QuizLaunch.opensRecite("/quiz"))
        XCTAssertFalse(QuizLaunch.opensRecite("/?retry=3"))
    }

    func testQuizFocusFollowsTargetedEntriesOnly() {
        XCTAssertFalse(QuizFocus.firstCard(nil), "오늘의 문제는 홈 머리줄부터 보인다")
        XCTAssertTrue(QuizFocus.firstCard(.retry(verseId: 3)))
        XCTAssertTrue(QuizFocus.firstCard(.goal(bookId: 1, chapter: 1)))
        XCTAssertNil(QuizFocus.cardKey(.loading))
        XCTAssertEqual(QuizFocus.cardKey(.limit("x")), "limit")
        XCTAssertEqual(QuizFocus.cardKey(.failed("m")), "failed:m")
        XCTAssertNotEqual(QuizLaunch().id, QuizLaunch().id, "새 진입마다 새 판(id)")
        XCTAssertNil(QuizLaunch().focus)
    }

    // MARK: 내 계정·로그인 — 따로 된 경로

    func testAccountAndLoginAreSeparateRoutes() {
        XCTAssertEqual(CommonRoute(path: "/account"), .account)
        XCTAssertEqual(CommonRoute(path: "/account?linked=kakao"), .account)
        // 조원 카드 「내 정보 공개 설정」 → 공개 스위치로 바로(12-14)
        XCTAssertEqual(CommonRoute(path: AccountPrivacyFocus.path), .accountPrivacy)
        XCTAssertEqual(CommonRoute(path: "/account?focus=other"), .account)
        XCTAssertEqual(LastActiveCopy.title, "조원에게 마지막 접속일 보이기")
        XCTAssertEqual(CommonRoute(path: "/login"), .login(deleted: false))
        XCTAssertEqual(CommonRoute(path: "/login?deleted=1"), .login(deleted: true))
        XCTAssertEqual(CommonRoute(path: "/login?next=%2Faccount&deleted=1"), .login(deleted: true, next: "/account"))
        XCTAssertNil(CommonRoute(path: "/account/journal"), "묵상 기록은 정원 스택")
        XCTAssertEqual(AppRoute.of("/account"), .settings("/account"))
        XCTAssertEqual(AppRoute.of("/login?deleted=1"), .settings("/login?deleted=1"))
        XCTAssertEqual(AppRoute.of("/account/journal"), .garden("/account/journal"))
    }

    func testLoginCopyMatchesAndroid() {
        XCTAssertEqual(LoginCopy.providerLabel("카카오", loaded: false, ready: false), "카카오로 시작하기", "받기 전에는 (준비 중)을 붙이지 않는다")
        XCTAssertEqual(LoginCopy.providerLabel("카카오", loaded: true, ready: true), "카카오로 시작하기")
        XCTAssertEqual(LoginCopy.providerLabel("구글", loaded: true, ready: false), "구글로 시작하기 (준비 중)")
        XCTAssertFalse(LoginCopy.ready(loginAvailable: false, server: true), "Apple 이 꺼지면 다른 수단도 닫는다(심사 지침 4.8)")
        XCTAssertTrue(LoginCopy.ready(loginAvailable: true, server: true))
        XCTAssertFalse(LoginCopy.ready(loginAvailable: true, server: nil))
        XCTAssertTrue(LoginCopy.showGuestPanel(loaded: true, kakao: false, google: false))
        XCTAssertFalse(LoginCopy.showGuestPanel(loaded: false, kakao: false, google: false))
        XCTAssertFalse(LoginCopy.showGuestPanel(loaded: true, kakao: true, google: false))
        XCTAssertEqual(LoginCopy.consent.map { $0.0 }.joined(), "로그인하면 이용약관에 동의하고 개인정보처리방침을 확인한 것으로 봅니다.")
        XCTAssertEqual(LoginCopy.consent.compactMap { $0.1 }, ["/terms", "/privacy"])
        XCTAssertEqual(LoginCopy.deletedHead + LoginCopy.deletedBold + LoginCopy.deletedTail,
                       "탈퇴 요청이 접수됐어요.\n30일 안에 같은 카카오·구글 계정으로 다시 로그인하면 기록과 달란트가 그대로 돌아와요.\n이용권은 원래 만료일 그대로예요. 유예 기간에도 남은 기간은 줄어들어요.\n30일 안에 다시 로그인해 복구해 주세요. 이후에는 삭제가 진행되어 복구를 보장할 수 없어요.")
    }

    // MARK: 글자 크기 세 칸 — 「작게」 저장값은 「보통」

    func testTextScaleThreeAndLegacySmallMigrates() throws {
        XCTAssertEqual(TextScale.allCases.map(\.label), ["보통", "크게", "아주 크게"])
        XCTAssertEqual(TextScale.resolve("small"), .normal)
        XCTAssertEqual(TextScale.resolve(nil), .normal)
        XCTAssertEqual(TextScale.resolve("xlarge"), .xlarge)
        let suite = "AndroidStructureTests.textScale"
        let d = try XCTUnwrap(UserDefaults(suiteName: suite))
        d.removePersistentDomain(forName: suite)
        d.set("small", forKey: TextScale.storageKey)
        TextScale.migrate(d)
        XCTAssertEqual(d.string(forKey: TextScale.storageKey), "normal")
        d.set("large", forKey: TextScale.storageKey)
        TextScale.migrate(d)
        XCTAssertEqual(d.string(forKey: TextScale.storageKey), "large", "있는 값은 건드리지 않는다")
        d.removeObject(forKey: TextScale.storageKey)
        TextScale.migrate(d)
        XCTAssertNil(d.string(forKey: TextScale.storageKey), "저장값이 없으면 쓰지 않는다")
        d.removePersistentDomain(forName: suite)
    }
}
