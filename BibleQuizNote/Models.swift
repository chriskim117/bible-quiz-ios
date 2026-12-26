import Foundation

// 응답 모양은 서버 lib/types.ts 와 안드로이드 QuizModels.kt·BibleModels.kt 를 따른다.
// 모르는 필드는 무시하고, 없어도 되는 필드는 옵셔널로 둔다 — 서버가 필드를 더해도 앱이 깨지지 않게.

/// lib/blank-generator.ts 의 BLANK_PLACEHOLDER
let blankPlaceholder = "____"

struct BookPublic: Decodable, Identifiable, Hashable {
    let id: Int
    let nameKr: String
    var abbrev: String? = nil
    var testament: String? = nil
}

struct Reference: Decodable, Equatable {
    let bookId: Int
    let bookName: String
    var abbrev: String? = nil
    let chapter: Int
    let verse: Int
    var verseEnd: Int? = nil

    var label: String {
        var s = "\(bookName) \(chapter):\(verse)"
        if let end = verseEnd, end != verse { s += "-\(end)" }
        return s
    }
}

struct Blank: Decodable, Equatable {
    let index: Int
    var suffix: String? = nil
}

struct Quiz: Decodable, Equatable {
    let attemptId: String
    var mode: String? = nil
    let reference: Reference
    let maskedText: String
    var blanks: [Blank]? = nil
    var choices: [[String]]? = nil
    var todayCount: Int? = nil
    /** 암송의 힌트 한도(어절 수의 절반) */
    var hintLimit: Int? = nil
    /** 출제한 본문 판 — 암송 임시 저장이 같은 판일 때만 저절로 채운다(안드로이드 Quiz.verseRevision) */
    var verseRevision: String? = nil
    /** 빈칸 퀴즈 「소리로 듣기」(2026-12-26) — 있으면 단추를 그린다. 옛 서버·암송에는 없다(서버 lib/types.ts QuizResponse.listen) */
    var listen: ListenAid? = nil
}

/// 「소리로 듣기」 상태 — 서버 lib/hints.ts ListenAidState. 칸이 하나 빠져도 문제 전체가 깨지지 않게 모두 옵셔널로 받는다
struct ListenAid: Decodable, Equatable {
    /// 이 문제에서 이미 들었는가(이어 받은 문제)
    var used: Bool? = nil
    /// 듣고 맞히면 달란트가 절반이 되는 사람인가(달란트가 모이는 구독 회원만 true)
    var half: Bool? = nil
    /// 안 듣고 / 듣고 맞혔을 때의 달란트 — 화면이 숫자를 다시 적지 않는다
    var full: Int? = nil
    var reduced: Int? = nil
}

struct GradedBlank: Decodable, Equatable {
    let index: Int
    let word: String
    let stem: String
    var suffix: String? = nil
    var userAnswer: String? = nil
    let correct: Bool
}

struct Talents: Decodable, Equatable {
    var earned: Int? = nil
    var balance: Int? = nil
    /** 이 사람이 달란트를 모을 수 있는가(구독 회원) — false 면 결과에 TalentCopy.noticeFree(안드로이드 Talents.canEarn) */
    var canEarn: Bool? = nil
}

struct Grade: Decodable, Equatable {
    let score: Int
    let isCorrect: Bool
    var feedback: String? = nil
    let verseText: String
    let verseId: Int
    var blanks: [GradedBlank]? = nil
    var talents: Talents? = nil
    /// 정원 변화(planted·grew·…) — 첫 심김 결과 안내 조건(안드로이드 GardenEvent)
    var garden: GradeGarden? = nil
    /// 빈칸 퀴즈를 「소리로 듣기」로 풀었다 — 달란트(talents.earned)는 서버가 이미 절반으로 준다. 안 썼으면 칸이 없다
    var listened: Bool? = nil
}

struct GradeGarden: Decodable, Equatable {
    var event: String? = nil
    /// 채점 뒤 단계(0 씨앗 … 4 열매) — 결과 「다음 한 걸음」의 열매 판정·구절 카드의 정원 상태
    var stage: Int? = nil
    var nextReviewAt: String? = nil
}

/// 출제 본문의 어절 하나. 빈칸 어절은 번호와 빈칸 뒤에 붙은 글자(조사·구두점)를 갖는다.
enum QuizToken: Equatable {
    case word(String)
    case hole(no: Int, tail: String)
}

/// 출제 본문을 어절로 나눈다(안드로이드 tokenize 와 같다). "____의" → hole(0, "의")
func tokenize(_ maskedText: String) -> [QuizToken] {
    var next = 0
    return maskedText.split(separator: " ", omittingEmptySubsequences: true).map { part in
        let t = String(part)
        if t.hasPrefix(blankPlaceholder) {
            defer { next += 1 }
            return .hole(no: next, tail: String(t.dropFirst(blankPlaceholder.count)))
        }
        return .word(t)
    }
}

// MARK: - 성경

struct ChapterRef: Decodable, Equatable, Hashable {
    let bookId: Int
    let chapter: Int
}

struct ChapterBook: Decodable, Equatable {
    let id: Int
    let nameKr: String
    var abbrev: String? = nil
}

struct Verse: Decodable, Identifiable, Equatable {
    let id: Int
    let verse: Int
    var verseEnd: Int? = nil
    var label: String? = nil
    let text: String
    var heading: String? = nil
    /** 낭독 음원이 있는 절인가(app/api/bible) */
    var narratable: Bool? = nil
}

struct Chapter: Decodable, Equatable {
    let book: ChapterBook
    let chapter: Int
    let chapterCount: Int
    var prev: ChapterRef? = nil
    var next: ChapterRef? = nil
    let verses: [Verse]
}

// MARK: - 교회력 절기 (GET /api/seasons)

struct SeasonSlot: Decodable, Identifiable, Equatable {
    let id: String
    let name: String
    let emoji: String
    let status: String
    let line: String
    /// 줄을 누르면 갈 앱 안 경로 — 서버 lib/church-seasons.ts 의 href(전용 화면이 있으면 그것, 대림절은 /advent). 옛 응답엔 없을 수 있다
    var href: String? = nil
}

struct SeasonSlots: Decodable, Equatable {
    let today: String
    let slots: [SeasonSlot]
}

extension SeasonSlot {
    /// 홈 두 줄의 머리말 — 진행 중이면 「지금」, 첫 칸은 「다가올 절기」, 둘째 칸은 「그다음」(웹 SeasonSlots 와 같다)
    func lead(position: Int) -> String {
        if position > 0 { return "그다음" }
        return status == "now" ? "지금" : "다가올 절기"
    }

    /// 누르면 여는 경로 — href 가 없거나 비면 서버 기본값과 같은 /seasons/<id>(안드로이드 SeasonSlotsRow 는 s.href 로 연다)
    var path: String {
        if let h = href?.trimmingCharacters(in: .whitespaces), !h.isEmpty { return h }
        return "/seasons/\(id)"
    }
}
