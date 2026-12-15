import SwiftUI
import XCTest
@testable import BibleQuizNote

/// GO 알약(시안 「6번 · 회색 알약 + 초록 화살표」, 2026-12-15) — 상태별 색 고르기
final class GoPillTests: XCTestCase {
    func testLightDefaultMatchesDesign() {
        let p = GoPillPalette.make(pressed: false, dark: false)
        XCTAssertEqual(p, GoPillPalette(background: 0xF5F5F4, border: 0xE7E5E4, text: 0x44403C, circle: 0x5F7D58))
    }

    func testLightPressedDarkensEveryPart() {
        let p = GoPillPalette.make(pressed: true, dark: false)
        XCTAssertEqual(p, GoPillPalette(background: 0xE7E5E4, border: 0xD6D3D1, text: 0x292524, circle: 0x47603F))
        XCTAssertNotEqual(p, GoPillPalette.make(pressed: false, dark: false), "눌러도 모양이 안 바뀌면 눌린 줄 모른다")
    }

    func testDarkModeKeepsGreenCircle() {
        let p = GoPillPalette.make(pressed: false, dark: true)
        XCTAssertEqual(p, GoPillPalette(background: 0x292524, border: 0x44403C, text: 0xF5F5F4, circle: 0x5F7D58))
        XCTAssertNotEqual(GoPillPalette.make(pressed: true, dark: true), p, "어두운 모드에서도 눌림이 보인다")
    }

    /// 눌림 표지는 GoRowButtonStyle 이 채운다 — 다른 단추 모양 아래에서는 기본 모양(눌리지 않음)
    func testPressedDefaultsToFalse() {
        XCTAssertFalse(EnvironmentValues().goPillPressed)
    }
}
