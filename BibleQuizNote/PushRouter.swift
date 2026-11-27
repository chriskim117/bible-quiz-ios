import Foundation

/// 알림을 눌렀을 때 열 앱 경로를 화면 쪽(탭 구조)에 알린다. 안드로이드 PushService 의 EXTRA_URL 과 같은 자리.
/// 화면은 `pendingPath` 를 지켜보다 열고 나서 `consume()` 으로 비운다 — 같은 알림으로 두 번 이동하지 않게.
@MainActor
final class PushRouter: ObservableObject {
    static let shared = PushRouter()

    @Published var pendingPath: String?

    /// 서버 payload 의 url(앱 경로). 앱 밖 주소·이상한 모양이면 홈("/")으로 — 안드로이드 isInternalPath 와 같은 기준.
    func open(url raw: String?) {
        pendingPath = PushPath.internalPath(raw) ?? "/"
    }

    /// 화면이 이동을 마쳤으면 비운다. 돌려주는 값은 비우기 전 경로.
    @discardableResult
    func consume() -> String? {
        defer { pendingPath = nil }
        return pendingPath
    }
}

/// 순수 판정(시험용) — 메인 액터 밖에서도 부른다.
enum PushPath {
    /// 앱 호스트 안 경로만 통과시킨다: "/"로 시작, "//" 아님, 역슬래시·제어 문자 없음, 스킴·호스트 없음.
    static func internalPath(_ raw: String?) -> String? {
        guard let path = raw, path.hasPrefix("/"), !path.hasPrefix("//"), !path.contains("\\") else { return nil }
        if path.unicodeScalars.contains(where: { $0.value < 32 || $0.value == 127 }) { return nil }
        guard let c = URLComponents(string: path), c.scheme == nil, c.host == nil else { return nil }
        return path
    }

    /// 알림 userInfo 에서 url 을 찾는다 — 서버는 맨 위 "url" 에 싣는다(FCM data.url 과 같은 이름).
    static func url(from userInfo: [AnyHashable: Any]) -> String? {
        if let u = userInfo["url"] as? String { return u }
        if let data = userInfo["data"] as? [String: Any], let u = data["url"] as? String { return u }
        return nil
    }
}

/// APNs 기기 토큰 → 소문자 16진. 서버 주소는 "apns:<hex>".
enum PushToken {
    static let endpointPrefix = "apns:"

    static func hex(_ data: Data) -> String {
        data.map { String(format: "%02x", $0) }.joined()
    }

    static func endpoint(_ hex: String) -> String { endpointPrefix + hex }
}
