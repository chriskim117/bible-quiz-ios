import SwiftUI

// 말씀 서재(/library, /library/{id})·7일 코스 체험(/library/trial) — 안드로이드 Library.kt·CourseTrial.kt.
// 응답 GET /api/library?shelf=, GET /api/library/{id}(계약 library.json·library-course.json), GET /api/trial/status, POST /api/trial/start.
// 판매하지 않는 앱이라 구독 권유 단추는 두지 않는다(사실 문장만).

struct LibraryShelf: Decodable, Equatable, Identifiable { let id: String; let label: String; var note: String? = nil }
struct LibraryCourse: Decodable, Equatable, Identifiable {
    let id: String
    let title: String
    var summary: String? = nil
    var refs: [String]? = nil
    var total: Int? = nil
    var planted: Int? = nil
    var done: Bool? = nil
}
struct LibraryReply: Decodable, Equatable {
    var premium: Bool? = nil
    var trial: Bool? = nil
    var totalCourses: Int? = nil
    var shelves: [LibraryShelf] = []
    var shelf: String? = nil
    var courses: [LibraryCourse] = []
}
struct LibraryCourseHead: Decodable, Equatable { let id: String; let title: String; var summary: String? = nil; var refs: [String]? = nil; var shelf: String? = nil; var shelfLabel: String? = nil }
struct LibraryFootnote: Decodable, Equatable { var marker: String? = nil; var text: String? = nil }
struct LibraryVerse: Decodable, Equatable, Identifiable {
    let id: Int
    let reference: String
    let text: String
    var heading: String? = nil
    var footnotes: [LibraryFootnote]? = nil
    var planted: Bool? = nil
}
struct LibraryProgress: Decodable, Equatable { var total: Int? = nil; var planted: Int? = nil; var done: Bool? = nil; var nextVerseId: Int? = nil }
struct LibraryCourseReply: Decodable, Equatable {
    let course: LibraryCourseHead
    var canRead: Bool? = nil
    var trialUsage: Bool? = nil
    var verses: [LibraryVerse] = []
    var progress: LibraryProgress? = nil
}

enum LibraryText {
    private static let palette: [UInt32] = [0x6F7F5C, 0x8A6D2F, 0x5F7A86, 0x8C6A5D, 0x77694A, 0x4F6B52]
    /** 책등 색 — 웹 BookShelf 의 id 해시(h=(h*31+c)%997) */
    static func spine(_ id: String) -> Color {
        var h = 0
        for u in id.utf16 { h = (h * 31 + Int(u)) % 997 }
        return Bq.rgb(palette[h % palette.count])
    }
}

/// 마지막으로 연 코스(웹 localStorage bq_last_course) — 30일, 홈 「이어서 하기」(홈은 리드가 연결)
enum LibraryLastCourse {
    static func remember(id: String, title: String) {
        let d = UserDefaults.standard
        d.set(id, forKey: "library.last.id")
        d.set(String(title.prefix(60)), forKey: "library.last.title")
        d.set(Date().timeIntervalSince1970, forKey: "library.last.at")
    }
    static func read() -> (id: String, title: String)? {
        let d = UserDefaults.standard
        guard let id = d.string(forKey: "library.last.id") else { return nil }
        if Date().timeIntervalSince1970 - d.double(forKey: "library.last.at") > 30 * 86_400 { return nil }
        return (id, d.string(forKey: "library.last.title") ?? "")
    }
}

@MainActor
final class LibraryModel: ObservableObject {
    @Published var data: LibraryReply?
    @Published var failed = false
    private var epoch = 0

    func load(shelf: String?) async {
        epoch += 1
        let stamp = epoch
        data = nil; failed = false
        let q = shelf.map { "?shelf=" + GardenNet.enc($0) } ?? ""
        let r = await ApiClient.shared.get("/api/library" + q)
        guard stamp == epoch else { return }
        if case .ok(_, let d) = r, var v = ApiClient.decode(LibraryReply.self, d) {
            if v.premium != true { v.courses = [] }
            data = v
        } else {
            failed = true
        }
    }
}

struct LibraryView: View {
    @StateObject private var model = LibraryModel()
    @Environment(\.gardenGo) private var go
    @State private var shelf: String?
    @State private var page = 0

    init(startShelf: String?) { _shelf = State(initialValue: startShelf) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Text("📚 말씀 서재").font(Bq.display(24, relativeTo: .title)).foregroundStyle(Bq.title).accessibilityAddTraits(.isHeader)
                    Spacer()
                    Button("← 정원으로") { go("/garden") }.font(.callout).foregroundStyle(Bq.accentStrong)
                }
                OnboardingHint("library")
                hero
                if let d = model.data {
                    if d.premium == true { shelves(d) } else { locked(d) }
                } else if model.failed {
                    GardenRetry(message: "서재를 불러오지 못했어요.") { Task { await model.load(shelf: shelf) } }
                } else {
                    JesusLoadingView()
                }
            }
            .padding(16)
        }
        .background(Bq.page.ignoresSafeArea())
        .navigationTitle("말씀 서재")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: shelf) { await model.load(shelf: shelf) }
    }

    private var hero: some View {
        Color.clear
            .aspectRatio(16 / 9, contentMode: .fit)
            .overlay(GardenRemoteImage(path: "/kick/library.webp"))
            .overlay(alignment: .bottomLeading) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(model.data?.totalCourses ?? 120)권 · \(model.data?.shelves.count ?? 6)개 서가").font(.body.weight(.bold))
                    Text("한 권을 다 심으면 책등에 표시가 붙어요").font(.body)
                }
                .foregroundColor(.white)
                .padding(.horizontal, 20).padding(.top, 40).padding(.bottom, 16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(LinearGradient(gradient: Gradient(colors: [.clear, .black.opacity(0.45), .black.opacity(0.75)]), startPoint: .top, endPoint: .bottom))
            }
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            .accessibilityElement(children: .combine)
            .accessibilityLabel("창가에 놓인 책장")
    }

    @ViewBuilder private func locked(_ d: LibraryReply) -> some View {
        if d.trial == true {
            Button(bqCopy("지정 말씀 코스 7일 무료 체험")) { go("/library/trial") }.buttonStyle(SecondaryButtonStyle())
        }
        VStack(alignment: .leading, spacing: 6) {
            Text("\(d.shelves.first?.label ?? "") 외 \(max(d.shelves.count - 1, 0))개 서가").font(Bq.display(17, relativeTo: .headline)).foregroundStyle(Bq.title)
            (Text("산상수훈, 사랑장, 믿음장처럼 ") + Text("읽는 순서가 있는 본문").bold() + Text("을 한 권씩 묶어 뒀어요. 퀴즈가 성경 전체에서 한 구절을 뽑아 준다면, 서재는 한 본문을 처음부터 끝까지 지나가게 해줍니다."))
                .font(.body).foregroundColor(Bq.muted)
            VStack(alignment: .leading, spacing: 6) {
                ForEach(d.shelves) { s in
                    (Text("· ") + Text(s.label).bold() + Text(" ") + Text(s.note ?? "").foregroundColor(Bq.muted)).font(.body).foregroundColor(Bq.body)
                }
            }
            .padding(.top, 6)
            Text(bqCopy("말씀 서재는 구독 회원이 이용할 수 있어요.")).font(.body).foregroundStyle(Bq.muted).padding(.top, 6)
            SubscribeCta(from: "library", strong: true).padding(.top, 10)
        }
        .bqCard()
    }

    @ViewBuilder private func shelves(_ d: LibraryReply) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(d.shelves) { s in
                    let on = d.shelf == s.id
                    Button { shelf = s.id; page = 0 } label: {
                        Text(s.label).font(.callout.weight(on ? .bold : .regular))
                            .foregroundColor(on ? Bq.onAccent : Bq.accentStrong)
                            .padding(.horizontal, 14).frame(minHeight: 44)
                            .background(on ? Bq.accent : Bq.softPanel, in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        let info = d.shelves.first { $0.id == d.shelf }
        Text("\(info?.note ?? "") · 이 서가에서 다 심은 책 \(d.courses.filter({ $0.done == true }).count) / \(d.courses.count)권").font(.callout).foregroundStyle(Bq.muted)
        let pages = max(1, (d.courses.count + 9) / 10)
        let pg = min(max(page, 0), pages - 1)
        ForEach(Array(d.courses.dropFirst(pg * 10).prefix(10))) { c in
            Button { go("/library/\(c.id)") } label: { courseRow(c) }.buttonStyle(.plain)
        }
        GardenPager(page: pg, pages: pages, label: "책 보기") { page = $0 }
    }

    private func courseRow(_ c: LibraryCourse) -> some View {
        let total = c.total ?? 0, planted = c.planted ?? 0
        return HStack(spacing: 0) {
            LibraryText.spine(c.id).frame(width: 10)
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(c.title).font(.body.weight(.bold)).foregroundStyle(Bq.title)
                    Spacer()
                    if c.done == true { Text("다 심음").font(.footnote.weight(.semibold)).foregroundStyle(Bq.accentStrong) }
                }
                if let s = c.summary { Text(s).font(.callout).foregroundStyle(Bq.body).multilineTextAlignment(.leading) }
                Text((c.refs ?? []).joined(separator: " · ")).font(.footnote).foregroundStyle(Bq.muted)
                ProgressView(value: Double(planted), total: Double(max(total, 1))).tint(Bq.accent)
                Text("\(planted)/\(total)").font(.footnote).foregroundStyle(Bq.muted)
            }
            .padding(12)
        }
        .frame(minHeight: 96)
        .background(Bq.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

// MARK: - 코스

@MainActor
final class LibraryCourseModel: ObservableObject {
    let id: String
    @Published var data: LibraryCourseReply?
    @Published var failed = false
    @Published var missing = false
    /// 완주 뒤 「다음 코스 →」 — 같은 서가에서 아직 다 심지 않은 다음 책(없으면 서가로)
    @Published var nextCourse: String?

    init(id: String) { self.id = id }

    /// 같은 서가 목록에서 이 책 다음 책 — 덜 심은 책이 먼저, 없으면 그다음 책. 이 책뿐이면 nil(안드로이드 Loop.kt CourseNext.pick)
    static func nextCourse(after id: String, in courses: [LibraryCourse]) -> String? {
        let after: [LibraryCourse]
        if let i = courses.firstIndex(where: { $0.id == id }) { after = Array(courses[(i + 1)...] + courses[..<i]) } else { after = courses }
        let others = after.filter { $0.id != id }
        return (others.first { $0.done != true } ?? others.first)?.id
    }

    /// 코스 → 퀴즈 — 결과 「← 코스로 돌아가기」가 이 코스로 오게 back 을 붙인다(안드로이드 Library.kt LoopReturn.suffix("library", c.id))
    static func quizPath(_ verseId: Int, course: String) -> String { "/?retry=\(verseId)" + LoopReturn.suffix("library", back: course) }

    func loadNext(shelf: String?) async {
        let q = shelf.map { "?shelf=" + GardenNet.enc($0) } ?? ""
        if case .ok(_, let d) = await ApiClient.shared.get("/api/library" + q), let v = ApiClient.decode(LibraryReply.self, d) {
            nextCourse = Self.nextCourse(after: id, in: v.courses)
        }
    }

    func load() async {
        // 읽기 권한은 이 응답이 오기 전까지 모른다 — 지난 본문을 남기지 않는다
        data = nil; failed = false; missing = false
        let r = await GardenNet.get("/api/library/\(GardenNet.enc(id))")
        if let r, r.ok, var v = r.decode(LibraryCourseReply.self) {
            if v.canRead != true { v.verses = []; v.progress = LibraryProgress() }
            data = v
            if v.canRead == true {
                LibraryLastCourse.remember(id: v.course.id, title: v.course.title)
                if v.trialUsage == true { _ = await ApiClient.shared.postJSON("/api/trial/usage", ["courseId": id]) }
            }
        } else {
            failed = true
            missing = r?.status == 404
        }
    }
}

struct LibraryCourseView: View {
    @StateObject private var model: LibraryCourseModel
    @Environment(\.gardenGo) private var go
    @Environment(\.gardenRefresh) private var refresh
    @State private var page = 0
    @State private var openNotes: Set<Int> = []

    init(id: String) { _model = StateObject(wrappedValue: LibraryCourseModel(id: id)) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if let d = model.data {
                    content(d)
                } else if model.missing {
                    Text("없는 코스예요.").font(.body)
                } else if model.failed {
                    GardenRetry(message: "코스를 불러오지 못했어요.") { Task { await model.load() } }
                } else {
                    JesusLoadingView()
                }
            }
            .padding(16)
        }
        .background(Bq.page.ignoresSafeArea())
        .navigationTitle(model.data?.course.title ?? "코스")
        .navigationBarTitleDisplayMode(.inline)
        .task { await model.load() }
        .onChange(of: refresh) { _ in Task { await model.load() } }
    }

    @ViewBuilder private func content(_ d: LibraryCourseReply) -> some View {
        let c = d.course
        if d.canRead != true {
            Text(c.title).font(Bq.display(22, relativeTo: .title2)).foregroundStyle(Bq.title)
            Text(bqCopy("말씀 서재는 베이직 구독에서 열려요.")).font(.body).foregroundStyle(Bq.body)
            SubscribeCta(from: "library", strong: true)
        } else {
            let p = d.progress ?? LibraryProgress()
            let total = p.total ?? 0, planted = p.planted ?? 0
            Button("← \(c.shelfLabel ?? "서재")") { go("/library?shelf=\(c.shelf ?? "")") }.font(.callout).foregroundStyle(Bq.accentStrong)
            Text(c.title).font(Bq.display(24, relativeTo: .title)).foregroundStyle(Bq.title).accessibilityAddTraits(.isHeader)
            if let s = c.summary { Text(s).font(.body).foregroundStyle(Bq.body) }
            Text("\((c.refs ?? []).joined(separator: " · ")) · \(total)구절").font(.callout).foregroundStyle(Bq.muted)
            VStack(alignment: .leading, spacing: 8) {
                ProgressView(value: Double(planted), total: Double(max(total, 1))).tint(Bq.accent)
                Text("\(planted) / \(total)").font(.callout).foregroundStyle(Bq.muted)
                if p.done == true {
                    Text("이 책을 다 심었어요 🌿").font(.body.weight(.bold)).foregroundStyle(Bq.title)
                    // 코스 완주 → 암송 인증·다음 코스(말씀 순환 1-5)
                    Button(LoopCopy.courseDoneCert) { go("/cert") }.buttonStyle(PrimaryButtonStyle())
                        .accessibilityIdentifier("library.done.cert")
                        // 다음 코스를 묻는다 — 단추가 아니라 위 단추에 붙여 둔다(다음 책이 없으면 「다음 코스 →」를 그리지 않는다)
                        .task(id: c.id) { if let shelf = c.shelf, !shelf.isEmpty { await model.loadNext(shelf: shelf) } }
                    // 같은 서가에 다음 책이 있을 때만(안드로이드 Library.kt next?.let)
                    if let next = model.nextCourse {
                        Button(LoopCopy.courseDoneNext) { go("/library/\(next)") }
                            .buttonStyle(SecondaryButtonStyle())
                            .accessibilityIdentifier("library.done.next")
                    }
                } else if let next = p.nextVerseId {
                    Button(planted == 0 ? "이 책 시작하기" : "이어서 풀기") { go(LibraryCourseModel.quizPath(next, course: c.id)) }.buttonStyle(PrimaryButtonStyle())
                }
                Text("퀴즈에서 맞힌 구절이 정원에 심겨요. 심긴 구절이 곧 이 책의 진도예요.").font(.callout).foregroundStyle(Bq.muted)
            }
            .bqCard()
            let pages = max(1, (d.verses.count + 19) / 20)
            let pg = min(max(page, 0), pages - 1)
            ForEach(Array(d.verses.dropFirst(pg * 20).prefix(20))) { v in verseRow(v) }
            GardenPager(page: pg, pages: pages, label: "서재 말씀") { page = $0 }
            CopyrightFooter()
        }
    }

    private func verseRow(_ v: LibraryVerse) -> some View {
        let notes = v.footnotes ?? []
        let open = openNotes.contains(v.id)
        return VStack(alignment: .leading, spacing: 4) {
            if let h = v.heading, !h.isEmpty { Text(h).font(Bq.display(17, relativeTo: .headline)).foregroundStyle(Bq.title) }
            HStack {
                Text((v.planted == true ? "🌱 " : "") + v.reference).font(.body.weight(.bold)).foregroundStyle(Bq.title)
                Spacer()
                Button("풀기") { go(LibraryCourseModel.quizPath(v.id, course: model.id)) }.buttonStyle(SecondaryButtonStyle()).frame(width: 80)
            }
            Text(v.text).font(Bq.display(17.5, relativeTo: .body)).foregroundStyle(Bq.body).lineSpacing(8)
            if !notes.isEmpty {
                Button("각주 \(notes.count)" + (open ? " ▲" : " ▼")) {
                    if open { openNotes.remove(v.id) } else { openNotes.insert(v.id) }
                }
                .font(.callout).foregroundStyle(Bq.accentStrong)
                if open {
                    ForEach(Array(notes.enumerated()), id: \.offset) { _, n in
                        Text("\(n.marker ?? "") \(n.text ?? "")").font(.footnote).foregroundStyle(Bq.muted)
                    }
                }
            }
        }
        .padding(.vertical, 4)
    }
}

// MARK: - 7일 코스 체험

struct TrialCourse: Decodable, Equatable, Identifiable { let id: String; var title: String? = nil; var summary: String? = nil }
struct TrialEnrollment: Decodable, Equatable { var startedAt: String? = nil; var expiresAt: String? = nil; var active: Bool? = nil }
struct TrialStatus: Decodable, Equatable {
    var loginRequired: Bool? = nil
    var expectedActor: String? = nil
    var paid: Bool? = nil
    var available: Bool? = nil
    var durationDays: Int? = nil
    var courses: [TrialCourse]? = nil
    var enrollment: TrialEnrollment? = nil
}

enum TrialText {
    static var loadFailed: String { bqCopy("체험 상태를 불러오지 못했어요.") }
    static var startFailed: String { bqCopy("체험을 시작하지 못했어요. 다시 시도해 주세요.") }
    static let actorChanged = "계정이 바뀌었어요. 현재 계정을 확인한 뒤 다시 시작해 주세요."
    static var limits: String { bqCopy("퀴즈·다시 풀기·암송 인증의 무료 한도는 그대로예요. 다른 서재 코스, 새 AI 해설 생성과 유료 모임 기능은 포함하지 않아요.") }
    static var paid: String { bqCopy("이미 구독 중이에요. 구독 혜택으로 코스를 이용할 수 있어요.") }
    static let notReady = "체험할 코스를 준비 중이에요."
    static func intro(_ days: Int) -> String { "시작한 시각부터 \(days)일 동안 아래 말씀 코스를 읽고 학습해 보세요. 카드 등록과 자동결제는 없어요." }
    /** 웹 toLocaleString("ko-KR",{timeZone:"Asia/Seoul"}) — 「2026. 10. 9. 오후 3:00:00」 */
    static func expiry(_ iso: String) -> String { GardenDate.date(iso).map { GardenDate.format($0, "yyyy. M. d. a h:mm:ss") } ?? iso }
    static func enrolled(_ e: TrialEnrollment) -> String {
        "\(e.active == true ? "체험 중이에요" : "체험이 종료됐어요") · 만료 \(expiry(e.expiresAt ?? "")) (한국 시간). 학습 기록은 계속 남아요."
    }
    /** 코스 열기 링크는 구독 중이거나 체험이 살아 있을 때만 */
    static func canOpen(_ s: TrialStatus) -> Bool { s.paid == true || s.enrollment?.active == true }
}

@MainActor
final class LibraryTrialModel: ObservableObject {
    @Published var data: TrialStatus?
    @Published var error: String?
    @Published var notice: String?
    @Published var busy = false

    private func status() async -> TrialStatus? {
        guard let r = await GardenNet.get("/api/trial/status") else { return nil }
        if r.ok { return r.decode(TrialStatus.self) }
        if r.status == 401 { return TrialStatus(loginRequired: true) }
        if r.status == 404 { return TrialStatus() }
        return nil
    }

    func load() async {
        data = nil; error = nil; notice = nil
        let s = await status()
        data = s
        error = s == nil ? TrialText.loadFailed : nil
    }

    func start() async {
        guard let d = data, let actor = d.expectedActor, !busy, d.paid != true, d.available == true, d.enrollment == nil else { return }
        busy = true; error = nil; notice = nil
        let r = await GardenNet.post("/api/trial/start", ["expectedActor": actor])
        let changed = r?.status == 409 && r?.error?.code == "ACTOR_CHANGED"
        if r?.ok == true || changed {
            let s = await status()
            data = s
            error = s == nil ? TrialText.loadFailed : nil
            notice = changed ? TrialText.actorChanged : nil
        } else {
            error = TrialText.startFailed
        }
        busy = false
    }
}

struct LibraryTrialView: View {
    @StateObject private var model = LibraryTrialModel()
    @Environment(\.gardenGo) private var go

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("7일 말씀 코스 체험").font(Bq.display(24, relativeTo: .title)).foregroundStyle(Bq.body).accessibilityAddTraits(.isHeader)
                if let e = model.error {
                    Text(e).font(.body).foregroundStyle(Bq.body)
                    GardenTextLink(title: "다시 확인") { Task { await model.load() } }
                } else if let d = model.data {
                    if d.loginRequired == true {
                        GardenTextLink(title: "로그인하고 체험 시작하기", strong: true) { go("/login?next=%2Flibrary%2Ftrial") }
                    } else {
                        content(d)
                    }
                } else {
                    Text("체험 상태를 확인하고 있어요.").font(.body).foregroundStyle(Bq.muted)
                }
            }
            // 내용이 짧으면(손님의 로그인 안내 한 줄) 스크롤 영역이 내용 폭으로 줄어 화면 가운데 좁은 띠가 됐다(12-26 캡처 검수) — 폭을 끝까지
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
        }
        .background(Bq.page.ignoresSafeArea())
        .navigationTitle("코스 체험")
        .navigationBarTitleDisplayMode(.inline)
        .task { await model.load() }
    }

    @ViewBuilder private func content(_ d: TrialStatus) -> some View {
        if let n = model.notice { Text(n).font(.body).foregroundStyle(Bq.body) }
        Text(TrialText.intro(d.durationDays ?? 7)).font(.body).foregroundStyle(Bq.body)
        Text(TrialText.limits).font(.body).foregroundStyle(Bq.muted)
        if d.paid == true {
            Text(TrialText.paid).font(.body).foregroundStyle(Bq.body)
        } else if let e = d.enrollment {
            Text(TrialText.enrolled(e)).font(.body).foregroundStyle(Bq.body)
            if e.active != true { SubscribeCta(from: "trial") }
        } else if d.available == true {
            GardenSolidButton(title: model.busy ? "시작하는 중…" : bqCopy("7일 무료 체험 시작"), enabled: !model.busy) { Task { await model.start() } }
        } else {
            Text(TrialText.notReady).font(.body).foregroundStyle(Bq.body)
        }
        ForEach(d.courses ?? []) { c in
            VStack(alignment: .leading, spacing: 4) {
                Text(c.title ?? "").font(.body.weight(.bold)).foregroundStyle(Bq.title).accessibilityAddTraits(.isHeader)
                Text(c.summary ?? "").font(.body).foregroundStyle(Bq.body)
                if TrialText.canOpen(d) { GardenTextLink(title: "코스 열기") { go("/library/\(c.id)") } }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Bq.line, lineWidth: 1))
        }
    }
}
