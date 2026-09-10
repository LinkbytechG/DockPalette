import XCTest
@testable import DockPaletteCore

final class CompactTileTests: XCTestCase {
    func testRequestedInsetsIncludeTheDefaultIndicatorAndCompactNameLine() {
        let hidden = PaletteLayout.metrics(iconSize: 58, showsAppNames: false)
        XCTAssertEqual(hidden.tileWidth, 66)
        XCTAssertEqual(hidden.tileHeight, 72)
        XCTAssertEqual(hidden.topInset, 4)
        XCTAssertEqual(hidden.tileHeight - hidden.topInset - hidden.iconSize, 10)
        let named = PaletteLayout.metrics(iconSize: 58, showsAppNames: true)
        XCTAssertEqual(named.tileWidth, 80)
        XCTAssertEqual(named.tileHeight, 88)
        // Keep enough label width for small icons without expanding all cells to the old 96 points.
        XCTAssertEqual(PaletteLayout.metrics(iconSize: 16).tileWidth, 80)
        XCTAssertEqual(PaletteLayout.metrics(iconSize: 128).tileWidth, 136)
    }

    func testLargeIndicatorFitsAndConfigurationPreviewUsesItsSavedSize() {
        var config = PaletteConfiguration()
        config.iconSize = 58
        for names in [false, true] {
            config.showsAppNames = names
            for size in PaletteTheme.dotSizeRange {
                config.theme.setDotSize(size)
                let metrics = config.gridMetrics
                XCTAssertEqual(metrics.runningDotSize, CGFloat(size))
                XCTAssertGreaterThanOrEqual(metrics.indicatorBandHeight - CGFloat(size), 6)
                XCTAssertEqual(metrics.tileHeight, names ? max(88, 84 + CGFloat(size)) : max(72, 68 + CGFloat(size)))
            }
        }
    }

    func testCompactCellsDriveDockAndAppPageCapacityAtScreenLimit() {
        let screen = CGRect(x: 0, y: 56, width: 2270, height: 864)
        let dock = PaletteLayout.pagedPresentation(pointer: .zero, visibleFrame: screen, columns: 8, rows: 8,
                                                    iconSize: 58, iconSpacing: 5, showsAppNames: false,
                                                    supportsDockSplit: true, fixedRows: 6, runningRows: 3)
        let split = PaletteDockLayout(contentHeight: dock.frame.height - PaletteDockLayout.panelChrome,
                                      metrics: dock.metrics, fixedRows: 6, runningRows: 3)
        XCTAssertEqual(split.fixedRows, 5)
        XCTAssertEqual(split.runningRows, 3)
        XCTAssertEqual(split.metrics.tileHeight, 72)
        let app = PaletteLayout.pagedPresentation(pointer: .zero, visibleFrame: screen, columns: 8, rows: 8,
                                                  iconSize: 58, iconSpacing: 5, showsAppNames: false)
        XCTAssertEqual(app.rows, 8)
        XCTAssertEqual(app.frame.height, 781)
    }

    func testLargeDotsAndNamesFitWholeRowsOnSmallDisplays() {
        for height in [300.0, 500, 864] {
            for names in [false, true] {
                let screen = CGRect(x: 0, y: 0, width: 1200, height: height)
                let page = PaletteLayout.pagedPresentation(pointer: .zero, visibleFrame: screen, columns: 8, rows: 20,
                                                           iconSize: 128, iconSpacing: 0, showsAppNames: names,
                                                           supportsDockSplit: true, fixedRows: 20, runningRows: 20, runningDotSize: 16)
                let split = PaletteDockLayout(contentHeight: page.frame.height - PaletteDockLayout.panelChrome,
                                              metrics: page.metrics, fixedRows: 20, runningRows: 20)
                XCTAssertEqual(split.metrics.runningDotSize, 16)
                XCTAssertTrue(screen.contains(page.frame))
                for (rows, height) in [(split.fixedRows, split.fixedHeight), (split.runningRows, split.runningHeight)] {
                    XCTAssertLessThanOrEqual(split.metrics.contentHeight(itemCount: rows * split.metrics.columns)
                                             + split.headerHeight + split.gridTopInset, height + 0.001)
                }
            }
        }
    }
}
