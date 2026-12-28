import SwiftUI
import UIKit

/// 성경 장 읽기 본문(2026-12-28 사용자 결정 C안) — 번호를 본문 첫머리에 붙이고 글이 좌우 여백 16 까지 쓴다.
/// SwiftUI Text 에는 양끝 맞춤이 없어 직접 그린다. 줄은 미리 나누지 않는다 — 받은 폭에 맞춰 글자 단위로 저절로 바뀐다.
/// 높이를 재는 배치와 그리는 배치가 같은 하나(VerseCanvas)라 마지막 줄이 깎이지 않는다. UILabel 은 쓰지 않는다 —
/// 라벨이 답한 높이가 TextKit 배치보다 한 줄 낮은 폭이 있었다(12-28 CI, 712·408·288pt 등).
struct VerseText: UIViewRepresentable {
    let label: String
    let text: String
    let size: CGFloat
    @Environment(\.colorScheme) private var scheme

    /// 한 줄에 이보다 적게 들어가면 양끝 맞춤이 띄어쓰기를 크게 벌린다 → 왼쪽 맞춤. 웹 .verse-fill, 안드로이드 VersePage 와 같은 값
    static let minChars: CGFloat = 12
    static func justify(width: CGFloat, size: CGFloat) -> Bool { size > 0 && width / size >= minChars }

    static func attributed(label: String, text: String, size: CGFloat, width: CGFloat) -> NSAttributedString {
        let p = NSMutableParagraphStyle()
        p.alignment = justify(width: width, size: size) ? .justified : .natural
        p.lineBreakMode = .byWordWrapping
        // 한글을 어절로 묶지 않고(hangulWordPriority 끔) 글자 단위로 채운다
        p.lineBreakStrategy = []
        p.lineSpacing = (size * 0.45).rounded()
        let s = NSMutableAttributedString(string: label, attributes: [
            .font: UIFont.systemFont(ofSize: (size * 0.8).rounded(), weight: .bold), .foregroundColor: UIColor(Bq.accentStrong),
        ])
        s.append(NSAttributedString(string: "\u{00A0}" + text, attributes: [.font: UIFont.systemFont(ofSize: size), .foregroundColor: UIColor(Bq.body)]))
        s.addAttribute(.paragraphStyle, value: p, range: NSRange(location: 0, length: s.length))
        return s
    }

    func makeUIView(context: Context) -> VerseCanvas { VerseCanvas() }

    func updateUIView(_ v: VerseCanvas, context: Context) {
        _ = scheme // 밝기가 바뀌면 색을 다시 칠한다
        v.set(label: label, text: text, size: size)
        v.setNeedsDisplay()
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView v: VerseCanvas, context: Context) -> CGSize? {
        guard let w = proposal.width, w.isFinite, w > 0 else { return nil }
        v.set(label: label, text: text, size: size)
        return CGSize(width: w, height: v.layout(width: w))
    }
}

/// 절 하나를 배치하고 그리는 판. 폭이 바뀌면(회전·분할 화면) 그 폭으로 다시 배치해 그린다
final class VerseCanvas: UIView {
    let storage = NSTextStorage()
    let manager = NSLayoutManager()
    let box = NSTextContainer(size: .zero)
    private var key: (label: String, text: String, size: CGFloat) = ("", "", 0)
    private var laidWidth: CGFloat = -1
    private var laidHeight: CGFloat = 0

    override init(frame: CGRect) {
        super.init(frame: frame)
        box.lineFragmentPadding = 0
        manager.addTextContainer(box)
        storage.addLayoutManager(manager)
        backgroundColor = .clear
        isOpaque = false
        isUserInteractionEnabled = false
        contentMode = .redraw
    }

    required init?(coder: NSCoder) { nil }

    func set(label: String, text: String, size: CGFloat) {
        guard key != (label, text, size) else { return }
        key = (label, text, size)
        laidWidth = -1
    }

    /// 이 폭에서 글이 다 들어가는 높이
    @discardableResult func layout(width: CGFloat) -> CGFloat {
        if width == laidWidth { return laidHeight }
        box.size = CGSize(width: width, height: .greatestFiniteMagnitude)
        storage.setAttributedString(VerseText.attributed(label: key.label, text: key.text, size: key.size, width: width))
        manager.ensureLayout(for: box)
        laidWidth = width
        laidHeight = ceil(manager.usedRect(for: box).maxY)
        return laidHeight
    }

    override func draw(_ rect: CGRect) {
        guard bounds.width > 0 else { return }
        // 화면 픽셀에 맞추며 생긴 반 포인트 미만 차이로는 다시 배치하지 않는다 — 줄 수가 잰 높이와 어긋나지 않게
        if abs(bounds.width - laidWidth) >= 0.5 { layout(width: bounds.width) }
        let all = manager.glyphRange(for: box)
        manager.drawGlyphs(forGlyphRange: all, at: .zero)
    }
}
