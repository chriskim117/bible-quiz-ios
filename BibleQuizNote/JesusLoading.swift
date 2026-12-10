import SwiftUI

// 로딩이 걸릴 때 보이는 「기도하시는 예수님」(12-10 사용자: 개발 초기 그림을 다시) — 웹 components/QuizClient.tsx 의
// JesusConcernedIcon(채점 대기 오버레이, 2026-08-29~30) 선화를 그대로 옮겼다. viewBox 96, 선 2.4, 세이지 선·amber 반짝임.
// 경로 문자열은 SVG 원본과 글자 그대로 같다 — 절대 좌표 M·L·C·Z 만 쓰므로 아래 작은 해석기로 그린다.

enum JesusArt {
    static let viewBox: CGFloat = 96
    /// 세이지 선(머리카락·얼굴·눈썹·눈·미소·옷깃·손)
    static let strokes: [String] = [
        "M34 34 C33 22 40 17 48 17 C56 17 63 22 62 34 L62 46 C62 50 60 53 58 54",
        "M34 34 L34 46 C34 50 36 53 38 54",
        "M48 18 C44 20 37 22 35 29 M48 18 C52 20 59 22 61 29",
        "M37 34 C37 44 41 52 48 52 C55 52 59 44 59 34",
        "M42 49 C43 54 46 56 48 56 C50 56 53 54 54 49",
        "M39.5 35.5 C41 34 43 33.8 44.5 34.8",
        "M56.5 35.5 C55 34 53 33.8 51.5 34.8",
        "M40.5 39.5 C41.8 40.6 43.4 40.6 44.7 39.5",
        "M51.3 39.5 C52.6 40.6 54.2 40.6 55.5 39.5",
        "M45.5 47 C47 48 49 48 50.5 47",
        "M30 78 C32 66 39 60 43 59 M66 78 C64 66 57 60 53 59",
        "M48 60 L43.5 68 C42.5 70 43 73 45 74.5 L48 76.5 L51 74.5 C53 73 53.5 70 52.5 68 Z",
    ]
    /// 손 가운데 선 — 원본은 선 굵기 1.6
    static let thin = "M48 60 L48 76.5"
    /// 머리 주변 반짝임(amber, 선 1.8)
    static let sparkles = "M33 9 L33 15 M30 12 L36 12 M62 6 L62 12 M59 9 L65 9"

    enum Segment: Equatable {
        case move(CGPoint), line(CGPoint), curve(CGPoint, CGPoint, CGPoint), close
    }

    /// 절대 좌표 M/L/C/Z 만 읽는다(원본에 다른 명령은 없다) — 모르는 낱말이 오면 거기서 멈춘다
    static func segments(_ d: String) -> [Segment] {
        // 명령 글자는 숫자에 붙어 온다("M48 60") — 글자 앞뒤에 칸을 넣고 나눈다
        var spaced = ""
        for ch in d { if ch.isLetter { spaced += " \(ch) " } else { spaced.append(ch) } }
        let tokens = spaced.split(whereSeparator: { $0 == " " || $0 == "," }).map(String.init)
        var out: [Segment] = []
        var nums: [CGFloat] = []
        var cmd: Character = " "
        func flush() {
            switch cmd {
            case "M", "L":
                var k = 0
                while k + 1 < nums.count {
                    let pt = CGPoint(x: nums[k], y: nums[k + 1])
                    out.append(cmd == "M" && k == 0 ? .move(pt) : .line(pt))
                    k += 2
                }
            case "C":
                var k = 0
                while k + 5 < nums.count {
                    out.append(.curve(CGPoint(x: nums[k + 4], y: nums[k + 5]), CGPoint(x: nums[k], y: nums[k + 1]), CGPoint(x: nums[k + 2], y: nums[k + 3])))
                    k += 6
                }
            default: break
            }
            nums = []
        }
        for t in tokens {
            if let v = Double(t) { nums.append(CGFloat(v)); continue }
            flush()
            guard t.count == 1, let c = t.first, "MLCZ".contains(c) else { break }
            cmd = c
            if c == "Z" { out.append(.close) }
        }
        flush()
        return out
    }

    static func path(_ d: String, scale: CGFloat) -> Path {
        let cg = CGMutablePath()
        let sc = { (p: CGPoint) in CGPoint(x: p.x * scale, y: p.y * scale) }
        for s in segments(d) {
            switch s {
            case .move(let p): cg.move(to: sc(p))
            case .line(let p): cg.addLine(to: sc(p))
            case .curve(let to, let c1, let c2): cg.addCurve(to: sc(to), control1: sc(c1), control2: sc(c2))
            case .close: cg.closeSubpath()
            }
        }
        return Path(cg)
    }
}

/// 기도하시는 예수님 선화 한 장
struct JesusPrayingIcon: View {
    var size: CGFloat = 112
    private static let sage = Color(UIColor { $0.userInterfaceStyle == .dark ? UIColor(red: 0xA9 / 255, green: 0xBB / 255, blue: 0xA0 / 255, alpha: 1) : UIColor(red: 0x5F / 255, green: 0x7D / 255, blue: 0x58 / 255, alpha: 1) })
    private static let amber = Color(UIColor { $0.userInterfaceStyle == .dark ? UIColor(red: 0xFC / 255, green: 0xD3 / 255, blue: 0x4D / 255, alpha: 1) : UIColor(red: 0xFB / 255, green: 0xBF / 255, blue: 0x24 / 255, alpha: 1) })

    var body: some View {
        Canvas { ctx, sz in
            let s = min(sz.width, sz.height) / JesusArt.viewBox
            let round = { (w: CGFloat) in StrokeStyle(lineWidth: w * s, lineCap: .round, lineJoin: .round) }
            ctx.stroke(JesusArt.path(JesusArt.sparkles, scale: s), with: .color(Self.amber), style: round(1.8))
            ctx.fill(Path(ellipseIn: CGRect(x: (48 - 1) * s, y: (7 - 1) * s, width: 2 * s, height: 2 * s)), with: .color(Self.amber))
            for d in JesusArt.strokes { ctx.stroke(JesusArt.path(d, scale: s), with: .color(Self.sage), style: round(2.4)) }
            ctx.stroke(JesusArt.path(JesusArt.thin, scale: s), with: .color(Self.sage), style: round(1.6))
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// 화면 전체 로딩 자리 — 0.35초 뒤에 나타나(빠른 응답엔 깜빡이지 않게) 살짝 떠다닌다. 웹 GradingOverlay 와 같은 말투.
struct JesusLoadingView: View {
    var message: String = "불러오는 중"
    var minHeight: CGFloat = 200
    @State private var shown = false
    @State private var up = false

    var body: some View {
        VStack(spacing: 10) {
            if shown {
                JesusPrayingIcon()
                    .offset(y: up ? -4 : 4)
                    .animation(.easeInOut(duration: 1.6).repeatForever(autoreverses: true), value: up)
                    .onAppear { up = true }
                Text(message + "…").font(.body.weight(.semibold)).foregroundStyle(Bq.accent)
            }
        }
        .frame(maxWidth: .infinity, minHeight: minHeight)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(message)
        .task {
            try? await Task.sleep(nanoseconds: 350_000_000)
            withAnimation(.easeIn(duration: 0.2)) { shown = true }
        }
    }
}
