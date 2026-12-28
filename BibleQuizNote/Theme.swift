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

    // 2026-12-22 확정안 「들꽃 핀 묵상 노트」(시안 2 크림·종이 바탕 + 시안 5 장식) — 라이트 값만 옮겼다.
    // 다크 값은 사용자 지시(명세 5절)대로 예전 그대로 둔다.
    static let page = dynamic(light: 0xF7F3EC, dark: 0x171B15)
    static let card = dynamic(light: 0xFFFDF9, dark: 0x1C1917)
    static let softPanel = dynamic(light: 0xEEF2E7, dark: 0x292524)
    static let title = dynamic(light: 0x2F3328, dark: 0xF2F6EE)
    static let body = dynamic(light: 0x292524, dark: 0xF5F5F4)
    static let muted = dynamic(light: 0x5E6354, dark: 0xA9BBA0)
    /// 세이지(primary) — 주 단추·활성 탭·행동 링크
    static let accent = dynamic(light: 0x4F6A49, dark: 0xA9BBA0)
    /// 세이지 진한 결(primaryStrong) — 제목 강조·진한 대표 카드
    static let accentStrong = dynamic(light: 0x3A5036, dark: 0xCFDCC7)
    /// 주 버튼 글자 — 다크 모드의 버튼 바탕(sage-300)은 밝아 흰 글자가 안 읽힌다(2026-11-27 시뮬레이터 캡처)
    static let onAccent = dynamic(light: 0xFFFFFF, dark: 0x1C2618)
    static let line = dynamic(light: 0xE2D9CA, dark: 0x44403C)
    /// 나란한 선택 단추의 안 고른 칸 테두리(sage-400, 다크 stone-600) — 「함께」 단추 시안 A(TogetherSegments.edge)와 같은 값
    static let segmentEdge = dynamic(light: 0x84927B, dark: 0x57534E)
    static let amberBg = dynamic(light: 0xFFFBEB, dark: 0x461901)
    static let amberFg = dynamic(light: 0x78350F, dark: 0xFDE68A)
    static let good = dynamic(light: 0x3A5036, dark: 0xCFDCC7)
    static let bad = dynamic(light: 0xB42318, dark: 0xFDA29B)

    // MARK: 확정안 새 토큰 — 다크 값은 지금 다크 바탕(0x171B15·0x1C1917) 위에서 대비를 재서 골랐다(명세 5절)
    /// 오트밀(bgAlt) — 칩·진행 막대 홈·옅은 면. 다크는 예전 softPanel 과 같다
    static let paperAlt = dynamic(light: 0xEFE8DC, dark: 0x292524)
    /// 종이 카드(surface) — card 와 같은 값의 별칭
    static let paper = dynamic(light: 0xFFFDF9, dark: 0x1C1917)
    /// 잎 바탕(surfaceTint) — 선택 알약·말씀·정원 아이콘 원
    static let leaf = dynamic(light: 0xEEF2E7, dark: 0x263223)
    /// 블러시 — 작은 기쁨: 새 글·숫자 배지·꽃 단계·연속 기록·시가서
    static let bloom = dynamic(light: 0x9B4F5B, dark: 0xE3AAB0)
    static let bloomSoft = dynamic(light: 0xF7E7E5, dark: 0x3B2A2D)
    /// 라일락 — 공동체·찾기: 모임·랭킹·역사서·열매 단계(꿀빛은 쓰지 않는다)
    static let lilac = dynamic(light: 0x6C5A86, dark: 0xC0B1D9)
    static let lilacSoft = dynamic(light: 0xEFE9F3, dark: 0x2E2937)
    /// 새순 — 정원·성장. 명세 #4f7a34 는 잎 바탕 위 글자 대비가 모자라 명세가 허락한 글자용 #4a7330 을 쓴다
    static let sprout = dynamic(light: 0x4A7330, dark: 0xA7CB8A)
    static let sproutSoft = dynamic(light: 0xEEF2E7, dark: 0x263223)
    /// 유칼립투스 — 말씀 빈칸
    static let eucalyptus = dynamic(light: 0x3C6A63, dark: 0x8EC4BA)
    static let eucalyptusSoft = dynamic(light: 0xE6F0EE, dark: 0x1E2E2B)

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
    /// 성경 장 읽기 본문(2026-12-28 C안) — 안드로이드·웹 20 과 그 1.15·1.3 배
    var verseSize: CGFloat {
        switch self { case .normal: 20; case .large: 23; case .xlarge: 26 }
    }
    /// 저장값 → 글자 크기. 모르는 값(옛 「small」 포함)은 보통
    static func resolve(_ raw: String?) -> TextScale { raw.flatMap(TextScale.init(rawValue:)) ?? .normal }
    /// 옛 저장값(small 등 지금 없는 값)을 「보통」으로 고쳐 쓴다 — 설정의 세 칸 중 하나가 늘 골라져 있게. 앱을 켤 때 한 번
    static func migrate(_ defaults: UserDefaults = .standard) {
        guard let raw = defaults.string(forKey: storageKey), TextScale(rawValue: raw) == nil else { return }
        defaults.set(TextScale.normal.rawValue, forKey: storageKey)
    }
}

/// 평범한 카드 — 확정안 규칙 5(모서리 20, 아주 약한 그림자)
struct CardStyle: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Bq.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(Bq.line.opacity(0.6), lineWidth: 1))
            .shadow(color: Color.black.opacity(0.05), radius: 2, x: 0, y: 1)
    }
}

/// 화면마다 하나뿐인 대표 카드 — 잎 바탕 → 카드 → 블러시 옅은 면 그라데이션, 모서리 22(확정안 규칙 4)
struct HeroCardStyle: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(LinearGradient(colors: [Bq.leaf, Bq.card, Bq.bloomSoft], startPoint: .topLeading, endPoint: .bottomTrailing),
                        in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(Bq.line.opacity(0.6), lineWidth: 1))
            .shadow(color: Color.black.opacity(0.05), radius: 2, x: 0, y: 1)
    }
}

/// 아직 비어 있는 자리(계획·안내) — 점선 테두리 카드. dashed=false 면 평범한 카드와 같은 모양
struct DashedCardStyle: ViewModifier {
    var dashed = true
    func body(content: Content) -> some View {
        content
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Bq.card.opacity(dashed ? 0.6 : 1), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous)
                .stroke(dashed ? Bq.line : Bq.line.opacity(0.6), style: dashed ? StrokeStyle(lineWidth: 1.5, dash: [5, 4]) : StrokeStyle(lineWidth: 1)))
    }
}

extension View {
    func bqCard() -> some View { modifier(CardStyle()) }
    func bqHeroCard() -> some View { modifier(HeroCardStyle()) }
    func bqDashedCard(_ dashed: Bool = true) -> some View { modifier(DashedCardStyle(dashed: dashed)) }
}

// MARK: 확정안 B 장식 — 대표 카드 모서리 잔가지·주 단추 모서리 잎. 모두 장식이라 누르기·접근성에서 뺀다

/// 웹 SVG(viewBox 0 0 48 48)의 잔가지 줄기와 잎 세 장 — 선으로만 그린다
struct BqTwigShape: Shape {
    func path(in rect: CGRect) -> Path {
        let k = min(rect.width, rect.height) / 48
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: rect.minX + x * k, y: rect.minY + y * k) }
        var path = Path()
        // M44 4C34 14 26 22 18 40
        path.move(to: p(44, 4))
        path.addCurve(to: p(18, 40), control1: p(34, 14), control2: p(26, 22))
        // M36 11c-4-1-7 0-9 3 3 2 6 1 9-3z
        path.move(to: p(36, 11))
        path.addCurve(to: p(27, 14), control1: p(32, 10), control2: p(29, 11))
        path.addCurve(to: p(36, 11), control1: p(30, 16), control2: p(33, 15))
        path.closeSubpath()
        // M30 18c3-3 7-3 9-1-2 3-6 3-9 1z
        path.move(to: p(30, 18))
        path.addCurve(to: p(39, 17), control1: p(33, 15), control2: p(37, 15))
        path.addCurve(to: p(30, 18), control1: p(37, 20), control2: p(33, 20))
        path.closeSubpath()
        // M25 25c-4-1-7 1-8 4 3 1 6 0 8-4z
        path.move(to: p(25, 25))
        path.addCurve(to: p(17, 29), control1: p(21, 24), control2: p(18, 26))
        path.addCurve(to: p(25, 25), control1: p(20, 30), control2: p(23, 29))
        path.closeSubpath()
        return path
    }
}

/// 대표 카드 빈 모서리의 잔가지(44~64, 불투명도 .5~.55). 선은 새순, 꽃 점은 블러시 — 진한 카드 위에서는 흰 선·블러시 옅은 점을 넘긴다
struct BqTwig: View {
    var size: CGFloat = 52
    var stroke: Color = Bq.dynamic(light: 0x4F7A34, dark: 0xA7CB8A)
    var dot: Color = Bq.bloom
    var opacity: Double = 0.55

    var body: some View {
        let k = size / 48
        ZStack(alignment: .topLeading) {
            BqTwigShape().stroke(stroke, style: StrokeStyle(lineWidth: 1.2 * k, lineCap: .round, lineJoin: .round))
            Circle().fill(dot).frame(width: 4.4 * k, height: 4.4 * k).offset(x: (39 - 2.2) * k, y: (17 - 2.2) * k)
            Circle().fill(dot).frame(width: 3.2 * k, height: 3.2 * k).offset(x: (21 - 1.6) * k, y: (31 - 1.6) * k)
        }
        .frame(width: size, height: size, alignment: .topLeading)
        .opacity(opacity)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// 주 단추 모서리 잎(22) — path M5 19C5 11 10 6 19 5c0 8-5 13-14 14z
struct BqLeafShape: Shape {
    func path(in rect: CGRect) -> Path {
        let k = min(rect.width, rect.height) / 24
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: rect.minX + x * k, y: rect.minY + y * k) }
        var path = Path()
        path.move(to: p(5, 19))
        path.addCurve(to: p(19, 5), control1: p(5, 11), control2: p(10, 6))
        path.addCurve(to: p(5, 19), control1: p(19, 13), control2: p(14, 18))
        path.closeSubpath()
        return path
    }
}

/// 잎은 늘 연둣빛(#a7cb8a)이다. 반은 단추 위·반은 바탕 위에 걸치는데, 다크 단추(#a9bba0)와는 같은 색이라
/// 얇은 테두리를 둘러 어느 쪽에서도 묻히지 않게 한다(라이트: 단추 위 채움 3.3:1·바탕 위 테두리, 다크: 바탕 위 채움·단추 위 테두리)
struct BqButtonLeaf: View {
    var body: some View {
        ZStack {
            BqLeafShape().fill(Bq.rgb(0xA7CB8A))
            BqLeafShape().stroke(Bq.dynamic(light: 0x4A7330, dark: 0x1C2618), lineWidth: 1)
        }
        .frame(width: 22, height: 22)
        .opacity(0.9)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

extension View {
    /// 화면마다 주 단추 한 곳에만 — 오른쪽 위 모서리 밖으로 살짝 걸친다(오른쪽 -2, 위 -7)
    func bqButtonLeaf() -> some View {
        overlay(alignment: .topTrailing) { BqButtonLeaf().offset(x: 2, y: -7) }
    }

    /// 홈 말씀 카드 위 가장자리 책갈피(시안 2) — 9×26 세이지 막대, 오른쪽에서 62 안쪽
    func bqBookmark() -> some View {
        overlay(alignment: .topTrailing) {
            Rectangle().fill(Bq.accent).frame(width: 9, height: 26)
                .padding(.trailing, 62)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }

    /// 대표 카드 한 곳의 빈 모서리 잔가지
    func bqTwig(_ alignment: Alignment, size: CGFloat = 52, inset: CGFloat = 10,
                stroke: Color = Bq.dynamic(light: 0x4F7A34, dark: 0xA7CB8A), dot: Color = Bq.bloom, opacity: Double = 0.55) -> some View {
        overlay(alignment: alignment) {
            BqTwig(size: size, stroke: stroke, dot: dot, opacity: opacity).padding(inset)
        }
    }
}

// MARK: 색 원 아이콘·작은 배지 — 확정안 규칙 3·6(종류마다 색을 고정한다)

enum BqTone {
    /// 말씀·읽기·큐티
    case word
    /// 영상·해설·게시판·새 소식
    case bloom
    /// 찾기·랭킹·모임 공동체(라일락)
    case lilac
    /// 정원·초장·성장
    case garden
    /// 선지서·예언서 표지 — 옅은 면 + 새순
    case gardenAlt
    /// 말씀 빈칸
    case blank
    /// 씨앗 같은 아직 시작 전 — 옅은 면 + 흐린 글자
    case plain

    var fill: Color {
        switch self {
        case .word, .garden: return Bq.leaf
        case .bloom: return Bq.bloomSoft
        case .lilac: return Bq.lilacSoft
        case .blank: return Bq.eucalyptusSoft
        case .plain, .gardenAlt: return Bq.paperAlt
        }
    }

    var ink: Color {
        switch self {
        case .word: return Bq.accentStrong
        case .bloom: return Bq.bloom
        case .lilac: return Bq.lilac
        case .garden, .gardenAlt: return Bq.sprout
        case .blank: return Bq.eucalyptus
        case .plain: return Bq.muted
        }
    }
}

/// 지름 38 원 안의 SF Symbols 선 아이콘. 장식이라 접근성에서 숨긴다(옆 글자가 뜻을 말한다)
struct BqIconCircle: View {
    let systemName: String
    var tone: BqTone = .word
    var size: CGFloat = 38

    var body: some View {
        Image(systemName: systemName)
            .font(.system(size: size * 0.44, weight: .semibold))
            .foregroundStyle(tone.ink)
            .frame(width: size, height: size)
            .background(tone.fill, in: Circle())
            .accessibilityHidden(true)
    }
}

/// 제목 앞 이모지를 색 원 선 아이콘으로 바꾼다(확정안 규칙 3). 모르는 이모지면 nil — 그대로 글자로 그린다.
/// 문구 상수는 그대로 두고 그리는 자리에서만 나눈다(안드로이드와 같은 표)
enum BqEmojiIcon {
    struct Split: Equatable {
        let symbol: String
        let tone: BqTone
        let text: String
    }

    /// 이모지 → (SF Symbols, 색 계열). iOS 16 에 있는 이름만 쓴다
    static let table: [(String, String, BqTone)] = [
        ("🗣️", "bubble.left.and.bubble.right", .bloom),
        ("📢", "megaphone", .bloom),
        ("📖", "book", .word),
        ("💬", "text.bubble", .word),
        ("🙏", "hands.sparkles", .word),
        ("🌳", "leaf", .garden),
        ("🌱", "leaf", .garden),
        ("🐑", "leaf", .garden),
        ("🔔", "bell", .lilac),
        ("🏆", "trophy", .lilac),
        ("🏅", "rosette", .lilac),
        ("📋", "checklist", .word),
        ("🕊️", "person.3", .word),
    ]

    static func split(_ title: String) -> Split? {
        for (emoji, symbol, tone) in table where title.hasPrefix(emoji) {
            let rest = String(title.dropFirst(emoji.count)).trimmingCharacters(in: .whitespaces)
            return rest.isEmpty ? nil : Split(symbol: symbol, tone: tone, text: rest)
        }
        return nil
    }
}

/// 진행 막대 — 옅은 면 홈 위 이끼색(시안 5 성경 이어 읽기)
struct BqProgressBar: View {
    let fraction: Double
    var tint: Color = Bq.accent

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Bq.paperAlt)
                Capsule().fill(tint).frame(width: geo.size.width * CGFloat(max(0, min(1, fraction))))
            }
        }
        .frame(height: 6)
    }
}

/// 분류·단계·개수 배지 — Soft 바탕 + 진한 글자의 작은 알약
struct BqBadge: View {
    let text: String
    var tone: BqTone = .bloom

    var body: some View {
        Text(text)
            .font(.system(size: 12.5, weight: .bold))
            .foregroundStyle(tone.ink)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(tone.fill, in: Capsule())
            .fixedSize()
    }
}

struct PrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(Bq.onAccent)
            .frame(maxWidth: .infinity, minHeight: 50)
            .background(Bq.accent.opacity(isEnabled ? (configuration.isPressed ? 0.8 : 1) : 0.4),
                        in: Capsule())
    }
}

struct SecondaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(Bq.accentStrong)
            .frame(maxWidth: .infinity, minHeight: 50)
            .background(Bq.softPanel.opacity(configuration.isPressed ? 0.7 : 1), in: Capsule())
            .overlay(Capsule().stroke(Bq.line, lineWidth: 1))
    }
}

/// 어절을 왼쪽부터 채우고 넘치면 다음 줄로 — 퀴즈 본문처럼 한 어절 안에서는 끊지 않는다(웹 break-keep).
struct FlowLayout: Layout {
    var spacing: CGFloat = 6
    var lineSpacing: CGFloat = 8

    /// 자식 하나의 크기 — 줄 폭보다 넓으면 줄 폭으로 묶어 다시 잰다(긴 닉네임·모임 이름·큰 글자의 알약이 화면 밖으로 나가던 것, 12-26 검수)
    private func fit(_ v: LayoutSubview, width: CGFloat) -> CGSize {
        let ideal = v.sizeThatFits(.unspecified)
        guard width.isFinite, width > 0, ideal.width > width else { return ideal }
        let wrapped = v.sizeThatFits(ProposedViewSize(width: width, height: nil))
        return CGSize(width: min(wrapped.width, width), height: wrapped.height)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, lineHeight: CGFloat = 0, maxX: CGFloat = 0
        for v in subviews {
            let s = fit(v, width: width)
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
            let s = fit(v, width: bounds.width)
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

/// 설정 화면의 나란한 선택 단추 묶음(밝기 모드·글자 크기) — 같은 너비·같은 높이(안드로이드 SettingsScreen Segments).
/// 고른 칸은 진한 초록 면 + 흰 글자, 안 고른 칸은 카드 면 + sage-400 테두리 1.5 + 진한 초록 글자(2026-12-24 시안 A 통일).
/// 식별자는 "\(idPrefix).\(id)".
struct SettingSegments: View {
    let items: [(id: String, label: String)]
    let selected: String
    let idPrefix: String
    let pick: (String) -> Void

    var body: some View {
        HStack(spacing: 8) {
            ForEach(items, id: \.id) { item in
                let on = item.id == selected
                let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
                Button { pick(item.id) } label: {
                    Text(item.label).font(.body.weight(.semibold))
                        .foregroundStyle(on ? Bq.onAccent : Bq.accentStrong)
                        .lineLimit(2).multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(on ? Bq.accent : Bq.card, in: shape)
                        .overlay(shape.strokeBorder(Bq.segmentEdge, lineWidth: on ? 0 : 1.5))
                        .contentShape(shape)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
                .accessibilityIdentifier("\(idPrefix).\(item.id)")
            }
        }
    }
}

/// 글자 크기 세 칸(보통·크게·아주 크게) — 식별자 settings.textScale.<값>
struct TextScaleSegments: View {
    @Binding var selection: String

    var body: some View {
        SettingSegments(items: TextScale.allCases.map { (id: $0.rawValue, label: $0.label) },
                        selected: TextScale.resolve(selection).rawValue,
                        idPrefix: "settings.textScale",
                        pick: { selection = $0 })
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

/// 탭 화면 맨 위 제목 — 앱 그림(BrandMark)을 왼쪽에 붙이고 가운데로 맞춘다. 「함께」 탭·안드로이드 BqBrandHeading 과 같은 머리
/// (2026-12-27 사용자 지시: 성경·모임·정원도 「함께」처럼 앱 그림 + 가운데 정렬).
struct BqBrandTitle: View {
    let title: String
    var identifier: String? = nil

    init(_ title: String, identifier: String? = nil) {
        self.title = title
        self.identifier = identifier
    }

    var body: some View {
        HStack(spacing: 10) {
            Image("BrandMark")
                .resizable().interpolation(.high).scaledToFill()
                .frame(width: 36, height: 36)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .accessibilityHidden(true)
            Text(title).font(Bq.display(26, relativeTo: .largeTitle)).bold().foregroundStyle(Bq.title)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier(identifier ?? "screen.title")
        }
        .frame(maxWidth: .infinity)
    }
}
