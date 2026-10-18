import Foundation
import XCTest
@testable import DockPaletteCore

final class RunningAppsTests: XCTestCase {
    private let a = LauncherItem(name: "A", path: "/Apps/A.app", bundleIdentifier: "test.a")
    private let b = LauncherItem(name: "B", path: "/Apps/B.app", bundleIdentifier: "test.b")
    private let c = LauncherItem(name: "C", path: "/Apps/C.app", bundleIdentifier: "test.c")
    private let d = LauncherItem(name: "D", path: "/Apps/D.app", bundleIdentifier: "test.d")

    func testRunningListIncludesUnpinnedAppsRemovesClosedAppsAndKeepsStableOrder() {
        let first = RunningAppList.ordered([c, b, a, b], preferred: [a, b], previous: [])
        XCTAssertEqual(first, [a, b, c])
        // A quit, D launched; shuffled system enumeration must not move C ahead of B.
        let next = RunningAppList.ordered([d, c, b], preferred: [a, b], previous: first)
        XCTAssertEqual(next, [b, c, d])
        XCTAssertEqual(RunningAppList.ordered([], preferred: [a, b], previous: next), [])
    }

    func testRunningRefreshUsesCurrentMetadataAndRemovesStaleSearchResults() {
        let moved = LauncherItem(name: "New name", path: "/New/B.app", bundleIdentifier: b.bundleIdentifier)
        let next = RunningAppList.ordered([moved, c], preferred: [b], previous: [b, a])
        XCTAssertEqual(next, [moved, c])
        let index = AppSearchIndex(next)
        XCTAssertEqual(index.filter(query: "New name"), [moved])
        XCTAssertEqual(index.filter(query: "test.a"), [])
    }

    func testRunningTabMergesIntoDockWithoutLosingOtherSettings() throws {
        var old = PaletteConfiguration()
        old.items = [b, a]
        old.moduleOrder = ["apps", "running", "dock"]
        old.gestureChord = .controlOption
        old.rowCount = 7
        var colors = PaletteTabAppearance()
        colors.selectedBackground = PaletteRGBColor(red: 148, green: 33, blue: 146)
        old.tabAppearances = ["dock": colors]
        let data = try JSONEncoder().encode(old)
        var expected = old
        expected.moduleOrder = ["apps", "dock"]
        var restored = try JSONDecoder().decode(PaletteConfiguration.self, from: data)
        XCTAssertEqual(restored, expected)
        restored.moduleOrder = ["running", "apps", "dock"]
        restored.tabAppearances["running"] = colors
        let reopened = try JSONDecoder().decode(PaletteConfiguration.self, from: JSONEncoder().encode(restored))
        restored.moduleOrder = ["dock", "apps"]
        XCTAssertEqual(reopened, restored)
        XCTAssertEqual(reopened.modules.first?.id, PaletteModules.dock)
    }

    func testThreeTabsFitShortPanelsWithoutChangingNormalTabSize() {
        for available in [200.0, 280, 400, 900] {
            let height = PaletteModules.tabHeight(availableHeight: available, count: 3)
            XCTAssertLessThanOrEqual(72 + height * 3 + 12 + 12, available)
        }
        XCTAssertEqual(PaletteModules.tabHeight(availableHeight: 550, count: 3), 84)
    }

    func testTabHitAreasMatchTheDrawnRail() {
        // AppKit coordinates: y grows upwards. Three 84-point tabs start 72 points below the top.
        let size = CGSize(width: 600, height: 700)
        func point(x: Double = 580, fromTop: Double) -> CGPoint { CGPoint(x: x, y: 700 - fromTop) }
        XCTAssertNil(PaletteModules.tabIndex(at: point(fromTop: 60), size: size, count: 3), "Beside the search bar")
        XCTAssertEqual(PaletteModules.tabIndex(at: point(fromTop: 73), size: size, count: 3), 0)
        XCTAssertEqual(PaletteModules.tabIndex(at: point(fromTop: 155), size: size, count: 3), 0)
        XCTAssertNil(PaletteModules.tabIndex(at: point(fromTop: 159), size: size, count: 3), "The gap between tabs")
        XCTAssertEqual(PaletteModules.tabIndex(at: point(fromTop: 162), size: size, count: 3), 1)
        XCTAssertEqual(PaletteModules.tabIndex(at: point(fromTop: 300), size: size, count: 3), 2)
        XCTAssertNil(PaletteModules.tabIndex(at: point(fromTop: 340), size: size, count: 3), "Below the last tab")
        XCTAssertEqual(PaletteModules.tabIndex(at: point(x: 557, fromTop: 100), size: size, count: 3), 0)
        XCTAssertNil(PaletteModules.tabIndex(at: point(x: 555, fromTop: 100), size: size, count: 3), "Inside the grid card")
        XCTAssertNil(PaletteModules.tabIndex(at: point(fromTop: 100), size: size, count: 0))
    }

    func testExclusionUsesBundleIdentityOrStandardizedPathAndKeepsOtherOrder() {
        let fixed = LauncherItem(name: "Pinned", path: "/Applications/Pinned.app", bundleIdentifier: "test.pinned")
        let moved = LauncherItem(name: "Renamed", path: "/New/Pinned.app", bundleIdentifier: "test.pinned")
        let samePathWithoutID = LauncherItem(name: "Other name", path: "/Applications/Sub/../Pinned.app")
        let sameNameDifferentApp = LauncherItem(name: "Pinned", path: "/Applications/Different.app", bundleIdentifier: "test.different")
        let running = [c, moved, a, samePathWithoutID, sameNameDifferentApp]
        XCTAssertEqual(RunningAppList.excludingFixed(running, fixed: [fixed]), [c, a, sameNameDifferentApp])
        XCTAssertEqual(RunningAppList.excludingFixed(running, fixed: []), running)
        XCTAssertEqual(RunningAppList.excludingFixed([], fixed: [fixed]), [])
    }
}
