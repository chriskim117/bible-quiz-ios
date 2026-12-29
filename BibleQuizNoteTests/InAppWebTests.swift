import XCTest
@testable import BibleQuizNote

/// 앱 안 웹 화면의 순수 규칙 — 주소 판정 사례는 서버(lib/in-app.test.ts)·안드로이드와 같은 파일
final class InAppWebTests: XCTestCase {
    private let origin = URL(string: "https://play.biblequiznote.com")!

    func testSharedPathCases() throws {
        let url = try XCTUnwrap(Bundle(for: InAppWebTests.self).url(forResource: "InAppPathCases", withExtension: "json"))
        let root = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        let cases = try XCTUnwrap(root["cases"] as? [[String: Any]])
        XCTAssertGreaterThanOrEqual(cases.count, 27)
        for c in cases {
            let got = InAppRules.decide(c["path"] as! String, native: c["native"] as! Bool, web: c["web"] as! Bool)
            XCTAssertEqual(got.rawValue, c["expect"] as! String, c["name"] as! String)
        }
    }

    /// 정말 모르는 우리 주소만 웹이다 — 앱이 알던 자리와 막은 경로는 예전 그대로
    func testUnknownPathsGoToWeb() {
        for p in ["/hello", "/events/new-year?x=1", "/garden/new", "/togetherness", "/premiums"] { XCTAssertEqual(AppRoute.of(p), .web(p), p) }
        for p in ["/garden", "/garden/", "/garden?x=1", "/seasons", "/together", "/help-settings", "/gift-pass/preview", "/api/me", "/events//a", "/%zz"] {
            XCTAssertEqual(AppRoute.of(p), .tab(.garden), p)
        }
        for p in ["/", "/bible", "/stats", "/settings/x", "/account/x", "/group/kit", "/offline", "/premium"] { XCTAssertFalse(AppRoute.isWeb(p), p) }
    }

    func testPlacesFollowSwitches() {
        func web(_ path: String, web: Set<String>, off: Set<String> = []) -> Bool {
            InAppRules.place(path, together: false).isWeb(off: { off.contains($0) }, web: { web.contains($0) })
        }
        XCTAssertTrue(web("/garden", web: ["garden"]))
        XCTAssertTrue(web("/stats", web: ["garden"]), "담는 탭이 웹이면 그 안의 화면도 웹")
        XCTAssertTrue(web("/library/trial", web: ["library"]))
        XCTAssertFalse(web("/library/trial", web: ["library"], off: ["library"]), "끈 것이 이긴다")
        XCTAssertFalse(web("/ranking", web: ["garden"], off: ["ranking"]))
        XCTAssertTrue(web("/goldenbell?code=123456", web: ["goldenbell"]))
        XCTAssertFalse(web("/group", web: ["goldenbell"]))
        for p in ["/terms", "/privacy", "/refund-policy#x"] { XCTAssertTrue(web(p, web: ["legal"]), p) }
        XCTAssertFalse(web("/licenses", web: ["legal"]))
        for p in ["/", "/shorts", "/help", "/together", "/settings"] { XCTAssertFalse(web(p, web: Set(AppSwitchRules.webPaths.keys)), p) }
    }

    /// GardenDestination 이 스위치를 단 화면마다 정확한 웹 주소가 있고, 그 주소는 같은 화면으로 돌아온다
    func testGardenWebPaths() {
        let screens: [GardenPath] = [.ranking, .meadow, .decorShare(token: "ab-c"), .library(shelf: nil), .library(shelf: "a b"), .course(id: "c1"), .trial, .cert,
                                     .journey(id: nil), .journey(id: "j1"), .journal(verseId: nil), .journal(verseId: 7)]
        for s in screens {
            XCTAssertNotNil(s.switchKey.flatMap { AppSwitchRules.webPaths[$0] }, "\(s)")
            XCTAssertEqual(s.webPath.map(GardenRouter.action), .push(s), "\(s)")
        }
        XCTAssertNil(GardenPath.stats.webPath)
    }

    func testMoves() {
        func move(_ s: String, _ t: InAppRules.Target = .main, ours: Bool = true) -> InAppRules.Move {
            InAppRules.move(URL(string: s), target: t, origin: origin, ours: ours)
        }
        XCTAssertEqual(move("https://play.biblequiznote.com/a?b=1#c"), .inside("/a?b=1#c"))
        XCTAssertEqual(move("https://PLAY.biblequiznote.com:443"), .inside("/"))
        XCTAssertEqual(move("https://biblequiznote.com/a"), .browser(URL(string: "https://biblequiznote.com/a")!))
        XCTAssertEqual(move("https://play.biblequiznote.com.evil.com/"), .browser(URL(string: "https://play.biblequiznote.com.evil.com/")!))
        XCTAssertEqual(move("https://play.biblequiznote.com:8443/a"), .browser(URL(string: "https://play.biblequiznote.com:8443/a")!))
        XCTAssertEqual(move("https://example.com/", .newWindow), .browser(URL(string: "https://example.com/")!))
        for s in ["http://play.biblequiznote.com/", "javascript:alert(1)", "tel:010", "itms-apps://x", "biblequiznote://open/a", "bqinapp://other", "about:blank"] {
            XCTAssertEqual(move(s), .cancel, s)
        }
        XCTAssertEqual(move("bqinapp://close"), .close)
        XCTAssertEqual(move("bqinapp://close", ours: false), .cancel)
        XCTAssertEqual(move("bqinapp://close", .sub), .cancel)
        XCTAssertEqual(move("https://www.youtube.com/embed/x", .sub), .allow)
        XCTAssertEqual(move("kakaotalk://x", .sub), .cancel)
    }

    /// 웹(lib/in-app.ts IN_APP_UA)이 읽는 꼴 그대로
    func testUserAgentTag() {
        XCTAssertEqual(InAppRules.userAgentTag(version: "1.2.12", dark: false, scale: "normal"), "BQInApp/1 (ios; 1.2.12; light; normal)")
        for s in TextScale.allCases {
            let tag = InAppRules.userAgentTag(version: "1.2", dark: true, scale: s.rawValue)
            XCTAssertNotNil(tag.range(of: #"^BQInApp/1 \(ios; \d{1,4}(\.\d{1,4}){0,3}; (light|dark); (normal|large|xlarge)\)$"#, options: .regularExpression), tag)
        }
    }

    func testOnlyTwoCookiesGoToTheWeb() throws {
        let all = try ["bq_auth", "bq_session", "bq_group", "other"].map { n in
            try XCTUnwrap(HTTPCookie(properties: [.name: n, .value: "v-" + n, .domain: ".biblequiznote.com", .path: "/"]))
        }
        let picked = InAppRules.webCookies(from: all, origin: origin)
        XCTAssertEqual(picked.map(\.name), ["bq_auth", "bq_session"])
        XCTAssertEqual(picked.map(\.value), ["v-bq_auth", "v-bq_session"])
        for c in picked {
            XCTAssertEqual(c.domain, "play.biblequiznote.com")
            XCTAssertTrue(c.isSecure)
            XCTAssertTrue(c.isHTTPOnly)
        }
    }

    func testReportHasNoQuery() {
        let b = InAppRules.report(path: "/events/a?token=1#x", reason: "net_-1009 secret!")
        XCTAssertEqual(b["path"] as? String, "/events/a")
        XCTAssertEqual(b["message"] as? String, "ios_inapp_web_net_1009secret")
    }

    func testKoreanPathBecomesAnAddress() {
        XCTAssertEqual(InAppRules.url("/events/새해?a=1#b", origin: origin)?.absoluteString, "https://play.biblequiznote.com/events/%EC%83%88%ED%95%B4?a=1#b")
        XCTAssertEqual(InAppRules.url("/a%20b", origin: origin)?.absoluteString, "https://play.biblequiznote.com/a%20b")
    }
}
