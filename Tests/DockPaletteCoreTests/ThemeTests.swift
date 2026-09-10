import Foundation
import XCTest
@testable import DockPaletteCore

final class ThemeTests: XCTestCase {
    func testOldConfigurationGetsDefaultThemeWithoutChangingUserSettings() throws {
        var old = PaletteConfiguration()
        old.items = [LauncherItem(name: "B", path: "/Apps/B.app"), LauncherItem(name: "A", path: "/Apps/A.app")]
        old.columnCount = 8
        old.rowCount = 8
        old.dockFixedRows = 5
        old.dockRunningRows = 3
        old.iconSize = 58
        old.showsAppNames = false
        old.gestureChord = .controlOption
        var tab = PaletteTabAppearance()
        tab.selectedBackground = PaletteRGBColor(red: 148, green: 33, blue: 146)
        old.tabAppearances = ["dock": tab, "running": tab]
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(old)) as? [String: Any])
        json.removeValue(forKey: "theme")
        let loaded = try JSONDecoder().decode(PaletteConfiguration.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertEqual(loaded, old)
        XCTAssertNil(loaded.theme.accent)
        XCTAssertEqual(loaded.theme.dotSize, 4)
    }

    func testCustomThemePersistsAndResetPreservesTabOverrides() throws {
        var config = PaletteConfiguration()
        var tab = PaletteTabAppearance()
        tab.selectedText = PaletteRGBColor(red: 0, green: 0, blue: 0)
        config.tabAppearances = ["apps": tab]
        config.theme = PaletteTheme(accent: PaletteRGBColor(red: 255, green: 128, blue: 0), dotSize: 12)
        var loaded = try JSONDecoder().decode(PaletteConfiguration.self, from: JSONEncoder().encode(config))
        XCTAssertEqual(loaded, config)
        loaded.theme = PaletteTheme()
        XCTAssertEqual(loaded.tabAppearances, config.tabAppearances)
        XCTAssertEqual(loaded.theme.dotSize, 4)
    }

    func testPartialThemeDefaultsAndClampsOutOfRangeSizes() throws {
        for (json, expected) in [("{}", 4), ("{\"dotSize\":-20}", 2), ("{\"dotSize\":999}", 16)] {
            let theme = try JSONDecoder().decode(PaletteTheme.self, from: Data(json.utf8))
            XCTAssertEqual(theme.dotSize, expected)
        }
        var theme = PaletteTheme(dotSize: Int.max)
        XCTAssertEqual(theme.dotSize, 16)
        theme.setDotSize(Int.min)
        XCTAssertEqual(theme.dotSize, 2)
    }
}
