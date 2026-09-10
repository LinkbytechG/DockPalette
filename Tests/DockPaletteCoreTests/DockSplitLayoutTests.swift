import XCTest
@testable import DockPaletteCore

final class DockSplitLayoutTests: XCTestCase {
    func testWholeRowsFitBothSectionsAcrossScreenSizesAndExtremeSettings() {
        for screen in [CGRect(x: -400, y: -300, width: 400, height: 300), CGRect(x: 0, y: 0, width: 1440, height: 850),
                       CGRect(x: -1920, y: 80, width: 1920, height: 1040)] {
            for rows in [1, 7, 20] {
                for size in [16, 66, 128] {
                    for spacing in [0, 5, 80] {
                        for names in [false, true] {
                            let page = PaletteLayout.pagedPresentation(pointer: .zero, visibleFrame: screen, columns: 8,
                                                                      rows: rows, iconSize: size, iconSpacing: spacing,
                                                                      showsAppNames: names, supportsDockSplit: true)
                            let layout = PaletteDockLayout(contentHeight: page.frame.height - PaletteDockLayout.panelChrome, metrics: page.metrics)
                            XCTAssertTrue(screen.contains(page.frame))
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

    func testNormalPanelUsesSixtyFortySplitAndPreservesIconSize() {
        let metrics = PaletteLayout.metrics(columns: 8, iconSize: 66, iconSpacing: 5, showsAppNames: false)
        let layout = PaletteDockLayout(contentHeight: 716, metrics: metrics)
        XCTAssertEqual(layout.fixedHeight / (layout.fixedHeight + layout.runningHeight), 0.6, accuracy: 0.001)
        XCTAssertEqual(layout.metrics, metrics)
        XCTAssertEqual(layout.fixedRows, 4)
        XCTAssertEqual(layout.runningRows, 2)
    }

    func testKeyboardMovesAcrossDividerWithoutLosingColumnOrLeavingListBounds() {
        typealias Selection = PaletteDockNavigation.Selection
        XCTAssertEqual(PaletteDockNavigation.next(current: Selection(region: .primary, index: 38), fixedCount: 40, runningCount: 3, vertical: 1, columns: 8), Selection(region: .running, index: 2))
        XCTAssertEqual(PaletteDockNavigation.next(current: Selection(region: .running, index: 2), fixedCount: 40, runningCount: 3, vertical: -1, columns: 8), Selection(region: .primary, index: 34))
        XCTAssertEqual(PaletteDockNavigation.next(current: Selection(region: .primary, index: 39), fixedCount: 40, runningCount: 0, horizontal: 1, columns: 8), Selection(region: .primary, index: 39))
        XCTAssertEqual(PaletteDockNavigation.next(current: Selection(region: .running, index: 2), fixedCount: 40, runningCount: 3, horizontal: 1, columns: 8), Selection(region: .running, index: 2))
    }
}
