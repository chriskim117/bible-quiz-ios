import Foundation
import SwiftUI

// 모임 기능(우리 모임·나눔 게시판·모임 시간·골든벨·초대)이 같이 쓰는 바탕 — 안드로이드 ApiClient.GroupSelection·GroupUi.kt·PollBackoff.kt 이식.

/// 지금 보고 있는 모임(2026-11-26) — 한 사람이 모임을 합쳐 3개까지 가진다. 모임 요청마다 헤더 x-bq-group 으로 싣고,
/// 서버(lib/group-selection)는 그 사람이 실제로 속한 모임일 때만 쓴다(아니면 기본 모임). 값은 선택일 뿐 권한이 아니다.
/// 앱을 다시 열어도 같은 모임이 보이게 기기에 남긴다.
enum GroupSelection {
    static let header = "x-bq-group"
    private static let key = "group.selected"

    static func valid(_ v: String?) -> Bool {
        guard let v, (8...40).contains(v.count) else { return false }
        return v.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber) }
    }

    static var id: String? {
        let v = UserDefaults.standard.string(forKey: key)
        return valid(v) ? v : nil
    }

    static func set(_ value: String?) {
        if valid(value) { UserDefaults.standard.set(value, forKey: key) } else { UserDefaults.standard.removeObject(forKey: key) }
    }
}

/// 모임 요청 — ApiClient.shared 의 요청 모양(Origin·UA·쿠키)을 그대로 쓰고 x-bq-group 헤더만 더한다.
/// ApiClient 의 send 는 비공개라 같은 동작(세션 굽기 → 보내기 → 세 갈래 결과)을 여기서 한 번 더 구현한다.
enum GroupApi {
    private static let session: URLSession = {
        let config = URLSessionConfiguration.default
        config.httpCookieStorage = HTTPCookieStorage.shared
        config.httpShouldSetCookies = true
        config.httpCookieAcceptPolicy = .always
        config.timeoutIntervalForRequest = 20
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: config)
    }()

    static func get(_ path: String) async -> ApiResult { await send(path, method: "GET", body: nil) }
    static func post(_ path: String, _ body: [String: Any] = [:]) async -> ApiResult { await send(path, method: "POST", body: body) }
    static func patch(_ path: String, _ body: [String: Any] = [:]) async -> ApiResult { await send(path, method: "PATCH", body: body) }
    static func delete(_ path: String, _ body: [String: Any] = [:]) async -> ApiResult { await send(path, method: "DELETE", body: body) }

    /// 요청 하나를 만든다(시험이 헤더를 본다)
    static func makeRequest(_ path: String, method: String, body: [String: Any]?, api: ApiClient = .shared, selected: String? = GroupSelection.id) -> URLRequest {
        var req = api.request(path, method: method)
        if let selected { req.setValue(selected, forHTTPHeaderField: GroupSelection.header) }
        if let body {
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try? JSONSerialization.data(withJSONObject: body)
        }
        return req
    }

    static func send(_ path: String, method: String, body: [String: Any]?) async -> ApiResult {
        #if DEBUG
        // 화면 시험 전용 대역(-uiFixture member) — 모임 요청은 ApiClient.get 을 거치지 않아 여기서도 본다(12-30 CI: 회원 모임 화면이 손님 화면으로 찍혔다)
        if method == "GET", let canned = UIFixture.get(path) { return .ok(status: 200, data: canned) }
        #endif
        await ApiClient.shared.ensureSession()
        let req = makeRequest(path, method: method, body: body)
        #if DEBUG
        if let canned = UIFixture.put(path, req) { return .ok(status: 200, data: canned) }
        #endif
        do {
            let (data, response) = try await session.data(for: req)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            if (200..<300).contains(status) { return .ok(status: status, data: data) }
            return .http(status: status, error: try? JSONDecoder().decode(ApiError.self, from: data))
        } catch {
            return .network(message: NetworkMessages.of(error))
        }
    }

    /// 조건부 조회 — `etag` 가 있으면 If-None-Match 로 보낸다. 응답은 no-store 라 URLCache 가 저장하지 않고,
    /// 직접 붙인 조건부 요청의 304 는 URLSession 이 그대로 넘겨준다.
    static func getVersioned(_ path: String, etag: String?) async -> VersionedGet {
        #if DEBUG
        if let canned = UIFixture.get(path) { return .fresh(.ok(status: 200, data: canned), etag: nil) }
        #endif
        await ApiClient.shared.ensureSession()
        var req = makeRequest(path, method: "GET", body: nil)
        if let etag, !etag.isEmpty { req.setValue(etag, forHTTPHeaderField: "If-None-Match") }
        do {
            let (data, response) = try await session.data(for: req)
            let http = response as? HTTPURLResponse
            let status = http?.statusCode ?? 0
            if status == 304 { return .notModified }
            if (200..<300).contains(status) { return .fresh(.ok(status: status, data: data), etag: http?.value(forHTTPHeaderField: "ETag")) }
            return .fresh(.http(status: status, error: try? JSONDecoder().decode(ApiError.self, from: data)), etag: nil)
        } catch {
            return .fresh(.network(message: NetworkMessages.of(error)), etag: nil)
        }
    }

    static func decode<T: Decodable>(_ type: T.Type, _ r: ApiResult) -> T? {
        if case .ok(_, let data) = r { return ApiClient.decode(type, data) }
        return nil
    }

    static func isOk(_ r: ApiResult) -> Bool { if case .ok = r { return true }; return false }
    static func isNetwork(_ r: ApiResult) -> Bool { if case .network = r { return true }; return false }
    static func status(_ r: ApiResult) -> Int? { if case .http(let s, _) = r { return s }; return nil }

    /// 응답 본문의 오류 문구 — 서버 문구를 그대로 쓰고 없으면 대체 문구(웹 messageOf)
    static func message(_ r: ApiResult, _ fallback: String) -> String {
        if case .http(_, let e) = r, let m = e?.error, !m.isEmpty { return m }
        return fallback
    }

    static func code(_ r: ApiResult) -> String? {
        if case .http(_, let e) = r { return e?.code }
        return nil
    }

    static func enc(_ s: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return s.addingPercentEncoding(withAllowedCharacters: allowed) ?? s
    }

    /// 책 목록(목표 장 고르기)
    static func books() async -> [BookPublic] {
        decode([BookPublic].self, await ApiClient.shared.get("/api/books")) ?? []
    }
}

/// 화면이 떠 있는 동안 일정 간격으로 묻는 폴링(골든벨 1.5초·모임 따라가기 3초)의 실패 뒤 간격(안드로이드 PollBackoff, O3-46).
/// 연속 실패마다 두 배로 늘리고 15초에서 멈춘다. 한 번이라도 성공하면 부르는 쪽이 실패 수를 0 으로 돌린다.
enum GroupPollBackoff {
    static let maxMs: Int = 15_000

    static func delayMs(base: Int, failures: Int) -> Int {
        if failures <= 0 { return base }
        var d = base
        for _ in 0..<min(failures, 8) { d = min(d * 2, maxMs) }
        return max(base, d)
    }
}

/// lib/local-date.ts koreanDateLabel — 「2026년 9월 1일」, 「9월 27일」
enum GroupDate {
    private static let kst = TimeZone(identifier: "Asia/Seoul")!

    private static func formatter(_ pattern: String, tz: TimeZone) -> DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: "ko_KR")
        f.calendar = Calendar(identifier: .gregorian)
        f.timeZone = tz
        f.dateFormat = pattern
        return f
    }

    static func instant(_ s: String) -> Date? { GardenDate.date(s) }

    static func label(_ value: String) -> String {
        if value.count == 10, value.range(of: #"^\d{4}-\d{2}-\d{2}$"#, options: .regularExpression) != nil {
            let utc = TimeZone(identifier: "UTC")!
            guard let d = formatter("yyyy-MM-dd", tz: utc).date(from: value) else { return "" }
            return formatter("yyyy년 M월 d일", tz: utc).string(from: d)
        }
        guard let d = instant(value) else { return "" }
        return formatter("yyyy년 M월 d일", tz: kst).string(from: d)
    }

    static func monthDay(_ iso: String) -> String {
        guard let d = instant(iso) else { return "" }
        return formatter("M월 d일", tz: kst).string(from: d)
    }

    /// 「9월 27일 오후 8:05」
    static func monthDayTime(_ iso: String) -> String {
        guard let d = instant(iso) else { return "" }
        return formatter("M월 d일 a h:mm", tz: kst).string(from: d)
    }

    /// 게시판 글·답의 작성 시각 「2026년 12월 10일 14:05」(12-10 사용자, 웹 koreanDateTimeLabel 과 같은 모양)
    static func postTime(_ iso: String?) -> String {
        guard let iso, let d = instant(iso) else { return "" }
        return formatter("yyyy년 M월 d일 HH:mm", tz: kst).string(from: d)
    }

    /// 「오후 08:05」
    static func hhmm(_ iso: String) -> String {
        guard let d = instant(iso) else { return "" }
        return formatter("a hh:mm", tz: kst).string(from: d)
    }

    static func number(_ n: Int) -> String {
        let f = NumberFormatter()
        f.locale = Locale(identifier: "ko_KR")
        f.numberStyle = .decimal
        return f.string(from: NSNumber(value: n)) ?? "\(n)"
    }
}

// MARK: 공용 조각 — 웹 components/Fold·Pager·모임 카드

/// 웹 모임 카드 제목 — serif 16 굵게
struct GroupCardTitle: View {
    let text: String
    var body: some View {
        // 확정안 — 제목 앞 이모지는 색 원 선 아이콘으로(BqEmojiIcon)
        if let sp = BqEmojiIcon.split(text) {
            HStack(spacing: 10) {
                BqIconCircle(systemName: sp.symbol, tone: sp.tone, size: 34)
                Text(sp.text).font(Bq.display(17, relativeTo: .headline)).bold().foregroundStyle(Bq.title)
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
        } else {
            Text(text).font(Bq.display(17, relativeTo: .headline)).bold().foregroundStyle(Bq.title)
                .accessibilityAddTraits(.isHeader)
        }
    }
}

/// 모임 화면의 흰 카드(제목 선택)
struct GroupCard<Content: View>: View {
    var title: String?
    let content: Content
    init(_ title: String? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let title { GroupCardTitle(text: title) }
            content
        }
        .bqCard()
    }
}

/// 연한 바탕의 작은 칸(안드로이드 secondaryContainer Surface)
struct GroupPanel<Content: View>: View {
    var highlighted = false
    let content: Content
    init(highlighted: Bool = false, @ViewBuilder content: () -> Content) {
        self.highlighted = highlighted
        self.content = content()
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 4) { content }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(highlighted ? Bq.line.opacity(0.7) : Bq.softPanel, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

/// 짧은 안내 줄(안드로이드 Note)
struct GroupNote: View {
    let text: String
    var body: some View {
        Text(text).font(.subheadline).foregroundStyle(Bq.body)
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Bq.amberBg, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

/// 웹 components/Fold — 제목과 「접힌 채로도 안에서 무엇이 되는지」 한 줄. 열 때만 내용을 그린다(요청도 그때).
struct GroupFold<Content: View>: View {
    let title: String
    let hint: String?
    @Binding var open: Bool
    /// 모임 게시판 칸(board·news·qt·discussion·prayer)이면 제목 옆에 「(글 수) N」 — 펴면 읽음(GroupBoardBadges)
    var board: String? = nil
    @ViewBuilder var content: () -> Content
    @ObservedObject private var badges = GroupBoardBadges.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button { open.toggle() } label: {
                HStack(alignment: .center, spacing: 12) {
                    // 확정안 — 색 원 아이콘 + 제목/설명 + 숫자 배지 + 꺾쇠
                    let sp = BqEmojiIcon.split(title)
                    if let sp { BqIconCircle(systemName: sp.symbol, tone: sp.tone) }
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(alignment: .center, spacing: 6) {
                            Text(sp?.text ?? title).font(Bq.display(17, relativeTo: .headline)).bold().foregroundStyle(Bq.title)
                                .multilineTextAlignment(.leading)
                            if let board, let count = badges.count(board) {
                                // 새 글이 있을 때만 블러시 — 평소 글 수는 옅은 배지(블러시는 「새것·알림 숫자」 자리에만)
                                BqBadge(text: "\(count)", tone: badges.unread(board) ? .bloom : .plain)
                                if badges.unread(board) { GroupNewBadge() }
                            }
                            GroupBoardPushOff(board: board)
                        }
                        if let hint { Text(hint).font(.subheadline).foregroundStyle(Bq.muted).multilineTextAlignment(.leading) }
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.down").font(.body.weight(.semibold)).foregroundStyle(Bq.muted)
                        .rotationEffect(.degrees(open ? 180 : 0))
                        .accessibilityHidden(true)
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(.isHeader)
            .accessibilityValue(open ? "펼쳐짐" : "접힘")
            if open {
                VStack(alignment: .leading, spacing: 8) { content() }
            }
        }
        .bqCard()
        // 편 채로 새 글이 들어와도 바로 읽음으로 — 웹 BoardFold 와 같다
        .onChange(of: open) { o in if o, let board { badges.markRead(board) } }
        .onChange(of: board.map { badges.unread($0) } ?? false) { u in if u, open, let board { badges.markRead(board) } }
    }
}

/// 상태를 스스로 갖는 접힘
struct GroupOwnFold<Content: View>: View {
    let title: String
    let hint: String?
    var startOpen = false
    @ViewBuilder var content: () -> Content
    @State private var open: Bool?

    var body: some View {
        GroupFold(title: title, hint: hint, open: Binding(get: { open ?? startOpen }, set: { open = $0 }), content: content)
    }
}

/// 웹 components/Pager — 한 쪽뿐이면 그리지 않는다
struct GroupPager: View {
    let page: Int
    let pageCount: Int
    let label: String
    var total: Int?
    var unit = ""
    let onPage: (Int) -> Void

    var body: some View {
        if pageCount > 1 {
            HStack(spacing: 12) {
                Button("‹ 이전") { onPage(page - 1) }.disabled(page <= 0)
                Spacer()
                // 안드로이드 GroupPager → BqPager 와 같은 글자 「n / m쪽  · 전체 N」(2026-12-19)
                Text(GardenPager.text(page: page, pages: pageCount, total: total, unit: unit))
                    .font(.subheadline).foregroundStyle(Bq.muted)
                Spacer()
                Button("다음 ›") { onPage(page + 1) }.disabled(page >= pageCount - 1)
            }
            .font(.callout.weight(.semibold))
            .foregroundStyle(Bq.accentStrong)
            .frame(minHeight: 44)
            .accessibilityElement(children: .contain)
            .accessibilityLabel("\(label) 쪽 넘기기")
        }
    }
}

/// 알약 모양 고르기 단추(모임 탭·게시판 탭)
struct GroupPill: View {
    let label: String
    let on: Bool
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Text(label).font(.callout.weight(on ? .bold : .regular))
                .foregroundStyle(on ? Bq.onAccent : Bq.accentStrong)
                .padding(.horizontal, 14).frame(minHeight: 44)
                .background(on ? Bq.accent : Bq.softPanel, in: Capsule())
                .overlay(Capsule().stroke(Bq.line, lineWidth: on ? 0 : 1))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? [.isSelected] : [])
    }
}

/// 밑줄 글자 단추
struct GroupLink: View {
    let label: String
    var color: Color = Bq.accentStrong
    let action: () -> Void
    init(_ label: String, color: Color = Bq.accentStrong, action: @escaping () -> Void) {
        self.label = label
        self.color = color
        self.action = action
    }
    var body: some View {
        Button(action: action) { Text(label).font(.callout).underline().foregroundStyle(color).frame(minHeight: 44) }
            .buttonStyle(.plain)
    }
}

/// 공유 시트(초대 링크·골든벨 코드)
struct GroupShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }
    func updateUIViewController(_ vc: UIActivityViewController, context: Context) {}
}

struct GroupShareItem: Identifiable {
    let id = UUID()
    let items: [Any]
}

extension View {
    /// 글자 수 한도(서버 한도와 같게) — 넘치면 잘라 둔다
    func groupLimit(_ text: Binding<String>, _ max: Int) -> some View {
        onChange(of: text.wrappedValue) { v in
            if v.count > max { text.wrappedValue = String(v.prefix(max)) }
        }
    }
}

// MARK: 모임 탭 안의 이동 — 모임 탭은 자기 NavigationStack 하나를 갖고, 아래 화면은 이 길로 쌓는다

enum GroupRoute: Hashable {
    case meeting
    case goldenbell(code: String?)
    case chapter(bookId: Int, chapter: Int)
    /// 그 구절로 퀴즈 한 문제(오답 다시 풀기와 같은 입구)
    /// from: 들어온 곳(relay·weekly-plan) — 결과 맨 위 돌아가기(말씀 순환 1-1)
    case quiz(verseId: Int, recite: Bool = false, from: String? = nil)
    /// 이번 주 목표 장에서 퀴즈(안드로이드 Group.kt 「목표 장에서 풀어 물주기」 → /?goalBook=&goalChapter=)
    case goalQuiz(bookId: Int, chapter: Int)
    case join(code: String)
    case gift(code: String, ref: String?)
}

private struct GroupPushKey: EnvironmentKey {
    static let defaultValue: (GroupRoute) -> Void = { _ in }
}

private struct GroupGoKey: EnvironmentKey {
    /// 모임 탭 밖(퀴즈 탭·설정 탭·초장·랭킹)으로 가는 길 — 리드가 탭 구조에서 연결한다. 없으면 그 단추를 그리지 않는다.
    static let defaultValue: ((String) -> Void)? = nil
}

extension EnvironmentValues {
    var groupPush: (GroupRoute) -> Void {
        get { self[GroupPushKey.self] }
        set { self[GroupPushKey.self] = newValue }
    }
    var groupGo: ((String) -> Void)? {
        get { self[GroupGoKey.self] }
        set { self[GroupGoKey.self] = newValue }
    }
}
