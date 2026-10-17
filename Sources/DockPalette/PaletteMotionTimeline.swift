import SwiftUI
import DockPaletteCore

/// Steps frame times explicitly. Tests use it so the rendered frames do not depend on how busy the machine is.
@MainActor
final class PaletteManualFrameClock: ObservableObject {
    @Published private(set) var now: Date
    init(start: Date = Date()) { now = start }
    func advance(by seconds: TimeInterval) { now = now.addingTimeInterval(seconds) }
}

/// The frame clock only redraws the translated page strip, and pauses when no spring is running.
struct PaletteMotionTimeline<Content: View>: View {
    let motion: PalettePageMotion
    var clock: PaletteManualFrameClock? = nil
    let onFrame: (Double) -> Void
    @ViewBuilder let content: (Double) -> Content

    var isPaused: Bool { !motion.isSettling }

    var body: some View {
        if let clock {
            ManualFrames(clock: clock) { frame(at: $0) }
        } else {
            TimelineView(.animation(paused: isPaused)) { context in frame(at: context.date) }
        }
    }

    private func frame(at date: Date) -> some View {
        content(motion.sample(at: date.timeIntervalSinceReferenceDate).position)
            // Samples already describe the animation; don't animate between samples a second time.
            .transaction { $0.animation = nil }
            .onChange(of: date) { date in onFrame(date.timeIntervalSinceReferenceDate) }
    }
}

private struct ManualFrames<Content: View>: View {
    @ObservedObject var clock: PaletteManualFrameClock
    @ViewBuilder let content: (Date) -> Content
    var body: some View { content(clock.now) }
}
