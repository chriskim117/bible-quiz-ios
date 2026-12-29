import SwiftUI

// 퀴즈 결과 카드 셋(선물 → 해설 → 나눔) — 안드로이드 ResultCards.kt·ResultCardModels.kt(웹 ResultView 와 같은 순서).
// 판매하지 않는 앱이라 구독 권유 단추는 두지 않는다(사실 문장만). 해설 열기는 서버가 한도를 따진다(달란트로는 열지 않는다, 2026-12-09).

// MARK: - 해설(말씀 더 깊이)

struct DeeperTrial: Decodable, Equatable { var available: Bool? = nil; var used: Int? = nil; var total: Int? = nil; var note: String? = nil }
struct DeeperCommentaryStatus: Decodable, Equatable {
    var cached: Bool? = nil
    var unlocked: Bool? = nil
    var canOpenToday: Bool? = nil
    var openedToday: Int? = nil
    var remainingToday: Int? = nil
    var trial: DeeperTrial? = nil
    var cost: Int? = nil
}
struct DeeperStatus: Decodable, Equatable {
    var balance: Int? = nil
    var premium: Bool? = nil
    var commentary: DeeperCommentaryStatus? = nil
    var commentaryDailyVerses: Int? = nil
}
struct DeeperKeyword: Codable, Equatable, Identifiable { let word: String; var meaning: String? = nil; var id: String { word } }
/// Codable — 단말 저장본(CommentaryStore)에 그대로 쓴다
struct DeeperCommentary: Codable, Equatable {
    var background: String? = nil
    var keywords: [DeeperKeyword]? = nil
    var meditation: String? = nil
    var prayer: String? = nil
    var valid: Bool { !(background ?? "").isEmpty && !(meditation ?? "").isEmpty && keywords != nil }
}
struct DeeperReply: Decodable { var content: DeeperCommentary? = nil; var balance: Int? = nil }
struct DeeperError: Decodable { var error: String? = nil; var code: String? = nil; var retryable: Bool? = nil }
struct DeeperReportReply: Decodable { var content: DeeperCommentary? = nil; var regenerated: Bool? = nil; var accepted: Bool? = nil }

enum DeeperText {
    static var unknownReport: String { bqCopy("접수 여부를 확인하지 못했어요. 중복 제보를 막기 위해 문의 내역에서 먼저 확인해 주세요.") }
    /** 제보 뒤 문의 내역 단추(안드로이드 ResultCards DeeperCard) */
    static let reportsLink = "문의 내역에서 접수 확인"

    /** 무료 이용으로 열 수 없는 경우의 안내. nil 이면 단추를 보인다 */
    static func lockedNotice(_ st: DeeperStatus) -> String? {
        let c = st.commentary ?? DeeperCommentaryStatus()
        let premium = st.premium == true
        if !premium && c.cached != true {
            return bqCopy("이 구절은 아직 해설이 준비되지 않았어요. 해설이 있는 구절에서 무료로 맛볼 수 있어요(맛보기 횟수는 쓰지 않았어요).")
        }
        // 달란트로 여는 길은 없다(2026-12-09 꾸미기 전용) — 보유 달란트와 무관하게 막는다
        if !premium && c.unlocked != true && c.trial?.available != true {
            return bqCopy("해설 카드는 구독 회원부터 열려요.")
        }
        return nil
    }

    /** 단추 문구 — 웹 DeeperCard 와 같은 우선순위 */
    static func openLabel(_ st: DeeperStatus?, opening: Bool) -> String {
        guard let st else { return "해설 카드 열기" }
        let c = st.commentary ?? DeeperCommentaryStatus()
        if opening { return "해설을 불러오고 있어요…" }
        if c.unlocked == true { return "해설 카드 다시 열기" }
        if c.trial?.available == true { return bqCopy("해설 카드 무료 맛보기") }
        if st.premium == true { return bqCopy("해설 카드 열기 · 구독 무료") }
        return "해설 카드 열기" // 해설을 달란트로 열지 않는다(2026-12-09)
    }
}

@MainActor
final class DeeperModel: ObservableObject {
    let verseId: Int
    @Published var status: DeeperStatus?
    @Published var statusFailed = false
    @Published var content: DeeperCommentary?
    @Published var opening = false
    @Published var error: String?
    @Published var retryable = false
    @Published var report: String?
    @Published var reporting = false

    private let store: CommentaryStore?
    /// 지금 자격의 저장본 주인 — load 때 정한다
    private var owner: String?

    init(verseId: Int, store: CommentaryStore? = CommentaryStore.shared) { self.verseId = verseId; self.store = store }

    /// 다시 여는 절은 저장본을 먼저 보이고, status 가 unlocked·cached 로 확인되면 POST 를 생략한다(CommentaryStore 머리말).
    func load(retry: Bool = true) async {
        statusFailed = false; content = nil; error = nil; retryable = false
        await ApiClient.shared.ensureSession()
        let who = CommentaryStore.owner(origin: ApiClient.shared.origin)
        owner = who
        let stored = who.flatMap { store?.get(owner: $0, verseId: verseId) }
        if let stored { content = stored }
        let r = await GardenNet.get("/api/deeper/status?verseId=\(verseId)")
        // 기다리는 사이 자격이 바뀌었으면(로그아웃·계정 전환) 이 결과를 쓰지 않고 다시 읽는다
        if who != CommentaryStore.owner(origin: ApiClient.shared.origin) {
            if retry { await load(retry: false) } else { status = nil; statusFailed = true; content = nil }
            return
        }
        if let r, r.ok, let st = r.decode(DeeperStatus.self), st.commentary != nil, (st.balance ?? 0) >= 0 {
            status = st
            if let stored, let who {
                // 서버가 이미 연 절·저장된 해설이라고 확인 — POST 생략(서버에서도 다시 열기는 무과금·무한도)
                if st.commentary?.unlocked == true && st.commentary?.cached == true { content = stored; return }
                // 아니라고 답했다 — 저장본을 버리고 예전 흐름으로
                store?.remove(owner: who, verseId: verseId)
                content = nil
            }
            if st.commentary?.unlocked == true && (st.premium == true || st.commentary?.cached == true) { await open() }
        } else {
            status = nil
            statusFailed = true
            // 상태를 못 받았어도 같은 자격의 저장본은 그대로 보인다(이 자격에 서버가 이미 준 내용)
        }
    }

    private func remember(_ c: DeeperCommentary) {
        guard let owner, owner == CommentaryStore.owner(origin: ApiClient.shared.origin) else { return }
        store?.put(owner: owner, verseId: verseId, content: c)
    }

    func open() async {
        guard let st = status, !opening, !reporting, DeeperText.lockedNotice(st) == nil else { return }
        if st.commentary?.unlocked != true && st.commentary?.canOpenToday == false { return }
        opening = true; content = nil; error = nil; retryable = false
        let r = await GardenNet.post("/api/deeper/commentary", ["verseId": verseId])
        opening = false
        guard let r else { error = "연결이 끊겨 해설을 불러오지 못했어요"; retryable = true; return }
        if r.ok {
            if let rep = r.decode(DeeperReply.self), let c = rep.content, c.valid {
                content = c
                remember(c)
                status?.balance = rep.balance ?? status?.balance
                status?.commentary?.unlocked = true
            } else {
                error = "해설 응답을 확인하지 못했어요. 다시 열어 주세요."; retryable = true
            }
        } else {
            let e = r.decode(DeeperError.self)
            error = e?.error ?? "해설을 불러오지 못했어요"; retryable = e?.retryable == true
        }
    }

    func sendReport(_ reason: String) async {
        guard !reporting, !opening, content != nil, report == nil else { return }
        reporting = true; error = nil; retryable = false
        var body: [String: Any] = ["verseId": verseId]
        let trimmed = reason.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { body["reason"] = String(trimmed.prefix(300)) }
        let r = await GardenNet.post("/api/deeper/commentary/report", body)
        reporting = false
        let rep = (r?.ok == true) ? r?.decode(DeeperReportReply.self) : nil
        if let rep, rep.accepted == true {
            if rep.regenerated == true, let c = rep.content, c.valid {
                content = c
                remember(c)
                report = "새 해설로 바꿨어요. 살펴봐 주셔서 감사해요 🌿"
            } else {
                report = bqCopy("검토할 수 있도록 제보를 접수했어요. 기존 해설은 유지됩니다.")
            }
        } else if r == nil || r?.ok == true || (r?.status ?? 0) >= 500 {
            report = DeeperText.unknownReport
        } else {
            error = r?.error?.error ?? "신고를 접수하지 못했어요"
        }
    }
}

/// 해설 카드 — 퀴즈 결과와 여정 「해설 살펴보기」 단계가 같이 쓴다
struct DeeperCardView: View {
    @StateObject private var model: DeeperModel
    @State private var reportOpen = false
    @State private var reportsOpen = false
    @State private var reason = ""
    /// 해설 끝 「내 말로 한 줄」(말씀 순환 1-2) — 구절 카드 안에서는 같은 입력칸이 따로 있어 끈다
    private let showLine: Bool

    init(verseId: Int, showLine: Bool = true) {
        _model = StateObject(wrappedValue: DeeperModel(verseId: verseId))
        self.showLine = showLine
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("🌱 말씀 더 깊이").font(.body.weight(.bold)).foregroundStyle(Bq.title).accessibilityAddTraits(.isHeader)
                Spacer()
                // 해설은 달란트로 열지 않는다(2026-12-09 꾸미기 전용) — 보유 달란트를 여기서 보이지 않는다(안드로이드 ResultCards 와 같다)
                Text(model.status?.premium == true ? bqCopy("구독 이용 중 🌿") : "")
                    .font(.footnote).foregroundStyle(Bq.muted)
            }
            main
            // 안드로이드 DeeperCard — 제보 뒤 「문의 내역에서 접수 확인」(문의 내역 화면을 연다)
            if model.report != nil {
                Button { reportsOpen = true } label: {
                    HStack(spacing: 12) {
                        Text(DeeperText.reportsLink).font(.footnote).foregroundStyle(Bq.accentStrong).multilineTextAlignment(.leading)
                        Spacer(minLength: 0)
                        GoPill()
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(GoRowButtonStyle())
                .accessibilityIdentifier("deeper.reports")
            }
            if let e = model.error {
                Text(e).font(.body).foregroundColor(GardenStyle.warn)
                if model.retryable { Button(model.opening ? "다시 여는 중…" : "다시 열기") { Task { await model.open() } }.buttonStyle(SecondaryButtonStyle()).disabled(model.opening) }
            }
        }
        .bqCard()
        .task { await model.load() }
        .sheet(isPresented: $reportsOpen) { DeeperReportsSheet() }
        .alert("어떤 점이 어색했나요? (선택)", isPresented: $reportOpen) {
            TextField("예: 본문과 다른 이야기가 섞여 있어요", text: $reason)
            Button("제보 보내기") { Task { await model.sendReport(reason) } }
            Button("그만두기", role: .cancel) {}
        } message: {
            Text(bqCopy("사유를 적지 않아도 제보할 수 있어요. 적어 주신 내용은 해설 검토에 도움이 됩니다."))
        }
    }

    @ViewBuilder private var main: some View {
        // 저장본(CommentaryStore)은 상태 확인 전·상태를 못 받았을 때도 보인다
        if let content = model.content {
            contentView(content)
        } else if let st = model.status {
            let c = st.commentary ?? DeeperCommentaryStatus()
            let daily = st.commentaryDailyVerses ?? 5
            Text("이 구절의 배경과 열쇠말, 오늘의 묵상을 만나보세요. 한 번 열면 언제든 다시 볼 수 있어요.").font(.body).foregroundStyle(Bq.body)
            if let locked = DeeperText.lockedNotice(st) {
                Text(locked).font(.body).foregroundStyle(Bq.body)
            } else {
                if st.premium == true && c.unlocked != true {
                    Text("새 해설은 하루 \(daily)구절까지 열 수 있어요 · 오늘 \(c.remainingToday ?? 0)구절 남았어요. 이미 연 해설은 다시 보기가 자유예요.").font(.footnote).foregroundStyle(Bq.muted)
                }
                Button(DeeperText.openLabel(st, opening: model.opening)) { Task { await model.open() } }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(model.opening || !(c.unlocked == true || c.canOpenToday != false))
            }
            if c.unlocked != true && c.canOpenToday == false {
                Text("오늘 새 해설 \(daily)구절을 모두 열었어요. 이미 연 해설은 계속 볼 수 있어요.").font(.footnote).foregroundStyle(Bq.muted)
            }
            if st.premium != true {
                if let t = c.trial, c.cached == true {
                    Text("무료 맛보기 \(t.used ?? 0)/\(t.total ?? 3)구절 사용 · 저장된 해설만 열려요. 해설이 없는 구절은 생성하거나 횟수를 쓰지 않아요.").font(.footnote).foregroundStyle(Bq.muted)
                    if let n = t.note, !n.isEmpty { Text(n).font(.footnote).foregroundStyle(Bq.muted) }
                }
                Text("구독 회원은 새 해설을 하루 \(daily)구절까지 열 수 있어요.").font(.footnote).foregroundStyle(Bq.muted)
                SubscribeCta(from: "commentary") { Task { await model.load() } }
            }
        } else if model.statusFailed {
            Text("해설 상태를 확인하지 못했어요. 다시 시도해 주세요.").font(.body)
            Button("다시 확인하기") { Task { await model.load() } }.buttonStyle(SecondaryButtonStyle())
        } else {
            Text("해설 상태를 확인하고 있어요…").font(.body).foregroundStyle(Bq.muted)
        }
    }

    @ViewBuilder private func contentView(_ content: DeeperCommentary) -> some View {
        section("배경 이야기", content.background ?? "")
        if let k = content.keywords, !k.isEmpty {
            Text("열쇠말").font(.body.weight(.bold)).foregroundStyle(Bq.title)
            ForEach(k) { kw in Text("\(kw.word) — \(kw.meaning ?? "")").font(.callout).foregroundStyle(Bq.body) }
        }
        section("오늘의 묵상", content.meditation ?? "")
        if let p = content.prayer, !p.isEmpty { Text("🙏 \(p)").font(Bq.display(16, relativeTo: .body)).foregroundStyle(Bq.body) }
        Text("AI 가 본문·문맥과 공개 주석(매튜 헨리 등, 저작권 만료)을 바탕으로 쓴 해설이에요").font(.footnote).foregroundStyle(Bq.muted)
        Button(model.report ?? (model.reporting ? bqCopy("제보를 접수하고 있어요…") : bqCopy("해설이 어색한가요? 제보하기"))) { reason = ""; reportOpen = true }
            .font(.footnote).foregroundStyle(Bq.accentStrong)
            .disabled(model.reporting || model.report != nil)
        if showLine { LineComposerView(verseId: model.verseId).padding(.top, 4) }
    }

    @ViewBuilder private func section(_ title: String, _ text: String) -> some View {
        if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            Text(title).font(.body.weight(.bold)).foregroundStyle(Bq.title)
            Text(text).font(.body).foregroundStyle(Bq.body).lineSpacing(5)
        }
    }
}

/// 문의 내역 시트 — 해설 카드는 퀴즈 결과·여정·구절 카드 어디에나 있어 공통 화면 스택이 없을 수 있다. 시트 안에 스택을 따로 둔다
struct DeeperReportsSheet: View {
    @State private var path: [CommonRoute] = []
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack(path: $path) {
            SupportReportsView()
                .commonDestinations()
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("닫기") { dismiss() } } }
        }
        .environment(\.bqGo, BqGoAction { p in if let r = CommonRoute(path: p) { path.append(r) } })
    }
}

// MARK: - 말씀 선물

struct VerseGiftReply: Decodable, Equatable { let code: String; let url: String; var paidWith: String? = nil; var balance: Int? = nil }

@MainActor
final class VerseGiftModel: ObservableObject {
    let verseId: Int
    @Published var open = false
    @Published var message = ""
    @Published var busy = false
    @Published var gift: VerseGiftReply?
    @Published var error: String?
    /// 무료 선물 한도에 닿았다 — 「구독하기」를 문장 속 낱말로 찾지 않는다(문장은 서버가 바꿀 수 있다, AppCopy)
    @Published private(set) var limitHit = false

    init(verseId: Int, open: Bool = false) { self.verseId = verseId; self.open = open }

    func create() async {
        guard !busy else { return }
        busy = true; error = nil; limitHit = false
        var body: [String: Any] = ["verseId": verseId]
        let m = message.trimmingCharacters(in: .whitespacesAndNewlines)
        if !m.isEmpty { body["message"] = String(m.prefix(100)) }
        let r = await GardenNet.post("/api/gift", body)
        busy = false
        if let r, r.ok, let g = r.decode(VerseGiftReply.self) {
            gift = g
        } else if r?.error?.code == "INSUFFICIENT" {
            limitHit = true
            error = bqCopy("이번 주 무료 선물을 다 보냈어요. 구독 회원은 말씀 선물이 무제한이에요.")
        } else if r == nil {
            error = "연결에 실패했어요"
        } else {
            error = r?.error?.error ?? bqCopy("선물을 만들지 못했어요")
        }
    }
}

struct VerseGiftCardView: View {
    @StateObject private var model: VerseGiftModel
    @State private var copied = false

    init(verseId: Int, open: Bool = false) { _model = StateObject(wrappedValue: VerseGiftModel(verseId: verseId, open: open)) }

    var body: some View {
        if !model.open {
            Button("🎁 이 말씀 선물하기 — 카톡으로 마음 전하기") { model.open = true }.buttonStyle(SecondaryButtonStyle())
        } else {
            VStack(alignment: .leading, spacing: 8) {
                Text("🎁 말씀 선물").font(.body.weight(.bold)).foregroundStyle(Bq.title).accessibilityAddTraits(.isHeader)
                if let g = model.gift, let url = URL(string: g.url) {
                    Text("선물이 준비됐어요! 링크를 보내면 받는 분이 바로 열어볼 수 있어요.").font(.body).foregroundStyle(Bq.body)
                    Text(g.url).font(.footnote.monospaced()).foregroundStyle(Bq.muted).textSelection(.enabled)
                    HStack(spacing: 8) {
                        Button(copied ? "복사됐어요! 카톡에 붙여넣어 주세요" : "링크 복사하기") {
                            UIPasteboard.general.string = g.url
                            copied = true
                            Task { try? await Task.sleep(nanoseconds: 2_000_000_000); copied = false }
                        }
                        .buttonStyle(PrimaryButtonStyle())
                        BqShareButton(request: .verseGift(url: url, origin: ApiClient.shared.origin.absoluteString)) { Text("보내기") }.buttonStyle(SecondaryButtonStyle()).frame(width: 96)
                    }
                } else {
                    TextField("한 줄 마음 얹기 (선택) — 예: 오늘 이 말씀이 너를 지키길", text: $model.message)
                        .padding(.horizontal, 12).frame(minHeight: 48)
                        .background(Bq.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Bq.line, lineWidth: 1))
                    Button(model.busy ? "만드는 중…" : "선물 만들기") { Task { await model.create() } }
                        .buttonStyle(PrimaryButtonStyle()).disabled(model.busy)
                    Text(bqCopy("매주 1개 무료 · 구독자는 무제한")).font(.footnote).foregroundStyle(Bq.muted)
                }
                if let e = model.error { Text(e).font(.body).foregroundColor(GardenStyle.warn) }
                // 무료 선물 한도에 닿았을 때 — 구독이면 무제한이라는 말 바로 아래(안드로이드 ResultCards gift)
                if model.limitHit || model.error?.contains("구독 회원은 말씀 선물이 무제한") == true { SubscribeCta(from: "gift") }
            }
            .bqCard()
        }
    }
}

// MARK: - 나눔

struct NoteReactions: Decodable, Equatable { var amen: Int? = nil; var grace: Int? = nil; var pray: Int? = nil }
struct VerseNote: Decodable, Equatable, Identifiable {
    let id: String
    let nickname: String
    let content: String
    var mine: Bool? = nil
    var createdAt: String? = nil
    var reactions: NoteReactions? = nil
    var myReaction: String? = nil
}
struct NotesPage: Decodable, Equatable {
    var canWrite: Bool? = nil
    var writeAccess: String? = nil
    var page: Int? = nil
    var pageCount: Int? = nil
    var total: Int? = nil
    var notes: [VerseNote] = []
}
struct NoteSaved: Decodable { var id: String? = nil; var content: String? = nil; var hidden: Bool? = nil }
struct NoteReactReply: Decodable { var myReaction: String? = nil; var reactions: NoteReactions? = nil }

@MainActor
final class VerseNotesModel: ObservableObject {
    let verseId: Int
    @Published var open = false
    @Published var loading = false
    @Published var page: NotesPage?
    @Published var draft = ""
    @Published var saving = false
    @Published var error: String?
    @Published var notice: String?
    @Published var unsaved: String?
    private var pageNumber = 0

    init(verseId: Int) { self.verseId = verseId }

    func load(_ p: Int, notice: String? = nil) async {
        guard !saving else { return }
        open = true; loading = true; error = nil
        pageNumber = max(p, 0)
        let r = await GardenNet.get("/api/notes?verseId=\(verseId)&page=\(pageNumber)")
        loading = false
        self.notice = notice
        if r?.status == 401 { loginExpired(); return }
        if let r, r.ok, let v = r.decode(NotesPage.self), (v.pageCount ?? 0) > 0,
           ["allowed", "login_required", "premium_required"].contains(v.writeAccess ?? "") {
            page = v
            pageNumber = v.page ?? 0
            if v.writeAccess == "login_required" { draft = ""; unsaved = nil }
            if draft.isEmpty { draft = v.notes.first { $0.mine == true }?.content ?? "" }
        } else {
            page = nil
            if !draft.isEmpty { unsaved = draft }
            error = "나눔을 불러오지 못했어요. 연결을 확인하고 다시 불러와 주세요."
        }
    }

    /// 401 — 안드로이드 NotesController.failure 와 같이 목록·입력을 비우고 한 문장으로 알린다
    static let loginExpiredText = "로그인이 필요해요. 나눔을 다시 불러와 주세요."
    private func loginExpired() {
        page = nil; draft = ""; unsaved = nil; notice = nil
        error = Self.loginExpiredText
    }

    /// 쪽 넘김 가운데 글자 「n / m」(안드로이드 ResultCards)
    static func pageLine(page: Int, count: Int) -> String { "\(page + 1) / \(count)" }

    func save() async {
        let content = draft.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        guard (2...120).contains(content.count), page?.canWrite == true, !saving, !loading else { return }
        saving = true; error = nil; notice = nil
        // 닉네임을 아직 안 정했으면(409 NICKNAME_REQUIRED) 확정 창 → 정하면 같은 글을 다시 보낸다, 「나중에」면 입력은 그대로·서버 안내 문장
        let r = await NicknameGate.send({ (r: GardenRaw?) in NicknameGate.isRequired(r) }) { await GardenNet.post("/api/notes", ["verseId": verseId, "content": content]) }
        saving = false
        if r?.status == 401 { loginExpired(); return }
        if let r, r.ok, let s = r.decode(NoteSaved.self), !(s.id ?? "").isEmpty, s.content == content, let hidden = s.hidden {
            draft = content; unsaved = nil
            await load(pageNumber, notice: hidden ? "저장했지만 숨김 처리된 나눔이라 공개되지 않아요." : "나눔을 저장했어요.")
        } else if r?.error?.code == "PREMIUM_REQUIRED" {
            page?.canWrite = false
            page?.writeAccess = "premium_required"
            unsaved = draft
            error = bqCopy("나눔 글쓰기는 구독 회원의 기능이에요. 입력한 내용은 아래에서 복사할 수 있어요. 앱을 닫기 전에 필요한 내용을 복사해 주세요.")
        } else {
            error = r?.error?.error ?? "저장 결과를 확인하지 못했어요. 입력을 보관했으니 내역을 다시 불러와 확인해 주세요."
        }
    }

    func delete() async {
        guard page?.notes.contains(where: { $0.mine == true }) == true, !saving, !loading else { return }
        saving = true; error = nil
        let r = await GardenNet.delete("/api/notes", ["verseId": verseId])
        saving = false
        if r?.status == 401 { loginExpired(); return }
        if let r, r.ok, r.decode(DecorOk.self)?.ok == true {
            draft = ""; unsaved = nil
            await load(pageNumber, notice: "나눔을 지웠어요.")
        } else {
            error = r?.error?.error ?? "삭제 결과를 확인하지 못했어요. 입력을 보관했으니 내역을 다시 확인해 주세요."
        }
    }

    func react(_ note: VerseNote, kind: String) async {
        guard ["amen", "grace", "pray"].contains(kind), !saving, !loading else { return }
        if page?.writeAccess == "login_required" { error = "리액션을 남기려면 로그인이 필요해요"; return }
        let next: Any
        if note.myReaction == kind { next = NSNull() } else { next = kind }
        saving = true; error = nil
        let r = await GardenNet.post("/api/notes/react", ["noteId": note.id, "kind": next])
        saving = false
        if r?.status == 401 { loginExpired(); return }
        if let r, r.ok, let rep = r.decode(NoteReactReply.self), let idx = page?.notes.firstIndex(where: { $0.id == note.id }) {
            page?.notes[idx].myReaction = rep.myReaction
            page?.notes[idx].reactions = rep.reactions
        } else {
            error = r?.error?.error ?? "반응을 확인하지 못했어요. 나눔을 다시 불러와 주세요."
        }
    }

    /// 사용자 차단 — 이 사람의 나눔이 내 화면에서 사라진다(서버가 거른다). 상대에게 알리지 않는다
    func block(_ note: VerseNote, client: UserBlockClient = .live) async {
        guard UserBlockRules.canBlock(note: note), !saving, !loading else { return }
        if page?.writeAccess == "login_required" { error = UserBlockText.loginRequired; return }
        saving = true; error = nil
        let r = await client.block(.note(note.id))
        saving = false
        let out = UserBlockRules.noteOutcome(r)
        if r == .blocked { await load(pageNumber, notice: out.notice) } else { error = out.error }
    }

    func report(_ note: VerseNote) async {
        guard note.mine != true, !saving, !loading else { return }
        if page?.writeAccess == "login_required" { error = "신고하려면 로그인이 필요해요"; return }
        saving = true; error = nil
        let r = await GardenNet.post("/api/notes/report", ["noteId": note.id])
        saving = false
        if r?.status == 401 { loginExpired(); return }
        if let r, r.ok, r.decode(DecorOk.self)?.ok == true {
            await load(pageNumber, notice: "신고를 접수했어요.")
        } else {
            error = r?.error?.error ?? "신고 결과를 확인하지 못했어요. 나눔을 다시 불러와 주세요."
        }
    }
}

struct VerseNotesCardView: View {
    @StateObject private var model: VerseNotesModel
    @State private var confirmReport: VerseNote?
    @State private var confirmBlock: VerseNote?
    @State private var loginOpen = false

    /// 말씀 쇼츠의 나눔 시트처럼 열자마자 목록을 보일 때 true — 「나눔 열기」 단추를 건너뛴다
    private let autoload: Bool

    init(verseId: Int, autoload: Bool = false) {
        _model = StateObject(wrappedValue: VerseNotesModel(verseId: verseId))
        self.autoload = autoload
    }

    var body: some View {
        if !model.open && autoload {
            // .task 로 부르면 load 가 open=true 로 바꾸는 순간 이 ProgressView 가 사라지며 요청이 취소돼 첫 열기가 늘 「불러오지 못했어요」였다(2026-12-14 실기기).
            // 화면 수명과 묶이지 않은 Task 로 부른다 — 「나눔 열기」 단추·「다시 불러오기」와 같은 방식
            ProgressView("나눔을 불러오고 있어요…").frame(maxWidth: .infinity, minHeight: 80)
                .onAppear { if !model.loading { Task { await model.load(0) } } }
        } else if !model.open {
            Button("🙏 이 말씀의 나눔 — 함께 은혜 나누기") { Task { await model.load(0) } }.buttonStyle(SecondaryButtonStyle())
        } else {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("🙏 이 말씀의 나눔").font(.body.weight(.bold)).foregroundStyle(Bq.title).accessibilityAddTraits(.isHeader)
                    Spacer()
                    if let p = model.page { Text("\(p.total ?? 0)개").font(.footnote).foregroundStyle(Bq.muted) }
                }
                writeArea
                if let e = model.error { Text(e).font(.body).foregroundColor(GardenStyle.warn) }
                if let n = model.notice { Text(n).font(.footnote).foregroundStyle(Bq.muted) }
                Button("나눔 다시 불러오기") { Task { await model.load(model.page?.page ?? 0) } }
                    .font(.footnote).foregroundStyle(Bq.accentStrong).disabled(model.saving || model.loading)
                if let u = model.unsaved {
                    Text("보관한 나눔 입력 — 내용을 선택해 복사하세요").font(.footnote).foregroundStyle(Bq.muted)
                    Text(u).font(.body).textSelection(.enabled).padding(8).frame(maxWidth: .infinity, alignment: .leading)
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Bq.line, lineWidth: 1))
                }
                if let p = model.page {
                    // 안드로이드 ResultCards 「‹ 이전 · n / m · 다음 ›」 글자 단추
                    if (p.pageCount ?? 1) > 1 {
                        let cur = p.page ?? 0
                        let count = p.pageCount ?? 1
                        let busy = model.saving || model.loading
                        HStack(spacing: 8) {
                            Button("‹ 이전") { Task { await model.load(cur - 1) } }.disabled(busy || cur <= 0)
                                .foregroundStyle(Bq.accentStrong).frame(minHeight: 44)
                            Text(VerseNotesModel.pageLine(page: cur, count: count)).font(.footnote).foregroundStyle(Bq.muted)
                            Button("다음 ›") { Task { await model.load(cur + 1) } }.disabled(busy || cur + 1 >= count)
                                .foregroundStyle(Bq.accentStrong).frame(minHeight: 44)
                        }
                    }
                    if p.notes.isEmpty {
                        Text(bqCopy("아직 나눔이 없어요. 첫 은혜를 나눠보세요 🌱")).font(.body).foregroundStyle(Bq.body)
                    }
                    ForEach(p.notes) { n in noteRow(n) }
                } else if model.loading {
                    Text("나눔을 불러오고 있어요…").font(.body).foregroundStyle(Bq.muted)
                }
            }
            .bqCard()
            .confirmationDialog(UserBlockText.confirmNote, isPresented: Binding(get: { confirmBlock != nil }, set: { if !$0 { confirmBlock = nil } }), titleVisibility: .visible) {
                Button(UserBlockText.confirmLabel, role: .destructive) { if let n = confirmBlock { Task { await model.block(n) } }; confirmBlock = nil }
                Button("취소", role: .cancel) { confirmBlock = nil }
            }
            .sheet(isPresented: $loginOpen, onDismiss: { Task { await model.load(model.page?.page ?? 0) } }) { NotesLoginSheet() }
            .confirmationDialog("이 나눔을 신고할까요? 신고가 쌓이면 자동으로 숨겨져요.", isPresented: Binding(get: { confirmReport != nil }, set: { if !$0 { confirmReport = nil } }), titleVisibility: .visible) {
                Button("신고", role: .destructive) { if let n = confirmReport { Task { await model.report(n) } }; confirmReport = nil }
                Button("취소", role: .cancel) { confirmReport = nil }
            }
        }
    }

    @ViewBuilder private var writeArea: some View {
        switch model.page?.writeAccess ?? "" {
        case "allowed":
            let mine = model.page?.notes.contains { $0.mine == true } == true
            TextField("이 말씀에서 받은 은혜를 한 줄로…", text: Binding(get: { model.draft }, set: { model.draft = String($0.prefix(120)); model.unsaved = nil; model.notice = nil }))
                .disabled(model.saving || model.loading)
                .padding(.horizontal, 12).frame(minHeight: 48)
                .background(Bq.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Bq.line, lineWidth: 1))
            HStack {
                Text("구절마다 한 줄씩, 닉네임으로 공개돼요 · \(model.draft.count)/120").font(.footnote).foregroundStyle(Bq.muted)
                Spacer()
                Button(mine ? "고치기" : "남기기") { Task { await model.save() } }
                    .buttonStyle(PrimaryButtonStyle()).frame(width: 96)
                    .disabled(model.saving || model.loading || model.draft.trimmingCharacters(in: .whitespacesAndNewlines).count < 2)
            }
        case "premium_required":
            Text(bqCopy("나눔 글쓰기는 구독 회원의 기능이에요. 읽기와 로그인 후 반응 남기기는 무료예요.")).font(.footnote).foregroundStyle(Bq.muted)
            SubscribeCta(from: "group_post")
        case "login_required":
            Text("로그인하면 한 줄 나눔을 남길 수 있어요").font(.footnote).foregroundStyle(Bq.muted)
            // 글만 있고 갈 곳이 없었다(안드로이드 ResultCards 2026-12-06 검수) — 결과·쇼츠 시트 위에서도 열리게 로그인 시트로 띄우고, 닫히면 다시 읽는다
            Button("로그인하러 가기") { loginOpen = true }
                .font(.footnote.weight(.semibold)).foregroundStyle(Bq.accentStrong).frame(minHeight: 44)
                .accessibilityIdentifier("notes.login")
        default:
            EmptyView()
        }
    }

    private func noteRow(_ n: VerseNote) -> some View {
        let busy = model.saving || model.loading
        let r = n.reactions ?? NoteReactions()
        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(n.nickname + (n.mine == true ? " (나)" : "")).font(.footnote.weight(.bold)).foregroundStyle(Bq.title)
                Spacer()
                if n.mine == true {
                    Button("지우기") { Task { await model.delete() } }.font(.footnote).disabled(busy)
                } else {
                    Button("신고") { confirmReport = n }.font(.footnote).foregroundStyle(Bq.bad).disabled(busy)
                    if UserBlockRules.canBlock(note: n) {
                        Button(UserBlockText.button) { confirmBlock = n }.font(.footnote).foregroundStyle(Bq.muted).disabled(busy)
                            .accessibilityLabel("\(n.nickname) 차단")
                            .accessibilityIdentifier("notes.block")
                    }
                }
            }
            Text(n.content).font(.body).foregroundStyle(Bq.body)
            HStack(spacing: 6) {
                reaction(n, "amen", "🙏 아멘", r.amen ?? 0, busy)
                reaction(n, "grace", "💚 은혜", r.grace ?? 0, busy)
                reaction(n, "pray", "🕊️ 기도", r.pray ?? 0, busy)
            }
        }
        .padding(.vertical, 4)
    }

    private func reaction(_ n: VerseNote, _ kind: String, _ label: String, _ count: Int, _ busy: Bool) -> some View {
        let mine = n.myReaction == kind
        return Button { Task { await model.react(n, kind: kind) } } label: {
            Text(count > 0 ? "\(label) \(count)" : label).font(.footnote)
                .foregroundColor(mine ? Bq.onAccent : Bq.accentStrong)
                .padding(.horizontal, 10).frame(minHeight: 36)
                .background(mine ? Bq.accent : Bq.softPanel, in: Capsule())
        }
        .buttonStyle(.plain)
        .disabled(busy)
        .accessibilityLabel("\(label.split(separator: " ").last.map(String.init) ?? label) \(count)명" + (mine ? ", 내가 누름" : ""))
    }
}

/// 나눔 카드의 로그인 시트 — 모임 GroupLoginSheet 와 같은 구성(계정 칸 하나), 로그인되면 닫힌다
private struct NotesLoginSheet: View {
    @ObservedObject private var auth = AuthModel.shared
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            LoginView(leave: { dismiss() })
                .commonDestinations()
                .navigationTitle("로그인")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("닫기") { dismiss() } } }
                .task { await auth.refresh(shared: true) }
                .onChange(of: auth.user?.nickname) { n in if n != nil { dismiss() } }
        }
    }
}

/// 결과 화면의 부가 카드 셋 — 퀴즈 결과 아래에 리드가 붙인다(QuizView 는 이 묶음의 소유가 아니다)
struct GardenResultCards: View {
    let verseId: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VerseGiftCardView(verseId: verseId).bqSwitchHidden("cardShare")
            DeeperCardView(verseId: verseId)
            VerseNotesCardView(verseId: verseId).bqSwitchNote("groupPosts")
        }
        .id(verseId)
    }
}
