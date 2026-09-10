import Foundation
import XCTest
@testable import DockPaletteCore

final class TabAppearanceTests: XCTestCase {
    func testOlderConfigurationRetainsSettingsAndUsesDynamicDefaultColors() throws {
        var old = PaletteConfiguration()
        old.items = [LauncherItem(name: "B", path: "/Apps/B.app"), LauncherItem(name: "A", path: "/Apps/A.app")]
        old.moduleOrder = ["apps", "dock", "running"]
        old.gestureChord = .controlOption
        old.columnCount = 7
        old.rowCount = 5
        old.showsAppNames = false
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(old)) as? [String: Any])
        json.removeValue(forKey: "tabAppearances")
        let restored = try JSONDecoder().decode(PaletteConfiguration.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertEqual(restored, old)
        XCTAssertTrue(restored.tabAppearances.isEmpty)
    }

    func testColorsFollowModuleIdentityAcrossOrderChangesAndPersistence() throws {
        var config = PaletteConfiguration()
        var dock = PaletteTabAppearance()
        dock[.selectedBackground] = PaletteRGBColor(red: 221, green: 30, blue: 73)
        dock[.selectedText] = PaletteRGBColor(red: 255, green: 255, blue: 255)
        dock[.unselectedBackground] = PaletteRGBColor(red: 10, green: 20, blue: 30)
        dock[.unselectedText] = PaletteRGBColor(red: 220, green: 210, blue: 200)
        var apps = PaletteTabAppearance()
        apps[.selectedText] = PaletteRGBColor(red: 0, green: 0, blue: 0)
        config.tabAppearances = ["dock": dock, "apps": apps, "notes": dock]
        config.moduleOrder = ["apps", "notes", "dock", "running"]
        var restored = try JSONDecoder().decode(PaletteConfiguration.self, from: JSONEncoder().encode(config))
        XCTAssertEqual(restored, config)
        XCTAssertEqual(restored.modules.map(\.id), ["apps", "dock", "running"])
        XCTAssertEqual(restored.tabAppearances["dock"], dock)
        XCTAssertEqual(restored.tabAppearances["apps"], apps)
        // Restoring one module must not erase another module or future module overrides.
        restored.tabAppearances.removeValue(forKey: "dock")
        let reset = try JSONDecoder().decode(PaletteConfiguration.self, from: JSONEncoder().encode(restored))
        XCTAssertNil(reset.tabAppearances["dock"])
        XCTAssertEqual(reset.tabAppearances["apps"], apps)
        XCTAssertEqual(reset.tabAppearances["notes"], dock)
    }
}
