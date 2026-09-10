import AppKit
import Carbon
import DockPaletteCore

@MainActor
final class HotKeyController {
    private var hotKeys: [EventHotKeyRef] = []
    private var handler: EventHandlerRef?
    private var handlerStatus: OSStatus = noErr
    var onChange: ((UInt32, Bool) -> Void)?

    init() {
        var types = [EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed)),
                     EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyReleased))]
        // Receive hotkeys at the dispatcher, before Cocoa's normal application key handling.
        handlerStatus = InstallEventHandler(GetEventDispatcherTarget(), { _, event, context in
            guard let context, let event else { return OSStatus(eventNotHandledErr) }
            var id = EventHotKeyID()
            guard GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                    nil, MemoryLayout<EventHotKeyID>.size, nil, &id) == noErr,
                  id.signature == 0x44504C54 else { return OSStatus(eventNotHandledErr) }
            let controller = Unmanaged<HotKeyController>.fromOpaque(context).takeUnretainedValue()
            MainActor.assumeIsolated { controller.onChange?(id.id, GetEventKind(event) == kEventHotKeyPressed) }
            return noErr
        }, types.count, &types, Unmanaged.passUnretained(self).toOpaque(), &handler)
    }

    func register(_ input: ActivationInput, id: UInt32) -> OSStatus {
        guard input.kind == .keyboard, let code = input.code else { return noErr }
        guard handlerStatus == noErr else { return handlerStatus }
        var modifiers: UInt32 = 0
        if input.modifiers.contains(.command) { modifiers |= UInt32(cmdKey) }
        if input.modifiers.contains(.option) { modifiers |= UInt32(optionKey) }
        if input.modifiers.contains(.control) { modifiers |= UInt32(controlKey) }
        if input.modifiers.contains(.shift) { modifiers |= UInt32(shiftKey) }
        var reference: EventHotKeyRef?
        let result = RegisterEventHotKey(UInt32(code), modifiers, EventHotKeyID(signature: 0x44504C54, id: id),
                                         GetEventDispatcherTarget(), 0, &reference)
        if let reference { hotKeys.append(reference) }
        return result
    }

    func unregisterAll() {
        hotKeys.forEach { UnregisterEventHotKey($0) }
        hotKeys.removeAll()
    }

    deinit {
        hotKeys.forEach { UnregisterEventHotKey($0) }
        if let handler { RemoveEventHandler(handler) }
    }
}
