import XCTest
@testable import DockPaletteCore

final class ScrollPagingTests: XCTestCase {
    func testFingerMovementAccumulatesAndOnlyCommitsAtLift() {
        var scroll = PaletteScrollPaging()
        XCTAssertEqual(scroll.receive(x: 0, y: 0, phase: .mayBegin), .ignored)
        XCTAssertEqual(scroll.receive(x: -2, y: 0, phase: .began), .ignored)
        XCTAssertEqual(scroll.receive(x: -18, y: 2, phase: .changed), .tracking(-20))
        XCTAssertEqual(scroll.receive(x: -40, y: 1, phase: .changed), .tracking(-60))
        XCTAssertEqual(scroll.receive(x: 0, y: 0, phase: .ended), .finished(.init(translation: -60)))
        XCTAssertEqual(scroll.receive(x: 0, y: 0, phase: .ended), .ignored)
        XCTAssertFalse(scroll.isActive)
    }

    func testMomentumCannotCreateExtraPagesAndNextContactWorksImmediately() {
        var scroll = PaletteScrollPaging()
        _ = scroll.receive(x: -400, y: 0, phase: .began)
        XCTAssertEqual(scroll.receive(x: 0, y: 0, phase: .ended), .finished(.init(translation: -400)))
        for _ in 0..<20 {
            XCTAssertEqual(scroll.receive(x: -100, y: 0, phase: .unphased, momentum: true), .ignored)
        }
        XCTAssertFalse(scroll.isActive)
        XCTAssertEqual(scroll.receive(x: 70, y: 0, phase: .began), .tracking(70))
        XCTAssertEqual(scroll.receive(x: 0, y: 0, phase: .ended), .finished(.init(translation: 70)))
    }

    func testSmallMovementCancellationAndReversalReturnToCurrentPage() {
        var scroll = PaletteScrollPaging()
        _ = scroll.receive(x: -15, y: 0, phase: .began)
        XCTAssertEqual(scroll.receive(x: 0, y: 0, phase: .ended), .finished(.init(translation: -15)))
        _ = scroll.receive(x: -100, y: 0, phase: .began)
        XCTAssertEqual(scroll.receive(x: 0, y: 0, phase: .cancelled), .finished(.init(translation: -100, cancelled: true)))
        _ = scroll.receive(x: -90, y: 0, phase: .began)
        XCTAssertEqual(scroll.receive(x: 80, y: 0, phase: .changed), .tracking(-10))
        XCTAssertEqual(scroll.receive(x: 0, y: 0, phase: .ended), .finished(.init(translation: -10)))
    }

    func testVerticalGestureDoesNotBecomePagingFromHorizontalNoise() {
        var scroll = PaletteScrollPaging()
        XCTAssertEqual(scroll.receive(x: 2, y: -20, phase: .began), .ignored)
        XCTAssertEqual(scroll.receive(x: 100, y: -10, phase: .changed), .ignored)
        XCTAssertEqual(scroll.receive(x: 0, y: 0, phase: .ended), .ignored)
        XCTAssertFalse(scroll.isActive)
    }

    func testResetIgnoresGestureTailAfterTabSearchOrPanelChange() {
        var scroll = PaletteScrollPaging()
        _ = scroll.receive(x: -70, y: 0, phase: .began)
        scroll.reset()
        XCTAssertEqual(scroll.receive(x: -80, y: 0, phase: .changed), .ignored)
        XCTAssertEqual(scroll.receive(x: 0, y: 0, phase: .ended), .ignored)
        _ = scroll.receive(x: 60, y: 0, phase: .began)
        XCTAssertEqual(scroll.receive(x: 0, y: 0, phase: .ended), .finished(.init(translation: 60)))
    }

    func testUnphasedHorizontalWheelBurstCommitsOnceAfterQuietInterval() {
        var scroll = PaletteScrollPaging()
        for total in stride(from: -12.0, through: -120.0, by: -12.0) {
            XCTAssertEqual(scroll.receive(x: -12, y: 0, phase: .unphased), .tracking(total))
        }
        XCTAssertEqual(scroll.finish(), .finished(.init(translation: -120)))
        XCTAssertEqual(scroll.finish(), .ignored)
        _ = scroll.receive(x: 60, y: 0, phase: .unphased)
        XCTAssertEqual(scroll.finish(cancelled: true), .finished(.init(translation: 60, cancelled: true)))
    }
}
