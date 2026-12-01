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
enum QuizRetry {
    static let max = 2
    static func delaySeconds(status: Int, attempt: Int) -> Double? {
        status == 429 && attempt < max ? Double(attempt + 1) : nil
    }
}

/// 다른 화면에서 들어온 첫 문제(오답 노트 「다시 풀기」). 한 번 쓰고 버린다.
enum QuizEntry: Equatable {
    case retry(verseId: Int)
    /// 그 구절을 암송 모드로(여정·모임의 「이 절 암송하기」 — 안드로이드 /?retry=&mode=recite)
    case recite(verseId: Int)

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
    /// 들어온 곳(릴레이·이번 주 계획·여정·서재 코스) — 다음 문제로 넘어가도 그대로 남아 결과마다 돌아가기를 보인다(말씀 순환 1-1)
    let from: String?
    /// 이 구절의 해설을 이 자격으로 연 적이 있는가(단말 저장본) — 「다음 한 걸음」 규칙
    @Published private(set) var commentaryOpened = false
    private let api: ApiClient
    private var request = 0
    private var started = false
    private var pendingEntry: QuizEntry?

    init(api: ApiClient = .shared, entry: QuizEntry? = nil, from: String? = nil) {
        self.api = api
        self.from = LoopRules.from(from)
        pendingEntry = entry
        let saved = UserDefaults.standard.string(forKey: "quizMode")
        // 오답 다시 풀기는 빈칸 문제다 — 저장된 모드(암송)와 무관하게
        switch entry {
        case .recite?: mode = "recite"
        case .retry?: mode = "quiz"
        case nil: mode = saved == "recite" ? "recite" : "quiz"
        }
    }

    func start() async {
        guard !started else { return }
        started = true
        // 처음 여는 것이라 resume — 직전에 받고 안 푼 문제가 있으면 서버가 그 문제를 돌려준다.
        await next(resume: true)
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
        var body: [String: Any] = ["mode": mode]
        let entry = pendingEntry
        pendingEntry = nil
        if case .retry(let verseId) = entry { body["verseId"] = verseId }
        else if case .recite(let verseId) = entry { body["verseId"] = verseId }
        else if resume && mode == "quiz" { body["resume"] = true }
        var issued = await api.postJSON("/api/quiz", body)
        var attempt = 0
        while case .http(let status, _) = issued, let wait = QuizRetry.delaySeconds(status: status, attempt: attempt) {
            attempt += 1
            try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000))
            guard mine == request else { return }
            issued = await api.postJSON("/api/quiz", body)
        }
        guard mine == request else { return }
        switch issued {
        case .ok(_, let data):
            guard let quiz = ApiClient.decode(Quiz.self, data) else { state = .failed(Self.generic); return }
            if quiz.mode == "recite" {
                hints = ReciteHints(limit: quiz.hintLimit ?? 0)
                state = .question(quiz, answers: [nil], submitting: false, note: nil)
            } else if let choices = quiz.choices, !choices.isEmpty {
                state = .question(quiz, answers: Array(repeating: nil, count: choices.count), submitting: false, note: nil)
            } else {
                state = .failed(Self.generic)
            }
        case .http(let status, let err):
            state = failure(status: status, err: err, grading: false)
        case .network(let message):
            state = .failed(message)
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

    func type(_ text: String) {
        guard case .question(let quiz, _, let submitting, _) = state, quiz.mode == "recite", !submitting else { return }
        state = .question(quiz, answers: [text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : text], submitting: false, note: nil)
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
        case .http(let status, _):
            if status == 409 { hints.closed = true; hints.note = "힌트는 여기까지예요(\(hints.limit)회). 남은 부분은 기억을 더듬어 써 보세요." }
            else if status == 429 { hints.note = "요청이 많아요. 잠시 후 다시 눌러 주세요." }
            else { hints.note = Self.hintFail }
        case .network(let m):
            hints.note = m
        }
    }

    func submit() async {
        guard case .question(let quiz, let answers, let submitting, _) = state, !submitting, !answers.contains(where: { $0 == nil }) else { return }
        let mine = request
        state = .question(quiz, answers: answers, submitting: true, note: nil)
        let r = await api.postJSON("/api/grade", ["attemptId": quiz.attemptId, "answers": answers.compactMap { $0 }])
        guard mine == request else { return }
        switch r {
        case .ok(_, let data):
            if let grade = ApiClient.decode(Grade.self, data) {
                refreshCommentaryOpened(grade.verseId)
                state = .result(quiz, grade, typed: quiz.mode == "recite" ? answers.first ?? nil : nil)
                // 설정의 소리 스위치(모두 기본 꺼짐) — 채점 효과음·말씀 자동 낭독
                if grade.isCorrect { Sfx.playCorrect() } else { Sfx.playWrong() }
                if SoundPrefs.tts {
                    Narrator.shared.play(verses: [(grade.verseId, TTSPath.quiz(grade.verseId))], title: quiz.reference.label)
                }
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

struct QuizView: View {
    @StateObject private var model: QuizModel
    @Environment(\.textScale) private var scale
    @State private var typed = ""
    @State private var card: VerseCardTarget?
    @Environment(\.dismiss) private var dismiss
    /** 오답 다시 풀기처럼 다른 화면이 띄운 퀴즈 — 바깥이 NavigationStack 을 준다 */
    private let embedded: Bool
    /** 빈칸/암송 전환 — 오늘의 문제일 때만. 특정 구절로 들어온 문제(다시 풀기·암송하기)는 입구가 모드를 정한다 */
    private let showsModePicker: Bool

    /// embedded: 바깥이 NavigationStack 을 줄 때 true(홈에서 띄운 퀴즈·오답 다시 풀기). 주지 않으면 entry 가 있을 때만 true.
    /// from: 들어온 곳(relay·weekly-plan·journey·library) — 결과 맨 위에 돌아가기 한 줄
    init(entry: QuizEntry? = nil, embedded: Bool? = nil, from: String? = nil) {
        _model = StateObject(wrappedValue: QuizModel(entry: entry, from: from))
        self.embedded = embedded ?? (entry != nil)
        showsModePicker = entry == nil
    }

    var body: some View {
        if embedded { page } else { NavigationStack { page } }
    }

    private var page: some View {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if showsModePicker {
                    Picker("모드", selection: Binding(get: { model.mode }, set: { m in Task { await model.setMode(m) } })) {
                        Text("빈칸 퀴즈").tag("quiz")
                        Text("암송 모드").tag("recite")
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("quiz.mode")
                    }
                    content
                    CopyrightFooter()
                }
                .padding(16)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Bq.page.ignoresSafeArea())
            .navigationTitle(model.mode == "recite" ? "암송" : "빈칸 퀴즈")
            .navigationBarTitleDisplayMode(.inline)
            .task { await model.start() }
            .onChange(of: model.state) { s in if case .loading = s { typed = "" } }
            .sheet(item: $card, onDismiss: {
                if case .result(_, let g, _) = model.state { model.refreshCommentaryOpened(g.verseId) }
            }) { t in
                VerseCardSheet(target: t, memorize: { v in Narrator.shared.stop(); Task { await model.retry(verseId: v) } }, close: { card = nil })
            }
    }

    @ViewBuilder private var content: some View {
        switch model.state {
        case .loading:
            ProgressView("문제를 준비하고 있어요")
                .frame(maxWidth: .infinity, minHeight: 240)
        case .question(let quiz, let answers, let submitting, let note):
            if quiz.mode == "recite" {
                recite(quiz, answers: answers, submitting: submitting, note: note)
            } else {
                question(quiz, answers: answers, submitting: submitting, note: note)
            }
        case .result(let quiz, let grade, let typed):
            result(quiz, grade, typed: typed)
        case .limit(let message):
            notice(title: "오늘은 여기까지예요", message: message)
        case .failed(let message):
            notice(title: "잠시 문제가 생겼어요", message: message)
        }
    }

    private func question(_ quiz: Quiz, answers: [String?], submitting: Bool, note: String?) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 12) {
                Text(quiz.reference.label)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Bq.muted)
                FlowLayout(spacing: 5, lineSpacing: 10) {
                    ForEach(Array(tokenize(quiz.maskedText).enumerated()), id: \.offset) { _, token in
                        switch token {
                        case .word(let w):
                            Text(w).font(.system(size: scale.bodySize)).foregroundStyle(Bq.body)
                        case .hole(let no, let tail):
                            HStack(spacing: 0) {
                                Text(answers.indices.contains(no) ? (answers[no] ?? "  \(no + 1)  ") : "  \(no + 1)  ")
                                    .font(.system(size: scale.bodySize, weight: .semibold))
                                    .foregroundStyle(Bq.accentStrong)
                                    .padding(.horizontal, 6).padding(.vertical, 2)
                                    .background(Bq.softPanel, in: RoundedRectangle(cornerRadius: 6))
                                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(Bq.accent, style: StrokeStyle(lineWidth: 1, dash: [3])))
                                Text(tail).font(.system(size: scale.bodySize)).foregroundStyle(Bq.body)
                            }
                            .accessibilityLabel("빈칸 \(no + 1)" + (answers.indices.contains(no) ? (answers[no].map { ", \($0)" } ?? "") : ""))
                        }
                    }
                }
            }
            .bqCard()

            ForEach(Array((quiz.choices ?? []).enumerated()), id: \.offset) { no, options in
                VStack(alignment: .leading, spacing: 8) {
                    Text("빈칸 \(no + 1)").font(.footnote.weight(.semibold)).foregroundStyle(Bq.muted)
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                        ForEach(options, id: \.self) { option in
                            let picked = answers.indices.contains(no) && answers[no] == option
                            Button { model.choose(blank: no, option: option) } label: {
                                Text(option)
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

            submitButton(title: "채점하기", submitting: submitting, enabled: !answers.contains(where: { $0 == nil }))

            if let count = quiz.todayCount, count > 0 {
                Text("오늘 \(count)번째 문제").font(.footnote).foregroundStyle(Bq.muted).frame(maxWidth: .infinity)
            }
        }
    }

    private func recite(_ quiz: Quiz, answers: [String?], submitting: Bool, note: String?) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            OnboardingHint("quiz.recite")
            VStack(alignment: .leading, spacing: 8) {
                Text(quiz.reference.label).font(Bq.display(22, relativeTo: .title2)).foregroundStyle(Bq.title)
                Text("말씀을 기억나는 대로 써 보세요.")
                    .font(.callout).foregroundStyle(Bq.body)
            }
            .bqCard()

            if !model.hints.words.isEmpty {
                Text("힌트: " + model.hints.words.joined(separator: " ") + " …")
                    .font(.system(size: scale.bodySize)).foregroundStyle(Bq.title)
                    .accessibilityIdentifier("recite.hint")
            }

            TextEditor(text: $typed)
                .font(.system(size: scale.bodySize + 1))
                .frame(minHeight: 140)
                .scrollContentBackground(.hidden)
                .padding(12)
                .background(Bq.softPanel, in: RoundedRectangle(cornerRadius: 20))
                .overlay(alignment: .topLeading) {
                    if typed.isEmpty {
                        Text("말씀을 입력하세요...").foregroundStyle(Bq.muted).padding(.horizontal, 17).padding(.vertical, 20).allowsHitTesting(false)
                    }
                }
                .overlay(RoundedRectangle(cornerRadius: 20).stroke(Bq.line, lineWidth: 2))
                .disabled(submitting)
                .onChange(of: typed) { model.type($0) }
                .accessibilityLabel("암송 입력")
                .accessibilityIdentifier("recite.input")

            if !model.hints.closed {
                Button {
                    Task { await model.hint() }
                } label: {
                    Text(model.hints.busy ? "힌트 받는 중…" : "다음 어절 힌트 · \(model.hints.count)/\(model.hints.limit > 0 ? String(model.hints.limit) : "?")")
                }
                .buttonStyle(SecondaryButtonStyle())
                .disabled(model.hints.busy || submitting)
                .accessibilityIdentifier("recite.hintButton")
            }
            if let n = model.hints.note { Text(n).font(.callout).foregroundStyle(Bq.amberFg) }
            if let note { Text(note).font(.callout).foregroundStyle(Bq.bad) }

            submitButton(title: "암송 제출하기", submitting: submitting, enabled: !typed.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
    }

    private func submitButton(title: String, submitting: Bool, enabled: Bool) -> some View {
        Button {
            Task { await model.submit() }
        } label: {
            if submitting { ProgressView().tint(Bq.onAccent) } else { Text(title) }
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
            VStack(alignment: .leading, spacing: 10) {
                Text(grade.isCorrect ? "정답이에요" : "아쉬워요, 다시 새겨 봐요")
                    .accessibilityIdentifier("quiz.result")
                    .font(Bq.display(24, relativeTo: .title2))
                    .foregroundStyle(grade.isCorrect ? Bq.good : Bq.bad)
                HStack {
                    Text(quiz.reference.label).font(.subheadline.weight(.semibold)).foregroundStyle(Bq.muted)
                    Spacer()
                    if quiz.mode == "recite" { Text("\(grade.score)점").font(.subheadline.weight(.semibold)).foregroundStyle(Bq.accentStrong) }
                }
                Text(grade.verseText)
                    .font(.system(size: scale.bodySize))
                    .foregroundStyle(Bq.body)
                    .lineSpacing(6)
                    .textSelection(.enabled)
                if let typed, !typed.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("내가 쓴 말씀").font(.footnote.weight(.semibold)).foregroundStyle(Bq.muted)
                        Text(typed).font(.callout).foregroundStyle(Bq.body)
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Bq.softPanel, in: RoundedRectangle(cornerRadius: 12))
                }
                ForEach(Array((grade.blanks ?? []).enumerated()), id: \.offset) { i, b in
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Image(systemName: b.correct ? "checkmark.circle.fill" : "xmark.circle.fill")
                            .foregroundStyle(b.correct ? Bq.good : Bq.bad)
                        Text("빈칸 \(i + 1): \(b.stem)").foregroundStyle(Bq.body)
                        if !b.correct, let mine = b.userAnswer, !mine.isEmpty {
                            Text("(고른 답 \(mine))").foregroundStyle(Bq.muted)
                        }
                    }
                    .font(.callout)
                }
                if let feedback = grade.feedback, !feedback.isEmpty {
                    Text(feedback).font(.callout).foregroundStyle(Bq.muted)
                }
                ListenButton(verseId: grade.verseId, title: quiz.reference.label)
            }
            .bqCard()

            // 처음 심긴 결과에서 한 번 — 선물 카드를 알려 준다(안드로이드 QuizScreen·웹 result.garden?.event === "planted")
            OnboardingHint("quiz.firstResult", present: grade.garden?.event == "planted")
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
            if let action = LoopRules.cardAction(kind), let label = LoopCopy.nextStepLabel[kind] {
                Button(label) { card = cardTarget(quiz, grade, expand: action) }
                    .buttonStyle(PrimaryButtonStyle())
                    .accessibilityIdentifier("quiz.step.\(kind.rawValue)")
            }
            VerseCardMoreButton { card = cardTarget(quiz, grade, expand: nil) }
            if kind == .next {
                Button(LoopCopy.nextStepLabel[.next] ?? "다음 문제") { Narrator.shared.stop(); Task { await model.next() } }
                    .buttonStyle(PrimaryButtonStyle())
                    .accessibilityIdentifier("quiz.next")
            } else {
                Button(LoopCopy.nextStepLabel[.next] ?? "다음 문제") { Narrator.shared.stop(); Task { await model.next() } }
                    .buttonStyle(SecondaryButtonStyle())
                    .accessibilityIdentifier("quiz.next")
            }
        }
    }

    private func notice(title: String, message: String) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(Bq.display(22, relativeTo: .title2)).foregroundStyle(Bq.title)
            Text(message).font(.callout).foregroundStyle(Bq.body)
            Button("다시 시도") { Task { await model.next() } }
                .buttonStyle(SecondaryButtonStyle())
        }
        .bqCard()
    }
}
