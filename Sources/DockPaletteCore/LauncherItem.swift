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

public enum GestureModifier: String, Codable, CaseIterable, Sendable {
    case control = "Control", option = "Option", shift = "Shift", command = "Command"

    public var symbol: String {
        switch self {
        case .control: return "⌃"
        case .option: return "⌥"
        case .shift: return "⇧"
        case .command: return "⌘"
        }
    }
}

public enum GestureChord: String, Codable, CaseIterable, Sendable {
    case commandOption, controlOption, controlCommand, optionShift, commandShift, controlShift
    case controlOptionCommand, optionShiftCommand, controlOptionShift, controlShiftCommand
    case controlOptionShiftCommand

    public var modifiers: Set<GestureModifier> {
        switch self {
        case .commandOption: return [.option, .command]
        case .controlOption: return [.control, .option]
        case .controlCommand: return [.control, .command]
        case .optionShift: return [.option, .shift]
        case .commandShift: return [.shift, .command]
        case .controlShift: return [.control, .shift]
        case .controlOptionCommand: return [.control, .option, .command]
        case .optionShiftCommand: return [.option, .shift, .command]
        case .controlOptionShift: return [.control, .option, .shift]
        case .controlShiftCommand: return [.control, .shift, .command]
        case .controlOptionShiftCommand: return [.control, .option, .shift, .command]
        }
    }

    public var title: String {
        let keys = GestureModifier.allCases.filter { modifiers.contains($0) }
        return keys.map(\.rawValue).joined(separator: " + ") + "（" + keys.map(\.symbol).joined() + "）"
    }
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
    public var columnCount = PaletteLayout.defaultColumns
    public var rowCount = PaletteLayout.defaultRows
    public var dockFixedRows = PaletteDockLayout.defaultFixedRows
    public var dockRunningRows = PaletteDockLayout.defaultRunningRows
    public var placement = PalettePlacement()
    public var moduleOrder = PaletteModules.defaultOrder
    public var tabAppearances: [String: PaletteTabAppearance] = [:]
    public var tabSwitching = PaletteTabSwitching()
    public var searchScope = PaletteSearchScope.currentTab
    public var theme = PaletteTheme()
    public var modules: [PaletteModule] { PaletteModules.ordered(moduleOrder) }
    public var iconSize = PaletteLayout.defaultIconSize
    public var iconSpacing = PaletteLayout.defaultIconSpacing
    public var showsAppNames = true
    public var gridMetrics: PaletteLayout.GridMetrics {
        PaletteLayout.metrics(columns: columnCount, iconSize: iconSize, iconSpacing: iconSpacing,
                              showsAppNames: showsAppNames, runningDotSize: theme.dotSize)
    }
    public var activation: ActivationConfiguration?
    public var activationSettings: ActivationConfiguration { activation ?? .migrating(self) }
    public init() {}

    private enum CodingKeys: String, CodingKey {
        case schemaVersion, items, followsDock, shortcut, gestureEnabled, gestureChord, gestureOpeningMode, columnCount, activation
        case iconSize, iconSpacing, showsAppNames, rowCount, moduleOrder, placement, tabAppearances, dockFixedRows, dockRunningRows, theme
        case tabSwitching, searchScope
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
        columnCount = PaletteLayout.clampedColumnCount(
            try values.decodeIfPresent(Int.self, forKey: .columnCount) ?? PaletteLayout.defaultColumns)
        activation = try values.decodeIfPresent(ActivationConfiguration.self, forKey: .activation)
        iconSize = PaletteLayout.clampedIconSize(try values.decodeIfPresent(Int.self, forKey: .iconSize) ?? PaletteLayout.defaultIconSize)
        iconSpacing = PaletteLayout.clampedIconSpacing(try values.decodeIfPresent(Int.self, forKey: .iconSpacing) ?? PaletteLayout.defaultIconSpacing)
        showsAppNames = try values.decodeIfPresent(Bool.self, forKey: .showsAppNames) ?? true
        rowCount = PaletteLayout.clampedRowCount(try values.decodeIfPresent(Int.self, forKey: .rowCount) ?? PaletteLayout.defaultRows)
        dockFixedRows = PaletteLayout.clampedRowCount(try values.decodeIfPresent(Int.self, forKey: .dockFixedRows) ?? PaletteDockLayout.defaultFixedRows)
        dockRunningRows = PaletteLayout.clampedRowCount(try values.decodeIfPresent(Int.self, forKey: .dockRunningRows) ?? PaletteDockLayout.defaultRunningRows)
        moduleOrder = PaletteModules.normalizedOrder(try values.decodeIfPresent([String].self, forKey: .moduleOrder) ?? PaletteModules.defaultOrder)
        placement = try values.decodeIfPresent(PalettePlacement.self, forKey: .placement) ?? PalettePlacement()
        tabAppearances = try values.decodeIfPresent([String: PaletteTabAppearance].self, forKey: .tabAppearances) ?? [:]
        tabSwitching = try values.decodeIfPresent(PaletteTabSwitching.self, forKey: .tabSwitching) ?? PaletteTabSwitching()
        searchScope = try values.decodeIfPresent(PaletteSearchScope.self, forKey: .searchScope) ?? .currentTab
        theme = try values.decodeIfPresent(PaletteTheme.self, forKey: .theme) ?? PaletteTheme()
    }
}
