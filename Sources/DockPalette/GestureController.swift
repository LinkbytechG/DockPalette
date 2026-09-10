import AppKit
import DockPaletteCore

@MainActor
final class GestureController {
    var onShow: (() -> Void)?
    var onFinish: (() -> Void)?
    private var machine = GestureStateMachine()
    private var timer: Timer?
    private var chord = GestureChord.commandOption

    func configure(enabled: Bool, chord: GestureChord) {
        timer?.invalidate()
        timer = nil
        machine = GestureStateMachine()
        self.chord = chord
        guard enabled else { return }
        // Read only current modifier/pointer state; no keyboard event recording or event suppression.
        let timer = Timer(timeInterval: 0.04, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        timer.tolerance = 0.01
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func cancel() { machine.cancel() }

    private func tick() {
        let flags = NSEvent.modifierFlags
        var pressed = Set<GestureModifier>()
        if flags.contains(.command) { pressed.insert(.command) }
        if flags.contains(.option) { pressed.insert(.option) }
        if flags.contains(.control) { pressed.insert(.control) }
        if flags.contains(.shift) { pressed.insert(.shift) }
        let held = pressed == chord.modifiers
        switch machine.update(chordPressed: held, pointer: NSEvent.mouseLocation) {
        case .none: break
        case .show: onShow?()
        case .finish: onFinish?()
        }
    }
}
