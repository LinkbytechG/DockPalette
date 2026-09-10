import AppKit
import SwiftUI
import XCTest
import DockPaletteCore
@testable import DockPalette

final class ThemeAppearanceTests: XCTestCase {
    func testThemeColorReachesDefaultTabButDoesNotOverrideCustomColors() async {
        await MainActor.run {
            let theme = PaletteTheme(accent: PaletteRGBColor(red: 255, green: 128, blue: 0))
            var tab = PaletteTabAppearance()
            XCTAssertEqual(tab.color(for: .selectedBackground, theme: theme), theme.color)
            XCTAssertEqual(tab.color(for: .selectedText, theme: theme), .white)
            let custom = PaletteRGBColor(red: 148, green: 33, blue: 146)
            tab.selectedBackground = custom
            XCTAssertEqual(tab.color(for: .selectedBackground, theme: theme), custom.color)
            XCTAssertEqual(PaletteRGBColor(theme.color), theme.accent)
            XCTAssertEqual(PaletteTheme().color, .teal)
        }
    }
}
