import XCTest

/// 실제 서버(앱 호스트)와 맞물려 화면을 끝까지 눌러 본다. 손님 한 명이 문제 하나를 풀고 성경 한 장을 읽는 것과 같다.
/// 캡처는 TEST_RUNNER_SHOTS_DIR(xcodebuild 가 SHOTS_DIR 로 넘긴다)에 PNG 로 남긴다.
final class FlowUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func shot(_ name: String) {
        let png = XCUIScreen.main.screenshot().pngRepresentation
        let att = XCTAttachment(data: png, uniformTypeIdentifier: "public.png")
        att.name = name
        att.lifetime = .keepAlways
        add(att)
        if let dir = ProcessInfo.processInfo.environment["SHOTS_DIR"], !dir.isEmpty {
            try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
            try? png.write(to: URL(fileURLWithPath: dir).appendingPathComponent("\(name).png"))
        }
    }

    /// 홈 안의 퀴즈(2026-12-09 — 안드로이드처럼 홈에 첫 문제가 열린 채). 환영 안내는 따로 시험한다(testHomeOpensQuizInline)
    func testQuizPickSubmitAndNext() {
        let app = XCUIApplication()
        app.launchArguments = ["-startTab", "quiz", "-onboarded", "YES"]
        app.launch()
        XCTAssertTrue(app.buttons["home.help"].waitForExistence(timeout: 30), "퀴즈가 홈 안에 열리지 않았다(머리줄이 없다)")

        // 빈칸마다 첫 보기를 고른다(맞고 틀림은 상관없다 — 채점 흐름만 본다)
        let first = app.buttons["quiz.choice.0.0"]
        XCTAssertTrue(first.waitForExistence(timeout: 30), "문제가 뜨지 않았다")
        var no = 0
        while app.buttons["quiz.choice.\(no).0"].exists {
            app.buttons["quiz.choice.\(no).0"].tap()
            no += 1
        }
        XCTAssertGreaterThan(no, 0)
        shot("quiz-picked")

        let submit = app.buttons["quiz.submit"]
        XCTAssertTrue(submit.isEnabled, "보기를 다 골랐는데 채점 단추가 꺼져 있다")
        submit.tap()

        XCTAssertTrue(app.descendants(matching: .any)["quiz.result"].waitForExistence(timeout: 30), "채점 결과가 뜨지 않았다")
        shot("quiz-result")

        app.buttons["quiz.next"].tap()
        XCTAssertTrue(app.buttons["quiz.choice.0.0"].waitForExistence(timeout: 30), "다음 문제가 뜨지 않았다")
    }

    func testReciteHintAndSubmit() {
        let app = XCUIApplication()
        app.launchArguments = ["-startTab", "quiz", "-onboarded", "YES"]
        app.launch()
        let recite = app.segmentedControls.buttons["암송 모드"]
        XCTAssertTrue(recite.waitForExistence(timeout: 30))
        recite.tap()

        let hint = app.buttons["recite.hintButton"]
        XCTAssertTrue(hint.waitForExistence(timeout: 30), "암송 문제가 뜨지 않았다")
        hint.tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "힌트:")).firstMatch.waitForExistence(timeout: 20), "힌트 어절이 보이지 않는다")

        let input = app.textViews["recite.input"]
        input.tap()
        input.typeText("태초에 하나님이")
        shot("recite-typed")
        app.buttons["quiz.submit"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["quiz.result"].waitForExistence(timeout: 30), "암송 채점 결과가 뜨지 않았다")
        XCTAssertTrue(app.staticTexts["내가 쓴 말씀"].exists)
        shot("recite-result")
    }

    /// 말씀 쇼츠 — 12-14 부터 「영상」으로 열린다(영상이 있으면). 영상 쪽 단추를 보고 「말씀」으로 바꿔
    /// 실제 피드(GET /api/shorts/feed)로 한 장이 뜨고, 위로 밀어 넘기고, ✕ 로 홈에 돌아온다
    /// 영상 🔇 단추와 설정 「영상 쇼츠 소리」가 같은 값인가(12-14 사용자 보고: 단추로 켠 뒤 설정이 꺼져 보였다)
    func testVideoMuteButtonMatchesSettingsSwitch() {
        let app = XCUIApplication()
        app.launchArguments = ["-startTab", "shorts"]
        app.launch()
        let mute = app.buttons["shorts.video.mute"].firstMatch
        guard mute.waitForExistence(timeout: 30) else { XCTFail("영상 소리 단추가 없다"); return }
        let coach = app.descendants(matching: .any)["shorts.coach"]
        if coach.exists { coach.tap() }
        let before = mute.label
        mute.tap()
        let after = mute.label
        XCTAssertNotEqual(before, after, "단추를 눌러도 상태가 바뀌지 않았다")
        let soundOn = after == "소리 끄기"   // 지금 소리가 켜졌다
        shot("video-mute-after-tap")
        app.buttons["shorts.close"].firstMatch.tap()
        let settingsTab = app.tabBars.buttons["설정"]
        XCTAssertTrue(settingsTab.waitForExistence(timeout: 15), "설정 탭이 없다")
        settingsTab.tap()
        let toggle = app.switches["settings.sound.shortsVideo"].firstMatch
        for _ in 0..<8 where !toggle.isHittable { app.swipeUp() }
        XCTAssertTrue(toggle.waitForExistence(timeout: 10), "설정에 「영상 쇼츠 소리」가 없다")
        shot("video-mute-settings")
        XCTAssertEqual(toggle.value as? String, soundOn ? "1" : "0", "단추(\(after))와 설정 스위치가 다르다")
    }

    func testShortsSwipeAndClose() {
        let app = XCUIApplication()
        app.launchArguments = ["-startTab", "shorts"]
        app.launch()
        let coach = app.descendants(matching: .any)["shorts.coach"]
        let wordTab = app.buttons["shorts.mode.word"].firstMatch
        let quizButton = app.buttons["shorts.memorize"].firstMatch
        if wordTab.waitForExistence(timeout: 30) {
            if coach.exists { coach.tap() }
            if app.buttons["shorts.video.like"].firstMatch.waitForExistence(timeout: 10) {
                XCTAssertTrue(app.buttons["shorts.video.quiz"].firstMatch.exists, "영상 쪽 퀴즈 단추가 없다")
                let mute = app.buttons["shorts.video.mute"].firstMatch
                XCTAssertTrue(mute.exists, "영상 소리 단추가 없다")
                shot("shorts-video")
            }
            wordTab.tap()
        }
        XCTAssertTrue(quizButton.waitForExistence(timeout: 30), "쇼츠 첫 장이 뜨지 않았다")
        if coach.exists { coach.tap() }
        XCTAssertTrue(quizButton.label.contains("퀴즈로 풀어보기"))
        XCTAssertTrue(app.buttons["shorts.like"].firstMatch.exists, "좋아요 단추가 없다")
        shot("shorts-1")
        app.swipeUp()
        XCTAssertTrue(app.buttons["shorts.memorize"].firstMatch.waitForExistence(timeout: 10), "넘긴 장이 보이지 않는다")
        shot("shorts-2")
        app.buttons["shorts.close"].firstMatch.tap()
        XCTAssertTrue(app.buttons["home.help"].firstMatch.waitForExistence(timeout: 15), "닫은 뒤 홈으로 돌아오지 않았다")
        shot("shorts-closed-home")
    }

    func testGardenThenStats() {
        let app = XCUIApplication()
        app.launchArguments = ["-startTab", "garden"]
        app.launch()
        XCTAssertTrue(app.staticTexts["내 정원"].waitForExistence(timeout: 30), "정원 화면이 뜨지 않았다")
        shot("garden")
        let stats = app.buttons["garden.stats"]
        var swipes = 0
        while !stats.isHittable && swipes < 10 { app.swipeUp(); swipes += 1 }
        stats.tap()
        XCTAssertTrue(app.staticTexts["오답 노트"].waitForExistence(timeout: 30), "기록 화면이 뜨지 않았다")
        XCTAssertTrue(app.staticTexts["푼 문제"].exists)
        shot("stats")
    }

    /// 설정 → 「내 계정」 → (손님이라) 따로 된 로그인 화면 — 안드로이드 Login.kt 와 같은 단추 글자
    func testLoginButtonsPreview() {
        let app = XCUIApplication()
        app.launchArguments = ["-startTab", "settings", "-previewLoginButtons", "YES"]
        app.launch()
        let account = app.buttons["settings.account"]
        XCTAssertTrue(account.waitForExistence(timeout: 20), "설정에 「내 계정」 줄이 없다")
        account.tap()
        XCTAssertTrue(app.buttons["카카오로 시작하기"].waitForExistence(timeout: 20), "카카오 단추가 없다")
        XCTAssertTrue(app.buttons["구글로 시작하기"].exists)
        XCTAssertTrue(app.buttons["login.support"].exists, "「로그인할 수 없나요?」 줄이 없다")
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@", "Apple")).firstMatch.exists, "Apple 단추가 없다")
        shot("login-buttons")
    }

    /// 구독 심사 정보 스크린숏 — 로컬 StoreKit 구성(Store.storekit)의 월간·연간이 원화로 보이는 구매 카드. PRICE_SHOT=1 일 때만 돈다.
    func testStoreBuyCardShot() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["PRICE_SHOT"] == "1", "심사 사진 찍을 때만")
        let app = XCUIApplication()
        app.launchArguments = ["-startTab", "settings", "-onboarded", "YES", "-previewStoreBuy", "YES"]
        app.launch()
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "내 이용권")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 20), "내 이용권 줄이 없다")
        row.tap()
        let monthly = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "/월")).firstMatch
        XCTAssertTrue(monthly.waitForExistence(timeout: 30), "월간 상품 단추가 뜨지 않았다")
        sleep(2)
        shot("iap-review-buy-top")
        app.swipeUp()
        sleep(1)
        shot("iap-review-buy-scrolled")
    }

    /// 설정에는 「내 계정」 진입 줄만 — 누르면 손님(CI)은 로그인 화면이 따로 열린다(안드로이드 /account → /login)
    func testSettingsAccountSection() {
        let app = XCUIApplication()
        app.launchArguments = ["-startTab", "settings"]
        app.launch()
        let account = app.buttons["settings.account"]
        XCTAssertTrue(account.waitForExistence(timeout: 20), "설정에 「내 계정」 줄이 없다")
        XCTAssertFalse(app.buttons["account.withdraw"].exists, "설정 첫 화면에 계정 칸(탈퇴 단추)이 남아 있다")
        // 사용자 차단(App Store 1.2) — 「차단한 사용자」 칸은 로그인한 회원에게만. CI 는 손님이라 없어야 한다
        let blockedOnRoot = app.staticTexts["차단한 사용자"].exists
        account.tap()
        // 손님 — 로그인 화면: 제목 「로그인」과 (서버가 Apple 을 켰으면 Apple 단추, 아니면 「(준비 중)」 단추와 게스트 상자)
        let title = app.navigationBars["로그인"]
        XCTAssertTrue(title.waitForExistence(timeout: 20), "로그인 화면이 열리지 않았다")
        let apple = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@", "Apple")).firstMatch
        let guest = app.buttons["login.guest"]
        XCTAssertTrue(apple.waitForExistence(timeout: 20) || guest.exists, "로그인 수단도 게스트 상자도 없다")
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "카카오로 시작하기")).firstMatch.exists, "카카오 단추가 없다")
        XCTAssertFalse(blockedOnRoot, "손님에게 차단 목록 칸이 보인다")
        shot("settings-account-login")
    }

    /// 홈 — 머리줄(로고·제목·「?」) 아래 퀴즈가 첫 문제가 열린 채 있다(전체 화면 덮개·닫기 단추 없음). 환영 안내를 닫으면 문제 카드로 내려간다
    func testHomeOpensQuizInline() {
        let app = XCUIApplication()
        app.launch()
        let start = app.buttons["onboarding.intro.start"]
        if start.waitForExistence(timeout: 15) { start.tap() }
        XCTAssertTrue(app.buttons["home.help"].waitForExistence(timeout: 30), "홈 머리줄의 「?」 단추가 없다")
        XCTAssertTrue(app.buttons["quiz.choice.0.0"].waitForExistence(timeout: 30), "홈에 문제가 열리지 않았다")
        XCTAssertFalse(app.buttons["닫기"].exists, "홈의 퀴즈에 덮개 닫기 단추가 있다")
        XCTAssertFalse(app.buttons["home.startQuiz"].exists, "옛 「오늘의 문제 풀기」 단추가 남아 있다")
        shot("home-inline-quiz")
        app.buttons["home.help"].tap()
        XCTAssertTrue(app.navigationBars["앱 사용 정보"].waitForExistence(timeout: 15), "「?」가 앱 사용 정보를 열지 않았다")
    }

    /// 글자 크기 — 나란한 세 칸(보통·크게·아주 크게), 「작게」 없음
    func testTextScaleThreeSegments() {
        let app = XCUIApplication()
        app.launchArguments = ["-startTab", "settings", "-textScale", "small"]
        app.launch()
        let normal = app.buttons["settings.textScale.normal"]
        var swipes = 0
        while !normal.waitForExistence(timeout: 2) && swipes < 8 { app.swipeUp(); swipes += 1 }
        XCTAssertTrue(normal.exists, "글자 크기 「보통」 칸이 없다")
        XCTAssertTrue(app.buttons["settings.textScale.large"].exists)
        XCTAssertTrue(app.buttons["settings.textScale.xlarge"].exists)
        XCTAssertFalse(app.buttons["settings.textScale.small"].exists, "「작게」가 남아 있다")
        XCTAssertTrue(normal.isSelected, "옛 「작게」 저장값이 「보통」으로 읽히지 않는다")
        XCTAssertTrue(app.staticTexts["이 기기에만 저장돼요."].exists)
    }

    func testBibleOpenGenesisOneAndNext() {
        let app = XCUIApplication()
        app.launchArguments = ["-startTab", "bible"]
        app.launch()

        let genesis = app.buttons["창세기"]
        XCTAssertTrue(genesis.waitForExistence(timeout: 30), "책 목록이 뜨지 않았다")
        genesis.tap()

        let ch1 = app.buttons["창세기 1장"]
        XCTAssertTrue(ch1.waitForExistence(timeout: 30), "장 목록이 뜨지 않았다")
        ch1.tap()

        // 절 한 줄은 번호와 본문을 하나로 읽힌다(접근성 묶음) — 본문이 들어 있는지로 찾는다
        let v1 = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "태초에 하나님이 천지를 창조하시니라")).firstMatch
        XCTAssertTrue(v1.waitForExistence(timeout: 30), "창세기 1:1 이 보이지 않는다")
        shot("bible-gen-1")

        let next = app.buttons["다음 장"]
        var swipes = 0
        while !next.isHittable && swipes < 15 { app.swipeUp(); swipes += 1 }
        next.tap()
        XCTAssertTrue(app.navigationBars["창세기 2장"].waitForExistence(timeout: 30), "다음 장으로 넘어가지 않았다")
        shot("bible-gen-2")
        // 이 장 듣기 — 낭독이 시작되면 단추가 「낭독 멈추기」로 바뀐다(실제 음원 주소로 재생)
        let listen = app.buttons["bible.listen"]
        XCTAssertTrue(listen.waitForExistence(timeout: 10))
        listen.tap()
        XCTAssertTrue(app.buttons["낭독 멈추기"].waitForExistence(timeout: 15), "낭독이 시작되지 않았다")
        app.buttons["낭독 멈추기"].tap()
    }
}
