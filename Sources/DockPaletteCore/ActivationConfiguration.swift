import Foundation

public enum ActivationPreset: String, Codable, CaseIterable, Sendable {
    case optionCommand, controlOption, custom
    public var title: String {
        switch self {
        case .optionCommand: return "Option + Command + 晃动鼠标（默认）"
        case .controlOption: return "Control + Option + 晃动鼠标"
        case .custom: return "自定义"
        }
    }
}

public enum ActivationMouseAction: String, Codable, CaseIterable, Sendable {
    case none, move, leftClick, rightClick, middleClick
    public var title: String {
        switch self {
        case .none: return "无鼠标动作"
        case .move: return "晃动鼠标"
        case .leftClick: return "点击左键"
        case .rightClick: return "点击右键"
        case .middleClick: return "点击中键（滚轮）"
        }
    }
    public var buttonNumber: Int? {
        switch self {
        case .leftClick: return 0
        case .rightClick: return 1
        case .middleClick: return 2
        default: return nil
        }
    }
}

/// Stores only the deliberately recorded binding, never an input history.
public struct ActivationInput: Codable, Equatable, Sendable {
    public enum Kind: String, Codable, Sendable { case keyboard, mouseButton }
    public var kind: Kind
    public var code: UInt16?
    public var modifiers: Set<GestureModifier>
    public var keyLabel: String

    public init(kind: Kind = .keyboard, code: UInt16? = nil,
                modifiers: Set<GestureModifier> = [], keyLabel: String = "") {
        self.kind = kind; self.code = code; self.modifiers = modifiers; self.keyLabel = keyLabel
    }

    public var title: String {
        var parts = GestureModifier.allCases.filter { modifiers.contains($0) }.map(\.rawValue)
        if kind == .mouseButton, let code {
            parts.append(code == 2 ? "鼠标中键" : "鼠标侧键（按钮 \(Int(code) + 1)）")
        } else if let code {
            parts.append(keyLabel.isEmpty ? "按键 \(code)" : keyLabel)
        }
        return parts.isEmpty ? "尚未录入" : parts.joined(separator: " + ")
    }

    public var isValid: Bool {
        if kind == .mouseButton { return code.map { (2...31).contains($0) } ?? false }
        if let code { return code < 128 && code != 53 }
        return !modifiers.isEmpty
    }

    public func hasSameSignal(as other: Self) -> Bool {
        kind == other.kind && code == other.code && modifiers == other.modifiers
    }

    public func matches(modifiers pressed: Set<GestureModifier>, keyHeld: Bool = false, mouseButtons: Set<Int> = []) -> Bool {
        guard isValid, modifiers == pressed else { return false }
        if kind == .mouseButton { return code.map { mouseButtons.contains(Int($0)) } ?? false }
        return code == nil || keyHeld
    }
}

public struct ActivationBinding: Equatable, Sendable {
    public var input: ActivationInput
    public var mouseAction: ActivationMouseAction
    public var requiresMouseAccess: Bool { input.kind == .mouseButton || mouseAction.buttonNumber != nil }
    public var usesHoldToOpen: Bool { mouseAction != .none }
}

public struct ActivationConfiguration: Codable, Equatable, Sendable {
    public var enabled = true
    public var preset: ActivationPreset = .optionCommand
    public var customInput: ActivationInput?
    public var customMouseAction: ActivationMouseAction = .move
    public var additionalEnabled = false
    public var additionalInput: ActivationInput?
    public init() {}

    public var primary: ActivationBinding? {
        guard enabled else { return nil }
        switch preset {
        case .optionCommand:
            return ActivationBinding(input: ActivationInput(modifiers: [.option, .command]), mouseAction: .move)
        case .controlOption:
            return ActivationBinding(input: ActivationInput(modifiers: [.control, .option]), mouseAction: .move)
        case .custom:
            guard let input = customInput, input.isValid else { return nil }
            return ActivationBinding(input: input, mouseAction: customMouseAction)
        }
    }
    public var additional: ActivationBinding? {
        guard enabled, additionalEnabled, let input = additionalInput, input.isValid else { return nil }
        return ActivationBinding(input: input, mouseAction: .none)
    }
    public var requiresMouseAccess: Bool { primary?.requiresMouseAccess == true || additional?.requiresMouseAccess == true }

    public static func migrating(_ old: PaletteConfiguration) -> Self {
        var result = Self()
        result.enabled = old.gestureEnabled || old.shortcut != .disabled
        if old.gestureChord == .commandOption { result.preset = .optionCommand }
        else if old.gestureChord == .controlOption { result.preset = .controlOption }
        else {
            result.preset = .custom
            result.customInput = ActivationInput(modifiers: old.gestureChord.modifiers)
        }
        let shortcutModifiers: Set<GestureModifier>
        switch old.shortcut {
        case .disabled: return result
        case .optionSpace: shortcutModifiers = [.option]
        case .controlOptionSpace: shortcutModifiers = [.control, .option]
        case .commandShiftSpace: shortcutModifiers = [.command, .shift]
        }
        let input = ActivationInput(code: 49, modifiers: shortcutModifiers, keyLabel: "Space")
        if old.gestureEnabled {
            result.additionalEnabled = true
            result.additionalInput = input
        } else {
            result.preset = .custom
            result.customInput = input
            result.customMouseAction = .none
        }
        return result
    }
}
