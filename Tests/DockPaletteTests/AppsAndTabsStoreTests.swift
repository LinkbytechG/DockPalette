import AppKit
import XCTest
import DockPaletteCore
@testable import DockPalette

/// Stores here use a temporary directory, a scripted Dock and a scripted scan; nothing touches live settings.
final class AppsAndTabsStoreTests: XCTestCase {
    /// The scan the store would run in the background, scripted per source.
    private final class Catalog: @unchecked Sendable {
        private let lock = NSLock()
        private var launchpad: [LauncherItem] = []
        private var folders: [LauncherItem] = []
        private var requests: [Bool] = []
        func set(launchpad: [LauncherItem], folders: [LauncherItem]) {
            lock.lock(); self.launchpad = launchpad; self.folders = folders; lock.unlock()
        }
        var calls: [Bool] { lock.lock(); defer { lock.unlock() }; return requests }
        func load(_ includesLaunchpad: Bool) -> AppCatalogSnapshot {
            lock.lock(); defer { lock.unlock() }
            requests.append(includesLaunchpad)
            return AppCatalogSnapshot(items: includesLaunchpad ? launchpad : folders, source: includesLaunchpad ? "Launchpad + 应用目录" : "应用目录")
        }
    }

    private static let a = LauncherItem(name: "Alpha", path: "/Apps/Alpha.app", bundleIdentifier: "test.alpha")
    private static let b = LauncherItem(name: "Beta", path: "/Apps/Beta.app", bundleIdentifier: "test.beta")
    private static let c = LauncherItem(name: "Gamma", path: "/Apps/Gamma.app", bundleIdentifier: "test.gamma")
    private static let e = LauncherItem(name: "Epsilon", path: "/Apps/Epsilon.app", bundleIdentifier: "test.epsilon")
    private static let extra = LauncherItem(name: "Extra", path: "/Volumes/Tools/Extra.app", bundleIdentifier: "test.extra")

    private var directory: URL!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("DockPaletteAppsTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var config = PaletteConfiguration()
        config.items = [Self.a]
        try ConfigurationFile(url: directory.appendingPathComponent("state.json")).save(config)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    @MainActor private func makeStore(_ catalog: Catalog) -> ApplicationStore {
        ApplicationStore(environment: StoreEnvironment(
            dataDirectory: directory,
            readDock: { [] },
            loadCatalog: { _, includesLaunchpad in catalog.load(includesLaunchpad) },
            ownBundleIdentifier: "local.test.DockPalette",
            monitorsSystem: false,
            saveDelay: 60,
            catalogTimeout: 60))
    }

    @MainActor private func settle(_ store: ApplicationStore, file: StaticString = #filePath, line: UInt = #line) async throws {
        for _ in 0..<400 {
            await Task.yield()
            if !store.catalogLoading { return }
            try await Task.sleep(nanoseconds: 5_000_000)
        }
        XCTFail("The scripted scan did not finish", file: file, line: line)
    }

    private func saved() throws -> PaletteConfiguration {
        try XCTUnwrap(ConfigurationFile(url: directory.appendingPathComponent("state.json")).load())
    }

    @MainActor func testFollowingHidesAndAddsThenAnIndependentListOffersOnlyNewInstalls() async throws {
        let catalog = Catalog()
        catalog.set(launchpad: [Self.a, Self.b, Self.c], folders: [])
        let store = makeStore(catalog)
        try await settle(store)
        XCTAssertEqual(store.appsList.visible, [Self.a, Self.b, Self.c])
        XCTAssertEqual(store.items(for: PaletteModules.apps), [Self.a, Self.b, Self.c])

        store.setAppHidden(Self.b, hidden: true)
        XCTAssertEqual(store.appsList.visible, [Self.a, Self.c])
        XCTAssertEqual(store.appsList.all, [Self.a, Self.b, Self.c])
        XCTAssertFalse(store.canRemoveApp(Self.a))
        store.addAppsApplications([Self.extra])
        XCTAssertEqual(store.appsList.visible, [Self.a, Self.c, Self.extra])
        XCTAssertTrue(store.canRemoveApp(Self.extra))
        store.removeApp(Self.extra.id)
        XCTAssertEqual(store.appsList.visible, [Self.a, Self.c])

        store.selectAppsSync(mode: .independent, source: .launchpadAndFolders)
        XCTAssertEqual(store.configuration.apps.items, [Self.a, Self.b, Self.c])
        store.moveApp(Self.c.id, to: Self.a.id)
        XCTAssertEqual(store.appsList.visible, [Self.c, Self.a], "The hidden app keeps its place but stays hidden")

        catalog.set(launchpad: [Self.a, Self.b, Self.c, Self.e], folders: [])
        store.refreshCatalog(force: true)
        try await settle(store)
        XCTAssertEqual(store.appsList.new, [Self.e])
        XCTAssertEqual(store.appsList.visible, [Self.c, Self.a], "A new install is offered, not added")
        store.acceptNewApps()
        XCTAssertEqual(store.appsList.visible, [Self.c, Self.a, Self.e])
        store.removeApp(Self.e.id)
        XCTAssertTrue(store.appsList.new.isEmpty, "A deleted app is not offered again")

        store.flushPendingSave()
        XCTAssertEqual(try saved().apps, store.configuration.apps)
        XCTAssertEqual(try saved().items, [Self.a], "The Dock list is untouched")
    }

    @MainActor func testResyncWaitsForAScanWithTheChosenSourceAndNeverEmptiesTheList() async throws {
        let catalog = Catalog()
        catalog.set(launchpad: [Self.a, Self.b], folders: [Self.b, Self.a, Self.e])
        let store = makeStore(catalog)
        try await settle(store)
        store.selectAppsSync(mode: .independent, source: .launchpadAndFolders)
        store.moveApp(Self.b.id, to: Self.a.id)
        XCTAssertEqual(store.configuration.apps.items, [Self.b, Self.a])

        store.resyncApps(source: .folders)
        try await settle(store)
        XCTAssertEqual(catalog.calls.last, false, "The re-sync scanned the app folders only")
        XCTAssertEqual(store.configuration.apps.source, .folders)
        XCTAssertEqual(store.configuration.apps.items, [Self.b, Self.a, Self.e])
        XCTAssertEqual(store.configuration.apps.previousItems, [Self.b, Self.a])

        store.restorePreviousApps()
        XCTAssertEqual(store.appsList.visible, [Self.b, Self.a])

        catalog.set(launchpad: [], folders: [])
        store.resyncApps(source: .folders)
        try await settle(store)
        XCTAssertEqual(store.configuration.apps.items, [Self.b, Self.a])
        XCTAssertTrue(store.message?.contains("APP 列表未改动") == true)
    }

    @MainActor func testChangingTheFollowedSourceRescansWithIt() async throws {
        let catalog = Catalog()
        catalog.set(launchpad: [Self.c, Self.a], folders: [Self.a, Self.b])
        let store = makeStore(catalog)
        try await settle(store)
        XCTAssertEqual(store.appsList.visible, [Self.c, Self.a])
        store.selectAppsSync(mode: .follow, source: .folders)
        try await settle(store)
        XCTAssertEqual(store.appsList.visible, [Self.a, Self.b])
        XCTAssertEqual(store.catalogSource, "应用目录")
        XCTAssertEqual(catalog.calls, [true, false])
    }

    @MainActor func testTabsCanBeHiddenAddedAndRemovedWithoutLosingTheLastOne() async throws {
        let store = makeStore(Catalog())
        try await settle(store)
        XCTAssertTrue(store.addCustomModule(title: "常用", items: [Self.extra]))
        let id = try XCTUnwrap(store.configuration.customModules.first?.id)
        XCTAssertEqual(store.configuration.modules.map(\.id), [PaletteModules.dock, PaletteModules.apps, id])
        XCTAssertEqual(store.items(for: id), [Self.extra])

        store.setModule(PaletteModules.dock, visible: false)
        store.setModule(PaletteModules.apps, visible: false)
        XCTAssertEqual(store.configuration.modules.map(\.id), [id])
        store.message = nil
        store.setModule(id, visible: false)
        XCTAssertEqual(store.configuration.modules.map(\.id), [id])
        XCTAssertTrue(store.message?.contains("至少要保留") == true)

        XCTAssertFalse(store.addCustomModule(title: "很长的标签名字", items: []))
        XCTAssertEqual(store.message, ApplicationStore.customTitleRule)
        XCTAssertTrue(store.updateCustomModule(id, title: "工具", items: [Self.extra, Self.a]))
        store.moveModule(id, offset: -1)
        store.moveModule(id, offset: -1)
        XCTAssertEqual(store.configuration.allModules.map(\.id), [id, PaletteModules.dock, PaletteModules.apps])

        store.flushPendingSave()
        let reopened = try saved()
        XCTAssertEqual(reopened.customModules, store.configuration.customModules)
        XCTAssertEqual(reopened.modules.map(\.id), [id])

        store.removeCustomModule(id)
        XCTAssertTrue(store.configuration.customModules.isEmpty)
        XCTAssertEqual(store.configuration.modules.map(\.id), [PaletteModules.dock])
    }

    @MainActor func testAHiddenFixedAppShowsInTheRunningAreaAndInAGlobalSearch() {
        let pinned = LauncherItem(name: "Pinned App", path: "/Apps/Pinned.app", bundleIdentifier: "test.pinned")
        let hiddenPinned = LauncherItem(name: "Quiet App", path: "/Apps/Quiet.app", bundleIdentifier: "test.quiet")
        let other = LauncherItem(name: "Other App", path: "/Apps/Other.app", bundleIdentifier: "test.other")
        let value = PaletteInteraction()
        value.replaceIndex([pinned], moduleID: PaletteModules.dock, global: [pinned, hiddenPinned])
        value.replaceIndex([pinned, hiddenPinned, other], moduleID: PaletteModules.running)
        value.replaceIndex([], moduleID: PaletteModules.apps)
        let layout = PaletteLayout.pagedPresentation(pointer: .zero, visibleFrame: .init(x: 0, y: 0, width: 1200, height: 1000),
                                                     columns: 5, rows: 6, iconSize: 46, iconSpacing: 8, showsAppNames: true)
        value.begin(moduleID: PaletteModules.dock, layout: layout, mode: nil, pointer: .zero)
        XCTAssertEqual(value.filteredItems, [pinned])
        XCTAssertEqual(value.runningFilteredItems, [hiddenPinned, other], "Only shown fixed apps are kept out of the running area")
        value.updateSearchScope(.global)
        value.updateQuery("Quiet")
        XCTAssertEqual(value.filteredItems, [hiddenPinned])
    }

    @MainActor func testADockWithOneAreaShowsItAcrossThePanel() {
        let pinned = LauncherItem(name: "Pinned App", path: "/Apps/Pinned.app", bundleIdentifier: "test.pinned")
        let other = LauncherItem(name: "Other App", path: "/Apps/Other.app", bundleIdentifier: "test.other")
        let value = PaletteInteraction()
        value.replaceIndex([pinned], moduleID: PaletteModules.dock)
        value.replaceIndex([pinned, other], moduleID: PaletteModules.running)
        value.replaceIndex([], moduleID: PaletteModules.apps)
        let layout = PaletteLayout.pagedPresentation(pointer: .zero, visibleFrame: .init(x: 0, y: 0, width: 1200, height: 1000),
                                                     columns: 5, rows: 6, iconSize: 46, iconSpacing: 8, showsAppNames: true)
        value.begin(moduleID: PaletteModules.dock, layout: layout, mode: nil, pointer: .zero)
        XCTAssertTrue(value.isSplit)
        XCTAssertEqual(value.runningFilteredItems, [other])

        value.updateDockSections(fixed: true, running: false)
        XCTAssertFalse(value.isSplit)
        XCTAssertEqual(value.filteredItems, [pinned])
        XCTAssertTrue(value.runningFilteredItems.isEmpty)
        XCTAssertEqual(value.rows, value.dockLayout.searchRows, "The single area uses the whole panel height")

        value.updateDockSections(fixed: false, running: true)
        XCTAssertTrue(value.showsOnlyRunning)
        XCTAssertEqual(value.filteredItems, [pinned, other], "With nothing pinned above, every running app is listed")
        value.replaceIndex([pinned, other, Self.extra], moduleID: PaletteModules.running)
        XCTAssertEqual(value.filteredItems, [pinned, other, Self.extra])
        value.updateQuery("Other")
        XCTAssertEqual(value.filteredItems, [other])

        value.updateDockSections(fixed: false, running: false)
        XCTAssertTrue(value.showsFixedSection, "Hiding both areas falls back to the fixed list")
        value.updateDockSections(fixed: true, running: true)
        XCTAssertTrue(value.isSplit)
    }

    @MainActor func testDockAreaSwitchesPersistAndRefuseHidingBoth() async throws {
        let store = makeStore(Catalog())
        try await settle(store)
        store.setDockRegion(.running, visible: false)
        XCTAssertFalse(store.configuration.dockShowsRunning)
        store.message = nil
        store.setDockRegion(.primary, visible: false)
        XCTAssertTrue(store.configuration.dockShowsFixed)
        XCTAssertTrue(store.message?.contains("至少要显示一个") == true)
        store.setSearchUsesEnglishInput(true)
        store.flushPendingSave()
        XCTAssertFalse(try saved().dockShowsRunning)
        XCTAssertTrue(try saved().searchUsesEnglishInput)
    }

    @MainActor func testGlobalSearchFindsHiddenAppsAndHiddenTabsWhileTheirTabsDoNot() {
        let shown = LauncherItem(name: "Shown App", path: "/Apps/Shown.app", bundleIdentifier: "test.shown")
        let hidden = LauncherItem(name: "Hidden App", path: "/Apps/Hidden.app", bundleIdentifier: "test.hidden")
        let grouped = LauncherItem(name: "Grouped App", path: "/Apps/Grouped.app", bundleIdentifier: "test.grouped")
        let value = PaletteInteraction()
        value.replaceIndex([], moduleID: PaletteModules.dock)
        value.replaceIndex([], moduleID: PaletteModules.running)
        value.replaceIndex([shown], moduleID: PaletteModules.apps, global: [shown, hidden])
        value.replaceCustomModules([PaletteCustomModule(id: "custom-group", title: "组", items: [grouped])])
        let layout = PaletteLayout.pagedPresentation(pointer: .zero, visibleFrame: .init(x: 0, y: 0, width: 1200, height: 1000),
                                                     columns: 5, rows: 6, iconSize: 46, iconSpacing: 8, showsAppNames: true)
        value.begin(moduleID: PaletteModules.apps, layout: layout, mode: nil, pointer: .zero)
        XCTAssertEqual(value.filteredItems, [shown])
        value.updateQuery("Hidden")
        XCTAssertTrue(value.filteredItems.isEmpty, "The APP tab itself leaves hidden apps out")
        value.updateSearchScope(.global)
        XCTAssertEqual(value.filteredItems, [hidden])
        value.updateQuery("Grouped")
        XCTAssertEqual(value.filteredItems, [grouped], "Apps in any custom tab are searchable, shown or hidden")
        value.updateSearchScope(.currentTab)
        value.activateModule("custom-group")
        XCTAssertEqual(value.filteredItems, [grouped])
        value.replaceCustomModules([])
        XCTAssertTrue(value.filteredItems.isEmpty)
    }
}
