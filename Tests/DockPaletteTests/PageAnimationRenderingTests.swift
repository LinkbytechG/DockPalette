import AppKit
import SwiftUI
import XCTest
import DockPaletteCore
@testable import DockPalette

/// Verify the actual render clock, including its pause after committing, with an invisible test window.
final class PageAnimationRenderingTests: XCTestCase {
    @MainActor private final class State: ObservableObject {
        @Published var motion: PalettePageMotion
        var positions: [Double] = []
        var commits = 0
        init() {
            var motion = PalettePageMotion()
            motion.move(to: 1, at: Date.timeIntervalSinceReferenceDate + 0.15, pageCount: 2)
            self.motion = motion
        }
        func finishFrame(_ time: Double) {
            var next = motion
            if next.finishIfSettled(at: time) { motion = next; commits += 1 }
        }
    }

    private struct Probe: View {
        @ObservedObject var state: State
        var body: some View {
            PaletteMotionTimeline(motion: state.motion, onFrame: state.finishFrame) { position in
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
        let state: State
        let window: NSWindow
        init() {
            _ = NSApplication.shared
            state = State()
            window = NSWindow(contentRect: NSRect(x: 100, y: 100, width: 400, height: 220),
                              styleMask: [.borderless], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.alphaValue = 0
            let host = NSHostingView(rootView: Probe(state: state))
            window.contentView = host
            window.orderBack(nil)
            host.layoutSubtreeIfNeeded()
        }
    }

    func testFrameClockRendersIntermediatePositionsBeforeSettlingAndPauses() async throws {
        let harness = await MainActor.run { Harness() }
        try await Task.sleep(nanoseconds: 1_100_000_000)
        let count = await MainActor.run { harness.state.positions.count }
        try await Task.sleep(nanoseconds: 120_000_000)
        let positions = await MainActor.run { () -> [Double] in
            harness.window.close()
            XCTAssertEqual(harness.state.commits, 1)
            XCTAssertFalse(harness.state.motion.isActive)
            XCTAssertEqual(harness.state.positions.count, count)
            return harness.state.positions
        }
        XCTAssertGreaterThan(positions.filter { $0 > 0.01 && $0 < 0.95 }.count, 3,
                             "The rendered strip must progress through intermediate positions")
        XCTAssertEqual(try XCTUnwrap(positions.last), 1, accuracy: 0.002)
        for pair in zip(positions, positions.dropFirst()) { XCTAssertGreaterThanOrEqual(pair.1, pair.0) }
    }
}
