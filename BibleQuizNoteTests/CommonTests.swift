import XCTest
@testable import BibleQuizNote

/// M2 공통 기반 — 서버 스위치·경로·날짜·공지 배너·소리·번역본·오늘의 말씀
final class CommonTests: XCTestCase {
    // MARK: 서버 스위치 (GET /api/features)

    func testFeatureFlagsParseKeepsOnlyBooleans() throws {
        let json = #"{"topics":true,"listening":false,"parallel":true,"journey":false,"journal":true,"content":false,"courseTrial":false,"reviewQueue":true,"marks":true,"readingPlan":false,"appAltBilling":false,"playBilling":false,"count":1,"note":"x"}"#
        let flags = try XCTUnwrap(FeatureFlags.parse(Data(json.utf8)))
        XCTAssertEqual(flags["topics"], true)
        XCTAssertEqual(flags["journey"], false)
        XCTAssertNil(flags["count"], "숫자 1 을 켜짐으로 읽으면 안 된다")
        XCTAssertNil(flags["note"])
        XCTAssertNil(FeatureFlags.parse(Data("[]".utf8)))
        XCTAssertNil(FeatureFlags.parse(Data("oops".utf8)))
    }

    @MainActor
    func testUnknownOrOffFeatureIsHidden() {
        let f = FeatureFlags(api: ApiClient(origin: URL(string: "https://example.invalid")!))
        XCTAssertFalse(f.isOn("journey"), "읽기 전에는 꺼짐")
        f.setForTesting(["journey": true, "marks": false])
        XCTAssertTrue(f.isOn("journey"))
        XCTAssertFalse(f.isOn("marks"))
        XCTAssertFalse(f.isOn("futureFeature"))
    }

    /// 서버 스위치를 끄면 홈의 여정 줄이 사라진다(M2 완료 기준)
    func testHomeJourneyEntryFollowsServerSwitch() {
        XCTAssertTrue(HomeEntryPlan.make(due: 0, journeyFlag: true, hasDue: true, hasJourney: true, hasAccount: true).showJourney)
        XCTAssertFalse(HomeEntryPlan.make(due: 0, journeyFlag: false, hasDue: true, hasJourney: true, hasAccount: true).showJourney)
        XCTAssertFalse(HomeEntryPlan.make(due: 0, journeyFlag: true, hasDue: true, hasJourney: false, hasAccount: true).showJourney, "연결된 화면이 없으면 그리지 않는다")
        XCTAssertFalse(HomeEntryPlan.make(due: 0, journeyFlag: false, hasDue: true, hasJourney: true, hasAccount: true).showDue)
        XCTAssertTrue(HomeEntryPlan.make(due: 3, journeyFlag: false, hasDue: true, hasJourney: true, hasAccount: true).showDue)
    }

    // MARK: 경로

    func testCommonRoutes() {
        XCTAssertEqual(CommonRoute(path: "/help"), .help)
        XCTAssertEqual(CommonRoute(path: "/support"), .support)
        XCTAssertEqual(CommonRoute(path: "/settings/reports"), .reports)
        XCTAssertEqual(CommonRoute(path: "/terms"), .legal(document: "terms", anchor: nil))
        XCTAssertEqual(CommonRoute(path: "/refund-policy#refunds"), .legal(document: "refund-policy", anchor: "refunds"))
        XCTAssertEqual(CommonRoute(path: "/licenses/OFL-GowunDodum.txt"), .legal(document: "OFL-GowunDodum.txt", anchor: nil))
        XCTAssertEqual(CommonRoute(path: "/offline/help.html"), .legal(document: "offline-help", anchor: nil))
        // 웹 판매 화면 대신 앱 안 「내 이용권」(StoreKit)으로 연다(2026-12-06), 결제 내역은 결제 내역 화면(2026-12-19)
        XCTAssertEqual(CommonRoute(path: "/premium"), .subscription)
        XCTAssertEqual(CommonRoute(path: "/settings/billing#refunds"), .billing(refunds: true))
        XCTAssertNil(CommonRoute(path: "https://biblequiznote.com/terms"))
        XCTAssertTrue(CommonRoute.isInternal("/help"))
        XCTAssertFalse(CommonRoute.isInternal("//evil.example"))
        XCTAssertFalse(CommonRoute.isInternal("https://x"))
    }

    func testKoreanDates() {
        XCTAssertEqual(CommonDate.label("2026-09-01"), "2026년 9월 1일")
        XCTAssertEqual(CommonDate.label("2026-11-26T15:30:00.000Z"), "2026년 11월 27일", "한국 시간으로 넘어간 날")
        XCTAssertEqual(CommonDate.monthDay("2026-09-27T01:00:00Z"), "9월 27일")
        XCTAssertEqual(CommonDate.label("엉터리"), "")
    }

    // MARK: 공지 배너 (GET /api/notice)

    func testNoticePickFirstAndNormalize() throws {
        let json = #"{"notices":[{"id":"n1","kind":"weird","title":"점검","body":"  ","linkUrl":"","startsAt":"2026-11-27T00:00:00.000Z","endsAt":null},{"id":"n2","kind":"info","title":"둘째"}]}"#
        let r = try JSONDecoder().decode(ServiceNotices.self, from: Data(json.utf8))
        let n = try XCTUnwrap(NoticeBanner.pick(r))
        XCTAssertEqual(n.id, "n1")
        XCTAssertEqual(n.kind, "info", "모르는 종류는 안내")
        XCTAssertNil(n.body, "빈 본문은 없음")
        XCTAssertNil(n.linkUrl)
        XCTAssertNil(NoticeBanner.pick(ServiceNotices(notices: [ServiceNotice(id: "x", title: "")])))
        XCTAssertNil(NoticeBanner.pick(try JSONDecoder().decode(ServiceNotices.self, from: Data(#"{"notices":[]}"#.utf8))))
        XCTAssertTrue(NoticeBanner.long(ServiceNotice(id: "l", title: "t", body: String(repeating: "가", count: 61))))
    }

    func testAuthLostKinds() throws {
        XCTAssertEqual(AuthLostText.kind(after: nil), "check-failed")
        let gone = try JSONDecoder().decode(MeResponse.self, from: Data(#"{"user":null,"revoked":true}"#.utf8))
        XCTAssertEqual(AuthLostText.kind(after: gone), "session-gone")
        let guest = try JSONDecoder().decode(MeResponse.self, from: Data(#"{"user":null}"#.utf8))
        XCTAssertEqual(AuthLostText.kind(after: guest), "login-needed")
        let me = try JSONDecoder().decode(MeResponse.self, from: Data(#"{"user":{"nickname":"a"}}"#.utf8))
        XCTAssertEqual(AuthLostText.kind(after: me), "still-signed-in")
    }

    // MARK: 소리

    func testSoundDefaultsAreOff() {
        let d = UserDefaults.standard
        for key in [SoundPrefs.ttsKey, SoundPrefs.sfxKey, SoundPrefs.bgmKey, SoundPrefs.bibleNarrationKey] { d.removeObject(forKey: key) }
        XCTAssertFalse(SoundPrefs.tts)
        XCTAssertFalse(SoundPrefs.sfx)
        XCTAssertFalse(SoundPrefs.bgm)
        XCTAssertFalse(SoundPrefs.bibleNarration)
    }

    func testSfxWavHeaderAndLength() {
        let samples = Sfx.correct()
        XCTAssertEqual(samples.count, Int(1.6 * 44100))
        XCTAssertGreaterThan(samples.map { abs($0) }.max() ?? 0, 0.1, "소리가 실제로 있다")
        let wav = Sfx.wav(samples)
        XCTAssertEqual(wav.count, 44 + samples.count * 2)
        XCTAssertEqual(String(data: wav.prefix(4), encoding: .ascii), "RIFF")
        XCTAssertEqual(Sfx.wrong().count, Int(0.55 * 44100))
    }

    @MainActor
    func testBgmListAndShuffle() throws {
        let list = try JSONDecoder().decode(BgmList.self, from: Data(#"{"tracks":[{"file":"a.mp3","title":"내 주를 가까이","gain":0.8},{"file":"b.mp3"},{"file":"../x.mp3"}]}"#.utf8))
        XCTAssertEqual(list.tracks?.count, 3)
        XCTAssertTrue(Bgm.validFile("a.mp3"))
        XCTAssertFalse(Bgm.validFile("../x.mp3"))
        XCTAssertFalse(Bgm.validFile("a.wav"))
        let tracks = [BgmTrack(file: "a.mp3"), BgmTrack(file: "b.mp3"), BgmTrack(file: "c.mp3")]
        let out = Bgm.reshuffle(tracks, last: "a.mp3", shuffle: { $0 })
        XCTAssertEqual(out.map(\.file), ["b.mp3", "c.mp3", "a.mp3"], "직전 곡으로 시작하지 않는다")
        XCTAssertEqual(Bgm.reshuffle([BgmTrack(file: "a.mp3")], last: "a.mp3").count, 1)
    }

    /// 떠 있는 음표 단추(2026-12-24) — 배경 음악이 꺼져 있으면 그리지 않는다. 켜는 길은 설정 › 소리
    func testBgmFloatingButtonHiddenWhileOff() {
        XCTAssertFalse(BgmFloating.visible(enabled: false, phase: .off), "꺼져 있으면 숨긴다")
        for phase in [BgmPhase.off, .loading, .playing, .paused, .interrupted, .error] {
            XCTAssertTrue(BgmFloating.visible(enabled: true, phase: phase), "켰으면 재생 중·쉬는 중 모두 보인다 — \(phase)")
        }
        XCTAssertTrue(BgmFloating.visible(enabled: false, phase: .playing), "소리가 나는 동안은 끌 길을 남긴다")
        XCTAssertFalse(BgmFloating.visible(enabled: false, phase: .paused))
    }

    /// 설정의 나란한 선택 단추(2026-12-24) — 밝기 모드는 세 칸 중 하나가 늘 골라져 있다
    func testThemeSegmentAlwaysHasSelection() {
        XCTAssertEqual(AppTheme.options.map { $0.0 }, ["light", "dark", "system"])
        XCTAssertEqual(AppTheme.selected("light"), "light")
        XCTAssertEqual(AppTheme.selected("dark"), "dark")
        XCTAssertEqual(AppTheme.selected("system"), "system")
        XCTAssertEqual(AppTheme.selected("sepia"), "system", "모르는 저장값은 시스템")
        XCTAssertEqual(HomeGuestCopy.loginHint, "로그인하면 기록이 이어져요")
    }

    // MARK: 번역본 나란히 읽기

    func testEditionReplyValidation() throws {
        let json = #"{"bookId":43,"chapter":3,"editions":[{"id":"ed-1","translation":"새번역","label":"x"},{"id":"ed 2","translation":"공동번역"}]}"#
        let r = try JSONDecoder().decode(LicensedEditionReply.self, from: Data(json.utf8))
        XCTAssertTrue(r.valid(bookId: 43, chapter: 3))
        XCTAssertFalse(r.valid(bookId: 43, chapter: 4))
        let dup = LicensedEditionReply(bookId: 1, chapter: 1, editions: [LicensedEdition(id: "a", translation: "t"), LicensedEdition(id: "a", translation: "u")])
        XCTAssertFalse(dup.valid(bookId: 1, chapter: 1))
        XCTAssertEqual(CommonEditionPaths.parallel(editionId: "ed 2", bookId: 43, chapter: 3), "/bible/parallel?editionId=ed%202&bookId=43&chapter=3")
        XCTAssertNil(CommonEditionPaths.parallel(editionId: "a", bookId: 67, chapter: 1))
        XCTAssertEqual(CommonEditionPaths.editions(bookId: 1, chapter: 2), "/api/native/bible/parallel/editions?bookId=1&chapter=2")
    }

    // MARK: 오늘의 말씀

    func testTodayVersePickMatchesAndroid() {
        XCTAssertEqual(TodayVerse.verses.count, 60)
        XCTAssertEqual(TodayVerse.epochDay(kstDay: "1970-01-01"), 0)
        XCTAssertEqual(TodayVerse.pick(kstDay: "1970-01-01"), TodayVerse.Ref(bookId: 43, chapter: 3, verse: 16))
        // 2026-11-27 = 20,784 일 → 20784 % 60 = 24 → 목록 25번째(60,5,7)
        XCTAssertEqual(TodayVerse.epochDay(kstDay: "2026-11-27"), 20784)
        XCTAssertEqual(TodayVerse.pick(kstDay: "2026-11-27"), TodayVerse.Ref(bookId: 60, chapter: 5, verse: 7))
    }

    func testTodayVerseFindsMergedVerse() throws {
        let json = #"{"book":{"id":19,"nameKr":"시편"},"chapter":23,"chapterCount":150,"verses":[{"id":1,"verse":1,"verseEnd":2,"label":"1-2","text":"여호와는 나의 목자시니"},{"id":3,"verse":3,"text":"셋"}]}"#
        let ch = try JSONDecoder().decode(Chapter.self, from: Data(json.utf8))
        let s = try XCTUnwrap(TodayVerse.shown(day: "2026-11-27", ref: .init(bookId: 19, chapter: 23, verse: 2), chapter: ch))
        XCTAssertEqual(s.reference, "시편 23:1-2")
        XCTAssertEqual(s.bookId, 19)
        XCTAssertNil(TodayVerse.shown(day: "d", ref: .init(bookId: 19, chapter: 23, verse: 9), chapter: ch))
    }

    func testGardenDueDecodes() throws {
        XCTAssertEqual(try JSONDecoder().decode(GardenDue.self, from: Data(#"{"due":4}"#.utf8)).due, 4)
    }
}
