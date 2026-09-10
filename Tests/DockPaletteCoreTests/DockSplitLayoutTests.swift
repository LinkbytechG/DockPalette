import XCTest
@testable import DockPaletteCore

final class DockSplitLayoutTests: XCTestCase {
    func testWholeRowsFitBothSectionsAcrossScreenSizesAndExtremeSettings() {
        for screen in [CGRect(x: -400, y: -300, width: 400, height: 300), CGRect(x: 0, y: 0, width: 1440, height: 850),
                       CGRect(x: -1920, y: 80, width: 1920, height: 1040)] {
            for (fixed, running) in [(1, 1), (4, 2), (2, 7), (20, 1), (1, 20), (20, 20)] {
                for size in [16, 66, 128] {
                    for spacing in [0, 5, 80] {
                        for names in [false, true] {
                            let page = PaletteLayout.pagedPresentation(pointer: .zero, visibleFrame: screen, columns: 8,
                                                                      rows: 7, iconSize: size, iconSpacing: spacing,
                                                                      showsAppNames: names, supportsDockSplit: true, fixedRows: fixed, runningRows: running)
                            let layout = PaletteDockLayout(contentHeight: page.frame.height - PaletteDockLayout.panelChrome, metrics: page.metrics, fixedRows: fixed, runningRows: running)
                            XCTAssertTrue(screen.contains(page.frame))
                            XCTAssertLessThanOrEqual(layout.fixedRows, fixed)
                            XCTAssertLessThanOrEqual(layout.runningRows, running)
                            XCTAssertEqual(layout.fixedHeight + layout.runningHeight + PaletteDockLayout.dividerHeight + PaletteDockLayout.panelChrome, page.frame.height, accuracy: 0.001)
                            for (height, count) in [(layout.fixedHeight, layout.fixedRows), (layout.runningHeight, layout.runningRows)] {
                                let grid = layout.metrics.contentHeight(itemCount: count * layout.metrics.columns)
                                XCTAssertLessThanOrEqual(grid + layout.headerHeight + layout.gridTopInset, height + 0.001)
                            }
                            XCTAssertLessThanOrEqual(layout.metrics.gridWidth, page.frame.width - PaletteLayout.tabRailWidth - 40)
                        }
                    }
                }
            }
        }
    }

    func testRequestedRowsSetIndependentCapacitiesAndPanelHeight() {
        let metrics = PaletteLayout.metrics(columns: 8, iconSize: 66, iconSpacing: 5, showsAppNames: false)
        for (fixed, running) in [(4, 2), (2, 4), (1, 1), (20, 20)] {
            let height = PaletteDockLayout.preferredPanelHeight(metrics: metrics, fixedRows: fixed, runningRows: running)
            let layout = PaletteDockLayout(contentHeight: height - PaletteDockLayout.panelChrome, metrics: metrics, fixedRows: fixed, runningRows: running)
            XCTAssertEqual(layout.metrics, metrics)
            XCTAssertEqual(layout.fixedRows, fixed)
            XCTAssertEqual(layout.runningRows, running)
            XCTAssertEqual(layout.fixedHeight, metrics.contentHeight(itemCount: fixed * 8) + 40)
            XCTAssertEqual(layout.runningHeight, metrics.contentHeight(itemCount: running * 8) + 40)
        }
    }

    func testAppHeightIsIndependentOfDockRowSettingsAndResizePreservesTopEdge() {
        let screen = CGRect(x: -1200, y: -300, width: 1200, height: 1500)
        func frame(split: Bool, fixed: Int, running: Int) -> CGRect {
            PaletteLayout.pagedPresentation(pointer: .zero, visibleFrame: screen, columns: 8, rows: 7, iconSize: 66,
                                             iconSpacing: 5, showsAppNames: false, supportsDockSplit: split,
                                             fixedRows: fixed, runningRows: running).frame
        }
        XCTAssertEqual(frame(split: false, fixed: 1, running: 1), frame(split: false, fixed: 20, running: 20))
        XCTAssertLessThan(frame(split: true, fixed: 1, running: 1).height, frame(split: true, fixed: 4, running: 2).height)
        let old = CGRect(x: -900, y: 300, width: 700, height: 500)
        let resized = PaletteLayout.resizedFrame(old, size: CGSize(width: 700, height: 700), visibleFrame: screen)
        XCTAssertEqual(resized.maxY, old.maxY)
        XCTAssertEqual(resized.midX, old.midX)
        XCTAssertTrue(screen.contains(PaletteLayout.resizedFrame(old, size: CGSize(width: 4000, height: 4000), visibleFrame: screen)))
    }

    func testSeparateRowCountsMigratePersistAndClamp() throws {
        var original = PaletteConfiguration()
        original.columnCount = 8
        original.rowCount = 7
        original.iconSize = 66
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(original)) as? [String: Any])
        json.removeValue(forKey: "dockFixedRows")
        json.removeValue(forKey: "dockRunningRows")
        let restored = try JSONDecoder().decode(PaletteConfiguration.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertEqual(restored, original)
        XCTAssertEqual(restored.dockFixedRows, 4)
        XCTAssertEqual(restored.dockRunningRows, 2)
        for (fixed, running, expectedFixed, expectedRunning) in [(9, 3, 9, 3), (Int.min, Int.max, 1, 20), (Int.max, Int.min, 20, 1)] {
            original.dockFixedRows = fixed
            original.dockRunningRows = running
            let saved = try JSONDecoder().decode(PaletteConfiguration.self, from: JSONEncoder().encode(original))
            XCTAssertEqual(saved.dockFixedRows, expectedFixed)
            XCTAssertEqual(saved.dockRunningRows, expectedRunning)
            XCTAssertEqual(saved.rowCount, 7)
        }
    }

    func testKeyboardMovesAcrossDividerWithoutLosingColumnOrLeavingListBounds() {
        typealias Selection = PaletteDockNavigation.Selection
        XCTAssertEqual(PaletteDockNavigation.next(current: Selection(region: .primary, index: 38), fixedCount: 40, runningCount: 3, vertical: 1, columns: 8), Selection(region: .running, index: 2))
        XCTAssertEqual(PaletteDockNavigation.next(current: Selection(region: .running, index: 2), fixedCount: 40, runningCount: 3, vertical: -1, columns: 8), Selection(region: .primary, index: 34))
        XCTAssertEqual(PaletteDockNavigation.next(current: Selection(region: .primary, index: 39), fixedCount: 40, runningCount: 0, horizontal: 1, columns: 8), Selection(region: .primary, index: 39))
        XCTAssertEqual(PaletteDockNavigation.next(current: Selection(region: .running, index: 2), fixedCount: 40, runningCount: 3, horizontal: 1, columns: 8), Selection(region: .running, index: 2))
    }
}
