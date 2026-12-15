import SwiftUI

// 절기 정원·꾸미기·자랑하기 — 안드로이드 Decor.kt(웹 SeasonGarden·DecorPanel·DecorShareButton).
// 응답 GET /api/season, GET·POST·PATCH /api/meadow/decor, GET·POST·DELETE /api/decor-shares. 앱은 판매하지 않아 구독 권유 단추는 없다.

struct SeasonInfo: Decodable, Equatable {
    var id: String? = nil
    var label: String? = nil
    var file: String? = nil
    var note: String? = nil
    var holy: Bool? = nil
}
struct NextSeason: Decodable, Equatable { let label: String; let days: Int }
struct SeasonReply: Decodable, Equatable { var pro: Bool? = nil; var season: SeasonInfo? = nil; var next: NextSeason? = nil }

struct DecorItem: Decodable, Equatable, Identifiable {
    let id: String
    let label: String
    var cost: Int? = nil
    var file: String? = nil
    var fallback: String? = nil
    var size: Double? = nil
    var hint: String? = nil
    var proOnly: Bool? = nil
}
struct DecorPlaced: Decodable, Equatable, Identifiable { let id: String; let itemId: String; let x: Double; let y: Double }
struct DecorReply: Decodable, Equatable {
    var premium: Bool? = nil
    var place: String? = nil
    var pro: Bool? = nil
    var balance: Int? = nil
    var max: Int? = nil
    var items: [DecorItem] = []
    var placed: [DecorPlaced] = []
}
struct DecorBuyReply: Decodable { let placed: DecorPlaced; var balance: Int? = nil }
struct DecorArrangeReply: Decodable { var placed: [DecorPlaced] = [] }
struct DecorShareItem: Decodable, Equatable, Identifiable { let token: String; var createdAt: String? = nil; var id: String { token } }
struct DecorShareList: Decodable { var items: [DecorShareItem] = [] }
struct DecorShareCreated: Decodable { let token: String; var path: String? = nil }
struct DecorOk: Decodable { var ok: Bool? = nil }

enum DecorText {
    static func title(_ place: String) -> String { place == "stones" ? "들판 꾸미기" : place == "meadow" ? "초장 꾸미기" : "정원 꾸미기" }
    static func hint(_ place: String) -> String {
        switch place {
        case "stones": return "달란트로 들판에 풀과 꽃을 심을 수 있어요."
        case "meadow": return "출석과 퀴즈로 모은 달란트로 초장에 풀과 꽃을 심을 수 있어요."
        default: return "달란트로 정원에 풀과 꽃을 심을 수 있어요."
        }
    }
    /** 가장 가까운 장식까지 남은 달란트 안내(웹 DecorPanel) */
    static func affordHint(_ item: DecorItem, balance: Int, pro: Bool) -> String {
        let cost = item.cost ?? 0
        if item.proOnly == true && !pro { return "프로 전용" }
        if balance >= cost { return "지금 살 수 있어요" }
        if cost - balance <= 50 { return "\(cost - balance) 더 · 출석 한 번이면 열려요" }
        return "\(cost - balance) 더 · 퀴즈 \((cost - balance + 9) / 10)문제"
    }
    /** 서버 tokenSchema(lib/decor-share/snapshot.ts)와 같다 — 아니면 부르지 않고 없는 공유로 본다 */
    static func validToken(_ token: String) -> Bool { token.range(of: "^[a-f0-9]{48}$", options: .regularExpression) != nil }
    static func artPath(_ file: String) -> String { "/api/meadow/decor/art?f=" + GardenNet.enc(file) }
}

@MainActor
final class DecorModel: ObservableObject {
    let place: String
    @Published var season: SeasonReply?
    @Published var decor: DecorReply?
    @Published var failed = false
    @Published var busy = false
    @Published var message: String?
    @Published var shares: [DecorShareItem] = []
    @Published var sharesLoaded = false
    @Published var sharesFailed = false
    @Published var loggedOut = false
    @Published var selected: String?
    private var epoch = 0

    init(place: String = "garden") { self.place = place }

    private func reset() {
        epoch += 1
        season = nil; decor = nil; failed = false; busy = false; message = nil
        shares = []; sharesLoaded = false; sharesFailed = false; loggedOut = false; selected = nil
    }

    /// 저장본 자리 — 자리(place)마다 따로, 절기는 하나
    private var decorSnapshotKey: String { "decor-" + place }
    private static let seasonSnapshotKey = "decor-season"
    private var snapshotOwner: String? { CommentaryStore.owner(origin: ApiClient.shared.origin) }

    /// 지난번에 받은 절기·장식을 먼저 그린다 — 처음 열 때 「불러오는 중」 한 줄에서 그림 카드로 커지며 아래가 밀리지 않게(12-15 반응 시간)
    private func showSnapshot() {
        guard season == nil, decor == nil, let owner = snapshotOwner,
              let dd = ScreenSnapshotStore.shared.get(owner: owner, key: decorSnapshotKey),
              let v = ApiClient.decode(DecorReply.self, dd), v.place == place else { return }
        var s: SeasonReply? = SeasonReply()
        if place == "garden" {
            guard let sd = ScreenSnapshotStore.shared.get(owner: owner, key: Self.seasonSnapshotKey) else { return }
            s = ApiClient.decode(SeasonReply.self, sd)
            guard s != nil else { return }
        }
        season = s
        decor = v
    }

    /// 다시 받는다 — 지난 그림(절기·장식)은 비우지 않고 두었다가 새 값으로 덮는다(12-15: 탭에 돌아올 때마다 카드가 접혔다 펴졌다).
    /// 늦게 온 앞 응답·진행 중이던 꾸미기 결과는 세대(epoch)로 버린다. 못 받으면 예전처럼 실패 안내로 바꾼다
    func load() async {
        epoch += 1
        let stamp = epoch
        failed = false; busy = false; message = nil
        showSnapshot()
        let place = self.place
        // 절기와 장식을 함께 보낸다(예전엔 /api/season 을 받은 뒤에야 장식을 물었다)
        async let decorResult = ApiClient.shared.get("/api/meadow/decor?place=\(place)")
        var s: SeasonReply? = SeasonReply()
        var seasonData: Data?
        if place == "garden" {
            if case .ok(_, let d) = await ApiClient.shared.get("/api/season") { s = ApiClient.decode(SeasonReply.self, d); seasonData = d } else { s = nil }
        }
        let r = await decorResult
        guard stamp == epoch else { return }
        if s == nil { season = nil; decor = nil; failed = true; return }
        if case .ok(_, let d) = r, let v = ApiClient.decode(DecorReply.self, d), v.place == place, (v.balance ?? 0) >= 0 {
            season = s
            decor = v
            if let owner = snapshotOwner {
                ScreenSnapshotStore.shared.put(owner: owner, key: decorSnapshotKey, data: d)
                if let seasonData { ScreenSnapshotStore.shared.put(owner: owner, key: Self.seasonSnapshotKey, data: seasonData) }
            }
        } else {
            season = nil; decor = nil
            failed = true
        }
    }

    private func uncertain(_ text: String) {
        reset()
        failed = true
        message = text
    }

    func buy(_ item: DecorItem) async {
        guard !busy, decor?.items.contains(where: { $0.id == item.id }) == true else { return }
        let stamp = epoch
        busy = true; message = nil
        let r = await GardenNet.post("/api/meadow/decor", ["itemId": item.id, "place": place])
        guard stamp == epoch else { return }
        if let r, r.ok, let v = r.decode(DecorBuyReply.self), v.placed.itemId == item.id, (v.balance ?? 0) >= 0 {
            decor?.placed.append(v.placed)
            decor?.balance = v.balance
            busy = false
            message = "\(item.label) 장식을 놓았어요"
        } else {
            uncertain(r?.error?.error ?? "놓은 결과를 확인하지 못했어요. 장식을 다시 불러와 주세요.")
        }
    }

    func arrange() async {
        guard !busy, decor != nil else { return }
        let stamp = epoch
        busy = true; message = nil
        let r = await GardenNet.patch("/api/meadow/decor", ["place": place])
        guard stamp == epoch else { return }
        if let r, r.ok, let v = r.decode(DecorArrangeReply.self) {
            decor?.placed = v.placed
            busy = false
            message = "장식 크기와 간격에 맞춰 정돈했어요. 달란트는 그대로예요."
        } else {
            uncertain(r?.error?.error ?? "정돈 결과를 확인하지 못했어요. 장식을 다시 불러와 주세요.")
        }
    }

    func loadShares() async {
        guard !busy else { return }
        let stamp = epoch
        shares = []; selected = nil; sharesLoaded = false; sharesFailed = false
        let r = await GardenNet.get("/api/decor-shares?place=\(place)")
        guard stamp == epoch else { return }
        if let r, r.status == 401 {
            loggedOut = true; sharesLoaded = true
        } else if let r, r.ok, let v = r.decode(DecorShareList.self), v.items.allSatisfy({ DecorText.validToken($0.token) }) {
            shares = v.items; sharesLoaded = true; loggedOut = false
        } else {
            sharesFailed = true
        }
    }

    func createShare() async {
        guard !busy, sharesLoaded, !loggedOut else { return }
        let stamp = epoch
        busy = true; message = nil
        let r = await GardenNet.post("/api/decor-shares", ["place": place, "publicConfirmed": true])
        guard stamp == epoch else { return }
        if let r, r.ok, let c = r.decode(DecorShareCreated.self), DecorText.validToken(c.token) {
            busy = false
            selected = c.token
            shares.insert(DecorShareItem(token: c.token, createdAt: ISO8601DateFormatter().string(from: Date())), at: 0)
        } else {
            busy = false
            message = r?.error?.error ?? "공유 결과를 확인하지 못했어요. 목록을 다시 확인해 주세요."
            await loadShares()
        }
    }

    func revoke(_ token: String) async {
        guard !busy, shares.contains(where: { $0.token == token }) else { return }
        let stamp = epoch
        busy = true; message = nil
        let r = await GardenNet.delete("/api/decor-shares", ["token": token])
        guard stamp == epoch else { return }
        if let r, r.ok, r.decode(DecorOk.self)?.ok == true {
            busy = false
            shares.removeAll { $0.token == token }
            if selected == token { selected = nil }
            message = "공유를 취소했어요."
        } else {
            busy = false
            message = "취소 결과를 확인하지 못했어요. 공유 목록을 다시 확인해 주세요."
            await loadShares()
        }
    }
}

/// 놓은 장식 — x·y 는 %, 크기는 폭의 size%, 아래 가운데 기준(웹 SeasonGarden Decoration). 겹침 순서는 y.
struct DecorLayer: View {
    let decor: DecorReply?
    let width: CGFloat
    let height: CGFloat

    var body: some View {
        let items = Dictionary((decor?.items ?? []).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        ForEach(decor?.placed ?? []) { p in
            if let item = items[p.itemId] {
                let side = width * CGFloat((item.size ?? 10) / 100)
                DecorArt(item: item, side: side)
                    .position(x: width * CGFloat(p.x / 100), y: height * CGFloat(p.y / 100) - side / 2)
                    .zIndex(p.y)
                    .accessibilityLabel("\(item.label) 장식")
            }
        }
    }
}

struct DecorArt: View {
    let item: DecorItem
    let side: CGFloat

    var body: some View {
        AsyncImage(url: URL(string: ApiClient.shared.origin.absoluteString + DecorText.artPath(item.file ?? ""))) { phase in
            if let image = phase.image {
                image.resizable().scaledToFit()
            } else if phase.error != nil {
                Text(item.fallback ?? "🌿").font(.system(size: max(side * 0.8, 1)))
            } else {
                Color.clear
            }
        }
        .frame(width: side, height: side, alignment: .bottom)
    }
}

/// 절기 정원 카드 — 정원 화면에 들어간다
struct SeasonGardenCard: View {
    @StateObject private var model = DecorModel(place: "garden")

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if model.failed {
                Text("정원 배경과 장식을 불러오지 못했어요. 심은 말씀과 물주기는 아래에서 계속 이용할 수 있어요.").font(.body).foregroundStyle(Bq.body)
                Button("정원 배경 다시 불러오기") { Task { await model.load() } }.buttonStyle(SecondaryButtonStyle())
            } else if let season = model.season, let decor = model.decor {
                if season.pro != true {
                    Text("절기 정원").font(GardenStyle.h2).foregroundStyle(Bq.title).accessibilityAddTraits(.isHeader)
                    Text("정원이 계절과 절기를 따라 옷을 갈아입어요. 사순절엔 색이 빠지고, 부활절 아침엔 한꺼번에 피고, 대림절엔 등을 하나씩 켭니다.")
                        .font(.body).foregroundStyle(Bq.muted)
                    SubscribeCta(from: "decor") { Task { await model.load() } }
                } else {
                    HStack {
                        Text("절기 정원 · \(season.season?.label ?? "")").font(.body.weight(.bold)).foregroundStyle(Bq.title).accessibilityAddTraits(.isHeader)
                        Spacer()
                        if season.season?.holy != true, let n = season.next { Text("\(n.label)까지 \(n.days)일").font(.footnote).foregroundStyle(Bq.muted) }
                    }
                    DecorCanvas(season: season.season ?? SeasonInfo(), decor: decor)
                    if !decor.placed.isEmpty { Text("꾸민 것 \(decor.placed.count)개").font(.footnote).foregroundStyle(Bq.muted) }
                    DecorPanel(model: model)
                    DecorSharePanel(model: model)
                }
            } else {
                Text("정원 배경을 불러오는 중…").font(.body).foregroundStyle(Bq.muted)
            }
        }
        .bqCard()
        .task { await model.load() }
    }
}

/// 16:9 배경 위에 장식
struct DecorCanvas: View {
    let season: SeasonInfo
    let decor: DecorReply

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .topLeading) {
                GardenRemoteImage(path: "/kick/\(season.file ?? "")").frame(width: geo.size.width, height: geo.size.height).clipped()
                    .accessibilityLabel("절기 정원 · \(season.label ?? "")")
                DecorLayer(decor: decor, width: geo.size.width, height: geo.size.height)
                if let note = season.note, !note.isEmpty {
                    Text(note).font(.footnote.weight(.bold)).foregroundColor(Bq.rgb(0x3F5638))
                        .padding(.horizontal, 12).padding(.vertical, 4)
                        .background(Color.white.opacity(0.8), in: Capsule())
                        .padding(10)
                        .zIndex(100)
                }
            }
        }
        .aspectRatio(16 / 9, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
}

/// 꾸미기 — 웹 DecorPanel. 구독 전이면 잠김 안내와 예시 그림(앱 호스트는 소비 전용 문구)
struct DecorPanel: View {
    @ObservedObject var model: DecorModel

    var body: some View {
        if model.failed {
            Text(model.message ?? "장식을 불러오지 못했어요.").font(.body).foregroundStyle(Bq.body)
            Button("장식 다시 불러오기") { Task { await model.load() } }.buttonStyle(SecondaryButtonStyle())
        } else if let d = model.decor {
            if d.premium != true { locked } else { panel(d) }
        }
    }

    private var locked: some View {
        let preview: (String, String) = model.place == "meadow" ? ("meadow", "예시 화면: 양과 나무, 바위와 들꽃, 등불로 가득 꾸며진 초장")
            : model.place == "stones" ? ("stones", "예시 화면: 다시 세운 돌 들판이 나무와 풀꽃으로 꾸며진 모습")
            : ("season", "예시 화면: 절기 정원이 제철 꽃과 장식으로 꾸며진 모습")
        return VStack(alignment: .leading, spacing: 6) {
            Text(DecorText.title(model.place)).font(GardenStyle.h2).foregroundStyle(Bq.accentStrong).accessibilityAddTraits(.isHeader)
            (Text("지금은 달란트가 모이지 않아요.").bold().foregroundColor(Bq.title)
                + Text(" 달란트는 이용권이 있는 계정에서 쌓여요. \(DecorText.hint(model.place))").foregroundColor(Bq.muted))
                .font(.body)
            SubscribeCta(from: "decor") { Task { await model.load() } }
            GardenRemoteImage(path: "/previews/\(preview.0)-example.webp")
                .aspectRatio(4 / 3, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Bq.line, lineWidth: 1))
                .accessibilityLabel(preview.1)
            Text("이렇게 가득 꾸밀 수 있어요 · 실제 화면 예시").font(.body).foregroundStyle(Bq.muted)
        }
    }

    private func panel(_ d: DecorReply) -> some View {
        let balance = d.balance ?? 0
        let pro = d.pro ?? false
        let cap = d.max ?? 40
        let affordable = d.items.filter { balance >= ($0.cost ?? 0) && ($0.proOnly != true || pro) }.count
        let columns = [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)]
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(DecorText.title(model.place)).font(GardenStyle.h2).foregroundStyle(Bq.accentStrong).accessibilityAddTraits(.isHeader)
                Spacer()
                Text("달란트 \(balance.grouped) · 놓은 것 \(d.placed.count)/\(cap)").font(.callout).foregroundStyle(Bq.muted)
            }
            Text("\(DecorText.hint(model.place)) 출석 +50 · 퀴즈 1문제 +10 — 보통 하루 150쯤 모여요. 지금 살 수 있는 것 \(affordable)개. 새 장식은 크기와 간격에 맞춰 놓여요. 많이 놓으면 일부 겹칠 수 있어요.")
                .font(.footnote).foregroundStyle(Bq.muted)
            Button(model.busy ? "정돈 중…" : "자동 정돈 · 무료") { Task { await model.arrange() } }
                .buttonStyle(SecondaryButtonStyle())
                .disabled(model.busy)
            LazyVGrid(columns: columns, spacing: 8) {
                ForEach(d.items) { item in
                    let can = balance >= (item.cost ?? 0) && (item.proOnly != true || pro) && d.placed.count < cap
                    Button { Task { await model.buy(item) } } label: {
                        VStack(spacing: 2) {
                            Text("\(item.fallback ?? "") \(item.label)").font(.callout).foregroundStyle(Bq.title)
                            Text("\(item.cost ?? 0) 달란트").font(.footnote).foregroundStyle(Bq.muted)
                            Text(DecorText.affordHint(item, balance: balance, pro: pro)).font(.footnote).foregroundStyle(Bq.muted)
                        }
                        .multilineTextAlignment(.center)
                        .padding(8)
                        .frame(maxWidth: .infinity, minHeight: 64)
                        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Bq.line, lineWidth: 1))
                        .opacity(can ? 1 : 0.5)
                    }
                    .buttonStyle(.plain)
                    .disabled(!can || model.busy)
                }
            }
            if let m = model.message { Text(m).font(.callout).foregroundStyle(Bq.body) }
        }
    }
}

/// 카톡 친구에게 자랑하기 — 공개 범위 확인 뒤 공유 이미지를 만들고 링크를 보낸다
struct DecorSharePanel: View {
    @ObservedObject var model: DecorModel
    @Environment(\.gardenGo) private var go
    @State private var open = false
    @State private var confirmed = false
    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button { open.toggle(); if open && !model.sharesLoaded && !model.sharesFailed { Task { await model.loadShares() } } } label: {
                Text("카톡 친구에게 자랑하기").font(.body.weight(.bold)).foregroundStyle(Bq.accentStrong).frame(minHeight: 44)
            }
            .buttonStyle(.plain)
            if open { content }
        }
    }

    @ViewBuilder private var content: some View {
        if model.sharesFailed {
            Text("공유 목록을 불러오지 못했어요.").font(.body)
            Button("공유 목록 다시 불러오기") { Task { await model.loadShares() } }.buttonStyle(SecondaryButtonStyle())
        } else if !model.sharesLoaded {
            Text("공유 목록을 불러오는 중…").font(.body).foregroundStyle(Bq.muted)
        } else {
            Text("배경과 장식 배치만 공개해요. 링크를 가진 누구나 로그인 없이 볼 수 있으며 다른 사람에게 전달할 수 있어요. 친구 이름과 개인 말씀 기록은 제외해요. 공유 취소·탈퇴 후 링크는 닫히지만 카카오톡 미리보기와 이미 저장된 이미지는 회수할 수 없어요.")
                .font(.footnote).foregroundStyle(Bq.muted)
            if model.loggedOut {
                GardenTextLink(title: "로그인하고 공유하기", strong: true) { go("/login") }
            } else {
                Toggle("공개 범위를 확인했어요.", isOn: $confirmed).font(.body).tint(Bq.accent)
                Button(model.busy ? "처리 중…" : "현재 꾸미기로 공유 이미지 만들기") { Task { await model.createShare() } }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(!confirmed || model.busy || model.shares.count >= 10)
                if let token = model.selected, let url = URL(string: ApiClient.shared.origin.absoluteString + "/decor-share/\(token)") {
                    HStack(spacing: 8) {
                        BqShareButton(request: .decor(url: url, token: token, origin: ApiClient.shared.origin.absoluteString)) {
                            Text("보내기").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(PrimaryButtonStyle())
                        Button(copied ? "복사했어요" : "링크 복사") { UIPasteboard.general.string = url.absoluteString; copied = true }
                            .buttonStyle(SecondaryButtonStyle())
                        Button("미리보기") { go("/decor-share/\(token)") }.buttonStyle(SecondaryButtonStyle())
                    }
                }
                if !model.shares.isEmpty {
                    Text("내 공유 관리 (\(model.shares.count)/10)").font(.body.weight(.bold)).foregroundStyle(Bq.title)
                    ForEach(model.shares) { item in
                        HStack {
                            Button("\(GardenDate.kst(item.createdAt ?? "")) 공유 보기") { model.selected = item.token; copied = false }
                                .font(.callout).foregroundStyle(Bq.accentStrong)
                            Spacer()
                            Button("공유 취소") { Task { await model.revoke(item.token) } }
                                .font(.callout).foregroundStyle(Bq.bad)
                                .disabled(model.busy)
                        }
                        .frame(minHeight: 44)
                    }
                }
            }
            if let m = model.message { Text(m).font(.callout).foregroundStyle(Bq.body) }
        }
    }
}
