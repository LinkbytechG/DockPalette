import AppKit
import DockPaletteCore

@MainActor
enum ScreenCatalog {
    static func connected() -> [PaletteDisplay] {
        // NSScreen.main follows keyboard focus; screens[0] is the system's primary display.
        NSScreen.screens.enumerated().compactMap { index, screen in
            guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else { return nil }
            let displayID = CGDirectDisplayID(number.uint32Value)
            let uuid = CGDisplayCreateUUIDFromDisplayID(displayID)?.takeRetainedValue()
            let id = uuid.map { CFUUIDCreateString(nil, $0) as String } ?? "session-display:\(displayID)"
            return PaletteDisplay(id: id, name: screen.localizedName, frame: screen.frame,
                                  visibleFrame: screen.visibleFrame, isPrimary: index == 0)
        }
    }
}
