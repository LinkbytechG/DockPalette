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

    func testOneDockAreaAlwaysStaysShown() throws {
        var config = PaletteConfiguration()
        XCTAssertTrue(config.showsDockRegion(.primary) && config.showsDockRegion(.running))
        XCTAssertTrue(config.setDockRegion(.running, visible: false))
        XCTAssertFalse(config.setDockRegion(.primary, visible: false), "The last shown area stays")
        XCTAssertTrue(config.dockShowsFixed)
        XCTAssertTrue(config.setDockRegion(.running, visible: true))
        XCTAssertTrue(config.setDockRegion(.primary, visible: false))
        XCTAssertFalse(config.showsDockRegion(.primary))
        XCTAssertFalse(config.searchUsesEnglishInput, "English input is opt-in")
        config.searchUsesEnglishInput = true
        XCTAssertEqual(try JSONDecoder().decode(PaletteConfiguration.self, from: JSONEncoder().encode(config)), config)

        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(PaletteConfiguration())) as? [String: Any])
        for key in ["dockShowsFixed", "dockShowsRunning", "searchUsesEnglishInput"] { object.removeValue(forKey: key) }
        let older = try JSONDecoder().decode(PaletteConfiguration.self, from: JSONSerialization.data(withJSONObject: object))
        XCTAssertTrue(older.dockShowsFixed && older.dockShowsRunning)
        XCTAssertFalse(older.searchUsesEnglishInput)
        object["dockShowsFixed"] = false
        object["dockShowsRunning"] = false
        let edited = try JSONDecoder().decode(PaletteConfiguration.self, from: JSONSerialization.data(withJSONObject: object))
        XCTAssertTrue(edited.dockShowsFixed, "A file that hides both areas still shows the fixed list")
    }

    func testDockIconIsOptInAndKeptAcrossSaves() throws {
        var config = PaletteConfiguration()
        XCTAssertFalse(config.showsDockIcon, "The app stays in the menu bar only unless asked")
        config.showsDockIcon = true
        XCTAssertEqual(try JSONDecoder().decode(PaletteConfiguration.self, from: JSONEncoder().encode(config)), config)

        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(config)) as? [String: Any])
        object.removeValue(forKey: "showsDockIcon")
        XCTAssertFalse(try JSONDecoder().decode(PaletteConfiguration.self, from: JSONSerialization.data(withJSONObject: object)).showsDockIcon)
        object["showsDockIcon"] = "yes"
        let damaged = try JSONDecoder().decode(PaletteConfiguration.self, from: JSONSerialization.data(withJSONObject: object))
        XCTAssertFalse(damaged.showsDockIcon, "A damaged value falls back to the default without losing the file")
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
