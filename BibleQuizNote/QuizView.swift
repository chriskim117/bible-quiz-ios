import SwiftUI

enum QuizState: Equatable {
    case loading
    case question(Quiz, answers: [String?], submitting: Bool, note: String?)
    case result(Quiz, Grade)
    case limit(String)
    case failed(String)
}

/// 웹 lib/quiz-retry.ts 와 같은 규칙 — 429 면 1초·2초 두 번까지 조용히 다시, 그 뒤엔 문구
enum QuizRetry {
    static let max = 2
    static func delaySeconds(status: Int, attempt: Int) -> Double? {
        status == 429 && attempt < max ? Double(attempt + 1) : nil
    }
}

/// 오늘의 빈칸 퀴즈(무료 경로). 출제 POST /api/quiz, 채점 POST /api/grade — 안드로이드 QuizViewModel 과 같은 계약.
@MainActor
final class QuizModel: ObservableObject {
    static let generic = "문제를 불러오지 못했어요. 잠시 후 다시 시도해 주세요."

    @Published private(set) var state: QuizState = .loading
    private let api: ApiClient
    private var request = 0
    private var started = false

    init(api: ApiClient = .shared) { self.api = api }

    func start() async {
        guard !started else { return }
        started = true
        // 처음 여는 것이라 resume — 직전에 받고 안 푼 문제가 있으면 서버가 그 문제를 돌려준다.
        await next(resume: true)
    }

    func next(resume: Bool = false) async {
        request += 1
        let mine = request
        state = .loading
        var body: [String: Any] = ["mode": "quiz"]
        if resume { body["resume"] = true }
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
            if let quiz = ApiClient.decode(Quiz.self, data), let choices = quiz.choices, !choices.isEmpty, quiz.mode != "recite" {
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

    func choose(blank no: Int, option: String) {
        guard case .question(let quiz, var answers, let submitting, _) = state, !submitting, answers.indices.contains(no) else { return }
        answers[no] = option
        state = .question(quiz, answers: answers, submitting: false, note: nil)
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
                state = .result(quiz, grade)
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
    @StateObject private var model = QuizModel()
    @Environment(\.textScale) private var scale

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    content
                    CopyrightFooter()
                }
                .padding(16)
            }
            .background(Bq.page.ignoresSafeArea())
            .navigationTitle("빈칸 퀴즈")
            .navigationBarTitleDisplayMode(.inline)
            .task { await model.start() }
        }
    }

    @ViewBuilder private var content: some View {
        switch model.state {
        case .loading:
            ProgressView("문제를 준비하고 있어요")
                .frame(maxWidth: .infinity, minHeight: 240)
        case .question(let quiz, let answers, let submitting, let note):
            question(quiz, answers: answers, submitting: submitting, note: note)
        case .result(let quiz, let grade):
            result(quiz, grade)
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

            Button {
                Task { await model.submit() }
            } label: {
                if submitting { ProgressView().tint(Bq.onAccent) } else { Text("채점하기") }
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(submitting || answers.contains(where: { $0 == nil }))
            .accessibilityIdentifier("quiz.submit")

            if let count = quiz.todayCount, count > 0 {
                Text("오늘 \(count)번째 문제").font(.footnote).foregroundStyle(Bq.muted).frame(maxWidth: .infinity)
            }
        }
    }

    private func result(_ quiz: Quiz, _ grade: Grade) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 10) {
                Text(grade.isCorrect ? "정답이에요" : "아쉬워요, 다시 새겨 봐요")
                    .accessibilityIdentifier("quiz.result")
                    .font(Bq.display(24, relativeTo: .title2))
                    .foregroundStyle(grade.isCorrect ? Bq.good : Bq.bad)
                Text(quiz.reference.label).font(.subheadline.weight(.semibold)).foregroundStyle(Bq.muted)
                Text(grade.verseText)
                    .font(.system(size: scale.bodySize))
                    .foregroundStyle(Bq.body)
                    .lineSpacing(6)
                    .textSelection(.enabled)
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
            }
            .bqCard()

            Button("다음 문제") { Task { await model.next() } }
                .buttonStyle(PrimaryButtonStyle())
                .accessibilityIdentifier("quiz.next")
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
