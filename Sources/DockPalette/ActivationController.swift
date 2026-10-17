import AppKit
import ApplicationServices
import DockPaletteCore

@MainActor
final class ActivationController {
    var onShow: (() -> Void)?
    var onToggle: (() -> Void)?
    var onFinish: (() -> Void)?
    var onStatus: ((String?, Bool) -> Void)?
    private let hotKeys = HotKeyController()
    private var bindings: [UInt32: ActivationBinding] = [:]
    private var machines: [UInt32: ActivationStateMachine] = [:]
    private var heldKeys = Set<UInt32>()
    private var heldMouseButtons = Set<Int>()
    private var mouseCapture = MouseTriggerCapture()
    private var timer: Timer?
    private var timerInterval: TimeInterval = 0
    /// Keeps App Nap from coalescing the fast samples while a chord is actually being held.
    private var trackingActivity: NSObjectProtocol?
    private var needsMouseAccess = false
    private var tap: CFMachPort?
    private var tapSource: CFRunLoopSource?
    private var generation = UUID()
    private var lastAccessCheck = Date.distantPast
    private var registrationErrors: [String] = []
    private var sleepObserver: NSObjectProtocol?

    init() {
        sleepObserver = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.cancel()
                self?.heldKeys.removeAll()
                self?.heldMouseButtons.removeAll()
            }
        }
        hotKeys.onChange = { [weak self] id, pressed in
            guard let self, let binding = self.bindings[id] else { return }
            if pressed { self.heldKeys.insert(id) } else { self.heldKeys.remove(id) }
            // Carbon has already matched the recorded key and modifiers for this event.
            _ = self.update(id, binding: binding, held: pressed)
        }
    }

    /// Idle sampling only has to notice a held modifier; once one is held, movement is sampled at display-like rates.
    private static let idleInterval: TimeInterval = 0.1
    private static let trackingInterval: TimeInterval = 0.025

    func configure(_ configuration: ActivationConfiguration, suspended: Bool) {
        generation = UUID()
        stopTimer()
        hotKeys.unregisterAll()
        removeTap()
        bindings.removeAll(); machines.removeAll(); heldKeys.removeAll(); heldMouseButtons.removeAll()
        mouseCapture = MouseTriggerCapture()
        registrationErrors.removeAll()
        guard !suspended, configuration.enabled else { onStatus?(nil, false); return }
        registrationErrors = configuration.problems
        if let primary = configuration.primary { bindings[1] = primary }
        if let additional = configuration.additional {
            if let primary = configuration.primary, additional.input.hasSameSignal(as: primary.input) {
                registrationErrors.append("额外按键与主要呼出按键相同，请为额外按键录入其他组合。")
            } else { bindings[2] = additional }
        }
        for (id, binding) in Array(bindings) {
            let result = hotKeys.register(binding.input, id: id)
            if result != 0 {
                registrationErrors.append("\(binding.input.title) 注册失败（\(result)），可能已被其他应用使用。")
                bindings.removeValue(forKey: id)
            }
        }
        needsMouseAccess = bindings.values.contains { $0.requiresMouseAccess }
        refreshMouseAccess()
        guard !bindings.isEmpty else { return }
        schedule(Self.idleInterval)
    }

    private func schedule(_ interval: TimeInterval) {
        guard timer == nil || timerInterval != interval else { return }
        timer?.invalidate()
        let timer = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        timer.tolerance = interval / 4
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        timerInterval = interval
    }

    private func stopTimer() {
        timer?.invalidate(); timer = nil
        endTrackingActivity()
    }

    private func endTrackingActivity() {
        if let trackingActivity { ProcessInfo.processInfo.endActivity(trackingActivity) }
        trackingActivity = nil
    }

    func cancel() {
        generation = UUID()
        for id in bindings.keys { machines[id, default: ActivationStateMachine()].cancel() }
    }

    private func tick() {
        if needsMouseAccess, Date().timeIntervalSince(lastAccessCheck) >= 1 { refreshMouseAccess() }
        let flags = InputModifiers.read(NSEvent.modifierFlags)
        let buttons = NSEvent.pressedMouseButtons
        heldMouseButtons = Set((0..<32).filter { buttons & (1 << $0) != 0 })
        for (id, binding) in bindings {
            guard !binding.requiresMouseAccess || tap != nil else { continue }
            _ = update(id, binding: binding, held: binding.input.matches(modifiers: flags,
                        keyHeld: heldKeys.contains(id), mouseButtons: heldMouseButtons))
        }
        let engaged = !flags.isEmpty || !heldKeys.isEmpty || !heldMouseButtons.isEmpty
        if engaged, trackingActivity == nil {
            trackingActivity = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep,
                                                                     reason: "Tracking the DockPalette activation chord")
        } else if !engaged {
            endTrackingActivity()
        }
        schedule(engaged ? Self.trackingInterval : Self.idleInterval)
    }

    @discardableResult
    private func update(_ id: UInt32, binding: ActivationBinding, held: Bool, clickedButton: Int? = nil) -> Bool {
        // A recorded mouse-button trigger is itself a held button; only other buttons mean a drag.
        var otherButtons = NSEvent.pressedMouseButtons
        if binding.input.kind == .mouseButton, let code = binding.input.code { otherButtons &= ~(1 << Int(code)) }
        let action = machines[id, default: ActivationStateMachine()].update(held: held, pointer: NSEvent.mouseLocation,
                                                                           mouseAction: binding.mouseAction, clickedButton: clickedButton,
                                                                           mouseButtonDown: otherButtons != 0)
        let currentGeneration = generation
        if action != .none {
            DispatchQueue.main.async { [weak self] in
                guard let self, self.generation == currentGeneration else { return }
                switch action {
                case .show:
                    if binding.usesHoldToOpen { self.onShow?() } else { self.onToggle?() }
                case .finish:
                    if binding.usesHoldToOpen { self.onFinish?() }
                case .none: break
                }
            }
        }
        return action == .show
    }

    private func refreshMouseAccess() {
        lastAccessCheck = Date()
        let needed = needsMouseAccess
        var accessMessage: String?
        if needed {
            if !AXIsProcessTrusted() {
                removeTap()
                accessMessage = "鼠标点击与侧键呼出需要辅助功能权限；授权后会自动启用。键盘预设仍可使用。"
            } else if tap == nil, !installTap() {
                accessMessage = "鼠标监听暂时无法启用，请检查辅助功能权限。"
            }
        }
        let messages = registrationErrors + [accessMessage].compactMap { $0 }
        onStatus?(messages.isEmpty ? nil : messages.joined(separator: "\n"), needed && tap == nil)
    }

    private func installTap() -> Bool {
        let events: [CGEventType] = [.leftMouseDown, .leftMouseUp, .rightMouseDown, .rightMouseUp, .otherMouseDown, .otherMouseUp]
        let mask = events.reduce(CGEventMask(0)) { $0 | (CGEventMask(1) << $1.rawValue) }
        guard let tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                                         eventsOfInterest: mask, callback: { _, type, event, context in
            guard let context else { return Unmanaged.passUnretained(event) }
            let controller = Unmanaged<ActivationController>.fromOpaque(context).takeUnretainedValue()
            return MainActor.assumeIsolated {
                controller.handleMouse(type: type, event: event) ? nil : Unmanaged.passUnretained(event)
            }
        }, userInfo: Unmanaged.passUnretained(self).toOpaque()) else { return false }
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        self.tap = tap; tapSource = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        return true
    }

    /// Consume only a configured trigger and its matching mouse-up, avoiding a simultaneous Back or context-menu action.
    private func handleMouse(type: CGEventType, event: CGEvent) -> Bool {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            // Releases may have been dropped while disabled; an old pairing would swallow an unrelated mouse-up later.
            cancel(); heldMouseButtons.removeAll(); mouseCapture = MouseTriggerCapture()
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return false
        }
        let button = Int(event.getIntegerValueField(.mouseEventButtonNumber))
        guard (0...31).contains(button) else { return false }
        let down = type == .leftMouseDown || type == .rightMouseDown || type == .otherMouseDown
        if down { heldMouseButtons.insert(button) } else { heldMouseButtons.remove(button) }
        let flags = InputModifiers.read(event.flags)
        var consume = false
        for (id, binding) in bindings {
            guard binding.requiresMouseAccess else { continue }
            let held = binding.input.matches(modifiers: flags, keyHeld: heldKeys.contains(id), mouseButtons: heldMouseButtons)
            let didShow = update(id, binding: binding, held: held, clickedButton: down ? button : nil)
            let isDeviceTrigger = held && binding.input.kind == .mouseButton && binding.input.code == UInt16(button)
            if down && (didShow || isDeviceTrigger) { consume = true }
        }
        return mouseCapture.consume(button: button, isDown: down, matchesTrigger: consume)
    }

    private func removeTap() {
        if let tap { CGEvent.tapEnable(tap: tap, enable: false); CFMachPortInvalidate(tap) }
        if let tapSource { CFRunLoopRemoveSource(CFRunLoopGetMain(), tapSource, .commonModes) }
        tap = nil; tapSource = nil
        mouseCapture = MouseTriggerCapture()
    }

    deinit {
        timer?.invalidate()
        if let trackingActivity { ProcessInfo.processInfo.endActivity(trackingActivity) }
        if let tap { CGEvent.tapEnable(tap: tap, enable: false); CFMachPortInvalidate(tap) }
        if let tapSource { CFRunLoopRemoveSource(CFRunLoopGetMain(), tapSource, .commonModes) }
        if let sleepObserver { NSWorkspace.shared.notificationCenter.removeObserver(sleepObserver) }
    }
}
