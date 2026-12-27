import Foundation

#if DEBUG
/// 화면 시험 전용 대역(2026-12-26) — 실행 인자 `-uiFixture member` 로 「로그인했고 이용권은 없는 회원」의 화면을 그린다.
/// CI 는 손님으로만 돌아서 회원에게만 보이는 갈래(꾸미기 잠금 카드·「도움말·설정」 합친 화면)를 한 번도 그려 보지 못했고,
/// 초장 화면이 좌우로 넘치는 결함이 한 달 동안 출시돼 있었다. 여기 적힌 GET 만 가짜로 답하고 나머지는 실제 서버(손님)로 간다.
/// 출시 빌드에는 없다(#if DEBUG).
enum UIFixture {
    static let kind: String? = UserDefaults.standard.string(forKey: "uiFixture")

    static func get(_ path: String) -> Data? {
        guard kind == "member" else { return nil }
        let bare = path.split(separator: "?", maxSplits: 1, omittingEmptySubsequences: false).first.map(String.init) ?? path
        let query = path.split(separator: "?", maxSplits: 1, omittingEmptySubsequences: false).dropFirst().first.map(String.init) ?? ""
        let json: String?
        switch bare {
        case "/api/auth/me":
            json = #"{"user":{"nickname":"기쁜 미리암","nicknameLocked":true,"userCode":"UIFIXTURE","plan":"free","providers":{"kakao":true}},"providers":{"kakao":true,"google":true,"apple":true}}"#
        case "/api/me/previews":
            json = #"{"together":true}"#
        case "/api/meadow":
            json = #"{"loggedIn":true,"userCode":"UIFIXTURE","premium":false,"flock":{"sheep":0,"lambs":0,"flock":[]},"stage":{"label":"첫 양을 기다려요","next":{"label":"첫 양이 왔어요","remaining":1}}}"#
        case "/api/meadow/decor":
            let place = query.split(separator: "&").first { $0.hasPrefix("place=") }.map { String($0.dropFirst(6)) } ?? "garden"
            // 꾸미기는 누구나 무료다(2026-12-26) — 사는 목록이 회원 화면의 기본 모양이라 살 수 있는 것·모자란 것·놓은 것을 함께 준다
            json = #"{"premium":true,"pro":true,"balance":1250,"max":40,"place":"PLACE","items":[{"id":"grass","label":"풀 포기","cost":100,"file":"grass.png","fallback":"🌿","size":9,"hint":"초장에 가장 먼저 자라는 것"},{"id":"flower","label":"들꽃","cost":200,"file":"flower.png","fallback":"🌼","size":8,"hint":"솔로몬의 영광보다 고운 백합화"},{"id":"olive","label":"감람나무","cost":3000,"file":"olive.png","fallback":"🌳","size":20,"hint":"하나님의 집에 있는 푸른 감람나무"}],"placed":[{"id":"d1","itemId":"grass","x":30,"y":70},{"id":"d2","itemId":"flower","x":62,"y":78}]}"#
                .replacingOccurrences(of: "PLACE", with: place)
        case "/api/garden/summary":
            // 심은 말씀이 있는 정원 — 「단계별로 보기」·내 정원·복습 줄은 심은 말씀이 있어야 그려진다(12-26: 빈 정원만 찍혀 이 카드들이 검수에서 빠져 있었다)
            json = #"""
            {"now":"2026-12-26T03:00:00.000Z","loggedIn":true,"premium":false,"guestRetentionDays":90,
             "planted":[{"id":"p1","verseId":1,"stage":0,"nextReviewAt":"2026-12-25T00:00:00.000Z","reference":"창세기 1:1","short":"창 1:1","text":"태초에 하나님이 천지를 창조하시니라"},
                        {"id":"p2","verseId":2,"stage":0,"nextReviewAt":"2026-12-25T00:00:00.000Z","reference":"데살로니가전서 5:16","short":"살전 5:16","text":"항상 기뻐하라"},
                        {"id":"p3","verseId":3,"stage":0,"nextReviewAt":"2026-12-28T00:00:00.000Z","reference":"고린도전서 13:13","short":"고전 13:13","text":"그런즉 믿음, 소망, 사랑, 이 세 가지는 항상 있을 것인데 그 중의 제일은 사랑이라"},
                        {"id":"p4","verseId":4,"stage":1,"nextReviewAt":"2026-12-28T00:00:00.000Z","reference":"여호수아 9:16","short":"수 9:16","text":"그들과 조약을 맺은 후 사흘이 지나서야"},
                        {"id":"p5","verseId":5,"stage":2,"nextReviewAt":"2026-12-29T00:00:00.000Z","reference":"시편 23:1","short":"시 23:1","text":"여호와는 나의 목자시니 내게 부족함이 없으리로다"},
                        {"id":"p6","verseId":6,"stage":3,"nextReviewAt":"2026-12-30T00:00:00.000Z","reference":"요한복음 3:16","short":"요 3:16","text":"하나님이 세상을 이처럼 사랑하사 독생자를 주셨으니"}],
             "dueIds":["p1","p2"],"nextReviewAt":"2026-12-28T00:00:00.000Z","stageCounts":[3,1,1,1,0],
             "growthPolicy":{"id":"native-seven-day-v1","minimumFruitDays":7,"milestoneDays":[0,1,3,5,7],"reviewIntervalDays":[1,2,2,2,30]}}
            """#
        default:
            json = nil
        }
        return json?.data(using: .utf8)
    }

    /// POST 대역 — 출제(/api/quiz) 하나만. 「소리로 듣기」의 가장 넓은 꼴(구독 회원이 이미 들은 문제 — 「다시 듣기」 단추 + 절반 안내 상자)은
    /// 달란트가 모이는 회원에게만 그려져, 손님으로 도는 CI 는 한 번도 그려 보지 못한다(12-26 관문 ④).
    /// 가짜 문제라 제출하면 실제 서버가 404 를 준다 — 화면 폭 순회는 제출하지 않는다.
    static func post(_ path: String) -> Data? {
        guard kind == "member", path == "/api/quiz" else { return nil }
        return #"""
        {"attemptId":"ui-fixture-attempt","reference":{"bookId":1,"bookName":"창세기","abbrev":"창","chapter":1,"verse":1},
         "maskedText":"태초에 ____ 천지를 창조하시니라","blanks":[{"index":1,"suffix":""}],
         "choices":[["아브라함이","다윗이","모세가","하나님이"]],"todayCount":1,
         "listen":{"used":true,"half":true,"full":10,"reduced":5}}
        """#.data(using: .utf8)
    }
}
#endif
