import SwiftUI

@MainActor
final class HomeModel: ObservableObject {
    @Published var seasons: [SeasonSlot] = []
    private let api: ApiClient

    init(api: ApiClient = .shared) { self.api = api }

    func load() async {
        // 절기 칸은 덤이다 — 못 불러오면 칸을 숨길 뿐 홈은 그대로 쓴다.
        if case .ok(_, let data) = await api.get("/api/seasons"), let s = ApiClient.decode(SeasonSlots.self, data) {
            seasons = Array(s.slots.prefix(2))
        }
    }
}

struct HomeView: View {
    var openQuiz: () -> Void
    var openBible: () -> Void
    @StateObject private var model = HomeModel()

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("성경 퀴즈 노트")
                            .font(Bq.display(32, relativeTo: .largeTitle))
                            .foregroundStyle(Bq.title)
                        Text("오늘도 한 구절, 마음에 심어요")
                            .font(.body)
                            .foregroundStyle(Bq.muted)
                    }
                    .padding(.top, 12)

                    if !model.seasons.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            ForEach(Array(model.seasons.enumerated()), id: \.element.id) { i, s in
                                HStack(spacing: 8) {
                                    Text(s.emoji)
                                    // Text 이어 붙이기의 색은 iOS 16 에서 foregroundColor 만 된다(foregroundStyle 은 17+)
                                    Text("\(s.lead(position: i)) · ").foregroundColor(Bq.muted)
                                        + Text(s.name).foregroundColor(Bq.title).bold()
                                        + Text(" · \(s.line)").foregroundColor(Bq.muted)
                                }
                                .font(.subheadline)
                                .accessibilityElement(children: .combine)
                            }
                        }
                        .bqCard()
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        Text("빈칸 퀴즈").font(Bq.display(22, relativeTo: .title2)).foregroundStyle(Bq.title)
                        Text("구절의 핵심 단어를 골라 채우며 말씀을 외워요. 하루 몇 문제면 충분해요.")
                            .font(.callout).foregroundStyle(Bq.body)
                        Button("오늘의 문제 풀기", action: openQuiz)
                            .buttonStyle(PrimaryButtonStyle())
                            .accessibilityIdentifier("home.startQuiz")
                    }
                    .bqCard()

                    VStack(alignment: .leading, spacing: 10) {
                        Text("성경 읽기").font(Bq.display(22, relativeTo: .title2)).foregroundStyle(Bq.title)
                        Text("개역개정 66권을 장별로 읽어요.").font(.callout).foregroundStyle(Bq.body)
                        Button("성경 펼치기", action: openBible)
                            .buttonStyle(SecondaryButtonStyle())
                    }
                    .bqCard()

                    CopyrightFooter()
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
            .background(Bq.page.ignoresSafeArea())
            .task { await model.load() }
            .refreshable { await model.load() }
        }
    }
}
