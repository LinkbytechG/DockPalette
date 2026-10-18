import AppKit
import SwiftUI
import DockPaletteCore

enum PaletteTabScrollInput {
    static func receive(_ event: NSEvent, configuration: PaletteTabSwitching, tracker: inout PaletteTabScroll) -> PaletteTabScroll.Action {
        let phase = PaletteScrollPaging.Phase(event.phase)
        // Follow the system scroll direction (natural scrolling included), as a scrolled list of tabs would.
        return tracker.receive(x: event.scrollingDeltaX, y: event.scrollingDeltaY,
                               precise: event.hasPreciseScrollingDeltas, phase: phase,
                               momentum: !event.momentumPhase.isEmpty,
                               matches: configuration.matches(InputModifiers.read(event.modifierFlags)),
                               exclusive: configuration.reservesScroll, timestamp: event.timestamp)
    }
}

private struct TabSwitchingEnvironmentKey: EnvironmentKey {
    static let defaultValue = PaletteTabSwitching()
}
extension EnvironmentValues {
    var paletteTabSwitching: PaletteTabSwitching {
        get { self[TabSwitchingEnvironmentKey.self] }
        set { self[TabSwitchingEnvironmentKey.self] = newValue }
    }
}
