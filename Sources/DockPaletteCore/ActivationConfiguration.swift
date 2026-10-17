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

/// Key names shared by the recorder and validation.
public enum ActivationKeys {
    public static let names: [UInt16: String] = [
        36: "Return", 48: "Tab", 49: "Space", 51: "Delete", 76: "Enter", 117: "Forward Delete",
        123: "←", 124: "→", 125: "↓", 126: "↑", 115: "Home", 119: "End", 116: "Page Up", 121: "Page Down",
        122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6", 98: "F7", 100: "F8",
        101: "F9", 109: "F10", 103: "F11", 111: "F12", 105: "F13", 107: "F14", 113: "F15",
        106: "F16", 64: "F17", 79: "F18", 80: "F19", 90: "F20"
    ]
    /// F1–F20 are the only keys nobody types with, so they alone may be registered without a modifier.
    public static let functionKeyCodes: Set<UInt16> = [122, 120, 99, 118, 96, 97, 98, 100, 101, 109,
                                                       103, 111, 105, 107, 113, 106, 64, 79, 80, 90]
    /// Shift alone still produces ordinary text, so it does not turn a key into a shortcut.
    public static let shortcutModifiers: Set<GestureModifier> = [.command, .option, .control]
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

    private enum CodingKeys: String, CodingKey { case kind, code, modifiers, keyLabel }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        // Missing fields take defaults; an unknown device kind or modifier is a binding this version cannot honor.
        guard let kind = values.contains(.kind) ? values.lenient(Kind.self, forKey: .kind) : .keyboard,
              let modifiers = values.contains(.modifiers) ? values.lenientModifiers(forKey: .modifiers) : [] else {
            throw DecodingError.dataCorruptedError(forKey: .kind, in: values, debugDescription: "Unrecognized activation input")
        }
        self.init(kind: kind, code: values.lenient(UInt16.self, forKey: .code), modifiers: modifiers,
                  keyLabel: values.lenient(String.self, forKey: .keyLabel) ?? "")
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

    public var isModifierOnly: Bool { kind == .keyboard && code == nil }
    public var isValid: Bool { invalidReason == nil }

    /// Global hotkeys are taken from every app, so anything people type with needs a real modifier.
    public var invalidReason: String? {
        switch kind {
        case .mouseButton:
            return code.map { (2...31).contains($0) } == true ? nil : "请录入鼠标中键或侧键。"
        case .keyboard:
            guard let code else {
                // One held modifier (Shift while typing, Command while clicking) would summon the panel constantly.
                return modifiers.count >= 2 ? nil : "只按修饰键时至少需要两个，例如 Option + Command。"
            }
            guard code < 128, code != 53 else { return "这个按键不能用于呼出，请换一个。" }
            if ActivationKeys.functionKeyCodes.contains(code) || !modifiers.isDisjoint(with: ActivationKeys.shortcutModifiers) {
                return nil
            }
            return "Space、Return、Tab、Delete、方向键和普通字符需要搭配 Command、Option 或 Control；只有 F1–F20 可以单独使用。"
        }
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

    private enum CodingKeys: String, CodingKey {
        case enabled, preset, customInput, customMouseAction, additionalEnabled, additionalInput
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        enabled = values.lenient(Bool.self, forKey: .enabled) ?? true
        preset = values.lenient(ActivationPreset.self, forKey: .preset) ?? .optionCommand
        customInput = values.lenient(ActivationInput.self, forKey: .customInput)
        customMouseAction = values.lenient(ActivationMouseAction.self, forKey: .customMouseAction) ?? .move
        additionalEnabled = values.lenient(Bool.self, forKey: .additionalEnabled) ?? false
        additionalInput = values.lenient(ActivationInput.self, forKey: .additionalInput)
    }

    public var primary: ActivationBinding? {
        guard enabled else { return nil }
        switch preset {
        case .optionCommand:
            return ActivationBinding(input: ActivationInput(modifiers: [.option, .command]), mouseAction: .move)
        case .controlOption:
            return ActivationBinding(input: ActivationInput(modifiers: [.control, .option]), mouseAction: .move)
        case .custom:
            guard let input = customInput, input.isValid,
                  !(input.isModifierOnly && customMouseAction == .none) else { return nil }
            return ActivationBinding(input: input, mouseAction: customMouseAction)
        }
    }
    /// The additional input always toggles on press, so a modifier-only chord would block every shortcut using it.
    public var additional: ActivationBinding? {
        guard enabled, additionalEnabled, let input = additionalInput, input.isValid, !input.isModifierOnly else { return nil }
        return ActivationBinding(input: input, mouseAction: .none)
    }
    public var requiresMouseAccess: Bool { primary?.requiresMouseAccess == true || additional?.requiresMouseAccess == true }

    /// Recorded inputs stay in the file even when they can no longer be registered; explain why they are inactive.
    public var problems: [String] {
        guard enabled else { return [] }
        var result: [String] = []
        if preset == .custom, let input = customInput {
            if let reason = input.invalidReason {
                result.append("主要呼出“\(input.title)”未启用：\(reason)请重新录入。")
            } else if input.isModifierOnly && customMouseAction == .none {
                result.append("主要呼出“\(input.title)”未启用：只用修饰键时需要选择一个鼠标动作，否则会挡住同组合的系统快捷键。")
            }
        }
        if additionalEnabled, let input = additionalInput {
            if let reason = input.invalidReason {
                result.append("额外按键“\(input.title)”未启用：\(reason)请重新录入。")
            } else if input.isModifierOnly {
                result.append("额外按键“\(input.title)”未启用：额外按键需要包含一个按键或鼠标键。请重新录入。")
            }
        }
        return result
    }

    /// Holding only modifiers with no mouse action would swallow every shortcut that starts with them.
    public var customMouseActionChoices: [ActivationMouseAction] {
        guard customInput?.isModifierOnly == true else { return ActivationMouseAction.allCases }
        return ActivationMouseAction.allCases.filter { $0 != .none || customMouseAction == .none }
    }

    public mutating func setCustomInput(_ input: ActivationInput?) {
        customInput = input
        if input?.isModifierOnly == true && customMouseAction == .none { customMouseAction = .move }
    }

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
