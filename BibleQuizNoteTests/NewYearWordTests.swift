import SwiftUI
import XCTest
@testable import BibleQuizNote

/// 2027 신년 말씀 뽑기(2026-12-15) — 응답 해석·배너 상태·배경 이름·뽑은 날(KST)·뽑기 결과·모델 흐름·카드 이미지 크기.
/// 서버 계약: app/api/new-year-word/route.ts, lib/new-year-word/catalog.ts
@MainActor
final class NewYearWordTests: XCTestCase {
    /// 가짜 바깥 세상 — 시험은 한 줄씩 차례로 돌므로 잠그지 않는다
    final class Fake {
        var getReply: ApiResult = .network(message: NetworkMessages.offline)
        var postReply: ApiResult = .network(message: NetworkMessages.offline)
        var gets = 0
        var posts = 0
        let store: ScreenSnapshotStore
        var owner: String? = "owner-1"

        init() {
            let dir = FileManager.default.temporaryDirectory.appendingPathComponent("nyw-tests-\(UUID().uuidString)", isDirectory: true)
            store = ScreenSnapshotStore(directory: dir)
        }

        var deps: NewYearWordDeps {
            NewYearWordDeps(get: {
                self.gets += 1
                return self.getReply
            }, post: {
                self.posts += 1
                return self.postReply
            }, owner: { self.owner }, store: store)
        }
    }

    private func ok(_ json: String) -> ApiResult { .ok(status: 200, data: Data(json.utf8)) }

    private let wordJSON = ##"{"verseNo":6,"ref":"시편 23:1","text":"여호와는 나의 목자시니 내게 부족함이 없으리로다","background":"sky-rays","accent":"#3d5f8f","drawnAt":"2026-12-14T15:30:00.000Z"}"##

    private func state(enabled: Bool = true, loggedIn: Bool = true, premium: Bool = true, word: Bool = false) -> String {
        #"{"enabled":\#(enabled),"year":2027,"loggedIn":\#(loggedIn),"premium":\#(premium),"word":\#(word ? wordJSON : "null")}"#
    }

    private func decode(_ json: String) -> NewYearWordState? { ApiClient.decode(NewYearWordState.self, Data(json.utf8)) }

    // MARK: 응답 해석

    func testDecodesGetWithWord() throws {
        let s = try XCTUnwrap(decode(state(word: true)))
        XCTAssertTrue(s.enabled)
        XCTAssertEqual(s.year, 2027)
        XCTAssertTrue(s.loggedIn)
        XCTAssertTrue(s.premium)
        let w = try XCTUnwrap(s.word)
        XCTAssertEqual(w.verseNo, 6)
        XCTAssertEqual(w.ref, "시편 23:1")
        XCTAssertEqual(w.background, "sky-rays")
        XCTAssertEqual(w.accent, "#3d5f8f")
        XCTAssertEqual(w.drawnAt, "2026-12-14T15:30:00.000Z")
    }

    func testDecodesGetWithoutWordAndOffSwitch() throws {
        XCTAssertNil(try XCTUnwrap(decode(state(word: false))).word)
        let off = try XCTUnwrap(decode(#"{"enabled":false,"year":2027,"loggedIn":false,"premium":false,"word":null}"#))
        XCTAssertFalse(off.enabled)
    }

    func testBrokenOrPartialFieldsAreTolerated() throws {
        // enabled 가 없으면 꺼진 것 — 모르는 응답으로 배너를 세우지 않는다
        XCTAssertFalse(try XCTUnwrap(decode(#"{"loggedIn":true,"premium":true}"#)).enabled)
        // 본문이 빈 말씀은 없는 것으로
        let empty = try XCTUnwrap(decode(#"{"enabled":true,"loggedIn":true,"premium":true,"word":{"ref":"시편 23:1","text":"  "}}"#))
        XCTAssertNil(empty.word)
        // 배경·글자색·시각이 빠져도 그린다
        let bare = try XCTUnwrap(decode(#"{"enabled":true,"loggedIn":true,"premium":false,"word":{"ref":"요한복음 3:16","text":"하나님이 세상을"}}"#))
        XCTAssertEqual(bare.word?.background, "dawn-meadow")
        XCTAssertEqual(bare.word?.accent, "")
        XCTAssertEqual(bare.word?.drawnAt, "")
    }

    func testDecodesPostReply() throws {
        let r = try XCTUnwrap(ApiClient.decode(NewYearWordDrawReply.self, Data(#"{"word":\#(wordJSON),"created":true}"#.utf8)))
        XCTAssertEqual(r.word.ref, "시편 23:1")
        XCTAssertEqual(r.created, true)
    }

    // MARK: 홈 배너 상태(명세 ①)

    func testBannerStateFromGet() {
        XCTAssertEqual(NewYearWordBanner.from(nil), .hidden, "못 받았으면 배너 없음")
        XCTAssertEqual(NewYearWordBanner.from(decode(state(enabled: false, word: true))), .hidden, "꺼지면 배너 없음")
        XCTAssertEqual(NewYearWordBanner.from(decode(state(loggedIn: true, premium: true))), .draw, "A — 구독 회원·아직 안 뽑음")
        XCTAssertEqual(NewYearWordBanner.from(decode(state(loggedIn: true, premium: false))), .locked, "C — 구독 아님")
        XCTAssertEqual(NewYearWordBanner.from(decode(state(loggedIn: false, premium: false))), .locked, "C — 손님")
        // B — 뽑은 뒤. 구독이 끝나도(premium=false) 뽑은 말씀은 계속 보인다
        guard case .drawn(let w) = NewYearWordBanner.from(decode(state(premium: false, word: true))) else { return XCTFail("B 가 아니다") }
        XCTAssertEqual(w.ref, "시편 23:1")
    }

    // MARK: 배경 이름

    func testAssetNameMapsIdAndFallsBack() {
        XCTAssertEqual(NewYearWordRules.assetName(background: "dawn-meadow"), "nyw_dawn_meadow")
        XCTAssertEqual(NewYearWordRules.assetName(background: "hills-rainbow"), "nyw_hills_rainbow")
        XCTAssertEqual(NewYearWordRules.assetName(background: "sky-rays"), "nyw_sky_rays")
        XCTAssertEqual(NewYearWordRules.assetName(background: "unknown-bg"), "nyw_dawn_meadow", "모르는 id 는 dawn-meadow")
        XCTAssertEqual(NewYearWordRules.assetName(background: ""), "nyw_dawn_meadow")
        XCTAssertEqual(NewYearWordRules.assetName(background: "../etc"), "nyw_dawn_meadow")
    }

    func testAllTenBackgroundsShipInAssetCatalog() {
        XCTAssertEqual(NewYearWordRules.backgrounds.count, 10)
        XCTAssertEqual(Set(NewYearWordRules.backgrounds).count, 10)
        for id in NewYearWordRules.backgrounds {
            XCTAssertNotNil(UIImage(named: NewYearWordRules.assetName(background: id)), "에셋 없음: \(id)")
        }
        XCTAssertNotNil(UIImage(named: "BrandMark"), "카드 아래 띠의 앱 아이콘")
    }

    func testAccentHex() {
        XCTAssertEqual(NewYearWordRules.accentHex("#3d5f8f"), 0x3D5F8F)
        XCTAssertEqual(NewYearWordRules.accentHex("#A8475F"), 0xA8475F)
        XCTAssertEqual(NewYearWordRules.accentHex(""), NewYearWordRules.fallbackAccent)
        XCTAssertEqual(NewYearWordRules.accentHex("3d5f8f"), NewYearWordRules.fallbackAccent)
        XCTAssertEqual(NewYearWordRules.accentHex("#zzzzzz"), NewYearWordRules.fallbackAccent)
        XCTAssertEqual(NewYearWordRules.accentHex("#3d5f8f00"), NewYearWordRules.fallbackAccent)
    }

    // MARK: 뽑은 날(KST)

    func testDrawnLabelUsesKoreanDate() {
        // UTC 15:30 = KST 다음 날 00:30
        XCTAssertEqual(NewYearWordRules.drawnLabel("2026-12-14T15:30:00.000Z"), "2026. 12. 15. 뽑음")
        XCTAssertEqual(NewYearWordRules.drawnLabel("2026-12-14T14:59:59Z"), "2026. 12. 14. 뽑음", "소수 초 없이도 읽는다")
        XCTAssertEqual(NewYearWordRules.drawnLabel("2027-01-01T03:00:00.500Z"), "2027. 1. 1. 뽑음")
        XCTAssertNil(NewYearWordRules.drawnLabel(""))
        XCTAssertNil(NewYearWordRules.drawnLabel("어제"))
    }

    // MARK: 글

    func testKeepAllJoinsOnlyInsideWords() {
        let raw = "항상 기뻐하라"
        let kept = NewYearWordRules.keepAll(raw)
        XCTAssertEqual(kept.replacingOccurrences(of: "\u{2060}", with: ""), raw, "보이는 글자는 그대로")
        XCTAssertEqual(kept, "항\u{2060}상 기\u{2060}뻐\u{2060}하\u{2060}라")
        XCTAssertFalse(kept.contains("\u{2060} ") || kept.contains(" \u{2060}"), "띄어쓰기에서는 줄이 바뀔 수 있다")
        XCTAssertEqual(NewYearWordRules.keepAll(""), "")
        XCTAssertEqual(NewYearWordRules.keepAll("가"), "가")
    }

    func testShareText() {
        XCTAssertEqual(NewYearWordRules.shareText(ref: "시편 23:1"), "나의 2027 말씀 — 시편 23:1\n성경 퀴즈 노트에서 뽑았어요")
    }

    // MARK: 뽑기 결과

    func testDrawOutcomeFromResponses() {
        if case .word(let w, let created) = NewYearWordDrawOutcome.from(ok(#"{"word":\#(wordJSON),"created":false}"#)) {
            XCTAssertEqual(w.ref, "시편 23:1")
            XCTAssertFalse(created, "이미 뽑았으면 같은 말씀·created=false")
        } else {
            XCTFail("200 은 말씀")
        }
        XCTAssertEqual(NewYearWordDrawOutcome.from(.http(status: 401, error: ApiError(error: "로그인이 필요해요", code: "login_required"))), .login)
        XCTAssertEqual(NewYearWordDrawOutcome.from(.http(status: 403, error: ApiError(error: nil, code: "subscription_required"))), .subscribe)
        XCTAssertEqual(NewYearWordDrawOutcome.from(.http(status: 503, error: ApiError(error: nil, code: "new_year_word_off"))), .failed)
        XCTAssertEqual(NewYearWordDrawOutcome.from(.http(status: 500, error: nil)), .failed)
        XCTAssertEqual(NewYearWordDrawOutcome.from(.network(message: NetworkMessages.offline)), .failed)
        XCTAssertEqual(NewYearWordDrawOutcome.from(ok("{}")), .failed, "말씀이 없는 200 은 실패")
    }

    // MARK: 모델 흐름

    func testLoadThenDrawUpdatesBannerAndLockerAtOnce() async {
        let f = Fake()
        let m = NewYearWordModel(deps: f.deps)
        XCTAssertNil(m.state)
        XCTAssertEqual(m.banner, .hidden)
        f.getReply = ok(state())
        await m.load()
        XCTAssertEqual(m.banner, .draw)
        XCTAssertNil(m.lockerWord, "뽑기 전에는 보관함 줄 없음")
        f.postReply = ok(#"{"word":\#(wordJSON),"created":true}"#)
        let o = await m.draw()
        XCTAssertEqual(o, .word(m.state!.word!, created: true))
        guard case .drawn = m.banner else { return XCTFail("뽑은 뒤 배너는 B") }
        XCTAssertEqual(m.lockerWord?.ref, "시편 23:1")
        XCTAssertEqual(f.posts, 1)
    }

    func testFailedDrawKeepsState() async {
        let f = Fake()
        let m = NewYearWordModel(deps: f.deps)
        f.getReply = ok(state())
        await m.load()
        f.postReply = .http(status: 403, error: ApiError(error: nil, code: "subscription_required"))
        let o = await m.draw()
        XCTAssertEqual(o, .subscribe)
        XCTAssertEqual(m.banner, .draw)
    }

    func testEveryLoadAsksServerAndFirstFailureHides() async {
        let f = Fake()
        let m = NewYearWordModel(deps: f.deps)
        await m.load()
        XCTAssertEqual(m.banner, .hidden, "처음 받기가 실패하면 조용히 숨긴다")
        f.getReply = ok(state(word: true))
        await m.load()
        await m.load()
        XCTAssertEqual(f.gets, 3, "들어올 때마다 다시 묻는다(캐시하지 않는다)")
        // 이번 실행에서 받은 값이 있으면 잠깐 끊겨도 그대로
        f.getReply = .network(message: NetworkMessages.offline)
        await m.load()
        guard case .drawn = m.banner else { return XCTFail("받은 값을 지운다") }
        // 서버가 끄면 바로 숨는다
        f.getReply = ok(state(enabled: false))
        await m.load()
        XCTAssertEqual(m.banner, .hidden)
        XCTAssertNil(m.lockerWord, "꺼지면 보관함 줄도 숨긴다")
    }

    func testSnapshotIsOnlyAPlaceholderUntilServerAnswers() async {
        let f = Fake()
        let first = NewYearWordModel(deps: f.deps)
        f.getReply = ok(state(word: true))
        await first.load()
        // 다음 실행 — 지난 응답으로 자리만 잡는다(누르지 않는다)
        let next = NewYearWordModel(deps: f.deps)
        XCTAssertNil(next.state)
        XCTAssertTrue(next.isPlaceholder)
        guard case .drawn = NewYearWordBanner.from(next.shown) else { return XCTFail("지난 모습으로 자리를 잡는다") }
        XCTAssertNil(next.lockerWord, "보관함은 지난 응답으로 그리지 않는다")
        // 서버 값으로 덮는다
        f.getReply = ok(state(premium: false, word: false))
        await next.load()
        XCTAssertFalse(next.isPlaceholder)
        XCTAssertEqual(next.banner, .locked)
        // 주인이 다르면(로그아웃·다른 계정) 지난 응답을 쓰지 않는다
        f.owner = "owner-2"
        XCTAssertNil(NewYearWordModel(deps: f.deps).placeholder)
    }

    func testUserChangeRules() async {
        let f = Fake()
        let m = NewYearWordModel(deps: f.deps)
        // 첫 로그인 정보(모름 → 회원) — 같은 쿠키로 이미 묻고 있다
        XCTAssertFalse(m.userChanged("U1"))
        f.getReply = ok(state(word: true))
        await m.load()
        XCTAssertFalse(m.userChanged("U1"), "같은 사람")
        // 로그아웃 — 지난 사람 말씀을 걷고 다시 묻는다
        XCTAssertTrue(m.userChanged(nil))
        XCTAssertNil(m.state)
        XCTAssertEqual(m.banner, .hidden)
        f.getReply = ok(state(loggedIn: false, premium: false))
        await m.load()
        XCTAssertEqual(m.banner, .locked)
        // 손님 → 로그인: 받은 값이 손님 것이라 다시 묻는다
        XCTAssertTrue(m.userChanged("U2"))
        // 다른 계정으로
        XCTAssertTrue(m.userChanged("U3"))
        XCTAssertNil(m.state)
    }

    func testUnknownThenGuestAnswerThenLoginAsksAgain() async {
        let f = Fake()
        let m = NewYearWordModel(deps: f.deps)
        f.getReply = ok(state(loggedIn: false, premium: false))
        await m.load()
        XCTAssertTrue(m.userChanged("U1"), "손님 응답을 받은 뒤 로그인했으면 다시 묻는다")
    }

    // MARK: 카드 이미지

    func testRenderedImageIs1080x1920() throws {
        let w = NewYearWord(verseNo: 43, ref: "데살로니가전서 5:16", text: "항상 기뻐하라", background: "snow-dawn", accent: "#a8475f",
                            drawnAt: "2026-12-15T00:00:00Z")
        let image = try XCTUnwrap(NewYearWordImage.render(w))
        let cg = try XCTUnwrap(image.cgImage)
        XCTAssertEqual(cg.width, 1080)
        XCTAssertEqual(cg.height, 1920)
    }

    func testLongestVerseRendersToo() throws {
        // 서버 목록은 99자 이하 — 가장 긴 축의 본문으로도 그림이 나온다
        let text = String(repeating: "여호와는 나의 목자시니 ", count: 8)
        let w = NewYearWord(verseNo: 1, ref: "예레미야애가 3:23", text: text, background: "x", accent: "bad", drawnAt: "")
        XCTAssertNotNil(NewYearWordImage.render(w))
    }
}
