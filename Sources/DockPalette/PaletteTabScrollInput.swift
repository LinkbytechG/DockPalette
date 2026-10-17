import AppKit
import SwiftUI
import DockPaletteCore

enum PaletteTabScrollInput {
    static func receive(_ event: NSEvent, configuration: PaletteTabSwitching, tracker: inout PaletteTabScroll) -> PaletteTabScroll.Action {
        let phase = PaletteScrollPaging.Phase(event.phase)
        // The sidebar has a fixed top-to-bottom order: wheel up selects above, down selects below.
        // Undo natural-content scrolling so the physical wheel direction stays consistent.
        let direction = event.isDirectionInvertedFromDevice ? -1.0 : 1.0
        return tracker.receive(x: event.scrollingDeltaX * direction, y: event.scrollingDeltaY * direction,
                               precise: event.hasPreciseScrollingDeltas, phase: phase,
                               momentum: !event.momentumPhase.isEmpty,
                               matches: configuration.matches(InputModifiers.read(event.modifierFlags)), timestamp: event.timestamp)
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
