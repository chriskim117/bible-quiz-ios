import Foundation

#if DEBUG
/// 화면 시험 전용 대역(2026-12-26) — 실행 인자 `-uiFixture member` 로 「로그인했고 이용권은 없는 회원」의 화면을 그린다.
/// CI 는 손님으로만 돌아서 회원에게만 보이는 갈래(꾸미기 잠금 카드·「도움말·설정」 합친 화면)를 한 번도 그려 보지 못했고,
/// 초장 화면이 좌우로 넘치는 결함이 한 달 동안 출시돼 있었다. 여기 적힌 GET 만 가짜로 답하고 나머지는 실제 서버(손님)로 간다.
/// 출시 빌드에는 없다(#if DEBUG).
enum UIFixture {
    static let kind: String? = UserDefaults.standard.string(forKey: "uiFixture")

    private static func switchRow(_ key: String) -> String {
        "{\"key\":\"\(key)\",\"platform\":\"ios\",\"minVersion\":null,\"maxVersion\":null,\"message\":null}"
    }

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
        case "/api/app-switches":
            // 운영 스위치(12-29) — `-uiFixtureSwitches off` 면 끌 수 있는 것을 모두 끈 목록, 아니면 끈 것 없음
            // `inside` 면 화면은 두고 화면 안의 기능 여덟만 끈다
            let inside = ["narration", "bgm", "groupPosts", "cardShare", "decorShare", "signupNudge", "pushPrime", "reviewPrompt"]
            let screens = ["shorts", "goldenbell", "group", "together", "garden", "bible", "ranking", "meadow", "cert", "journey", "journal", "library", "seasons", "newYearWord", "quizListen"]
            let mode = UserDefaults.standard.string(forKey: "uiFixtureSwitches")
            let keys = mode == "off" ? screens + inside : mode == "inside" ? inside : []
            // `-uiFixtureSwitches web` 이면 정원만 「웹으로」 돌린 목록
            let web = UserDefaults.standard.string(forKey: "uiFixtureSwitches") == "web" ? ["garden"] : []
            json = "{\"rules\":[" + keys.map(switchRow).joined(separator: ",") + "],\"web\":[" + web.map(switchRow).joined(separator: ",") + "]}"
        case "/api/app-home":
            // 서버가 정하는 홈 카드(12-29) — `-uiFixtureHome cards` 면 세 모양과 메뉴 한 줄, 아니면 빈 목록(앱에 든 순서 그대로)
            json = UserDefaults.standard.string(forKey: "uiFixtureHome") != "cards" ? #"{"items":[]}"# : #"""
            {"items":[{"id":"image","slot":"home","kind":"image","audience":"all","rollout":100,"title":"새해 말씀 달력을 함께 채워요","body":"하루 한 구절씩 열두 달을 걸어가요. 언제 시작해도 괜찮아요.","imageUrl":"/kick/library.webp","path":"/hello"},
                      {"id":"shorts","slot":"home","kind":"builtin","audience":"all","rollout":100,"builtin":"shorts","hidden":false},
                      {"id":"row","slot":"home","kind":"row","audience":"member","rollout":100,"title":"교회 단체 골든벨을 준비하고 계신가요? 무료로 열 수 있어요","path":"/hello"},
                      {"id":"journey","slot":"home","kind":"builtin","audience":"all","rollout":100,"builtin":"journey","hidden":false},
                      {"id":"icon","slot":"home","kind":"icon","audience":"all","rollout":100,"title":"이번 주 함께 읽는 말씀","body":"모임이 없어도 함께 읽을 수 있어요.","path":"/hello"},
                      {"id":"menu","slot":"menu","kind":"row","audience":"member","rollout":100,"title":"새 소식","path":"/hello"}]}
            """#
        case "/api/app-copy":
            json = #"{"copy":{},"numbers":{"freeDailyQuiz":10}}"#
        case "/api/group":
            // 모임 화면(12-30) — 게시판 알림 한 줄·인원·긴 닉네임과 「리더」 배지는 모임이 있어야 그려진다. 이번 주 모임·게시판 글은 실제 서버(손님)로 간다
            json = #"{"role":"leader","loggedIn":true,"groups":[{"id":"uig1","name":"화요 말씀 나눔","role":"leader"},{"id":"uig2","name":"청년부 새벽을 깨우는 3조","role":"member"}],"groupLimit":3,"selectedGroupId":"uig1","group":{"id":"uig1","name":"화요 말씀 나눔","inviteCode":"uifixture","maxMembers":8,"capacity":8,"memberCount":3,"boardPush":{"news":true,"board":true,"prayer":true,"discussion":false,"reply":true},"members":[{"id":"m1","nickname":"토리"},{"id":"m2","nickname":"오래 참고 기다리는 요셉"}],"forest":[{"nickname":"기쁜 미리암","role":"leader","isMe":true,"totalPlanted":6,"fruits":1,"monthActiveVerses":4,"monthDawnDays":2},{"nickname":"토리","role":"member","isMe":false,"growing":true},{"nickname":"오래 참고 기다리는 요셉","role":"member","isMe":false,"growing":true}],"progress":{"goalLabel":"요한복음 3장","done":1,"total":3,"rows":[{"nickname":"기쁜 미리암","role":"leader","isMe":true,"goalVerses":5,"quietDays":0},{"nickname":"토리","role":"member","isMe":false,"goalVerses":0,"quietDays":1},{"nickname":"오래 참고 기다리는 요셉","role":"member","isMe":false,"goalVerses":0,"quietDays":4}]},"goldenbell":[]}}"#
        case "/api/together/columns":
            // 목사님 줄(12-30) — 다섯 명이라 한 화면을 넘어 화살표가 뜬다. 이름·교회는 지어낸 것이다
            json = #"{"authors":[{"id":"tg_ps-1","kind":"pastor","name":"가온","church":"시험교회"},{"id":"tg_ps-2","kind":"pastor","name":"나래","church":"들꽃교회"},{"id":"tg_ps-3","kind":"pastor","name":"다솜","church":"새벽이슬교회"},{"id":"tg_ps-4","kind":"pastor","name":"라온","church":"푸른초장교회"},{"id":"tg_ps-5","kind":"pastor","name":"마루","church":"샘물교회"}],"columns":[],"popular":[],"quota":null}"#
        case "/api/together/figures":
            // 성경 인물 줄(12-28) — 열 명이라 한 화면을 넘는다. 「함께」 API 는 손님에게 404 라 대역 없이는 CI 가 이 줄을 그려 보지 못한다
            json = #"{"figures":[{"id":"tg_fig-david","name":"다윗","kind":"figure","tagline":"구약 · 이스라엘의 왕","motto":"양을 치던 막내에서 왕이 된 사람. 넘어졌을 때에도 하나님께 돌아온 예배자.","photoUrl":"https://biblequiznote.com/together/faces/david.webp","keyVerseRef":"사무엘상 16:7","storyCount":50},{"id":"tg_fig-paul","name":"바울","kind":"figure","tagline":"신약 · 이방인의 사도","motto":"교회를 박해하던 사람이 복음을 들고 땅끝으로 달려간 전도자.","photoUrl":"https://biblequiznote.com/together/faces/paul.webp","keyVerseRef":"빌립보서 4:13","storyCount":50},{"id":"tg_fig-peter","name":"베드로","kind":"figure","tagline":"신약 · 열두 제자","motto":"갈릴리의 어부. 넘어지고 또 넘어졌지만 끝내 반석이 된 제자.","photoUrl":"https://biblequiznote.com/together/faces/peter.webp","keyVerseRef":"누가복음 5:5","storyCount":50},{"id":"tg_fig-moses","name":"모세","kind":"figure","tagline":"구약 · 출애굽의 지도자","motto":"말이 느리다며 물러서던 목자가 백성을 이끌고 바다를 건넌 지도자.","photoUrl":"https://biblequiznote.com/together/faces/moses.webp","keyVerseRef":"출애굽기 14:13","storyCount":50},{"id":"tg_fig-esther","name":"에스더","kind":"figure","tagline":"구약 · 페르시아의 왕후","motto":"고아로 자란 소녀가 왕후가 되어, 목숨을 걸고 민족을 구한 사람.","photoUrl":"https://biblequiznote.com/together/faces/esther.webp","keyVerseRef":"에스더 4:16","storyCount":50},{"id":"tg_fig-ruth","name":"룻","kind":"figure","tagline":"구약 · 모압 여인","motto":"시어머니 곁을 떠나지 않은 며느리. 다윗 왕의 증조할머니가 된 이방 여인.","photoUrl":"https://biblequiznote.com/together/faces/ruth.webp","keyVerseRef":"룻기 1:16","storyCount":50},{"id":"tg_fig-abraham","name":"아브라함","kind":"figure","tagline":"구약 · 믿음의 조상","motto":"갈 바를 알지 못하고 길을 떠난 사람. 오래 기다린 끝에 약속의 아들을 안은 믿음의 조상.","photoUrl":"https://biblequiznote.com/together/faces/abraham.webp","keyVerseRef":"창세기 12:1","storyCount":50},{"id":"tg_fig-joseph","name":"요셉","kind":"figure","tagline":"구약 · 애굽의 총리","motto":"구덩이와 감옥을 지나 총리가 된 꿈꾸는 사람. 자기를 판 형들을 용서한 동생.","photoUrl":"https://biblequiznote.com/together/faces/joseph.webp","keyVerseRef":"창세기 50:20","storyCount":50},{"id":"tg_fig-daniel","name":"다니엘","kind":"figure","tagline":"구약 · 바벨론의 포로","motto":"낯선 나라 궁정에서도 하루 세 번 창을 열고 기도한 사람. 사자 굴에서도 지켜진 믿음.","photoUrl":"https://biblequiznote.com/together/faces/daniel.webp","keyVerseRef":"다니엘 6:10","storyCount":50},{"id":"tg_fig-elijah","name":"엘리야","kind":"figure","tagline":"구약 · 불의 선지자","motto":"갈멜산에서 불을 구한 선지자. 로뎀나무 아래 지쳐 쓰러졌다가 세미한 소리를 들은 사람.","photoUrl":"https://biblequiznote.com/together/faces/elijah.webp","keyVerseRef":"열왕기상 19:12","storyCount":50}]}"#
        case let p where p.hasPrefix("/api/together/authors/tg_fig-"):
            let id = String(p.dropFirst("/api/together/authors/".count))
            json = #"{"author":{"id":"ID","kind":"figure"},"columns":[{"id":"c1","title":"사람을 보내 데려온 막내","excerpt":"사무엘이 이새의 집에 왔습니다.","verseRef":"사무엘상 16:7","seq":1},{"id":"c2","title":"왕 앞에서 탄 수금","excerpt":"사울의 신하들이 수금 타는 사람을 찾았습니다.","verseRef":"사무엘상 16:23","seq":2}]}"#
                .replacingOccurrences(of: "ID", with: id)
        default:
            json = nil
        }
        if bare == "/api/group", let j = json, let r = j.range(of: #""boardPush":\{[^}]*\}"#, options: .regularExpression),
           let saved = UserDefaults.standard.string(forKey: "uiFixtureBoards") {
            return j.replacingCharacters(in: r, with: "\"boardPush\":" + saved).data(using: .utf8)
        }
        return json?.data(using: .utf8)
    }

    /// PUT 대역(검증 브랜치 전용) — 앱이 실제로 만든 본문을 서버와 같은 규칙으로 읽어 저장한다. 껐다 켜도 남는다
    static func put(_ path: String, _ req: URLRequest) -> Data? {
        guard kind == "member", path == "/api/group/news/push", req.httpMethod == "PUT", [nil, "uig1"].contains(req.value(forHTTPHeaderField: "x-bq-group")),
              let d = req.httpBody, let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any], Array(o.keys) == ["boards"],
              let change = o["boards"] as? [String: Bool], !change.isEmpty else { return nil }
        var now = ["news": true, "board": true, "prayer": true, "discussion": false, "reply": true]
        if let s = UserDefaults.standard.string(forKey: "uiFixtureBoards")?.data(using: .utf8),
           let v = try? JSONSerialization.jsonObject(with: s) as? [String: Bool] { now = v }
        for (k, v) in change { guard now[k] != nil else { return nil }; now[k] = v }
        guard let out = try? JSONSerialization.data(withJSONObject: now, options: [.sortedKeys]), let text = String(data: out, encoding: .utf8) else { return nil }
        UserDefaults.standard.set(text, forKey: "uiFixtureBoards")
        return "{\"muted\":\(!(now["news"] ?? true)),\"boards\":\(text)}".data(using: .utf8)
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
