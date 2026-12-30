import SwiftUI

// 오늘의 퀴즈 알림 시각·알림 종류 — 안드로이드 nativeui/SettingsScreen.kt 의 DailyQuizController·NotifyKindsController·
// DailyQuizSetting·NotifyKindsSetting 을 옮겼다. 같은 서버 API·같은 문장·같은 규칙.
// 서버 계약:
//  - GET  /api/notify/daily-quiz → {enabled, hour, minute, pushReady}  (세션이 없으면 {false, 8, 0, false})
//    PUT  /api/notify/daily-quiz  {enabled, hour 0…23, minute ∈ {0,15,30,45}} → {ok, enabled, hour, minute, pushReady}  (그 밖의 값은 400)
//  - GET  /api/notify/kinds → {reviewReminder, groupNews}  (행이 없으면 둘 다 true)
//    PUT  /api/notify/kinds  {reviewReminder, groupNews} → {ok, reviewReminder, groupNews}
//    2026-12-24: 「모임 새 글」 groupPost 가 더해졌다. 옛 서버는 주지 않는다 — 없으면 행을 숨기고 PUT 에도 싣지 않는다(서버는 선택 필드로 받는다).
// 설정은 세션(계정 데이터 세션) 단위라 계정을 따라다닌다. 푸시 구독이 없으면 시각을 정해도 보낼 수단이 없어 pushReady 로 안내한다.

/// GET·PUT /api/notify/daily-quiz 응답. 빠진 필드는 서버 기본값(꺼짐·오전 8시 00분), 모르는 필드는 무시한다.
struct DailyQuiz: Decodable, Equatable {
    var enabled = false
    var hour = 8
    var minute = 0
    var pushReady = false

    enum CodingKeys: String, CodingKey { case enabled, hour, minute, pushReady }
    init(enabled: Bool = false, hour: Int = 8, minute: Int = 0, pushReady: Bool = false) {
        self.enabled = enabled; self.hour = hour; self.minute = minute; self.pushReady = pushReady
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? false
        hour = try c.decodeIfPresent(Int.self, forKey: .hour) ?? 8
        minute = try c.decodeIfPresent(Int.self, forKey: .minute) ?? 0
        pushReady = try c.decodeIfPresent(Bool.self, forKey: .pushReady) ?? false
    }

    /// PUT 본문 — pushReady 는 서버가 정하는 값이라 보내지 않는다.
    var body: [String: Any] { ["enabled": enabled, "hour": hour, "minute": minute] }
}

/// 시각 규칙 — 서버 BodySchema 와 같다(발송 크론이 15분 간격이라 그 단위로만 받는다).
enum DailyQuizTime {
    static let hours = Array(0...23)
    static let minutes = [0, 15, 30, 45]

    static func isValid(hour: Int, minute: Int) -> Bool { hours.contains(hour) && minutes.contains(minute) }

    /// 「오전 8시 00분」 — 안드로이드 DailyQuizController.label 과 같다(0시는 「오전 12시」, 12시는 「오후 12시」).
    static func label(hour: Int, minute: Int) -> String {
        "\(hourLabel(hour)) \(String(format: "%02d", minute))분"
    }

    /// 시 고르기 칸 — label 에서 분을 뗀 것(안드로이드 substringBeforeLast(" ")).
    static func hourLabel(_ hour: Int) -> String {
        "\(hour < 12 ? "오전" : "오후") \(hour % 12 == 0 ? 12 : hour % 12)시"
    }

    static func minuteLabel(_ minute: Int) -> String { "\(String(format: "%02d", minute))분" }
}

/// GET·PUT /api/notify/kinds 응답. 행이 없을 때처럼 빠진 필드는 켜짐이다.
struct NotifyKinds: Decodable, Equatable {
    var reviewReminder = true
    var groupNews = true
    /// 모임 새 글(12-24) — 서버가 주지 않으면 nil(행을 숨긴다). 다른 둘과 달리 기본값으로 채우지 않는다
    var groupPost: Bool? = nil

    enum CodingKeys: String, CodingKey { case reviewReminder, groupNews, groupPost }
    init(reviewReminder: Bool = true, groupNews: Bool = true, groupPost: Bool? = nil) {
        self.reviewReminder = reviewReminder; self.groupNews = groupNews; self.groupPost = groupPost
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        reviewReminder = try c.decodeIfPresent(Bool.self, forKey: .reviewReminder) ?? true
        groupNews = try c.decodeIfPresent(Bool.self, forKey: .groupNews) ?? true
        groupPost = try c.decodeIfPresent(Bool.self, forKey: .groupPost)
    }

    /// PUT 본문 — groupPost 는 서버에서 받은 경우에만 싣는다(옛 서버에 모르는 값을 보내지 않는다)
    var body: [String: Any] {
        var b: [String: Any] = ["reviewReminder": reviewReminder, "groupNews": groupNews]
        if let groupPost { b["groupPost"] = groupPost }
        return b
    }
}

/// 화면 문장 — 안드로이드 SettingsScreen.kt 와 같은 말. 알림 종류 제목·설명은 lib/notify-kinds-copy.ts(웹·안드로이드)와 같다.
enum NotifyCopy {
    static let reviewTitle = "정원 소식"
    static let reviewBody = "물 줄 말씀 알림, 주간 정원 브리핑, 새벽 물주기 연속 지키기, 큰 절기 시작"
    static let groupTitle = "모임·친구 소식"
    static let groupBody = "암송 부탁, 내 암송을 들어줌, 모임·골든벨 시작, 초장 소식"
    static let groupPostTitle = "모임 새 글"
    static let groupPostBody = "내가 속한 모임 게시판의 새 글과 내 글에 달린 답을 알려 드려요. 모임마다 게시판별로 고를 수 있어요."

    static let saveFailed = "저장하지 못했어요. 기존 설정을 유지했으니 다시 시도해 주세요."
    static let dailyTitle = "오늘의 퀴즈 받기"
    static let dailyDetail = "한국 시간 기준, 정한 시각에 랜덤 말씀 퀴즈를 하루 한 번 알려드려요"
    static let dailyHelp = "15분 단위로 선택할 수 있어요. 앱 알림을 누르면 해당 말씀 퀴즈가 열려요. 이미 오늘 발송했다면 시간을 바꿔도 다음 날부터 받아요. 기기·네트워크 상황에 따라 도착이 늦거나 누락될 수 있어요."
    static var notReady: String { bqCopy("아직 알림이 켜져 있지 않아 시각을 정해도 받을 수 없어요. 위 “알림”에서 먼저 허용해 주세요.") }

    static func dailySaved(_ saved: DailyQuiz) -> String {
        saved.enabled ? "받을 시간을 저장했어요." : "오늘의 퀴즈를 받지 않도록 저장했어요."
    }

    static func dailyStatus(enabled: Bool, saving: Bool) -> String {
        (enabled ? "매일 받기" : "받지 않기") + (saving ? " · 저장 중…" : "")
    }

    static func kindSaved(_ title: String, on: Bool) -> String {
        "\(title)을 \(on ? "받도록" : "받지 않도록") 저장했어요."
    }
}

/// 서버 통로 — 시험에서 가짜로 바꾼다.
struct NotifyClient {
    var get: (String) async -> ApiResult
    var put: (String, [String: Any]) async -> ApiResult

    static let live = NotifyClient(
        get: { await ApiClient.shared.get($0) },
        put: { await ApiClient.shared.putJSON($0, $1) }
    )
}

struct DailyUi: Equatable {
    var value: DailyQuiz?
    var failed = false
    var saving = false
    var notice: String?
}

/// 오늘의 퀴즈 — 값을 바꾸면 바로 저장(PUT)하고, 실패하면 이전 값으로 되돌린다.
@MainActor
final class DailyQuizController: ObservableObject {
    static let path = "/api/notify/daily-quiz"
    @Published private(set) var ui = DailyUi()
    private let client: NotifyClient
    private var revision = 0

    init(client: NotifyClient = .live) { self.client = client }

    func load() async {
        if ui.saving { return }
        revision += 1
        let request = revision
        ui.failed = false
        var v: DailyQuiz?
        if case .ok(_, let data) = await client.get(Self.path) { v = ApiClient.decode(DailyQuiz.self, data) }
        if request == revision { ui.value = v; ui.failed = v == nil }
    }

    func save(_ next: DailyQuiz) async {
        if ui.saving { return }
        guard let prev = ui.value else { return }
        // 서버가 받지 않는 시각은 보내지 않는다(고르기 칸은 이 값만 내지만, 이상한 GET 응답을 그대로 되돌려 보내지 않게)
        guard DailyQuizTime.isValid(hour: next.hour, minute: next.minute) else { return }
        revision += 1
        ui.value = next; ui.saving = true; ui.notice = nil; ui.failed = false
        var saved: DailyQuiz?
        if case .ok(_, let data) = await client.put(Self.path, next.body) { saved = ApiClient.decode(DailyQuiz.self, data) }
        if let saved {
            ui.value = saved; ui.notice = NotifyCopy.dailySaved(saved)
        } else {
            ui.value = prev; ui.notice = NotifyCopy.saveFailed
        }
        ui.saving = false
    }
}

struct NotifyKindsUi: Equatable {
    var value: NotifyKinds?
    var failed = false
    var saving = false
    var notice: String?
}

/// 알림 종류 — 바로 저장(PUT), 실패하면 이전 값으로 되돌린다.
@MainActor
final class NotifyKindsController: ObservableObject {
    static let path = "/api/notify/kinds"
    @Published private(set) var ui = NotifyKindsUi()
    private let client: NotifyClient

    init(client: NotifyClient = .live) { self.client = client }

    func load() async {
        if ui.saving { return }
        ui.failed = false
        var v: NotifyKinds?
        if case .ok(_, let data) = await client.get(Self.path) { v = ApiClient.decode(NotifyKinds.self, data) }
        // 읽는 사이 저장이 시작됐으면 저장 결과를 덮지 않는다
        if ui.saving { return }
        ui.value = v; ui.failed = v == nil
    }

    func save(_ next: NotifyKinds, changedTitle: String, on: Bool) async {
        if ui.saving { return }
        guard let prev = ui.value else { return }
        ui.value = next; ui.saving = true; ui.notice = nil
        var saved: NotifyKinds?
        if case .ok(_, let data) = await client.put(Self.path, next.body) { saved = ApiClient.decode(NotifyKinds.self, data) }
        if var kept = saved {
            // 저장 응답에 groupPost 가 빠져도 받은 적이 있으면 행을 지우지 않는다
            if kept.groupPost == nil { kept.groupPost = next.groupPost }
            ui.value = kept; ui.notice = NotifyCopy.kindSaved(changedTitle, on: on)
        } else {
            ui.value = prev; ui.notice = NotifyCopy.saveFailed
        }
        ui.saving = false
    }
}

/// 설정 › 알림 화면의 「오늘의 퀴즈」 — 안드로이드 DailyQuizSetting.
struct DailyQuizSettingView: View {
    @ObservedObject var c: DailyQuizController

    var body: some View {
        let s = c.ui
        if s.failed && s.value == nil {
            Text("설정을 불러오지 못했어요. 다시 시도해 주세요.").foregroundStyle(Bq.muted)
            Button("다시 시도") { Task { await c.load() } }
                .buttonStyle(SecondaryButtonStyle())
        } else if let v = s.value {
            Toggle(isOn: Binding(get: { v.enabled }, set: { on in var n = v; n.enabled = on; Task { await c.save(n) } })) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(NotifyCopy.dailyTitle).foregroundStyle(Bq.body)
                    Text(NotifyCopy.dailyDetail).font(.footnote).foregroundStyle(Bq.muted)
                }
            }
            .tint(Bq.accent)
            .disabled(s.saving)
            .accessibilityIdentifier("notify.daily.enabled")
            Text(NotifyCopy.dailyStatus(enabled: v.enabled, saving: s.saving)).foregroundStyle(Bq.muted)
            if v.enabled {
                Text("\(DailyQuizTime.label(hour: v.hour, minute: v.minute))에 받기").fontWeight(.medium).foregroundStyle(Bq.body)
                HStack(spacing: 8) {
                    Picker("시", selection: Binding(get: { v.hour }, set: { h in var n = v; n.hour = h; Task { await c.save(n) } })) {
                        ForEach(DailyQuizTime.hours, id: \.self) { Text(DailyQuizTime.hourLabel($0)).tag($0) }
                    }
                    .accessibilityIdentifier("notify.daily.hour")
                    Picker("분", selection: Binding(get: { v.minute }, set: { m in var n = v; n.minute = m; Task { await c.save(n) } })) {
                        ForEach(DailyQuizTime.minutes, id: \.self) { Text(DailyQuizTime.minuteLabel($0)).tag($0) }
                    }
                    .accessibilityIdentifier("notify.daily.minute")
                }
                .pickerStyle(.menu)
                .disabled(s.saving)
                Text(NotifyCopy.dailyHelp).font(.footnote).foregroundStyle(Bq.muted)
                if !v.pushReady {
                    Text(NotifyCopy.notReady).foregroundStyle(Bq.amberFg)
                }
            }
            if let notice = s.notice { Text(notice).foregroundStyle(Bq.muted) }
        } else {
            Text("알림 설정을 불러오는 중…").foregroundStyle(Bq.muted)
        }
    }
}

/// 설정 › 알림 화면의 「알림 종류」 — 안드로이드 NotifyKindsSetting.
struct NotifyKindsSettingView: View {
    @ObservedObject var c: NotifyKindsController

    var body: some View {
        let s = c.ui
        if s.failed && s.value == nil {
            Text("알림 종류를 불러오지 못했어요.").foregroundStyle(Bq.muted)
            Button("다시 시도") { Task { await c.load() } }
        } else if let v = s.value {
            row(NotifyCopy.reviewTitle, NotifyCopy.reviewBody, v.reviewReminder, saving: s.saving, id: "notify.kinds.review") { on in
                var n = v; n.reviewReminder = on
                Task { await c.save(n, changedTitle: NotifyCopy.reviewTitle, on: on) }
            }
            row(NotifyCopy.groupTitle, NotifyCopy.groupBody, v.groupNews, saving: s.saving, id: "notify.kinds.group") { on in
                var n = v; n.groupNews = on
                Task { await c.save(n, changedTitle: NotifyCopy.groupTitle, on: on) }
            }
            if let post = v.groupPost {
                row(NotifyCopy.groupPostTitle, NotifyCopy.groupPostBody, post, saving: s.saving, id: "notify.kinds.groupPost") { on in
                    var n = v; n.groupPost = on
                    Task { await c.save(n, changedTitle: NotifyCopy.groupPostTitle, on: on) }
                }
            }
            if let notice = s.notice { Text(notice).foregroundStyle(Bq.muted) }
        } else {
            Text("알림 종류를 불러오는 중…").foregroundStyle(Bq.muted)
        }
    }

    private func row(_ title: String, _ detail: String, _ on: Bool, saving: Bool, id: String, set: @escaping (Bool) -> Void) -> some View {
        Toggle(isOn: Binding(get: { on }, set: set)) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).foregroundStyle(Bq.body)
                Text(detail).font(.footnote).foregroundStyle(Bq.muted)
            }
        }
        .tint(Bq.accent)
        .disabled(saving)
        .accessibilityIdentifier(id)
    }
}
