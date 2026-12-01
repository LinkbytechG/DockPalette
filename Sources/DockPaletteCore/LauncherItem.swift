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

    private enum CodingKeys: String, CodingKey { case name, path, bundleIdentifier }

    /// Name and path stay required: a launcher entry that cannot be read must stop the load
    /// (and leave the file untouched) rather than silently disappear from the user's list.
    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        name = try values.decode(String.self, forKey: .name)
        path = try values.decode(String.self, forKey: .path)
        bundleIdentifier = try values.decodeIfPresent(String.self, forKey: .bundleIdentifier)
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
    /// Tabs removed from the rail. They keep their place, colors and contents.
    public var hiddenModules: [String] = []
    public var customModules: [PaletteCustomModule] = []
    public var apps = PaletteAppsConfiguration()
    /// Every tab in the saved order, hidden ones included: the settings list.
    public var allModules: [PaletteModule] { PaletteModules.ordered(moduleOrder, custom: customModules) }
    /// The tabs the panel shows. One always remains, even if a file hid them all.
    public var modules: [PaletteModule] {
        let all = allModules, hidden = Set(hiddenModules)
        let visible = all.filter { !hidden.contains($0.id) }
        return visible.isEmpty ? Array(all.prefix(1)) : Array(visible.prefix(PaletteModules.maxVisible))
    }
    public var iconSize = PaletteLayout.defaultIconSize
    public var iconSpacing = PaletteLayout.defaultIconSpacing
    public var showsAppNames = true
    public var gridMetrics: PaletteLayout.GridMetrics {
        PaletteLayout.metrics(columns: columnCount, iconSize: iconSize, iconSpacing: iconSpacing,
                              showsAppNames: showsAppNames, runningDotSize: theme.dotSize)
    }
    public var activation: ActivationConfiguration?
    public var activationSettings: ActivationConfiguration { activation ?? .migrating(self) }
    /// The list as it was before the most recent Dock import replaced it, so a reset or rebuilt Dock can be undone.
    public var previousItems: [LauncherItem]?
    /// DOCK-tab identities hidden from the panel. They keep their place and still match a global search.
    public var dockHidden: [String] = []
    /// Apps added by hand while following the Dock; they stay after the Dock's pinned apps.
    public var dockAdded: [LauncherItem] = []
    /// Which DOCK-tab areas the panel shows. At least one stays on.
    public var dockShowsFixed = true
    public var dockShowsRunning = true
    /// Switch to an English keyboard while the panel is open, restoring the previous input source after.
    public var searchUsesEnglishInput = false
    /// Show DockPalette's own icon in the Dock while it runs; clicking it summons the panel.
    /// Off by default: the app normally lives in the menu bar only. Never touches the Dock's preferences.
    public var showsDockIcon = false
    public init() {}

    private enum CodingKeys: String, CodingKey {
        case schemaVersion, items, followsDock, shortcut, gestureEnabled, gestureChord, gestureOpeningMode, columnCount, activation
        case iconSize, iconSpacing, showsAppNames, rowCount, moduleOrder, placement, tabAppearances, dockFixedRows, dockRunningRows, theme
        case tabSwitching, searchScope, previousItems, hiddenModules, customModules, apps, dockHidden, dockAdded
        case dockShowsFixed, dockShowsRunning, searchUsesEnglishInput, showsDockIcon
    }

    public func isModuleVisible(_ id: String) -> Bool { modules.contains { $0.id == id } }

    /// Returns false when the change is not allowed: the last shown tab stays, and the rail holds at most six.
    @discardableResult
    public mutating func setModule(_ id: String, visible: Bool) -> Bool {
        guard allModules.contains(where: { $0.id == id }) else { return false }
        if visible {
            guard !isModuleVisible(id), modules.count < PaletteModules.maxVisible else { return false }
            hiddenModules.removeAll { $0 == id }
        } else {
            guard isModuleVisible(id), modules.count > 1 else { return false }
            hiddenModules.append(id)
        }
        return true
    }

    /// Adds an app-group tab at the end of the order. It starts hidden when the rail is already full.
    public mutating func addCustomModule(title: String, items: [LauncherItem]) -> String? {
        guard let name = PaletteCustomModule.normalizedTitle(title) else { return nil }
        let full = modules.count >= PaletteModules.maxVisible
        let module = PaletteCustomModule(title: name, items: LauncherItem.unique(items))
        customModules.append(module)
        moduleOrder = PaletteModules.normalizedOrder(moduleOrder + [module.id])
        if full { hiddenModules.append(module.id) }
        return module.id
    }

    @discardableResult
    public mutating func updateCustomModule(_ id: String, title: String, items: [LauncherItem]) -> Bool {
        guard let index = customModules.firstIndex(where: { $0.id == id }),
              let name = PaletteCustomModule.normalizedTitle(title) else { return false }
        customModules[index].title = name
        customModules[index].items = LauncherItem.unique(items)
        return true
    }

    /// Removes the tab with its order entry, visibility and colors. Built-in tabs can only be hidden.
    public mutating func removeCustomModule(_ id: String) {
        guard let index = customModules.firstIndex(where: { $0.id == id }) else { return }
        customModules.remove(at: index)
        moduleOrder.removeAll { $0 == id }
        hiddenModules.removeAll { $0 == id }
        tabAppearances.removeValue(forKey: id)
        if let first = allModules.first, allModules.allSatisfy({ hiddenModules.contains($0.id) }) {
            hiddenModules.removeAll { $0 == first.id }
        }
    }

    /// Only the launcher list is strict. Every setting falls back on its own, so a value written by
    /// another version (an unknown case, a new or missing field) cannot make the whole file unreadable.
    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = values.lenient(Int.self, forKey: .schemaVersion) ?? 1
        items = try values.decode([LauncherItem].self, forKey: .items)
        previousItems = values.lenient([LauncherItem].self, forKey: .previousItems)
        followsDock = values.lenient(Bool.self, forKey: .followsDock) ?? false
        shortcut = values.lenient(ShortcutPreset.self, forKey: .shortcut) ?? .disabled
        gestureEnabled = values.lenient(Bool.self, forKey: .gestureEnabled) ?? true
        gestureChord = values.lenient(GestureChord.self, forKey: .gestureChord) ?? .commandOption
        // 0.1.0 has no opening-mode key. Adopt the new default without replacing the user's list.
        gestureOpeningMode = values.lenient(GestureOpeningMode.self, forKey: .gestureOpeningMode) ?? .click
        columnCount = PaletteLayout.clampedColumnCount(values.lenient(Int.self, forKey: .columnCount) ?? PaletteLayout.defaultColumns)
        activation = values.lenient(ActivationConfiguration.self, forKey: .activation)
        iconSize = PaletteLayout.clampedIconSize(values.lenient(Int.self, forKey: .iconSize) ?? PaletteLayout.defaultIconSize)
        iconSpacing = PaletteLayout.clampedIconSpacing(values.lenient(Int.self, forKey: .iconSpacing) ?? PaletteLayout.defaultIconSpacing)
        showsAppNames = values.lenient(Bool.self, forKey: .showsAppNames) ?? true
        rowCount = PaletteLayout.clampedRowCount(values.lenient(Int.self, forKey: .rowCount) ?? PaletteLayout.defaultRows)
        dockFixedRows = PaletteLayout.clampedRowCount(values.lenient(Int.self, forKey: .dockFixedRows) ?? PaletteDockLayout.defaultFixedRows)
        dockRunningRows = PaletteLayout.clampedRowCount(values.lenient(Int.self, forKey: .dockRunningRows) ?? PaletteDockLayout.defaultRunningRows)
        moduleOrder = PaletteModules.normalizedOrder(values.lenient([String].self, forKey: .moduleOrder) ?? PaletteModules.defaultOrder)
        placement = values.lenient(PalettePlacement.self, forKey: .placement) ?? PalettePlacement()
        tabAppearances = values.lenient([String: PaletteTabAppearance].self, forKey: .tabAppearances) ?? [:]
        tabSwitching = values.lenient(PaletteTabSwitching.self, forKey: .tabSwitching) ?? PaletteTabSwitching()
        searchScope = values.lenient(PaletteSearchScope.self, forKey: .searchScope) ?? .currentTab
        theme = values.lenient(PaletteTheme.self, forKey: .theme) ?? PaletteTheme()
        hiddenModules = values.lenient([String].self, forKey: .hiddenModules) ?? []
        // Tab and APP lists hold the user's own choices, so they are as strict as the Dock list.
        customModules = try values.decodeIfPresent([PaletteCustomModule].self, forKey: .customModules) ?? []
        apps = try values.decodeIfPresent(PaletteAppsConfiguration.self, forKey: .apps) ?? PaletteAppsConfiguration()
        dockHidden = values.lenient([String].self, forKey: .dockHidden) ?? []
        dockAdded = try values.decodeIfPresent([LauncherItem].self, forKey: .dockAdded) ?? []
        dockShowsFixed = values.lenient(Bool.self, forKey: .dockShowsFixed) ?? true
        dockShowsRunning = values.lenient(Bool.self, forKey: .dockShowsRunning) ?? true
        if !dockShowsFixed && !dockShowsRunning { dockShowsFixed = true }
        searchUsesEnglishInput = values.lenient(Bool.self, forKey: .searchUsesEnglishInput) ?? false
        showsDockIcon = values.lenient(Bool.self, forKey: .showsDockIcon) ?? false
    }
}
