import Foundation
import CoreGraphics
import XCTest
@testable import DockPaletteCore

final class DockImporterTests: XCTestCase {
    private func data(_ tiles: [[String: Any]]) throws -> Data {
        try PropertyListSerialization.data(fromPropertyList: ["persistent-apps": tiles], format: .binary, options: 0)
    }
    private func tile(_ path: String, name: String = "Example", bundle: String? = nil) -> [String: Any] {
        var info: [String: Any] = ["file-label": name, "file-data": ["_CFURLString": path]]
        if let bundle { info["bundle-identifier"] = bundle }
        return ["tile-type": "file-tile", "tile-data": info]
    }

    func testKeepsDockOrderAndDecodesSpacesAndUnicode() throws {
        let input = try data([
            tile("file:///Applications/Visual%20Studio%20Code.app/", name: "Code", bundle: "com.example.code"),
            tile("file:///Applications/%E5%BF%AB%E6%8D%B7.app/", name: "快捷")
        ])
        let result = try DockImporter.parse(input)
        XCTAssertEqual(result.map(\.name), ["Code", "快捷"])
        XCTAssertEqual(result.map(\.path), ["/Applications/Visual Studio Code.app", "/Applications/快捷.app"])
    }

    func testIgnoresFoldersWebLinksSpacersAndRemoteFileURLs() throws {
        let input = try data([
            tile("file:///Users/test/Downloads/"), tile("https://example.com/Demo.app"),
            ["tile-type": "spacer-tile"], tile("file://remote/Applications/Demo.app"),
            tile("/Applications/Valid.app", name: "Valid")
        ])
        XCTAssertEqual(try DockImporter.parse(input).map(\.name), ["Valid"])
    }

    func testDeduplicatesByBundleIdentityAndPath() throws {
        let input = try data([
            tile("file:///Applications/One.app", name: "First", bundle: "com.test.one"),
            tile("file:///Users/test/Applications/One.app", name: "Duplicate", bundle: "com.test.one"),
            tile("file:///Applications/One.app", name: "Same path")
        ])
        XCTAssertEqual(try DockImporter.parse(input).map(\.name), ["First"])
    }

    func testMissingAppIsRetainedToPreserveSlotAndAllowLaterRecovery() throws {
        let result = try DockImporter.parse(data([tile("file:///missing/App.app", name: "Moved App")]))
        XCTAssertEqual(result.count, 1)
        XCTAssertEqual(result.first?.name, "Moved App")
    }

    func testPreferencesValueParsesLikeThePlistFile() throws {
        let tiles = [tile("file:///Applications/One.app/", name: "One", bundle: "com.test.one"), ["tile-type": "spacer-tile"]]
        XCTAssertEqual(try DockImporter.parse(persistentApps: tiles), try DockImporter.parse(data(tiles)))
        XCTAssertEqual(try DockImporter.parse(persistentApps: [] as [[String: Any]]), [])
        XCTAssertThrowsError(try DockImporter.parse(persistentApps: nil))
        XCTAssertThrowsError(try DockImporter.parse(persistentApps: "not tiles"))
    }

    func testEmptyValidDockIsDistinctFromCorruptPreferences() throws {
        XCTAssertEqual(try DockImporter.parse(data([])), [])
        XCTAssertThrowsError(try DockImporter.parse(Data("not a plist".utf8)))
        let incomplete = try PropertyListSerialization.data(fromPropertyList: [:], format: .xml, options: 0)
        XCTAssertThrowsError(try DockImporter.parse(incomplete))
    }
}

/// Panel frames are covered by the paged-presentation tests; these cover navigation and cell metrics.
final class PaletteLayoutTests: XCTestCase {
    func testVerticalNavigationUsesChosenColumnsAndClampsIncompleteRows() {
        XCTAssertEqual(PaletteLayout.nextIndex(current: 2, count: 30, vertical: 1, columns: 3), 5)
        XCTAssertEqual(PaletteLayout.nextIndex(current: 2, count: 30, vertical: 1, columns: 8), 10)
        XCTAssertEqual(PaletteLayout.nextIndex(current: 10, count: 30, vertical: -1, columns: 8), 2)
        XCTAssertEqual(PaletteLayout.nextIndex(current: 23, count: 30, vertical: 1, columns: 8), 29)
    }

    func testInvalidColumnCountsCannotBreakLayoutOrNavigation() {
        let screen = CGRect(x: 0, y: 0, width: 1000, height: 800)
        for columns in [Int.min, 0, Int.max] {
            let page = PaletteLayout.pagedPresentation(pointer: .zero, visibleFrame: screen, columns: columns, rows: 6,
                                                       iconSize: 46, iconSpacing: 8, showsAppNames: true)
            XCTAssertTrue(screen.contains(page.frame))
            let next = PaletteLayout.nextIndex(current: 0, count: 30, vertical: 1, columns: columns)
            XCTAssertEqual(next, columns <= 0 ? 1 : 29)
        }
    }

    func testKeyboardNavigationHandlesEmptyListAndIncompleteLastRow() {
        XCTAssertNil(PaletteLayout.nextIndex(current: nil, count: 0, horizontal: 1))
        XCTAssertEqual(PaletteLayout.nextIndex(current: nil, count: 23, vertical: 1), 0)
        XCTAssertEqual(PaletteLayout.nextIndex(current: 19, count: 23, vertical: 1), 22)
        XCTAssertEqual(PaletteLayout.nextIndex(current: 0, count: 23, horizontal: -1), 0)
        XCTAssertEqual(PaletteLayout.nextIndex(current: 22, count: 23, horizontal: 1), 22)
    }

    func testHiddenNamesProduceCompactCellsAndPreserveRowCount() {
        let named = PaletteLayout.metrics(columns: 8, iconSize: 32, iconSpacing: 15)
        let hidden = PaletteLayout.metrics(columns: 8, iconSize: 32, iconSpacing: 15, showsAppNames: false)
        XCTAssertLessThan(hidden.gridWidth, named.gridWidth)
        XCTAssertLessThan(hidden.contentHeight(itemCount: 30), named.contentHeight(itemCount: 30))
        XCTAssertEqual(hidden.rowCount(itemCount: 30), 4)
        XCTAssertEqual(hidden.rowCount(itemCount: 0), 1)
    }

    func testExtremeAppearanceChoicesFitScreensWhileKeepingRequestedMetrics() {
        let screen = CGRect(x: -400, y: -300, width: 400, height: 300)
        for columns in [1, 40] {
            for size in [16, 128] {
                for spacing in [0, 80] {
                    for names in [false, true] {
                        let page = PaletteLayout.pagedPresentation(pointer: CGPoint(x: -390, y: -290), visibleFrame: screen,
                                                                   columns: columns, rows: 20, iconSize: size,
                                                                   iconSpacing: spacing, showsAppNames: names)
                        XCTAssertTrue(screen.contains(page.frame))
                    }
                }
            }
        }
        let widest = PaletteLayout.metrics(columns: 40, iconSize: 128, iconSpacing: 80)
        XCTAssertGreaterThan(widest.gridWidth, screen.width)
        XCTAssertEqual(widest.iconSize, 128)
        XCTAssertEqual(widest.rowCount(itemCount: 100), 3)
    }
}

/// Activation timing itself is covered by ActivationTests against the state machine the app runs.
final class GestureTests: XCTestCase {
    func testThreeAndFourModifierChoicesRequireAllSelectedKeys() {
        XCTAssertEqual(GestureChord.controlOptionCommand.modifiers, [.control, .option, .command])
        XCTAssertEqual(GestureChord.controlOptionShiftCommand.modifiers, [.control, .option, .shift, .command])
        XCTAssertEqual(Set(GestureChord.allCases.map(\.modifiers)).count, 11)
    }

    func testClickOpeningKeepsPanelAfterReleaseEvenWithHighlightedApp() {
        // A hovered icon must not become an accidental launch when using the default.
        XCTAssertEqual(GestureOpeningMode.click.actionOnRelease(hasSelection: true), .keepOpen)
        XCTAssertEqual(GestureOpeningMode.click.actionOnRelease(hasSelection: false), .keepOpen)
    }

    func testReleaseOpeningStillLaunchesSelectionOrClosesEmptyPanel() {
        XCTAssertEqual(GestureOpeningMode.release.actionOnRelease(hasSelection: true), .openSelection)
        XCTAssertEqual(GestureOpeningMode.release.actionOnRelease(hasSelection: false), .dismiss)
    }
}

final class ConfigurationTests: XCTestCase {
    func testDefaultsRespectUserShortcutChoice() {
        let config = PaletteConfiguration()
        XCTAssertEqual(config.shortcut, .disabled)
        XCTAssertTrue(config.gestureEnabled)
        XCTAssertEqual(config.gestureChord, .commandOption)
        XCTAssertEqual(config.gestureOpeningMode, .click)
        XCTAssertFalse(config.followsDock)
        XCTAssertEqual(config.columnCount, 5)
        XCTAssertEqual(config.iconSize, 46)
        XCTAssertEqual(config.iconSpacing, 8)
        XCTAssertTrue(config.showsAppNames)
    }

    func testRoundTripPersistsIndependentOrderAndPreferences() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = ConfigurationFile(url: directory.appendingPathComponent("state.json"))
        XCTAssertNil(try file.load())
        var config = PaletteConfiguration()
        config.items = [LauncherItem(name: "B", path: "/Apps/B.app"), LauncherItem(name: "A", path: "/Apps/A.app")]
        config.gestureChord = .controlOption
        config.columnCount = 8
        config.iconSize = 128
        config.iconSpacing = 80
        config.showsAppNames = false
        for mode in GestureOpeningMode.allCases {
            config.gestureOpeningMode = mode
            try file.save(config)
            XCTAssertEqual(try file.load(), config)
        }
    }

    func testLegacyConfigurationAdoptsClickOpeningAndPreservesUserChoices() throws {
        var legacy = PaletteConfiguration()
        legacy.items = [LauncherItem(name: "B", path: "/Apps/B.app"), LauncherItem(name: "A", path: "/Apps/A.app")]
        legacy.gestureChord = .controlOption
        legacy.shortcut = .controlOptionSpace
        legacy.followsDock = true
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(legacy)) as? [String: Any])
        object.removeValue(forKey: "gestureOpeningMode")
        object.removeValue(forKey: "columnCount")
        let oldData = try JSONSerialization.data(withJSONObject: object)
        let restored = try JSONDecoder().decode(PaletteConfiguration.self, from: oldData)
        XCTAssertEqual(restored, legacy)
        XCTAssertEqual(restored.gestureOpeningMode, .click)
    }

    func testVersion011UpgradeRetainsReleaseModeAndOrderWithFiveColumns() throws {
        var legacy = PaletteConfiguration()
        legacy.items = [LauncherItem(name: "B", path: "/Apps/B.app"), LauncherItem(name: "A", path: "/Apps/A.app")]
        legacy.gestureChord = .controlOption
        legacy.gestureOpeningMode = .release
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(legacy)) as? [String: Any])
        object.removeValue(forKey: "columnCount")
        let restored = try JSONDecoder().decode(PaletteConfiguration.self, from: JSONSerialization.data(withJSONObject: object))
        XCTAssertEqual(restored, legacy)
        XCTAssertEqual(restored.columnCount, 5)
    }

    func testEveryGestureAndColumnChoiceSurvivesSaving() throws {
        for chord in GestureChord.allCases {
            for columns in PaletteLayout.columnRange {
                var config = PaletteConfiguration()
                config.gestureChord = chord
                config.columnCount = columns
                XCTAssertEqual(try JSONDecoder().decode(PaletteConfiguration.self, from: JSONEncoder().encode(config)), config)
            }
        }
    }

    func testOutOfRangeSavedColumnsAreClampedWithoutLosingApplications() throws {
        for columns in [-1, 0, 1000] {
            var config = PaletteConfiguration()
            config.items = [LauncherItem(name: "A", path: "/Apps/A.app")]
            config.columnCount = columns
            let restored = try JSONDecoder().decode(PaletteConfiguration.self, from: JSONEncoder().encode(config))
            XCTAssertEqual(restored.items, config.items)
            XCTAssertEqual(restored.columnCount, columns <= 0 ? 1 : 40)
        }
    }

    func testVersion020UpgradeKeepsActivationOrderAndExistingAppearance() throws {
        var legacy = PaletteConfiguration()
        legacy.items = [LauncherItem(name: "B", path: "/Apps/B.app"), LauncherItem(name: "A", path: "/Apps/A.app")]
        legacy.gestureChord = .controlOption
        legacy.columnCount = 8
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(legacy)) as? [String: Any])
        for key in ["iconSize", "iconSpacing", "showsAppNames"] { object.removeValue(forKey: key) }
        let restored = try JSONDecoder().decode(PaletteConfiguration.self, from: JSONSerialization.data(withJSONObject: object))
        XCTAssertEqual(restored, legacy)
    }

    func testInvalidSavedAppearanceIsClampedAndValidEndpointsSurvive() throws {
        for (size, spacing, expectedSize, expectedSpacing) in [(Int.min, Int.min, 16, 0), (16, 0, 16, 0),
                                                            (128, 80, 128, 80), (Int.max, Int.max, 128, 80)] {
            var config = PaletteConfiguration()
            config.iconSize = size
            config.iconSpacing = spacing
            config.showsAppNames = false
            let restored = try JSONDecoder().decode(PaletteConfiguration.self, from: JSONEncoder().encode(config))
            XCTAssertEqual(restored.iconSize, expectedSize)
            XCTAssertEqual(restored.iconSpacing, expectedSpacing)
            XCTAssertFalse(restored.showsAppNames)
            XCTAssertEqual(config.gridMetrics.iconSize, CGFloat(expectedSize))
            XCTAssertEqual(config.gridMetrics.spacing, CGFloat(expectedSpacing))
        }
    }

    func testCorruptReadDoesNotReplaceExistingFile() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let file = ConfigurationFile(url: directory.appendingPathComponent("state.json"))
        let original = Data("broken configuration".utf8)
        try original.write(to: file.url)
        XCTAssertThrowsError(try file.load())
        XCTAssertEqual(try Data(contentsOf: file.url), original)
    }

    private func encodedObject(_ config: PaletteConfiguration) throws -> [String: Any] {
        try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(config)) as? [String: Any])
    }

    func testSettingsFromAnotherVersionFallBackIndividuallyAndKeepTheList() throws {
        var config = PaletteConfiguration()
        config.items = [LauncherItem(name: "B", path: "/Apps/B.app"), LauncherItem(name: "A", path: "/Apps/A.app")]
        config.columnCount = 9
        config.followsDock = true
        var object = try encodedObject(config)
        object["searchScope"] = "everywhere"               // a case added by a newer version
        object["gestureOpeningMode"] = 3                    // wrong type
        object["tabSwitching"] = ["scrollEnabled": false, "scrollModifiers": ["Fn"]]
        object["placement"] = "not an object"
        object.removeValue(forKey: "shortcut")              // a field a future version stops writing
        object.removeValue(forKey: "gestureChord")
        object["someFutureSetting"] = ["nested": true]
        let restored = try JSONDecoder().decode(PaletteConfiguration.self, from: JSONSerialization.data(withJSONObject: object))
        XCTAssertEqual(restored.items, config.items)
        XCTAssertEqual(restored.columnCount, 9)
        XCTAssertTrue(restored.followsDock)
        XCTAssertEqual(restored.searchScope, .currentTab)
        XCTAssertEqual(restored.gestureOpeningMode, .click)
        XCTAssertFalse(restored.tabSwitching.scrollEnabled)
        XCTAssertEqual(restored.tabSwitching.scrollModifiers, [.control])
        XCTAssertEqual(restored.placement, PalettePlacement())
        XCTAssertEqual(restored.shortcut, .disabled)
        XCTAssertEqual(restored.gestureChord, .commandOption)
    }

    func testUnreadableLauncherListStillStopsTheLoadAndNamesTheField() throws {
        var object = try encodedObject(PaletteConfiguration())
        object["items"] = [["name": "No path"]]
        let data = try JSONSerialization.data(withJSONObject: object)
        XCTAssertThrowsError(try JSONDecoder().decode(PaletteConfiguration.self, from: data)) { error in
            XCTAssertEqual(ConfigurationFile.describe(error), "缺少字段 items[0].path。")
        }
        object["items"] = "wrong"
        XCTAssertThrowsError(try JSONDecoder().decode(PaletteConfiguration.self, from: JSONSerialization.data(withJSONObject: object))) { error in
            XCTAssertEqual(ConfigurationFile.describe(error), "字段 items 的类型不正确。")
        }
        XCTAssertThrowsError(try JSONDecoder().decode(PaletteConfiguration.self, from: Data("{".utf8))) { error in
            XCTAssertEqual(ConfigurationFile.describe(error), "文件不是有效的 JSON。")
        }
    }

    func testNewerSchemaIsRefusedWithoutTouchingTheFile() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let file = ConfigurationFile(url: directory.appendingPathComponent("state.json"))
        var object = try encodedObject(PaletteConfiguration())
        object["schemaVersion"] = 2
        let original = try JSONSerialization.data(withJSONObject: object)
        try original.write(to: file.url)
        XCTAssertThrowsError(try file.load()) { error in
            XCTAssertEqual(error as? ConfigurationFileError, .unsupportedSchema(2))
        }
        XCTAssertEqual(try Data(contentsOf: file.url), original)
    }

    func testUnreadableFileIsMovedAsideNeverDeleted() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let file = ConfigurationFile(url: directory.appendingPathComponent("state.json"))
        let original = Data("broken configuration".utf8)
        let moment = Date(timeIntervalSince1970: 1_800_000_000)
        try original.write(to: file.url)
        let first = try file.backUpUnreadableFile(now: moment)
        try original.write(to: file.url)
        let second = try file.backUpUnreadableFile(now: moment)
        XCTAssertNotEqual(first, second, "A second backup in the same second must not overwrite the first")
        XCTAssertTrue(first.lastPathComponent.hasPrefix("state.corrupt-"))
        XCTAssertEqual(try Data(contentsOf: first), original)
        XCTAssertEqual(try Data(contentsOf: second), original)
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.url.path))
    }

    func testPreviousListRoundTripsAndOlderFilesHaveNone() throws {
        var config = PaletteConfiguration()
        config.previousItems = [LauncherItem(name: "Old", path: "/Apps/Old.app")]
        XCTAssertEqual(try JSONDecoder().decode(PaletteConfiguration.self, from: JSONEncoder().encode(config)), config)
        var object = try encodedObject(config)
        object.removeValue(forKey: "previousItems")
        XCTAssertNil(try JSONDecoder().decode(PaletteConfiguration.self, from: JSONSerialization.data(withJSONObject: object)).previousItems)
    }
}
