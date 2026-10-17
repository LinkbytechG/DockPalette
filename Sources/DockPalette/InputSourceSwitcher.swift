import Carbon

/// Switches to the user's English keyboard while the panel is open and puts the previous input source back
/// afterwards. The user can still switch input sources while the panel is open.
@MainActor
final class InputSourceSwitcher {
    private var previous: TISInputSource?

    func selectEnglish() {
        guard previous == nil,
              let current = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue(),
              // The ASCII-capable layout the user used most recently, such as ABC or U.S.
              let english = TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue(),
              Self.identifier(of: current) != Self.identifier(of: english) else { return }
        if TISSelectInputSource(english) == noErr { previous = current }
    }

    func restore() {
        guard let previous else { return }
        self.previous = nil
        TISSelectInputSource(previous)
    }

    private static func identifier(of source: TISInputSource) -> String? {
        guard let raw = TISGetInputSourceProperty(source, kTISPropertyInputSourceID) else { return nil }
        return Unmanaged<CFString>.fromOpaque(raw).takeUnretainedValue() as String
    }
}
