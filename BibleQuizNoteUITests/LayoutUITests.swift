import UIKit
import XCTest

/// 화면 폭 검사(2026-12-26) — 화면마다 글·단추가 화면 좌우 밖으로 걸쳐 나갔는지 잰다.
///
/// 왜 생겼나: 초장 화면의 꾸미기 잠금 카드(로그인했고 이용권 없는 회원에게만 보인다)가 화면보다 넓어져 글과 카드가 좌우로 잘린 채
/// 한 달 동안 출시돼 있었다. 그때까지의 UI 시험은 손님 한 명으로 「단추가 있다/없다」만 봤고, 폭도 회원 상태도 재지 않았다.
/// 그래서 ① 손님이 갈 수 있는 화면을 한 바퀴 돌고 ② 회원 대역(-uiFixture member, UIFixture.swift)으로 회원 갈래를 그리고
/// ③ 글자 크기 「아주 크게」로 한 번 더 돈다. 화면마다 아래로 내리며 잰다.
///
/// 이 시험이 못 보는 것: 테두리·그림자가 깎이는 것처럼 틀 크기로 드러나지 않는 결함 — 캡처(SHOTS_DIR/layout)를 사람이 본다.
final class LayoutUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = true
    }

    private static let checked: Set<XCUIElement.ElementType> = [
        .staticText, .button, .textField, .secureTextField, .textView, .switch, .toggle, .slider, .link, .segmentedControl,
    ]
    private static let skipped: Set<XCUIElement.ElementType> = [.keyboard, .statusBar]

    /// 화면 좌우 가장자리에 걸친 글·단추 목록. 화면 밖에 통째로 있는 것(다음 쪽)과 가로로 넘기는 띠 안의 것은 세지 않는다
    private func overflow(_ app: XCUIApplication) -> [String] {
        guard let root = try? app.snapshot() else { return ["화면 구조를 읽지 못했다"] }
        var screen = root.frame
        if screen.width < 100 { screen = app.windows.firstMatch.frame }
        guard screen.width >= 100 else { return ["화면 크기를 읽지 못했다"] }
        var bad: [String] = []
        func walk(_ e: XCUIElementSnapshot) {
            if Self.skipped.contains(e.elementType) { return }
            let f = e.frame
            // 가로로 넘기는 띠(칩 줄·카드 줄)는 화면보다 넓은 것이 정상이다 — 키가 화면 절반보다 작은 스크롤 영역은 그런 띠로 본다
            if (e.elementType == .scrollView || e.elementType == .collectionView), f.height < screen.height * 0.45 { return }
            // 화면을 채워야 할 큰 스크롤 영역이 화면보다 좁다 — 내용이 짧아 가운데 좁은 띠로 그려진 것(코스 체험 손님 화면, 12-26)
            if (e.elementType == .scrollView || e.elementType == .collectionView || e.elementType == .table),
               f.height > screen.height * 0.75, f.width < screen.width - 2 {
                bad.append("[스크롤 영역이 좁다] 폭 \(Int(f.width)) (화면 \(Int(screen.width)))")
            }
            if Self.checked.contains(e.elementType), f.width > 1, f.height > 1, f.maxY > screen.minY, f.minY < screen.maxY {
                let left = f.minX < screen.minX - 2 && f.maxX > screen.minX + 2
                let right = f.maxX > screen.maxX + 2 && f.minX < screen.maxX - 2
                if left || right {
                    let text = e.label.isEmpty ? e.identifier : e.label
                    bad.append("[\(e.elementType.rawValue)] \(String(text.prefix(28))) x=\(Int(f.minX))~\(Int(f.maxX)) (화면 \(Int(screen.minX))~\(Int(screen.maxX)))")
                }
            }
            for c in e.children { walk(c) }
        }
        walk(root)
        return bad
    }

    private func shot(_ name: String) -> Data {
        let png = XCUIScreen.main.screenshot().pngRepresentation
        if let dir = ProcessInfo.processInfo.environment["SHOTS_DIR"], !dir.isEmpty {
            let folder = URL(fileURLWithPath: dir).appendingPathComponent("layout")
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            // 장수가 많아 JPEG 로 줄여 남긴다
            let data = UIImage(data: png)?.jpegData(compressionQuality: 0.55) ?? png
            try? data.write(to: folder.appendingPathComponent("\(name).jpg"))
        }
        return png
    }

    /// 지금 화면을 재고, 아래로 내리며 다시 잰다(끝에 닿으면 멈춘다)
    private func sweep(_ app: XCUIApplication, _ name: String, scrolls: Int = 4) {
        var last = Data()
        for step in 0...scrolls {
            let png = shot("\(name)-\(step)")
            if step > 0, png == last { break }
            last = png
            let bad = overflow(app)
            XCTAssertTrue(bad.isEmpty, "「\(name)」 \(step)번째 화면에서 좌우로 넘친다:\n" + bad.prefix(8).joined(separator: "\n"))
            if step < scrolls {
                app.swipeUp()
                usleep(900_000)
            }
        }
    }

    @discardableResult
    private func open(_ name: String, _ args: [String], settle: UInt32 = 6, scrolls: Int = 4) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = args
        app.launch()
        sleep(settle)
        // 처음 맞히거나 처음 들어가 뜨는 안내 창은 닫고 본다
        let later = app.alerts.buttons["다음에"]
        if later.exists { later.tap() }
        // 앞선 화면에서 쓸어 올리다 홈의 이벤트 문제를 맞혀 두면 가입 화면이 전체를 덮는다 — 닫고 본다(12-26 큰 기기에서 고객지원 대신 이 화면이 찍혔다)
        let promoLater = app.buttons["promo.later"]
        if promoLater.exists && promoLater.isHittable { promoLater.tap(); sleep(1) }
        sweep(app, name, scrolls: scrolls)
        return app
    }

    // MARK: 손님

    func testGuestTabs() {
        open("guest-home", ["-startTab", "home", "-onboarded", "YES"])
        open("guest-home-first", ["-startTab", "home"])
        open("guest-quiz", ["-startTab", "quiz", "-onboarded", "YES"])
        open("guest-bible", ["-startTab", "bible"])
        open("guest-garden", ["-startTab", "garden"])
        open("guest-group", ["-startTab", "group"])
        open("guest-settings", ["-startTab", "settings"])
    }

    func testGuestGardenScreens() {
        for (name, path) in [("stats", "/stats"), ("ranking", "/ranking"), ("meadow", "/meadow"), ("cert", "/cert"), ("advent", "/advent"),
                             ("journey", "/journey"), ("library", "/library"), ("trial", "/library/trial"), ("list", "/list?kind=planted"),
                             ("journal", "/account/journal"), ("chapter", "/bible/43/3")] {
            open("guest-garden-\(name)", ["-startTab", "garden", "-onboarded", "YES", "-gardenPath", path], scrolls: 3)
        }
    }

    func testGuestCommonScreens() {
        for (name, path) in [("help", "/help"), ("support", "/support"), ("premium", "/premium"), ("billing", "/settings/billing"),
                             ("login", "/login"), ("terms", "/terms"), ("privacy", "/privacy"), ("reports", "/settings/reports")] {
            open("guest-common-\(name)", ["-startTab", "home", "-onboarded", "YES", "-openPath", path], settle: 8, scrolls: 3)
        }
    }

    func testGuestLargeText() {
        open("guest-xl-home", ["-startTab", "home", "-onboarded", "YES", "-textScale", "xlarge"])
        open("guest-xl-garden", ["-startTab", "garden", "-textScale", "xlarge"])
        open("guest-xl-group", ["-startTab", "group", "-textScale", "xlarge"])
        open("guest-xl-settings", ["-startTab", "settings", "-textScale", "xlarge"])
        open("guest-xl-bible", ["-startTab", "garden", "-onboarded", "YES", "-gardenPath", "/bible/43/3", "-textScale", "xlarge"], scrolls: 2)
        open("guest-xl-premium", ["-startTab", "home", "-onboarded", "YES", "-openPath", "/premium", "-textScale", "xlarge"], settle: 8, scrolls: 3)
    }

    // MARK: 회원 대역 — 이름이 z 로 시작해 맨 뒤에 돈다(대역이 남긴 「함께」 판정을 마지막에 손님으로 한 번 열어 지운다)

    private static let member = ["-uiFixture", "member", "-onboarded", "YES"]

    func testZMemberScreens() {
        // 회원 대역의 문제는 「소리로 듣기」를 이미 들은 구독 회원 꼴이다 — 「다시 듣기」 단추(들은 뒤에도 누를 수 있다)와 절반 안내 상자까지 폭을 잰다
        let home = open("member-home", Self.member + ["-startTab", "home"])
        XCTAssertTrue(home.descendants(matching: .any)["quiz.listen.half"].waitForExistence(timeout: 5) || home.staticTexts["소리를 듣고 정답을 맞히면 달란트는 절반으로 줄어요."].exists,
                      "회원 홈 문제에 「소리로 듣기」 절반 안내 상자가 없다")
        open("member-xl-home", Self.member + ["-startTab", "home", "-textScale", "xlarge"], scrolls: 6)
        // 심은 말씀이 있는 정원은 길다 — 「단계별로 보기」는 믿음의 나무 다음(아래쪽)이라 끝까지 내린다
        let garden = open("member-garden", Self.member + ["-startTab", "garden"], scrolls: 12)
        XCTAssertTrue(garden.staticTexts["단계별로 보기"].exists, "심은 말씀이 있는 정원에 「단계별로 보기」 카드가 없다")
        for (name, extra) in [("member-group", []), ("member-xl-group", ["-textScale", "xlarge"])] { checkGroup(name, extra) }
        for (name, path) in [("meadow", "/meadow"), ("stats", "/stats"), ("ranking", "/ranking"), ("cert", "/cert"), ("library", "/library")] {
            open("member-garden-\(name)", Self.member + ["-startTab", "garden", "-gardenPath", path])
        }
        for (name, path) in [("account", "/account"), ("premium", "/premium"), ("billing", "/settings/billing"), ("support", "/support")] {
            open("member-common-\(name)", Self.member + ["-startTab", "home", "-openPath", path], settle: 8, scrolls: 3)
        }
        open("member-xl-meadow", Self.member + ["-startTab", "garden", "-gardenPath", "/meadow", "-textScale", "xlarge"])
    }

    /// 모임 첫 화면(12-30) — 인원, 게시판 알림 한 줄과 창, 끈 게시판의 「꺼짐」, 긴 닉네임이 든 숲
    private func checkGroup(_ name: String, _ extra: [String]) {
        let app = open(name, Self.member + ["-startTab", "group"] + extra, scrolls: 0)
        XCTAssertTrue(app.staticTexts["리더 1명 · 조원 2 / 8명"].waitForExistence(timeout: 10), "모임 인원이 없다")
        let row = app.buttons["group.boardPush"]
        XCTAssertTrue(row.waitForExistence(timeout: 5), "「게시판 알림」 줄이 없다")
        XCTAssertTrue(row.label.contains("5개 중 4개 받는 중"), row.label)
        for _ in 0..<4 where !row.isHittable { app.swipeUp() }
        row.tap()
        XCTAssertTrue(app.switches["group.boardPush.all"].waitForExistence(timeout: 5), "「게시판 알림」 창이 열리지 않았다")
        sleep(1)
        XCTAssertEqual(app.switches["group.boardPush.discussion"].value as? String, "0")
        XCTAssertEqual(app.switches["group.boardPush.prayer"].value as? String, "1")
        sweep(app, "\(name)-push", scrolls: 2)
        app.buttons["group.boardPush.close"].tap()
        sleep(1)
        let forest = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "우리 모임 숲")).firstMatch
        for _ in 0..<12 where !(forest.exists && forest.isHittable) { app.swipeUp() }
        if forest.exists && forest.isHittable { forest.tap(); sleep(1) } else { XCTFail("모임 숲 칸이 없다") }
        sweep(app, "\(name)-forest", scrolls: 2)
        for _ in 0..<16 { app.swipeDown() }
        sweep(app, "\(name)-all", scrolls: 8)
        app.terminate()
    }

    /// 목사님 줄(12-30) — 성경 인물과 같은 화살표
    private func checkPastorStrip(_ app: XCUIApplication, _ scale: String) {
        let next = app.buttons["together.authors.next"], back = app.buttons["together.authors.back"]
        guard next.waitForExistence(timeout: 10) else { XCTFail("목사님이 한 화면을 넘는데 화살표가 없다"); return }
        XCTAssertTrue(app.staticTexts["목사님 5명"].exists)
        XCTAssertTrue(next.isEnabled); XCTAssertFalse(back.isEnabled)
        for _ in 0..<3 where next.isEnabled { next.tap(); sleep(1) }
        XCTAssertFalse(next.isEnabled, "끝까지 갔는데 다음 화살표가 켜져 있다"); XCTAssertTrue(back.isEnabled)
        XCTAssertTrue(app.buttons["together.author.tg_ps-5"].isHittable, "마지막 목사님이 보이지 않는다")
        sweep(app, "member-pastors-last-\(scale)", scrolls: 0)
    }

    /// 성경 인물 줄(12-28 시안 C) — 「인물 10명」과 화살표. 처음에는 오른쪽만, 끝까지 가면 왼쪽만 눌린다
    private func checkFigureStrip(_ app: XCUIApplication, _ scale: String) {
        let sub = app.buttons["together.sub.figures"]
        guard sub.waitForExistence(timeout: 10) else { XCTFail("「성경 인물」 칸이 없다"); return }
        sub.tap()
        let next = app.buttons["together.figures.next"], back = app.buttons["together.figures.back"]
        guard next.waitForExistence(timeout: 10) else {
            sweep(app, "member-figures-noarrow-\(scale)", scrolls: 0)
            XCTFail("인물이 한 화면을 넘는데 화살표가 없다"); return
        }
        sleep(2)
        XCTAssertTrue(app.staticTexts["인물 10명"].exists)
        XCTAssertTrue(next.isEnabled); XCTAssertFalse(back.isEnabled)
        sweep(app, "member-figures-first-\(scale)", scrolls: 1)
        for _ in 0..<2 { app.swipeDown() }
        for _ in 0..<5 where next.isEnabled { next.tap(); sleep(1) }
        XCTAssertFalse(next.isEnabled, "끝까지 갔는데 다음 화살표가 켜져 있다"); XCTAssertTrue(back.isEnabled)
        let last = app.buttons["together.figure.tg_fig-elijah"]
        XCTAssertTrue(last.isHittable, "마지막 인물이 보이지 않는다")
        last.tap(); sleep(1)
        sweep(app, "member-figures-last-\(scale)", scrolls: 1)
    }

    /// 운영 스위치(12-29) — 모두 끄면 탭은 「잠시 쉬고 있어요」, 홈 카드는 사라지고 퀴즈는 그대로다. 다시 켜면 돌아온다.
    /// 끈 목록은 기기에 남으므로 이 시험은 **반드시 켠 상태로 끝낸다** — 안 그러면 뒤 시험이 꺼진 화면을 본다
    func testZMemberSwitchesOffAndOn() {
        let app = open("switch-off-home", Self.member + ["-startTab", "home", "-uiFixtureSwitches", "off"], scrolls: 2)
        for _ in 0..<3 { app.swipeDown() }
        XCTAssertFalse(app.descendants(matching: .any)["quiz.listen.half"].exists, "껐는데 「소리로 듣기」가 남아 있다")
        XCTAssertFalse(app.staticTexts["잠시 쉬고 있어요"].exists, "홈은 끌 수 없는 화면이다")
        for tab in ["정원", "모임", "성경", "함께"] {
            let b = app.tabBars.buttons[tab]
            guard b.waitForExistence(timeout: 15) else { XCTFail("「\(tab)」 탭이 사라졌다"); continue }
            b.tap()
            XCTAssertTrue(app.staticTexts["잠시 쉬고 있어요"].waitForExistence(timeout: 5), "껐는데 「\(tab)」 탭이 열린다")
            sweep(app, "switch-off-\(tab)", scrolls: 0)
        }
        app.terminate()
        // 전체 화면(쇼츠)은 닫기 단추로 빠져나온다
        let shorts = XCUIApplication()
        shorts.launchArguments = Self.member + ["-startTab", "shorts", "-uiFixtureSwitches", "off"]
        shorts.launch()
        let close = shorts.buttons["appSwitch.close"]
        XCTAssertTrue(close.waitForExistence(timeout: 20), "껐는데 쇼츠가 열린다")
        sweep(shorts, "switch-off-shorts", scrolls: 0)
        if close.exists { close.tap() }
        XCTAssertTrue(shorts.tabBars.buttons["홈"].waitForExistence(timeout: 10))
        shorts.terminate()
        // 다시 켜기 — 앱을 다시 열면 바로 돌아온다
        let on = open("switch-on-garden", Self.member + ["-startTab", "garden"], scrolls: 0)
        XCTAssertFalse(on.staticTexts["잠시 쉬고 있어요"].exists, "다시 켰는데 정원이 닫혀 있다")
    }

    /// 화면 안의 기능(12-29) — 화면은 열리고 그 단추·칸만 사라진다. 먼저 켠 채로 단추가 있는 것을 보고, 끝도 켠 상태로 둔다
    func testZMemberSwitchesInside() {
        let bible = Self.member + ["-startTab", "home", "-openPath", "/bible/1/1"]
        let on = open("switch-inside-on-bible", bible, settle: 10, scrolls: 0)
        XCTAssertTrue(on.buttons["bible.listen"].waitForExistence(timeout: 15), "켠 상태의 성경 장에 듣기 단추가 없다")
        on.terminate()
        let off = open("switch-inside-bible", bible + ["-uiFixtureSwitches", "inside"], settle: 10, scrolls: 2)
        XCTAssertFalse(off.staticTexts["잠시 쉬고 있어요"].exists, "낭독만 껐는데 성경 화면이 닫혔다")
        XCTAssertTrue(off.buttons["다음 장"].exists, "성경 장이 열리지 않았다")
        XCTAssertFalse(off.buttons["bible.listen"].exists, "껐는데 듣기 단추가 남아 있다")
        XCTAssertFalse(off.buttons["암송 나레이션 켜기"].exists, "껐는데 스피커가 남아 있다")
        off.terminate()
        let garden = open("switch-inside-garden", Self.member + ["-startTab", "garden", "-uiFixtureSwitches", "inside"], scrolls: 4)
        XCTAssertFalse(garden.buttons["garden.playlist.open"].exists, "껐는데 「내 정원 듣기」가 남아 있다")
        XCTAssertFalse(garden.buttons["카톡 친구에게 자랑하기"].exists, "껐는데 자랑하기가 남아 있다")
        garden.terminate()
        open("switch-inside-group", Self.member + ["-startTab", "group", "-uiFixtureSwitches", "inside"], scrolls: 3).terminate()
        let back = open("switch-inside-back-garden", Self.member + ["-startTab", "garden"], scrolls: 4)
        XCTAssertTrue(back.buttons["garden.playlist.open"].exists, "다시 켰는데 「내 정원 듣기」가 없다")
    }

    /// 서버가 정하는 홈 카드(12-29) — 그림·한 줄·아이콘 세 모양과 내 계정 메뉴 줄의 폭을 재고, 한 줄을 누르면 앱 안 웹 화면이 열리는지 본다.
    /// 받은 목록은 기기에 남으므로 빈 목록으로 한 번 열고 끝낸다
    func testZMemberServerHomeCards() {
        let cards = Self.member + ["-uiFixtureHome", "cards"]
        let app = open("server-cards-home", cards + ["-startTab", "home"], scrolls: 6)
        for id in ["image", "row", "icon"] { XCTAssertTrue(app.buttons["home.card." + id].exists, "서버 카드 「\(id)」가 홈에 없다") }
        app.terminate()
        open("server-cards-xl-home", cards + ["-startTab", "home", "-textScale", "xlarge"], scrolls: 6).terminate()
        let account = open("server-cards-account", cards + ["-startTab", "home", "-openPath", "/account"], settle: 8, scrolls: 6)
        let menu = account.buttons["menu.card.menu"]
        XCTAssertTrue(menu.waitForExistence(timeout: 5), "내 계정 메뉴 끝에 서버가 준 줄이 없다")
        if menu.exists, menu.isHittable { menu.tap(); closeWeb(account, "server-card-web") }
        account.terminate()
        let plain = open("server-cards-off", Self.member + ["-startTab", "home"], scrolls: 0)
        XCTAssertFalse(plain.buttons["home.card.image"].exists, "목록을 비웠는데 카드가 남아 있다")
    }

    /// 웹 화면이 떴는지와 「닫기」만 본다 — 안의 모양은 웹 배포에 따라 달라 여기서 재지 않는다
    private func closeWeb(_ app: XCUIApplication, _ name: String) {
        let close = app.buttons["inAppWeb.close"]
        guard close.waitForExistence(timeout: 30) else { XCTFail("「\(name)」 웹 화면이 열리지 않았다"); return }
        sleep(6)
        _ = shot("\(name)-0")
        close.tap()
        let gone = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: close)
        XCTAssertEqual(XCTWaiter().wait(for: [gone], timeout: 10), .completed, "「\(name)」 닫기를 눌렀는데 웹 화면이 남아 있다")
    }

    /// 앱에 없는 우리 주소(12-29) — 정원으로 떨어지지 않고 웹 화면이 열리고, 닫으면 있던 홈으로 돌아온다
    func testZMemberUnknownPathOpensWeb() {
        let app = XCUIApplication()
        app.launchArguments = Self.member + ["-startTab", "home", "-openPath", "/hello"]
        app.launch()
        closeWeb(app, "unknown-path-web")
        XCTAssertTrue(app.tabBars.buttons["홈"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.tabBars.buttons["홈"].isSelected, "닫았는데 있던 화면(홈)이 아니다")
    }

    /// 「웹으로」 돌린 정원 탭(12-29) — 탭 자리에 웹이 뜨고 「닫기」는 홈으로. 목록이 기기에 남으므로 되돌린 상태로 끝낸다
    func testZMemberGardenTurnedToWeb() {
        let app = XCUIApplication()
        app.launchArguments = Self.member + ["-startTab", "garden", "-uiFixtureSwitches", "web"]
        app.launch()
        closeWeb(app, "garden-turned-web")
        XCTAssertTrue(app.tabBars.buttons["홈"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.tabBars.buttons["홈"].isSelected, "정원 웹 화면을 닫았는데 홈이 아니다")
        app.terminate()
        let back = open("garden-back-native", Self.member + ["-startTab", "garden"], scrolls: 0)
        XCTAssertFalse(back.buttons["inAppWeb.close"].exists, "되돌렸는데 정원이 아직 웹이다")
    }

    /// 「열매가 맺혔어요! 보러 가기」(/garden#faith-tree) — 정원 맨 위가 아니라 믿음의 나무가 보여야 한다(12-29 사용자 신고)
    func testZMemberFruitLinkOpensTheTree() {
        let app = XCUIApplication()
        app.launchArguments = Self.member + ["-startTab", "home", "-openPath", "/garden#faith-tree"]
        app.launch()
        let title = app.staticTexts["믿음의 나무"]
        XCTAssertTrue(title.waitForExistence(timeout: 30), "정원이 열리지 않았다")
        sleep(4)
        XCTAssertTrue(title.isHittable, "믿음의 나무 자리로 옮기지 않았다")
        XCTAssertLessThan(title.frame.minY, app.frame.height / 2, "나무가 화면 위쪽에 오지 않았다")
        sweep(app, "garden-tree-anchor", scrolls: 0)
    }

    /// 「도움말·설정」 합친 화면(설정 탭 자리를 「함께」가 쓰는 회원) — 설정 칸과 사용법 칸, 그리고 「함께」 탭
    func testZMemberHelpSettingsAndTogether() {
        for scale in ["normal", "xlarge"] {
            let app = XCUIApplication()
            app.launchArguments = Self.member + ["-startTab", "home", "-textScale", scale]
            app.launch()
            let help = app.buttons["home.help"]
            XCTAssertTrue(help.waitForExistence(timeout: 30), "홈 머리줄 단추가 없다")
            // 판정이 적용되면 「?」가 「도움말·설정」으로 바뀐다
            let deadline = Date().addingTimeInterval(20)
            while help.label != "도움말·설정" && Date() < deadline { usleep(300_000) }
            XCTAssertEqual(help.label, "도움말·설정", "회원 대역인데 「함께」 판정이 적용되지 않았다")
            help.tap()
            XCTAssertTrue(app.buttons["helpSettings.close"].waitForExistence(timeout: 15), "「도움말·설정」이 열리지 않았다")
            sleep(2)
            sweep(app, "member-helpsettings-settings-\(scale)", scrolls: 5)
            for _ in 0..<6 { app.swipeDown() }
            let usage = app.buttons["helpSettings.tab.help"]
            if usage.waitForExistence(timeout: 5) {
                usage.tap()
                sleep(3)
                sweep(app, "member-helpsettings-help-\(scale)", scrolls: 3)
            } else {
                XCTFail("「사용법」 칸 단추가 없다")
            }
            for _ in 0..<5 { app.swipeDown() }
            app.buttons["helpSettings.close"].tap()
            let together = app.tabBars.buttons["함께"]
            if together.waitForExistence(timeout: 10) {
                together.tap()
                sleep(5)
                // 앱은 마지막에 본 칸을 기억한다 — 앞 글자 크기 회차가 「성경 인물」로 끝났으므로 목사님 칸을 골라 놓고 잰다
                let pastor = app.buttons["together.sub.pastor"]
                if pastor.waitForExistence(timeout: 10) { pastor.tap(); sleep(1) } else { XCTFail("「목사님 칼럼」 칸이 없다") }
                sweep(app, "member-together-\(scale)", scrolls: 3)
                for _ in 0..<4 { app.swipeDown() }
                checkPastorStrip(app, scale)
                checkFigureStrip(app, scale)
            }
            app.terminate()
        }
        // 대역이 단말에 남긴 「함께」 판정을 지운다 — 손님으로 한 번 열면 앱이 스스로 지운다(뒤따르는 캡처 단계가 손님 화면을 찍는다)
        let guest = XCUIApplication()
        guest.launchArguments = ["-startTab", "home", "-onboarded", "YES"]
        guest.launch()
        sleep(8)
        guest.terminate()
    }
}
