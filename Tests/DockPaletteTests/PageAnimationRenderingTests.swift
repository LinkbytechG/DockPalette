import AppKit
import SwiftUI
import XCTest
import DockPaletteCore
@testable import DockPalette

/// Render the real timeline view in an invisible window, stepping a manual clock one 60 Hz frame at a time.
/// Each step waits for that frame to arrive, so a busy machine slows the test down instead of dropping frames.
final class PageAnimationRenderingTests: XCTestCase {
    @MainActor private final class State: ObservableObject {
        @Published var motion: PalettePageMotion
        var positions: [Double] = []
        var frames = 0
        var commits = 0
        init(start: Date) {
            var motion = PalettePageMotion()
            motion.move(to: 1, at: start.timeIntervalSinceReferenceDate, pageCount: 2)
            self.motion = motion
        }
        func finishFrame(_ time: Double) {
            frames += 1
            var next = motion
            if next.finishIfSettled(at: time) { motion = next; commits += 1 }
        }
    }

    private struct Probe: View {
        @ObservedObject var state: State
        let clock: PaletteManualFrameClock
        var body: some View {
            PaletteMotionTimeline(motion: state.motion, clock: clock, onFrame: state.finishFrame) { position in
                if #available(macOS 14, *) {
                    Color.red.frame(width: 100, height: 100).offset(x: -position * 200)
                        .onChange(of: position) { _, value in state.positions.append(value) }
                } else {
                    Color.red.frame(width: 100, height: 100).offset(x: -position * 200)
                        .onChange(of: position) { value in state.positions.append(value) }
                }
            }
        }
    }

    @MainActor private final class Harness {
        let clock = PaletteManualFrameClock(start: Date(timeIntervalSinceReferenceDate: 1_000_000))
        let state: State
        let window: NSWindow
        let host: NSHostingView<Probe>
        init() {
            _ = NSApplication.shared
            state = State(start: clock.now)
            window = NSWindow(contentRect: NSRect(x: 100, y: 100, width: 400, height: 220),
                              styleMask: [.borderless], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.alphaValue = 0
            host = NSHostingView(rootView: Probe(state: state, clock: clock))
            window.contentView = host
            window.orderBack(nil)
            host.layoutSubtreeIfNeeded()
        }

        /// Advances one frame and waits until the view has rendered it.
        func step() async -> Bool {
            let expected = state.frames + 1
            clock.advance(by: 1.0 / 60)
            let deadline = Date().addingTimeInterval(5)
            while state.frames < expected && Date() < deadline {
                host.layoutSubtreeIfNeeded()
                try? await Task.sleep(nanoseconds: 2_000_000)
            }
            return state.frames >= expected
        }
    }

    @MainActor func testFrameClockRendersIntermediatePositionsBeforeSettlingAndPauses() async throws {
        let harness = Harness()
        defer { harness.window.close() }
        var stepped = 0
        while harness.state.motion.isSettling && stepped < 180 {
            let rendered = await harness.step()
            XCTAssertTrue(rendered, "Frame \(stepped + 1) never rendered")
            guard rendered else { return }
            stepped += 1
        }
        XCTAssertFalse(harness.state.motion.isActive, "The spring must settle within three seconds of frames")
        XCTAssertEqual(harness.state.commits, 1)
        let timeline = PaletteMotionTimeline(motion: harness.state.motion, onFrame: { _ in }) { _ in EmptyView() }
        XCTAssertTrue(timeline.isPaused, "The display-linked clock must pause once nothing moves")

        // Further frames after settling neither move the strip nor commit again.
        let settledCount = harness.state.positions.count
        for _ in 0..<5 { _ = await harness.step() }
        XCTAssertEqual(harness.state.positions.count, settledCount)
        XCTAssertEqual(harness.state.commits, 1)

        let positions = harness.state.positions
        XCTAssertGreaterThan(positions.filter { $0 > 0.01 && $0 < 0.95 }.count, 3,
                             "The rendered strip must progress through intermediate positions")
        XCTAssertEqual(try XCTUnwrap(positions.last), 1, accuracy: 0.002)
        for pair in zip(positions, positions.dropFirst()) { XCTAssertGreaterThanOrEqual(pair.1, pair.0) }
    }
}
