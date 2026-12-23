import SwiftUI

/// 「오늘의 성경 상식」 홈 카드(2026-12-23 사용자 결정, 1.2.3) — 웹 components/DailyTrivia.tsx · 안드로이드 DailyTrivia.kt 와 같은 계약.
/// GET /api/trivia/today 가 enabled 가 아니면 아무것도 그리지 않는다(서버 스위치 daily_trivia 기본 꺼짐).
/// 답하면 POST /api/trivia/answer 가 정답·해설·근거 절을 준다. 오늘 푼 결과는 이 기기에 기억한다(UserDefaults dailyTrivia.*).
struct TriviaToday: Decodable, Equatable {
    var enabled: Bool
    var date: String?
    var id: String?
    var question: String?
    var choices: [String]?
}

struct TriviaVerse: Codable, Equatable { var id: Int; var verse: Int; var text: String }

struct TriviaResult: Codable, Equatable {
    var correct: Bool
    var answer: String
    var explain: String
    var ref: String
    var verses: [TriviaVerse]
    var nextVerseId: Int?
    var choice: String?
}

enum DailyTriviaStore {
    static let prefix = "dailyTrivia."
    static func key(_ date: String, _ id: String) -> String { "\(prefix)\(date)_\(id)" }
    static func load(_ date: String, _ id: String, defaults: UserDefaults = .standard) -> TriviaResult? {
        defaults.data(forKey: key(date, id)).flatMap { try? JSONDecoder().decode(TriviaResult.self, from: $0) }
    }
    static func save(_ r: TriviaResult, date: String, id: String, defaults: UserDefaults = .standard) {
        // 오늘 것만 남긴다
        for k in defaults.dictionaryRepresentation().keys where k.hasPrefix(prefix) { defaults.removeObject(forKey: k) }
        if let d = try? JSONEncoder().encode(r) { defaults.set(d, forKey: key(date, id)) }
    }
    /// 보기 칸의 모양 — 아직(0)·정답(1)·내가 고른 오답(2)·나머지(3)
    static func tone(_ r: TriviaResult?, _ choice: String) -> Int {
        guard let r else { return 0 }
        if choice == r.answer { return 1 }
        if choice == r.choice { return 2 }
        return 3
    }
}

@MainActor
final class DailyTriviaModel: ObservableObject {
    static let shared = DailyTriviaModel()
    @Published private(set) var today: TriviaToday?
    @Published private(set) var result: TriviaResult?
    @Published private(set) var busy = false
    @Published private(set) var error: String?

    func load() async {
        guard case .ok(_, let data) = await ApiClient.shared.get("/api/trivia/today"),
              let t = ApiClient.decode(TriviaToday.self, data) else { return }
        today = t
        if t.enabled, let d = t.date, let i = t.id { result = DailyTriviaStore.load(d, i) }
    }

    func answer(_ choice: String) async {
        guard !busy, result == nil, let t = today, t.enabled, let d = t.date, let i = t.id else { return }
        busy = true; error = nil
        defer { busy = false }
        switch await ApiClient.shared.postJSON("/api/trivia/answer", ["date": d, "id": i, "choice": choice]) {
        case .ok(_, let data):
            guard var r = ApiClient.decode(TriviaResult.self, data) else { error = "채점하지 못했어요. 홈을 새로 열어 주세요."; return }
            r.choice = choice
            result = r
            DailyTriviaStore.save(r, date: d, id: i)
        case .http(_, let e): error = e?.error ?? "채점하지 못했어요. 홈을 새로 열어 주세요."
        case .network: error = "연결이 끊겼어요. 다시 눌러 주세요."
        }
    }
}

struct DailyTriviaCard: View {
    @ObservedObject var model: DailyTriviaModel = .shared
    let go: (String) -> Void

    var body: some View {
        if let t = model.today, t.enabled, let q = t.question, let choices = t.choices, choices.count == 4 {
            VStack(alignment: .leading, spacing: 10) {
                Text("💡 오늘의 성경 상식").font(.subheadline.weight(.bold)).foregroundColor(Bq.accent)
                Text(q).font(Bq.display(18, relativeTo: .headline)).foregroundColor(Bq.title).accessibilityAddTraits(.isHeader)
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                    ForEach(choices, id: \.self) { c in choiceButton(c) }
                }
                if let e = model.error { Text(e).font(.footnote).foregroundColor(Bq.bad) }
                if let r = model.result { resultBox(r) }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .bqCard()
            .accessibilityIdentifier("home.dailyTrivia")
        }
    }

    private func choiceButton(_ c: String) -> some View {
        let tone = DailyTriviaStore.tone(model.result, c)
        let fg: Color = tone == 1 ? Bq.good : tone == 2 ? Bq.bloom : tone == 3 ? Bq.muted : Bq.title
        let bg: Color = tone == 1 ? Bq.leaf : tone == 2 ? Bq.bloomSoft : Bq.paper
        let stroke: Color = tone == 1 ? Bq.accent : tone == 2 ? Bq.bloom.opacity(0.5) : Bq.line
        return Button { Task { await model.answer(c) } } label: {
            Text((tone == 1 ? "✓ " : tone == 2 ? "✗ " : "") + c)
                .font(tone == 1 ? .body.weight(.bold) : .body)
                .foregroundColor(fg)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, minHeight: 48)
                .padding(.horizontal, 8)
                .background(bg, in: RoundedRectangle(cornerRadius: 16))
                .overlay(RoundedRectangle(cornerRadius: 16).stroke(stroke, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .disabled(model.busy || model.result != nil)
    }

    private func resultBox(_ r: TriviaResult) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(r.correct ? "정답이에요! 🎉" : "정답은 「\(r.answer)」예요.").font(.body.weight(.bold)).foregroundColor(Bq.accentStrong)
            Text(r.explain).font(.body).foregroundColor(Bq.body)
            if !r.verses.isEmpty {
                Text(r.verses.map { "\($0.verse) \($0.text)" }.joined(separator: " ")).font(Bq.display(16, relativeTo: .body)).foregroundColor(Bq.title)
                Text("\(r.ref) (개역개정)").font(.footnote).foregroundColor(Bq.muted)
            }
            if let id = r.nextVerseId {
                Button("이 구절로 빈칸 문제 풀기 →") { go("/?verse=\(id)") }.buttonStyle(PrimaryButtonStyle())
            }
            Text("내일 새 문제가 나와요").font(.footnote).foregroundColor(Bq.muted).frame(maxWidth: .infinity)
        }
        .padding(12)
        .background(Bq.softPanel, in: RoundedRectangle(cornerRadius: 16))
        .accessibilityElement(children: .contain)
    }
}
