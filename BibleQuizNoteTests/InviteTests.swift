import XCTest
@testable import BibleQuizNote

/// 초대 링크·말씀 선물 — 유니버설 링크 해석과 응답 디코딩(계약 group-invite.json·gift.json).
final class InviteTests: XCTestCase {
    func testParsesInviteLinks() {
        XCTAssertEqual(InviteLink.parse(URL(string: "https://play.biblequiznote.com/join/ab12cd")!), .join("ab12cd"))
        XCTAssertEqual(InviteLink.parse(URL(string: "https://biblequiznote.com/join/ab12cd/")!), .join("ab12cd"))
        XCTAssertEqual(InviteLink.parse(URL(string: "https://biblequiznote.com/group?join=ab12cd")!), .joinNow("ab12cd"))
        XCTAssertEqual(InviteLink.parse(URL(string: "https://biblequiznote.com/group?g=cmgroup0001aa")!), .pick("cmgroup0001aa"))
        XCTAssertEqual(InviteLink.parse(URL(string: "https://biblequiznote.com/group")!), .group)
        XCTAssertEqual(InviteLink.parse(URL(string: "https://biblequiznote.com/group/meeting")!), .meeting)
        XCTAssertEqual(InviteLink.parse(URL(string: "https://biblequiznote.com/goldenbell?code=123456")!), .goldenbell("123456"))
        XCTAssertEqual(InviteLink.parse(URL(string: "https://biblequiznote.com/goldenbell?code=12")!), .goldenbell(nil))
        XCTAssertEqual(InviteLink.parse(URL(string: "https://biblequiznote.com/gift/abc123?ref=XY12")!), .gift("abc123", ref: "XY12"))
        XCTAssertNil(InviteLink.parse(URL(string: "https://evil.example.com/join/ab12cd")!))
        XCTAssertNil(InviteLink.parse(URL(string: "https://biblequiznote.com/pricing")!))
        XCTAssertNil(InviteLink.parse(URL(string: "com.biblequiznote.app://auth?code=x")!))
    }

    @MainActor
    func testHandleInviteURLPutsLinkInMailbox() {
        InviteLinks.shared.pending = nil
        XCTAssertTrue(handleInviteURL(URL(string: "https://biblequiznote.com/join/ab12cd")!))
        XCTAssertEqual(InviteLinks.shared.pending, .join("ab12cd"))
        XCTAssertFalse(handleInviteURL(URL(string: "https://biblequiznote.com/bible/1/1")!))
        InviteLinks.shared.pending = nil
    }

    func testCodeShapes() {
        XCTAssertTrue(InviteText.validJoin("ab12"))
        XCTAssertFalse(InviteText.validJoin("AB12"))
        XCTAssertFalse(InviteText.validJoin("ab1"))
        XCTAssertTrue(InviteText.validGift("abc123"))
        XCTAssertFalse(InviteText.validGift("abc12"))
    }

    func testPreviewDecodesAndTexts() throws {
        let p = try JSONDecoder().decode(InvitePreview.self, from: #"{"name":"청년부 3조","leaderNickname":"목자","members":3,"maxMembers":8,"left":5,"full":false,"expired":false,"ttlDays":7}"#.data(using: .utf8)!)
        XCTAssertEqual(InviteText.badge(p), "5자리 남음")
        XCTAssertEqual(InviteText.action(p), "참여하기")
        var full = p
        full.full = true
        XCTAssertEqual(InviteText.badge(full), "자리가 찼어요")
        XCTAssertEqual(InviteText.action(full), "모임 보러 가기")
        XCTAssertEqual(InviteText.expired(p), "이 초대 링크는 만료됐어요 (링크는 7일 동안 열려 있어요).\n리더에게 새 링크를 받아주세요.")
    }

    func testGiftDecodes() throws {
        let g = try JSONDecoder().decode(InviteGiftCard.self, from: #"{"senderName":"하늘","message":null,"fruitSeal":true,"verseId":45318,"verseText":"하나님이 세상을 이처럼 사랑하사","reference":"요한복음 3:16"}"#.data(using: .utf8)!)
        XCTAssertEqual(g.verseId, 45318)
        XCTAssertEqual(g.fruitSeal, true)
        XCTAssertNil(g.message)
    }
}
