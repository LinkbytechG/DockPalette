import AppKit
import SwiftUI
import XCTest
import DockPaletteCore
@testable import DockPalette

final class PageStripRenderingTests: XCTestCase {
    private final class Loads: @unchecked Sendable {
        private let lock = NSLock()
        private var requests = 0
        var count: Int { lock.lock(); defer { lock.unlock() }; return requests }
        func record() { lock.lock(); requests += 1; lock.unlock() }
    }

    @MainActor private final class State: ObservableObject {
        @Published var motion = PalettePageMotion(page: 1)
        let items = (0..<380).map { LauncherItem(name: "App \($0)", path: "/Synthetic/\($0).app") }
        let metrics = PaletteLayout.metrics(columns: 10, iconSize: 48, iconSpacing: 3, showsAppNames: false)
        let interaction = PaletteInteraction()
        let cache: PaletteIconCache
        let loads: Loads
        var samples: [(position: Double, loads: Int)] = []
        var size: CGSize { .init(width: metrics.gridWidth, height: metrics.contentHeight(itemCount: 80) + 12) }
        init(loads: Loads, image: CGImage) {
            self.loads = loads
            cache = PaletteIconCache(loader: { _, _ in loads.record(); return image })
        }
        func recordFrame(_ time: Double) {
            samples.append((motion.sample(at: time).position, loads.count))
            // Defer commit explicitly so the test can inspect the entire settling interval.
        }
    }

    private struct Probe: View {
        @ObservedObject var state: State
        var body: some View {
            PaletteMovingPageStrip(motion: state.motion, onFrame: state.recordFrame,
                                   strip: PalettePageStrip(items: state.items, pages: state.motion.residentPages(pageCount: 5),
                                                           capacity: 80, pageIndex: state.motion.renderAnchor,
                                                           size: state.size, metrics: state.metrics, selectedID: nil,
                                                           runningIDs: [], iconCache: state.cache, interaction: state.interaction,
                                                           region: .primary, topInset: 12, theme: .init()))
                .frame(width: state.size.width, height: state.size.height).clipped()
        }
    }

    @MainActor func testRealPageStripDoesNotLoadAnotherEightyIconsMidAnimation() async throws {
        _ = NSApplication.shared
        let context = try XCTUnwrap(CGContext(data: nil, width: 96, height: 96, bitsPerComponent: 8,
                                              bytesPerRow: 96 * 4, space: CGColorSpaceCreateDeviceRGB(),
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 96, height: 96))
        let loads = Loads()
        let state = State(loads: loads, image: try XCTUnwrap(context.makeImage()))
        let window = NSWindow(contentRect: CGRect(origin: .zero, size: state.size),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.alphaValue = 0
        defer { window.close() }
        let host = NSHostingView(rootView: Probe(state: state))
        window.contentView = host
        window.orderBack(nil)
        host.layoutSubtreeIfNeeded()
        for _ in 0..<100 {
            if loads.count >= 240 { break }
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        XCTAssertEqual(loads.count, 240, "Current page and its two neighbors are fully mounted before moving")
        state.motion.move(to: 2, at: Date.timeIntervalSinceReferenceDate + 0.1, pageCount: 5)
        try await Task.sleep(nanoseconds: 1_100_000_000)
        let moving = state.samples.filter { $0.position > 1.05 && $0.position < 1.98 }
        XCTAssertGreaterThan(moving.count, 3, "Exercise real intermediate animation frames")
        XCTAssertTrue(moving.allSatisfy { $0.loads == 240 }, "No new page/icon requests at the halfway boundary")
        XCTAssertEqual(loads.count, 240)
        var finished = state.motion
        XCTAssertTrue(finished.finishIfSettled(at: Date.timeIntervalSinceReferenceDate + 2))
        state.motion = finished
        for _ in 0..<100 {
            if loads.count >= 320 { break }
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        XCTAssertEqual(loads.count, 320, "Only after committing may the next 80-icon neighbor be prepared")
    }
}
