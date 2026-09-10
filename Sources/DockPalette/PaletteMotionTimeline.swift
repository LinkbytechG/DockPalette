import SwiftUI
import DockPaletteCore

/// The frame clock only redraws the translated page strip, and pauses when no spring is running.
struct PaletteMotionTimeline<Content: View>: View {
    let motion: PalettePageMotion
    let onFrame: (Double) -> Void
    @ViewBuilder let content: (Double) -> Content

    var body: some View {
        TimelineView(.animation(paused: !motion.isSettling)) { context in
            content(motion.sample(at: context.date.timeIntervalSinceReferenceDate).position)
                // Samples already describe the animation; don't animate between samples a second time.
                .transaction { $0.animation = nil }
                .onChange(of: context.date) { date in onFrame(date.timeIntervalSinceReferenceDate) }
        }
    }
}
