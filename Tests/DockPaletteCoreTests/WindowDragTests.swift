import XCTest
@testable import DockPaletteCore

final class WindowDragTests: XCTestCase {
    func testOnlyLogoTopMarginAndFooterStartWindowMoves() {
        let size = CGSize(width: 562, height: 550)
        for point in [CGPoint(x: 200, y: 20), CGPoint(x: 200, y: 545), CGPoint(x: 35, y: 518)] {
            XCTAssertTrue(PaletteWindowDrag.canStart(at: point, size: size))
        }
        // Search editor, settings, app grid, page buttons, tabs and points outside the panel.
        for point in [CGPoint(x: 200, y: 518), CGPoint(x: 485, y: 518), CGPoint(x: 200, y: 200),
                      CGPoint(x: 280, y: 64), CGPoint(x: 540, y: 430), CGPoint(x: -1, y: 20), CGPoint(x: 20, y: 551)] {
            XCTAssertFalse(PaletteWindowDrag.canStart(at: point, size: size))
        }
    }

    func testMoveUsesOriginalFrameAndScreenDeltaAcrossNegativeCoordinates() {
        let frame = CGRect(x: -100, y: -600, width: 562, height: 550)
        let start = CGPoint(x: 100, y: -580)
        XCTAssertEqual(PaletteWindowDrag.origin(initialFrame: frame, startPointer: start,
                                               currentPointer: CGPoint(x: 220, y: -490)), CGPoint(x: 20, y: -510))
        XCTAssertEqual(PaletteWindowDrag.origin(initialFrame: frame, startPointer: start,
                                               currentPointer: start), frame.origin)
    }
}
