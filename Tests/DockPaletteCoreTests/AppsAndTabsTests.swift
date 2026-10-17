import XCTest
@testable import DockPaletteCore

final class AppsListTests: XCTestCase {
    private let a = LauncherItem(name: "A", path: "/Applications/A.app", bundleIdentifier: "test.a")
    private let b = LauncherItem(name: "B", path: "/Applications/B.app", bundleIdentifier: "test.b")
    private let c = LauncherItem(name: "C", path: "/Applications/C.app", bundleIdentifier: "test.c")
    private let extra = LauncherItem(name: "Extra", path: "/Volumes/Tools/Extra.app", bundleIdentifier: "test.extra")

    func testFollowShowsTheScanPlusAddedAppsAndHidingKeepsThePlace() {
        var apps = PaletteAppsConfiguration()
        XCTAssertEqual(apps.mode, .follow)
        XCTAssertEqual(apps.add([extra, a], catalog: [a, b]), 1, "An app the scan already lists is not added twice")
        XCTAssertEqual(apps.visibleItems(catalog: [a, b]), [a, b, extra])
        apps.setHidden(a.id, true)
        apps.setHidden(a.id, true)
        XCTAssertEqual(apps.hidden, [a.id])
        XCTAssertEqual(apps.visibleItems(catalog: [a, b]), [b, extra])
        XCTAssertEqual(apps.allItems(catalog: [a, b]), [a, b, extra], "Hidden apps stay in the list for a global search")
        // A new scan keeps the hidden app hidden and picks up installs and removals.
        XCTAssertEqual(apps.visibleItems(catalog: [c, a]), [c, extra])
        apps.setHidden(a.id, false)
        XCTAssertEqual(apps.visibleItems(catalog: [a, b]), [a, b, extra])
        apps.move(extra.id, to: a.id)
        XCTAssertEqual(apps.allItems(catalog: [a, b]), [a, b, extra], "A followed list keeps the scan order")
    }

    func testOnlyHandAddedAppsCanBeRemovedWhileFollowing() {
        var apps = PaletteAppsConfiguration()
        apps.add([extra], catalog: [a])
        XCTAssertFalse(apps.canRemove(a, catalog: [a]))
        XCTAssertFalse(apps.remove(a.id, catalog: [a]))
        XCTAssertTrue(apps.canRemove(extra, catalog: [a]))
        apps.setHidden(extra.id, true)
        XCTAssertTrue(apps.remove(extra.id, catalog: [a]))
        XCTAssertEqual(apps.allItems(catalog: [a]), [a])
        XCTAssertTrue(apps.hidden.isEmpty, "Removing forgets the hidden flag too")
        // Once the scan lists a hand-added app, removing it would change nothing visible.
        apps.add([extra], catalog: [a])
        XCTAssertFalse(apps.canRemove(extra, catalog: [a, extra]))
    }

    func testAnIndependentListStartsFromWhatWasShownAndOffersOnlyNewInstalls() {
        var apps = PaletteAppsConfiguration()
        apps.add([extra], catalog: [a, b])
        apps.setHidden(b.id, true)
        apps.select(mode: .independent, source: .folders, catalog: [a, b])
        XCTAssertEqual(apps.mode, .independent)
        XCTAssertEqual(apps.source, .folders)
        XCTAssertEqual(apps.items, [a, b, extra])
        XCTAssertEqual(apps.visibleItems(catalog: [a, b]), [a, extra], "Hidden apps stay hidden")
        XCTAssertTrue(apps.added.isEmpty)
        XCTAssertTrue(apps.newItems(catalog: [a, b]).isEmpty)

        apps.move(extra.id, to: a.id)
        apps.move(b.id, offset: -1)
        XCTAssertEqual(apps.items, [extra, b, a])
        XCTAssertTrue(apps.remove(a.id, catalog: [a, b]))
        XCTAssertEqual(apps.items, [extra, b])
        XCTAssertTrue(apps.newItems(catalog: [a, b]).isEmpty, "A deleted app is not offered again")

        XCTAssertEqual(apps.newItems(catalog: [a, b, c]), [c], "Installs are offered, never added on their own")
        XCTAssertEqual(apps.visibleItems(catalog: [a, b, c]), [extra])
        apps.ignoreNew(catalog: [a, b, c])
        XCTAssertTrue(apps.newItems(catalog: [a, b, c]).isEmpty)
        let d = LauncherItem(name: "D", path: "/Applications/D.app", bundleIdentifier: "test.d")
        apps.acceptNew(catalog: [a, b, c, d])
        XCTAssertEqual(apps.items, [extra, b, d])
        let moved = LauncherItem(name: "D", path: "/Applications/Utilities/D.app", bundleIdentifier: "test.d")
        XCTAssertTrue(apps.newItems(catalog: [moved]).isEmpty, "A moved app keeps its identity")
    }

    func testResyncAndLeavingAnIndependentListKeepARestorableCopy() {
        var apps = PaletteAppsConfiguration()
        apps.select(mode: .independent, source: .launchpadAndFolders, catalog: [a, b])
        apps.move(b.id, to: a.id)
        apps.setHidden(a.id, true)
        apps.resync(catalog: [])
        XCTAssertEqual(apps.items, [b, a], "An empty scan never replaces the list")
        XCTAssertNil(apps.previousItems)

        apps.resync(catalog: [a, c])
        XCTAssertEqual(apps.items, [a, c])
        XCTAssertEqual(apps.previousItems, [b, a])
        XCTAssertEqual(apps.visibleItems(catalog: [a, c]), [c], "Hidden apps stay hidden after a re-sync")

        apps.restorePrevious(catalog: [a, c])
        XCTAssertEqual(apps.items, [b, a])
        XCTAssertEqual(apps.previousItems, [a, c], "Restoring can itself be undone")

        apps.select(mode: .follow, source: .folders, catalog: [a, c])
        XCTAssertEqual(apps.mode, .follow)
        XCTAssertTrue(apps.items.isEmpty)
        XCTAssertEqual(apps.previousItems, [b, a], "Leaving an independent list keeps it")
        XCTAssertEqual(apps.allItems(catalog: [a, c]), [a, c])
        apps.restorePrevious(catalog: [a, c])
        XCTAssertEqual(apps.mode, .independent)
        XCTAssertEqual(apps.items, [b, a])
        XCTAssertNil(apps.previousItems, "A followed list has nothing of its own to back up")
        XCTAssertTrue(apps.newItems(catalog: [a, c]).isEmpty, "Apps shown while following are not offered as new")
    }

    func testOlderAndNewerFilesKeepEveryOtherSetting() throws {
        var old = PaletteConfiguration()
        old.items = [a]
        old.columnCount = 7
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(old)) as? [String: Any])
        for key in ["apps", "hiddenModules", "customModules"] { object.removeValue(forKey: key) }
        let restored = try JSONDecoder().decode(PaletteConfiguration.self, from: JSONSerialization.data(withJSONObject: object))
        XCTAssertEqual(restored.apps, PaletteAppsConfiguration(), "An older file follows the scan, as before")
        XCTAssertEqual(restored.modules.map(\.id), [PaletteModules.dock, PaletteModules.apps])
        XCTAssertEqual(restored.columnCount, 7)

        object["apps"] = ["mode": "someday", "source": "cloud", "hidden": [a.id], "items": []]
        let newer = try JSONDecoder().decode(PaletteConfiguration.self, from: JSONSerialization.data(withJSONObject: object))
        XCTAssertEqual(newer.apps.mode, .follow)
        XCTAssertEqual(newer.apps.source, .launchpadAndFolders)
        XCTAssertEqual(newer.apps.hidden, [a.id])
        XCTAssertEqual(newer.items, [a])

        object["apps"] = ["mode": "independent", "items": "broken"]
        XCTAssertThrowsError(try JSONDecoder().decode(PaletteConfiguration.self, from: JSONSerialization.data(withJSONObject: object)),
                             "An unreadable APP list stops the load instead of silently emptying it")
    }

    func testRoundTripKeepsTheAppsListAndTabs() throws {
        var config = PaletteConfiguration()
        config.apps.select(mode: .independent, source: .folders, catalog: [a, b])
        config.apps.setHidden(b.id, true)
        _ = config.addCustomModule(title: "工具", items: [extra])
        config.setModule(PaletteModules.dock, visible: false)
        let restored = try JSONDecoder().decode(PaletteConfiguration.self, from: JSONEncoder().encode(config))
        XCTAssertEqual(restored, config)
    }
}

final class TabVisibilityAndCustomTabTests: XCTestCase {
    private let a = LauncherItem(name: "A", path: "/Applications/A.app", bundleIdentifier: "test.a")

    func testAtLeastOneTabStaysAndTheRailHoldsSix() throws {
        var config = PaletteConfiguration()
        XCTAssertTrue(config.setModule(PaletteModules.dock, visible: false))
        XCTAssertEqual(config.modules.map(\.id), [PaletteModules.apps])
        XCTAssertEqual(config.allModules.map(\.id), [PaletteModules.dock, PaletteModules.apps], "Hidden tabs keep their place")
        XCTAssertFalse(config.setModule(PaletteModules.apps, visible: false), "The last shown tab stays")
        XCTAssertFalse(config.setModule("unknown", visible: true))
        XCTAssertTrue(config.setModule(PaletteModules.dock, visible: true))
        XCTAssertFalse(config.setModule(PaletteModules.dock, visible: true))

        for index in 1...4 { XCTAssertNotNil(config.addCustomModule(title: "组\(index)", items: [])) }
        XCTAssertEqual(config.modules.count, PaletteModules.maxVisible)
        let seventh = try XCTUnwrap(config.addCustomModule(title: "组7", items: []))
        XCTAssertTrue(config.hiddenModules.contains(seventh), "A tab added to a full rail starts hidden")
        XCTAssertFalse(config.setModule(seventh, visible: true))
        XCTAssertTrue(config.setModule(PaletteModules.apps, visible: false))
        XCTAssertTrue(config.setModule(seventh, visible: true))
        XCTAssertEqual(config.modules.last?.id, seventh)

        var broken = PaletteConfiguration()
        broken.hiddenModules = [PaletteModules.dock, PaletteModules.apps]
        XCTAssertEqual(broken.modules.map(\.id), [PaletteModules.dock], "A file that hides everything still shows one tab")
        XCTAssertFalse(broken.setModule(PaletteModules.dock, visible: false))
    }

    func testCustomTabsAreNamedForTheRailAndRemovedCleanly() throws {
        XCTAssertEqual(PaletteCustomModule.titleWidth("常用工具"), 8)
        XCTAssertEqual(PaletteCustomModule.titleWidth("Tools"), 5)
        XCTAssertEqual(PaletteCustomModule.titleWidth("工具 AI"), 7)
        XCTAssertEqual(PaletteCustomModule.normalizedTitle("  常用工具 "), "常用工具")
        XCTAssertNil(PaletteCustomModule.normalizedTitle("常用工具箱"))
        XCTAssertNil(PaletteCustomModule.normalizedTitle("Utilities"))
        XCTAssertNil(PaletteCustomModule.normalizedTitle("   "))

        var config = PaletteConfiguration()
        XCTAssertNil(config.addCustomModule(title: "常用工具箱", items: [a]))
        let id = try XCTUnwrap(config.addCustomModule(title: "工具", items: [a, a]))
        XCTAssertTrue(id.hasPrefix(PaletteCustomModule.idPrefix))
        XCTAssertEqual(config.customModules.first?.items, [a], "Duplicates collapse")
        XCTAssertEqual(config.modules.map(\.id), [PaletteModules.dock, PaletteModules.apps, id])
        XCTAssertFalse(config.allModules.last?.isBuiltIn ?? true)
        XCTAssertEqual(config.allModules.last?.searchPlaceholder, "搜索“工具”中的应用…")

        XCTAssertFalse(config.updateCustomModule(id, title: "", items: []))
        XCTAssertTrue(config.updateCustomModule(id, title: "AI", items: []))
        XCTAssertEqual(config.allModules.last?.title, "AI")

        config.moduleOrder = [id, PaletteModules.apps, PaletteModules.dock]
        config.tabAppearances[id] = PaletteTabAppearance()
        config.setModule(PaletteModules.apps, visible: false)
        config.setModule(PaletteModules.dock, visible: false)
        XCTAssertEqual(config.modules.map(\.id), [id])
        config.removeCustomModule(id)
        XCTAssertTrue(config.customModules.isEmpty)
        XCTAssertFalse(config.moduleOrder.contains(id))
        XCTAssertNil(config.tabAppearances[id])
        XCTAssertEqual(config.modules.map(\.id), [PaletteModules.apps], "Removing the only shown tab shows the first remaining one")

        // A custom tab missing from the saved order still appears, last.
        var unordered = PaletteConfiguration()
        unordered.customModules = [PaletteCustomModule(id: "custom-x", title: "X")]
        XCTAssertEqual(unordered.allModules.map(\.id), [PaletteModules.dock, PaletteModules.apps, "custom-x"])
        XCTAssertEqual(PaletteModules.applicationSearchSources(custom: ["custom-x"]),
                       [PaletteModules.dock, PaletteModules.running, PaletteModules.apps, "custom-x"])
    }
}
