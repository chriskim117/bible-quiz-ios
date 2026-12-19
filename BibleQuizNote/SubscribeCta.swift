import StoreKit
import SwiftUI

// 유료 기능 자리의 「구독하기」 — 안드로이드 SubscribeCta.kt(SubscribeCopy.LABEL·BUSY)를 옮겼다.
// 누르면 앱 안 StoreKit 구독 화면(SubscriptionView = 설정 › 내 이용권)을 시트로 연다. 웹·바깥 결제로 보내지 않는다.
// 서버 /api/features 의 appleIap 이 꺼졌거나 App Store 상품을 못 받으면 단추 자리에 안내 글(SubscribeGate.webGuide)만 둔다 —
// 안드로이드 SubscribeWebGuide 와 같은 글자·같은 자리(2026-12-19 사용자 결정: 안드와 같게). 누를 수 없고 주소를 열지 않는다.
// 판정은 StoreCheckout.load 와 같은 StoreApi.appleIapEnabled() + Product.products(for: StoreProducts.all) 다.

enum SubscribeGate {
    /// 앱 결제가 꺼졌을 때 단추 자리의 글 — 안드로이드 SubscribeCopy.WEB_GUIDE 와 글자까지 같다(어디서 사는지·주소는 적지 않는다)
    static let webGuide = "구독 회원 기능이에요. 이용권이 있는 계정으로 로그인하면 이 앱에서도 바로 열려요."
    /// 안내 글의 시험 표지 — 안드로이드 SubscribeCopy.WEB_TAG 자리
    static let webGuideIdentifier = "subscribe-web-guide"

    /// 단추 자리에 무엇을 그리나 — 아직 한 번도 묻지 않았으면 아무것도(깜빡임 없이), 물었는데 못 팔면 안내 글
    enum Slot: Equatable { case nothing, button, guide }
    static func slot(checked: Bool, available: Bool) -> Slot {
        if available { return .button }
        return checked ? .guide : .nothing
    }

    /// 단추를 보일까 — 서버 스위치가 켜졌고 App Store 상품을 하나라도 받았을 때만
    static func visible(iapOn: Bool, productCount: Int) -> Bool { iapOn && productCount > 0 }

    /// 막힌 자리 이름 — 안드로이드 SubscribeCopy.FROM(웹 /premium 의 ?from=)과 같은 모양만 받는다. 모르는 모양이면 nil
    static func from(_ raw: String?) -> String? {
        guard let raw, raw.range(of: #"^[a-z][a-z_-]{0,29}$"#, options: .regularExpression) != nil else { return nil }
        return raw
    }

    /// 단추의 시험 표지 — 안드로이드 SubscribeCopy.TAG(subscribe-cta) + 자리 이름
    static func identifier(_ from: String?) -> String { Self.from(from).map { "subscribe-cta.\($0)" } ?? "subscribe-cta" }

    /// 다시 물어볼 간격 — 화면마다 서버·App Store 를 두드리지 않게 마지막 값을 잠시 쓴다
    static let ttl: TimeInterval = 10 * 60

    static func stale(checkedAt: Date?, now: Date = Date()) -> Bool {
        guard let checkedAt else { return true }
        return now.timeIntervalSince(checkedAt) >= ttl
    }
}

/// 단추를 보일지 — 앱 전체가 한 값을 나눠 쓴다. 한 번도 못 읽었으면 숨긴다(못 팔면 권하지 않는다).
@MainActor
final class SubscribeAvailability: ObservableObject {
    static let shared = SubscribeAvailability()

    @Published private(set) var available = false
    /// 한 번이라도 물어 답을 받았는가 — 묻기 전에는 단추도 안내 글도 그리지 않는다
    @Published private(set) var checked = false
    private var checkedAt: Date?
    private var running = false

    /// 앱이 앞으로 올 때·구독 화면을 닫을 때 부른다. force 면 간격과 상관없이 다시 묻는다.
    func refresh(force: Bool = false) async {
        guard !running, force || SubscribeGate.stale(checkedAt: checkedAt) else { return }
        running = true
        defer { running = false }
        let iap = await StoreApi.appleIapEnabled()
        var count = 0
        if iap, let products = try? await Product.products(for: StoreProducts.all) { count = products.count }
        available = SubscribeGate.visible(iapOn: iap, productCount: count)
        checked = true
        checkedAt = Date()
    }
}

/// 「구독하기」 단추 — 유료 기능을 알리는 문장 바로 아래에 둔다.
/// [from] 은 막힌 자리 이름(안드로이드 SubscribeCta 의 from 과 같은 값), [strong] 은 그 자리의 주 행동일 때(막힌 화면 전체가 구독 안내일 때), [wide] 는 폭을 채운다.
struct SubscribeCta: View {
    let from: String?
    let label: String
    let strong: Bool
    let wide: Bool
    /// 구독 화면을 닫은 뒤 — 부른 화면이 잠금 상태를 다시 읽을 때
    let onClose: (() -> Void)?

    @ObservedObject private var gate = SubscribeAvailability.shared
    @State private var showing = false

    init(from: String? = nil, label: String = StoreCopy.label, strong: Bool = false, wide: Bool = false, onClose: (() -> Void)? = nil) {
        self.from = from
        self.label = label
        self.strong = strong
        self.wide = wide
        self.onClose = onClose
    }

    var body: some View {
        switch SubscribeGate.slot(checked: gate.checked, available: gate.available) {
        case .nothing:
            EmptyView()
        case .guide:
            SubscribeWebGuide()
        case .button:
            Group {
                if strong {
                    Button(label) { showing = true }.buttonStyle(PrimaryButtonStyle())
                } else {
                    Button(label) { showing = true }.buttonStyle(SecondaryButtonStyle())
                }
            }
            .frame(maxWidth: wide ? .infinity : 280)
            .accessibilityIdentifier(SubscribeGate.identifier(from))
            .sheet(isPresented: $showing, onDismiss: {
                onClose?()
                Task { await gate.refresh(force: true) }
            }) {
                NavigationStack {
                    SubscriptionView()
                        .commonDestinations()
                        .toolbar { ToolbarItem(placement: .cancellationAction) { Button("닫기") { showing = false } } }
                }
            }
        }
    }
}

/// 앱 결제가 꺼졌을 때의 구독 안내 — **글뿐이다**(안드로이드 SubscribeWebGuide). 단추·링크·웹뷰로 바꾸지 않는다
struct SubscribeWebGuide: View {
    var body: some View {
        Text(SubscribeGate.webGuide).font(.body).foregroundStyle(Bq.body)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier(SubscribeGate.webGuideIdentifier)
    }
}
