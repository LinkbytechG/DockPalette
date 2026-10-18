import XCTest
@testable import DockPaletteCore

final class PageMotionTests: XCTestCase {
    func testResidentPagesStayFixedAcrossHalfwayPointAndSpringUntilCommit() {
        var motion = PalettePageMotion(page: 1)
        motion.beginDrag(at: 0, pageCount: 5)
        for translation in stride(from: 0.0, through: -570, by: -15) {
            motion.drag(translation: translation, width: 600, pageCount: 5)
            XCTAssertEqual(motion.residentPages(pageCount: 5), 0...2)
            XCTAssertFalse(motion.needsSlidingWindow)
        }
        motion.release(velocity: -200, width: 600, pageCount: 5, at: 1)
        for frame in 0...50 {
            let sample = motion.sample(at: 1 + Double(frame) / 60)
            XCTAssertGreaterThanOrEqual(sample.position, 1.95)
            XCTAssertEqual(motion.residentPages(pageCount: 5), 0...2, "Do not mount page 3 while settling")
        }
        XCTAssertTrue(motion.finishIfSettled(at: 2))
        XCTAssertEqual(motion.residentPages(pageCount: 5), 1...3)
    }

    func testRegrabReanchorsOutsideFrameClockAndDistantJumpKeepsBoundedFallback() {
        var motion = PalettePageMotion(page: 1)
        motion.move(to: 2, at: 0, pageCount: 8)
        XCTAssertEqual(motion.residentPages(pageCount: 8), 0...2)
        let before = motion.sample(at: 0.2)
        motion.beginDrag(at: 0.2, pageCount: 8)
        XCTAssertEqual(motion.sample(at: 0.2).position, before.position)
        XCTAssertEqual(motion.residentPages(pageCount: 8), 1...3)
        motion.move(to: 7, at: 0.2, pageCount: 8)
        XCTAssertTrue(motion.needsSlidingWindow)
        for frame in 0...60 {
            let position = motion.sample(at: 0.2 + Double(frame) / 60).position
            XCTAssertLessThanOrEqual(PalettePageMotion.visiblePages(position: position, pageCount: 8).count, 3)
        }
        motion.reset(page: 0)
        XCTAssertFalse(motion.needsSlidingWindow)
        XCTAssertEqual(motion.residentPages(pageCount: 8), 0...1)
    }

    private func drag(_ translation: Double, page: Int = 0, count: Int = 5) -> PalettePageMotion {
        var motion = PalettePageMotion(page: page)
        motion.beginDrag(at: 0, pageCount: count)
        motion.drag(translation: translation, width: 600, pageCount: count)
        return motion
    }

    func testDragFollowsPointerAndReleaseRetainsPositionAndVelocity() {
        var motion = drag(-210)
        XCTAssertEqual(motion.sample(at: 0).position, 0.35, accuracy: 0.00001)
        motion.release(velocity: -900, width: 600, pageCount: 5, at: 1)
        XCTAssertEqual(motion.targetPage, 1)
        XCTAssertEqual(motion.sample(at: 1).position, 0.35, accuracy: 0.00001)
        XCTAssertEqual(motion.sample(at: 1).velocity, 1.5, accuracy: 0.00001)
        let derivative = (motion.sample(at: 1.000001).position - motion.sample(at: 1).position) / 0.000001
        XCTAssertEqual(derivative, 1.5, accuracy: 0.001)
        XCTAssertTrue(motion.isSettling)
        XCTAssertFalse(motion.finishIfSettled(at: 1.1))
        var previous = 0.35
        for frame in 1...60 {
            let next = motion.sample(at: 1 + Double(frame) / 60).position
            XCTAssertGreaterThanOrEqual(next, previous)
            XCTAssertLessThanOrEqual(next, 1)
            previous = next
        }
        XCTAssertTrue(motion.finishIfSettled(at: 2))
        XCTAssertEqual(motion.sample(at: 2).position, 1)
        XCTAssertFalse(motion.isActive)
    }

    func testShortSlowDragReturnsButFastFlickWithSameDistanceTurnsPage() {
        var slow = drag(-60)
        var fast = slow
        slow.release(velocity: 0, width: 600, pageCount: 5, at: 1)
        fast.release(velocity: -900, width: 600, pageCount: 5, at: 1)
        XCTAssertEqual(slow.targetPage, 0)
        XCTAssertEqual(fast.targetPage, 1)
        XCTAssertGreaterThan(slow.sample(at: 1.1).position, 0)
        XCTAssertLessThan(slow.sample(at: 1.1).position, 0.1)
        XCTAssertGreaterThan(fast.sample(at: 1.1).position, 0.1)
    }

    func testWidePagesTurnAfterTheSameMouseDistanceAsNormalOnes() {
        func released(_ translation: Double, width: Double) -> Int {
            var motion = PalettePageMotion()
            motion.beginDrag(at: 0, pageCount: 3)
            motion.drag(translation: translation, width: width, pageCount: 3)
            motion.release(velocity: 0, width: width, pageCount: 3, at: 1)
            return motion.targetPage
        }
        // 16 columns: a slow 400-point drag used to fall short of 28% (403 points) and snap back.
        XCTAssertEqual(released(-400, width: 1440), 1)
        XCTAssertEqual(released(-150, width: 1440), 1)
        XCTAssertEqual(released(-120, width: 1440), 0, "Short drags still return")
        // The default five-column page keeps its 28% threshold (132 points).
        XCTAssertEqual(released(-120, width: 472), 0)
        XCTAssertEqual(released(-140, width: 472), 1)
    }

    func testReversingOrCancellingReturnsToOriginalPage() {
        var motion = drag(-240, page: 1)
        motion.drag(translation: -30, width: 600, pageCount: 5)
        motion.release(velocity: 500, width: 600, pageCount: 5, at: 1)
        XCTAssertEqual(motion.targetPage, 1)
        var cancelled = drag(-500, page: 1)
        cancelled.release(velocity: -1800, width: 600, pageCount: 5, at: 1, cancelled: true)
        XCTAssertEqual(cancelled.targetPage, 1)
    }

    func testEdgeResistanceIsProgressiveBoundedAndReturnsToValidPage() {
        var first = drag(60)
        let initial = abs(first.sample(at: 0).position)
        first.drag(translation: 120, width: 600, pageCount: 5)
        let second = abs(first.sample(at: 0).position)
        XCTAssertGreaterThan(second, initial)
        XCTAssertLessThan(second - initial, initial)
        first.drag(translation: 6000, width: 600, pageCount: 5)
        XCTAssertLessThan(abs(first.sample(at: 0).position), 0.32)
        first.release(velocity: 1200, width: 600, pageCount: 5, at: 1)
        XCTAssertEqual(first.targetPage, 0)
        var last = drag(-6000, page: 4)
        last.release(velocity: -1200, width: 600, pageCount: 5, at: 1)
        XCTAssertEqual(last.targetPage, 4)
        XCTAssertLessThan(last.sample(at: 1).position, 4.32)
        var middle = drag(-6000, page: 2)
        middle.release(velocity: -10000, width: 600, pageCount: 5, at: 1)
        XCTAssertEqual(middle.targetPage, 3, "A single gesture never skips multiple pages")
    }

    func testNewDragCatchesAnimationAtVisiblePositionIncludingOverscroll() {
        for translation in [-210.0, 120.0] {
            var motion = drag(translation)
            motion.release(velocity: 0, width: 600, pageCount: 5, at: 1)
            let before = motion.sample(at: 1.08).position
            motion.beginDrag(at: 1.08, pageCount: 5)
            XCTAssertEqual(motion.sample(at: 1.08).position, before, accuracy: 0.00001)
            motion.drag(translation: 0, width: 600, pageCount: 5)
            XCTAssertEqual(motion.sample(at: 1.08).position, before, accuracy: 0.00001)
            XCTAssertFalse(motion.isSettling)
        }
    }

    func testRetargetingPreservesPositionAndSpeedAndResetCancelsOldAnimation() {
        var motion = PalettePageMotion()
        motion.move(to: 1, at: 0, pageCount: 5)
        let before = motion.sample(at: 0.1)
        motion.move(to: 2, at: 0.1, pageCount: 5)
        XCTAssertEqual(motion.sample(at: 0.1), before)
        motion.reset(page: 0)
        XCTAssertFalse(motion.finishIfSettled(at: 10))
        XCTAssertEqual(motion.sample(at: 10).position, 0)
        XCTAssertEqual(motion.targetPage, 0)
    }

    func testRegionsStayIndependentAndRenderingKeepsAtMostThreePages() {
        var fixed = drag(-210)
        let running = PalettePageMotion(page: 2)
        fixed.release(velocity: -900, width: 600, pageCount: 5, at: 0)
        _ = fixed.finishIfSettled(at: 1)
        XCTAssertEqual(running.sample(at: 1).position, 2)
        for position in stride(from: -0.3, through: 10.3, by: 0.05) {
            let pages = PalettePageMotion.visiblePages(position: position, pageCount: 11)
            XCTAssertLessThanOrEqual(pages.count, 3)
            XCTAssertGreaterThanOrEqual(pages.lowerBound, 0)
            XCTAssertLessThanOrEqual(pages.upperBound, 10)
            for page in 0...10 where abs(Double(page) - position) < 1 {
                XCTAssertTrue(pages.contains(page), "Every page intersecting the viewport must be rendered")
            }
        }
    }

    func testVelocityDropsAfterPauseAndRespondsToRecentReversal() {
        var velocity = PaletteDragVelocity()
        velocity.add(position: 0, at: 0)
        velocity.add(position: -30, at: 0.03)
        velocity.add(position: -60, at: 0.06)
        XCTAssertEqual(velocity.velocity(at: 0.06), -1000, accuracy: 0.001)
        XCTAssertEqual(velocity.velocity(at: 0.2), 0)
        velocity.add(position: -60, at: 0.25)
        XCTAssertEqual(velocity.velocity(at: 0.25), 0)
        velocity.add(position: -30, at: 0.28)
        XCTAssertEqual(velocity.velocity(at: 0.28), 1000, accuracy: 0.001)
    }

    func testTouchReleaseCarriesTranslationAndRecentVelocityButNotMomentum() {
        var scroll = PaletteScrollPaging()
        _ = scroll.receive(x: 0, y: 0, phase: .began, timestamp: 0)
        _ = scroll.receive(x: -30, y: 0, phase: .changed, timestamp: 0.03)
        _ = scroll.receive(x: -30, y: 0, phase: .changed, timestamp: 0.06)
        guard case .finished(let release) = scroll.receive(x: 0, y: 0, phase: .ended, timestamp: 0.061) else {
            return XCTFail("Expected a release snapshot")
        }
        XCTAssertEqual(release.translation, -60)
        XCTAssertLessThan(release.velocity, -900)
        XCTAssertFalse(release.cancelled)
        XCTAssertEqual(scroll.receive(x: -100, y: 0, phase: .unphased, momentum: true, timestamp: 0.08), .ignored)
        _ = scroll.receive(x: -30, y: 0, phase: .began, timestamp: 1)
        guard case .finished(let stopped) = scroll.receive(x: 0, y: 0, phase: .ended, timestamp: 1.3) else {
            return XCTFail("Expected paused release")
        }
        XCTAssertEqual(stopped.velocity, 0)
    }
}
