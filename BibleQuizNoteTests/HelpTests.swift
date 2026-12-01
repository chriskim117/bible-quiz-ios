import XCTest
@testable import BibleQuizNote

/// 도움말·공지 게시판·챗봇·약관 문서
final class HelpTests: XCTestCase {
    /// GET /api/help 모양(앱 호스트는 consumptionOnly=true, cta 없음). 모르는 필드는 무시한다.
    func testHelpReplyDecodesAndAdaptsForIOS() throws {
        let json = """
        {"consumptionOnly":true,"sections":[
          {"id":"notify","icon":"🔔","title":"알림","summary":"요약","points":[
            "설정 > 알림에서 알림 받기를 켜면 돼요. 브라우저가 권한을 한 번 물어봐요.",
            "아이폰은 홈 화면에 앱으로 추가해야 알림을 받을 수 있어요.",
            "그대로인 줄"]},
          {"id":"premium","icon":"💎","title":"구독","summary":"s","points":["p"],"cta":{"label":"구독하러 가기","href":"/premium?from=help"},"extra":1}
        ],"business":[{"label":"상호","value":"성경 퀴즈 노트"},{"label":"통신판매업","value":"확인","href":"https://www.ftc.go.kr"}]}
        """
        let help = try JSONDecoder().decode(HelpReply.self, from: Data(json.utf8))
        XCTAssertEqual(help.sections.count, 2)
        XCTAssertEqual(help.business[1].href, "https://www.ftc.go.kr")
        let ios = HelpText.adapt(help)
        let notify = try XCTUnwrap(ios.sections.first { $0.id == "notify" })
        XCTAssertEqual(notify.points, ["설정 > 알림에서 알림 받기를 켜면 돼요. 처음 켤 때 iPhone 이 알림 권한을 한 번 물어봐요.", "그대로인 줄"])
        XCTAssertNil(ios.sections.first { $0.id == "premium" }?.cta, "앱 안에서 구독 결제로 가는 단추는 없다")
    }

    /// App Store 결제가 켜졌을 때만 「판매하지 않아요」를 바꾼다 — 안드로이드 helpForAltBilling 과 같은 방식(2026-12-01)
    func testPremiumSectionSaysSoldOnlyWhenAppleIapOn() {
        let notSold = "말씀 본문과 기본 퀴즈는 언제나 무료예요. \(HelpText.notSold)"
        let help = HelpReply(consumptionOnly: true, sections: [
            HelpSection(id: "premium", icon: nil, title: "구독", summary: notSold, points: ["\(HelpText.notSold) 이용권이 있는 계정으로 로그인하면 같은 혜택을 그대로 이용하실 수 있어요.", "혜택 줄"]),
            HelpSection(id: "other", icon: nil, title: "다른", summary: notSold, points: [HelpText.notSold]),
        ], business: [])
        let off = HelpText.adapt(help)
        XCTAssertEqual(off.sections[0].summary, notSold, "결제가 꺼져 있으면 서버 문장 그대로")
        let on = HelpText.adapt(help, appleIap: true)
        XCTAssertEqual(on.sections[0].summary, "말씀 본문과 기본 퀴즈는 언제나 무료예요. \(HelpText.soldInApp)")
        XCTAssertEqual(on.sections[0].points, [HelpText.soldInAppPoint, "혜택 줄"])
        XCTAssertEqual(on.sections[1].points, [HelpText.notSold], "구독 항목만 바꾼다")
    }

    func testBoardNoticesCleaned() throws {
        let json = #"{"notices":[{"id":"a","kind":"incident","title":"장애","body":"b","linkUrl":"https://evil.example","startsAt":"2026-11-20T00:00:00.000Z","endsAt":null,"state":"active"},{"id":"b","kind":"zzz","title":"","state":"ended"},{"id":"c","kind":"zzz","title":"c","linkUrl":"/help","startsAt":"2026-11-01T00:00:00.000Z","state":"weird"}]}"#
        let r = try JSONDecoder().decode(NoticeBoardReply.self, from: Data(json.utf8))
        let list = HelpText.clean(r.notices)
        XCTAssertEqual(list.map(\.id), ["a", "c"])
        XCTAssertNil(list[0].linkUrl, "앱 밖 주소로 가는 링크는 싣지 않는다")
        XCTAssertEqual(list[1].kind, "info")
        XCTAssertEqual(list[1].linkUrl, "/help")
        XCTAssertEqual(list[1].state, "ended")
    }

    func testChatReplyUsesFaqSection() throws {
        let sections = [HelpSection(id: "garden", icon: "🌱", title: "정원", summary: "요약", points: ["하나", "둘"])]
        let faq = try JSONDecoder().decode(HelpChatReply.self, from: Data(#"{"reply":"무시","sectionId":"garden","source":"faq"}"#.utf8))
        XCTAssertEqual(HelpText.replyText(faq, sections: sections), "🌱 정원\n\n요약\n\n· 하나\n· 둘")
        let off = try JSONDecoder().decode(HelpChatReply.self, from: Data(#"{"reply":"사용법만 답해요","sectionId":null,"source":"off-topic"}"#.utf8))
        XCTAssertEqual(HelpText.replyText(off, sections: sections), "사용법만 답해요")
        XCTAssertNil(HelpText.replyText(HelpChatReply(reply: "  "), sections: sections))
        let turns = (1...5).map { HelpTurn(fromUser: $0 % 2 == 1, text: "\($0)") }
        XCTAssertEqual(HelpText.lastQuestions(turns), ["1", "3", "5"])
    }

    // MARK: 약관 (Resources/native-legal.json — 안드로이드 assets 와 같은 파일)

    func testLegalSnapshotHasDocuments() throws {
        let snap = try XCTUnwrap(HelpLegal.load(), "앱 번들에 native-legal.json 이 없다")
        for doc in ["terms", "privacy", "refund-policy", "licenses", "OFL-GowunDodum.txt", "offline-help"] {
            XCTAssertNotNil(snap.documents[doc], doc)
        }
        let terms = HelpLegal.layout(try XCTUnwrap(snap.documents["terms"]))
        guard case .title(let title, _) = terms.first else { return XCTFail("첫 항목은 제목") }
        XCTAssertFalse(title.isEmpty)
    }

    func testLegalLayoutGroupsIndexAndHeadings() {
        let doc = LegalDocument(blocks: [
            LegalBlock(tag: "h1", runs: [LegalRun(text: "이용약관")]),
            LegalBlock(tag: "p", runs: [LegalRun(text: "시행일 2026-01-01")]),
            LegalBlock(tag: "anchor", id: "doc-index", runs: []),
            LegalBlock(tag: "p", runs: [LegalRun(text: "빨리 찾기")]),
            LegalBlock(tag: "p", runs: [LegalRun(text: "누르면 가요")]),
            LegalBlock(tag: "li", runs: [LegalRun(text: "1조", href: "#a1")]),
            LegalBlock(tag: "anchor", id: "a1", runs: []),
            LegalBlock(tag: "h2", runs: [LegalRun(text: "제1조")]),
            LegalBlock(tag: "a", runs: [LegalRun(text: "↑ 빨리 찾기로", href: "#doc-index")]),
            LegalBlock(tag: "p", runs: [LegalRun(text: "본문 "), LegalRun(text: "굵게", bold: true), LegalRun(text: "링크", href: "/privacy")]),
        ])
        let items = HelpLegal.layout(doc)
        XCTAssertEqual(items.count, 5)
        guard case .index(let t, let note, let chips, let anchors) = items[2] else { return XCTFail("빨리 찾기 묶음") }
        XCTAssertEqual(t, "빨리 찾기")
        XCTAssertEqual(note, "누르면 가요")
        XCTAssertEqual(chips, [LegalChip(label: "1조", href: "#a1")])
        XCTAssertEqual(anchors, ["doc-index"])
        guard case .heading(_, let back, _) = items[3] else { return XCTFail("조항 제목") }
        XCTAssertEqual(back?.navigationHref, "#doc-index")
        XCTAssertEqual(HelpLegal.position(of: "a1", in: items), 3)
        guard case .body(let body, _) = items[4] else { return XCTFail("본문") }
        let attr = HelpLegal.attributed(body, links: true)
        let link = attr.runs.compactMap { $0.link }.first
        XCTAssertEqual(link.flatMap(HelpLegal.decodeLink), "/privacy")
    }
}
