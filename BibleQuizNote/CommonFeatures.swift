import SwiftUI

/// 서버 기능 스위치(GET /api/features) — 안드로이드 Features(BibleViewModel.kt)와 같은 값.
/// 배포마다 다르고 캐시하지 않는 값이라(app/api/features) 앱이 앞으로 올 때마다 다시 읽되, 30초 안의 중복은 합친다(안드로이드 TTL_FEATURES_MS).
/// **모르는 이름·못 읽은 값은 꺼짐이다** — 안드로이드 기본값이 모두 false 다. 꺼진 기능은 화면에서 숨긴다.
///
/// 다른 화면은 `FeatureFlags.shared.isOn("journey")` 로 묻거나, 뷰에 `.bqFeature("journey")` 를 붙여 숨긴다.
/// 이름은 서버 응답의 키 그대로다: topics, listening, parallel, journey, journal, content, courseTrial,
/// reviewQueue, marks, readingPlan, appAltBilling, playBilling.
@MainActor
final class FeatureFlags: ObservableObject {
    static let shared = FeatureFlags()
    static let ttl: TimeInterval = 30

    @Published private(set) var flags: [String: Bool] = [:]
    /// 한 번이라도 읽었는가 — 읽기 전에는 모든 기능이 꺼진 것으로 본다
    @Published private(set) var loaded = false
    /// 마지막 읽기가 실패했는가(이전 값은 그대로 둔다)
    @Published private(set) var failed = false

    private let api: ApiClient
    private var fetchedAt: Date?
    private var inflight: Task<Void, Never>?

    init(api: ApiClient = .shared) { self.api = api }

    func isOn(_ name: String) -> Bool { flags[name] == true }

    /// 30초 안에 읽은 값이 있으면 건너뛴다. [force] 는 사용자가 다시 시도를 누른 경우.
    func refresh(force: Bool = false) async {
        if !force, let at = fetchedAt, Date().timeIntervalSince(at) < Self.ttl { return }
        if let running = inflight { await running.value; return }
        let task = Task { [api] in
            let result = await api.get("/api/features")
            if case .ok(_, let data) = result, let parsed = FeatureFlags.parse(data) {
                self.flags = parsed
                self.loaded = true
                self.failed = false
                self.fetchedAt = Date()
            } else {
                self.failed = true
            }
        }
        inflight = task
        await task.value
        inflight = nil
    }

    /// 응답의 불리언 값만 받는다. JSON 객체가 아니면 nil(모르는 응답을 켜짐으로 읽지 않는다).
    nonisolated static func parse(_ data: Data) -> [String: Bool]? {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        var out: [String: Bool] = [:]
        for (k, v) in obj {
            // JSONSerialization 은 true/false 를 NSNumber 로 준다 — 숫자 1 을 켜짐으로 읽지 않게 Bool 형만
            if let n = v as? NSNumber, CFGetTypeID(n) == CFBooleanGetTypeID() { out[k] = n.boolValue }
        }
        return out
    }

    /// 시험용 — 네트워크 없이 값을 넣는다
    func setForTesting(_ flags: [String: Bool]) {
        self.flags = flags
        loaded = true
        fetchedAt = Date()
    }
}

/// 서버 스위치가 꺼졌으면 통째로 숨긴다. 처음 보일 때 스위치를 다시 읽는다(30초 안 중복은 건너뜀).
struct FeatureGate: ViewModifier {
    let name: String
    @ObservedObject private var flags = FeatureFlags.shared

    func body(content: Content) -> some View {
        // Group 의 수정자는 자식마다 붙는다 — 꺼져서 자식이 없으면 task 도 돌지 않으므로 늘 있는 빈 칸에 붙인다
        VStack(alignment: .leading, spacing: 0) {
            Color.clear.frame(width: 0, height: 0).task { await flags.refresh() }
            if flags.isOn(name) { content }
        }
    }
}

extension View {
    /// `.bqFeature("journey")` — 서버 스위치 journey 가 켜진 배포에서만 보인다
    func bqFeature(_ name: String) -> some View { modifier(FeatureGate(name: name)) }
}
