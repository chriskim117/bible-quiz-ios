import XCTest
@testable import BibleQuizNote

@MainActor
final class VerseTextTests: XCTestCase {
    /// 아이폰 SE(320·375)부터 Pro Max(440)·아이패드 분할까지, 글자 세 칸 × 짧은 절·가장 긴 절
    private let widths: [CGFloat] = [320, 375, 390, 393, 402, 414, 430, 440, 507, 744, 1024].map { $0 - 32 }
    private let texts = ["항상 기뻐하라", String(repeating: "그 때에 왕의 서기관들이 소집되어 명령을 따라 조서를 쓰되, ", count: 9), String(repeating: "가", count: 200)]

    func testEveryLineFitsTheGivenWidthAndHeight() {
        for scale in TextScale.allCases {
            for w in widths {
                for t in texts {
                    let v = VerseCanvas()
                    v.set(label: "176", text: t, size: scale.verseSize)
                    let h = v.layout(width: w)
                    let glyphs = v.manager.glyphRange(for: v.box)
                    XCTAssertEqual(NSMaxRange(v.manager.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)), v.storage.length, "\(scale) \(w)")
                    v.manager.enumerateLineFragments(forGlyphRange: glyphs) { _, used, _, _, _ in
                        XCTAssertLessThanOrEqual(used.maxX, w + 1, "\(scale) \(w)")
                        XCTAssertLessThanOrEqual(used.maxY, h + 0.5, "\(scale) \(w)")
                    }
                    // 실제로 그려 본다 — 더 큰 판에 그린 것과 먹이 같으면 잘린 글자가 없다
                    if w < 500 {
                        let tight = ink(v, CGSize(width: w, height: h), at: 0), loose = ink(v, CGSize(width: w + 80, height: h + 120), at: 40)
                        XCTAssertGreaterThan(tight, 0)
                        XCTAssertEqual(tight, loose, accuracy: loose * 0.002 + 2, "\(scale) \(w) 글자가 잘렸다")
                    }
                }
            }
        }
    }

    /// 배치된 글을 [size] 판의 [at] 만큼 안쪽에 그려 먹의 양(알파 합)을 센다
    private func ink(_ v: VerseCanvas, _ size: CGSize, at: CGFloat) -> Double {
        let f = UIGraphicsImageRendererFormat()
        f.scale = 1
        f.opaque = false
        let image = UIGraphicsImageRenderer(size: size, format: f).image { _ in
            v.manager.drawGlyphs(forGlyphRange: v.manager.glyphRange(for: v.box), at: CGPoint(x: at, y: at))
        }
        guard let cg = image.cgImage else { return -1 }
        var px = [UInt8](repeating: 0, count: cg.width * cg.height * 4)
        let ctx = CGContext(data: &px, width: cg.width, height: cg.height, bitsPerComponent: 8, bytesPerRow: cg.width * 4,
                            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        ctx?.draw(cg, in: CGRect(x: 0, y: 0, width: cg.width, height: cg.height))
        return stride(from: 3, to: px.count, by: 4).reduce(0.0) { $0 + Double(px[$1]) } / 255
    }

    func testRelayoutOnWidthChange() {
        let v = VerseCanvas()
        v.set(label: "9", text: texts[1], size: 20)
        let narrow = v.layout(width: 288), wide = v.layout(width: 700)
        XCTAssertGreaterThan(narrow, wide)
        XCTAssertEqual(v.layout(width: 288), narrow)
    }

    func testJustifyOnlyWhenTwelveCharactersFit() {
        XCTAssertTrue(VerseText.justify(width: 288, size: 20))
        XCTAssertTrue(VerseText.justify(width: 343, size: 26))
        XCTAssertFalse(VerseText.justify(width: 288, size: 26))
        XCTAssertFalse(VerseText.justify(width: 100, size: 0))
        let a = VerseText.attributed(label: "1", text: "가", size: 20, width: 343)
        let p = a.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle
        XCTAssertEqual(p?.alignment, .justified)
        XCTAssertEqual(p?.lineBreakStrategy, [])
    }
}
