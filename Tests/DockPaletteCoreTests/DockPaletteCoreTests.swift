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

    func testEmptyValidDockIsDistinctFromCorruptPreferences() throws {
        XCTAssertEqual(try DockImporter.parse(data([])), [])
        XCTAssertThrowsError(try DockImporter.parse(Data("not a plist".utf8)))
        let incomplete = try PropertyListSerialization.data(fromPropertyList: [:], format: .xml, options: 0)
        XCTAssertThrowsError(try DockImporter.parse(incomplete))
    }
}

final class PaletteLayoutTests: XCTestCase {
    func testAllCornersStayWithinSelectedDisplayIncludingNegativeCoordinates() {
        let screens = [CGRect(x: 0, y: 0, width: 1440, height: 875),
                       CGRect(x: -1920, y: 80, width: 1920, height: 1040),
                       CGRect(x: 200, y: -900, width: 1280, height: 850)]
        for screen in screens {
            for point in [CGPoint(x: screen.minX, y: screen.minY), CGPoint(x: screen.maxX, y: screen.maxY),
                          CGPoint(x: screen.midX, y: screen.midY), CGPoint(x: screen.maxX, y: screen.minY)] {
                for count in [0, 1, 20, 30, 39, 100] {
                    let frame = PaletteLayout.frame(itemCount: count, pointer: point, visibleFrame: screen)
                    XCTAssertTrue(screen.contains(frame), "\(count) apps at \(point): \(frame) outside \(screen)")
                    XCTAssertEqual(frame.width, 560)
                }
            }
        }
    }

    func testAddingItemsDoesNotChangeColumnCountOrPanelWidth() {
        let screen = CGRect(x: 0, y: 0, width: 2000, height: 2000)
        let twenty = PaletteLayout.frame(itemCount: 20, pointer: .zero, visibleFrame: screen)
        let thirty = PaletteLayout.frame(itemCount: 30, pointer: .zero, visibleFrame: screen)
        XCTAssertEqual(PaletteLayout.defaultColumns, 5)
        XCTAssertEqual(twenty.width, thirty.width)
        XCTAssertEqual(thirty.height - twenty.height, 196)
    }

    func testSmallScreenConstrainsBothDimensions() {
        let screen = CGRect(x: -400, y: -300, width: 400, height: 300)
        let frame = PaletteLayout.frame(itemCount: 200, pointer: CGPoint(x: -380, y: -290), visibleFrame: screen)
        XCTAssertTrue(screen.contains(frame))
    }

    func testConfigurableColumnsChangeWidthAndRowsForThirtyApps() {
        let screen = CGRect(x: 0, y: 0, width: 2000, height: 2000)
        let narrow = PaletteLayout.frame(itemCount: 30, pointer: .zero, visibleFrame: screen, columns: 3)
        let wide = PaletteLayout.frame(itemCount: 30, pointer: .zero, visibleFrame: screen, columns: 8)
        XCTAssertLessThan(narrow.width, wide.width)
        // Thirty apps use ten rows at three columns and four rows at eight columns.
        XCTAssertEqual(narrow.height - wide.height, 588)
    }

    func testEveryColumnChoiceFitsSmallAndOffsetDisplays() {
        for screen in [CGRect(x: -400, y: -300, width: 400, height: 300),
                       CGRect(x: -1920, y: 80, width: 1920, height: 1040)] {
            for columns in PaletteLayout.columnRange {
                for point in [CGPoint(x: screen.minX, y: screen.minY), CGPoint(x: screen.maxX, y: screen.maxY)] {
                    let frame = PaletteLayout.frame(itemCount: 40, pointer: point, visibleFrame: screen, columns: columns)
                    XCTAssertTrue(screen.contains(frame), "\(columns) columns: \(frame) outside \(screen)")
                }
            }
        }
    }

    func testVerticalNavigationUsesChosenColumnsAndClampsIncompleteRows() {
        XCTAssertEqual(PaletteLayout.nextIndex(current: 2, count: 30, vertical: 1, columns: 3), 5)
        XCTAssertEqual(PaletteLayout.nextIndex(current: 2, count: 30, vertical: 1, columns: 8), 10)
        XCTAssertEqual(PaletteLayout.nextIndex(current: 10, count: 30, vertical: -1, columns: 8), 2)
        XCTAssertEqual(PaletteLayout.nextIndex(current: 23, count: 30, vertical: 1, columns: 8), 29)
    }

    func testInvalidColumnCountsCannotBreakLayoutOrNavigation() {
        let screen = CGRect(x: 0, y: 0, width: 1000, height: 800)
        for columns in [Int.min, 0, Int.max] {
            XCTAssertTrue(screen.contains(PaletteLayout.frame(itemCount: 30, pointer: .zero, visibleFrame: screen, columns: columns)))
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

    func testLargerIconsAndSpacingExpandPanelWithoutChangingRows() {
        let screen = CGRect(x: 0, y: 0, width: 4000, height: 4000)
        let baseline = PaletteLayout.frame(itemCount: 10, pointer: .zero, visibleFrame: screen)
        let large = PaletteLayout.frame(itemCount: 10, pointer: .zero, visibleFrame: screen, iconSize: 128)
        let spaced = PaletteLayout.frame(itemCount: 10, pointer: .zero, visibleFrame: screen, iconSpacing: 28)
        XCTAssertGreaterThan(large.width, baseline.width)
        XCTAssertEqual(large.height - baseline.height, 164)
        XCTAssertEqual(spaced.width - baseline.width, 80)
        XCTAssertEqual(spaced.height - baseline.height, 20)
    }

    func testHiddenNamesProduceCompactCellsAndPreserveRowCount() {
        let named = PaletteLayout.metrics(columns: 8, iconSize: 32, iconSpacing: 15)
        let hidden = PaletteLayout.metrics(columns: 8, iconSize: 32, iconSpacing: 15, showsAppNames: false)
        XCTAssertLessThan(hidden.gridWidth, named.gridWidth)
        XCTAssertLessThan(hidden.contentHeight(itemCount: 30), named.contentHeight(itemCount: 30))
        XCTAssertEqual(hidden.rowCount(itemCount: 30), 4)
        XCTAssertEqual(hidden.rowCount(itemCount: 0), 1)
    }

    func testExtremeAppearanceChoicesFitScreensWhileContentRemainsScrollable() {
        let screen = CGRect(x: -400, y: -300, width: 400, height: 300)
        for columns in [1, 40] {
            for size in [16, 128] {
                for spacing in [0, 80] {
                    for names in [false, true] {
                        let frame = PaletteLayout.frame(itemCount: 100, pointer: CGPoint(x: -390, y: -290),
                                                        visibleFrame: screen, columns: columns, iconSize: size,
                                                        iconSpacing: spacing, showsAppNames: names)
                        XCTAssertTrue(screen.contains(frame))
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

final class GestureTests: XCTestCase {
    func testControlOptionRequiresItsExactKeysBeforeMovementCanSummon() {
        var machine = GestureStateMachine()
        let chosen = GestureChord.controlOption
        for wrongKeys: Set<GestureModifier> in [[.command, .option], [.control], [.control, .option, .shift]] {
            XCTAssertEqual(machine.update(chordPressed: wrongKeys == chosen.modifiers, pointer: .zero), .none)
            XCTAssertEqual(machine.update(chordPressed: wrongKeys == chosen.modifiers, pointer: CGPoint(x: 20, y: 0)), .none)
        }
        let held: Set<GestureModifier> = [.control, .option]
        XCTAssertEqual(machine.update(chordPressed: held == chosen.modifiers, pointer: .zero), .none)
        XCTAssertEqual(machine.update(chordPressed: held == chosen.modifiers, pointer: CGPoint(x: 20, y: 0)), .show)
        XCTAssertEqual(machine.update(chordPressed: false, pointer: CGPoint(x: 20, y: 0)), .finish)
    }

    func testThreeAndFourModifierChoicesRequireAllSelectedKeys() {
        XCTAssertEqual(GestureChord.controlOptionCommand.modifiers, [.control, .option, .command])
        XCTAssertEqual(GestureChord.controlOptionShiftCommand.modifiers, [.control, .option, .shift, .command])
        XCTAssertEqual(Set(GestureChord.allCases.map(\.modifiers)).count, 11)
    }

    func testClickOpeningKeepsPanelAfterReleaseEvenWithHighlightedApp() {
        var machine = GestureStateMachine()
        _ = machine.update(chordPressed: true, pointer: .zero)
        XCTAssertEqual(machine.update(chordPressed: true, pointer: CGPoint(x: 20, y: 0)), .show)
        XCTAssertEqual(machine.update(chordPressed: false, pointer: CGPoint(x: 20, y: 0)), .finish)
        // A hovered icon must not become an accidental launch when using the new default.
        XCTAssertEqual(GestureOpeningMode.click.actionOnRelease(hasSelection: true), .keepOpen)
        XCTAssertEqual(GestureOpeningMode.click.actionOnRelease(hasSelection: false), .keepOpen)
    }

    func testReleaseOpeningStillLaunchesSelectionOrClosesEmptyPanel() {
        XCTAssertEqual(GestureOpeningMode.release.actionOnRelease(hasSelection: true), .openSelection)
        XCTAssertEqual(GestureOpeningMode.release.actionOnRelease(hasSelection: false), .dismiss)
    }

    func testHoldingKeysAloneNeverOpensOrLaunches() {
        var machine = GestureStateMachine()
        XCTAssertEqual(machine.update(chordPressed: true, pointer: .zero), .none)
        XCTAssertEqual(machine.update(chordPressed: true, pointer: CGPoint(x: 3, y: 4)), .none)
        XCTAssertEqual(machine.update(chordPressed: false, pointer: .zero), .none)
    }

    func testMovementShowsOnceAndReleaseFinishesOnce() {
        var machine = GestureStateMachine()
        XCTAssertEqual(machine.update(chordPressed: true, pointer: .zero), .none)
        XCTAssertEqual(machine.update(chordPressed: true, pointer: CGPoint(x: 20, y: 0)), .show)
        XCTAssertEqual(machine.update(chordPressed: true, pointer: CGPoint(x: 40, y: 0)), .none)
        XCTAssertEqual(machine.update(chordPressed: false, pointer: CGPoint(x: 40, y: 0)), .finish)
        XCTAssertEqual(machine.update(chordPressed: false, pointer: .zero), .none)
    }

    func testEscapePreventsReleaseLaunchAndRequiresFreshChord() {
        var machine = GestureStateMachine()
        _ = machine.update(chordPressed: true, pointer: .zero)
        _ = machine.update(chordPressed: true, pointer: CGPoint(x: 20, y: 0))
        machine.cancel()
        XCTAssertEqual(machine.update(chordPressed: true, pointer: CGPoint(x: 60, y: 0)), .none)
        XCTAssertEqual(machine.update(chordPressed: false, pointer: .zero), .none)
        XCTAssertEqual(machine.update(chordPressed: true, pointer: .zero), .none)
        XCTAssertEqual(machine.update(chordPressed: true, pointer: CGPoint(x: 20, y: 0)), .show)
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
}
