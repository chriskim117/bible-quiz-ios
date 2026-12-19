import SwiftUI

/// 안드로이드 BqTokens·BqPalette 와 같은 색. 웹은 본문(stone-800)과 제목(sage-900)을 다른 색으로 칠하고
/// 설명·캡션은 muted 로 칠한다 — 한 색으로 몰면 화면 위계가 납작해진다.
enum Bq {
    static func rgb(_ hex: UInt32) -> Color {
        Color(red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }

    static func dynamic(light: UInt32, dark: UInt32) -> Color {
        Color(UIColor { trait in
            let hex = trait.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
        })
    }

    static let page = dynamic(light: 0xF4F6EF, dark: 0x171B15)
    static let card = dynamic(light: 0xFFFFFF, dark: 0x1C1917)
    static let softPanel = dynamic(light: 0xF2F6EE, dark: 0x292524)
    static let title = dynamic(light: 0x2C3627, dark: 0xF2F6EE)
    static let body = dynamic(light: 0x292524, dark: 0xF5F5F4)
    static let muted = dynamic(light: 0x55704D, dark: 0xA9BBA0)
    static let accent = dynamic(light: 0x4F6A49, dark: 0xA9BBA0)
    static let accentStrong = dynamic(light: 0x47603F, dark: 0xCFDCC7)
    /// 주 버튼 글자 — 다크 모드의 버튼 바탕(sage-300)은 밝아 흰 글자가 안 읽힌다(2026-11-27 시뮬레이터 캡처)
    static let onAccent = dynamic(light: 0xFFFFFF, dark: 0x1C2618)
    static let line = dynamic(light: 0xCFDCC7, dark: 0x44403C)
    static let amberBg = dynamic(light: 0xFFFBEB, dark: 0x461901)
    static let amberFg = dynamic(light: 0x78350F, dark: 0xFDE68A)
    static let good = dynamic(light: 0x47603F, dark: 0xCFDCC7)
    static let bad = dynamic(light: 0xB42318, dark: 0xFDA29B)

    /// 제목 글꼴(고운돋움). 글자 크기 설정을 따라 커진다.
    static func display(_ size: CGFloat, relativeTo style: Font.TextStyle = .title) -> Font {
        .custom("GowunDodum-Regular", size: size, relativeTo: style)
    }
}

/// 성경 본문 글자 크기(설정 탭) — 안드로이드 SettingsScreen 과 같은 세 칸(보통·크게·아주 크게). 읽는 본문 기준 16pt 역할표와 같다.
/// 「작게」는 2026-12-09 에 뺐다 — 이미 「작게」로 저장한 사람은 「보통」으로 읽는다(resolve·migrate).
enum TextScale: String, CaseIterable, Identifiable {
    case normal, large, xlarge
    static let storageKey = "textScale"
    var id: String { rawValue }
    var label: String {
        switch self { case .normal: "보통"; case .large: "크게"; case .xlarge: "아주 크게" }
    }
    var bodySize: CGFloat {
        switch self { case .normal: 17; case .large: 19; case .xlarge: 22 }
    }
    /// 저장값 → 글자 크기. 모르는 값(옛 「small」 포함)은 보통
    static func resolve(_ raw: String?) -> TextScale { raw.flatMap(TextScale.init(rawValue:)) ?? .normal }
    /// 옛 저장값(small 등 지금 없는 값)을 「보통」으로 고쳐 쓴다 — 설정의 세 칸 중 하나가 늘 골라져 있게. 앱을 켤 때 한 번
    static func migrate(_ defaults: UserDefaults = .standard) {
        guard let raw = defaults.string(forKey: storageKey), TextScale(rawValue: raw) == nil else { return }
        defaults.set(TextScale.normal.rawValue, forKey: storageKey)
    }
}

struct CardStyle: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Bq.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Bq.line.opacity(0.6), lineWidth: 1))
    }
}

extension View {
    func bqCard() -> some View { modifier(CardStyle()) }
}

struct PrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(Bq.onAccent)
            .frame(maxWidth: .infinity, minHeight: 50)
            .background(Bq.accent.opacity(isEnabled ? (configuration.isPressed ? 0.8 : 1) : 0.4),
                        in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

struct SecondaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(Bq.accentStrong)
            .frame(maxWidth: .infinity, minHeight: 50)
            .background(Bq.softPanel.opacity(configuration.isPressed ? 0.7 : 1), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Bq.line, lineWidth: 1))
    }
}

/// 어절을 왼쪽부터 채우고 넘치면 다음 줄로 — 퀴즈 본문처럼 한 어절 안에서는 끊지 않는다(웹 break-keep).
struct FlowLayout: Layout {
    var spacing: CGFloat = 6
    var lineSpacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, lineHeight: CGFloat = 0, maxX: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x > 0 && x + s.width > width { x = 0; y += lineHeight + lineSpacing; lineHeight = 0 }
            x += s.width + spacing
            maxX = max(maxX, x - spacing)
            lineHeight = max(lineHeight, s.height)
        }
        return CGSize(width: proposal.width ?? maxX, height: y + lineHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, lineHeight: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x > bounds.minX && x + s.width > bounds.maxX { x = bounds.minX; y += lineHeight + lineSpacing; lineHeight = 0 }
            v.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(s))
            x += s.width + spacing
            lineHeight = max(lineHeight, s.height)
        }
    }
}

/// 『성경전서 개역개정판』 사용 허락 고지 — 본문을 보이는 화면마다 둔다(안드로이드 Copyright.kt 와 같은 문장).
enum Copyright {
    static let notice = "본 제품에 사용한 『성경전서 개역개정판』의 저작권은 재단법인 대한성서공회 소유이며 재단법인 대한성서공회의 허락을 받고 사용하였음"
    static let short = "성경전서 개역개정판 · 재단법인 대한성서공회"

    /// 바닥 고지의 보이는 줄(안드로이드 CopyrightFooter) — 시험이 잠근다
    static func footerLines(narration: Bool) -> [String] {
        [short] + (narration ? [Copyright.narration] : []) + [notice]
    }
}

/// 본문을 보여 주는 화면 바닥 — 안드로이드 Copyright.kt CopyrightFooter 와 같은 세 줄(가운데, 흐린 글자, 줄 사이 4, 위 24·아래 8):
/// 「역본 · 출판사」 · (낭독이 있는 화면만) 「낭독은 자동 생성된 음성입니다」 · 약정 지정 문구 전문.
/// 안드로이드 기본값은 narration=true 지만 그 값을 쓰는 곳은 장 읽기 하나뿐이고 나머지는 모두 false 다 — iOS 는 기본을 false 로 두고 장 읽기만 true 를 넘긴다.
struct CopyrightFooter: View {
    var narration = false

    var body: some View {
        VStack(spacing: 4) {
            ForEach(Array(Copyright.footerLines(narration: narration).enumerated()), id: \.offset) { item in
                Text(item.element)
                    .font(.footnote)
                    .foregroundStyle(Bq.muted)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 24)
        .padding(.bottom, 8)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("copyright.footer")
    }
}

/// 웹 BibleCopyrightNotice — 약정 지정 문구 한 문단, 왼쪽 정렬(안드로이드 Copyright.kt). [small] 은 주제 찾기(작은 글자 본문색), 아니면 성경 목록(흐린 글자)
struct BibleCopyrightNotice: View {
    var small = false

    var body: some View {
        Text(Copyright.notice)
            .font(small ? .footnote : .body)
            .foregroundStyle(small ? Bq.body : Bq.muted)
            .frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.top, 32)
            .accessibilityIdentifier("copyright.notice")
    }
}

/// 글자 크기 세 칸 — 안드로이드 SettingsScreen Segments(같은 너비·같은 높이, 고른 칸은 채운 녹색)
struct TextScaleSegments: View {
    @Binding var selection: String

    var body: some View {
        let current = TextScale.resolve(selection)
        HStack(spacing: 8) {
            ForEach(TextScale.allCases) { s in
                Button { selection = s.rawValue } label: {
                    Text(s.label).font(.body.weight(.semibold))
                        .foregroundStyle(s == current ? Bq.onAccent : Bq.accentStrong)
                        .lineLimit(2).multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(s == current ? Bq.accent : Bq.softPanel, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Bq.line, lineWidth: s == current ? 0 : 1))
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(s == current ? .isSelected : [])
                .accessibilityIdentifier("settings.textScale.\(s.rawValue)")
            }
        }
    }
}

// MARK: GO 알약 — 시안 「6번 · 회색 알약 + 초록 화살표」(2026-12-15 사용자 선택)

/// 누르면 다른 화면으로 가는 줄의 오른쪽 끝 표지. 줄 전체가 지금처럼 눌리고 알약은 장식이다(접근성에서 숨긴다).
/// 색은 상태(눌림·어두운 모드)로만 갈린다 — 고르는 규칙을 순수 함수로 두어 시험이 잠근다.
struct GoPillPalette: Equatable {
    let background: UInt32
    let border: UInt32
    let text: UInt32
    let circle: UInt32

    /// 안드로이드 GoPill 과 같은 값. 어두운 모드의 눌림은 시안에 없어 한 단계 밝게 둔다
    static func make(pressed: Bool, dark: Bool) -> GoPillPalette {
        switch (dark, pressed) {
        case (false, false): GoPillPalette(background: 0xF5F5F4, border: 0xE7E5E4, text: 0x44403C, circle: 0x5F7D58)
        case (false, true): GoPillPalette(background: 0xE7E5E4, border: 0xD6D3D1, text: 0x292524, circle: 0x47603F)
        case (true, false): GoPillPalette(background: 0x292524, border: 0x44403C, text: 0xF5F5F4, circle: 0x5F7D58)
        case (true, true): GoPillPalette(background: 0x44403C, border: 0x57534E, text: 0xFFFFFF, circle: 0x47603F)
        }
    }
}

/// 줄의 눌림을 알약에 전한다 — GoRowButtonStyle 이 채운다. 다른 단추 모양 아래에서는 늘 false(기본 모양)
private struct GoPillPressedKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var goPillPressed: Bool {
        get { self[GoPillPressedKey.self] }
        set { self[GoPillPressedKey.self] = newValue }
    }
}

/// `.buttonStyle(.plain)` 자리에 쓴다 — 모양은 그대로 두고 눌림만 안의 GoPill 에 전한다
struct GoRowButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .environment(\.goPillPressed, configuration.isPressed)
    }
}

/// 높이 34·Capsule·「GO」+ 지름 20 초록 동그라미 화살표. compact 는 숫자 칸용 — 글자 없이 동그라미만
struct GoPill: View {
    var compact: Bool = false
    @Environment(\.goPillPressed) private var pressed
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let p = GoPillPalette.make(pressed: pressed, dark: scheme == .dark)
        Group {
            if compact {
                circle(p)
            } else {
                HStack(spacing: 5) {
                    Text("GO")
                        .font(.system(size: 14, weight: .bold))
                        .tracking(0.6)
                        .foregroundStyle(Bq.rgb(p.text))
                    circle(p)
                }
                .padding(.leading, 14).padding(.trailing, 10)
                .frame(height: 34)
                .background(Bq.rgb(p.background), in: Capsule())
                .overlay(Capsule().stroke(Bq.rgb(p.border), lineWidth: 1))
            }
        }
        .fixedSize()
        .accessibilityHidden(true)
    }

    private func circle(_ p: GoPillPalette) -> some View {
        Image(systemName: "arrow.right")
            .font(.system(size: 11, weight: .bold))
            .foregroundStyle(Color.white)
            .frame(width: 20, height: 20)
            .background(Bq.rgb(p.circle), in: Circle())
    }
}
