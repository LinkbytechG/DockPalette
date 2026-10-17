import XCTest
@testable import DockPaletteCore

final class DockListTests: XCTestCase {
    private let a = LauncherItem(name: "A", path: "/Applications/A.app", bundleIdentifier: "test.a")
    private let b = LauncherItem(name: "B", path: "/Applications/B.app", bundleIdentifier: "test.b")
    private let extra = LauncherItem(name: "Extra", path: "/Volumes/Tools/Extra.app", bundleIdentifier: "test.extra")

    func testFollowingTheDockAllowsHidingAndAddingButNotRemovingPinnedApps() {
        var config = PaletteConfiguration()
        config.items = [a, b]
        config.followsDock = true
        XCTAssertEqual(config.addDockItems([extra, a]), 1, "A pinned app is not added twice")
        XCTAssertEqual(config.items, [a, b], "The synced Dock list itself is untouched")
        XCTAssertEqual(config.dockAllItems, [a, b, extra])
        config.setDockItem(a.id, hidden: true)
        XCTAssertEqual(config.dockVisibleItems, [b, extra])
        XCTAssertFalse(config.canRemoveDockItem(a))
        XCTAssertFalse(config.removeDockItem(a.id))
        XCTAssertTrue(config.canRemoveDockItem(extra))

        // A new Dock sync keeps the hidden flag and the hand-added app.
        config.items = [b, a]
        XCTAssertEqual(config.dockVisibleItems, [b, extra])
        // Once the Dock pins a hand-added app, removing it would change nothing visible.
        config.items = [b, a, extra]
        XCTAssertFalse(config.canRemoveDockItem(extra))
        config.items = [b, a]
        XCTAssertTrue(config.removeDockItem(extra.id))
        XCTAssertEqual(config.dockAllItems, [b, a])
    }

    func testLeavingTheDockKeepsWhatTheTabHeldAndAnIndependentListIsFullyEditable() {
        var config = PaletteConfiguration()
        config.items = [a, b]
        config.followsDock = true
        config.addDockItems([extra])
        config.setDockItem(b.id, hidden: true)
        config.stopFollowingDock()
        XCTAssertFalse(config.followsDock)
        XCTAssertEqual(config.items, [a, b, extra])
        XCTAssertTrue(config.dockAdded.isEmpty)
        XCTAssertEqual(config.dockVisibleItems, [a, extra], "Hidden apps stay hidden")
        config.stopFollowingDock()
        XCTAssertEqual(config.items, [a, b, extra])

        XCTAssertTrue(config.canRemoveDockItem(a))
        XCTAssertTrue(config.removeDockItem(b.id))
        XCTAssertTrue(config.dockHidden.isEmpty, "Removing forgets the hidden flag")
        config.setDockItem(a.id, hidden: true)
        XCTAssertEqual(config.addDockItems([a]), 0)
        XCTAssertFalse(config.isDockItemHidden(a), "Adding a hidden app shows it again")
        XCTAssertEqual(config.items, [a, extra])
    }

    func testOlderFilesAndRoundTripsKeepTheDockList() throws {
        var config = PaletteConfiguration()
        config.items = [a, b]
        config.followsDock = true
        config.addDockItems([extra])
        config.setDockItem(a.id, hidden: true)
        XCTAssertEqual(try JSONDecoder().decode(PaletteConfiguration.self, from: JSONEncoder().encode(config)), config)

        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(config)) as? [String: Any])
        object.removeValue(forKey: "dockHidden")
        object.removeValue(forKey: "dockAdded")
        let older = try JSONDecoder().decode(PaletteConfiguration.self, from: JSONSerialization.data(withJSONObject: object))
        XCTAssertEqual(older.dockVisibleItems, [a, b], "An older file shows every pinned app, as before")
        object["dockAdded"] = "broken"
        XCTAssertThrowsError(try JSONDecoder().decode(PaletteConfiguration.self, from: JSONSerialization.data(withJSONObject: object)))
    }
}
