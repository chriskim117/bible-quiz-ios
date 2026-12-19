import Foundation

// 말씀 순환(한 구절이 한 바퀴) — 웹 lib/loop-copy.ts 의 문장·규칙을 글자 그대로 옮겼다(LoopTests 가 잠근다).
// 기획: docs/product/LOOP-PLAN-20261201.md (2026-12-01 사용자 승인 — 1~3단계 전부 + 첫 온보딩에 순환 구조).
// 원칙: 연결은 「같은 구절」로만(구절 카드 하나), 화면마다 큰 권유 하나, 새 탭·새 화면 없음.

enum LoopCopy {
    // ── 첫 온보딩(환영 창) — 「한 구절이 자라는 길」 8단계 ──
    static let onboardingTitle = "성경 퀴즈 노트에 오신 것을 환영해요 🌿"
    static let onboardingLead = "한 구절이 이렇게 자라요"
    struct Step: Equatable { let icon: String; let title: String; let body: String }
    static let steps: [Step] = [
        Step(icon: "🎬", title: "만나기", body: "쇼츠·퀴즈에서"),
        Step(icon: "✏️", title: "심기", body: "맞히면 정원에"),
        Step(icon: "🌱", title: "깊이 보기", body: "해설로 뜻을"),
        Step(icon: "💬", title: "내 말로", body: "오늘의 한 줄"),
        Step(icon: "👥", title: "나누기", body: "모임·나눔에서"),
        Step(icon: "💧", title: "돌보기", body: "물 줄 때 다시"),
        Step(icon: "🍎", title: "열매", body: "믿음의 나무에"),
        Step(icon: "🎁", title: "건네기", body: "카드로 친구에게"),
    ]
    static let onboardingCta = "첫 구절 심으러 가기"
    /// 무료 한도 한 줄 — 무료면 앞, 구독이면 뒤(모를 때는 싣지 않는다)
    static func onboardingLimit(free: Bool, freeLimit: Int, paidLimit: Int) -> String {
        free ? "하루 \(freeLimit)구절씩 무료예요." : "구독 중이라 하루 \(paidLimit)구절까지 풀 수 있어요."
    }

    // ── 구절 카드(아래 시트 하나) ──
    static let verseCardMore = "이 구절 더 보기"
    /// 정원 맨 위 그림 안 한 줄 설명·심기 단추(2026-12-02 사용자 지시) — 안드로이드 LoopCopy.GARDEN_INTRO 와 같은 글자
    static let gardenIntro = "산상수훈·사랑장처럼 한 본문을 한 권씩,\n처음부터 끝까지 심어 가는 말씀 서재예요."
    static let gardenIntroCta = "말씀 서재 둘러보기"

    // ── 내 말로 한 줄(POST /api/journal/line) ──
    static let lineTitle = "이 말씀, 내 말로 한 줄"
    static let linePlaceholder = "이 말씀이 오늘 나에게 하는 말"
    static let lineShare = "나눔에도 올리기"
    static let lineSave = "남기기"
    static let lineSaved = "내 묵상 기록에 남겼어요."
    static let lineShared = "나눔에도 올렸어요."
    static let lineGuest = "로그인하면 내 말로 한 줄을 남길 수 있어요."
    static let lineMax = 300

    // ── 결과 화면 「다음 한 걸음」 ──
    static let nextStepLabel: [NextStepKind: String] = [
        .commentary: "🌱 이 말씀 해설 보기",
        .line: "💬 이 말씀, 내 말로 한 줄",
        .next: "다음 문제",
        .give: "🎁 이 열매를 카드로 건네기",
    ]

    // ── 들어온 곳으로 돌아가기(퀴즈 주소의 from 표지) — 순서도 웹과 같다 ──
    static let returnKeys = ["relay", "weekly-plan", "journey", "library"]
    static let returnLabel: [String: String] = [
        "relay": "← 맡은 릴레이로 돌아가기",
        "weekly-plan": "← 이번 주 계획으로 돌아가기",
        "journey": "← 여정으로 돌아가기",
        "library": "← 코스로 돌아가기",
    ]

    // ── 서재 코스 완주 ──
    static let courseDoneCert = "🏅 암송 인증 도전"
    static let courseDoneNext = "다음 코스 →"

    // ── 묵상 기록 → 나눔 바로 ──
    static let journalToNote = "이 구절 나눔으로 올리기"
}

/// 구절 카드의 다섯 줄 — 순서가 VERSE_CARD_ORDER 다(늘리지 않는다)
enum VerseCardAction: String, CaseIterable, Identifiable {
    case memorize, commentary, line, notes, give
    var id: String { rawValue }
    var icon: String {
        switch self {
        case .memorize: return "✏️"
        case .commentary: return "🌱"
        case .line: return "💬"
        case .notes: return "👥"
        case .give: return "🎁"
        }
    }
    var label: String {
        switch self {
        case .memorize: return "외우기"
        case .commentary: return "해설"
        case .line: return "내 말로 한 줄"
        case .notes: return "이 구절 나눔"
        case .give: return "건네기"
        }
    }
    var go: String {
        switch self {
        case .memorize: return "퀴즈"
        case .commentary: return "열기"
        case .line: return "쓰기"
        case .notes: return "보기"
        case .give: return "카드·선물"
        }
    }
}

enum NextStepKind: String, Equatable { case commentary, line, next, give, back }

enum LoopRules {
    /// 알려진 들어온 곳만 받는다 — 모르는 값은 nil(돌아가기 줄을 그리지 않는다)
    static func from(_ raw: String?) -> String? {
        guard let raw, LoopCopy.returnLabel[raw] != nil else { return nil }
        return raw
    }

    /// 무엇을 크게 권하나 — 순서가 규칙이다(앞이 이긴다). 웹 lib/loop-copy.ts nextStep 과 같다.
    static func nextStep(from: String?, gardenEvent: String?, fruit: Bool, commentaryOpened: Bool, correct: Bool) -> NextStepKind {
        if let f = from, LoopCopy.returnLabel[f] != nil { return .back }
        if !correct { return .next }
        if fruit { return .give }
        if commentaryOpened { return .line }
        if gardenEvent == "planted" { return .commentary }
        return .next
    }

    /// 다음 한 걸음이 여는 구절 카드 줄 — 해설·한 줄·건네기만 카드 안에서 펼친다
    static func cardAction(_ kind: NextStepKind) -> VerseCardAction? {
        switch kind {
        case .commentary: return .commentary
        case .line: return .line
        case .give: return .give
        case .next, .back: return nil
        }
    }
}

/// 퀴즈로 보낼 때 붙이는 꼬리 `&from=…&back=…` — 안드로이드 Loop.kt LoopReturn.suffix 와 같은 규칙(back 은 영문·숫자·- 1~100자만).
/// iOS 결과의 「← …로 돌아가기」는 퀴즈를 띄운 시트를 닫아 그 자리(코스·여정)로 돌아간다 — back 은 주소를 안드로이드와 같게 맞춘 것이다.
enum LoopReturn {
    static func validBack(_ raw: String?) -> String? {
        guard let raw, raw.range(of: "^[A-Za-z0-9-]{1,100}$", options: .regularExpression) != nil else { return nil }
        return raw
    }
    static func suffix(_ from: String, back: String? = nil) -> String {
        "&from=\(from)" + (validBack(back).map { "&back=\($0)" } ?? "")
    }
}

// MARK: - 짧은 주소 /v/<code> — 웹 lib/share/short-link.ts 와 같은 규칙

enum ShortLink: Equatable {
    case verse(verseId: Int, ref: String?)
    case invite(ref: String)

    private static func validRef(_ r: String) -> Bool { r.range(of: #"^[A-Z0-9]{6,12}$"#, options: .regularExpression) != nil }

    /// 절은 verseId 의 36진수, 초대 코드(회원 코드)는 `-` 뒤. 초대 코드가 규칙에 맞지 않으면 붙이지 않는다
    var code: String {
        switch self {
        case .invite(let ref): return "i-\(ref)"
        case .verse(let id, let ref):
            let r = ref?.uppercased()
            return String(id, radix: 36) + ((r.map(Self.validRef) ?? false) ? "-\(r!)" : "")
        }
    }

    static func parse(_ raw: String) -> ShortLink? {
        let code = raw.trimmingCharacters(in: .whitespaces)
        guard (1...24).contains(code.count) else { return nil }
        let parts = code.split(separator: "-", omittingEmptySubsequences: false).map(String.init)
        guard parts.count <= 2 else { return nil }
        let head = parts[0]
        let ref = parts.count == 2 ? parts[1].uppercased() : nil
        if let ref, !validRef(ref) { return nil }
        if head == "i" { return ref.map { .invite(ref: $0) } }
        guard head.range(of: #"^[0-9a-z]{1,4}$"#, options: .regularExpression) != nil, let id = Int(head, radix: 36), id > 0, id < 1_000_000 else { return nil }
        return .verse(verseId: id, ref: ref)
    }

    /// 그 절 + 내 회원 코드의 공유 주소 — origin 은 앱이 부르는 서버(서버 /v/ 가 같은 호스트의 홈으로 보낸다)
    static func verseURL(origin: String, verseId: Int, userCode: String?) -> String {
        "\(origin)/v/\(ShortLink.verse(verseId: verseId, ref: userCode).code)"
    }

    /// 앱이 받은 /v/<code> 를 앱 경로(/?verse=&ref=)로 — 웹 shortTarget 과 같다. 아니면 nil
    static func appPath(_ path: String) -> String? {
        let p = path.split(separator: "?", maxSplits: 1, omittingEmptySubsequences: false).first.map(String.init) ?? path
        guard p.hasPrefix("/v/"), let link = parse(String(p.dropFirst(3))) else { return nil }
        switch link {
        case .verse(let id, let ref): return "/?verse=\(id)" + (ref.map { "&ref=\($0)" } ?? "") + "&s=story"
        case .invite(let ref): return "/?ref=\(ref)&s=story"
        }
    }
}

// MARK: - 내 말로 한 줄 — 요청 모양·응답 해석(순수)

enum JournalLine {
    static let path = "/api/journal/line"

    /// 「나눔에도 올리기」를 보일지 — 구독 회원(플랜이 빈 글자가 아님)만(안드로이드 LineCard subscribed: plan 이 비지 않은 문자열)
    static func canShare(plan: String?) -> Bool { !(plan ?? "").isEmpty }

    /// 서버 스키마와 같이 공백을 한 칸으로 모으고 앞뒤를 자른다
    static func normalize(_ text: String) -> String {
        text.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    }

    /// {verseId, text, share?} — share 는 켰을 때만 싣는다(서버 스키마 strict)
    static func body(verseId: Int, text: String, share: Bool) -> [String: Any] {
        var b: [String: Any] = ["verseId": verseId, "text": String(normalize(text).prefix(LoopCopy.lineMax))]
        if share { b["share"] = true }
        return b
    }

    enum Share: Equatable {
        case shared(id: String, hidden: Bool)
        case failed(code: String, error: String)
    }

    enum Outcome: Equatable {
        case saved(entryId: String, reference: String?, share: Share?)
        case guest
        case disabled
        case failed(String)
    }

    private struct Reply: Decodable {
        struct Entry: Decodable { let id: String; var title: String? = nil }
        struct ShareReply: Decodable { var ok: Bool; var id: String? = nil; var hidden: Bool? = nil; var code: String? = nil; var error: String? = nil }
        var entry: Entry? = nil
        var reference: String? = nil
        var share: ShareReply? = nil
    }
    private struct Failure: Decodable { var error: String? = nil; var message: String? = nil; var code: String? = nil }

    /// 안드로이드 Loop.kt JournalLine.FAILED 와 같은 글자
    static let failedText = "남기지 못했어요. 쓴 글은 그대로 있어요. 잠시 후 다시 시도해 주세요."

    static func parse(status: Int, data: Data) -> Outcome {
        if status == 401 { return .guest }
        let fail = try? JSONDecoder().decode(Failure.self, from: data)
        if status == 403, fail?.error == "JOURNAL_DISABLED" || fail?.code == "JOURNAL_DISABLED" { return .disabled }
        guard (200..<300).contains(status), let r = try? JSONDecoder().decode(Reply.self, from: data), let e = r.entry, !e.id.isEmpty else {
            return .failed(fail?.message ?? (fail?.error.map { JournalText.error($0) } ?? failedText))
        }
        var share: Share?
        if let s = r.share {
            if s.ok, let id = s.id { share = .shared(id: id, hidden: s.hidden == true) }
            else { share = .failed(code: s.code ?? "", error: s.error ?? "나눔에 올리지 못했어요.") }
        }
        return .saved(entryId: e.id, reference: r.reference, share: share)
    }

    /// 화면 문장 — 남김 + (나눔 결과)
    static func message(_ o: Outcome) -> String {
        switch o {
        case .guest: return LoopCopy.lineGuest
        case .disabled: return ""
        case .failed(let m): return m
        case .saved(_, _, let share):
            switch share {
            case nil: return LoopCopy.lineSaved
            // 안드로이드 Loop.kt message — 숨김이면 「올렸어요」 뒤에 「다만 숨김 처리되어 공개되지 않아요.」
            case .shared(_, let hidden)?: return LoopCopy.lineSaved + " " + LoopCopy.lineShared + (hidden ? " 다만 숨김 처리되어 공개되지 않아요." : "")
            case .failed(_, let error)?: return LoopCopy.lineSaved + " " + error
            }
        }
    }
}
