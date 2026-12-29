import SwiftUI

// 선한 목자의 초장(/meadow) — 안드로이드 Meadow.kt, 응답 GET /api/meadow(계약 meadow.json), 초대 코드 받기 POST /api/invite/claim.

struct MeadowSheep: Decodable, Equatable, Identifiable {
    let id: String
    var grown: Bool? = nil
    var days: Int? = nil
    var nickname: String? = nil
    var quizzes: Int? = nil
    var fruits: Int? = nil
}
struct MeadowFlock: Decodable, Equatable { var sheep: Int? = nil; var lambs: Int? = nil; var flock: [MeadowSheep]? = nil }
struct MeadowNextStage: Decodable, Equatable { let label: String; let remaining: Int }
struct MeadowStage: Decodable, Equatable { var label: String? = nil; var next: MeadowNextStage? = nil }
struct MeadowSelf: Decodable, Equatable { let nickname: String; var quizzes: Int? = nil; var fruits: Int? = nil; var invited: Int? = nil }
struct MeadowReply: Decodable, Equatable {
    var loggedIn: Bool? = nil
    var userCode: String? = nil
    var premium: Bool? = nil
    var flock: MeadowFlock? = nil
    var stage: MeadowStage? = nil
    /** 서버 키는 "self" */
    var me: MeadowSelf? = nil
    var decorations: [DecorPlaced]? = nil

    enum CodingKeys: String, CodingKey {
        case loggedIn, userCode, premium, flock, stage, decorations
        case me = "self"
    }
}

struct MeadowPlaced: Identifiable {
    let sheep: MeadowSheep
    let isSelf: Bool
    let left: Double
    let top: Double
    let scale: Double
    let flip: Bool
    var id: String { sheep.id }
}

enum MeadowLayout {
    static let perPage = 10
    /** 웹 place(): 5줄, 황금비 가로, 원근 — 같은 순번은 같은 자리 */
    static func place(_ flock: [MeadowSheep], offset: Int) -> [MeadowPlaced] {
        flock.enumerated().map { pair -> MeadowPlaced in
            let sheep = pair.element
            let i = offset + pair.offset
            let depth = (Double(i % 5) + StatsMath.jitter(i, 3) * 0.7) / 5
            let left = 11 + (Double(i) * 0.618033 + StatsMath.jitter(i, 1) * 0.09).truncatingRemainder(dividingBy: 1) * 78
            return MeadowPlaced(sheep: sheep, isSelf: false, left: left, top: 63 + depth * (94 - 63), scale: 0.6 + depth * 0.55, flip: StatsMath.jitter(i, 2) < 0.4)
        }
    }
    static func me(_ s: MeadowSelf) -> MeadowPlaced {
        MeadowPlaced(sheep: MeadowSheep(id: "self", grown: true, nickname: s.nickname), isSelf: true, left: 50, top: 95, scale: 1.2, flip: false)
    }
}

/// 초대 코드 받기 결과를 모를 때의 문장 — 「연결」 문구는 연결이 끊겼을 때만. 서버가 거절했으면 서버 문장(R2 P2-6)
enum MeadowClaimText {
    static var network: String { bqCopy("초대 결과를 확인하지 못했어요. 연결을 확인한 뒤 다시 시도해 주세요.") }
    static var rejected: String { bqCopy("초대 코드를 받지 못했어요. 잠시 후 다시 시도해 주세요.") }

    static func unknown(_ r: ApiResult) -> String {
        switch r {
        case .http: return GroupApi.message(r, rejected)
        case .network, .ok: return network
        }
    }
}

@MainActor
final class MeadowModel: ObservableObject {
    @Published var data: MeadowReply?
    @Published var failed = false
    @Published var codeBusy = false
    @Published var codeNotice: String?
    private var epoch = 0

    func load() async {
        epoch += 1
        let stamp = epoch
        data = nil; failed = false
        let r = await ApiClient.shared.get("/api/meadow")
        guard stamp == epoch else { return }
        if case .ok(_, let d) = r, let v = ApiClient.decode(MeadowReply.self, d), v.loggedIn != true || !(v.userCode ?? "").isEmpty {
            data = v
        } else {
            failed = true
        }
    }

    func claim(_ raw: String) async {
        let code = raw.trimmingCharacters(in: .whitespaces)
        guard !codeBusy, data?.loggedIn == true, (3...12).contains(code.count) else { return }
        codeBusy = true; codeNotice = nil
        let r = await ApiClient.shared.postJSON("/api/invite/claim", ["code": code])
        var welcomed: Bool?
        var reward: Int?
        if case .ok(_, let d) = r, let reply = ApiClient.decode(InviteClaimReply.self, d) { welcomed = reply.welcomed; reward = reply.reward }
        switch welcomed {
        case .some(true): codeNotice = TalentCopy.withInviteGift(bqCopy("초대를 받았어요. 그분의 초장에 양 한 마리가 생겼어요 🌿"), reward: reward, sep: " ")
        case .some(false): codeNotice = "코드를 찾을 수 없거나, 이미 이 앱을 쓰던 기기예요. (한 기기는 한 번만 양이 돼요)"
        case .none: codeNotice = MeadowClaimText.unknown(r)
        }
        codeBusy = false
    }
}

struct GardenMeadowView: View {
    @StateObject private var model = MeadowModel()
    @StateObject private var decor = DecorModel(place: "meadow")
    @Environment(\.gardenGo) private var go
    @State private var page = 0
    @State private var picked: String?
    @State private var guide = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(spacing: 4) {
                    Text("선한 목자의 초장").font(Bq.display(24, relativeTo: .title)).foregroundStyle(Bq.title).accessibilityAddTraits(.isHeader)
                    Text(bqCopy("내가 말씀으로 초대한 친구 한 사람이 양 한 마리예요.")).font(.footnote).foregroundStyle(Bq.muted).multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                OnboardingHint("meadow")
                if let d = model.data {
                    content(d)
                } else if model.failed {
                    GardenRetry(message: "초장을 불러오지 못했어요.") { Task { await reload() } }
                } else {
                    JesusLoadingView()
                }
            }
            .padding(16)
        }
        .background(Bq.page.ignoresSafeArea())
        .navigationTitle("초장")
        .navigationBarTitleDisplayMode(.inline)
        .task { await reload() }
        .refreshable { await reload() }
        .sheet(isPresented: $guide) {
            MeadowGuide(items: decor.decor?.items ?? []) { guide = false }
                .presentationDetents([.large])
        }
    }

    private func reload() async {
        await model.load()
        await decor.load()
    }

    @ViewBuilder private func content(_ d: MeadowReply) -> some View {
        let all = d.flock?.flock ?? []
        let pages = max(1, (all.count + MeadowLayout.perPage - 1) / MeadowLayout.perPage)
        let pg = min(max(page, 0), pages - 1)
        let placed = MeadowLayout.place(Array(all.dropFirst(pg * MeadowLayout.perPage).prefix(MeadowLayout.perPage)), offset: pg * MeadowLayout.perPage)
            + (d.me.map { [MeadowLayout.me($0)] } ?? [])
        field(d, placed: placed)
        GardenPager(page: pg, pages: pages, label: "양 보기", total: all.count, unit: "마리", style: .every) { page = $0 }
        if let picked {
            MeadowSheepCard(data: d, picked: picked)
        } else if !placed.isEmpty {
            Text("양을 누르면 그 양의 활동을 볼 수 있어요").font(.body).foregroundStyle(Bq.muted).frame(maxWidth: .infinity)
        }
        if d.loggedIn == true {
            VStack(alignment: .leading, spacing: 8) {
                DecorPanel(model: decor)
                DecorSharePanel(model: decor).bqSwitchHidden("decorShare")
            }
            .bqCard()
        }
        HStack(spacing: 10) {
            countTile("\(d.flock?.sheep ?? 0)", "다 자란 양 (가입까지)")
            countTile("\(d.flock?.lambs ?? 0)", "새끼 양 (둘러보는 중)")
        }
        HStack(spacing: 12) {
            Text(d.stage?.label ?? "첫 양을 기다려요").font(.callout.weight(.bold)).foregroundStyle(Bq.title)
            Spacer()
            if let n = d.stage?.next { Text("\(n.label)까지 \(n.remaining)마리").font(.body).foregroundStyle(Bq.muted) }
        }
        .bqCard()
        if d.loggedIn == true, let code = d.userCode { MeadowInviteCard(code: code) }
        if d.loggedIn == true {
            MeadowCodeEntry(busy: model.codeBusy, notice: model.codeNotice) { c in Task { await model.claim(c) } }
        } else {
            Text(bqCopy("로그인하면 내 초대 링크가 만들어지고, 데려온 친구가 초장의 양이 돼요.")).font(.body).foregroundStyle(Bq.body)
            Button("로그인하러 가기") { go("/login") }.buttonStyle(PrimaryButtonStyle())
        }
        Button("🏆 랭킹 보기 — 양·퀴즈·열매 10위까지") { go("/ranking") }.buttonStyle(SecondaryButtonStyle())
        // 뷰 빌더 칸 수(10)를 넘지 않게 끝의 두 줄을 한 묶음으로
        Group {
            Text("이미 성경 퀴즈 노트를 쓰고 있는 기기나 내 링크로는 양이 생기지 않아요. 랭킹에 올라가는 건 친구가 로그인까지 마친 '다 자란 양'이에요."
                 + (d.me != nil ? bqCopy(" 맨 앞 '나' 이름표를 단 양은 구독 회원에게 드리는 내 양이라 위 숫자에는 세지 않아요.") : ""))
                .font(.body).foregroundStyle(Bq.body)
            // 안드로이드 Meadow.kt 맨 아래 「모임으로 돌아가기」 — 정원 경로 열기(GardenRouter)는 모임을 열지 않으니 탭 구조의 경로 열기로 보낸다
            Button("모임으로 돌아가기") { PushRouter.shared.open(url: "/group") }
                .font(.body).foregroundStyle(Bq.accentStrong)
                .frame(minHeight: 44)
        }
    }

    private func countTile(_ n: String, _ label: String) -> some View {
        VStack(spacing: 2) {
            Text(n).font(Bq.display(24, relativeTo: .title)).foregroundStyle(Bq.accentStrong)
            Text(label).font(.callout).foregroundStyle(Bq.muted).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, minHeight: 72)
        .bqCard()
    }

    private func field(_ d: MeadowReply, placed: [MeadowPlaced]) -> some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            ZStack(alignment: .topLeading) {
                GardenRemoteImage(path: "/meadow/meadow.webp").frame(width: w, height: h).clipped()
                    .accessibilityLabel("새벽 햇살이 비치는 초장")
                DecorLayer(decor: decor.decor, width: w, height: h)
                ForEach(placed) { p in sheep(p, w: w, h: h) }
                Button { guide = true } label: {
                    Label("초장 꾸미기", systemImage: "info.circle").font(.footnote.weight(.semibold))
                        .foregroundColor(Bq.rgb(0x3F5638))
                        .padding(.horizontal, 14).frame(minHeight: 44)
                        .background(Color.white.opacity(0.85), in: Capsule())
                }
                .buttonStyle(.plain)
                // 가운데 좌표를 못박으면 글자가 커질 때 오른쪽이 그림 모서리에 잘린다 — 오른쪽 위 가장자리에 붙인다(12-26 검수)
                .padding(12)
                .frame(width: w, height: h, alignment: .topTrailing)
                .zIndex(1001)
                if placed.isEmpty {
                    Text(d.loggedIn == true ? bqCopy("아직 초장이 비어 있어요. 친구를 초대하면 첫 양이 찾아와요.") : "로그인하면 내 초장이 열려요.")
                        .font(.footnote.weight(.medium)).foregroundColor(Bq.rgb(0x3F5638))
                        .shadow(color: .white.opacity(0.7), radius: 2, y: 1)
                        .multilineTextAlignment(.center)
                        .frame(width: max(w - 48, 0))
                        .padding(.bottom, 14)
                        .frame(width: w, height: h, alignment: .bottom)
                }
            }
        }
        .aspectRatio(16 / 9, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private func sheep(_ p: MeadowPlaced, w: CGFloat, h: CGFloat) -> some View {
        let grown = p.sheep.grown == true
        let sh = h * CGFloat((grown ? 20 : 14) * p.scale / 100)
        let sw = sh * (grown ? 419.0 / 380.0 : 267.0 / 300.0)
        let on = picked == p.sheep.id
        let label = p.isSelf ? "내 양" : grown ? "\(p.sheep.nickname ?? "이름 없는") 양" : "새끼 양"
        return Button { picked = on ? nil : p.sheep.id } label: {
            ZStack(alignment: .top) {
                GardenRemoteImage(path: "/meadow/" + (grown ? "sheep-stand.webp" : "lamb.webp"), fill: false, placeholder: false)
                    .frame(width: sw, height: sh)
                    .scaleEffect(x: p.flip ? -1 : 1, y: 1)
                if p.isSelf {
                    Text("나").font(.system(size: 13, weight: .bold)).foregroundColor(Bq.rgb(0x3F5638))
                        .padding(.horizontal, 6)
                        .background(Color.white.opacity(0.9), in: Capsule())
                }
            }
            .frame(width: max(sw, 44), height: max(sh, 44))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(label) 활동 보기")
        .accessibilityAddTraits(on ? .isSelected : [])
        .position(x: w * CGFloat(p.left / 100), y: h * CGFloat(p.top / 100) - sh / 2)
        .zIndex(p.top * 10)
    }
}

struct MeadowSheepCard: View {
    let data: MeadowReply
    let picked: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if picked == "self", let me = data.me {
                Text("🐑 \(me.nickname) · 나").font(.body.weight(.bold)).foregroundStyle(Bq.title)
                Text("푼 퀴즈 \(me.quizzes ?? 0) · 맺은 열매 \(me.fruits ?? 0)").font(.callout).foregroundStyle(Bq.muted)
                Text((me.invited ?? 0) > 0 ? "내가 데려온 양 \(me.invited ?? 0)마리" : bqCopy("아직 데려온 양이 없어요 — 아래 초대 링크를 보내보세요")).font(.callout).foregroundStyle(Bq.muted)
            } else if let s = (data.flock?.flock ?? []).first(where: { $0.id == picked }) {
                if s.grown == true {
                    Text("🐑 \(s.nickname ?? "이름 없는 양")").font(.body.weight(.bold)).foregroundStyle(Bq.title)
                    Text((s.days ?? 0) == 0 ? "오늘 함께하게 됐어요" : "함께한 지 \(s.days ?? 0)일째").font(.callout).foregroundStyle(Bq.muted)
                    Text("푼 퀴즈 \(s.quizzes ?? 0) · 맺은 열매 \(s.fruits ?? 0)").font(.callout).foregroundStyle(Bq.muted)
                } else {
                    Text(bqCopy("🐣 아직 이름이 없는 새끼 양")).font(.body.weight(.bold)).foregroundStyle(Bq.title)
                    Text((s.days ?? 0) == 0 ? bqCopy("오늘 초대 링크로 들어왔어요") : "\(s.days ?? 0)일 전 초대 링크로 들어왔어요").font(.callout).foregroundStyle(Bq.muted)
                    Text("친구가 로그인하면 다 자란 양이 돼요").font(.callout).foregroundStyle(Bq.muted)
                }
            }
        }
        .bqCard()
    }
}

struct MeadowInviteCard: View {
    let code: String
    @State private var copied = false

    var body: some View {
        let url = ApiClient.shared.origin.absoluteString + "/?ref=\(code)"
        let message = "성경 퀴즈 노트에서 함께 말씀을 외워요 🌿\n\(url)"
        VStack(alignment: .leading, spacing: 8) {
            Text(bqCopy("🐑 친구를 초장으로 초대하기")).font(.body.weight(.bold)).foregroundStyle(Bq.title).accessibilityAddTraits(.isHeader)
            Text("이 링크를 카카오톡으로 보내주세요. 친구가 처음 들어오면 새끼 양이 한 마리 생기고, 그 친구가 로그인하면 다 자란 양이 돼요.")
                .font(.callout).foregroundStyle(Bq.muted)
            HStack(spacing: 8) {
                Button(copied ? "복사됐어요! 친구에게 보내주세요" : bqCopy("초대 링크 복사하기")) {
                    UIPasteboard.general.string = message
                    copied = true
                    Task { try? await Task.sleep(nanoseconds: 2_500_000_000); copied = false }
                }
                .buttonStyle(PrimaryButtonStyle())
                BqShareButton(request: .meadowInvite(code: code, url: url, message: message, origin: ApiClient.shared.origin.absoluteString)) { Text("공유") }
                    .buttonStyle(SecondaryButtonStyle())
                    .frame(width: 88)
                    .accessibilityLabel("공유하기")
            }
            Text(url).font(.footnote.monospaced()).foregroundStyle(Bq.muted).textSelection(.enabled)
            Text(TalentCopy.inviteReward).font(.callout).foregroundStyle(Bq.muted)
        }
        .bqCard()
    }
}

struct MeadowCodeEntry: View {
    let busy: Bool
    let notice: String?
    let claim: (String) -> Void
    @State private var code = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(bqCopy("누군가에게 초대 코드를 받았나요? 여기에 넣어주세요.")).font(.callout).foregroundStyle(Bq.muted)
            HStack(spacing: 8) {
                TextField("예: T009", text: $code)
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
                    .padding(.horizontal, 12).frame(minHeight: 48)
                    .background(Bq.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Bq.line, lineWidth: 1))
                    .onChange(of: code) { v in
                        let clean = String(v.uppercased().filter { ("A"..."Z").contains($0) || ("0"..."9").contains($0) }.prefix(8))
                        if clean != v { code = clean }
                    }
                Button("받기") { claim(code) }
                    .buttonStyle(PrimaryButtonStyle())
                    .frame(width: 88)
                    .disabled(busy || code.count < 3)
            }
            if let notice { Text(notice).font(.callout).foregroundStyle(Bq.body) }
        }
        .bqCard()
    }
}

/// 초장 안내 — 웹 MeadowGuide: 양을 늘리는 법, 달란트로 꾸미기와 장식 목록, 「알겠어요」
struct MeadowGuide: View {
    let items: [DecorItem]
    let close: () -> Void

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("🐑 양을 늘리는 법").font(.body.weight(.bold)).foregroundStyle(Bq.title)
                        (Text(bqCopy("내 초대 링크로 친구가 처음 들어오면 ")) + Text("새끼 양").bold() + Text("이 한 마리 생기고, 그 친구가 로그인까지 마치면 ")
                            + Text("다 자란 양").bold() + Text(bqCopy("이 돼요. 링크는 아래 ‘친구를 초장으로 초대하기’에서 복사할 수 있어요.")))
                            .font(.body).foregroundColor(Bq.accentStrong)
                        Text("이미 성경 퀴즈 노트를 쓰고 있는 기기로는 양이 생기지 않아요. 랭킹에 올라가는 것은 다 자란 양이에요.").font(.body).foregroundStyle(Bq.muted)
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Bq.softPanel, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    Text(bqCopy("🌿 달란트로 꾸미기")).font(.body.weight(.bold)).foregroundStyle(Bq.title)
                    Text("출석과 퀴즈로 모은 달란트로 초장에 풀과 꽃을 심을 수 있어요. \(TalentCopy.forEveryone).").font(.body).foregroundStyle(Bq.muted)
                    Text(TalentCopy.moreWaysTitle).font(.body.weight(.bold)).foregroundStyle(Bq.title)
                    Text(TalentCopy.moreWays).font(.body).foregroundStyle(Bq.muted)
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                        ForEach(items) { it in
                            VStack(spacing: 4) {
                                DecorArt(item: it, side: 48)
                                Text(it.label).font(.body.weight(.bold)).foregroundStyle(Bq.title).multilineTextAlignment(.center)
                                Text("\(it.cost ?? 0) 달란트").font(.body).foregroundStyle(Bq.muted)
                                if let h = it.hint, !h.isEmpty { Text(h).font(.callout).foregroundStyle(Bq.muted).multilineTextAlignment(.center) }
                            }
                            .padding(.horizontal, 8).padding(.vertical, 12)
                            .frame(maxWidth: .infinity, minHeight: 120, alignment: .top)
                            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Bq.line, lineWidth: 1))
                        }
                    }
                    Button("알겠어요", action: close).buttonStyle(PrimaryButtonStyle()).padding(.top, 8)
                }
                .padding(20)
            }
            .background(Bq.page.ignoresSafeArea())
            .navigationTitle("초장 꾸미기")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("닫기", action: close) } }
        }
    }
}
