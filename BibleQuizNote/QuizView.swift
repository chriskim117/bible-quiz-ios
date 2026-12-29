import SwiftUI

enum QuizState: Equatable {
    case loading
    case question(Quiz, answers: [String?], submitting: Bool, note: String?)
    case result(Quiz, Grade, typed: String?)
    case limit(String)
    case failed(String)
}

/// 암송의 힌트 상태(POST /api/quiz/hint). 한도는 어절 수의 절반 — 서버가 센다.
struct ReciteHints: Equatable {
    var words: [String] = []
    var count = 0
    var limit = 0
    var busy = false
    var closed = false
    var note: String?
}

/// 웹 lib/quiz-retry.ts 와 같은 규칙 — 429 면 1초·2초 두 번까지 조용히 다시, 그 뒤엔 문구
/// 「불러오는 중」 감시 규칙(2026-12-27) — QuizModel.watch
enum QuizWatchdog {
    static let seconds: Double = 10
    enum Action: String { case retry, giveUp = "give_up" }
    /// 한 번은 조용히 다시 받고, 그래도 불러오는 중이면 안내로
    static func action(retried: Int) -> Action { retried < 1 ? .retry : .giveUp }
    /// 오류 모음에 남길 본문 — 상태 낱말과 숫자만(계정·구절 정보 없음)
    static func report(action: Action, stage: String, request: Int, started: Bool, restartWanted: Bool, mode: String) -> [String: Any] {
        ["message": "ios_quiz_loading_stuck_\(action.rawValue)", "path": "/quiz",
         "clientHint": "stage=\(stage) req=\(request) started=\(started) restart=\(restartWanted) mode=\(mode)"]
    }
}

enum QuizRetry {
    static let max = 2
    static func delaySeconds(status: Int, attempt: Int) -> Double? {
        status == 429 && attempt < max ? Double(attempt + 1) : nil
    }
}

/// 다른 화면에서 들어온 첫 문제(오답 노트 「다시 풀기」·오늘의 퀴즈 알림·모임 목표). 한 번 쓰고 버린다.
/// 경로 해석은 QuizEntry.parse(QuizExtras.swift) — 안드로이드 NativeRoutes.kt QuizEntry.parse 와 같다.
enum QuizEntry: Equatable {
    case retry(verseId: Int)
    /// 그 구절을 암송 모드로(여정·모임의 「이 절 암송하기」 — 안드로이드 /?retry=&mode=recite)
    case recite(verseId: Int)
    /// 오늘의 퀴즈 알림(/?dailyQuiz=<id>&new=…, 서버 lib/jobs/send-daily-quiz.ts) — 그 절의 새 빈칸 문제(dailyVerseId)
    case daily(verseId: Int)
    /// 모임 이번 주 목표 장(/?goalBook=&goalChapter=) — 그 장 안에서 출제(bookIds·chapter)
    case goal(bookId: Int, chapter: Int)
    /// 고른 절(/?verse=) — 성경 「이 절 외우기」·쇼츠 「퀴즈로 풀어보기」·공유 착륙. 새 문제 한도로 그 절(pickedVerseId).
    /// 빈칸 문제가 없는 절이면 같은 절을 암송으로 잇는다(안드로이드 QuizEntry.pickedVerseId · QuizState.Failed.reciteVerseId)
    case picked(verseId: Int, recite: Bool)
    /// 알림 링크가 틀렸다 — 다른 문제로 바꾸지 않고 문장으로 알린다(QuizEntry.dailyError)
    case invalid(message: String)

    static func of(verseId: Int, recite: Bool) -> QuizEntry { recite ? .recite(verseId: verseId) : .retry(verseId: verseId) }
}

private struct HintWord: Decodable { let word: String; var hintCount: Int?; var hintLimit: Int? }
private struct HintError: Decodable { var error: String?; var hintCount: Int?; var hintLimit: Int? }

/// 오늘의 빈칸 퀴즈·암송(무료 경로). 출제 POST /api/quiz, 힌트 POST /api/quiz/hint, 채점 POST /api/grade — 안드로이드 QuizViewModel 과 같은 계약.
@MainActor
final class QuizModel: ObservableObject {
    static let generic = "문제를 불러오지 못했어요. 잠시 후 다시 시도해 주세요."
    static let hintFail = "힌트를 받지 못했어요. 잠시 후 다시 눌러 주세요."

    @Published private(set) var state: QuizState = .loading
    @Published private(set) var hints = ReciteHints()
    @Published private(set) var mode: String
    /// 출제 범위(전체·구약·신약·권) — 진입이 고른 첫 문제 뒤부터 쓴다
    @Published private(set) var scope: QuizScope = .all
    @Published private(set) var books: [BookPublic] = []
    @Published private(set) var booksFailed = false
    /// 암송 입력 — 임시 저장에서 채우기도 한다
    @Published private(set) var reciteText = ""
    @Published private(set) var draft: DraftNotice?
    /// 고른 절에 빈칸 문제가 없을 때 — 실패 화면에 「암송으로 외우기」(안드로이드 QuizState.Failed.reciteVerseId)
    @Published private(set) var reciteFallback: Int?
    /// 하루 한도에 닿은 사람이 무료 회원인가 — 한도 화면의 구독 안내(모르면 nil, 안 보인다)
    @Published private(set) var limitFree: Bool?
    /// 들어온 곳(릴레이·이번 주 계획·여정·서재 코스) — 다음 문제로 넘어가도 그대로 남아 결과마다 돌아가기를 보인다(말씀 순환 1-1)
    let from: String?
    /// 이 구절의 해설을 이 자격으로 연 적이 있는가(단말 저장본) — 「다음 한 걸음」 규칙
    @Published private(set) var commentaryOpened = false
    /// 빈칸 퀴즈 「소리로 듣기」 — 서버가 listen 을 준 문제에서만 값이 있다(없으면 단추를 그리지 않는다). 규칙은 QuizListenAidRules(QuizExtras.swift)
    @Published private(set) var listen: QuizListenAidState?
    /// 이번 낭독에서 소리가 실제로 났는가 — 끊겼을 때 들음(done)과 시작 못 함(retry)을 가른다
    private var listenSounded = false
    /// 듣기 요청마다·화면이 멈출 때마다 올린다 — 늦게 온 답이 사라진 화면에서 소리를 내지 않게
    private var listenTicket = 0
    private let api: ApiClient
    private var request = 0
    private var started = false
    /// 출제가 도는 동안 start() 가 또 불렸는가 — 그 출제가 취소로 끝나면 다시 받는다
    private var restartWanted = false
    /// 출제가 어디까지 갔는가(진단용) — post·wait429·cancelled·got
    private var stage = "idle"
    private var watchRetries = 0
    private var inFlightEntry: QuizEntry?
    private let watchSeconds: Double
    /// 첫 출제를 이미 시작했는가(시험용) — 취소되면 false 로 돌아가 다음 등장 때 다시 resume 으로 받는다
    var hasStarted: Bool { started }
    private var pendingEntry: QuizEntry?
    private let drafts: ReciteDrafts?
    /// 초안의 주인(로그인이면 userCode). 암송 문제마다 다시 확인한다 — 그 사이 로그인·로그아웃했을 수 있다
    private var owner: String?
    /// 주인을 확인했는가 — /api/auth/me 가 실패하면 모른다. 모르면 초안을 읽지도 쓰지도 않는다(회원 글이 손님 키로 남지 않게, R1-05)
    private var ownerKnown = false

    /// autoStart: 만들어지는 순간 첫 출제를 건다 — 화면의 .task·onAppear 가 한 번도 오지 않아도 받는다(2026-12-27, 1.2.7(44) 실기기에서도 멈춤)
    /// watchSeconds: 「불러오는 중」이 이만큼 이어지면 다시 받는다(QuizWatchdog)
    init(api: ApiClient = .shared, entry: QuizEntry? = nil, from: String? = nil, drafts: ReciteDrafts? = .shared, autoStart: Bool = false, watchSeconds: Double = QuizWatchdog.seconds) {
        self.watchSeconds = watchSeconds
        self.api = api
        self.from = LoopRules.from(from)
        self.drafts = drafts
        pendingEntry = entry
        let saved = UserDefaults.standard.string(forKey: "quizMode")
        // 오답 다시 풀기·오늘의 퀴즈는 빈칸 문제다 — 저장된 모드(암송)와 무관하게
        switch entry {
        case .recite?: mode = "recite"
        case .picked(_, let recite)?: mode = recite ? "recite" : "quiz"
        case .retry?, .daily?: mode = "quiz"
        case .goal?, .invalid?, nil: mode = saved == "recite" ? "recite" : "quiz"
        }
        if case .invalid(let message)? = entry {
            pendingEntry = nil
            state = .failed(message)
        }
        if autoStart { kick() }
    }

    /// 「불러오는 중」 감시(2026-12-27) — 정원 「첫 구절 심으러 가기」 뒤 멈춤을 시뮬레이터에서 재현하지 못했고 두 번 고쳐도 실기기에서 남았다.
    /// 원인을 몰라도 멈춘 채 남지 않게: 이 출제가 watchSeconds 뒤에도 불러오는 중이면 한 번은 조용히 다시 받고(resume — 같은 문제가 온다),
    /// 그래도 안 되면 「다시 시도」가 있는 안내로 바꾼다. 그때의 상태를 오류 모음(/api/client-error)에 한 줄 남긴다 — 다음에는 원인을 읽을 수 있게.
    private func watch(_ mine: Int) {
        let seconds = watchSeconds
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            guard let self, mine == self.request, case .loading = self.state else { return }
            let action = QuizWatchdog.action(retried: self.watchRetries)
            self.report(action)
            switch action {
            case .retry:
                self.watchRetries += 1
                self.started = true
                // 멈춘 요청이 들고 있던 진입(고른 절·오늘의 퀴즈)을 되돌려 같은 문제를 다시 청한다
                if self.pendingEntry == nil { self.pendingEntry = self.inFlightEntry }
                await self.next(resume: true)
            case .giveUp:
                self.request += 1 // 늦게 오는 답이 안내를 덮지 않게
                self.started = false
                self.state = .failed(Self.generic)
            }
        }
    }

    private func report(_ action: QuizWatchdog.Action) {
        let body = QuizWatchdog.report(action: action, stage: stage, request: request, started: started, restartWanted: restartWanted, mode: mode)
        let api = self.api
        Task { _ = await api.postJSON("/api/client-error", body) }
    }

    /// 화면이 부르는 시작 — 첫 출제를 **화면의 .task 와 따로** 돌린다(2026-12-26 밤, 1.2.7(44) 에서도 멈춤 재신고).
    /// 정원 「첫 구절 심으러 가기」는 홈 퀴즈를 새 판으로 바꾸면서(QuizLaunch 새 id) 같은 순간에 탭을 옮긴다. 새로 만들어진 화면의 .task 가
    /// 전환 도중 취소되고 다시 돌지 않으면, 취소 갈래가 「다시 보일 때 받는다」고 물러난 채 아무도 다시 부르지 않아
    /// 「문제를 준비하고 있어요」에서 멈춘다. 여기서 띄우는 Task 는 화면이 취소하지 못한다 — 화면이 사라져도 출제는 끝까지 받고,
    /// 여러 번 불려도 start() 가 한 번만 받는다.
    func kick() {
        Task { await self.start() }
    }

    func start() async {
        // 이미 시작한 출제가 돌고 있는데 화면이 다시 나타났다 — 그 출제가 곧 「취소」로 끝날 수 있으니 적어 둔다(아래 next 의 취소 갈래가 다시 건다)
        guard !started else { restartWanted = true; return }
        restartWanted = false
        started = true
        Task { await loadBooks() }
        // 틀린 알림 링크는 문장만 — 「다시 시도」를 누르면 평소 출제
        if case .failed = state { return }
        // 처음 여는 것이라 resume — 직전에 받고 안 푼 문제가 있으면 서버가 그 문제를 돌려준다.
        await next(resume: true)
    }

    /// 범위 고르기의 책 목록(GET /api/books, 공개 캐시). 실패하면 「책 목록 다시 불러오기」
    func loadBooks() async {
        if case .ok(_, let data) = await api.get("/api/books"), let list = ApiClient.decode([BookPublic].self, data) {
            books = list
            booksFailed = false
        } else {
            books = []
            booksFailed = true
        }
    }

    func setScope(_ s: QuizScope) async {
        guard s != scope else { return }
        if case .question(_, _, true, _) = state { return }
        pendingEntry = nil
        scope = s
        await next()
    }

    func setMode(_ m: String) async {
        guard m != mode, m == "quiz" || m == "recite" else { return }
        pendingEntry = nil
        if case .question(_, _, true, _) = state { return }
        mode = m
        UserDefaults.standard.set(m, forKey: "quizMode")
        await next()
    }

    func next(resume: Bool = false) async {
        request += 1
        let mine = request
        state = .loading
        hints = ReciteHints()
        reciteText = ""
        draft = nil
        reciteFallback = nil
        listen = nil
        listenSounded = false
        listenTicket += 1
        let entry = pendingEntry
        pendingEntry = nil
        let body = QuizRequest.body(mode: mode, entry: entry, scope: scope, resume: resume)
        stage = "post"
        inFlightEntry = entry
        watch(mine)
        var issued = await api.postJSON("/api/quiz", body)
        var attempt = 0
        while !Task.isCancelled, case .http(let status, _) = issued, let wait = QuizRetry.delaySeconds(status: status, attempt: attempt) {
            attempt += 1
            stage = "wait429"
            try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000))
            guard mine == request else { return }
            if Task.isCancelled { break }
            issued = await api.postJSON("/api/quiz", body)
        }
        guard mine == request else { return }
        // 화면이 사라져 출제 요청이 취소됐다(홈 .task — 다른 탭·쌓인 화면). ApiClient 는 취소도 「연결 오류」로 돌려주므로
        // 여기서 가른다: 오류 카드를 띄우지 않고 진입을 되돌려, 다시 보일 때 start() 가 resume 으로 같은 문제를 받는다(R1-03)
        if QuizCancel.isCancelled(Task.isCancelled, issued) {
            stage = "cancelled"
            pendingEntry = entry
            started = false
            // 화면이 사라졌다가 곧바로 다시 나타나면(탭을 옮기며 여는 「첫 구절 심으러 가기」) 새 .task 의 start() 가 이 취소보다 **먼저** 와서
            // 「이미 시작함」으로 돌아가 버린다 — 그 뒤 이 요청이 취소로 끝나면 아무도 다시 받지 않아 「문제를 준비하고 있어요」에서 멈췄다
            // (12-26 사용자 신고, 응답이 느릴수록 잘 걸린다). 그 사이 start() 가 왔었으면 여기서 다시 받는다
            if QuizRestart.afterCancel(wanted: restartWanted) {
                restartWanted = false
                Task { await self.start() }
            }
            return
        }
        stage = "got"
        watchRetries = 0
        switch issued {
        case .ok(_, let data):
            guard let quiz = ApiClient.decode(Quiz.self, data) else { state = .failed(Self.generic); return }
            if quiz.mode == "recite" {
                hints = ReciteHints(limit: quiz.hintLimit ?? 0)
                await prepareRecite(quiz, mine: mine)
            } else if let choices = quiz.choices, !choices.isEmpty {
                // 「소리로 듣기」는 서버가 listen 을 준 빈칸 문제에서만(옛 서버·암송에는 없다)
                listen = quiz.listen.map { QuizListenAidState(aid: $0, phase: QuizListenAidRules.initial($0), heard: $0.used == true) }
                state = .question(quiz, answers: Array(repeating: nil, count: choices.count), submitting: false, note: nil)
            } else {
                state = .failed(Self.generic)
            }
        case .http(let status, let err):
            let f = failure(status: status, err: err, grading: false)
            // 고른 절의 빈칸 문제가 없으면 다른 절로 바꾸지 않고 같은 절을 암송으로 외우게 한다(웹 pickedRecite)
            if case .failed = f, case .picked(let v, _)? = entry, mode == "quiz", status == 503 { reciteFallback = v }
            state = f
            if case .limit = f { await checkLimitFree(mine: mine) }
        case .network(let message):
            state = .failed(message)
        }
    }

    /// 한도 화면의 구독 안내는 무료 회원에게만 — 플랜이 없으면 무료(안드로이드 HomeViewModel free = plan.isNullOrEmpty())
    private func checkLimitFree(mine: Int) async {
        limitFree = nil
        guard case .ok(_, let data) = await api.get("/api/auth/me"), mine == request,
              let me = ApiClient.decode(MeResponse.self, data) else { return }
        limitFree = QuizLimitCopy.isFree(plan: me.user?.plan)
    }

    /// 고른 절을 암송으로 — 빈칸 문제가 없는 절(reciteFallback)에서만 부른다
    func reciteVerse(_ verseId: Int) async {
        pendingEntry = .picked(verseId: verseId, recite: true)
        mode = "recite"
        UserDefaults.standard.set("recite", forKey: "quizMode")
        await next()
    }

    /// 암송 문제 — 쓰다 만 초안이 있으면 같은 판일 때 채우고, 아니면 묻는다(안드로이드 QuizViewModel.reciteQuestion)
    private func prepareRecite(_ quiz: Quiz, mine: Int) async {
        guard let store = drafts else { state = .question(quiz, answers: [nil], submitting: false, note: nil); return }
        let who = ReciteDraftOwner.resolve(await api.get("/api/auth/me"))
        guard mine == request else { return }
        owner = who.user
        ownerKnown = who.known
        guard who.known else { state = .question(quiz, answers: [nil], submitting: false, note: nil); return }
        switch store.load(user: who.user, verse: quiz.draftVerse) {
        case .found(let text, let at):
            reciteText = text
            draft = .restored(age: store.age(at))
            state = .question(quiz, answers: [text], submitting: false, note: nil)
        case .stale(let text, let at, let changed):
            draft = .offer(text: text, age: store.age(at), stale: changed)
            state = .question(quiz, answers: [nil], submitting: false, note: nil)
        case .none:
            state = .question(quiz, answers: [nil], submitting: false, note: nil)
        }
    }

    /// 묻고 넣는 초안을 받아들인다
    func restoreDraft() {
        guard case .question(let quiz, _, false, _) = state, case .offer(let text, _, _)? = draft else { return }
        draft = nil
        reciteText = text
        state = .question(quiz, answers: [text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : text], submitting: false, note: nil)
        if ownerKnown { drafts?.save(user: owner, verse: quiz.draftVerse, text: text) }
    }

    /// 초안을 버린다(채운 초안이면 입력도 비운다 — 웹 「지우고 새로 쓰기」)
    func discardDraft() {
        guard case .question(let quiz, _, false, _) = state, let d = draft else { return }
        if ownerKnown { drafts?.discard(user: owner, verse: quiz.draftVerse) }
        draft = nil
        if case .restored = d {
            reciteText = ""
            state = .question(quiz, answers: [nil], submitting: false, note: nil)
        }
    }

    /// 구절 카드 「외우기」 — 그 구절 빈칸 문제로
    func retry(verseId: Int) async {
        pendingEntry = .retry(verseId: verseId)
        if mode != "quiz" { mode = "quiz" }
        await next()
    }

    /// 해설을 연 적이 있는지 다시 본다(구절 카드를 닫을 때도)
    func refreshCommentaryOpened(_ verseId: Int) {
        let origin = ApiClient.shared.origin
        commentaryOpened = CommentaryStore.owner(origin: origin).flatMap { CommentaryStore.shared.get(owner: $0, verseId: verseId) } != nil
    }

    func choose(blank no: Int, option: String) {
        guard case .question(let quiz, var answers, let submitting, _) = state, !submitting, answers.indices.contains(no) else { return }
        answers[no] = option
        state = .question(quiz, answers: answers, submitting: false, note: nil)
    }

    /// 화면에서 보기를 눌렀다 — 빈칸이 하나뿐이면 그대로 채점한다(2026-12-26, 안드로이드 pick). 실패하면 고른 답이 남아 제출 단추로 다시 낼 수 있다
    func pick(blank no: Int, option: String) async {
        choose(blank: no, option: option)
        guard case .question(let quiz, _, let submitting, _) = state, !submitting, Self.tapSubmits(quiz) else { return }
        await submit()
    }

    /// 보기를 누르는 것이 곧 제출인가 — 빈칸이 하나뿐인 빈칸 퀴즈
    nonisolated static func tapSubmits(_ quiz: Quiz) -> Bool { quiz.mode != "recite" && quiz.blanks?.count == 1 }

    static let tapSubmitsText = "맞는 말을 누르면 바로 채점해요"

    func type(_ text: String) {
        guard case .question(let quiz, _, let submitting, _) = state, quiz.mode == "recite", !submitting else { return }
        guard text != reciteText else { return }
        reciteText = text
        // 제안(offer) 중에 새로 쓰기 시작하면 제안을 닫는다 — 같은 열쇠에 지금 글이 저장되므로 옛 초안은 이미 없다.
        // 열어 둔 채 「버리기」를 누르면 방금 쓴 글의 저장본이 지워졌다(R1-06)
        if ReciteDraftOwner.closesOffer(draft) { draft = nil }
        state = .question(quiz, answers: [text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : text], submitting: false, note: nil)
        if ownerKnown { drafts?.save(user: owner, verse: quiz.draftVerse, text: text) }
    }

    func hint() async {
        guard case .question(let quiz, _, let submitting, _) = state, quiz.mode == "recite", !submitting, !hints.busy, !hints.closed else { return }
        let mine = request
        hints.busy = true
        hints.note = nil
        let r = await api.postJSON("/api/quiz/hint", ["attemptId": quiz.attemptId])
        guard mine == request else { return }
        hints.busy = false
        switch r {
        case .ok(_, let data):
            if let w = ApiClient.decode(HintWord.self, data) {
                hints.words.append(w.word)
                hints.count = w.hintCount ?? hints.count + 1
                hints.limit = w.hintLimit ?? hints.limit
            } else { hints.note = Self.hintFail }
        case .http(let status, let err):
            if status == 409 {
                // 한도(HINT_LIMIT)·잠깐 겹침(RETRY)·이미 채점함을 가른다(안드로이드 QuizViewModel.hint)
                let c = ReciteHintRules.conflict(error: err?.error, limit: hints.limit)
                hints.closed = c.closed
                hints.note = c.note
                if err?.error == ReciteHintRules.limitCode { hints.count = hints.limit }
            }
            else if status == 429 { hints.note = "요청이 많아요. 잠시 후 다시 눌러 주세요." }
            else { hints.note = Self.hintFail }
        case .network(let m):
            hints.note = m
        }
    }

    /// 「소리로 듣기」를 눌렀다 — 서버가 「들음」을 먼저 적고 들려줄 절을 준다(POST /api/quiz/listen). 받으면 화면(QuizListenAid)이 낭독기를 건다.
    /// 들은 뒤에도 몇 번이든 다시 누를 수 있다 — 누를 때마다 서버를 다시 부른다(서버는 멱등: 「들음」은 처음 한 번만 적고 같은 답을 준다).
    /// 요청이 실패하면 단추는 누르기 전 단계로 돌아갈 뿐, 들은 사실(heard)은 지워지지 않는다. 틀 수 없으면 nil
    func requestListen() async -> QuizListenPlay? {
        guard case .question(let quiz, _, false, _) = state, quiz.mode != "recite", var l = listen,
              QuizListenAidRules.enabled(l.phase, submitting: false) else { return nil }
        let mine = request
        listenTicket += 1
        let ticket = listenTicket
        let before = l.phase
        l.phase = .requesting
        l.note = nil
        listen = l
        listenSounded = false
        let r = await api.postJSON("/api/quiz/listen", ["attemptId": quiz.attemptId])
        // 그 사이 다음 문제로 넘어갔으면 버린다
        guard mine == request, var now = listen else { return nil }
        switch r {
        case .ok(_, let data):
            guard let reply = ApiClient.decode(QuizListenReply.self, data) else {
                now.phase = before
                now.note = QuizListenAidRules.requestFail
                listen = now
                return nil
            }
            // 서버에는 이미 「들음」이 적혔다 — 절반 안내가 그 값을 따른다
            if let aid = reply.listen { now.aid = aid } else { now.aid.used = true }
            // 답을 기다리는 동안 제출했거나 화면이 사라졌으면 틀지 않는다. 소리는 나지 않았으니 다시 들을 수 있게 둔다(서버에는 적혔다 — 들은 것으로 친다)
            guard ticket == listenTicket, case .question(_, _, false, _) = state else {
                now.phase = .retry
                now.heard = true
                listen = now
                return nil
            }
            now.phase = .playing
            listen = now
            return QuizListenPlay(verseId: reply.verseId,
                                  path: QuizListenAidRules.audioPath(audioUrl: reply.audioUrl, verseId: reply.verseId),
                                  text: reply.text ?? "")
        case .http(let status, let err):
            now.phase = before
            // 이미 채점된 문제(409 ALREADY_GRADED)는 조용히 — 곧 결과 화면으로 바뀐다. 그 밖에는 안내 줄 자리에 문구
            if !(status == 409 && err?.error == QuizListenAidRules.alreadyGraded) { now.note = QuizListenAidRules.requestFail }
            listen = now
            return nil
        case .network:
            now.phase = before
            now.note = QuizListenAidRules.requestFail
            listen = now
            return nil
        }
    }

    /// 낭독에서 소리가 나기 시작했다
    func markListenSounded() {
        if listen?.phase == .playing { listenSounded = true }
    }

    /// 낭독 한 판이 끝났다(다 읽음·실패·바깥에서 끊김) — 단추를 「다시 듣기」로(done·retry). 서버에는 이미 적혔으니 소리가 못 났어도 들은 것으로 친다(웹과 같다)
    func listenEnded(_ outcome: QuizNarrationRules.Outcome) {
        guard var l = listen, l.phase == .playing,
              let next = QuizListenAidRules.after(outcome: outcome, sounded: listenSounded) else { return }
        l.phase = next
        l.heard = true
        listen = l
    }

    /// 화면이 낭독을 말없이 멈췄다(제출·다음 문제·화면이 사라짐·앱이 뒤로) — 기다리던 답은 틀지 않게 하고 단추 상태를 맞춘다
    func listenInterrupted() {
        listenTicket += 1
        listenEnded(.stopped)
    }

    func submit() async {
        guard case .question(let quiz, let answers, let submitting, _) = state, !submitting, !answers.contains(where: { $0 == nil }) else { return }
        let mine = request
        let draftOwner = owner
        let draftOwnerKnown = ownerKnown
        state = .question(quiz, answers: answers, submitting: true, note: nil)
        let r = await api.postJSON("/api/grade", ["attemptId": quiz.attemptId, "answers": answers.compactMap { $0 }])
        guard mine == request else { return }
        switch r {
        case .ok(_, let data):
            if let grade = ApiClient.decode(Grade.self, data) {
                // 심기·물주기는 채점에서 일어난다 — 정원 탭이 돌아올 때 30초 가드를 건너뛰고 새로 받게(GardenReturn)
                GardenChanges.mark()
                refreshCommentaryOpened(grade.verseId)
                // 채점이 끝난 암송의 초안은 지운다(웹·안드로이드와 같다)
                if quiz.mode == "recite", draftOwnerKnown { drafts?.discard(user: draftOwner, verse: quiz.draftVerse) }
                draft = nil
                state = .result(quiz, grade, typed: quiz.mode == "recite" ? answers.first ?? nil : nil)
                // 설정의 소리 스위치(모두 기본 꺼짐) — 채점 효과음·말씀 자동 낭독(정답 900ms·오답 400ms 뒤, 안드로이드 NativeQuizListen)
                // 자동 낭독은 결과 화면의 QuizListenControls 가 맡는다(기기 음성 대체와 같은 길)
                if grade.isCorrect { Sfx.playCorrect() } else { Sfx.playWrong() }
                // 앱 안 평점 요청(2026-12-15) — 맞힌 결과에서만, 규칙은 ReviewPromptRule
                if grade.isCorrect { ReviewPrompt.afterCorrect() }
                // 첫 실행 순서(2026-12-21, FirstRun.swift) — 첫 답·첫 정답을 기록해 환영 안내·이벤트 화면·알림 질문을 그 뒤로
                SignupNudge.shared.record(isCorrect: grade.isCorrect) // 가입 다시 권하기(1.2.3) — FirstRun 보다 먼저(같은 순간 처음 맞힘을 함께 센다)
                // 환영 안내는 자동으로 띄우지 않는다(2026-12-26) — 첫 답 때 본 것으로 적어, 이것을 기다리는 안내 카드·알림 질문이 막히지 않게 한다
                if !FirstRun.shared.answered { Onboarding.shared.dismissIntro() }
                FirstRun.shared.record(isCorrect: grade.isCorrect)
            } else {
                state = .question(quiz, answers: answers, submitting: false, note: Self.generic)
            }
        case .http(let status, let err):
            // 채점 실패는 고른 답을 지우지 않는다 — 다시 누를 수 있다(채점은 멱등이다).
            let f = failure(status: status, err: err, grading: true)
            if case .failed(let message) = f, status != 404 {
                state = .question(quiz, answers: answers, submitting: false, note: message)
            } else {
                state = f
            }
        case .network(let message):
            state = .question(quiz, answers: answers, submitting: false, note: message)
        }
    }

    private func failure(status: Int, err: ApiError?, grading: Bool) -> QuizState {
        if err?.code == "DAILY_LIMIT" { return .limit(err?.error ?? "오늘 풀 수 있는 문제를 다 풀었어요.") }
        if err?.code == "VERSE_TOO_SHORT", let m = err?.error { return .failed(m) }
        if grading && status == 404 && err?.error != nil { return .failed("본문이 새로워져 이 문제는 닫혔어요. 새 문제를 받아 주세요.") }
        if status == 429 { return .failed("조금 천천히 눌러 주세요. 잠시 후 다시 시도해 주세요.") }
        return .failed(err?.error ?? Self.generic)
    }
}

/// 문제를 푸는 중 「다음 문제」의 확인 — 안드로이드 QuizScreen confirmSkip 과 같은 조건·문구
enum QuizSkip {
    static let confirmLabel = "넘어가기"
    static let dismissLabel = "계속 풀기"
    /// 고른 보기나 쓴 암송이 하나라도 있으면 묻는다(빈 글자는 없는 것으로)
    static func needsConfirm(answers: [String?]) -> Bool {
        answers.contains { a in !(a ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }
    static func message(recite: Bool) -> String {
        recite ? bqCopy("아직 제출하지 않았어요. 쓰던 암송은 이 구절에 남겨 두지만 화면에서는 사라져요. 다음 문제로 넘어갈까요?")
            : bqCopy("아직 제출하지 않았어요. 고른 보기는 사라져요. 다음 문제로 넘어갈까요?")
    }
}

/// 홈 안에 놓인 퀴즈의 위·아래 칸 — 안드로이드 QuizScreen(homeTop·home·footer). 홈에서는 머리줄(로고·제목·「?」)을 퀴즈가 그린다
struct QuizHomeSlots {
    /// 착륙 안내·계정 줄·말씀 쇼츠 카드 — 모드 단추 위
    var top: AnyView
    /// 진입 줄·여정·절기·말씀 더 깊이·배너 — 문제 카드와 「다음 문제」 아래
    var bottom: AnyView
    /// 사업자 정보 — 맨 아래
    var footer: AnyView
    /// 머리줄 오른쪽 「?」(앱 사용 정보)
    var help: () -> Void
    /// 「함께」 미리 보기 회원 — 「?」 대신 톱니(「도움말·설정」). 기본은 예전 그대로
    var helpSettings = false
}

/// 첫 카드로 스크롤할지 — 구절을 집어 들어온 진입(쇼츠 「퀴즈로 풀어보기」·성경 「이 절 외우기」·다시 풀기·알림·모임 목표)은 첫 카드도 따라간다.
/// 평소 출제(오늘의 문제)는 홈 머리줄부터 보이게 둔다(안드로이드 QuizViewModel.focusFirstCard)
enum QuizFocus {
    static func firstCard(_ entry: QuizEntry?) -> Bool { entry != nil }

    /// 카드가 바뀌었다고 볼 열쇠 — 새 문제·결과·한도·실패. 불러오는 중은 nil(스크롤하지 않는다)
    static func cardKey(_ state: QuizState) -> String? {
        switch state {
        case .loading: return nil
        case .question(let q, _, _, _): return "q:" + q.attemptId
        case .result(let q, _, _): return "r:" + q.attemptId
        case .limit: return "limit"
        case .failed(let m): return "failed:" + m
        }
    }
}

struct QuizView: View {
    @StateObject private var model: QuizModel
    @Environment(\.textScale) private var scale
    @AppStorage("textScale") private var textScaleRaw = TextScale.normal.rawValue
    @State private var card: VerseCardTarget?
    /// 문제를 푸는 중 「다음 문제」 — 고른 보기·쓴 암송이 있으면 한 번 묻는다(안드로이드 QuizScreen confirmSkip)
    @State private var confirmSkip = false
    /// 처음 뜬 카드 — 두 번째 카드부터는 늘 화면 안으로 따라간다
    @State private var firstCard: String?
    @ObservedObject private var onboarding = Onboarding.shared
    /// 첫 채점 전 손님에게는 모드 전환·출제 범위를 숨긴다(FirstRun.quizControlsVisible, 2026-12-24)
    @ObservedObject private var firstRun = FirstRun.shared
    @ObservedObject private var auth = AuthModel.shared
    @Environment(\.dismiss) private var dismiss
    /** 오답 다시 풀기처럼 다른 화면이 띄운 퀴즈 — 바깥이 NavigationStack 을 준다 */
    private let embedded: Bool
    /** 홈 안의 퀴즈(안드로이드 HomeScreen → QuizScreen) — 머리줄·위아래 칸을 함께 그리고 내비게이션 막대를 숨긴다 */
    private let home: QuizHomeSlots?
    private let focusFirst: Bool
    /// 절을 집어 들어온 진입인가(깊은 링크·다시 풀기·모임 목표…) — 그러면 첫 실행이어도 모드·범위를 숨기지 않는다
    private let hasEntry: Bool
    private static let cardAnchor = "quiz.cardAnchor"

    /// embedded: 바깥이 NavigationStack 을 줄 때 true(홈에서 띄운 퀴즈·오답 다시 풀기). 주지 않으면 entry 가 있을 때만 true.
    /// from: 들어온 곳(relay·weekly-plan·journey·library) — 결과 맨 위에 돌아가기 한 줄.
    /// home: 홈 탭 안에 놓을 때 — 바깥(HomeView)이 NavigationStack 을 준다
    /// focusFirstCard: 첫 카드로 스크롤할지 — 주지 않으면 진입이 구절을 집었을 때만(QuizFocus.firstCard)
    init(entry: QuizEntry? = nil, embedded: Bool? = nil, from: String? = nil, focusFirstCard: Bool? = nil, home: QuizHomeSlots? = nil) {
        _model = StateObject(wrappedValue: QuizModel(entry: entry, from: from, autoStart: true))
        self.home = home
        self.embedded = home != nil || (embedded ?? (entry != nil))
        focusFirst = focusFirstCard ?? QuizFocus.firstCard(entry)
        hasEntry = entry != nil
    }

    var body: some View {
        if embedded { page } else { NavigationStack { page } }
    }

    private var page: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if let home { QuizHomeHeader(help: home.help, helpSettings: home.helpSettings); home.top }
                    controls
                    VStack(alignment: .leading, spacing: 16) {
                        if !controlsVisible { firstTextSize }
                        if let n = model.todayProgress { QuizTodayProgressView(todayCount: n) }
                        content
                        skipButton
                    }
                    .id(Self.cardAnchor)
                    if let home { home.bottom }
                    QuizFooter()
                    if let home { home.footer }
                }
                .padding(16)
                // 홈에서는 오른쪽 아래 음악 단추(BgmFloatingButton) 몫을 비워 둔다 — 마지막 줄이 단추 밑에 깔리지 않게(안드로이드 fabClearance)
                .padding(.bottom, home != nil ? 64 : 0)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Bq.page.ignoresSafeArea())
            .navigationTitle(model.mode == "recite" ? "암송" : "빈칸 퀴즈")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(home != nil ? .hidden : .automatic, for: .navigationBar)
            // .task 와 onAppear 둘 다에서 부른다 — 어느 한쪽이 전환 도중 빠져도 출제가 시작된다(kick 은 여러 번 불려도 한 번만 받는다)
            .task { model.kick() }
            .onAppear { model.kick() }
            .onChange(of: QuizFocus.cardKey(model.state)) { key in follow(key, proxy: proxy) }
            // 첫 방문 안내 「첫 구절 심으러 가기」를 누르면 문제 카드로 — 홈에서는 카드가 계정 줄·쇼츠 카드 아래라 첫 화면 밖이다
            .onChange(of: onboarding.introSeen) { seen in
                guard seen, home != nil else { return }
                // 첫 답 때 조용히 본 것으로 적힌 경우에는 결과 화면이 스스로 자리를 맞춘다
                if case .result = model.state { return }
                Task {
                    try? await Task.sleep(nanoseconds: 80_000_000)
                    withAnimation { proxy.scrollTo(Self.cardAnchor, anchor: .top) }
                }
            }
            .confirmationDialog(QuizSkip.message(recite: model.mode == "recite"), isPresented: $confirmSkip, titleVisibility: .visible) {
                Button(QuizSkip.confirmLabel) { confirmSkip = false; Task { await model.next() } }
                Button(QuizSkip.dismissLabel, role: .cancel) { confirmSkip = false }
            }
            .sheet(item: $card, onDismiss: {
                if case .result(_, let g, _) = model.state { model.refreshCommentaryOpened(g.verseId) }
            }) { t in
                VerseCardSheet(target: t, memorize: { v in Narrator.shared.stop(); Task { await model.retry(verseId: v) } }, close: { card = nil })
            }
        }
    }

    /// 빈칸/암송 전환·출제 범위 — 안드로이드 QuizScreen Controls 처럼 어느 진입이든 늘 보인다(2026-12-19 「iOS 는 안드와 같게」).
    /// 예전엔 다시 풀기·암송하기·고른 절 진입에서 숨겼다(56c69823 의 에이전트 판단, 사용자 결정 기록 없음). 바꾸면 첫 문제의 진입은 버리고 평소 출제(QuizModel.setMode·setScope)
    /// 예외 하나(2026-12-24 사용자 지시): 아직 한 번도 채점받지 않은 손님의 평소 출제 — FirstRun.quizControlsVisible 이 가른다
    static func showsControls(entry: QuizEntry?) -> Bool { true }

    /// 모드 두 칸 — 「함께」의 큰 단추(TogetherSegments)와 같은 모양(2026-12-24 시안 A). 식별자는 quiz.mode.quiz · quiz.mode.recite
    static let modeItems: [(id: String, label: String)] = [("quiz", "빈칸 퀴즈"), ("recite", "암송 모드")]

    private var controlsVisible: Bool {
        FirstRun.quizControlsVisible(loggedIn: auth.user != nil, answered: firstRun.answered, hasEntry: hasEntry, recite: model.mode == "recite")
    }

    /// 첫 화면 글자 크기 고르기(2026-12-26) — 아직 채점받지 않은 손님에게만, 문제 바로 위. 설정의 「글자 크기」와 같은 값
    private var firstTextSize: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("글자 크기").font(.body).foregroundStyle(Bq.muted)
            TextScaleSegments(selection: $textScaleRaw)
        }
    }

    @ViewBuilder private var controls: some View {
        if controlsVisible {
            TogetherSegments(items: Self.modeItems,
                             selection: Binding(get: { model.mode }, set: { m in Task { await model.setMode(m) } }),
                             idPrefix: "quiz.mode")
            scopePicker
        }
    }

    /// 새 카드가 뜨면 화면 안으로 — 처음 연 문제는 집어 들어온 진입일 때만(늦게 차오르는 위쪽 칸에 밀리지 않게 몇 번 더), 두 번째부터는 늘
    private func follow(_ key: String?, proxy: ScrollViewProxy) {
        guard let key else { return }
        if firstCard == nil {
            firstCard = key
            // 처음 설치한 기기(아직 한 번도 답하지 않음)는 홈에서도 첫 문제 카드로 — 「문제 먼저」(2026-12-21, FirstRun). 예전엔 환영 안내를 닫을 때 내려갔다
            guard focusFirst || (home != nil && !FirstRun.shared.answered) else { return }
            Task {
                for wait: UInt64 in [50, 350, 900] {
                    try? await Task.sleep(nanoseconds: wait * 1_000_000)
                    proxy.scrollTo(Self.cardAnchor, anchor: .top)
                }
            }
            return
        }
        Task {
            try? await Task.sleep(nanoseconds: 50_000_000)
            withAnimation { proxy.scrollTo(Self.cardAnchor, anchor: .top) }
        }
    }

    /// 문제를 푸는 중의 「다음 문제」 — 웹은 카드 아래 하나(옅은 흰 알약). 결과 화면은 nextSteps 가, 한도·실패 화면은 두지 않는다(안드로이드 NextButton)
    @ViewBuilder private var skipButton: some View {
        if case .question(_, let answers, let submitting, _) = model.state {
            Button {
                if QuizSkip.needsConfirm(answers: answers) { confirmSkip = true } else { Task { await model.next() } }
            } label: {
                Text("다음 문제").font(.body.weight(.bold))
                    .foregroundStyle(Bq.accentStrong)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .padding(.vertical, 4)
                    .background(Bq.card.opacity(0.75), in: Capsule())
                    .shadow(color: .black.opacity(0.06), radius: 2, y: 1)
            }
            .buttonStyle(.plain)
            .disabled(submitting)
            .accessibilityIdentifier("quiz.skip")
        }
    }

    private var busy: Bool {
        switch model.state {
        case .loading: return true
        case .question(_, _, let submitting, _): return submitting
        default: return false
        }
    }

    /// 출제 범위 — 전체·구약·신약·권별(안드로이드 QuizScreen Controls, 웹 QuizClient)
    @ViewBuilder private var scopePicker: some View {
        let label = model.scope.label
        Menu {
            Button(QuizScope.all.label) { Task { await model.setScope(.all) } }
            Button(QuizScope.testament("OT").label) { Task { await model.setScope(.testament("OT")) } }
            Button(QuizScope.testament("NT").label) { Task { await model.setScope(.testament("NT")) } }
            ForEach(model.books) { b in
                Button(b.nameKr) { Task { await model.setScope(.book(id: b.id, name: b.nameKr)) } }
            }
        } label: {
            HStack {
                Text(label).foregroundStyle(Bq.title)
                Spacer()
                Text("▾").foregroundStyle(Bq.muted)
            }
            .font(.callout)
            .padding(.horizontal, 16).padding(.vertical, 10)
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(Bq.card, in: Capsule())
        }
        .disabled(busy)
        .accessibilityLabel("출제 범위: \(label)")
        .accessibilityIdentifier("quiz.scope")
        if model.booksFailed {
            VStack(alignment: .leading, spacing: 4) {
                Text(QuizScope.booksFailedNotice).font(.callout).foregroundStyle(Bq.amberFg)
                Button(QuizScope.booksRetry) { Task { await model.loadBooks() } }
                    .font(.callout).foregroundStyle(Bq.accentStrong)
                    .accessibilityIdentifier("quiz.scope.reload")
            }
        }
    }

    @ViewBuilder private var content: some View {
        switch model.state {
        case .loading:
            QuizLoadingSkeleton()
        case .question(let quiz, let answers, let submitting, let note):
            if quiz.mode == "recite" {
                recite(quiz, answers: answers, submitting: submitting, note: note)
            } else {
                question(quiz, answers: answers, submitting: submitting, note: note)
            }
        case .result(let quiz, let grade, let typed):
            result(quiz, grade, typed: typed)
        case .limit(let message):
            limitNotice(message)
        case .failed(let message):
            notice(message: message)
        }
    }

    private func question(_ quiz: Quiz, answers: [String?], submitting: Bool, note: String?) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 12) {
                QuizReferenceBadge(label: quiz.reference.label)
                FlowLayout(spacing: 5, lineSpacing: 10) {
                    ForEach(Array(tokenize(quiz.maskedText).enumerated()), id: \.offset) { _, token in
                        switch token {
                        case .word(let w):
                            Text(w).font(.system(size: scale.bodySize)).foregroundStyle(Bq.body)
                        case .hole(let no, let tail):
                            HStack(spacing: 0) {
                                // 조사는 칸 안(고른 답에 받침을 맞춰), 문장에는 구두점만 — 안드로이드·웹 QuizClient
                                Text(QuizBlankText.hole(chosen: answers.indices.contains(no) ? answers[no] : nil, no: no, suffix: QuizBlankText.suffix(quiz, no)))
                                    .font(.system(size: scale.bodySize, weight: .semibold))
                                    .foregroundStyle(Bq.accentStrong)
                                    .padding(.horizontal, 6).padding(.vertical, 2)
                                    .background(Bq.softPanel, in: RoundedRectangle(cornerRadius: 6))
                                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(Bq.accent, style: StrokeStyle(lineWidth: 1, dash: [3])))
                                Text(QuizBlankText.punct(tail)).font(.system(size: scale.bodySize)).foregroundStyle(Bq.body)
                            }
                            .accessibilityLabel("빈칸 \(no + 1)" + (answers.indices.contains(no) ? (answers[no].map { ", " + QuizBlankText.choice($0, suffix: QuizBlankText.suffix(quiz, no)) } ?? "") : ""))
                        }
                    }
                }
            }
            .bqCard()
            // 확정안 B — 말씀 카드 오른쪽 위 잔가지 + 위 가장자리 책갈피(장식, 접근성에서 숨김)
            .bqTwig(.topTrailing, size: 44, inset: 6)
            .bqBookmark()

            ForEach(Array((quiz.choices ?? []).enumerated()), id: \.offset) { no, options in
                VStack(alignment: .leading, spacing: 8) {
                    Text("빈칸 \(no + 1)").font(.footnote.weight(.semibold)).foregroundStyle(Bq.muted)
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                        ForEach(options, id: \.self) { option in
                            let picked = answers.indices.contains(no) && answers[no] == option
                            Button { Task { await model.pick(blank: no, option: option) } } label: {
                                Text(QuizBlankText.choice(option, suffix: QuizBlankText.suffix(quiz, no)))
                                    .font(.system(size: scale.bodySize - 1, weight: picked ? .semibold : .regular))
                                    .foregroundStyle(picked ? Bq.onAccent : Bq.body)
                                    .frame(maxWidth: .infinity, minHeight: 46)
                                    .background(picked ? Bq.accent : Bq.card, in: RoundedRectangle(cornerRadius: 12))
                                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(picked ? Bq.accent : Bq.line, lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(picked ? .isSelected : [])
                            .accessibilityIdentifier("quiz.choice.\(no).\(options.firstIndex(of: option) ?? 0)")
                        }
                    }
                }
            }

            if let note { Text(note).font(.callout).foregroundStyle(Bq.bad) }

            // 확정안 B — 이 화면의 주 단추 한 곳에만 모서리 잎
            // 한 번 눌러 채점하는 문제는 고르기 전에 꺼진 단추 대신 할 일을 말한다. 고른 뒤(채점 중·실패)에는 단추가 나온다
            if QuizModel.tapSubmits(quiz), answers.allSatisfy({ $0 == nil }) {
                Text(QuizModel.tapSubmitsText).font(.body).foregroundStyle(Bq.muted)
                    .frame(maxWidth: .infinity)
                    .accessibilityIdentifier("quiz.tapSubmits")
            } else {
                submitButton(title: "제출하기", submitting: submitting, enabled: !answers.contains(where: { $0 == nil }))
                    .bqButtonLeaf()
            }

            // 「소리로 듣기」(2026-12-26) — 제출 단추 바로 아래. 서버가 listen 을 준 문제에서만 그려진다(암송에는 없다)
            QuizListenAid(model: model, title: quiz.reference.label, submitting: submitting).bqSwitchHidden("quizListen")
                .id(quiz.attemptId)
        }
    }

    private func recite(_ quiz: Quiz, answers: [String?], submitting: Bool, note: String?) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            QuizReferenceBadge(label: quiz.reference.label)
            OnboardingHint("quiz.recite")
            // 안드로이드 ReciteInput — 한 문장 「<구절> 말씀을 기억나는 대로 써 보세요.」
            Text("\(quiz.reference.label) 말씀을 기억나는 대로 써 보세요.")
                .font(.body).foregroundStyle(Bq.body)
                .frame(maxWidth: .infinity, alignment: .leading)
                .bqCard()

            if let d = model.draft {
                VStack(alignment: .leading, spacing: 8) {
                    Text(d.message).font(.callout).foregroundStyle(Bq.body)
                    switch d {
                    case .restored:
                        Button(DraftNotice.discardLabel) { model.discardDraft() }
                            .font(.callout).foregroundStyle(Bq.accentStrong)
                            .accessibilityIdentifier("recite.draft.discard")
                    case .offer:
                        HStack(spacing: 8) {
                            Button("불러오기") { model.restoreDraft() }.buttonStyle(SecondaryButtonStyle())
                                .accessibilityIdentifier("recite.draft.restore")
                            Button("버리기") { model.discardDraft() }.buttonStyle(SecondaryButtonStyle())
                                .accessibilityIdentifier("recite.draft.discard")
                        }
                    }
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Bq.softPanel, in: RoundedRectangle(cornerRadius: 16))
            }

            if !model.hints.words.isEmpty {
                Text("힌트: " + model.hints.words.joined(separator: " ") + " …")
                    .font(.system(size: scale.bodySize)).foregroundStyle(Bq.title)
                    .accessibilityIdentifier("recite.hint")
            }

            TextEditor(text: Binding(get: { model.reciteText }, set: { model.type($0) }))
                .font(.system(size: scale.bodySize + 1))
                .frame(minHeight: 140)
                .scrollContentBackground(.hidden)
                .padding(12)
                .background(Bq.softPanel, in: RoundedRectangle(cornerRadius: 20))
                .overlay(alignment: .topLeading) {
                    if model.reciteText.isEmpty {
                        Text("말씀을 입력하세요...").foregroundStyle(Bq.muted).padding(.horizontal, 17).padding(.vertical, 20).allowsHitTesting(false)
                    }
                }
                .overlay(RoundedRectangle(cornerRadius: 20).stroke(Bq.line, lineWidth: 2))
                .disabled(submitting)
                .accessibilityLabel("암송 입력")
                .accessibilityIdentifier("recite.input")

            if !model.hints.closed {
                Button {
                    Task { await model.hint() }
                } label: {
                    Text(ReciteHintRules.buttonLabel(busy: model.hints.busy, count: model.hints.count, limit: model.hints.limit))
                }
                .buttonStyle(SecondaryButtonStyle())
                .disabled(model.hints.busy || submitting)
                .accessibilityIdentifier("recite.hintButton")
            }
            if let n = model.hints.note { Text(n).font(.callout).foregroundStyle(Bq.amberFg) }
            if let note { Text(note).font(.callout).foregroundStyle(Bq.bad) }

            submitButton(title: "암송 제출하기", submitting: submitting, enabled: !model.reciteText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
    }

    private func submitButton(title: String, submitting: Bool, enabled: Bool) -> some View {
        Button {
            Task { await model.submit() }
        } label: {
            // 안드로이드 SubmitButton — 채점하는 동안 글자로 「채점 중…」
            Text(submitting ? "채점 중…" : title)
        }
        .buttonStyle(PrimaryButtonStyle())
        .disabled(submitting || !enabled)
        .accessibilityIdentifier("quiz.submit")
    }

    private func result(_ quiz: Quiz, _ grade: Grade, typed: String?) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            // 들어온 곳으로 돌아가기(말씀 순환 1-1) — 결과 맨 위 한 줄. 퀴즈를 띄운 시트·화면을 닫으면 그 자리다
            if let f = model.from, let label = LoopCopy.returnLabel[f] {
                Button(label) { Narrator.shared.stop(); dismiss() }
                    .buttonStyle(PrimaryButtonStyle())
                    .accessibilityIdentifier("quiz.return")
            }
            // 판정·점수·달란트 — 한 덩어리로 읽힌다(안드로이드 QuizScreen Result)
            VStack(spacing: 6) {
                // 채점 표시 — 빨간 동그라미(정답)·X(오답)를 0.45초 동안 긋는다(안드로이드 GradeMark). 문제마다 새로 긋는다
                GradeMarkView(correct: grade.isCorrect)
                    .id(quiz.attemptId)
                Text(grade.isCorrect ? "정답이에요!" : "아쉬워요")
                    .accessibilityIdentifier("quiz.result")
                    .font(Bq.display(26, relativeTo: .title2))
                    .foregroundStyle(grade.isCorrect ? Bq.good : Bq.muted)
                Text(QuizResultCopy.score(grade.score))
                    .font(Bq.display(30, relativeTo: .title))
                    .foregroundStyle(grade.isCorrect ? Bq.good : Bq.muted)
                    .accessibilityIdentifier("quiz.score")
                if let t = QuizResultCopy.talents(grade.talents) {
                    Text(t)
                        .font(.callout.weight(.semibold))
                        .foregroundStyle(Bq.accentStrong)
                        .padding(.horizontal, 14).padding(.vertical, 6)
                        .background(Bq.softPanel, in: Capsule())
                        .accessibilityIdentifier("quiz.talents")
                }
                // 「소리로 듣기」로 풀어 절반만 모였다 — 달란트를 받는 사람이 맞혔을 때만(서버가 이미 절반으로 준다)
                if QuizListenAidRules.showsResultLine(grade) {
                    Text(QuizListenAidRules.resultLine)
                        .font(.footnote)
                        .foregroundStyle(Bq.amberFg)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("quiz.listened")
                }
            }
            .frame(maxWidth: .infinity)
            if let line = QuizResultCopy.gardenLine(grade.garden) {
                Button(line.text) { Narrator.shared.stop(); PushRouter.shared.open(url: line.path) }
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(Bq.accentStrong)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .accessibilityIdentifier("quiz.garden")
            }
            QuizListenControls(verseId: grade.verseId, title: quiz.reference.label, text: grade.verseText, correct: grade.isCorrect).bqSwitchHidden("narration")
            // 채점 한마디 — 구절 상자 위 가운데(안드로이드 Result)
            if let feedback = grade.feedback, !feedback.isEmpty {
                Text(feedback).font(.body).foregroundStyle(Bq.body)
                    .multilineTextAlignment(.center).frame(maxWidth: .infinity)
            }
            VStack(alignment: .leading, spacing: 10) {
                Text("📖 \(quiz.reference.label)").font(.subheadline.weight(.semibold)).foregroundStyle(Bq.muted)
                Text(grade.verseText)
                    .font(.system(size: scale.bodySize))
                    .foregroundStyle(Bq.body)
                    .lineSpacing(6)
                    .textSelection(.enabled)
                if QuizResultCopy.showsTyped(recite: quiz.mode == "recite", score: grade.score, typed: typed), let typed {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("내가 쓴 말씀").font(.footnote.weight(.semibold)).foregroundStyle(Bq.muted)
                        Text(typed).font(.callout).foregroundStyle(Bq.body)
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Bq.softPanel, in: RoundedRectangle(cornerRadius: 12))
                }
            }
            .bqCard()

            // 암송 결과 — 우리 조에 들어봐 달라고 부탁하기(구독 회원·조원), 받은 피드백은 모임 화면에서
            if quiz.mode == "recite" {
                AskToListenCard(attemptId: quiz.attemptId) { p in Narrator.shared.stop(); PushRouter.shared.open(url: p) }
                    .id(quiz.attemptId)
            }

            // 답 비교 — 만점이 아닐 때만, 구절 상자·암송 부탁 아래(안드로이드 Result 순서). 번호는 목록 순서, 고른 답·정답에 알맞은 조사를 붙인다(answerLine)
            if QuizAnswerLine.shows(grade) {
                ForEach(Array((grade.blanks ?? []).enumerated()), id: \.offset) { i, b in
                    Text(QuizAnswerLine.line(i, b))
                        .font(.body)
                        .foregroundStyle(b.correct ? Bq.good : Bq.amberFg)
                        .accessibilityIdentifier("quiz.answer.\(i)")
                }
            }

            // 처음 심긴 결과에서 한 번 — 선물 카드를 알려 준다(안드로이드 QuizScreen·웹 result.garden?.event === "planted")
            OnboardingHint("quiz.firstResult", present: grade.garden?.event == "planted" && AppSwitches.shared.isOn("cardShare"))
            // 다음 한 걸음(말씀 순환 2-2) — 큰 단추 하나 + 「이 구절 더 보기」 + 다음 문제. 선물·해설·나눔은 구절 카드 안으로
            nextSteps(quiz, grade)
        }
    }

    static func step(from: String?, grade: Grade, commentaryOpened: Bool) -> NextStepKind {
        LoopRules.nextStep(from: from, gardenEvent: grade.garden?.event,
                           // 이번에 막 열매가 맺혔을 때만(웹 QuizClient·안드로이드 LoopUi 와 같은 기준) — 이미 맺은 열매의 복습마다 건네기를 권하지 않는다
                           fruit: grade.isCorrect && grade.garden?.event == "grown" && (grade.garden?.stage ?? 0) >= Garden.maxStage,
                           commentaryOpened: commentaryOpened, correct: grade.isCorrect)
    }

    private func cardTarget(_ quiz: Quiz, _ grade: Grade, expand: VerseCardAction?) -> VerseCardTarget {
        VerseCardTarget(verseId: grade.verseId, reference: quiz.reference.label, text: grade.verseText,
                        stage: grade.garden?.event == "none" ? nil : grade.garden?.stage, nextReviewAt: grade.garden?.nextReviewAt, expand: expand)
    }

    @ViewBuilder private func nextSteps(_ quiz: Quiz, _ grade: Grade) -> some View {
        let kind = Self.step(from: model.from, grade: grade, commentaryOpened: model.commentaryOpened)
        VStack(spacing: 10) {
            if kind != .give || AppSwitches.shared.isOn("cardShare"), let action = LoopRules.cardAction(kind), let label = LoopCopy.nextStepLabel[kind] {
                Button(label) { card = cardTarget(quiz, grade, expand: action) }
                    .buttonStyle(PrimaryButtonStyle())
                    .accessibilityIdentifier("quiz.step.\(kind.rawValue)")
            }
            VerseCardMoreButton { card = cardTarget(quiz, grade, expand: nil) }
            // 결과의 「다음 문제」는 늘 채운 녹색 단추(안드로이드 NextButton(result = true) — 큰 단추가 하나 더 있어도 같다)
            Button(LoopCopy.nextStepLabel[.next] ?? "다음 문제") { Narrator.shared.stop(); Task { await model.next() } }
                .buttonStyle(PrimaryButtonStyle())
                .accessibilityIdentifier("quiz.next")
        }
    }

    /// 실패 — 문장 하나와 단추 하나(안드로이드 Message: 제목 없이 가운데)
    private func notice(message: String) -> some View {
        VStack(spacing: 16) {
            Text(message).font(.body).foregroundStyle(Bq.body).multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .accessibilityIdentifier("quiz.failed")
            // 고른 절에 빈칸 문제가 없으면 같은 절을 암송으로(안드로이드 「암송으로 외우기」)
            if let v = model.reciteFallback {
                Button("암송으로 외우기") { Task { await model.reciteVerse(v) } }
                    .buttonStyle(SecondaryButtonStyle())
                    .accessibilityIdentifier("quiz.reciteFallback")
            } else {
                Button("다시 시도") { Task { await model.next() } }
                    .buttonStyle(SecondaryButtonStyle())
            }
        }
        .bqCard()
    }

    /// 하루 한도 — 같은 차단을 되풀이하지 않게 「다시 시도」 대신 정원으로. 무료 회원에게만 구독 안내(안드로이드 QuizScreen Limit)
    private func limitNotice(_ message: String) -> some View {
        VStack(spacing: 16) {
            Text(message).font(.body).foregroundStyle(Bq.body).multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .accessibilityIdentifier("quiz.limit.message")
            Button(QuizLimitCopy.gardenAction) { Narrator.shared.stop(); PushRouter.shared.open(url: "/garden") }
                .buttonStyle(SecondaryButtonStyle())
                .accessibilityIdentifier("quiz.limit.garden")
            // 안드로이드 「오늘 남은 횟수 자세히 보기」 — 첫 화면(/)으로
            Button(QuizLimitCopy.detailsLink) { Narrator.shared.stop(); PushRouter.shared.open(url: QuizLimitCopy.detailsPath) }
                .font(.callout.weight(.semibold))
                .foregroundStyle(Bq.accentStrong)
                .frame(minHeight: 44)
                .accessibilityIdentifier("quiz.limit.details")
            LimitSubscribe(free: model.limitFree)
        }
        .bqCard()
    }
}

/// 한도 문장 바로 아래 가운데 — 무료 회원이고 앱 안 구독을 팔 수 있을 때만 문장과 단추
private struct LimitSubscribe: View {
    let free: Bool?
    @ObservedObject private var gate = SubscribeAvailability.shared

    var body: some View {
        if QuizLimitCopy.showsSubscribe(free: free, available: gate.available) {
            VStack(spacing: 8) {
                Text(QuizLimitCopy.subscribeLine).font(.callout).foregroundStyle(Bq.muted).multilineTextAlignment(.center)
                SubscribeCta(from: "quiz", strong: true)
            }
            .frame(maxWidth: .infinity)
        }
    }
}

extension QuizModel {
    /// 「오늘의 진행」 숫자 — 문제·결과 화면에서만(안드로이드 TodayProgress)
    var todayProgress: Int? {
        switch state {
        case .question(let q, _, _, _): return q.todayCount ?? 0
        case .result(let q, _, _): return q.todayCount ?? 0
        default: return nil
        }
    }
}
