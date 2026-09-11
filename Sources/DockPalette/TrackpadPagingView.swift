import AppKit
import SwiftUI
import DockPaletteCore

/// Observe scrolls over the grid without intercepting the icons' mouse clicks or drag gestures.
struct TrackpadPagingView: NSViewRepresentable {
    struct ContextID: Equatable {
        let presentation: UUID
        let module: String
        let query: String
        let contentRevision: UUID
    }
    let contextID: ContextID
    let enabled: Bool
    let tabSwitching: PaletteTabSwitching
    let update: (PaletteScrollPaging.Update) -> Void

    func makeNSView(context: Context) -> ScrollObserver { ScrollObserver() }
    func updateNSView(_ view: ScrollObserver, context: Context) {
        if view.contextID != contextID || !enabled { view.reset() }
        view.contextID = contextID
        view.enabled = enabled
        view.tabSwitching = tabSwitching
        view.update = update
    }
    static func dismantleNSView(_ view: ScrollObserver, coordinator: ()) { view.stop() }

    final class ScrollObserver: NSView {
        var contextID: ContextID?
        var enabled = true
        var tabSwitching = PaletteTabSwitching()
        var update: ((PaletteScrollPaging.Update) -> Void)?
        private var tracker = PaletteScrollPaging()
        private var monitor: Any?
        private var quietTimer: Timer?

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            stop()
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
                let consumed = MainActor.assumeIsolated {
                    guard let self else { return false }
                    return self.handle(event) == nil
                }
                return consumed ? nil : event
            }
        }

        func reset() {
            quietTimer?.invalidate()
            quietTimer = nil
            tracker.reset()
        }

        func stop() {
            reset()
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
        }

        private func handle(_ event: NSEvent) -> NSEvent? {
            // Leave the configured chord to the panel-wide tab handler regardless of monitor order.
            if tabSwitching.matches(PaletteTabScrollInput.modifiers(event.modifierFlags)) {
                if tracker.isHorizontal { update?(.finished(.init(cancelled: true))) }
                reset()
                return event
            }
            guard enabled, let window, window.isVisible, event.window === window,
                  !isHiddenOrHasHiddenAncestor,
                  bounds.contains(convert(event.locationInWindow, from: nil)),
                  NSEvent.pressedMouseButtons & 1 == 0 else {
                if tracker.isHorizontal { update?(.finished(.init(cancelled: true))) }
                reset()
                return event
            }
            // NSEvent already applies the user's natural-scrolling preference to these deltas.
            guard event.momentumPhase.isEmpty else { return nil }
            let phase: PaletteScrollPaging.Phase
            if event.phase.contains(.cancelled) { phase = .cancelled }
            else if event.phase.contains(.ended) { phase = .ended }
            else if event.phase.contains(.began) { phase = .began }
            else if event.phase.contains(.mayBegin) { phase = .mayBegin }
            else { phase = event.phase.isEmpty ? .unphased : .changed }
            if (phase == .began || phase == .mayBegin) && tracker.isHorizontal { update?(.finished(.init(cancelled: true))) }
            quietTimer?.invalidate()
            quietTimer = nil
            let scale = event.hasPreciseScrollingDeltas ? 1.0 : 12.0
            let result = tracker.receive(x: event.scrollingDeltaX * scale, y: event.scrollingDeltaY * scale, phase: phase, timestamp: event.timestamp)
            if result != .ignored { update?(result) }
            if phase == .unphased {
                // A conventional horizontal wheel has no finger-up event. Coalesce its burst.
                quietTimer = Timer.scheduledTimer(withTimeInterval: 0.18, repeats: false) { [weak self] _ in
                    MainActor.assumeIsolated {
                        guard let self else { return }
                        self.quietTimer = nil
                        let result = self.tracker.finish(cancelled: self.window?.isVisible != true || self.isHiddenOrHasHiddenAncestor)
                        if result != .ignored { self.update?(result) }
                    }
                }
            }
            return result == .ignored ? event : nil
        }
    }
}
