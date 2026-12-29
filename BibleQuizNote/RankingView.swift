import SwiftUI

// 랭킹(/ranking) — 안드로이드 StatsScreens.kt RankingScreen, 응답 GET /api/ranking(계약 ranking.json). 닉네임 외에는 보이지 않는다.

struct RankEntry: Decodable, Equatable, Identifiable {
    let rank: Int
    let nickname: String
    let value: Int
    var me: Bool? = nil
    var id: String { "\(rank)-\(nickname)" }
}
struct RankMine: Decodable, Equatable { var sheep: Int? = nil; var quizzes: Int? = nil; var fruits: Int? = nil }
struct RankingReply: Decodable, Equatable {
    var loggedIn: Bool? = nil
    var sheep: [RankEntry]? = nil
    var quizzes: [RankEntry]? = nil
    var fruits: [RankEntry]? = nil
    var mine: RankMine? = nil
}

enum RankingText {
    static let backToGroup = "모임으로 돌아가기"
    static func medal(_ rank: Int) -> String { rank == 1 ? "🥇" : rank == 2 ? "🥈" : rank == 3 ? "🥉" : "\(rank)" }
}

@MainActor
final class RankingModel: ObservableObject {
    @Published var data: RankingReply?
    @Published var failed = false

    func load() async {
        failed = false
        if case .ok(_, let d) = await ApiClient.shared.get("/api/ranking"), let v = ApiClient.decode(RankingReply.self, d) {
            data = v
        } else {
            data = nil
            failed = true
        }
    }
}

struct RankingView: View {
    @StateObject private var model = RankingModel()
    @Environment(\.gardenGo) private var go

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(spacing: 4) {
                    Text("랭킹").font(Bq.display(24, relativeTo: .title)).foregroundStyle(Bq.title).accessibilityAddTraits(.isHeader)
                    Text("함께 걷는 이들의 발자국이에요. 닉네임 외에는 아무것도 보이지 않아요.").font(.footnote).foregroundStyle(Bq.muted).multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                OnboardingHint("ranking")
                if let d = model.data {
                    content(d)
                } else if model.failed {
                    GardenRetry(message: "순위를 불러오지 못했어요. 잠시 후 다시 시도해 주세요.") { Task { await model.load() } }
                } else {
                    Text("순위를 불러오고 있어요").font(.body).foregroundStyle(Bq.muted).frame(maxWidth: .infinity, minHeight: 120)
                }
            }
            .padding(16)
        }
        .background(Bq.page.ignoresSafeArea())
        .navigationTitle("랭킹")
        .navigationBarTitleDisplayMode(.inline)
        .task { await model.load() }
        .refreshable { await model.load() }
    }

    @ViewBuilder private func content(_ d: RankingReply) -> some View {
        if let m = d.mine {
            HStack(spacing: 8) {
                mineTile("🐑 \((m.sheep ?? 0).grouped)", "내가 데려온 양", "/meadow")
                mineTile("✏️ \((m.quizzes ?? 0).grouped)", "내가 푼 퀴즈", "/list?kind=solved")
                mineTile("🍎 \((m.fruits ?? 0).grouped)", "내가 맺은 열매", "/list?kind=fruit")
            }
        }
        RankBoard(title: "🐑 데려온 양 10위까지", hint: bqCopy("초대한 친구가 로그인까지 마친 수예요"), unit: "마리", rows: d.sheep ?? [])
        RankBoard(title: "✏️ 퀴즈 많이 푼 분 10위까지", hint: "지금까지 채점받은 문제 수예요", unit: "문제", rows: d.quizzes ?? [])
        RankBoard(title: "🍎 열매 많이 맺은 분 10위까지", hint: "정원에서 열매까지 키운 구절 수예요", unit: "구절", rows: d.fruits ?? [])
        if d.loggedIn != true {
            VStack(spacing: 4) {
                Text("순위에 오르려면 로그인이 필요해요.").font(.footnote).foregroundStyle(Bq.muted)
                GardenTextLink(title: "로그인하러 가기", strong: true) { go("/login") }
            }
            .frame(maxWidth: .infinity)
            .bqCard()
        }
        Button { go("/meadow") } label: {
            Text("🌾 내 초장 보러 가기").font(.body.weight(.bold)).foregroundStyle(Bq.accentStrong).frame(maxWidth: .infinity).bqCard()
        }
        .buttonStyle(.plain)
        // 안드로이드 RankingScreen 맨 아래 「모임으로 돌아가기」(muted 밑줄) — 모임은 모임 탭이 연다(초장과 같은 길)
        GardenTextLink(title: RankingText.backToGroup) { PushRouter.shared.open(url: "/group") }
            .frame(maxWidth: .infinity)
            .accessibilityIdentifier("ranking.backToGroup")
    }

    private func mineTile(_ value: String, _ label: String, _ href: String) -> some View {
        Button { go(href) } label: {
            VStack(spacing: 2) {
                Text(value).font(.title3.weight(.bold)).foregroundStyle(Bq.accentStrong).lineLimit(1).minimumScaleFactor(0.7)
                Text(label).font(.callout).foregroundStyle(Bq.muted).multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity, minHeight: 80)
            .bqCard()
            // 숫자 칸 — 글자 없는 GO 동그라미만 오른쪽 위에(12-15 시안 6번)
            // 테두리 칸에는 GO 화살표를 두지 않는다(12-16 사용자: 보기 안 좋다) — 칸 전체가 누르는 자리
        }
        .buttonStyle(GoRowButtonStyle())
    }
}

struct RankBoard: View {
    let title: String
    let hint: String
    let unit: String
    let rows: [RankEntry]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title).font(GardenStyle.h2).foregroundStyle(Bq.accentStrong).accessibilityAddTraits(.isHeader)
            Text(hint).font(.body).foregroundStyle(Bq.muted).padding(.top, 2)
            if rows.isEmpty {
                Text(bqCopy("아직 순위에 오른 사람이 없어요. 첫 번째가 되어보세요!")).font(.footnote).foregroundStyle(Bq.muted)
                    .multilineTextAlignment(.center).frame(maxWidth: .infinity).padding(.vertical, 20)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(rows.enumerated()), id: \.element.id) { i, r in
                        if i > 0 { Divider() }
                        row(r)
                    }
                }
                .padding(.top, 12)
            }
        }
        .bqCard()
    }

    private func row(_ r: RankEntry) -> some View {
        let me = r.me == true
        return HStack(spacing: 12) {
            Text(RankingText.medal(r.rank)).font(.footnote.weight(.bold)).foregroundStyle(Bq.accentStrong).frame(width: 28)
            (Text(r.nickname).foregroundColor(Bq.body) + Text(me ? "  나" : "").foregroundColor(Bq.muted))
                .font(.body).lineLimit(1)
            Spacer()
            (Text(r.value.grouped).font(Bq.display(17, relativeTo: .body)).foregroundColor(Bq.accentStrong) + Text(" \(unit)").font(.body).foregroundColor(Bq.muted))
        }
        .padding(.horizontal, me ? 8 : 0).padding(.vertical, 10)
        .background(me ? Bq.softPanel : Color.clear, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}
