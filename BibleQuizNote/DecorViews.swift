import SwiftUI

// 절기 정원·꾸미기·자랑하기 — 안드로이드 Decor.kt(웹 SeasonGarden·DecorPanel·DecorShareButton).
// 응답 GET /api/season, GET·POST·PATCH /api/meadow/decor, GET·POST·DELETE /api/decor-shares. 앱은 판매하지 않아 구독 권유 단추는 없다.

struct SeasonInfo: Decodable, Equatable {
    var id: String? = nil
    var label: String? = nil
    var file: String? = nil
    var note: String? = nil
    var holy: Bool? = nil
    /// 정원 대신 다른 장면 — 성탄 거실(lib/season.ts Season.room, /api/season?v=2 에만 실린다). 없으면 지금 정원 그대로
    var room: SeasonRoom? = nil
}
/// 성탄 거실 배경 두 장 — 전구 줄이 걸리면 lit(웹 SeasonGarden)
struct SeasonRoom: Decodable, Equatable {
    var place: String? = nil
    var dark: String? = nil
    var lit: String? = nil
    /// 화면에 보일 가로 범위(그림 폭의 %) — 12-18 「그림을 더 크게」(lib/xmas-room.ts XMAS_ROOM.view). 없으면 XmasRoom.defaultView
    var view: SeasonView? = nil

    func background(lit on: Bool) -> String {
        "/kick/" + ((on ? lit : dark) ?? (on ? XmasRoom.litFile : XmasRoom.darkFile))
    }
}

struct SeasonView: Decodable, Equatable { var x: Double; var w: Double }

/// 성탄 거실(2026-12-17) — lib/xmas-room.ts 를 옮겼다. 자리는 서버가 배정하고(findDecorPosition 의 xmas 갈래),
/// 앱은 받은 x·y 를 그대로 그리며 남은 자리 수만 센다. 좌표·개수가 바뀌면 lib/xmas-room.ts 와 함께 고친다.
enum XmasRoom {
    static let place = "xmas"
    static let lightsId = "xmas-lights"
    static let darkFile = "season-xmas-dark.webp"
    static let litFile = "season-xmas-lit.webp"

    /// lib/xmas-room.ts XMAS_SLOTS(12-18 개편: 6종·11자리) — 아이템별 자리(그림 전체 안 %). 개수가 곧 살 수 있는 수다.
    /// 실제 자리는 서버가 x·y 로 내려 준다 — 이 표는 남은 자리 표시와 보내기 전 막기에만 쓴다
    static let slots: [String: [(x: Double, y: Double)]] = [
        "xmas-lights": [(50, 50)],
        "xmas-star": [(50.5, 18)],
        "xmas-ball-red": [(43, 34), (60, 50), (41, 70)],
        "xmas-bell": [(57, 31), (50, 61)],
        "xmas-stocking": [(79, 50), (86, 50)],
        "xmas-gift": [(33.5, 96), (66.5, 97)],
    ]

    /// 거실 그림 가로/세로(1280×714) — lib/xmas-room.ts XMAS_IMAGE_RATIO
    static let imageRatio = 1280.0 / 714.0
    /// 서버가 view 를 주지 않을 때 — lib/xmas-room.ts XMAS_ROOM.view 와 같은 값
    static let defaultView = (x: 10.0, w: 80.0)

    /// 화면에 보일 가로 범위(시작 %, 폭 %) — 말이 안 되는 값이면 기본값. 폭 40% 미만은 트리가 잘려 받지 않는다
    static func view(_ room: SeasonRoom?) -> (x: Double, w: Double) {
        guard let v = room?.view, (40...100).contains(v.w), v.x >= 0, v.x + v.w <= 100 else { return defaultView }
        return (v.x, v.w)
    }

    /// lib/xmas-room.ts XMAS_SPARKLES — 전구가 켜졌을 때 작게 깜빡이는 점(그림의 가운데 기준 %)
    static let sparkles: [(x: Double, y: Double)] = [
        (47, 12), (55, 20), (41, 24), (58, 31), (36, 38), (50, 42), (63, 45),
        (33, 52), (46, 56), (57, 62), (39, 66), (66, 64), (50, 70), (29, 60),
    ]

    /// 카드 색 — 웹 SeasonGarden 의 거실 카드
    static let cardColor = Bq.rgb(0x1D1713)
    static let textColor = Bq.rgb(0xF3EADB)
    static let gold = Bq.rgb(0xE2C27D)
    static let ring = Bq.rgb(0x3A2F25)
    static let frameColor = Bq.rgb(0x0E0B09)
    static let captionColor = Bq.rgb(0xE9DCC6)
    static let badgeText = Bq.rgb(0xF3DCA6)
    static let badgeBackground = Bq.rgb(0x15110E)

    /// 거실을 그릴 응답인가 — 아는 장소(xmas)일 때만. 모르는 장소면 정원으로 둔다
    static func room(_ reply: SeasonReply?) -> SeasonRoom? {
        guard let room = reply?.season?.room, room.place == place else { return nil }
        return room
    }

    /// 전구 줄이 걸려 있으면 불이 켜진다(lib/xmas-room.ts xmasLightsOn)
    static func lightsOn(_ placed: [DecorPlaced]) -> Bool { placed.contains { $0.itemId == lightsId } }

    /// 그 아이템의 남은 자리 — 모르는 아이템은 0(웹 DecorPanel: XMAS_SLOTS[id]?.length ?? 0)
    static func slotsLeft(_ itemId: String, placed: [DecorPlaced]) -> Int {
        let total = slots[itemId]?.count ?? 0
        let used = placed.filter { $0.itemId == itemId }.count
        return max(0, total - used)
    }

    /// 그림 아래 한 줄 — 웹 SeasonGarden 과 같은 문구
    static func caption(count: Int, lit: Bool, note: String?) -> String {
        if count == 0 { return "벽난로 불빛만 비치는 고요한 밤이에요. 트리를 꾸며 보세요." }
        if lit { return "기쁘다 구주 오셨네 — 트리에 불이 켜졌어요." }
        return note ?? ""
    }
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
    /// "lights" 면 그림을 그리지 않고 배경을 바꾼다(성탄 거실의 전구 줄, lib/meadow-decor.ts DecorItem.kind)
    var kind: String? = nil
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
    static func title(_ place: String) -> String {
        place == XmasRoom.place ? "트리 꾸미기" : place == "stones" ? "들판 꾸미기" : place == "meadow" ? "초장 꾸미기" : "정원 꾸미기"
    }
    static func hint(_ place: String) -> String {
        switch place {
        case XmasRoom.place: return "달란트로 트리를 꾸며요. 전구 줄부터 걸면 불이 들어와요."
        case "stones": return "달란트로 들판에 풀과 꽃을 심을 수 있어요."
        case "meadow": return "출석과 퀴즈로 모은 달란트로 초장에 풀과 꽃을 심을 수 있어요."
        default: return "달란트로 정원에 풀과 꽃을 심을 수 있어요."
        }
    }
    /// 꾸미기 카드 설명의 첫 줄 — 늘 보인다(2026-12-24 「설명 줄이기」, 안드로이드 DecorIntro.lead 와 같이 hint 그대로)
    static func lead(_ place: String) -> String { hint(place) }
    /// 나머지 설명 — 「자세히」를 눌러야 보인다. 모으는 법·지금 살 수 있는 수·놓이는 방식(안드로이드 DecorIntro.detail 과 같은 문장)
    static func detail(_ place: String, affordable: Int) -> String {
        let placing = place == XmasRoom.place ? "장식은 트리의 정해진 자리에 걸려요." : "새 장식은 크기와 간격에 맞춰 놓여요. 많이 놓으면 일부 겹칠 수 있어요."
        return "출석 +50 · 퀴즈 1문제 +10 — 보통 하루 150쯤 모여요. 지금 살 수 있는 것 \(affordable)개. \(placing)"
    }
    /// 처음에는 접혀 있다
    static let detailOpenDefault = false
    static func detailToggleLabel(open: Bool) -> String { open ? "접기" : "자세히" }
    /** 가장 가까운 장식까지 남은 달란트 안내(웹 DecorPanel) */
    static func affordHint(_ item: DecorItem, balance: Int, pro: Bool) -> String {
        let cost = item.cost ?? 0
        if item.proOnly == true && !pro { return "프로 전용" }
        if balance >= cost { return "지금 살 수 있어요" }
        if cost - balance <= 50 { return "\(cost - balance) 더 · 출석 한 번이면 열려요" }
        return "\(cost - balance) 더 · 퀴즈 \((cost - balance + 9) / 10)문제"
    }
    /** 아이템 칸의 상태 줄 — 성탄 거실(left 가 있음)은 자리가 다 차면 「다 걸었어요」(웹 DecorPanel) */
    static func itemStatus(_ item: DecorItem, balance: Int, pro: Bool, left: Int?) -> String {
        if let left, left <= 0 { return "다 걸었어요" }
        return affordHint(item, balance: balance, pro: pro)
    }
    /** 성탄 거실 아이템의 남은 자리 줄 — 장식 설명(hint)을 붙인다(안드로이드 Decor.kt 「n자리 남음 · {hint}」) */
    static func slotLine(_ left: Int, hint: String?) -> String { left > 0 ? "\(left)자리 남음 · \(hint ?? "")" : "" }
    /** 산 뒤 안내 — 거실에는 「걸었어요」(웹 DecorPanel) */
    static func bought(_ item: DecorItem, place: String) -> String {
        place == XmasRoom.place ? "\(item.label)을(를) 걸었어요" : "\(item.label) 장식을 놓았어요"
    }
    /** 서버 tokenSchema(lib/decor-share/snapshot.ts)와 같다 — 아니면 부르지 않고 없는 공유로 본다 */
    static func validToken(_ token: String) -> Bool { token.range(of: "^[a-f0-9]{48}$", options: .regularExpression) != nil }
    static func artPath(_ file: String) -> String { "/api/meadow/decor/art?f=" + GardenNet.enc(file) }
}

@MainActor
final class DecorModel: ObservableObject {
    /// 만든 자리(정원·초장·들판). 정원은 성탄 기간에 거실(xmas)로 바뀔 수 있다 — 지금 그리는 자리는 place
    let basePlace: String
    @Published private(set) var place: String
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
    /// 방금 건 장식의 id — 성탄 거실에서 그 장식만 튀어나오며 빛난다(12-18)
    @Published var fresh: String?
    /// 지금 그린 것이 저장본(지난번 응답)뿐인가 — 서버 답을 받기 전에는 사기·정돈을 막는다(안드로이드 DecorState.stale)
    @Published private(set) var stale = false
    private var epoch = 0

    init(place: String = "garden") { self.basePlace = place; self.place = place }

    private func reset() {
        epoch += 1
        season = nil; decor = nil; failed = false; busy = false; message = nil; stale = false
        shares = []; sharesLoaded = false; sharesFailed = false; loggedOut = false; selected = nil
    }

    /// 저장본 자리 — 자리(place)마다 따로, 절기는 하나
    private func decorSnapshotKey(_ place: String) -> String { "decor-" + place }
    private static let seasonSnapshotKey = "decor-season"
    private var snapshotOwner: String? { CommentaryStore.owner(origin: ApiClient.shared.origin) }

    /// 절기 응답이 말하는 그릴 자리 — 정원만 성탄 거실로 바뀐다
    private func target(for season: SeasonReply?) -> String {
        guard basePlace == "garden", let room = XmasRoom.room(season), let p = room.place else { return basePlace }
        return p
    }

    /// 지난번에 받은 절기·장식을 먼저 그린다 — 처음 열 때 「불러오는 중」 한 줄에서 그림 카드로 커지며 아래가 밀리지 않게(12-15 반응 시간)
    private func showSnapshot() {
        guard season == nil, decor == nil, let owner = snapshotOwner else { return }
        var s: SeasonReply? = SeasonReply()
        if basePlace == "garden" {
            guard let sd = ScreenSnapshotStore.shared.get(owner: owner, key: Self.seasonSnapshotKey) else { return }
            s = ApiClient.decode(SeasonReply.self, sd)
            guard s != nil else { return }
        }
        let want = target(for: s)
        guard let dd = ScreenSnapshotStore.shared.get(owner: owner, key: decorSnapshotKey(want)),
              let v = ApiClient.decode(DecorReply.self, dd), v.place == want else { return }
        place = want
        season = s
        decor = v
        stale = true
    }

    /// 다시 받는다 — 지난 그림(절기·장식)은 비우지 않고 두었다가 새 값으로 덮는다(12-15: 탭에 돌아올 때마다 카드가 접혔다 펴졌다).
    /// 늦게 온 앞 응답·진행 중이던 꾸미기 결과는 세대(epoch)로 버린다. 못 받으면 예전처럼 실패 안내로 바꾼다
    func load() async {
        epoch += 1
        let stamp = epoch
        failed = false; busy = false; message = nil
        showSnapshot()
        // 절기와 장식을 함께 보낸다(예전엔 /api/season 을 받은 뒤에야 장식을 물었다).
        // 장식 자리는 지금 그리는 자리로 먼저 묻고, 절기가 다른 자리(성탄 거실 ↔ 정원)를 말하면 그 자리로 한 번 더 묻는다
        let guess = self.place
        async let decorResult = ApiClient.shared.get("/api/meadow/decor?place=\(guess)")
        var s: SeasonReply? = SeasonReply()
        var seasonData: Data?
        if basePlace == "garden" {
            // v=2 — 성탄 거실(season.room)을 그릴 줄 안다고 알린다(app/api/season/route.ts)
            if case .ok(_, let d) = await ApiClient.shared.get("/api/season?v=2") { s = ApiClient.decode(SeasonReply.self, d); seasonData = d } else { s = nil }
        }
        var r = await decorResult
        guard stamp == epoch else { return }
        if s == nil { season = nil; decor = nil; stale = false; failed = true; return }
        let want = target(for: s)
        if want != guess {
            r = await ApiClient.shared.get("/api/meadow/decor?place=\(want)")
            guard stamp == epoch else { return }
        }
        if case .ok(_, let d) = r, let v = ApiClient.decode(DecorReply.self, d), v.place == want, (v.balance ?? 0) >= 0 {
            place = want
            season = s
            decor = v
            stale = false
            if let owner = snapshotOwner {
                ScreenSnapshotStore.shared.put(owner: owner, key: decorSnapshotKey(want), data: d)
                if let seasonData { ScreenSnapshotStore.shared.put(owner: owner, key: Self.seasonSnapshotKey, data: seasonData) }
            }
        } else {
            season = nil; decor = nil; stale = false
            failed = true
        }
    }

    private func uncertain(_ text: String) {
        reset()
        failed = true
        message = text
    }

    func buy(_ item: DecorItem) async {
        guard !busy, !stale, decor?.items.contains(where: { $0.id == item.id }) == true else { return }
        let stamp = epoch
        busy = true; message = nil
        let r = await GardenNet.post("/api/meadow/decor", ["itemId": item.id, "place": place])
        guard stamp == epoch else { return }
        if let r, r.ok, let v = r.decode(DecorBuyReply.self), v.placed.itemId == item.id, (v.balance ?? 0) >= 0 {
            decor?.placed.append(v.placed)
            decor?.balance = v.balance
            fresh = v.placed.id
            busy = false
            message = DecorText.bought(item, place: place)
        } else if place == XmasRoom.place, let r, (400..<500).contains(r.status), let text = r.error?.error, !text.isEmpty {
            // 성탄 거실: 서버가 분명히 거절한 것(자리 다 참·달란트 모자람)은 그 문구 그대로 두고 화면은 지킨다
            busy = false
            message = text
        } else {
            uncertain(r?.error?.error ?? "놓은 결과를 확인하지 못했어요. 장식을 다시 불러와 주세요.")
        }
    }

    func arrange() async {
        guard !busy, !stale, decor != nil else { return }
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
    /// 방금 건 장식 — 성탄 거실에서만 넘긴다(XmasPop)
    var fresh: String? = nil

    var body: some View {
        let items = Dictionary((decor?.items ?? []).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        ForEach(decor?.placed ?? []) { p in
            // 전구 줄은 그림이 아니라 배경을 바꾼다(성탄 거실, 웹 SeasonGarden Decoration)
            if let item = items[p.itemId], item.kind != "lights" {
                let side = width * CGFloat((item.size ?? 10) / 100)
                DecorArt(item: item, side: side)
                    .modifier(XmasPop(active: p.id == fresh))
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
        // 한 그릇에 .task 를 건다 — 정원 ↔ 거실로 갈래가 바뀌어도 다시 불러오지 않게
        VStack(alignment: .leading, spacing: 0) {
            if !model.failed, let season = model.season, season.pro == true, let decor = model.decor,
               model.place == XmasRoom.place, let room = XmasRoom.room(season) {
                XmasRoomCard(model: model, season: season.season ?? SeasonInfo(), room: room, decor: decor)
            } else {
                garden
            }
        }
        .task { await model.load() }
    }

    private var garden: some View {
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
    }
}

/// 성탄 거실 카드(2026-12-17 사용자 확정 시안) — 웹 SeasonGarden 의 room 갈래. 어두운 벽난로 거실의 큰 트리를
/// 달란트로 꾸민다. 장식은 서버가 정한 자리에 걸리고, 전구 줄이 걸리면 불 켠 배경과 반짝임이 들어온다.
/// 자리가 정해져 있어 「자동 정돈」이 없고, 자랑하기(공유)도 이 장소는 받지 않는다(웹과 같다).
struct XmasRoomCard: View {
    @ObservedObject var model: DecorModel
    let season: SeasonInfo
    let room: SeasonRoom
    let decor: DecorReply

    var body: some View {
        let lit = XmasRoom.lightsOn(decor.placed)
        VStack(alignment: .leading, spacing: 10) {
            Text("절기 정원 · \(season.label ?? "성탄절")")
                .font(.body.weight(.bold)).foregroundStyle(XmasRoom.textColor)
                .accessibilityAddTraits(.isHeader)
            XmasRoomCanvas(room: room, decor: decor, lit: lit, fresh: model.fresh)
            Text(XmasRoom.caption(count: decor.placed.count, lit: lit, note: season.note))
                .font(.body).foregroundStyle(XmasRoom.captionColor)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
            VStack(alignment: .leading, spacing: 8) {
                DecorPanel(model: model)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Bq.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(XmasRoom.cardColor, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(XmasRoom.ring, lineWidth: 1))
    }
}

/// 거실 그림 위에 장식·반짝임·「꾸민 것 N개」 — 12-18: 서버 room.view 만큼 가운데를 잘라 트리를 크게 보인다.
/// 안쪽 판은 그림 전체 크기라 장식 좌표·크기는 그림 전체 기준 그대로이고, 잘린 만큼 왼쪽으로 민다.
struct XmasRoomCanvas: View {
    let room: SeasonRoom
    let decor: DecorReply
    let lit: Bool
    var fresh: String? = nil

    var body: some View {
        let v = XmasRoom.view(room)
        GeometryReader { geo in
            let imgW = geo.size.width * CGFloat(100 / v.w)
            let imgH = geo.size.height
            ZStack(alignment: .topLeading) {
                XmasRoom.frameColor
                ZStack(alignment: .topLeading) {
                    GardenRemoteImage(path: room.background(lit: lit), placeholder: false)
                        .frame(width: imgW, height: imgH).clipped()
                        .accessibilityLabel(lit ? "전구가 켜진 큰 트리와 벽난로가 있는 거실" : "벽난로 불빛만 비치는 거실과 장식 없는 큰 트리")
                    DecorLayer(decor: decor, width: imgW, height: imgH, fresh: fresh)
                    if lit {
                        XmasSparkles(width: imgW, height: imgH)
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                            .zIndex(99)
                    }
                    if let fresh, decor.placed.contains(where: { $0.id == fresh && $0.itemId == XmasRoom.lightsId }) {
                        XmasFlash().id(fresh).frame(width: imgW, height: imgH).allowsHitTesting(false).accessibilityHidden(true).zIndex(90)
                    }
                }
                .frame(width: imgW, height: imgH, alignment: .topLeading)
                .offset(x: -imgW * CGFloat(v.x / 100))
                if !decor.placed.isEmpty {
                    Text("꾸민 것 \(decor.placed.count)개")
                        .font(.footnote.weight(.bold)).foregroundColor(XmasRoom.badgeText)
                        .padding(.horizontal, 12).padding(.vertical, 4)
                        .background(XmasRoom.badgeBackground.opacity(0.75), in: Capsule())
                        .overlay(Capsule().stroke(XmasRoom.gold.opacity(0.5), lineWidth: 1))
                        .padding(10)
                        .zIndex(100)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
            .clipped()
        }
        .aspectRatio(CGFloat(v.w / 100 * XmasRoom.imageRatio), contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

/// 전구를 방금 걸었을 때 거실 전체가 한 번 환해진다(웹 .xmas-flash) — 동작 줄이기를 켠 사람에게는 보이지 않는다
struct XmasFlash: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var alpha = 0.0

    var body: some View {
        RadialGradient(colors: [Bq.rgb(0xFFECAA).opacity(0.95), Bq.rgb(0xFFD278).opacity(0.45), Bq.rgb(0xFFC878).opacity(0)],
                       center: UnitPoint(x: 0.5, y: 0.45), startRadius: 0, endRadius: 420)
            .opacity(alpha)
            .onAppear {
                guard !reduceMotion else { return }
                withAnimation(.easeOut(duration: 0.32)) { alpha = 0.85 }
                withAnimation(.easeOut(duration: 1.28).delay(0.32)) { alpha = 0 }
            }
    }
}

/// 방금 건 장식 — 0.2 에서 1.35 로 튀었다가 1 로, 금빛으로 한 번 빛난다(웹 .xmas-pop, 0.9초)
struct XmasPop: ViewModifier {
    let active: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var scale: CGFloat = 1
    @State private var glow = 0.0

    func body(content: Content) -> some View {
        content
            .shadow(color: Bq.rgb(0xFFD678).opacity(glow), radius: 12)
            .scaleEffect(scale, anchor: .bottom)
            .onAppear {
                guard active, !reduceMotion else { return }
                scale = 0.2; glow = 0
                withAnimation(.easeOut(duration: 0.48)) { scale = 1.35; glow = 0.95 }
                withAnimation(.easeInOut(duration: 0.42).delay(0.48)) { scale = 1; glow = 0.35 }
            }
    }
}

/// 전구가 켜졌을 때의 반짝임 — 그림이 아니라 효과(웹 .xmas-spark). 동작 줄이기를 켠 사람에게는 멈춘 빛으로
struct XmasSparkles: View {
    let width: CGFloat
    let height: CGFloat

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(0..<XmasRoom.sparkles.count, id: \.self) { i in
                XmasSpark(delay: (Double(i) * 0.37).truncatingRemainder(dividingBy: 2.4))
                    .frame(width: 8, height: 8)
                    .position(x: width * CGFloat(XmasRoom.sparkles[i].x / 100), y: height * CGFloat(XmasRoom.sparkles[i].y / 100))
            }
        }
        .frame(width: width, height: height, alignment: .topLeading)
    }
}

struct XmasSpark: View {
    let delay: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var bright = false

    var body: some View {
        Circle()
            .fill(RadialGradient(colors: [Bq.rgb(0xFFF8E0), Bq.rgb(0xFFDC96).opacity(0.9), Bq.rgb(0xFFC878).opacity(0)],
                                 center: .center, startRadius: 0, endRadius: 4))
            .opacity(reduceMotion ? 0.8 : (bright ? 1 : 0.15))
            .scaleEffect(reduceMotion ? 1 : (bright ? 1.15 : 0.6))
            .onAppear {
                guard !reduceMotion else { return }
                // 웹 xmas-twinkle 2.4s(0.15 → 1 → 0.15) — 한 번 오가는 데 2.4초
                withAnimation(.easeInOut(duration: 1.2).repeatForever(autoreverses: true).delay(delay)) { bright = true }
            }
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
    /// 긴 설명 펼침 — 기본 접힘(DecorText.detailOpenDefault), 「자세히」/「접기」
    @State private var detailOpen = DecorText.detailOpenDefault

    var body: some View {
        if model.failed {
            Text(model.message ?? "장식을 불러오지 못했어요.").font(.body).foregroundStyle(Bq.body)
            Button("장식 다시 불러오기") { Task { await model.load() } }.buttonStyle(SecondaryButtonStyle())
        } else if let d = model.decor {
            if d.premium != true { locked } else { panel(d) }
        }
    }

    private var locked: some View {
        let preview: (String, String) = model.place == XmasRoom.place ? ("xmas", "예시 화면: 성탄 거실의 큰 트리가 전구와 별, 방울, 양말, 촛불로 꾸며진 모습")
            : model.place == "meadow" ? ("meadow", "예시 화면: 양과 나무, 바위와 들꽃, 등불로 가득 꾸며진 초장")
            : model.place == "stones" ? ("stones", "예시 화면: 다시 세운 돌 들판이 나무와 풀꽃으로 꾸며진 모습")
            : ("season", "예시 화면: 절기 정원이 제철 꽃과 장식으로 꾸며진 모습")
        return VStack(alignment: .leading, spacing: 6) {
            Text(DecorText.title(model.place)).font(GardenStyle.h2).foregroundStyle(Bq.accentStrong).accessibilityAddTraits(.isHeader)
            (Text("지금은 달란트가 모이지 않아요.").bold().foregroundColor(Bq.title)
                + Text(" 달란트는 이용권이 있는 계정에서 쌓여요. \(DecorText.hint(model.place))").foregroundColor(Bq.muted))
                .font(.body)
            SubscribeCta(from: "decor") { Task { await model.load() } }
            // 채우기(scaledToFill) 그림은 받은 칸보다 크게 자기 크기를 알린다 — 그대로 두면 화면보다 넓어져 카드·글이 좌우로 넘쳤다(12-26 실기기 신고).
            // 칸 크기는 빈 색이 정하고 그림은 그 위에 얹어 잘라 낸다
            Color.clear
                .aspectRatio(4 / 3, contentMode: .fit)
                .frame(maxWidth: .infinity)
                .overlay { GardenRemoteImage(path: "/previews/\(preview.0)-example.webp") }
                .clipped()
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
        // 성탄 거실은 자리가 정해져 있다 — 정돈이 없고, 아이템마다 남은 자리를 센다(웹 DecorPanel)
        let xmas = model.place == XmasRoom.place
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(DecorText.title(model.place)).font(GardenStyle.h2).foregroundStyle(Bq.accentStrong).accessibilityAddTraits(.isHeader)
                Spacer()
                Text("달란트 \(balance.grouped) · 놓은 것 \(d.placed.count)/\(cap)").font(.callout).foregroundStyle(Bq.muted)
            }
            // 첫 문장만 — 나머지는 「자세히」를 눌러야 펼쳐진다(2026-12-24)
            VStack(alignment: .leading, spacing: 2) {
                Text(detailOpen ? "\(DecorText.lead(model.place)) \(DecorText.detail(model.place, affordable: affordable))" : DecorText.lead(model.place))
                    .font(.footnote).foregroundStyle(Bq.muted)
                    .fixedSize(horizontal: false, vertical: true)
                Button { detailOpen.toggle() } label: {
                    Text(DecorText.detailToggleLabel(open: detailOpen))
                        .font(.callout.weight(.medium)).foregroundStyle(Bq.accentStrong).underline()
                        .frame(minHeight: 44, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("decor.detailToggle")
            }
            if !xmas {
                Button(model.busy ? "정돈 중…" : "자동 정돈 · 무료") { Task { await model.arrange() } }
                    .buttonStyle(SecondaryButtonStyle())
                    // 저장본(지난번 그림)만 보이는 동안은 누르지 못한다 — 서버 답을 받은 뒤에(안드로이드 DecorState.stale)
                    .disabled(model.busy || model.stale)
            }
            LazyVGrid(columns: columns, spacing: 8) {
                ForEach(d.items) { item in
                    let left: Int? = xmas ? XmasRoom.slotsLeft(item.id, placed: d.placed) : nil
                    let can = balance >= (item.cost ?? 0) && (item.proOnly != true || pro) && d.placed.count < cap && (left ?? 1) > 0
                    Button { Task { await model.buy(item) } } label: {
                        VStack(spacing: 2) {
                            Text("\(item.fallback ?? "") \(item.label)").font(.callout).foregroundStyle(Bq.title)
                            Text("\(item.cost ?? 0) 달란트").font(.footnote).foregroundStyle(Bq.muted)
                            Text(DecorText.itemStatus(item, balance: balance, pro: pro, left: left)).font(.footnote).foregroundStyle(Bq.muted)
                            if let left, left > 0 {
                                Text(DecorText.slotLine(left, hint: item.hint)).font(.footnote).foregroundStyle(Bq.muted)
                            }
                        }
                        .multilineTextAlignment(.center)
                        .padding(8)
                        .frame(maxWidth: .infinity, minHeight: 64)
                        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Bq.line, lineWidth: 1))
                        .opacity(can ? 1 : 0.5)
                    }
                    .buttonStyle(.plain)
                    .disabled(!can || model.busy || model.stale)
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
