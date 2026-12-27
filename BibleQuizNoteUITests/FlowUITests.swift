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
        // 빈칸이 하나면 보기를 누르는 것이 곧 제출이다(2026-12-26) — 제출 단추는 빈칸이 둘 이상일 때만 누른다
        let several = app.buttons["quiz.choice.1.0"].exists
        var no = 0
        while app.buttons["quiz.choice.\(no).0"].exists, no == 0 || several {
            app.buttons["quiz.choice.\(no).0"].tap()
            no += 1
        }
        XCTAssertGreaterThan(no, 0)
        shot("quiz-picked")

        if several {
            let submit = app.buttons["quiz.submit"]
            XCTAssertTrue(submit.isEnabled, "보기를 다 골랐는데 채점 단추가 꺼져 있다")
            submit.tap()
        }

        XCTAssertTrue(app.descendants(matching: .any)["quiz.result"].waitForExistence(timeout: 30), "채점 결과가 뜨지 않았다")
        shot("quiz-result")

        // 처음 맞히면 알림 사전 안내 창이 어느 화면에서든 뜬다(12-23 「어느 탭에서든 바로 묻기」) — 첫 문제가 창세기 1:1 로 고정돼
        // 첫 보기가 정답일 때가 생겼다. 창을 닫고 이어 간다(언제 뜨는가는 GrowthTests.testPushPrimeOnlyBeforeSystemPrompt 가 잠근다)
        let prime = app.alerts.matching(NSPredicate(format: "label CONTAINS %@", "다음 말씀 문제를 보내 드릴까요?")).firstMatch
        if prime.waitForExistence(timeout: 3) { prime.buttons["다음에"].tap() }

        // 안내 창이 3초보다 늦게 뜨면 「다음」이 가려져 못 누른다(12-24 CI 에서 한 번 — not hittable). 누를 수 있을 때까지 기다리며 늦게 뜬 창은 닫는다.
        // 15초 안에 끝내 안 열리면 아래 tap 이 실패해 진짜 가림은 그대로 잡힌다
        let next = app.buttons["quiz.next"]
        let deadline = Date().addingTimeInterval(25)
        while !(next.exists && next.isHittable) && Date() < deadline {
            if prime.exists { prime.buttons["다음에"].tap() }
            // 첫 보기가 정답이면 손님에게 이벤트 가입 화면이 전체 화면으로 덮인다(12-22) — 「나중에」로 닫고 간다(12-26 CI 에서 이 화면에 가려 실패)
            let later = app.buttons["promo.later"]
            if later.exists && later.isHittable { later.tap() }
            usleep(300_000)
        }
        next.tap()
        XCTAssertTrue(app.buttons["quiz.choice.0.0"].waitForExistence(timeout: 30), "다음 문제가 뜨지 않았다")
    }

    func testReciteHintAndSubmit() {
        let app = XCUIApplication()
        // 첫 채점 전 손님에게는 모드 전환을 숨긴다(12-24) — 앞선 시험이 남긴 저장값과 무관하게 「첫 채점을 지난 기기」로 연다
        app.launchArguments = ["-startTab", "quiz", "-onboarded", "YES", "-firstRun.answered", "YES"]
        app.launch()
        // 모드 전환은 떨어진 알약 둘(「함께」 단추 시안 A, 12-24) — 예전엔 segmentedControls 였다
        let recite = app.buttons["quiz.mode.recite"]
        XCTAssertTrue(recite.waitForExistence(timeout: 30), "암송 모드 단추가 없다")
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

    /// 정원 → 내 기록. 정원 맨 아래 바로가기 줄(garden.stats)은 안드로이드에 없어 뺐다(2026-12-19) — 새 설치 손님에게 기록 화면 입구는
    /// 계정 칸(로그인 뒤)·「오답 노트 보기」(심은 말씀이 있을 때)뿐이라, 기록 화면은 실행 인자 -gardenPath 로 바로 연다.
    /// 빈 정원 카드의 「내 정원」 제목도 안드로이드처럼 뺐다 — 정원은 제목 표지(garden.title)로, 기록은 빈 카드 단추·칸 글자 중 하나로 확인한다.
    func testGardenThenStats() {
        let app = XCUIApplication()
        app.launchArguments = ["-startTab", "garden"]
        app.launch()
        XCTAssertTrue(app.staticTexts["garden.title"].waitForExistence(timeout: 30), "정원 화면이 뜨지 않았다")
        XCTAssertFalse(app.buttons["garden.stats"].exists, "정원 맨 아래 바로가기 줄은 안드로이드에 없다")
        shot("garden")
        app.terminate()

        let stats = XCUIApplication()
        stats.launchArguments = ["-startTab", "garden", "-gardenPath", "/stats"]
        stats.launch()
        // 푼 문제가 0개면 안드로이드처럼 빈 카드(「첫 문제 풀러 가기」)만, 있으면 「푼 문제」 칸과 오답 노트
        let empty = stats.buttons["stats.empty.start"]
        let tiles = stats.staticTexts["푼 문제"]
        let deadline = Date().addingTimeInterval(30)
        while !empty.exists && !tiles.exists && Date() < deadline { _ = empty.waitForExistence(timeout: 1) }
        XCTAssertTrue(empty.exists || tiles.exists, "기록 화면이 뜨지 않았다")
        if empty.exists {
            XCTAssertFalse(stats.staticTexts["오답 노트"].exists, "푼 문제가 없으면 오답 노트 칸을 그리지 않는다(안드로이드 StatsScreens)")
        } else {
            XCTAssertTrue(stats.staticTexts["오답 노트"].exists)
        }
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
        // 공지 띠가 걸리면 화면이 그만큼 내려가 이 줄이 첫 화면 밖에 있다(12-22 처리방침 공지) — 목록은 보이는 줄만 만든다
        _ = app.staticTexts["설정"].waitForExistence(timeout: 20)
        // 제목이 먼저 뜨고 목록 줄은 조금 뒤에 생긴다 — 먼저 기다린 뒤에야 쓸어 찾는다(12-23 CI: 첫 화면에 있던 줄을 지나쳐 끝까지 내려갔다)
        if !row.waitForExistence(timeout: 8) {
            for _ in 0..<6 where !row.exists { app.swipeUp() }
            for _ in 0..<8 where !row.exists { app.swipeDown() }
        }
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

    /// 정원 「첫 구절 심으러 가기」 → 홈에 문제가 실제로 뜬다(2026-12-26: 「문제를 준비하고 있어요」에서 멈춘다는 실기기 신고 두 번).
    /// 이 단추는 홈 퀴즈를 새 판으로 바꾸면서 같은 순간에 탭을 옮긴다 — 두 길을 다 잰다:
    /// ① 홈을 먼저 본 뒤 정원에서 누름(흔한 길) ② 정원에서 시작해 홈을 한 번도 안 본 채 누름
    func testGardenFirstVerseButtonOpensQuiz() {
        for (name, args) in [("home-first", ["-onboarded", "YES"]), ("garden-first", ["-startTab", "garden", "-onboarded", "YES"])] {
            let app = XCUIApplication()
            app.launchArguments = args
            app.launch()
            if name == "home-first" {
                XCTAssertTrue(app.buttons["quiz.choice.0.0"].waitForExistence(timeout: 30), "\(name): 홈 첫 문제가 뜨지 않았다")
                app.tabBars.buttons["정원"].tap()
            }
            XCTAssertTrue(app.staticTexts["garden.title"].waitForExistence(timeout: 30), "\(name): 정원 화면이 뜨지 않았다")
            let cta = app.buttons["첫 구절 심으러 가기"]
            var tries = 0
            while !(cta.exists && cta.isHittable) && tries < 5 { app.swipeUp(); tries += 1 }
            XCTAssertTrue(cta.waitForExistence(timeout: 10), "\(name): 빈 정원의 「첫 구절 심으러 가기」 단추가 없다")
            cta.tap()
            XCTAssertTrue(app.buttons["quiz.choice.0.0"].waitForExistence(timeout: 30), "\(name): 「첫 구절 심으러 가기」 뒤 문제가 뜨지 않았다(로딩에서 멈춤)")
            shot("garden-cta-quiz-\(name)")
            app.terminate()
        }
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
        // 공지 띠가 걸리면 이 줄이 화면 경계에 걸쳐 세 칸이 다 만들어지지 않는다(12-23 CI, 약관 개정 공지) — 한 번 더 올리고 기다린다
        if !app.buttons["settings.textScale.xlarge"].waitForExistence(timeout: 3) { app.swipeUp() }
        XCTAssertTrue(app.buttons["settings.textScale.large"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["settings.textScale.xlarge"].waitForExistence(timeout: 5))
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
        // 절을 고르면 링크 줄은 「이 구절 더 보기」 · 「🎬 쇼츠로 보기」 둘뿐(안드로이드 12-01 말씀 순환) — 외우기·묵상 링크는 구절 카드 안
        v1.tap()
        XCTAssertTrue(app.buttons["versecard.more"].firstMatch.waitForExistence(timeout: 10), "「이 구절 더 보기」가 없다")
        XCTAssertEqual(app.buttons["versecard.more"].firstMatch.label, "이 구절 더 보기")
        XCTAssertFalse(app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "이 절 외우기")).firstMatch.exists, "외우기 링크가 남아 있다")
        XCTAssertFalse(app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "이 절로 묵상 기록")).firstMatch.exists, "묵상 링크가 남아 있다")
        shot("bible-gen-1-selected")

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
    /// 받은 선물권 링크(/gift-pass/<코드>) — 12-19 사용자 결정으로 되살린 화면. 운영 앱 호스트에 없는 코드를 물어 「찾지 못했어요」를 본다
    func testGiftPassLinkOpensNativeScreen() {
        let app = XCUIApplication()
        app.launchArguments = ["-startTab", "garden", "-onboarded", "YES", "-gardenPath", "/gift-pass/ZZQ9X7W2"]
        app.launch()
        let missing = app.staticTexts["선물권을 찾지 못했어요. 링크를 다시 확인해 주세요."]
        XCTAssertTrue(missing.waitForExistence(timeout: 30), "받은 선물권 화면(없는 코드 안내)이 뜨지 않았다")
        shot("gift-pass-not-found")
    }

    /// 내 이용권 — 코드 등록 칸(안드로이드 「🎟️ 선물권·초대권 코드 등록」)과 아래 링크 넷, 「기존 결제 내역 확인」 → 결제 내역(손님은 로그인 안내)
    func testAccessRedeemAndBillingEntry() {
        let app = XCUIApplication()
        app.launchArguments = ["-startTab", "settings", "-onboarded", "YES"]
        app.launch()
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "내 이용권")).firstMatch
        // 공지 띠가 걸리면 화면이 그만큼 내려가 이 줄이 첫 화면 밖에 있다(12-22 처리방침 공지) — 목록은 보이는 줄만 만든다
        _ = app.staticTexts["설정"].waitForExistence(timeout: 20)
        // 제목이 먼저 뜨고 목록 줄은 조금 뒤에 생긴다 — 먼저 기다린 뒤에야 쓸어 찾는다(12-23 CI: 첫 화면에 있던 줄을 지나쳐 끝까지 내려갔다)
        if !row.waitForExistence(timeout: 8) {
            for _ in 0..<6 where !row.exists { app.swipeUp() }
            for _ in 0..<8 where !row.exists { app.swipeDown() }
        }
        XCTAssertTrue(row.waitForExistence(timeout: 20), "내 이용권 줄이 없다")
        // 공지 띠가 걸리면 이 줄이 하단 탭 막대 뒤에 걸려 누름이 탭 막대로 간다(12-23 CI) — 공지를 닫고, 가려져 있으면 한 번 더 올린다
        let closeNotice = app.buttons["공지 닫기"]
        if closeNotice.exists { closeNotice.tap() }
        let tabBarTop = app.buttons["gearshape"].exists ? app.buttons["gearshape"].frame.minY : .greatestFiniteMagnitude
        // 「있고, 누를 수 있고, 탭 막대 위에 있을 때까지만」 조금씩 민다 — 크게 한 번 쓸어 올리면 줄이 화면 위로 나가 누름이 빗나갔다(12-26 CI 세 번)
        let screenH = app.windows.firstMatch.frame.height
        var nudges = 0
        while !(row.exists && row.isHittable && row.frame.maxY <= tabBarTop - 8) && nudges < 8 {
            let above = row.exists && row.frame.minY < screenH * 0.15
            let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            let to = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: above ? 0.68 : 0.32))
            from.press(forDuration: 0.1, thenDragTo: to)
            usleep(600_000)
            nudges += 1
        }
        XCTAssertTrue(row.exists && row.isHittable, "내 이용권 줄을 누를 수 없다(밀기 \(nudges)번)")
        row.tap()
        let redeem = app.descendants(matching: .any)["access.redeem"]
        for _ in 0..<6 where !redeem.exists { app.swipeUp() }
        XCTAssertTrue(redeem.waitForExistence(timeout: 20), "코드 등록 칸이 없다")
        shot("access-redeem")
        let billing = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "기존 결제 내역 확인")).firstMatch
        for _ in 0..<4 where !billing.exists { app.swipeUp() }
        XCTAssertTrue(billing.waitForExistence(timeout: 10), "「기존 결제 내역 확인」 링크가 없다")
        billing.tap()
        XCTAssertTrue(app.descendants(matching: .any)["billing.login"].waitForExistence(timeout: 30), "결제 내역 화면(손님 로그인 안내)이 뜨지 않았다")
        shot("billing-guest")
    }
}
