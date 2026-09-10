import Foundation

public struct LauncherItem: Codable, Equatable, Identifiable, Sendable {
    public var name: String
    public var path: String
    public var bundleIdentifier: String?
    public var id: String { bundleIdentifier.map { "bundle:\($0)" } ?? "path:\(path)" }

    public init(name: String, path: String, bundleIdentifier: String? = nil) {
        self.name = name
        self.path = URL(fileURLWithPath: path).standardizedFileURL.path
        self.bundleIdentifier = bundleIdentifier.flatMap { $0.isEmpty ? nil : $0 }
    }

    public static func unique(_ items: [LauncherItem]) -> [LauncherItem] {
        var identities = Set<String>()
        var paths = Set<String>()
        return items.filter { item in
            guard !identities.contains(item.id), !paths.contains(item.path) else { return false }
            identities.insert(item.id)
            paths.insert(item.path)
            return true
        }
    }
}

public enum ShortcutPreset: String, Codable, CaseIterable, Sendable {
    case disabled, optionSpace, controlOptionSpace, commandShiftSpace
    public var title: String {
        switch self {
        case .disabled: return "关闭（使用组合键手势）"
        case .optionSpace: return "⌥ Space"
        case .controlOptionSpace: return "⌃ ⌥ Space"
        case .commandShiftSpace: return "⌘ ⇧ Space"
        }
    }
}

public enum GestureChord: String, Codable, CaseIterable, Sendable {
    case commandOption, controlOption
    public var title: String { self == .commandOption ? "⌘ + ⌥" : "⌃ + ⌥" }
}

public enum GestureOpeningMode: String, Codable, CaseIterable, Sendable {
    case click, release

    public var title: String { self == .click ? "点击打开" : "松键打开" }

    public enum ReleaseAction: Equatable, Sendable {
        case keepOpen, openSelection, dismiss
    }

    public func actionOnRelease(hasSelection: Bool) -> ReleaseAction {
        switch self {
        case .click: return .keepOpen
        case .release: return hasSelection ? .openSelection : .dismiss
        }
    }
}

public struct PaletteConfiguration: Codable, Equatable, Sendable {
    public var schemaVersion = 1
    public var items: [LauncherItem] = []
    public var followsDock = false
    public var shortcut: ShortcutPreset = .disabled
    public var gestureEnabled = true
    public var gestureChord: GestureChord = .commandOption
    public var gestureOpeningMode: GestureOpeningMode = .click
    public init() {}

    private enum CodingKeys: String, CodingKey {
        case schemaVersion, items, followsDock, shortcut, gestureEnabled, gestureChord, gestureOpeningMode
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try values.decode(Int.self, forKey: .schemaVersion)
        items = try values.decode([LauncherItem].self, forKey: .items)
        followsDock = try values.decode(Bool.self, forKey: .followsDock)
        shortcut = try values.decode(ShortcutPreset.self, forKey: .shortcut)
        gestureEnabled = try values.decode(Bool.self, forKey: .gestureEnabled)
        gestureChord = try values.decode(GestureChord.self, forKey: .gestureChord)
        // 0.1.0 has no opening-mode key. Adopt the new default without replacing the user's list.
        gestureOpeningMode = try values.decodeIfPresent(GestureOpeningMode.self, forKey: .gestureOpeningMode) ?? .click
    }
}
