import SwiftUI

// GET /api/stats?page= — 안드로이드 StatsScreens.kt StatsReply 와 같은 모양. 손님도 이 기기 기록으로 받는다.
struct StatsSummary: Decodable, Equatable { var total = 0; var correct = 0; var avgScore = 0 }
struct BookStat: Decodable, Equatable, Identifiable { let bookId: Int; let name: String; let total: Int; let correct: Int; let avgScore: Int; var id: Int { bookId } }
struct WrongNote: Decodable, Equatable, Identifiable {
    let verseId: Int
    let reference: String
    let text: String
    var stems: [String]? = nil
    var userAnswers: [String]? = nil
    var score: Int? = nil
    var id: Int { verseId }
}
struct WrongPage: Decodable, Equatable { var total = 0; var page = 0; var pageSize = 10; var rows: [WrongNote] = [] }
struct StatsReply: Decodable, Equatable {
    var balance: Int? = nil
    var attendedToday: Bool? = nil
    var attendanceDates: [String]? = nil
    var summary: StatsSummary? = nil
    var books: [BookStat]? = nil
    var wrong: WrongPage? = nil
}

@MainActor
final class StatsModel: ObservableObject {
    @Published var data: StatsReply?
    @Published var error: String?
    @Published var page = 0

    func load(page: Int = 0) async {
        error = nil
        switch await ApiClient.shared.get("/api/stats?page=\(max(page, 0))") {
        case .ok(_, let d):
            if let r = ApiClient.decode(StatsReply.self, d) { data = r; self.page = page } else { error = "기록을 읽지 못했어요." }
        case .http(_, let err): error = err?.error ?? "기록을 불러오지 못했어요. 잠시 후 다시 시도해 주세요."
        case .network(let m): error = m
        }
    }
}

struct StatsView: View {
    @StateObject private var model = StatsModel()
    @State private var retry: WrongNote?
    /** 정원 화면 안에서 열 때 — 바깥 NavigationStack 을 쓴다 */
    var embedded = false

    var body: some View {
        if embedded { page } else { NavigationStack { page } }
    }

    private var page: some View {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if let d = model.data {
                        summary(d)
                        books(d.books ?? [])
                        wrong(d.wrong ?? WrongPage())
                    } else if let e = model.error {
                        Text(e).foregroundStyle(Bq.body).bqCard()
                        Button("다시 시도") { Task { await model.load() } }.buttonStyle(SecondaryButtonStyle())
                    } else {
                        ProgressView("기록을 불러오고 있어요").frame(maxWidth: .infinity, minHeight: 200)
                    }
                }
                .padding(16)
            }
            .background(Bq.page.ignoresSafeArea())
            .navigationTitle("내 기록")
            .task { await model.load(page: model.page) }
            .refreshable { await model.load(page: model.page) }
            .sheet(item: $retry, onDismiss: { Task { await model.load(page: model.page) } }) { note in
                NavigationStack {
                    QuizView(entry: .retry(verseId: note.verseId))
                        .toolbar { ToolbarItem(placement: .cancellationAction) { Button("닫기") { retry = nil } } }
                }
            }
    }

    private func summary(_ d: StatsReply) -> some View {
        let s = d.summary ?? StatsSummary()
        return VStack(alignment: .leading, spacing: 12) {
            Text("지금까지").font(Bq.display(20, relativeTo: .title3)).foregroundStyle(Bq.title)
            HStack(spacing: 10) {
                tile("푼 문제", "\(s.total)")
                tile("맞힌 문제", "\(s.correct)")
                tile("평균 점수", "\(s.avgScore)")
            }
            HStack(spacing: 10) {
                tile("달란트", "\(d.balance ?? 0)")
                tile("출석한 날", "\(d.attendanceDates?.count ?? 0)")
                tile("오늘 출석", d.attendedToday == true ? "했어요" : "아직")
            }
        }
        .bqCard()
    }

    private func tile(_ label: String, _ value: String) -> some View {
        VStack(spacing: 4) {
            Text(value).font(.title3.weight(.semibold)).foregroundStyle(Bq.accentStrong)
            Text(label).font(.footnote).foregroundStyle(Bq.muted)
        }
        .frame(maxWidth: .infinity, minHeight: 64)
        .background(Bq.softPanel, in: RoundedRectangle(cornerRadius: 12))
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private func books(_ list: [BookStat]) -> some View {
        if !list.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text("책별 기록").font(Bq.display(20, relativeTo: .title3)).foregroundStyle(Bq.title)
                ForEach(list) { b in
                    HStack {
                        Text(b.name).foregroundStyle(Bq.body)
                        Spacer()
                        Text("\(b.correct)/\(b.total) · 평균 \(b.avgScore)점").font(.callout).foregroundStyle(Bq.muted)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            .bqCard()
        }
    }

    private func wrong(_ w: WrongPage) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("오답 노트").font(Bq.display(20, relativeTo: .title3)).foregroundStyle(Bq.title)
            if w.rows.isEmpty {
                Text(w.total == 0 ? "틀린 문제가 아직 없어요. 퀴즈를 풀면 여기에 모여요." : "이 쪽에는 오답이 없어요.")
                    .font(.callout).foregroundStyle(Bq.muted)
            }
            ForEach(w.rows) { n in
                VStack(alignment: .leading, spacing: 6) {
                    Text(n.reference).font(.subheadline.weight(.semibold)).foregroundStyle(Bq.muted)
                    Text(n.text).font(.callout).foregroundStyle(Bq.body)
                    if let stems = n.stems, !stems.isEmpty {
                        Text("정답: " + stems.joined(separator: ", ")).font(.footnote).foregroundStyle(Bq.good)
                    }
                    Button("다시 풀기") { retry = n }
                        .font(.callout.weight(.semibold))
                        .foregroundStyle(Bq.accentStrong)
                        .accessibilityIdentifier("stats.retry.\(n.verseId)")
                }
                .padding(.vertical, 6)
                Divider()
            }
            let pages = max(1, (w.total + max(w.pageSize, 1) - 1) / max(w.pageSize, 1))
            if pages > 1 {
                HStack {
                    Button("이전") { Task { await model.load(page: w.page - 1) } }.disabled(w.page <= 0)
                    Spacer()
                    Text("\(w.page + 1) / \(pages)").font(.footnote).foregroundStyle(Bq.muted)
                    Spacer()
                    Button("다음") { Task { await model.load(page: w.page + 1) } }.disabled(w.page + 1 >= pages)
                }
                .foregroundStyle(Bq.accentStrong)
            }
        }
        .bqCard()
    }
}
