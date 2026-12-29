import SwiftUI

// 나의 묵상·기도 기록(/account/journal, ?verseId=) — 안드로이드 Journal.kt(웹 components/journal/JournalApp.tsx). 나만 읽는 기록이다.
// 같은 방어: 요청마다 계정(ownerId)을 대조하고 바뀌면 화면의 초안·목록을 지운다. 앱이 가려지면 기록을 가리고,
// 돌아오면 계정을 다시 확인한다(보이는 동안 10초마다). 기록 내용은 로그·기기 저장소에 남기지 않는다(내보내기 파일은 저장 창이 닫히면 지운다).

struct JournalAnswer: Codable, Equatable, Identifiable { let id: String; let note: String; let recordedAt: String }
struct JournalPayload: Codable, Equatable {
    var title: String = ""
    var reflection: String = ""
    var prayer: String = ""
    var prayerStatus: String = "praying"
    var answers: [JournalAnswer] = []

    enum CodingKeys: String, CodingKey { case title, reflection, prayer, prayerStatus, answers }

    init() {}
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? ""
        reflection = try c.decodeIfPresent(String.self, forKey: .reflection) ?? ""
        prayer = try c.decodeIfPresent(String.self, forKey: .prayer) ?? ""
        prayerStatus = try c.decodeIfPresent(String.self, forKey: .prayerStatus) ?? "praying"
        answers = try c.decodeIfPresent([JournalAnswer].self, forKey: .answers) ?? []
    }

    /** 요청 본문 — 키는 서버 스키마 다섯(journal-payload-keys.json) */
    var json: [String: Any] {
        ["title": title, "reflection": reflection, "prayer": prayer, "prayerStatus": prayerStatus,
         "answers": answers.map { ["id": $0.id, "note": $0.note, "recordedAt": $0.recordedAt] }]
    }
}
struct JournalAnchor: Codable, Equatable {
    let bookId: Int
    let chapter: Int
    let verseStart: Int
    let verseEnd: Int
    var json: [String: Any] { ["bookId": bookId, "chapter": chapter, "verseStart": verseStart, "verseEnd": verseEnd] }
}
struct JournalDocument: Decodable, Equatable, Identifiable {
    let id: String
    let version: Int
    var passageAnchor: JournalAnchor? = nil
    let payload: JournalPayload
    var createdAt: String? = nil
    var updatedAt: String? = nil
}
struct JournalSummary: Decodable, Equatable, Identifiable { let id: String; var version: Int? = nil; let title: String; var prayerStatus: String? = nil; var updatedAt: String? = nil }
struct JournalReply: Decodable {
    var ownerId: String? = nil
    var canWrite: Bool? = nil
    var error: String? = nil
    var entry: JournalDocument? = nil
    var entries: [JournalSummary]? = nil
    var nextCursor: String? = nil
}
struct JournalAnchorReply: Decodable { var anchor: JournalAnchor? = nil; var reference: String? = nil }

enum JournalText {
    /// 구절 나눔 한 줄 한도(lib/constants NOTE_MAX_LENGTH, 나눔 카드 입력과 같다)
    static let noteMax = 120
    static let noteLength = "나눔은 2~120자로 적어 주세요. 복사본을 줄여 주세요."
    /// 안드로이드 Journal.kt postToNote 의 결과 문장 — 글자 그대로
    static let notePosted = "그 구절 나눔에 올렸어요."
    static let noteVerseMissing = "연결된 구절을 찾지 못했어요. 잠시 후 다시 시도해 주세요."
    static let noteFailed = "나눔에 올리지 못했어요. 복사본은 그대로 있어요."
    /// 안드로이드 Journal.kt — 「이 복사본을 <구절> 나눔에 닉네임으로 올릴까요? 모두가 볼 수 있어요.」(구절을 모르면 「이 구절」)
    static func noteConfirm(reference: String?) -> String {
        "이 복사본을 \(reference ?? "이 구절") 나눔에 닉네임으로 올릴까요? 모두가 볼 수 있어요."
    }
    /// 구절이 없는 기록의 「검토한 내용 복사」 결과(안드로이드 Journal.kt)
    static let copied = "검토한 복사본을 복사했습니다. 공개 나눔은 성경 화면에서 직접 작성해 주세요."
    static let checkingAccount = "로그인 상태를 확인하고 있어요."
    static let scopeUnavailable = "계정을 확인하지 못했어요. 다시 확인할 때까지 개인 기록을 가립니다."
    static let status: [(String, String)] = [("praying", "기도 중"), ("answered", "응답 기록"), ("archived", "보관")]
    static let loginRequired = "로그인이 필요합니다. 이 화면의 개인 초안은 지웠습니다."
    static let accountChanged = "로그인 계정이 바뀌어 이전 계정의 초안을 지웠습니다."
    static let errors: [String: String] = [
        "LOGIN_REQUIRED": loginRequired, "ACCOUNT_CHANGED": accountChanged,
        "JOURNAL_DISABLED": "지금은 새 기록 작성과 편집이 닫혀 있습니다. 기존 기록은 읽고 삭제하거나 내보낼 수 있어요.",
        "JOURNAL_UNAVAILABLE": "기록을 안전하게 처리하지 못했습니다. 잠시 후 다시 시도해 주세요.",
        "JOURNAL_NOT_FOUND": "기록을 찾을 수 없습니다. 목록을 다시 확인해 주세요.",
        "INVALID_REQUEST": "제목과 입력 길이를 확인해 주세요.",
        "BODY_TOO_LARGE": "기록이 너무 깁니다. 내용을 줄여 주세요.",
    ]
    static func error(_ code: String?) -> String { errors[code ?? ""] ?? errors["JOURNAL_UNAVAILABLE"]! }
    static func statusName(_ s: String?) -> String { status.first { $0.0 == s }?.1 ?? (s ?? "") }

    /** 새 응답 메모를 초안에 더한다 — 최대 20개(서버 스키마) */
    static func withAnswer(_ p: JournalPayload, _ note: String, now: Date = Date()) -> JournalPayload {
        let trimmed = note.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, p.answers.count < 20 else { return p }
        var next = p
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        next.answers.append(JournalAnswer(id: UUID().uuidString.lowercased(), note: trimmed, recordedAt: f.string(from: now)))
        return next
    }
}

@MainActor
final class JournalModel: ObservableObject {
    let verseId: Int?
    @Published var verified = false
    @Published var canWrite = false
    @Published var entries: [JournalSummary] = []
    @Published var cursor: String?
    @Published var current: JournalDocument?
    @Published var draftId: String?
    @Published var draft = JournalPayload()
    @Published var conflict: JournalDocument?
    @Published var selected: [String] = []
    @Published var exportConsent = false
    @Published var copyDraft: String?
    @Published var answer = ""
    @Published var message = JournalText.checkingAccount
    @Published var busy = false
    @Published var loadingMore = false
    @Published var anchor: JournalAnchor?
    @Published var reference: String?
    @Published var exportFile: GardenExportFile?
    private var owner: String?
    private var epoch = 0
    private var listLoaded = false

    init(verseId: Int?) { self.verseId = verseId }

    var dirty: Bool { draftId != nil && (draft != (current?.payload ?? JournalPayload()) || !answer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) }

    func loadAnchor() async {
        guard let id = verseId, anchor == nil else { return }
        if case .ok(_, let d) = await ApiClient.shared.get("/api/journal/anchor?verseId=\(id)"), let r = ApiClient.decode(JournalAnchorReply.self, d) {
            anchor = r.anchor; reference = r.reference
        }
    }

    /** 계정이 바뀌었거나 로그인이 풀렸다 — 화면의 개인 기록을 전부 지운다(웹 erase) */
    private func erase(_ text: String) {
        epoch += 1; owner = nil; listLoaded = false
        verified = false; canWrite = false; entries = []; cursor = nil; current = nil; draftId = nil; draft = JournalPayload()
        conflict = nil; selected = []; exportConsent = false; copyDraft = nil; answer = ""; loadingMore = false
        message = text
    }

    /** 앱이 가려지면 — 응답이 늦게 와도 기록을 보이지 않는다 */
    func hide() {
        epoch += 1
        verified = false
        loadingMore = false
    }

    func checkScope() async -> Bool {
        let started = epoch
        let r = await GardenNet.get("/api/journal/session")
        guard started == epoch else { return false }
        let d = r?.decode(JournalReply.self)
        if let r, [401, 403].contains(r.status) || ["LOGIN_REQUIRED", "ACCOUNT_CHANGED"].contains(d?.error ?? "") {
            erase(d?.error == "ACCOUNT_CHANGED" ? JournalText.accountChanged : JournalText.loginRequired)
            return false
        }
        guard let r, r.ok, let ownerId = d?.ownerId else {
            // 계정을 증명하지 못하면 기록을 가린다 — 저장하지 않은 초안은 지우지 않는다
            verified = false
            message = JournalText.scopeUnavailable
            return false
        }
        if let o = owner, o != ownerId { erase(JournalText.accountChanged) }
        owner = ownerId
        canWrite = d?.canWrite == true
        verified = true
        if message == JournalText.checkingAccount || message == JournalText.scopeUnavailable { message = "" }
        return true
    }

    /// 요청 하나 — 응답이 다른 계정의 것이면 버리고 지운다
    private func call(_ send: () async -> GardenRaw?) async -> (GardenRaw, JournalReply?)? {
        let started = epoch, expected = owner
        let r = await send()
        guard started == epoch, owner == expected else { return nil }
        guard let r else { message = "연결하지 못했어요. 입력은 이 화면에 남아 있습니다. 다시 시도해 주세요."; return nil }
        let d = r.decode(JournalReply.self)
        if r.status == 401 || d?.error == "ACCOUNT_CHANGED" || (d?.ownerId != nil && d?.ownerId != expected) { erase(JournalText.accountChanged); return nil }
        if !r.ok && d?.error != "JOURNAL_CONFLICT" { message = JournalText.error(d?.error) }
        return (r, d)
    }

    private func sameAccount() async -> Bool {
        let prev = owner
        return await checkScope() && prev != nil && owner == prev
    }

    func verify(refresh: Bool = true) async {
        let previous = owner
        if await checkScope(), refresh || owner != previous || !listLoaded { await loadList(nil) }
    }

    private func loadList(_ after: String?) async {
        let path = "/api/journal" + (after.map { "?cursor=" + GardenNet.enc($0) } ?? "")
        guard case let (r, d)? = await call({ await GardenNet.get(path) }), r.ok, let list = d?.entries else { return }
        listLoaded = true
        entries = after != nil ? entries + list : list
        cursor = d?.nextCursor
        canWrite = d?.canWrite == true
    }

    func more() async {
        guard !loadingMore, let c = cursor else { return }
        loadingMore = true
        await loadList(c)
        loadingMore = false
    }

    private func open(_ doc: JournalDocument) {
        current = doc; draftId = doc.id; draft = doc.payload; conflict = nil; copyDraft = nil; answer = ""
    }

    func choose(_ id: String) async {
        guard !busy else { return }
        busy = true; defer { busy = false }
        guard await sameAccount() else { return }
        if case let (r, d)? = await call({ await GardenNet.get("/api/journal/\(GardenNet.enc(id))") }), r.ok, let e = d?.entry { open(e) }
    }

    func newEntry() async {
        guard !busy, canWrite else { return }
        busy = true; defer { busy = false }
        guard await sameAccount(), canWrite else { return }
        current = nil; draftId = UUID().uuidString.lowercased(); draft = JournalPayload(); conflict = nil; copyDraft = nil; answer = ""; message = ""
    }

    func addAnswer() { draft = JournalText.withAnswer(draft, answer); answer = "" }
    func loadServer(_ doc: JournalDocument) { open(doc) }

    func save(asCopy: Bool = false) async {
        guard !busy, let draftId = draftId, canWrite else { return }
        busy = true; defer { busy = false }
        guard await sameAccount(), canWrite, let expected = owner else { return }
        let cur = current
        let copying = asCopy && cur != nil
        let update = cur != nil && !copying
        let id = copying ? UUID().uuidString.lowercased() : draftId
        let payload = JournalText.withAnswer(draft, answer)
        let anc = cur != nil ? cur?.passageAnchor : anchor
        // 보내기 전에 새 기록의 이름과 남은 메모를 굳힌다 — 서버는 저장했는데 답이 사라져도 다시 누르면 같은 본문을 보낸다
        draft = payload; answer = ""; self.draftId = id
        if copying { current = nil; conflict = nil; copyDraft = nil; anchor = anc }
        var body: [String: Any] = ["ownerId": expected, "payload": payload.json]
        if let anc { body["passageAnchor"] = anc.json } else { body["passageAnchor"] = NSNull() }
        if update, let cur { body["version"] = cur.version } else { body["id"] = id }
        let pathId = GardenNet.enc(id)
        guard case let (r, d)? = await call({
            if update { return await GardenNet.patch("/api/journal/\(pathId)", body) }
            return await GardenNet.post("/api/journal", body)
        }) else { return }
        var saved: JournalDocument?
        if r.ok {
            saved = d?.entry
        } else if r.status == 409, d?.error == "JOURNAL_CONFLICT" {
            if case let (lr, ld)? = await call({ await GardenNet.get("/api/journal/\(pathId)") }), lr.ok, let e = ld?.entry {
                if e.payload == payload && e.passageAnchor == anc {
                    saved = e
                } else {
                    current = e
                    conflict = e
                    message = "다른 화면에서 바뀐 기록입니다. 내 초안은 유지했어요. 복구 방법을 선택해 주세요."
                }
            }
        }
        if let e = saved {
            open(e)
            message = "저장했습니다."
            await loadList(nil)
        }
    }

    func remove() async {
        guard !busy, let cur = current else { return }
        busy = true; defer { busy = false }
        guard await sameAccount() else { return }
        let body: [String: Any] = ["ownerId": owner ?? "", "version": cur.version]
        guard case let (r, _)? = await call({ await GardenNet.delete("/api/journal/\(GardenNet.enc(cur.id))", body) }) else { return }
        if r.ok {
            current = nil; draftId = nil; draft = JournalPayload(); copyDraft = nil; conflict = nil
            selected.removeAll { $0 == cur.id }
            message = "삭제했습니다."
            await loadList(nil)
        } else if r.status == 409 {
            message = "기록이 변경되어 삭제하지 않았습니다. 최신 기록을 다시 열어 확인해 주세요."
        }
    }

    /** 고른 기록을 파일로 — 받은 JSON 을 그대로 「파일에 저장」 창으로 넘긴다 */
    func export() async {
        guard !busy, exportConsent, !selected.isEmpty, selected.count <= 50 else { return }
        busy = true; defer { busy = false }
        let expected = owner, started = epoch
        guard await sameAccount() else { return }
        let r = await GardenNet.post("/api/journal/export", ["ownerId": expected ?? "", "ids": selected, "confirmed": true])
        guard let r else { message = JournalText.error(nil); return }
        if r.ok {
            guard await sameAccount(), expected == owner, started == epoch else { return }
            if let url = GardenShareFile.write(r.data, name: "private-journal.json") { exportFile = GardenExportFile(url: url) } else { message = JournalText.error(nil) }
        } else {
            let err = r.decode(JournalReply.self)?.error
            if r.status == 401 || err == "ACCOUNT_CHANGED" { erase(JournalText.accountChanged) } else { message = JournalText.error(err) }
        }
    }

    func exportDone(saved: Bool) {
        GardenShareFile.remove(exportFile?.url)
        exportFile = nil
        message = saved ? "선택한 기록을 내보냈습니다." : "저장을 취소했어요."
    }

    func copyAllowed() async -> Bool { await sameAccount() }

    /// 「검토한 내용 복사」 — 같은 계정일 때만 클립보드로(안드로이드 Journal.kt). 연결된 구절이 없는 기록에서만 보인다
    func copyReviewed(_ text: String) async {
        guard await copyAllowed() else { return }
        // 다시 읽어 확인하지 않는다 — 읽기는 iOS 붙여넣기 허락 창을 띄울 수 있다. 쓰기는 실패를 알려 주지 않는다
        UIPasteboard.general.string = text
        message = JournalText.copied
    }

    /// 나눔으로 올릴 구절 — 지금 기록의 본문 자리(없으면 새 기록이 붙은 자리). 첫 절의 id 는 그 장에서 찾는다
    var noteAnchor: JournalAnchor? { current?.passageAnchor ?? (current == nil ? anchor : nil) }

    /// 묵상 → 나눔 바로(말씀 순환 1-3) — 확인 뒤 /api/notes 로 바로 올린다(클립보드 단계 없음). 닉네임 확정은 NicknameGate 가 맡는다
    func postNote() async {
        guard let a = noteAnchor, !busy else { return }
        let content = (copyDraft ?? "").split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        guard (2...JournalText.noteMax).contains(content.count) else { message = JournalText.noteLength; return }
        guard await sameAccount() else { return }
        busy = true
        defer { busy = false }
        var found: Int? = (self.verseId != nil && anchor == a) ? self.verseId : nil
        if found == nil {
            let ch = GroupApi.decode(Chapter.self, await ApiClient.shared.get("/api/bible/\(a.bookId)/\(a.chapter)"))
            found = ch?.verses.first { $0.verse == a.verseStart }?.id
        }
        guard let vid = found else { message = JournalText.noteVerseMissing; return }
        let r = await NicknameGate.send({ (r: GardenRaw?) in NicknameGate.isRequired(r) }) { await GardenNet.post("/api/notes", ["verseId": vid, "content": content]) }
        if let r, r.ok, let s = r.decode(NoteSaved.self), !(s.id ?? "").isEmpty {
            copyDraft = nil
            message = s.hidden == true ? "저장했지만 숨김 처리된 나눔이라 공개되지 않아요." : JournalText.notePosted
        } else {
            message = r?.error?.error ?? JournalText.noteFailed
        }
    }
}

struct JournalView: View {
    @StateObject private var model: JournalModel
    @Environment(\.gardenGo) private var go
    @Environment(\.scenePhase) private var phase
    @State private var confirm: JournalConfirm?

    init(verseId: Int?) { _model = StateObject(wrappedValue: JournalModel(verseId: verseId)) }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Color.clear.frame(height: 0).id("top")
                    Text("나의 묵상·기도 기록").font(.title2.weight(.bold)).foregroundStyle(Bq.title).accessibilityAddTraits(.isHeader)
                    Text("나만 읽는 기록입니다. 공개 나눔에 자동으로 올라가지 않아요.").font(.footnote).foregroundStyle(Bq.muted)
                    OnboardingHint("journal")
                    if !model.message.isEmpty { Text(model.message).font(.body).foregroundStyle(Bq.body) }
                    if !model.verified || phase != .active {
                        Text("계정을 확인한 뒤 개인 기록을 보여 드립니다.").font(.body).foregroundStyle(Bq.body)
                        HStack(spacing: 16) {
                            JournalButton(title: "계정 다시 확인") { Task { await model.verify() } }
                            GardenTextLink(title: "로그인") { go("/login?next=%2Faccount%2Fjournal") }
                        }
                    } else {
                        listSection
                        if model.draftId != nil { JournalEditor(model: model, confirm: $confirm) }
                    }
                    GardenTextLink(title: "내 계정으로") { go("/login") }
                }
                .padding(16)
            }
            .onChange(of: model.message) { m in if !m.isEmpty { withAnimation { proxy.scrollTo("top", anchor: .top) } } }
        }
        .background(Bq.page.ignoresSafeArea())
        .navigationTitle("묵상 기록")
        .navigationBarTitleDisplayMode(.inline)
        .task { await model.loadAnchor() }
        .task {
            await model.verify()
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 10_000_000_000)
                if UIApplication.shared.applicationState == .active { await model.verify(refresh: false) }
            }
        }
        .onChange(of: phase) { p in
            if p == .active { Task { await model.verify() } } else { model.hide() }
        }
        .onDisappear { model.hide() }
        .confirmationDialog(confirm?.message ?? "", isPresented: Binding(get: { confirm != nil }, set: { if !$0 { confirm = nil } }), titleVisibility: .visible) {
            Button(confirm?.confirmLabel ?? "확인", role: (confirm?.destructive ?? true) ? .destructive : nil) { let c = confirm; confirm = nil; c?.action() }
            Button("취소", role: .cancel) { confirm = nil }
        }
        .sheet(item: $model.exportFile, onDismiss: { if model.exportFile != nil { model.exportDone(saved: false) } }) { f in
            GardenExportPicker(url: f.url) { saved in model.exportDone(saved: saved) }
        }
    }

    @ViewBuilder private var listSection: some View {
        if !model.canWrite {
            Text("새 기록과 편집은 준비 중입니다. 기존 기록의 열람·삭제·내보내기는 이용할 수 있어요.").font(.body).foregroundStyle(Bq.body)
                .padding(12).frame(maxWidth: .infinity, alignment: .leading)
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Bq.body, lineWidth: 1))
        }
        JournalButton(title: "새 기록", enabled: model.canWrite && !model.busy) {
            if model.dirty { confirm = JournalConfirm(message: "저장하지 않은 초안을 버리고 새 기록을 쓸까요?") { Task { await model.newEntry() } } }
            else { Task { await model.newEntry() } }
        }
        Text("저장한 기록").font(.title3.weight(.bold)).foregroundStyle(Bq.title).accessibilityAddTraits(.isHeader)
        if model.entries.isEmpty { Text("저장한 기록이 없습니다.").font(.body).foregroundStyle(Bq.body) }
        ForEach(model.entries) { e in entryRow(e) }
        if model.cursor != nil {
            JournalButton(title: model.loadingMore ? "이전 기록 불러오는 중…" : "이전 기록 더 보기", enabled: !model.loadingMore) { Task { await model.more() } }
        }
        Toggle("선택한 기록의 개인적인 내용을 파일로 내보내겠습니다.", isOn: $model.exportConsent).font(.body).tint(Bq.accent)
        JournalButton(title: "선택한 기록 내보내기 (\(model.selected.count))",
                      enabled: !model.busy && !model.selected.isEmpty && model.exportConsent && model.selected.count <= 50) { Task { await model.export() } }
    }

    private func entryRow(_ e: JournalSummary) -> some View {
        let on = model.selected.contains(e.id)
        return HStack(spacing: 6) {
            Button {
                if on { model.selected.removeAll { $0 == e.id } } else { model.selected.append(e.id) }
            } label: {
                Image(systemName: on ? "checkmark.square.fill" : "square").font(.title3).foregroundStyle(on ? Bq.body : Bq.muted).frame(width: 44, height: 44)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(e.title) 내보내기 선택")
            .accessibilityAddTraits(on ? .isSelected : [])
            Button {
                if model.dirty { confirm = JournalConfirm(message: "저장하지 않은 초안을 버리고 다른 기록을 열까요?") { Task { await model.choose(e.id) } } }
                else { Task { await model.choose(e.id) } }
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(e.title).font(.body.weight(.bold)).foregroundStyle(Bq.body)
                    Text("\(GardenDate.label(e.updatedAt ?? "")) · \(JournalText.statusName(e.prayerStatus))").font(.footnote).foregroundStyle(Bq.muted)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(8)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(model.busy)
        }
        .padding(6)
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Bq.body.opacity(0.6), lineWidth: 1))
    }
}

struct JournalConfirm {
    let message: String
    /// 확정 단추 이름 — 지우기·버리기는 「확인」, 나눔 올리기는 「올리기」(안드로이드 Journal.kt)
    var confirmLabel = "확인"
    var destructive = true
    let action: () -> Void
}

struct JournalEditor: View {
    @ObservedObject var model: JournalModel
    @Binding var confirm: JournalConfirm?
    @Environment(\.gardenGo) private var go
    @State private var conflictOpen = false

    var body: some View {
        let editable = model.canWrite && !model.busy
        VStack(alignment: .leading, spacing: 16) {
            Divider().background(Bq.body)
            Text(model.current != nil ? "기록 읽기·편집" : "새 기록 작성").font(.title3.weight(.bold)).foregroundStyle(Bq.title).accessibilityAddTraits(.isHeader)
            Text("저장 버튼을 눌러 기록해 주세요. 저장하지 않은 초안은 이 화면을 닫으면 사라집니다.").font(.footnote).foregroundStyle(Bq.muted)
            if model.current == nil && model.anchor != nil {
                Text("\(model.reference ?? "선택한 성경 본문")과 연결되는 새 기록이에요.").font(.footnote).foregroundStyle(Bq.muted)
            }
            if let a = model.current?.passageAnchor {
                GardenTextLink(title: "연결된 성경 본문 읽기") { go("/bible/\(a.bookId)/\(a.chapter)") }
            }
            field("제목", text: Binding(get: { model.draft.title }, set: { model.draft.title = String($0.prefix(160)) }), enabled: editable, lines: 1)
            field("나의 묵상", text: Binding(get: { model.draft.reflection }, set: { model.draft.reflection = String($0.prefix(12000)) }), enabled: editable, lines: 7)
            field("기도 제목·내용", text: Binding(get: { model.draft.prayer }, set: { model.draft.prayer = String($0.prefix(6000)) }), enabled: editable, lines: 4)
            VStack(alignment: .leading, spacing: 4) {
                Text("기도 상태").font(.body)
                Picker("기도 상태", selection: Binding(get: { model.draft.prayerStatus }, set: { model.draft.prayerStatus = $0 })) {
                    ForEach(JournalText.status.map { $0.0 }, id: \.self) { k in Text(JournalText.statusName(k)).tag(k) }
                }
                .pickerStyle(.menu)
                .disabled(!editable)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .padding(.horizontal, 8)
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Bq.line, lineWidth: 1))
            }
            Text("응답 메모").font(.body.weight(.bold)).foregroundStyle(Bq.title)
            ForEach(model.draft.answers) { a in
                VStack(alignment: .leading, spacing: 2) {
                    Text(GardenDate.label(a.recordedAt)).font(.footnote).foregroundStyle(Bq.muted)
                    Text(a.note).font(.body).foregroundStyle(Bq.body)
                }
                .padding(12).frame(maxWidth: .infinity, alignment: .leading)
                .overlay(RoundedRectangle(cornerRadius: 4).stroke(Bq.body.opacity(0.6), lineWidth: 1))
            }
            let full = model.draft.answers.count >= 20
            field("새 응답 메모", text: Binding(get: { model.answer }, set: { model.answer = String($0.prefix(1000)) }), enabled: editable && !full, lines: 3)
            JournalButton(title: "메모를 초안에 추가", enabled: editable && !model.answer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !full) { model.addAnswer() }
            if let c = model.conflict { conflictBox(c) }
            HStack(spacing: 8) {
                JournalButton(title: "저장", enabled: editable && !model.draft.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && model.conflict == nil) {
                    Task { await model.save() }
                }
                if model.current != nil {
                    JournalButton(title: "기록 삭제", enabled: !model.busy) {
                        confirm = JournalConfirm(message: "이 기록을 삭제할까요? 삭제한 기록은 이 화면에서 복구할 수 없습니다.") { Task { await model.remove() } }
                    }
                }
            }
            JournalButton(title: "나눔용 복사본 검토", enabled: !model.busy) { model.copyDraft = model.draft.reflection }
                .bqSwitchHidden("groupPosts")
            if model.copyDraft != nil { copyBox.bqSwitchHidden("groupPosts") }
        }
    }

    private func field(_ label: String, text: Binding<String>, enabled: Bool, lines: Int) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.body).foregroundStyle(Bq.body)
            Group {
                if lines == 1 {
                    TextField("", text: text)
                } else {
                    TextField("", text: text, axis: .vertical).lineLimit(lines...)
                }
            }
            .disabled(!enabled)
            .padding(12)
            .frame(minHeight: 44)
            .background(Bq.card, in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(Bq.line, lineWidth: 1))
            .opacity(enabled ? 1 : 0.6)
            .accessibilityLabel(label)
        }
    }

    private func conflictBox(_ c: JournalDocument) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("동시에 수정된 기록").font(.body.weight(.bold)).foregroundStyle(Bq.title)
            Text("내 초안과 서버의 최신 기록 중 복구 방법을 선택하세요.").font(.body).foregroundStyle(Bq.body)
            Button { conflictOpen.toggle() } label: {
                HStack(spacing: 6) { Text(conflictOpen ? "▾" : "▸"); Text("서버의 최신 묵상 확인") }.font(.body).foregroundStyle(Bq.body).frame(minHeight: 44)
            }
            .buttonStyle(.plain)
            if conflictOpen { Text(c.payload.reflection).font(.body).foregroundStyle(Bq.body) }
            JournalButton(title: "서버 기록 불러오기") { model.loadServer(c) }
            JournalButton(title: "내 초안을 새 기록으로 저장", enabled: !model.busy && model.canWrite) { Task { await model.save(asCopy: true) } }
        }
        .padding(16)
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Bq.rgb(0xD97706), lineWidth: 2))
    }

    private var copyBox: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("공개 나눔 전에 복사본 검토").font(.body.weight(.bold)).foregroundStyle(Bq.title)
            Text("개인적인 내용은 지워 주세요. 원본은 바뀌지 않으며 여기서 공개되지 않습니다.").font(.body).foregroundStyle(Bq.body)
            TextField("", text: Binding(get: { model.copyDraft ?? "" }, set: { model.copyDraft = $0 }), axis: .vertical)
                .lineLimit(5...)
                .padding(12)
                .background(Bq.card, in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Bq.line, lineWidth: 1))
                .accessibilityLabel("나눔용 복사본")
            Text("\((model.copyDraft ?? "").count)/\(JournalText.noteMax)").font(.footnote).foregroundStyle(Bq.muted)
            if model.noteAnchor != nil {
                // 묵상 → 나눔 바로(말씀 순환 1-3) — 복사·성경 화면 이동 없이 확인 한 번으로
                // 길이 검사는 올릴 때 한다(안드로이드 postToNote — 「나눔은 2~120자로…」 문장으로 알린다)
                JournalButton(title: LoopCopy.journalToNote, enabled: !model.busy) {
                    confirm = JournalConfirm(message: JournalText.noteConfirm(reference: model.reference), confirmLabel: "올리기", destructive: false) { Task { await model.postNote() } }
                }
                .accessibilityIdentifier("journal.toNote")
            } else {
                // 연결된 구절이 없으면 예전처럼 복사 + 성경 화면 이동(안드로이드 Journal.kt)
                HStack(spacing: 12) {
                    JournalButton(title: "검토한 내용 복사") { let t = model.copyDraft ?? ""; Task { await model.copyReviewed(t) } }
                        .accessibilityIdentifier("journal.copyReviewed")
                    GardenTextLink(title: "성경의 구절 나눔으로 이동") { go("/bible") }
                }
            }
        }
        .padding(16)
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Bq.body.opacity(0.6), lineWidth: 1))
    }
}

/// 웹 JournalApp buttonClass — 테두리 단추, 못 누르면 흐리게
struct JournalButton: View {
    let title: String
    var enabled = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title).font(.body).foregroundStyle(Bq.body)
                .padding(.horizontal, 16).padding(.vertical, 8)
                .frame(minHeight: 44)
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Bq.muted, lineWidth: 1))
                .opacity(enabled ? 1 : 0.5)
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
    }
}
