import XCTest
import DockPaletteCore
@testable import DockPalette

final class DockSectionsTests: XCTestCase {
    private static func apps(_ count: Int, prefix: String = "app") -> [LauncherItem] {
        (0..<count).map { LauncherItem(name: "\(prefix)\($0)", path: "/Apps/\(prefix)\($0).app") }
    }

    @MainActor private static func interaction() -> PaletteInteraction {
        let value = PaletteInteraction()
        value.replaceIndex(apps(40), moduleID: PaletteModules.dock)
        value.replaceIndex(apps(33, prefix: "run"), moduleID: PaletteModules.running)
        value.replaceIndex(apps(200, prefix: "catalog"), moduleID: PaletteModules.apps)
        let layout = PaletteLayout.pagedPresentation(pointer: .zero, visibleFrame: .init(x: 0, y: 0, width: 1200, height: 900),
                                                     columns: 8, rows: 7, iconSize: 66, iconSpacing: 5, showsAppNames: false,
                                                     supportsDockSplit: true)
        value.begin(moduleID: PaletteModules.dock, layout: layout, mode: .release, pointer: .zero)
        return value
    }

    func testRunningRefreshAndPagingDoNotChangeFixedPageOrSelection() async {
        await MainActor.run {
            let value = Self.interaction()
            value.turnPage(1, count: 40, in: .primary)
            value.selectIndex(35, in: value.filteredItems)
            let page = value.page
            let selection = value.selectedID
            value.replaceIndex(Self.apps(2, prefix: "run"), moduleID: PaletteModules.running)
            XCTAssertEqual(value.page, page)
            XCTAssertEqual(value.selectedID, selection)
            value.turnPage(1, count: 2, in: .running)
            XCTAssertEqual(value.page, page)
            XCTAssertEqual(value.runningPage, 0)
        }
    }

    func testRunningLastPageClampsAfterExitWithoutChangingFixedPage() async {
        await MainActor.run {
            let value = Self.interaction()
            value.turnPage(1, count: 40, in: .primary)
            value.turnPage(99, count: 33, in: .running)
            XCTAssertGreaterThan(value.runningPage, 0)
            value.replaceIndex([], moduleID: PaletteModules.running)
            XCTAssertEqual(value.runningPage, 0)
            XCTAssertEqual(value.page, 1)
            XCTAssertEqual(value.activeRegion, .primary)
        }
    }

    func testSearchFiltersBothSectionsAndReturnCanOpenRunningOnlyResult() async {
        await MainActor.run {
            let value = Self.interaction()
            value.turnPage(1, count: 40, in: .primary)
            value.turnPage(1, count: 33, in: .running)
            value.updateQuery("run32")
            XCTAssertTrue(value.filteredItems.isEmpty)
            XCTAssertEqual(value.runningFilteredItems.count, 1)
            XCTAssertEqual(value.page, 0)
            XCTAssertEqual(value.runningPage, 0)
            XCTAssertEqual(value.activeRegion, .running)
            var launched: String?
            value.select = { launched = $0 }
            value.open(value.runningFilteredItems[0].id)
            XCTAssertEqual(launched, value.runningFilteredItems[0].id)
            value.updateQuery("")
            XCTAssertEqual(value.filteredItems.count, 40)
            XCTAssertEqual(value.runningFilteredItems.count, 33)
            XCTAssertEqual(value.activeRegion, .primary)
        }
    }

    func testKeyboardCrossesDividerBetweenDistinctLists() async {
        await MainActor.run {
            let value = Self.interaction()
            value.replaceIndex(Self.apps(3, prefix: "run"), moduleID: PaletteModules.running)
            value.selectIndex(39, in: value.filteredItems)
            value.navigate(horizontal: 1)
            XCTAssertEqual(value.activeRegion, .running)
            XCTAssertEqual(value.selectedID, value.runningFilteredItems[0].id)
            XCTAssertNil(value.selection(in: .primary))
            XCTAssertEqual(value.selection(in: .running), value.runningFilteredItems[0].id)
            value.navigate(horizontal: -1)
            XCTAssertEqual(value.activeRegion, .primary)
            XCTAssertEqual(value.selectedID, value.filteredItems[39].id)
        }
    }

    func testAppTabRetainsFullGridAndSwitchingBackResetsBothPages() async {
        await MainActor.run {
            let value = Self.interaction()
            let fixedCapacity = value.capacity(in: .primary)
            value.turnPage(1, count: 40, in: .primary)
            value.turnPage(1, count: 33, in: .running)
            value.activateModule(PaletteModules.apps)
            XCTAssertEqual(value.filteredItems.count, 200)
            XCTAssertTrue(value.runningFilteredItems.isEmpty)
            XCTAssertGreaterThan(value.capacity, fixedCapacity)
            value.updateQuery("catalog12")
            value.activateModule(PaletteModules.dock)
            XCTAssertEqual(value.query, "")
            XCTAssertEqual(value.page, 0)
            XCTAssertEqual(value.runningPage, 0)
            XCTAssertEqual(value.filteredItems.count, 40)
            XCTAssertEqual(value.runningFilteredItems.count, 33)
        }
    }

    func testFixedDuplicatesStayExcludedEvenWhenSearchOnlyMatchesRunningMetadata() async {
        await MainActor.run {
            let value = Self.interaction()
            let fixed = LauncherItem(name: "Fixed name", path: "/Old/Fixed.app", bundleIdentifier: "example.fixed")
            let renamed = LauncherItem(name: "Running-only alias", path: "/New/Fixed.app", bundleIdentifier: "example.fixed")
            let extra = Self.apps(1, prefix: "extra")[0]
            value.replaceIndex([fixed], moduleID: PaletteModules.dock)
            value.replaceIndex([renamed, extra], moduleID: PaletteModules.running)
            XCTAssertEqual(value.runningFilteredItems, [extra])
            value.updateQuery("Running-only alias")
            XCTAssertTrue(value.filteredItems.isEmpty)
            XCTAssertTrue(value.runningFilteredItems.isEmpty)
            value.updateQuery("")
            value.replaceIndex([], moduleID: PaletteModules.dock)
            XCTAssertEqual(value.runningFilteredItems, [renamed, extra])
            value.replaceIndex([fixed, extra], moduleID: PaletteModules.dock)
            XCTAssertTrue(value.runningFilteredItems.isEmpty)
        }
    }

    func testConfiguredRowsDriveBothPagerCapacities() async {
        await MainActor.run {
            let value = Self.interaction()
            let app = PaletteLayout.pagedPresentation(pointer: .zero, visibleFrame: .init(x: 0, y: 0, width: 1400, height: 1400),
                                                      columns: 8, rows: 7, iconSize: 66, iconSpacing: 5, showsAppNames: false)
            let dockHeight = PaletteDockLayout.preferredPanelHeight(metrics: app.metrics, fixedRows: 2, runningRows: 3)
            let dock = PaletteDockLayout(contentHeight: dockHeight - PaletteDockLayout.panelChrome, metrics: app.metrics, fixedRows: 2, runningRows: 3)
            value.begin(moduleID: PaletteModules.dock, layout: app, mode: nil, pointer: .zero, dockLayout: dock)
            XCTAssertEqual(value.capacity(in: .primary), 16)
            XCTAssertEqual(value.capacity(in: .running), 24)
            value.turnPage(1, count: 40, in: .primary)
            value.turnPage(1, count: 33, in: .running)
            XCTAssertEqual(value.page, 1)
            XCTAssertEqual(value.runningPage, 1)
            value.activateModule(PaletteModules.apps)
            XCTAssertEqual(value.capacity, 56)
        }
    }
}
