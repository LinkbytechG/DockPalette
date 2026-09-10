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
        let relevant: NSEvent.ModifierFlags = [.command, .option, .control, .shift]
        let required: NSEvent.ModifierFlags = chord == .commandOption ? [.command, .option] : [.control, .option]
        let held = NSEvent.modifierFlags.intersection(relevant) == required
        switch machine.update(chordPressed: held, pointer: NSEvent.mouseLocation) {
        case .none: break
        case .show: onShow?()
        case .finish: onFinish?()
        }
    }
}
