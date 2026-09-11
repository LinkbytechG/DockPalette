import AppKit
import SwiftUI
import DockPaletteCore

enum PaletteTabScrollInput {
    static func modifiers(_ flags: NSEvent.ModifierFlags) -> Set<GestureModifier> {
        var result = Set<GestureModifier>()
        if flags.contains(.control) { result.insert(.control) }
        if flags.contains(.option) { result.insert(.option) }
        if flags.contains(.command) { result.insert(.command) }
        if flags.contains(.shift) { result.insert(.shift) }
        return result
    }

    static func receive(_ event: NSEvent, configuration: PaletteTabSwitching, tracker: inout PaletteTabScroll) -> PaletteTabScroll.Action {
        let phase: PaletteScrollPaging.Phase
        if event.phase.contains(.cancelled) { phase = .cancelled }
        else if event.phase.contains(.ended) { phase = .ended }
        else if event.phase.contains(.began) { phase = .began }
        else if event.phase.contains(.mayBegin) { phase = .mayBegin }
        else { phase = event.phase.isEmpty ? .unphased : .changed }
        // The sidebar has a fixed top-to-bottom order: wheel up selects above, down selects below.
        // Undo natural-content scrolling so the physical wheel direction stays consistent.
        let direction = event.isDirectionInvertedFromDevice ? -1.0 : 1.0
        return tracker.receive(x: event.scrollingDeltaX * direction, y: event.scrollingDeltaY * direction,
                               precise: event.hasPreciseScrollingDeltas, phase: phase,
                               momentum: !event.momentumPhase.isEmpty,
                               matches: configuration.matches(modifiers(event.modifierFlags)), timestamp: event.timestamp)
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
