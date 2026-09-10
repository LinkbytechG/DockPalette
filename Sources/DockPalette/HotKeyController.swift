import AppKit
import Carbon
import DockPaletteCore

@MainActor
final class HotKeyController {
    private var hotKey: EventHotKeyRef?
    private var handler: EventHandlerRef?
    var onTrigger: (() -> Void)?

    init() {
        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, context in
            guard let context else { return OSStatus(eventNotHandledErr) }
            let controller = Unmanaged<HotKeyController>.fromOpaque(context).takeUnretainedValue()
            MainActor.assumeIsolated { controller.onTrigger?() }
            return noErr
        }, 1, &type, Unmanaged.passUnretained(self).toOpaque(), &handler)
    }

    func register(_ preset: ShortcutPreset) -> OSStatus {
        if let hotKey { UnregisterEventHotKey(hotKey); self.hotKey = nil }
        let modifiers: UInt32
        switch preset {
        case .disabled: return noErr
        case .optionSpace: modifiers = UInt32(optionKey)
        case .controlOptionSpace: modifiers = UInt32(controlKey | optionKey)
        case .commandShiftSpace: modifiers = UInt32(cmdKey | shiftKey)
        }
        let id = EventHotKeyID(signature: 0x44504C54, id: 1)
        return RegisterEventHotKey(UInt32(kVK_Space), modifiers, id, GetApplicationEventTarget(), 0, &hotKey)
    }

    deinit {
        if let hotKey { UnregisterEventHotKey(hotKey) }
        if let handler { RemoveEventHandler(handler) }
    }
}
