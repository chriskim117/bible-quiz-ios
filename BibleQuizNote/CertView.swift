import SwiftUI
import UIKit

// 암송 인증(/cert, 복구 /recover) — 안드로이드 Cert.kt·CertRecovery.kt·CertExport.kt. API 는 app/api/cert(고정 문제은행만, LLM 없음).
// 시험 이어 하기는 GET /api/cert/resume(읽기 전용 — 새 시험을 열거나 횟수를 쓰지 않는다)으로 서버에서 되찾는다.
// 안드로이드는 시험 진행을 계정별 암호화 칸에 적어 두지만, iOS 는 이 화면이 살아 있는 동안만 기억한다(앱을 다시 열면 서버 기록으로 복구).

struct CertUsage: Decodable, Equatable { var premium: Bool? = nil; var period: String? = nil; var used: Int? = nil; var limit: Int? = nil; var remaining: Int? = nil }

extension CertUsage {
    /// 무료(월 한도) 안내 — 이번 달 횟수를 아직 안 썼으면 「다음 달에」가 틀린 말이다(안드로이드 Cert.kt, 2026-12-06 검수)
    static func freeNotice(_ u: CertUsage?) -> String {
        (u?.remaining ?? 0) > 0
            ? bqCopy("암송 인증은 무료로 한 달에 1번이에요. 이번 달 도전이 남아 있어요.")
            : bqCopy("암송 인증은 무료로 한 달에 1번이에요. 다음 달에 다시 도전할 수 있어요.")
    }
}
struct CertItem: Decodable, Equatable, Identifiable {
    let certNo: Int
    let bookId: Int
    let chapter: Int
    let label: String
    let date: String
    var id: Int { certNo }
}
struct CertList: Decodable, Equatable { var page: Int? = nil; var pageCount: Int? = nil; var total: Int? = nil; var usage: CertUsage? = nil; var certs: [CertItem] = [] }
struct CertQuestion: Decodable, Equatable {
    let verseId: Int
    let reference: String
    let maskedText: String
    var blanks: [Blank]? = nil
    var options: [[String]]? = nil
}
struct CertLastAnswer: Decodable, Equatable {
    let idx: Int
    let correct: Bool
    var mistakes: Int? = nil
    let result: String
    var answerStems: [String]? = nil
    var cert: CertItem? = nil
}
struct CertSnapshot: Decodable, Equatable {
    let examId: String
    let bookId: Int
    let chapter: Int
    let status: String
    let idx: Int
    let total: Int
    let mistakes: Int
    var question: CertQuestion? = nil
    var lastAnswer: CertLastAnswer? = nil
}
struct CertResume: Decodable, Equatable { let expectedActor: String; var exam: CertSnapshot? = nil }
struct CertAnswer: Decodable, Equatable {
    let correct: Bool
    var mistakes: Int? = nil
    var answerStems: [String]? = nil
    let result: String
    var idx: Int? = nil
    var total: Int? = nil
    var question: CertQuestion? = nil
    var cert: CertItem? = nil
}

struct CertExamRow: Equatable, Identifiable { let no: Int; let reference: String; let correct: Bool; let mine: [String]; let answer: [String]; var id: Int { no } }
struct CertExam: Equatable {
    let id: String
    let total: Int
    let idx: Int
    let mistakes: Int
    let question: CertQuestion
    var picks: [String?] = [nil, nil]
    var submitting = false
    var answerLocked = false
    var flash = false
    var lastWrongNo: Int? = nil
    var lastWrongStems: [String] = []
}
struct CertPendingStart: Equatable { let requestId: String; let bookId: Int; let chapter: Int }

/// lib/josa — 보기 낱말에 빈칸 뒤 조사를 받침에 맞춰 붙인다(안드로이드 Josa.kt 와 같다)
enum CertJosa {
    private static let pairs: [(String, String)] = [("으로부터", "로부터"), ("으로서", "로서"), ("으로써", "로써"), ("이시여", "시여"),
                                                    ("으로", "로"), ("이라", "라"), ("이란", "란"), ("이랑", "랑"), ("이나", "나"), ("이며", "며"), ("이여", "여"),
                                                    ("이", "가"), ("은", "는"), ("을", "를"), ("과", "와"), ("아", "야")]
    private static let punctChars = Set(".,;:!?'\"()“”‘’")

    private static func jongseong(_ c: Character) -> Int? {
        guard let v = c.unicodeScalars.first?.value, (0xAC00...0xD7A3).contains(v) else { return nil }
        return Int(v - 0xAC00) % 28
    }

    static func alternate(_ stem: String, _ josa: String) -> String {
        guard let last = stem.last, !josa.isEmpty, let jong = jongseong(last) else { return josa }
        let hasBatchim = jong != 0, isRieul = jong == 8
        for (withB, withoutB) in pairs {
            for form in [withB, withoutB] where josa.hasPrefix(form) {
                let rest = String(josa.dropFirst(form.count))
                let use = withB.hasPrefix("으로") ? hasBatchim && !isRieul : hasBatchim
                return (use ? withB : withoutB) + rest
            }
        }
        return josa
    }

    static func split(_ suffix: String) -> (josa: String, punct: String) {
        var punct = ""
        var body = suffix
        while let c = body.last, punctChars.contains(c) { punct = String(c) + punct; body.removeLast() }
        return (body, punct)
    }

    static func with(_ stem: String, _ suffix: String) -> String { stem + alternate(stem, split(suffix).josa) }

    /** 시험 본문 — 빈칸은 「[ ? ]」 뒤에 구두점만(조사는 보기에 붙는다) */
    static func masked(_ text: String) -> String {
        tokenize(text).map { t -> String in
            switch t {
            case .word(let w): return w
            case .hole(_, let tail): return "[ ? ]" + split(tail).punct
            }
        }
        .joined(separator: " ")
    }
}

/// 웹 app/cert/page.tsx drawCert — 640×880, 같은 좌표·크기·색(y 는 글자 기준선)
enum CertArt {
    static func draw(_ cert: CertItem, nickname: String?, userCode: String?) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 2
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 640, height: 880), format: format)
        return renderer.image { ctx in
            UIColor(rgb: 0xFAF7EE).setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 640, height: 880))
            let gold = UIColor(rgb: 0xB89A4E)
            gold.setStroke()
            let outer = UIBezierPath(rect: CGRect(x: 24, y: 24, width: 592, height: 832)); outer.lineWidth = 6; outer.stroke()
            let inner = UIBezierPath(rect: CGRect(x: 40, y: 40, width: 560, height: 800)); inner.lineWidth = 1.5; inner.stroke()
            func text(_ s: String, _ size: CGFloat, _ color: UInt32, _ baseline: CGFloat) {
                let font = UIFont(name: "GowunDodum-Regular", size: size) ?? UIFont.systemFont(ofSize: size)
                let style = NSMutableParagraphStyle(); style.alignment = .center
                let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: UIColor(rgb: color), .paragraphStyle: style]
                let top = baseline - font.ascender
                (s as NSString).draw(in: CGRect(x: 0, y: top, width: 640, height: font.lineHeight + 4), withAttributes: attrs)
            }
            text("🌿", 26, 0x8A6D2F, 118)
            text("암 송 인 증 서", 44, 0x3C5136, 190)
            text("제 \(String(format: "%06d", cert.certNo)) 호", 17, 0x96803E, 232)
            text(nickname ?? "말씀의 사람", 30, 0x262B23, 340)
            text("위 사람은 하나님의 말씀", 19, 0x5C6355, 410)
            text(cert.label, 34, 0x3C5136, 470)
            text("을(를) 마음에 새겼음을 인증합니다", 19, 0x5C6355, 520)
            text(cert.date.replacingOccurrences(of: "-", with: ". "), 20, 0x262B23, 640)
            text("성경 퀴즈 노트", 24, 0x3C5136, 720)
            text("biblequiznote.com", 14, 0x96803E, 752)
            if let userCode { text("초대코드 \(userCode)", 13, 0x8A9A80, 778) }
        }
    }

    static func fileName(_ cert: CertItem) -> String { "암송인증서-\(cert.certNo).png" }

    /// 공유 글 — 그 장 첫 절 + 내 회원 코드의 짧은 주소 /v/(말씀 순환 1-6). 받는 사람은 그 구절로 착륙하고 초대로 잡힌다
    static func shareText(_ cert: CertItem, origin: String, firstVerseId: Int?, userCode: String?) -> String {
        let head = "🏅 \(cert.label) 암송 인증 — 성경 퀴즈 노트"
        guard let v = firstVerseId, v > 0 else { return head }
        return head + "\n" + ShortLink.verseURL(origin: origin, verseId: v, userCode: userCode)
    }

    /// 그 장 첫 절 id — 공개 장 API(GET /api/bible/{권}/{장})
    static func firstVerseId(_ cert: CertItem) async -> Int? {
        GroupApi.decode(Chapter.self, await ApiClient.shared.get("/api/bible/\(cert.bookId)/\(cert.chapter)"))?.verses.first?.id
    }
}

extension UIColor {
    convenience init(rgb: UInt32) {
        self.init(red: CGFloat((rgb >> 16) & 0xFF) / 255, green: CGFloat((rgb >> 8) & 0xFF) / 255, blue: CGFloat(rgb & 0xFF) / 255, alpha: 1)
    }
}

@MainActor
final class CertModel: ObservableObject {
    @Published var list: CertList?
    @Published var books: [BookPublic] = []
    @Published var nickname: String?
    @Published var userCode: String?
    @Published var exam: CertExam?
    @Published var results: [CertExamRow] = []
    @Published var passed: CertItem?
    @Published var failed = false
    @Published var notice: String?
    @Published var busy = false
    @Published var shown: CertItem?
    @Published var ready = false
    @Published var pendingStart: CertPendingStart?
    private var actor: String?
    private var examId: String?
    private var page = 0
    private var epoch = 0
    private var flashTask: Task<Void, Never>?

    private func reset() {
        epoch += 1
        flashTask?.cancel()
        list = nil; nickname = nil; userCode = nil; exam = nil; results = []; passed = nil; failed = false
        notice = nil; busy = false; shown = nil; ready = false; pendingStart = nil; actor = nil; examId = nil
    }

    private func say(_ text: String) { busy = false; notice = text }

    private func resume(_ examId: String? = nil) async -> CertResume? {
        let q = examId.map { "?examId=" + GardenNet.enc($0) } ?? ""
        guard case .ok(_, let d) = await ApiClient.shared.get("/api/cert/resume" + q) else { return nil }
        return ApiClient.decode(CertResume.self, d)
    }

    func loadList(_ p: Int) async { page = max(p, 0); await load() }

    func load() async {
        let keepExam = exam, keepRows = results, keepActor = actor, keepPending = pendingStart
        reset()
        let stamp = epoch
        busy = true
        guard let scope = await resume(), stamp == epoch, !scope.expectedActor.isEmpty else {
            if stamp == epoch { say("시험 정보를 불러오지 못했어요. 연결과 현재 계정을 확인해 주세요.") }
            return
        }
        actor = scope.expectedActor
        let same = keepActor == scope.expectedActor
        if same, let p = keepPending {
            pendingStart = p
        } else {
            guard let next = reconcile(exam: same ? keepExam : nil, rows: same ? keepRows : [], snapshot: scope.exam) else {
                say("시험 상태가 달라졌어요. 다시 확인해 주세요."); return
            }
            apply(next)
        }
        guard await extras(stamp) else { return }
        ready = true
        busy = false
        if exam?.answerLocked == true { notice = bqCopy("제출 결과를 아직 확인하지 못했어요. 같은 답으로 다시 제출해 주세요.") }
    }

    private struct Reconciled { var examId: String?; var exam: CertExam?; var rows: [CertExamRow]; var passed: CertItem?; var failed: Bool }

    private func apply(_ r: Reconciled) {
        examId = r.examId; exam = r.exam; results = r.rows; passed = r.passed; failed = r.failed; shown = r.passed
    }

    /// 서버 상태와 화면이 기억하던 시험을 맞춘다(안드로이드 CertViewModel.reconcile)
    private func reconcile(exam old: CertExam?, rows oldRows: [CertExamRow], snapshot s: CertSnapshot?) -> Reconciled? {
        guard let s else { return Reconciled(examId: nil, exam: nil, rows: [], passed: nil, failed: false) }
        guard (1...10).contains(s.total), (0...s.total).contains(s.idx), s.mistakes >= 0 else { return nil }
        let prev = old?.id == s.examId ? old : nil
        var rows = prev != nil ? oldRows : []
        let last = s.lastAnswer
        if let prev, prev.answerLocked, last?.idx == prev.idx, s.idx == prev.idx + 1, let last {
            rows.removeAll { $0.no == prev.idx + 1 }
            rows.append(CertExamRow(no: prev.idx + 1, reference: prev.question.reference, correct: last.correct, mine: prev.picks.compactMap { $0 }, answer: last.answerStems ?? []))
        }
        switch s.status {
        case "active":
            guard s.idx < s.total, let q = s.question else { return nil }
            let same = prev?.idx == s.idx && prev?.question == q
            var e = CertExam(id: s.examId, total: s.total, idx: s.idx, mistakes: s.mistakes, question: q)
            if same, let prev { e.picks = prev.picks; e.answerLocked = prev.answerLocked }
            if let last, !last.correct, last.idx + 1 == s.idx { e.lastWrongNo = last.idx + 1; e.lastWrongStems = last.answerStems ?? [] }
            return Reconciled(examId: s.examId, exam: e, rows: rows, passed: nil, failed: false)
        case "passed":
            guard last?.result == "passed", let cert = last?.cert else { return nil }
            return Reconciled(examId: s.examId, exam: nil, rows: rows, passed: cert, failed: false)
        case "failed":
            guard last?.result == "failed" else { return nil }
            return Reconciled(examId: s.examId, exam: nil, rows: rows, passed: nil, failed: true)
        default:
            return nil
        }
    }

    private func extras(_ stamp: Int) async -> Bool {
        let owner = actor
        var l: CertList?
        if case .ok(_, let d) = await ApiClient.shared.get("/api/cert?page=\(page)") { l = ApiClient.decode(CertList.self, d) }
        guard stamp == epoch else { return false }
        var me: MeResponse?
        if case .ok(_, let d) = await ApiClient.shared.get("/api/auth/me") { me = ApiClient.decode(MeResponse.self, d) }
        guard stamp == epoch else { return false }
        var b: [BookPublic]?
        if case .ok(_, let d) = await ApiClient.shared.get("/api/books") { b = ApiClient.decode([BookPublic].self, d) }
        guard stamp == epoch else { return false }
        let scope = await resume()
        guard stamp == epoch else { return false }
        if scope?.expectedActor != owner || me == nil {
            reset()
            notice = "현재 계정을 다시 확인해 주세요."
            return false
        }
        list = l
        nickname = me?.user?.nickname
        userCode = me?.user?.userCode
        books = b ?? []
        notice = (l == nil || b == nil) ? "일부 정보를 불러오지 못했어요. 다시 확인해 주세요." : nil
        return true
    }

    func start(bookId: Int, chapter: Int) async {
        guard ready, !busy, exam == nil, let owner = actor else { return }
        let pending = pendingStart ?? CertPendingStart(requestId: UUID().uuidString.lowercased(), bookId: bookId, chapter: chapter)
        if pending.bookId != bookId || pending.chapter != chapter { say("먼저 시작한 시험을 이어서 확인해 주세요."); return }
        let stamp = epoch
        pendingStart = pending
        busy = true; notice = nil
        let r = await GardenNet.post("/api/cert", ["action": "start", "bookId": pending.bookId, "chapter": pending.chapter,
                                                    "requestId": pending.requestId, "expectedActor": owner])
        guard stamp == epoch else { return }
        let code = r?.error?.code
        if let r, r.ok, let reply = r.decode(CertResume.self), reply.expectedActor == owner, reply.exam != nil,
           let next = reconcile(exam: nil, rows: [], snapshot: reply.exam) {
            pendingStart = nil
            apply(next)
            busy = false
            return
        }
        if code == "ACTOR_CHANGED" || r?.status == 401 {
            reset(); notice = "계정이 바뀌었어요. 다시 확인해 주세요."; return
        }
        if ["ALREADY", "PREMIUM_REQUIRED", "DAILY_CAP", "START_CONFLICT"].contains(code ?? "") || r?.status == 400 {
            pendingStart = nil
            if code == "ALREADY" { shown = list?.certs.first { $0.bookId == bookId && $0.chapter == chapter } }
        }
        say(r?.error?.error ?? "시험 시작 결과를 확인하지 못했어요. 같은 시험으로 이어서 확인해 주세요.")
    }

    func pick(_ blank: Int, _ option: String) {
        guard ready, !busy, var e = exam, !e.submitting, !e.answerLocked, e.picks.indices.contains(blank) else { return }
        e.picks[blank] = option
        exam = e
    }

    func submit() async {
        guard ready, !busy, var e = exam, !e.submitting, !e.picks.contains(where: { $0 == nil }), let owner = actor else { return }
        let stamp = epoch
        e.answerLocked = true
        e.submitting = true
        exam = e
        busy = true; notice = nil
        let scope = await resume()
        guard stamp == epoch else { return }
        if scope?.expectedActor != owner { reset(); notice = "현재 계정을 확인하지 못했어요. 다시 확인해 주세요."; return }
        let r = await GardenNet.post("/api/cert", ["action": "answer", "examId": e.id, "idx": e.idx, "answers": e.picks.compactMap { $0 }])
        guard stamp == epoch else { return }
        if let r, !r.ok, [401, 404].contains(r.status) || r.error?.code == "STALE_QUESTION" {
            reset(); notice = "시험과 현재 계정을 다시 확인해 주세요."; return
        }
        let a = (r?.ok == true) ? r?.decode(CertAnswer.self) : nil
        let valid: Bool
        switch a?.result ?? "" {
        case "next": valid = a?.question != nil && a?.idx == e.idx + 1 && (a?.total ?? e.total) == e.total && (a?.idx ?? 0) < e.total
        case "passed": valid = a?.cert != nil
        case "failed": valid = true
        default: valid = false
        }
        guard valid, let a else {
            e.submitting = false
            exam = e
            say((r?.error?.error ?? "채점 결과를 확인하지 못했어요.") + " 제출한 답은 유지됩니다. 같은 답으로 다시 제출해 주세요.")
            return
        }
        results.removeAll { $0.no == e.idx + 1 }
        results.append(CertExamRow(no: e.idx + 1, reference: e.question.reference, correct: a.correct, mine: e.picks.compactMap { $0 }, answer: a.answerStems ?? []))
        pendingStart = nil
        if a.result == "next", let q = a.question, let idx = a.idx {
            var next = CertExam(id: e.id, total: e.total, idx: idx, mistakes: a.mistakes ?? e.mistakes, question: q)
            if !a.correct { next.lastWrongNo = e.idx + 1; next.lastWrongStems = a.answerStems ?? [] }
            next.flash = a.correct
            exam = next
            busy = false
            if a.correct {
                flashTask?.cancel()
                flashTask = Task { [weak self] in
                    try? await Task.sleep(nanoseconds: 1_600_000_000)
                    guard let self, !Task.isCancelled, stamp == self.epoch, self.exam?.idx == idx else { return }
                    self.exam?.flash = false
                }
            }
        } else {
            exam = nil
            passed = a.result == "passed" ? a.cert : nil
            failed = a.result == "failed"
            shown = passed
            busy = false
            if await extras(stamp) { busy = false }
        }
    }

    func show(_ c: CertItem?) {
        guard ready else { return }
        if c == nil || c == passed || list?.certs.contains(where: { $0 == c }) == true { shown = c }
    }
}

/// 인증서 파일 시트 — 저장(파일에 저장)과 공유 중 하나
enum CertFileSheet: Identifiable {
    case export(GardenExportFile)
    /// 공유는 그림 + 글(짧은 주소)
    case share(GardenExportFile, String)
    var url: URL {
        switch self {
        case .export(let f), .share(let f, _): return f.url
        }
    }
    /// 시트가 닫힐 때 지울 임시 파일 — 지금 값이 있으면 그것, 없으면 띄울 때 쥐어 둔 것(R1-04)
    static func leftover(current: URL?, staged: URL?) -> URL? { current ?? staged }

    var id: String {
        switch self {
        case .export(let f): return "e-" + f.id
        case .share(let f, _): return "s-" + f.id
        }
    }
}

struct CertView: View {
    @StateObject private var model = CertModel()
    @State private var book = 19
    @State private var chapter = "23"
    @State private var file: CertFileSheet?
    /// 띄운 시트의 임시 파일 — onDismiss 때는 file 이 이미 nil 이라 따로 쥔다(R1-04)
    @State private var staged: URL?
    @State private var toast: String?
    @Environment(\.gardenGo) private var go

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    header(proxy)
                    if let n = model.notice {
                        Text(n).font(.body).foregroundColor(Bq.amberFg).multilineTextAlignment(.center)
                            .padding(.horizontal, 16).padding(.vertical, 12).frame(maxWidth: .infinity)
                            .background(Bq.amberBg, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    }
                    if let t = toast { Text(t).font(.callout).foregroundStyle(Bq.accentStrong).frame(maxWidth: .infinity) }
                    if model.ready {
                        readyContent
                        certList.id("certs")
                        GardenTextLink(title: "← 정원으로") { go("/garden") }.frame(maxWidth: .infinity)
                        CopyrightFooter()
                    } else {
                        // 안드로이드 Cert.kt `!s.ready` — 문구와 「다시 확인하기」 뒤 화면을 끝낸다(인증서 목록·꼬리말을 그리지 않는다)
                        Text(model.busy ? "시험 정보를 확인하고 있어요…" : "시험 정보를 다시 확인해 주세요.").font(.body).foregroundStyle(Bq.body)
                        Button("다시 확인하기") { Task { await model.load() } }.buttonStyle(SecondaryButtonStyle()).disabled(model.busy)
                            .accessibilityIdentifier("cert.retry")
                    }
                }
                .padding(.horizontal, 16).padding(.vertical, 24)
            }
        }
        .background(Bq.page.ignoresSafeArea())
        .navigationTitle("암송 인증")
        .navigationBarTitleDisplayMode(.inline)
        .task { await model.load() }
        .onChange(of: file?.url) { u in if let u { staged = u } }
        .sheet(item: $file, onDismiss: {
            GardenShareFile.remove(CertFileSheet.leftover(current: file?.url, staged: staged))
            staged = nil
            file = nil
        }) { f in
            switch f {
            case .export(let x):
                GardenExportPicker(url: x.url) { saved in
                    toast = saved ? bqCopy("인증서 이미지를 저장했어요.") : "저장을 취소했어요."
                    GardenShareFile.remove(x.url)
                    file = nil
                }
            case .share(let x, let text):
                GardenActivitySheet(items: [x.url, text]) { GardenShareFile.remove(x.url); file = nil }
            }
        }
    }

    private func header(_ proxy: ScrollViewProxy) -> some View {
        VStack(spacing: 8) {
            Text("🏅 암송 인증").font(Bq.display(24, relativeTo: .title)).foregroundStyle(Bq.title).accessibilityAddTraits(.isHeader)
            Text(bqCopy("한 장을 통째로 — 통과하면 인증서가 발급돼요.\n문제마다 빈칸 두 곳을 보기에서 고르면 돼요. 실수는 2번까지 괜찮아요(하트 ❤️ 셋이 남은 기회예요)."))
                .font(.body).foregroundStyle(Bq.accentStrong).multilineTextAlignment(.center)
            if let u = model.list?.usage {
                Text(u.period == "day"
                     ? "오늘 인증 도전 \(u.used ?? 0)/\(u.limit ?? 10)회 · \(u.remaining ?? 0)회 남았어요 (자정에 다시 채워져요)"
                     : "이번 달 인증 도전 \(u.used ?? 0)/\(u.limit ?? 1)회 · \(u.remaining ?? 0)회 남았어요. 다음 달 1일에 다시 채워져요.")
                    .font(.body).foregroundStyle(Bq.accentStrong).multilineTextAlignment(.center)
            }
            let total = model.list?.total ?? 0
            Button { withAnimation { proxy.scrollTo("certs", anchor: .top) } } label: {
                Text(bqCopy("내 인증서 보기") + (total > 0 ? " (\(total)장)" : "")).underline().font(.body).foregroundColor(Bq.accentStrong).frame(minHeight: 44)
            }
            .buttonStyle(.plain)
        }
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder private var readyContent: some View {
        if let cert = model.shown { certCard(cert) }
        if model.failed {
            VStack(spacing: 8) {
                Text("🌧").font(.system(size: 30))
                Text("아쉽게 실수가 3번이 됐어요. 정원에서 이 장을 다시 돌본 뒤 재도전해보세요!").font(.callout).foregroundStyle(Bq.accentStrong).multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .bqCard()
        }
        OnboardingHint("cert", present: model.exam == nil)
        if let e = model.exam { CertExamCard(exam: e, model: model) } else { startCard }
        if !model.results.isEmpty && model.exam == nil { resultsCard }
    }

    private func certCard(_ cert: CertItem) -> some View {
        let image = CertArt.draw(cert, nickname: model.nickname, userCode: model.userCode)
        return VStack(spacing: 10) {
            if model.passed == cert { Text("🎉 축하해요! 말씀이 마음에 새겨졌어요").font(.title3.weight(.bold)).foregroundStyle(Bq.title) }
            Image(uiImage: image).resizable().scaledToFit().frame(maxWidth: 340)
                .accessibilityLabel("암송 인증서 · \(cert.label)")
            HStack(spacing: 8) {
                Button("공유하기") {
                    Task {
                        let first = await CertArt.firstVerseId(cert)
                        let text = CertArt.shareText(cert, origin: ApiClient.shared.origin.absoluteString, firstVerseId: first, userCode: model.userCode)
                        stage(image, cert) { file = .share($0, text) }
                    }
                }.buttonStyle(PrimaryButtonStyle())
                Button("이미지 저장") { stage(image, cert) { file = .export($0) } }.buttonStyle(SecondaryButtonStyle())
            }
            Button("인증서 닫기") { model.show(nil) }.font(.body).foregroundStyle(Bq.accentStrong)
        }
        .frame(maxWidth: .infinity)
    }

    private func stage(_ image: UIImage, _ cert: CertItem, then: (GardenExportFile) -> Void) {
        guard let data = image.pngData(), !data.isEmpty, let url = GardenShareFile.write(data, name: CertArt.fileName(cert)) else {
            toast = "저장할 파일을 준비하지 못했어요. 다시 시도해 주세요."
            return
        }
        toast = nil
        then(GardenExportFile(url: url))
    }

    @ViewBuilder private var startCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let p = model.pendingStart {
                Text(model.busy ? "시험을 준비하고 있어요…" : "시험 시작 결과를 확인하지 못했어요. 같은 시험으로 이어서 확인해 주세요.").font(.body).foregroundStyle(Bq.body)
                Button("시험 이어 열기") { Task { await model.start(bookId: p.bookId, chapter: p.chapter) } }.buttonStyle(PrimaryButtonStyle()).disabled(model.busy)
            } else {
                Text("도전할 장 고르기").font(GardenStyle.h2).foregroundStyle(Bq.accentStrong).accessibilityAddTraits(.isHeader)
                Text("짧은 장부터 추천해요 — 시편 23편(6문제), 시편 1편, 시편 100편 · 최대 10문제").font(.body).foregroundStyle(Bq.muted)
                HStack(spacing: 8) {
                    Picker("책", selection: $book) {
                        if model.books.isEmpty { Text("시편").tag(19) }
                        ForEach(model.books) { b in Text(b.nameKr).tag(b.id) }
                    }
                    .pickerStyle(.menu)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .padding(.horizontal, 8)
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Bq.line, lineWidth: 1))
                    TextField("장", text: $chapter)
                        .keyboardType(.numberPad)
                        .multilineTextAlignment(.center)
                        .frame(width: 80, height: 44)
                        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Bq.line, lineWidth: 1))
                        .onChange(of: chapter) { v in
                            let clean = String(v.filter(\.isNumber).prefix(3))
                            if clean != v { chapter = clean }
                        }
                        .accessibilityLabel("장")
                    let can = model.ready && !model.busy && (Int(chapter) ?? 0) > 0
                    GardenSolidButton(title: model.busy ? "준비 중…" : "도전", enabled: can) {
                        if let c = Int(chapter) { Task { await model.start(bookId: book, chapter: c) } }
                    }
                }
                Text(bqCopy("무료 월 1회 · 구독은 하루 10회")).font(.body).foregroundStyle(Bq.muted).frame(maxWidth: .infinity)
                // 무료 계정(월 한도)이면 — 앱 안 결제가 켜졌을 때만 구독 단추(안드로이드 Cert.kt)
                if model.list?.usage?.period == "month" { SubscribeCta(from: "cert").frame(maxWidth: .infinity) }
                if model.list?.usage?.period == "month" {
                    Text(CertUsage.freeNotice(model.list?.usage)).font(.body).foregroundStyle(Bq.title)
                        .multilineTextAlignment(.center).padding(12).frame(maxWidth: .infinity)
                        .background(Bq.softPanel, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Bq.line, lineWidth: 1))
                }
            }
        }
        .bqCard()
    }

    private var resultsCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            (Text("이번 시험 결과 ").foregroundColor(Bq.accentStrong) + Text("\(model.results.filter(\.correct).count) / \(model.results.count) 맞음").font(.body).foregroundColor(Bq.muted))
                .font(GardenStyle.h2)
            ForEach(model.results) { r in
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("\(r.no). \(r.reference)").font(Bq.display(15, relativeTo: .callout)).foregroundStyle(Bq.title)
                        Spacer()
                        Text(r.correct ? "정답" : "오답").font(.body).foregroundColor(r.correct ? GardenStyle.sage600 : GardenStyle.warn)
                    }
                    (Text("내 답 ").foregroundColor(Bq.muted) + Text(r.mine.joined(separator: ", ")).foregroundColor(Bq.accentStrong)
                        + Text(!r.correct && !r.answer.isEmpty ? " · 정답 " : "").foregroundColor(Bq.muted)
                        + Text(!r.correct && !r.answer.isEmpty ? r.answer.joined(separator: ", ") : "").foregroundColor(Bq.accentStrong))
                        .font(.body)
                }
                .padding(.horizontal, 14).padding(.vertical, 10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Bq.softPanel, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            }
        }
        .bqCard()
    }

    private var certList: some View {
        let l = model.list
        return VStack(alignment: .leading, spacing: 6) {
            (Text("내 인증서").foregroundColor(Bq.accentStrong) + Text((l?.total ?? 0) > 0 ? " \(l?.total ?? 0)장" : "").font(.body).foregroundColor(Bq.muted))
                .font(GardenStyle.h2)
                .accessibilityAddTraits(.isHeader)
            if let l {
                if l.certs.isEmpty { Text("첫 인증에 도전해보세요 — 통과하면 여기에 걸려요").font(.body).foregroundStyle(Bq.muted) }
                ForEach(l.certs) { c in
                    HStack {
                        Text("🏅 \(c.label)").font(.body).foregroundStyle(Bq.body)
                        Spacer()
                        Button("인증서 보기") { model.show(c) }.font(.callout).foregroundStyle(Bq.accentStrong)
                    }
                    .frame(minHeight: 44)
                }
                GardenPager(page: l.page ?? 0, pages: l.pageCount ?? 1, label: "내 인증서") { n in Task { await model.loadList(n) } }
            } else {
                GardenTextLink(title: bqCopy("인증서 목록 다시 불러오기"), strong: true) { Task { await model.loadList(0) } }
            }
        }
        .bqCard()
    }
}

struct CertExamCard: View {
    let exam: CertExam
    @ObservedObject var model: CertModel

    var body: some View {
        let e = exam
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("\(e.idx + 1) / \(e.total) 문제").font(.body.weight(.bold)).foregroundStyle(Bq.title)
                Spacer()
                Text(String(repeating: "❤️", count: max(0, 3 - e.mistakes)) + String(repeating: "🤍", count: min(3, e.mistakes)))
                    .font(.title3)
                    .accessibilityLabel("남은 기회 \(max(0, 3 - e.mistakes))")
            }
            if e.flash { Text("⭕ 정답!").font(.title3.weight(.bold)).foregroundStyle(Bq.accentStrong) }
            if let no = e.lastWrongNo {
                Text("방금 \(no)번 문제를 틀렸어요 — 정답: \(e.lastWrongStems.joined(separator: ", "))").font(.callout).foregroundColor(GardenStyle.warn)
            }
            Text(e.question.reference).font(.callout.weight(.bold)).foregroundStyle(Bq.accentStrong)
            Text(CertJosa.masked(e.question.maskedText)).font(Bq.display(18.5, relativeTo: .body)).foregroundStyle(Bq.title).lineSpacing(8)
            ForEach(Array((e.question.options ?? []).enumerated()), id: \.offset) { no, opts in
                options(no: no, opts: opts)
            }
            Button(e.submitting ? "채점 중…" : "제출") { Task { await model.submit() } }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(e.submitting || e.picks.contains(where: { $0 == nil }))
            CopyrightFooter()
        }
        .bqCard()
    }

    private func options(no: Int, opts: [String]) -> some View {
        let suffix = (exam.question.blanks ?? []).indices.contains(no) ? (exam.question.blanks?[no].suffix ?? "") : ""
        let columns = [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)]
        return VStack(alignment: .leading, spacing: 6) {
            Text("빈칸 \(no + 1)").font(.callout).foregroundStyle(Bq.muted)
            LazyVGrid(columns: columns, spacing: 8) {
                ForEach(opts, id: \.self) { o in
                    let on = exam.picks.indices.contains(no) && exam.picks[no] == o
                    Button { model.pick(no, o) } label: {
                        Text(CertJosa.with(o, suffix)).font(.body).foregroundStyle(Bq.body)
                            .frame(maxWidth: .infinity, minHeight: 48)
                            .background(Bq.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(on ? Bq.accent : Bq.line, lineWidth: 2))
                    }
                    .buttonStyle(.plain)
                    .disabled(exam.submitting || exam.answerLocked)
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
        }
    }
}
