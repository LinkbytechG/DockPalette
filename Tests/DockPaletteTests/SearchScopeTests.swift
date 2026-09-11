import XCTest
import DockPaletteCore
@testable import DockPalette

final class SearchScopeTests: XCTestCase {
    private static let fixed = LauncherItem(name: "Shared Fixed", path: "/Old/Shared.app", bundleIdentifier: "example.shared")
    private static let running = LauncherItem(name: "Running Only", path: "/Running.app", bundleIdentifier: "example.running")
    private static let catalog = LauncherItem(name: "Catalog Only", path: "/Catalog.app", bundleIdentifier: "example.catalog")
    private static let alias = LauncherItem(name: "Shared Alias", path: "/New/Shared.app", bundleIdentifier: "example.shared")

    @MainActor private static func interaction() -> PaletteInteraction {
        let value = PaletteInteraction()
        value.replaceIndex([fixed], moduleID: PaletteModules.dock)
        value.replaceIndex([fixed, running], moduleID: PaletteModules.running)
        value.replaceIndex([alias, catalog, running], moduleID: PaletteModules.apps)
        let app = PaletteLayout.pagedPresentation(pointer: .zero, visibleFrame: .init(x: 0, y: 0, width: 1200, height: 1000),
                                                  columns: 5, rows: 8, iconSize: 46, iconSpacing: 8, showsAppNames: true)
        let metrics = app.metrics
        let dock = PaletteDockLayout(contentHeight: PaletteDockLayout.preferredPanelHeight(metrics: metrics, fixedRows: 2, runningRows: 1)
                                     - PaletteDockLayout.panelChrome, metrics: metrics, fixedRows: 2, runningRows: 1)
        value.begin(moduleID: PaletteModules.dock, layout: app, mode: nil, pointer: .zero, dockLayout: dock)
        return value
    }

    func testDefaultStaysLocalAndGlobalFindsAppsOutsideDockWithoutChangingTheTab() async {
        await MainActor.run {
            let value = Self.interaction()
            value.updateQuery("Catalog")
            XCTAssertTrue(value.filteredItems.isEmpty)
            XCTAssertTrue(value.isSplit)
            value.updateSearchScope(.global)
            XCTAssertEqual(value.moduleID, PaletteModules.dock)
            XCTAssertEqual(value.filteredItems, [Self.catalog])
            XCTAssertTrue(value.runningFilteredItems.isEmpty)
            XCTAssertFalse(value.isSplit)
            var launched: String?
            value.select = { launched = $0 }
            value.navigate(horizontal: 1)
            value.open(value.selectedID!)
            XCTAssertEqual(launched, Self.catalog.id)
            value.updateSearchScope(.currentTab)
            XCTAssertEqual(value.query, "Catalog")
            XCTAssertNil(value.selectedID)
            XCTAssertTrue(value.filteredItems.isEmpty)
            XCTAssertTrue(value.isSplit)
        }
    }

    func testGlobalDeduplicatesByBundleAndPathAndMatchesAlternativeNames() async {
        await MainActor.run {
            let value = Self.interaction()
            value.updateSearchScope(.global)
            value.updateQuery("Shared")
            XCTAssertEqual(value.filteredItems, [Self.fixed])
            value.updateQuery("Alias")
            XCTAssertEqual(value.filteredItems, [Self.alias])
            value.replaceIndex([.init(name: "Shared Path", path: Self.fixed.path)], moduleID: PaletteModules.running)
            value.updateQuery("Shared")
            XCTAssertEqual(value.filteredItems, [Self.fixed])
            value.updateQuery("Path")
            XCTAssertEqual(value.filteredItems.count, 1)
        }
    }

    func testGlobalWorksFromBothTabsAndCatalogUpdatesInvalidateResults() async {
        await MainActor.run {
            let value = Self.interaction()
            value.updateSearchScope(.global)
            value.activateModule(PaletteModules.apps)
            value.updateQuery("Fixed")
            XCTAssertEqual(value.filteredItems, [Self.fixed])
            value.replaceIndex([], moduleID: PaletteModules.dock)
            value.replaceIndex([Self.running], moduleID: PaletteModules.running)
            XCTAssertTrue(value.filteredItems.isEmpty)
            value.updateQuery("Catalog")
            value.replaceIndex([], moduleID: PaletteModules.apps)
            XCTAssertTrue(value.filteredItems.isEmpty)
            value.replaceIndex([Self.catalog], moduleID: PaletteModules.apps)
            XCTAssertEqual(value.filteredItems, [Self.catalog])
            value.activateModule(PaletteModules.dock)
            XCTAssertEqual(value.query, "")
            XCTAssertTrue(value.isSplit)
            XCTAssertEqual(value.searchScope, .global)
        }
    }

    func testClearingGlobalSearchRestoresDockSectionsAndResetsBothPages() async {
        await MainActor.run {
            let value = Self.interaction()
            let fixedRows = value.rows
            value.updateSearchScope(.global)
            value.replaceIndex((0..<200).map { .init(name: "Result \($0)", path: "/Result\($0).app") }, moduleID: PaletteModules.apps)
            value.updateQuery("Result")
            XCTAssertGreaterThan(value.rows, fixedRows)
            value.turnPage(2, count: value.filteredItems.count)
            XCTAssertEqual(value.page, 2)
            value.updateQuery("  \n")
            XCTAssertTrue(value.isSplit)
            XCTAssertEqual(value.filteredItems, [Self.fixed])
            XCTAssertEqual(value.runningFilteredItems, [Self.running])
            XCTAssertEqual(value.rows, fixedRows)
            XCTAssertEqual(value.page, 0)
            XCTAssertEqual(value.runningPage, 0)
            XCTAssertEqual(value.activeRegion, .primary)
        }
    }

    func testGlobalSearchRowsFitTheDockWindowAtDifferentSizes() {
        for height in [220.0, 400, 750, 1200] {
            for spacing in [0, 8, 80] {
                let dock = PaletteDockLayout(contentHeight: height, metrics: PaletteLayout.metrics(iconSize: 66, iconSpacing: spacing),
                                             fixedRows: 5, runningRows: 3)
                let content = dock.metrics.contentHeight(itemCount: dock.searchRows * dock.metrics.columns)
                XCTAssertGreaterThanOrEqual(dock.searchRows, 1)
                XCTAssertLessThanOrEqual(content + 12 + 32, dock.fixedHeight + dock.runningHeight + PaletteDockLayout.dividerHeight + 0.01)
            }
        }
    }

    func testSearchScopePersistsAndMissingFieldKeepsExistingSettings() throws {
        var saved = PaletteConfiguration()
        saved.items = [Self.fixed]
        saved.columnCount = 10
        saved.dockRunningRows = 3
        saved.moduleOrder = [PaletteModules.apps, PaletteModules.dock]
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(saved)) as? [String: Any])
        json.removeValue(forKey: "searchScope")
        let restored = try JSONDecoder().decode(PaletteConfiguration.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertEqual(restored, saved)
        saved.searchScope = .global
        XCTAssertEqual(try JSONDecoder().decode(PaletteConfiguration.self, from: JSONEncoder().encode(saved)), saved)
    }
}
