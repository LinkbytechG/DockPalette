import AppKit
import DockPaletteCore

enum InputModifiers {
    static func read(_ flags: NSEvent.ModifierFlags) -> Set<GestureModifier> {
        var result = Set<GestureModifier>()
        if flags.contains(.command) { result.insert(.command) }
        if flags.contains(.option) { result.insert(.option) }
        if flags.contains(.control) { result.insert(.control) }
        if flags.contains(.shift) { result.insert(.shift) }
        return result
    }
    static func read(_ flags: CGEventFlags) -> Set<GestureModifier> {
        var result = Set<GestureModifier>()
        if flags.contains(.maskCommand) { result.insert(.command) }
        if flags.contains(.maskAlternate) { result.insert(.option) }
        if flags.contains(.maskControl) { result.insert(.control) }
        if flags.contains(.maskShift) { result.insert(.shift) }
        return result
    }
}

extension PaletteScrollPaging.Phase {
    init(_ phase: NSEvent.Phase) {
        if phase.contains(.cancelled) { self = .cancelled }
        else if phase.contains(.ended) { self = .ended }
        else if phase.contains(.began) { self = .began }
        else if phase.contains(.mayBegin) { self = .mayBegin }
        else { self = phase.isEmpty ? .unphased : .changed }
    }
}
