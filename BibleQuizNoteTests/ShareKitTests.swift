import XCTest
@testable import BibleQuizNote

/// 유입 두 줄기 — 안드로이드 ShareKitTest·KakaoLinkInTest 의 사례(키 없으면 기기 공유만·카카오 카드·실행 값 인코딩·kakaolink 허용·인스타 붙여넣기·스토리 카드 경로)
final class ShareKitTests: XCTestCase {
    private let origin = "https://play.biblequiznote.com"
    private var hosts: Set<String> { ShareKit.allowedHosts(origin: URL(string: origin)!) }

    func testNoKeysMeansTheDeviceShareSheetOnly() {
        XCTAssertEqual(ShareKit.channels(kakaoKey: "", kakaoTalkReady: true, metaAppId: "", instagramReady: true, hasStory: true), [.system])
        XCTAssertEqual(ShareKit.channels(kakaoKey: "  ", kakaoTalkReady: true, metaAppId: "abc", instagramReady: true, hasStory: true), [.system], "모양이 틀린 메타 ID 도 꺼짐")
        XCTAssertEqual(ShareKit.channels(kakaoKey: "k1", kakaoTalkReady: false, metaAppId: "123456", instagramReady: false, hasStory: true), [.system], "앱이 없으면")
        XCTAssertEqual(ShareKit.channels(kakaoKey: "k1", kakaoTalkReady: true, metaAppId: "123456", instagramReady: true, hasStory: false), [.kakao, .system], "스토리 카드가 없는 공유")
        XCTAssertEqual(ShareKit.channels(kakaoKey: "k1", kakaoTalkReady: true, metaAppId: "123456", instagramReady: true, hasStory: true), [.kakao, .instagramStory, .system])
        // 이 빌드(CI·기본)는 키가 비어 있다 — 모든 공유 지점이 지금 그대로의 기기 공유 시트다
        XCTAssertEqual(BqShareConfig.kakaoKey, "")
        XCTAssertEqual(BqShareConfig.metaAppId, "")
        XCTAssertEqual(ShareKit.buildValue("$(KAKAO_NATIVE_APP_KEY)"), "", "치환 안 된 값은 빈 값")
        XCTAssertEqual(ShareKit.buildValue(" abc "), "abc")
        XCTAssertEqual(ShareKit.buildValue(nil), "")
    }

    func testAppPathOnlyForOurHttpsAddresses() {
        XCTAssertEqual(ShareKit.appPath("https://play.biblequiznote.com/join/ab12", allowedHosts: hosts), "/join/ab12")
        XCTAssertEqual(ShareKit.appPath("https://biblequiznote.com/gift/x9?ref=AB", allowedHosts: hosts), "/gift/x9?ref=AB")
        XCTAssertEqual(ShareKit.appPath("https://biblequiznote.com", allowedHosts: hosts), "/")
        XCTAssertNil(ShareKit.appPath("http://biblequiznote.com/join/ab12", allowedHosts: hosts))
        XCTAssertNil(ShareKit.appPath("https://evil.example/join/ab12", allowedHosts: hosts))
        XCTAssertNil(ShareKit.appPath("https://u@biblequiznote.com/join/ab12", allowedHosts: hosts))
        XCTAssertNil(ShareKit.appPath("https://biblequiznote.com/join/ab12#x", allowedHosts: hosts))
    }

    func testKakaoCardHasTwoButtonsAndTheExecValueIsEncodedOnce() throws {
        let req = BqShareRequest.goldenbell(code: "AB12", link: "https://biblequiznote.com/goldenbell?code=AB12", origin: origin)
        let spec = ShareKit.kakaoSpec(req, allowedHosts: hosts)
        XCTAssertEqual(spec.title, "말씀 골든벨에 초대해요")
        XCTAssertEqual(spec.description, "참여 코드 AB12\n" + ShareKit.kakaoInstallNote)
        XCTAssertEqual(spec.imageUrl, origin + "/icons/app-icon-512.png")
        XCTAssertEqual(spec.webUrl, "https://biblequiznote.com/goldenbell?code=AB12")
        XCTAssertEqual(spec.buttons.map(\.label), ["앱에서 열기", "웹에서 보기"])
        let exec = try XCTUnwrap(spec.buttons[0].execParams)
        XCTAssertNil(spec.buttons[0].webUrl)
        // iOS SDK 는 값을 스스로 인코딩한다 — 우리는 날것을 넘긴다
        XCTAssertEqual(exec, ["path": "/goldenbell?code=AB12"])
        XCTAssertEqual(spec.buttons[1].webUrl, req.url)
        XCTAssertNil(spec.buttons[1].execParams)

        // SDK 가 이어 붙인 실행 값을 앱이 받아 한 번 풀면 원래 경로다(두 번 인코딩되지 않는다)
        let query = ShareKit.sdkQuery(exec)
        XCTAssertEqual(query, "path=/goldenbell?code%3DAB12")
        XCTAssertFalse(query.contains("%25"), "두 번 인코딩 없음")
        let back = KakaoLinkIn.path(from: URL(string: "kakaok1://kakaolink?\(query)")!, appKey: "k1")
        XCTAssertEqual(back, "/goldenbell?code=AB12")
        // 안드로이드가 보낸 카드(미리 한 번 인코딩, SDK 는 그대로)도 같은 경로로 받는다
        XCTAssertEqual(KakaoLinkIn.path(from: URL(string: "kakaok1://kakaolink?path=%2Fgift%2Fx9%3Fref%3DAB")!, appKey: "k1"), "/gift/x9?ref=AB")

        // 우리 주소가 아니면 「앱에서 열기」를 빼고, 설치 안내도 붙이지 않는다
        var other = req
        other.url = "https://evil.example/x"
        let s2 = ShareKit.kakaoSpec(other, allowedHosts: hosts)
        XCTAssertEqual(s2.buttons.map(\.label), ["웹에서 보기"])
        XCTAssertEqual(s2.description, "참여 코드 AB12")
    }

    func testEveryShareKeepsTheOldDeviceShareValue() {
        let u = URL(string: "https://biblequiznote.com/gift/x9")!
        XCTAssertEqual(BqShareRequest.verseGift(url: u, origin: origin).item, .url(u))
        XCTAssertEqual(BqShareRequest.groupInvite(name: "새벽반", url: "https://p/join/ab12", origin: origin).item, .text("새벽반에 초대합니다\nhttps://p/join/ab12"))
        XCTAssertEqual(BqShareRequest.relayInvite(url: "https://p/join/ab12", origin: origin).item, .text("한 절만 맡아줄래요? 함께 외우고 있어요\nhttps://p/join/ab12"))
        XCTAssertEqual(BqShareRequest.goldenbell(code: "AB12", link: "L", origin: origin).item, .text("말씀 골든벨에 초대해요\n참여 코드 AB12\nL"))
        let d = BqShareRequest.decor(url: u, token: "t", origin: origin)
        XCTAssertEqual(d.message, "내가 꾸민 정원 구경하러 와요!")
        XCTAssertEqual(d.imageUrl, origin + "/api/decor-shares/t/image")
        XCTAssertEqual(BqShareRequest.meadowInvite(code: "C1", url: "U", message: "M", origin: origin).story, .invite("C1"))
        let item = ShortsItem(verseId: 45318, bookId: 23, chapter: 9, verse: 6, ref: "이사야 9:6", text: "본문")
        // 말씀 순환 3-1: 장 단위 웹 성경 대신 그 구절 + 내 회원 코드의 짧은 주소(45318 = 36진수 yyu)
        let s = BqShareRequest.shorts(item, origin: origin, userCode: "MD8CUBU8")
        XCTAssertEqual(s.item, .text("이사야 9:6 — 성경 퀴즈 노트\n\(origin)/v/yyu-MD8CUBU8"))
        XCTAssertEqual(s.url, "\(origin)/v/yyu-MD8CUBU8")
        XCTAssertEqual(BqShareRequest.shorts(item, origin: origin).url, "\(origin)/v/yyu", "손님은 초대 코드 없이")
        XCTAssertEqual(s.imageUrl, "\(origin)/api/shorts/story-card?verseId=45318&format=feed")
        XCTAssertEqual(s.story, .verse(45318))
        XCTAssertEqual(ShareKit.kakaoSpec(s, allowedHosts: hosts).buttons[0].execParams, ["path": "/v/yyu-MD8CUBU8"])
        XCTAssertEqual(KakaoLinkIn.sharedPath("/v/yyu-MD8CUBU8"), "/v/yyu-MD8CUBU8", "앱에서 열기로 받은 짧은 주소")
        XCTAssertNil(KakaoLinkIn.sharedPath("/v/!!"))
        // 12-18 검수: 안드로이드 허용 목록과 맞춤 — 영상 쇼츠·공유된 구절
        XCTAssertEqual(KakaoLinkIn.sharedPath("/shorts?video=v-abc&ref=AB12CD34"), "/shorts?video=v-abc&ref=AB12CD34")
        XCTAssertEqual(KakaoLinkIn.sharedPath("/?verse=45318"), "/?verse=45318")
        XCTAssertNil(KakaoLinkIn.sharedPath("/?verse="), "빈 구절은 홈이라 열 것이 없다")
    }

    func testKakaoLinkInOpensOnlySharedScreens() {
        func open(_ p: String, key: String = "k1") -> String? {
            var c = URLComponents(string: "kakao\(key)://kakaolink")!
            c.queryItems = [URLQueryItem(name: "path", value: p)]
            return KakaoLinkIn.path(from: c.url!, appKey: "k1")
        }
        for ok in ["/join/ab12", "/gift/x9?ref=AB", "/decor-share/" + String(repeating: "a1", count: 24),
                   "/goldenbell?code=AB12", "/?ref=CODE", "/bible", "/bible/23", "/bible/23/9?s=shorts", "/group", "/group?join=ab12"] {
            XCTAssertEqual(open(ok), ok, ok)
        }
        for bad in ["/", "/?ref=", "/settings", "/account", "/login?next=/x", "//evil.example", "/\\evil", "https://x/join/ab",
                    "/gift-pass/preview", "/gift-pass/ABCD-1234?ref=Z", "/decor-share/short", "/bible/1/2/3", "join/ab12", "/join/" + String(repeating: "a", count: 40),
                    "/" + String(repeating: "x", count: 301)] {
            XCTAssertNil(open(bad), bad)
        }
        XCTAssertNil(open("/join/ab12", key: "other"), "다른 앱 키")
        XCTAssertNil(KakaoLinkIn.path(from: URL(string: "kakao://kakaolink?path=/join/ab12")!, appKey: ""), "키가 비면 받지 않는다")
        XCTAssertNil(KakaoLinkIn.path(from: URL(string: "kakaok1://other?path=/join/ab12")!, appKey: "k1"))
        XCTAssertTrue(KakaoLinkIn.isKakaoLink(URL(string: "KAKAOK1://kakaolink")!, appKey: "k1"))
    }

    func testInstagramPasteboardAndUrl() throws {
        let u = try XCTUnwrap(ShareKit.instagramURL(metaAppId: "1234567890"))
        XCTAssertEqual(u.absoluteString, "instagram-stories://share?source_application=1234567890")
        XCTAssertNil(ShareKit.instagramURL(metaAppId: ""))
        XCTAssertNil(ShareKit.instagramURL(metaAppId: "12a45"))
        XCTAssertNil(ShareKit.instagramURL(metaAppId: "1234"))
        let png = Data([0x89, 0x50, 0x4E, 0x47])
        let items = ShareKit.instagramPasteboardItems(png: png)
        XCTAssertEqual(items.count, 1)
        XCTAssertEqual(items[0].keys.sorted(), ["com.instagram.sharedSticker.backgroundImage"])
        XCTAssertEqual(items[0]["com.instagram.sharedSticker.backgroundImage"] as? Data, png)
        XCTAssertEqual(ShareKit.pasteboardLifetime, 300, "5분 만료")
        XCTAssertEqual(ShareKit.stickerUrl(shortUrl: "https://biblequiznote.com/v/ab12", fallback: "F"), "https://biblequiznote.com/v/ab12")
        XCTAssertEqual(ShareKit.stickerUrl(shortUrl: "http://biblequiznote.com/v/ab12", fallback: "F"), "F", "https 일 때만")
        XCTAssertEqual(ShareKit.stickerUrl(shortUrl: nil, fallback: "F"), "F")
        XCTAssertEqual(ShareKit.stickerUrl(shortUrl: "https://u@x.com/v", fallback: "F"), "F")
        XCTAssertEqual(ShareKit.linkStickerTip, "스토리에서 링크 스티커로 이 주소를 붙이면 친구가 바로 들어와요")
    }

    func testStoryCardPaths() {
        XCTAssertEqual(ShareKit.storyCardPath(.verse(45318)), "/api/shorts/story-card?verseId=45318")
        XCTAssertNil(ShareKit.storyCardPath(.verse(0)))
        XCTAssertEqual(ShareKit.storyCardPath(.invite("MD8CUBU8")), "/api/shorts/story-card?kind=invite&code=MD8CUBU8")
        XCTAssertNil(ShareKit.storyCardPath(.invite("a b")))
        XCTAssertNil(ShareKit.storyCardPath(.invite("../x")))
        XCTAssertEqual(ShareKit.storyCardPath(.member, memberCode: "AB12"), "/api/shorts/story-card?kind=invite&code=AB12")
        XCTAssertNil(ShareKit.storyCardPath(.member, memberCode: nil), "손님은 회원 코드가 없다 — 스토리를 못 만든다")
    }
}
