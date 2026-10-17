import AppKit
import XCTest
import DockPaletteCore
@testable import DockPalette

/// Every store here uses a temporary directory and a scripted Dock; nothing reads or writes the user's live settings.
final class ApplicationStoreTests: XCTestCase {
    private enum ScriptedFailure: LocalizedError {
        case unavailable
        var errorDescription: String? { "读取失败。" }
    }

    @MainActor private final class Dock {
        var result: Result<[LauncherItem], Error> = .success([])
    }

    private static let finder = LauncherItem(name: "访达", path: "/System/Library/CoreServices/Finder.app", bundleIdentifier: "com.apple.finder")
    private static let a = LauncherItem(name: "A", path: "/Apps/A.app", bundleIdentifier: "test.a")
    private static let b = LauncherItem(name: "B", path: "/Apps/B.app", bundleIdentifier: "test.b")
    private static let c = LauncherItem(name: "C", path: "/Apps/C.app", bundleIdentifier: "test.c")

    private var directory: URL!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("DockPaletteStoreTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private var stateURL: URL { directory.appendingPathComponent("state.json") }

    @MainActor private func makeStore(_ dock: Dock, own: String? = "local.test.DockPalette") -> ApplicationStore {
        ApplicationStore(environment: StoreEnvironment(
            dataDirectory: directory,
            readDock: { try dock.result.get() },
            loadCatalog: { _, _ in AppCatalogSnapshot(items: [], source: "测试") },
            ownBundleIdentifier: own,
            monitorsSystem: false,
            saveDelay: 60,
            catalogTimeout: 60))
    }

    private func save(_ configuration: PaletteConfiguration) throws {
        try ConfigurationFile(url: stateURL).save(configuration)
    }

    private func saved() throws -> PaletteConfiguration {
        try XCTUnwrap(ConfigurationFile(url: stateURL).load())
    }

    @MainActor func testUnreadableFileIsNeverOverwrittenWhileTheAppRuns() throws {
        let original = Data(#"{"items": "broken"}"#.utf8)
        try original.write(to: stateURL)
        let dock = Dock()
        dock.result = .success([Self.a])
        let store = makeStore(dock)
        XCTAssertTrue(store.configurationReadFailed)
        XCTAssertFalse(store.isFirstLaunch)
        XCTAssertTrue(store.message?.contains("字段 items") == true, "The message names the unreadable field")
        store.setColumnCount(9)
        store.reimportDock()
        store.flushPendingSave()
        XCTAssertEqual(try Data(contentsOf: stateURL), original)
    }

    @MainActor func testStartingOverBacksUpTheUnreadableFileAndSavesAgain() throws {
        let original = Data("not json".utf8)
        try original.write(to: stateURL)
        let dock = Dock()
        dock.result = .success([Self.a])
        let store = makeStore(dock)
        store.backUpUnreadableConfigurationAndStartOver()
        XCTAssertFalse(store.configurationReadFailed)
        XCTAssertEqual(try saved().items, [Self.finder, Self.a])
        let backups = try FileManager.default.contentsOfDirectory(atPath: directory.path).filter { $0.hasPrefix("state.corrupt-") }
        XCTAssertEqual(backups.count, 1)
        XCTAssertEqual(try Data(contentsOf: directory.appendingPathComponent(backups[0])), original)
        store.setColumnCount(9)
        store.flushPendingSave()
        XCTAssertEqual(try saved().columnCount, 9)
    }

    @MainActor func testFollowingDockKeepsTheListWhenReadingFailsOrTheDockIsEmpty() throws {
        var config = PaletteConfiguration()
        config.items = [Self.a, Self.b]
        config.followsDock = true
        try save(config)
        let dock = Dock()
        dock.result = .failure(ScriptedFailure.unavailable)
        let store = makeStore(dock)
        let start = Date()
        store.refreshDockIfNeeded(now: start)
        XCTAssertEqual(store.items, [Self.a, Self.b])
        let failure = try XCTUnwrap(store.message)
        XCTAssertTrue(failure.contains("已保留现有列表"))
        // The same failure is shown once, then retried with growing intervals.
        store.message = nil
        store.refreshDockIfNeeded(now: start.addingTimeInterval(1))
        XCTAssertNil(store.message)
        store.refreshDockIfNeeded(now: start.addingTimeInterval(4))
        XCTAssertNil(store.message, "An unchanged failure must not rewrite the banner")

        // A reset or rebuilt Dock with no pinned apps must not wipe the list.
        dock.result = .success([])
        store.refreshDockIfNeeded(now: start.addingTimeInterval(120))
        XCTAssertEqual(store.items, [Self.a, Self.b])
        XCTAssertTrue(store.message?.contains("没有找到可导入的应用") == true)

        dock.result = .success([Self.c])
        store.refreshDockIfNeeded(now: start.addingTimeInterval(240))
        XCTAssertEqual(store.items, [Self.finder, Self.c])
        XCTAssertEqual(store.previousItems, [Self.a, Self.b])
        XCTAssertNil(store.message, "Recovering clears the sync failure")
        store.flushPendingSave()
        XCTAssertEqual(try saved().previousItems, [Self.a, Self.b])

        store.restorePreviousItems()
        XCTAssertEqual(store.items, [Self.a, Self.b])
        XCTAssertEqual(store.previousItems, [Self.finder, Self.c], "Restoring can itself be undone")
        XCTAssertFalse(store.configuration.followsDock, "Following would otherwise undo the restore on the next sync")
        store.refreshDockIfNeeded(now: start.addingTimeInterval(360))
        XCTAssertEqual(store.items, [Self.a, Self.b])
    }

    @MainActor func testManualImportAndFollowingRefuseAnEmptyDockButFirstLaunchStillStarts() throws {
        let dock = Dock()
        let first = makeStore(dock)
        XCTAssertTrue(first.isFirstLaunch)
        XCTAssertEqual(first.items, [Self.finder], "Nothing to protect yet, so an empty Dock still gives a starting list")
        XCTAssertEqual(try saved().items, [Self.finder], "The first import is written right away")

        var config = PaletteConfiguration()
        config.items = [Self.a, Self.b]
        try save(config)
        let store = makeStore(dock)
        store.reimportDock()
        XCTAssertEqual(store.items, [Self.a, Self.b])
        XCTAssertTrue(store.message?.contains("现有列表未改动") == true)
        store.setFollowsDock(true)
        XCTAssertFalse(store.configuration.followsDock)
        XCTAssertEqual(store.items, [Self.a, Self.b])
        XCTAssertNil(store.previousItems)
    }

    @MainActor func testEditsAreCoalescedUntilFlushedAndUnchangedValuesWriteNothing() throws {
        var config = PaletteConfiguration()
        config.items = [Self.a]
        try save(config)
        let store = makeStore(Dock())
        for size in 50...70 { store.setIconSize(size) }
        XCTAssertEqual(try saved().iconSize, PaletteLayout.defaultIconSize, "Nothing is written while edits keep arriving")
        store.flushPendingSave()
        XCTAssertEqual(try saved().iconSize, 70)
        try FileManager.default.removeItem(at: stateURL)
        store.setIconSize(70)
        store.setThemeColor(PaletteRGBColor(red: 1, green: 2, blue: 3))
        store.setThemeColor(PaletteRGBColor(red: 1, green: 2, blue: 3))
        store.flushPendingSave()
        XCTAssertEqual(try saved().theme.accent, PaletteRGBColor(red: 1, green: 2, blue: 3))
        try FileManager.default.removeItem(at: stateURL)
        store.setThemeColor(PaletteRGBColor(red: 1, green: 2, blue: 3))
        store.flushPendingSave()
        XCTAssertFalse(FileManager.default.fileExists(atPath: stateURL.path))
    }

    @MainActor func testOnlyARealBundleIdentifierExcludesDockPaletteItself() throws {
        let unidentified = LauncherItem(name: "Script App", path: "/Apps/Script.app")
        let own = LauncherItem(name: "DockPalette", path: "/Apps/DockPalette.app", bundleIdentifier: "local.test.DockPalette")
        let dock = Dock()
        dock.result = .success([unidentified, own, Self.a])
        XCTAssertEqual(makeStore(dock).items, [Self.finder, unidentified, Self.a])
        try FileManager.default.removeItem(at: stateURL)
        // An unbundled development build has no identifier of its own.
        XCTAssertEqual(makeStore(dock, own: nil).items, [Self.finder, unidentified, own, Self.a])
        XCTAssertFalse(AppBundleInfo.isSameApp(nil, as: nil))
        XCTAssertFalse(AppBundleInfo.isSameApp(nil, as: "x"))
        XCTAssertTrue(AppBundleInfo.isSameApp("x", as: "x"))
    }

    func testDataDirectoryVariableIsResolvedPredictably() {
        let home = URL(fileURLWithPath: "/Users/tester", isDirectory: true)
        func resolve(_ value: String?) -> String {
            StoreEnvironment.dataDirectory(environment: value.map { ["DOCKPALETTE_DATA_DIR": $0] } ?? [:],
                                           home: home, currentDirectory: "/work").path
        }
        XCTAssertEqual(resolve(nil), "/Users/tester/Library/Application Support/DockPalette")
        XCTAssertEqual(resolve(""), "/Users/tester/Library/Application Support/DockPalette")
        XCTAssertEqual(resolve("  \n"), "/Users/tester/Library/Application Support/DockPalette")
        XCTAssertEqual(resolve("~"), "/Users/tester")
        XCTAssertEqual(resolve("~/gui-test"), "/Users/tester/gui-test")
        XCTAssertEqual(resolve("relative/dir"), "/work/relative/dir")
        XCTAssertEqual(resolve("/tmp/a/../b"), "/tmp/b")
        XCTAssertNil(StoreEnvironment.isolatedDataPath(["DOCKPALETTE_DATA_DIR": " "]))
        XCTAssertEqual(StoreEnvironment.isolatedDataPath(["DOCKPALETTE_DATA_DIR": "/x"]), "/x")
    }

    @MainActor func testFollowingTheDockCanHideAndAddAndLeavingKeepsEverything() throws {
        var config = PaletteConfiguration()
        config.items = [Self.a]
        try save(config)
        let dock = Dock()
        dock.result = .success([Self.a, Self.b])
        let store = makeStore(dock)
        store.setFollowsDock(true)
        XCTAssertEqual(store.dockList.visible, [Self.finder, Self.a, Self.b])
        store.setDockItemHidden(Self.a, hidden: true)
        XCTAssertEqual(store.dockList.visible, [Self.finder, Self.b])
        XCTAssertEqual(store.items(for: PaletteModules.dock), [Self.finder, Self.b])
        XCTAssertEqual(store.dockList.all, [Self.finder, Self.a, Self.b], "Hidden apps stay findable by a global search")

        store.addApplications([URL(fileURLWithPath: "/System/Applications/Calculator.app")])
        let added = try XCTUnwrap(store.configuration.dockAdded.first, "Following no longer blocks adding apps")
        XCTAssertEqual(store.dockList.visible, [Self.finder, Self.b, added])
        XCTAssertTrue(store.canRemoveDockItem(added))
        XCTAssertFalse(store.canRemoveDockItem(Self.b))
        store.remove(Self.b.id)
        XCTAssertEqual(store.dockList.visible, [Self.finder, Self.b, added], "A pinned app is hidden, not removed")

        dock.result = .success([Self.b, Self.c])
        store.syncDockNow()
        XCTAssertEqual(store.dockList.visible, [Self.finder, Self.b, Self.c, added], "A sync keeps hand-added apps after the Dock's")
        store.setFollowsDock(false)
        XCTAssertFalse(store.configuration.followsDock)
        XCTAssertEqual(store.items, [Self.finder, Self.b, Self.c, added])
        store.move(added.id, to: Self.finder.id)
        XCTAssertEqual(store.dockList.visible.first, added)
        store.flushPendingSave()
        XCTAssertEqual(try saved().dockHidden, [Self.a.id])
        XCTAssertTrue(try saved().dockAdded.isEmpty)
    }

    @MainActor func testSharedSearchIndexesNeverServeAnotherList() {
        let cache = SearchIndexCache()
        XCTAssertEqual(cache.index(for: [Self.a, Self.b]).filter(query: ""), [Self.a, Self.b])
        XCTAssertEqual(cache.index(for: [Self.c]).filter(query: ""), [Self.c])
        let renamed = LauncherItem(name: "Renamed", path: Self.a.path, bundleIdentifier: Self.a.bundleIdentifier)
        XCTAssertEqual(cache.index(for: [renamed, Self.b]).filter(query: "renamed"), [renamed])
        XCTAssertEqual(cache.index(for: [Self.a, Self.b]).filter(query: "renamed"), [])
    }
}
