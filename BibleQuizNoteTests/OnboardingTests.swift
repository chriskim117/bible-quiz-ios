import XCTest
@testable import BibleQuizNote

/// 첫 진입 안내 — 안드로이드 Onboarding.kt 와 같은 판정(한 화면 한 장·환영 안내 전엔 없음·한 번 보이면 끝)
@MainActor
final class OnboardingTests: XCTestCase {
    private func freshDefaults() -> UserDefaults {
        let name = "onboarding-test-\(UUID().uuidString)"
        let d = UserDefaults(suiteName: name)!
        d.removePersistentDomain(forName: name)
        return d
    }

    func testKeysMatchWebIds() {
        XCTAssertEqual(Onboarding.Hint.forKey("journey"), .journeyFirst)
        XCTAssertEqual(Onboarding.Hint.forKey("settings"), .settingsFirst)
        XCTAssertEqual(Onboarding.Hint.forKey("group"), .groupFirst, "같은 화면이면 priority 낮은 카드")
        XCTAssertEqual(Onboarding.Hint.forKey("group.start"), .groupStart)
        XCTAssertNil(Onboarding.Hint.forKey("nope"))
        XCTAssertEqual(Onboarding.Hint.quizFirstResult.screen, "home")
        XCTAssertEqual(Onboarding.Hint.allCases.count, 22)
        // 골든벨 안내만 카드 문구가 없다(진행 순서 펼침)
        XCTAssertEqual(Set(Onboarding.Hint.allCases.filter { OnboardingCopy.text(for: $0) == nil }), [.goldenbellGuide])
    }

    func testSeedForExistingUsers() {
        var done: Set<String> = []
        let first = Onboarding.seedWrites(introSeen: true) { done.contains($0) }
        XCTAssertTrue(first.contains("seeded"))
        XCTAssertTrue(first.contains("seeded.2"))
        XCTAssertTrue(first.contains("seeded.3"))
        XCTAssertTrue(first.contains("garden.first"))
        XCTAssertTrue(first.contains("settings.first"))
        XCTAssertFalse(first.contains("quiz.recite"), "기능 안내는 그대로 둔다")
        done = Set(first)
        XCTAssertEqual(Onboarding.seedWrites(introSeen: true) { done.contains($0) }, [])
        let newcomer = Onboarding.seedWrites(introSeen: false) { _ in false }
        XCTAssertEqual(newcomer, ["seeded", "seeded.2", "seeded.3"], "새 사용자는 세대 표시만")
    }

    func testOneCardPerScreen() {
        let seen: (Onboarding.Hint) -> Bool = { _ in false }
        let active: [Onboarding.Hint] = [.groupFirst, .groupStart]
        XCTAssertFalse(Onboarding.shouldShow(.groupFirst, introSeen: false, seen: seen, active: active, showing: []), "환영 안내 전에는 없다")
        XCTAssertTrue(Onboarding.shouldShow(.groupFirst, introSeen: true, seen: seen, active: active, showing: []))
        XCTAssertFalse(Onboarding.shouldShow(.groupStart, introSeen: true, seen: seen, active: active, showing: []), "먼저 보일 카드가 있으면 기다린다")
        XCTAssertTrue(Onboarding.shouldShow(.groupStart, introSeen: true, seen: { $0 == .groupFirst }, active: active, showing: []))
        XCTAssertTrue(Onboarding.shouldShow(.groupFirst, introSeen: true, seen: { _ in true }, active: active, showing: [.groupFirst]), "이번 방문에 떠 있으면 남는다")
    }

    func testShownOnceThenGone() {
        let d = freshDefaults()
        let store = Onboarding(defaults: d)
        XCTAssertFalse(store.introSeen)
        XCTAssertFalse(store.show(.journeyFirst))
        store.dismissIntro()
        store.register(.journeyFirst)
        XCTAssertTrue(store.show(.journeyFirst))
        store.markShown(.journeyFirst)
        XCTAssertTrue(store.show(.journeyFirst), "이번 방문 동안은 남는다")
        XCTAssertTrue(d.bool(forKey: "onboarding.journey.first"), "보인 순간 적는다")
        store.unregister(.journeyFirst)
        store.register(.journeyFirst)
        XCTAssertFalse(store.show(.journeyFirst), "다음 방문에는 안 뜬다")
        // 다시 열어도 그대로
        let reopened = Onboarding(defaults: d)
        XCTAssertTrue(reopened.introSeen)
        XCTAssertTrue(reopened.isSeen(.journeyFirst))
        reopened.resetAll()
        XCTAssertFalse(reopened.introSeen)
        XCTAssertFalse(reopened.isSeen(.journeyFirst))
        XCTAssertTrue(d.bool(forKey: "onboarding.seeded.2"), "다시 보기 뒤 seed 가 기록을 덮지 않게")
        XCTAssertEqual(OnboardingIntroView.limitLine(nil), nil)
        XCTAssertEqual(OnboardingIntroView.limitLine(true), "하루 10구절씩 무료예요.")
    }

    /// 화면에 붙인 키(안드로이드 ScreenHint·rememberHint 자리와 같은 22곳) — 모두 공용 안내로 풀리고, 22종을 빠짐없이 덮는다
    static let attachedKeys = [
        "access", "bible", "cert", "garden.first", "goldenbell.guide", "group.first", "group.start", "journal", "journey",
        "library", "marks", "meadow", "meeting.first", "parallel", "plan", "qt", "quiz.firstResult", "quiz.recite",
        "ranking", "settings", "stats", "topics",
    ]

    func testAttachedKeysResolve() {
        var resolved: Set<Onboarding.Hint> = []
        for key in Self.attachedKeys {
            guard let h = Onboarding.Hint.forKey(key) else { return XCTFail("풀리지 않는 키 \(key)") }
            resolved.insert(h)
        }
        XCTAssertEqual(resolved, Set(Onboarding.Hint.allCases), "모든 안내가 어느 화면엔가 붙어 있다")
        XCTAssertEqual(Onboarding.Hint.forKey("cert"), .certFirst)
        XCTAssertEqual(Onboarding.Hint.forKey("access"), .accessFirst)
    }

    func testLegacyGroupHintsMigrate() {
        let d = freshDefaults()
        d.set(true, forKey: "hint.group.first")
        d.set(true, forKey: "hint.meeting.first")
        d.set(false, forKey: "hint.group.start")
        d.set(true, forKey: "hint.goldenbell.guide")
        d.set(true, forKey: "onb.gardenFirst.seen")
        let store = Onboarding(defaults: d)
        XCTAssertTrue(store.isSeen(.groupFirst), "옛 모임 카드에서 본 안내는 다시 뜨지 않는다")
        XCTAssertTrue(store.isSeen(.meetingFirst))
        XCTAssertTrue(store.isSeen(.goldenbellGuide))
        XCTAssertTrue(store.isSeen(.gardenFirst))
        XCTAssertFalse(store.isSeen(.groupStart), "false 는 본 것이 아니다")
        for (old, _) in Onboarding.legacyKeys { XCTAssertNil(d.object(forKey: old), "옛 키는 지운다 — \(old)") }
        // 다시 보기 뒤 다시 열어도 옛 키가 되살리지 않는다
        store.resetAll()
        let reopened = Onboarding(defaults: d)
        XCTAssertFalse(reopened.isSeen(.groupFirst))
        XCTAssertFalse(d.bool(forKey: Onboarding.storeKey("group.first")))
    }

    func testLegacyNothingStoredIsNoop() {
        let d = freshDefaults()
        let store = Onboarding(defaults: d)
        XCTAssertFalse(store.isSeen(.groupFirst))
        XCTAssertFalse(store.isSeen(.meetingFirst))
    }

    func testGradeGardenEventDecodes() throws {
        let json = #"{"score":100,"isCorrect":true,"verseText":"본문","verseId":1,"garden":{"event":"planted","stage":1,"nextReviewAt":null}}"#
        let g = try JSONDecoder().decode(Grade.self, from: Data(json.utf8))
        XCTAssertEqual(g.garden?.event, "planted")
    }
}
