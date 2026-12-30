import SwiftUI

// 모임 초대(/join/{code}) — 안드로이드 Invites.kt JoinScreen(웹 app/join/[code]/page.tsx), 응답 GET /api/group/invite/{code}(계약 group-invite.json).
// 말씀 선물(/gift/{code}, ?ref=) — 안드로이드 GiftScreen·GiftViewModel(웹 app/gift/[code]/page.tsx·GiftView·InviteCatcher), 응답 GET /api/gift/{code}.
// 유니버설 링크 진입은 handleInviteURL(_:) 하나 — 탭 연결(모임 탭 고르기)은 리드가 한다.

struct InvitePreview: Decodable, Equatable {
    let name: String
    var leaderNickname: String?
    var members: Int?
    var maxMembers: Int?
    var left: Int?
    var full: Bool?
    var expired: Bool?
    var ttlDays: Int?
}

struct InviteGiftCard: Decodable, Equatable {
    let senderName: String
    var message: String?
    var fruitSeal: Bool?
    let verseId: Int
    let verseText: String
    let reference: String
}

/// reward — 초대받은 사람이 이번 claim 으로 받은 달란트. 숫자나 {amount} 어느 모양이든 읽고, 없거나 모르는 모양이면 nil
/// (모르는 모양이어도 welcomed 는 살린다 — 보상 필드 때문에 초대 안내가 사라지면 안 된다. 안드로이드 InviteClaim.rewardAmount)
struct InviteClaimReply: Decodable {
    var welcomed: Bool?
    var reward: Int? = nil
    private enum Keys: String, CodingKey { case welcomed, reward }
    private struct Amount: Decodable { var amount: Int? }
    init(welcomed: Bool?, reward: Int? = nil) { self.welcomed = welcomed; self.reward = reward }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        welcomed = try? c.decodeIfPresent(Bool.self, forKey: .welcomed)
        let n = (try? c.decodeIfPresent(Int.self, forKey: .reward)) ?? (try? c.decodeIfPresent(Amount.self, forKey: .reward))?.amount
        reward = (n ?? 0) > 0 ? n : nil
    }
}

enum InviteText {
    static func badge(_ p: InvitePreview) -> String { p.full == true ? "자리가 찼어요" : "\(p.left ?? 0)자리 남음" }
    static func action(_ p: InvitePreview) -> String { p.full == true ? "모임 보러 가기" : "참여하기" }
    static func expired(_ p: InvitePreview) -> String { "이 초대 링크는 만료됐어요 (링크는 \(p.ttlDays ?? 7)일 동안 열려 있어요).\n리더에게 새 링크를 받아주세요." }

    private static func lowerAlnum(_ s: String, _ range: ClosedRange<Int>) -> Bool {
        range.contains(s.count) && s.allSatisfy { $0.isASCII && ($0.isNumber || ($0.isLetter && $0.isLowercase)) }
    }
    /// 서버와 같은 모양 검사 — 아니면 부르지 않고 없는 링크로 본다
    static func validJoin(_ code: String) -> Bool { lowerAlnum(code, 4...16) }
    static func validGift(_ code: String) -> Bool { lowerAlnum(code, 6...16) }

    /// 받은 말씀 낭독 단추 — 안드로이드 Invites.kt: 재생 중 「⏸ 낭독 멈추기」, 받는 중 「불러오기 취소」, 아니면 「▶ 말씀 낭독 듣기」.
    /// iOS Narrator 는 받는 동안에도 playing 이 참이라 받는 중을 먼저 본다
    static func listenLabel(loading: Bool, playing: Bool) -> String {
        if loading { return "불러오기 취소" }
        return playing ? "⏸ 낭독 멈추기" : "▶ 말씀 낭독 듣기"
    }
    static let audioFailed = "음원을 불러오지 못했어요. 연결을 확인하고 다시 들어 주세요."
}

/// 앱으로 열린 주소 중 모임 탭이 받는 것
enum InviteLink: Equatable {
    /// /join/{code} — 초대 미리보기
    case join(String)
    /// /group?join={code} — 바로 합류(미리보기의 「참여하기」와 같은 동작)
    case joinNow(String)
    /// /group?g={모임 id} — 그 모임을 고른 채 연다(알림이 쓰는 주소, 서버 lib/jobs/group-notify groupUrl)
    case pick(String)
    case group
    case meeting
    case goldenbell(String?)
    case gift(String, ref: String?)

    static let hosts: Set<String> = ["biblequiznote.com", "www.biblequiznote.com", "play.biblequiznote.com"]

    static func parse(_ url: URL) -> InviteLink? {
        guard url.scheme == "https", let host = url.host?.lowercased(), hosts.contains(host) else { return nil }
        let comps = URLComponents(url: url, resolvingAgainstBaseURL: false)
        let q = Dictionary((comps?.queryItems ?? []).map { ($0.name, $0.value ?? "") }, uniquingKeysWith: { a, _ in a })
        var path = url.path
        while path.count > 1 && path.hasSuffix("/") { path.removeLast() }
        let parts = path.split(separator: "/").map(String.init)
        if parts.count == 2 && parts[0] == "join", parts[1].count <= 32, parts[1].allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }) {
            return .join(parts[1])
        }
        if parts.count == 2 && parts[0] == "gift" { return .gift(parts[1], ref: q["ref"]) }
        switch path {
        case "/group":
            if let code = q["join"], !code.isEmpty { return .joinNow(code) }
            if let g = q["g"], GroupSelection.valid(g) { return .pick(g) }
            return .group
        case "/group/meeting": return .meeting
        case "/goldenbell": return .goldenbell(q["code"].flatMap { GoldenbellText.validCode($0) ? $0 : nil })
        default: return nil
        }
    }
}

/// 받은 링크를 모임 탭에 넘기는 우편함 — 모임 탭이 아직 안 열렸어도 열리면 받는다
@MainActor
final class InviteLinks: ObservableObject {
    static let shared = InviteLinks()
    @Published var pending: InviteLink?
}

/// 유니버설 링크 진입 — 모임 탭이 받을 주소면 우편함에 넣고 true. 리드는 true 일 때 모임 탭을 고른다.
@MainActor
@discardableResult
func handleInviteURL(_ url: URL) -> Bool {
    guard let link = InviteLink.parse(url) else { return false }
    InviteLinks.shared.pending = link
    return true
}

// MARK: 초대 미리보기

struct InviteJoinView: View {
    let code: String
    /// 「참여하기」 — 모임 화면이 합류를 맡는다(웹 /group?join=)
    let onJoin: (String) -> Void
    @State private var preview: InvitePreview?
    @State private var missing = false
    @State private var failed = false
    @State private var attempt = 0
    @Environment(\.groupGo) private var go
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                if missing {
                    Text("🍂").font(.system(size: 40))
                    Text(bqCopy("초대 링크를 찾을 수 없어요. 리더에게 다시 받아주세요.")).multilineTextAlignment(.center)
                    GroupLink("성경 퀴즈 노트로 가기") { if let go { go("/") } else { dismiss() } }
                } else if failed {
                    Text(bqCopy("초대를 불러오지 못했어요."))
                    Button("다시 시도") { attempt += 1 }.buttonStyle(SecondaryButtonStyle())
                } else if let p = preview {
                    Text("모임 초대").foregroundStyle(Bq.muted)
                    Text(p.name).font(Bq.display(27, relativeTo: .largeTitle)).bold().foregroundStyle(Bq.title).multilineTextAlignment(.center)
                        .accessibilityAddTraits(.isHeader)
                    GroupCard {
                        HStack {
                            Text("리더 \(p.leaderNickname ?? "") · 조원 \(p.members ?? 0)\((p.maxMembers ?? 0) > 0 ? " / \(p.maxMembers ?? 0)" : "")명").font(.subheadline)
                            Spacer()
                            Text(InviteText.badge(p)).font(.subheadline.bold()).padding(.horizontal, 10).padding(.vertical, 4)
                                .background(Bq.softPanel, in: Capsule())
                        }
                        Text("서로의 암송을 들어주고, 구절에 한 줄씩 남기고, 궁금한 것을 물어보는 조예요. 채팅방은 없어요 — 모든 이야기가 말씀에 붙어 있어요.")
                        Text("보이는 것은 닉네임뿐이고, 1:1 대화는 없어요.")
                        Text(bqCopy("무료로도 조원의 암송을 들어주고 “잘 외웠어요”를 줄 수 있어요. 내가 한 절을 맡아 암송을 부탁하는 것은 구독 회원 기능이에요."))
                    }
                    if p.expired == true {
                        Text(InviteText.expired(p)).multilineTextAlignment(.center).foregroundStyle(Bq.amberFg)
                            .padding(14).frame(maxWidth: .infinity)
                            .background(Bq.amberBg, in: RoundedRectangle(cornerRadius: 16))
                    } else {
                        Button(InviteText.action(p)) { onJoin(code) }.buttonStyle(PrimaryButtonStyle())
                    }
                } else {
                    JesusLoadingView()
                }
            }
            .padding(.horizontal, 20).padding(.vertical, 32)
        }
        .background(Bq.page.ignoresSafeArea())
        .navigationTitle("모임 초대")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: attempt) { await load() }
    }

    private func load() async {
        guard InviteText.validJoin(code) else { missing = true; return }
        failed = false
        let r = await GroupApi.get("/api/group/invite/\(code)")
        switch r {
        case .ok: preview = GroupApi.decode(InvitePreview.self, r); if preview == nil { failed = true }
        case .http(let status, _): if status == 404 { missing = true } else { failed = true }
        case .network: failed = true
        }
    }
}

// MARK: 말씀 선물

@MainActor
final class InviteGiftModel: ObservableObject {
    @Published var gift: InviteGiftCard?
    @Published var missing = false
    @Published var failed = false
    @Published var welcomed = false
    @Published var inviteReward: Int?
    private var inviteTried = false
    private var epoch = 0

    func load(code: String, ref: String?) async {
        epoch += 1
        let stamp = epoch
        gift = nil
        missing = false
        failed = false
        guard InviteText.validGift(code) else { missing = true; return }
        let r = await ApiClient.shared.get("/api/gift/\(code)")
        guard stamp == epoch else { return }
        let g = GroupApi.decode(InviteGiftCard.self, r).flatMap { c -> InviteGiftCard? in
            c.verseId > 0 && !c.verseText.trimmingCharacters(in: .whitespaces).isEmpty && !c.reference.isEmpty && !c.senderName.isEmpty ? c : nil
        }
        if let g { gift = g } else if GroupApi.status(r) == 404 { missing = true } else { failed = true }
        // 초대 코드(?ref=)가 붙은 선물이면 초대를 한 번 받는다 — 로그인하면 그 친구의 초장에 양이 자란다
        if g != nil, let invite = ref?.trimmingCharacters(in: .whitespaces), (3...12).contains(invite.count), !inviteTried {
            inviteTried = true
            let reply = await ApiClient.shared.postJSON("/api/invite/claim", ["code": invite])
            guard stamp == epoch else { return }
            let claim = GroupApi.decode(InviteClaimReply.self, reply)
            welcomed = claim?.welcomed == true
            inviteReward = welcomed ? claim?.reward : nil
        }
    }
}

struct InviteGiftView: View {
    let code: String
    var ref: String?
    @StateObject private var model = InviteGiftModel()
    @ObservedObject private var narrator = Narrator.shared
    @Environment(\.groupPush) private var push
    @Environment(\.groupGo) private var go
    @Environment(\.dismiss) private var dismiss

    private let cream = Bq.rgb(0xFBF8EE)
    private let soft = Bq.rgb(0xEFE7CD)
    private let paper = Bq.rgb(0xF7F3E4)
    private let ink = Bq.rgb(0x3C5136)

    var body: some View {
        Group {
            if model.missing {
                VStack(spacing: 12) {
                    Text("🍂").font(.system(size: 40))
                    Text(bqCopy("선물을 찾을 수 없어요. 링크를 다시 확인해 주세요.")).multilineTextAlignment(.center).foregroundStyle(Bq.muted)
                    GroupLink("성경 퀴즈 노트로 가기", color: Bq.muted) { if let go { go("/") } else { dismiss() } }
                }
                .padding(24)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Bq.page.ignoresSafeArea())
            } else {
                card
            }
        }
        .navigationTitle("말씀 선물")
        .navigationBarTitleDisplayMode(.inline)
        .task { await model.load(code: code, ref: ref) }
        .onDisappear { if let g = model.gift, narrator.current == g.verseId { narrator.stop() } }
    }

    private var card: some View {
        ScrollView {
            VStack(spacing: 24) {
                if model.welcomed {
                    Text(TalentCopy.withInviteGift(bqCopy("친구의 초대로 오셨네요 🐑\n로그인하면 그 친구의 초장에 양 한 마리가 자라요."), reward: model.inviteReward))
                        .font(.subheadline).multilineTextAlignment(.center).foregroundStyle(Bq.rgb(0x47603F))
                        .padding(.horizontal, 16).padding(.vertical, 12).frame(maxWidth: .infinity)
                        .background(Bq.rgb(0xE6EEE0), in: RoundedRectangle(cornerRadius: 16))
                }
                if model.failed {
                    Text(bqCopy("선물을 불러오지 못했어요.")).foregroundStyle(cream)
                    Button("다시 시도") { Task { await model.load(code: code, ref: ref) } }.foregroundStyle(cream)
                        .padding(.horizontal, 16).frame(minHeight: 44).overlay(Capsule().stroke(cream, lineWidth: 1))
                } else if let g = model.gift {
                    giftBody(g)
                } else {
                    Text("불러오는 중…").foregroundStyle(cream)
                }
                Text(Copyright.short).font(.footnote).foregroundStyle(soft.opacity(0.7)).accessibilityLabel(Copyright.notice)
            }
            .padding(.horizontal, 24).padding(.vertical, 56)
            .frame(maxWidth: .infinity)
        }
        .background(
            LinearGradient(stops: [.init(color: Bq.rgb(0x2E3C2A), location: 0), .init(color: Bq.rgb(0x4A6142), location: 0.34),
                                   .init(color: Bq.rgb(0x8AA27B), location: 0.68), .init(color: Bq.rgb(0xD9C9A3), location: 1)],
                           startPoint: .top, endPoint: .bottom)
            .ignoresSafeArea()
        )
    }

    @ViewBuilder private func giftBody(_ g: InviteGiftCard) -> some View {
        let mine = narrator.current == g.verseId
        Text("🌿 \(g.senderName)님이 말씀을 보냈어요").font(.subheadline.weight(.medium)).foregroundStyle(Bq.rgb(0xF4EFDD).opacity(0.9)).multilineTextAlignment(.center)
        Text(g.verseText).font(Bq.display(24, relativeTo: .title)).lineSpacing(12).foregroundStyle(cream).multilineTextAlignment(.center)
            .shadow(color: Bq.rgb(0x1E2819).opacity(0.45), radius: 7, y: 1)
            .frame(maxWidth: 448)
        FlowLayout(spacing: 8) {
            Text("— \(g.reference)").font(.subheadline).foregroundStyle(soft.opacity(0.85))
            if g.fruitSeal == true {
                Text("🍎 \(g.senderName)님이 암송으로 열매 맺은 말씀").font(.subheadline).foregroundStyle(soft.opacity(0.85))
                    .padding(.horizontal, 8).padding(.vertical, 2).background(Bq.rgb(0xFFF3D0).opacity(0.2), in: Capsule())
            }
        }
        if let m = g.message, !m.isEmpty {
            Text("“\(m)”").multilineTextAlignment(.center).foregroundStyle(paper)
                .padding(.horizontal, 20).padding(.vertical, 14).frame(maxWidth: 320)
                .background(Bq.rgb(0x1F2A1B).opacity(0.35), in: RoundedRectangle(cornerRadius: 16))
        }
        VStack(spacing: 12) {
            Button {
                if mine { narrator.stop() } else { narrator.play(verses: [(g.verseId, TTSPath.quiz(g.verseId))], title: g.reference) }
            } label: {
                Text(InviteText.listenLabel(loading: mine && narrator.loading, playing: mine && narrator.playing)).font(.subheadline.weight(.medium)).foregroundStyle(paper)
                    .padding(.horizontal, 20).frame(minHeight: 44)
                    .background(Bq.rgb(0x1F2A1B).opacity(0.25), in: Capsule())
                    .overlay(Capsule().stroke(Bq.rgb(0xF4EFDD).opacity(0.4), lineWidth: 1))
            }
            .buttonStyle(.plain)
            .bqSwitchHidden("narration")
            // 안드로이드 Invites.kt — 이 구절 음원이 실패했을 때만, 같은 문장
            if narrator.error != nil, narrator.failedVerse == g.verseId {
                Text(InviteText.audioFailed).font(.subheadline).foregroundStyle(cream).multilineTextAlignment(.center)
            }
            // 받은 바로 그 구절이 첫 문제로 나온다
            Button {
                if mine { narrator.stop() }
                push(.quiz(verseId: g.verseId))
            } label: {
                Text("나도 이 말씀 심어보기").bold().foregroundStyle(ink)
                    .padding(.horizontal, 28).frame(minHeight: 50)
                    .background(paper, in: Capsule())
                    .shadow(color: Bq.rgb(0x141E0F).opacity(0.35), radius: 14, y: 10)
            }
            .buttonStyle(.plain)
            Text("성경 퀴즈 노트 — 하루 한 구절, 마음에 심어요").foregroundStyle(soft.opacity(0.7)).multilineTextAlignment(.center)
        }
    }
}
