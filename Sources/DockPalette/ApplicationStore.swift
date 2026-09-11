import AppKit
import Combine
import DockPaletteCore
import UniformTypeIdentifiers

@MainActor
final class ApplicationStore: ObservableObject {
    @Published private(set) var configuration = PaletteConfiguration()
    @Published var message: String?
    @Published var isRecordingActivation = false
    @Published var activationStatus: String?
    @Published var mouseAccessNeeded = false
    @Published private(set) var runningBundleIDs = Set<String>()
    @Published private(set) var runningItems: [LauncherItem] = []
    @Published private(set) var catalogItems: [LauncherItem] = []
    @Published private(set) var catalogLoading = false
    @Published private(set) var catalogSource = "正在读取应用…"
    @Published private(set) var displays: [PaletteDisplay] = []
    private var lastCatalogRefresh = Date.distantPast
    let isFirstLaunch: Bool
    private let file: ConfigurationFile
    private var canPersist = true
    private var syncTimer: Timer?
    private var observers: [NSObjectProtocol] = []
    private var icons: [String: NSImage] = [:]
    let paletteIcons = PaletteIconCache()
    private var lastDockChange: Date?
    private let dockURL = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Preferences/com.apple.dock.plist")

    init() {
        let directory: URL
        if let override = ProcessInfo.processInfo.environment["DOCKPALETTE_DATA_DIR"] {
            directory = URL(fileURLWithPath: override, isDirectory: true)
        } else {
            directory = FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent("Library/Application Support/DockPalette", isDirectory: true)
        }
        file = ConfigurationFile(url: directory.appendingPathComponent("state.json"))
        isFirstLaunch = !FileManager.default.fileExists(atPath: file.url.path)
        do {
            if let saved = try file.load() {
                configuration = saved
                configuration.items = LauncherItem.unique(saved.items)
            } else {
                try importDock()
            }
        } catch {
            if !isFirstLaunch { canPersist = false }
            message = isFirstLaunch
                ? "首次导入未完成：\(error.localizedDescription)"
                : "配置读取失败，原文件已保留。本次修改不会保存：\(error.localizedDescription)"
        }
        refreshRunningApps()
        refreshCatalog()
        refreshDisplays()
        observers.append(NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                                                 object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.refreshDisplays() }
        })
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            observers.append(NSWorkspace.shared.notificationCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.refreshRunningApps(); self?.refreshCatalog() }
            })
        }
        syncTimer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refreshDockIfNeeded() }
        }
        syncTimer?.tolerance = 0.5
    }

    var items: [LauncherItem] { configuration.items }
    var unfixedRunningItems: [LauncherItem] { RunningAppList.excludingFixed(runningItems, fixed: items) }

    func items(for moduleID: String) -> [LauncherItem] {
        switch moduleID {
        case PaletteModules.dock: return items
        case PaletteModules.apps: return catalogItems
        case PaletteModules.running: return runningItems
        default: return []
        }
    }

    func refreshCatalog(force: Bool = false) {
        guard !catalogLoading, force || Date().timeIntervalSince(lastCatalogRefresh) > 30 else { return }
        catalogLoading = true
        let identifier = Bundle.main.bundleIdentifier
        Task { [weak self] in
            let snapshot = await Task.detached(priority: .utility) { AppCatalog.load(excluding: identifier) }.value
            guard let self else { return }
            // A temporary scan failure must not erase an already usable catalog.
            if !snapshot.items.isEmpty || self.catalogItems.isEmpty { self.catalogItems = snapshot.items }
            self.preparePaletteIcons()
            self.catalogSource = snapshot.source
            self.lastCatalogRefresh = Date()
            self.catalogLoading = false
        }
    }

    func setDockFixedRows(_ value: Int) { configuration.dockFixedRows = PaletteLayout.clampedRowCount(value); persist() }
    func setDockRunningRows(_ value: Int) { configuration.dockRunningRows = PaletteLayout.clampedRowCount(value); persist() }
    func setRowCount(_ value: Int) { configuration.rowCount = PaletteLayout.clampedRowCount(value); persist() }
    func refreshDisplays() { displays = ScreenCatalog.connected() }

    func setScreenTarget(_ value: PaletteScreenTarget) {
        refreshDisplays()
        configuration.placement.screen = value
        if value == .specified, configuration.placement.displayID == nil,
           let display = configuration.placement.resolvedDisplay(in: displays, pointer: NSEvent.mouseLocation) {
            configuration.placement.displayID = display.id
            configuration.placement.displayName = display.name
        }
        persist()
    }

    func setSpecifiedDisplay(_ id: String) {
        guard let display = displays.first(where: { $0.id == id }) else { return }
        configuration.placement.displayID = id
        configuration.placement.displayName = display.name
        persist()
    }

    func setPanelPosition(_ value: PalettePosition) { configuration.placement.position = value; persist() }

    func moveModule(_ id: String, offset: Int) {
        let visible = configuration.modules.map(\.id)
        guard let index = visible.firstIndex(of: id), visible.indices.contains(index + offset) else { return }
        var order = PaletteModules.normalizedOrder(configuration.moduleOrder)
        guard let source = order.firstIndex(of: id), let target = order.firstIndex(of: visible[index + offset]) else { return }
        order.swapAt(source, target)
        configuration.moduleOrder = order
        persist()
    }

    func importDock() throws {
        let parsed = try DockImporter.parse(Data(contentsOf: dockURL))
        let finder = LauncherItem(name: "访达", path: "/System/Library/CoreServices/Finder.app", bundleIdentifier: "com.apple.finder")
        let all = LauncherItem.unique([finder] + parsed).filter { $0.bundleIdentifier != Bundle.main.bundleIdentifier }
        if configuration.items != all {
            configuration.items = all
            icons.removeAll()
            persist()
        }
        lastDockChange = try? dockURL.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
    }

    func reimportDock() {
        do { try importDock(); message = "已从 Dock 导入 \(items.count) 个应用。" }
        catch { message = error.localizedDescription }
    }

    func refreshDockIfNeeded() {
        guard configuration.followsDock else { return }
        let modified = try? dockURL.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
        guard modified == nil || modified != lastDockChange else { return }
        do { try importDock() }
        catch { message = "Dock 同步暂时失败，已保留现有列表：\(error.localizedDescription)" }
    }

    func setFollowsDock(_ enabled: Bool) {
        if enabled {
            do { try importDock() }
            catch { message = error.localizedDescription; return }
        }
        configuration.followsDock = enabled
        persist()
    }

    func setGestureOpeningMode(_ value: GestureOpeningMode) { configuration.gestureOpeningMode = value; persist() }
    func updateActivation(_ change: (inout ActivationConfiguration) -> Void) {
        var value = configuration.activationSettings
        change(&value)
        configuration.activation = value
        persist()
    }
    func setColumnCount(_ value: Int) {
        configuration.columnCount = PaletteLayout.clampedColumnCount(value)
        persist()
    }
    func setIconSize(_ value: Int) { configuration.iconSize = PaletteLayout.clampedIconSize(value); persist() }
    func setIconSpacing(_ value: Int) { configuration.iconSpacing = PaletteLayout.clampedIconSpacing(value); persist() }
    func setShowsAppNames(_ value: Bool) { configuration.showsAppNames = value; persist() }
    func setSearchScope(_ value: PaletteSearchScope) { configuration.searchScope = value; persist() }
    func updateTabSwitching(_ change: (inout PaletteTabSwitching) -> Void) {
        change(&configuration.tabSwitching)
        persist()
    }

    func setThemeColor(_ color: PaletteRGBColor) { configuration.theme.accent = color; persist() }
    func setRunningDotColor(_ color: PaletteRGBColor) { configuration.theme.runningDotColor = color; persist() }
    func setRunningDotSize(_ value: Int) { configuration.theme.setDotSize(value); persist() }
    func resetTheme() { configuration.theme = PaletteTheme(); persist() }

    func setTabColor(_ color: PaletteRGBColor, for moduleID: String, role: PaletteTabColorRole) {
        var appearance = configuration.tabAppearances[moduleID] ?? PaletteTabAppearance()
        guard appearance[role] != color else { return }
        appearance[role] = color
        configuration.tabAppearances[moduleID] = appearance
        persist()
    }

    func resetTabAppearance(_ moduleID: String) {
        guard configuration.tabAppearances[moduleID] != nil else { return }
        configuration.tabAppearances.removeValue(forKey: moduleID)
        persist()
    }

    func chooseApplications() {
        guard !configuration.followsDock else { return }
        let picker = NSOpenPanel()
        picker.title = "添加应用"
        picker.prompt = "添加"
        picker.allowedContentTypes = [.applicationBundle]
        picker.canChooseFiles = true
        picker.canChooseDirectories = false
        picker.allowsMultipleSelection = true
        picker.directoryURL = URL(fileURLWithPath: "/Applications")
        if picker.runModal() == .OK { addApplications(picker.urls) }
    }

    func addApplications(_ urls: [URL]) {
        guard !configuration.followsDock else { return }
        let additions = urls.compactMap { url -> LauncherItem? in
            guard url.isFileURL, url.pathExtension.lowercased() == "app", let bundle = Bundle(url: url),
                  bundle.bundleIdentifier != Bundle.main.bundleIdentifier else { return nil }
            let name = bundle.localizedInfoDictionary?["CFBundleDisplayName"] as? String
                ?? bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String
                ?? FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
            return LauncherItem(name: name, path: url.path, bundleIdentifier: bundle.bundleIdentifier)
        }
        let previous = items.count
        configuration.items = LauncherItem.unique(items + additions)
        persist()
        message = "已添加 \(items.count - previous) 个应用。"
    }

    func remove(_ id: String) {
        guard !configuration.followsDock else { return }
        configuration.items.removeAll { $0.id == id }
        persist()
    }

    func move(_ id: String, to targetID: String) {
        guard !configuration.followsDock, id != targetID,
              let source = items.firstIndex(where: { $0.id == id }),
              let destination = items.firstIndex(where: { $0.id == targetID }) else { return }
        let item = configuration.items.remove(at: source)
        configuration.items.insert(item, at: destination)
        persist()
    }

    func move(_ id: String, offset: Int) {
        guard let index = items.firstIndex(where: { $0.id == id }), items.indices.contains(index + offset) else { return }
        move(id, to: items[index + offset].id)
    }

    func resolvedURL(for item: LauncherItem) -> URL? {
        let original = URL(fileURLWithPath: item.path)
        if FileManager.default.fileExists(atPath: item.path) { return original }
        return item.bundleIdentifier.flatMap { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) }
    }

    func icon(for item: LauncherItem) -> NSImage {
        if let cached = icons[item.id] { return cached }
        let image = resolvedURL(for: item).map { NSWorkspace.shared.icon(forFile: $0.path) }
            ?? NSImage(named: NSImage.applicationIconName) ?? NSImage(size: NSSize(width: 48, height: 48))
        icons[item.id] = image
        return image
    }

    func launch(_ item: LauncherItem) {
        guard let url = resolvedURL(for: item) else {
            showLaunchError("找不到“\(item.name)”。请在管理应用中移除旧条目并重新添加。")
            return
        }
        let options = NSWorkspace.OpenConfiguration()
        options.activates = true
        options.addsToRecentItems = false
        NSWorkspace.shared.openApplication(at: url, configuration: options) { [weak self] _, error in
            guard let error else { return }
            Task { @MainActor in self?.showLaunchError("无法打开“\(item.name)”：\(error.localizedDescription)") }
        }
    }

    private func showLaunchError(_ text: String) {
        message = text
        let alert = NSAlert()
        alert.messageText = "应用未能打开"
        alert.informativeText = text
        alert.addButton(withTitle: "好")
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }

    func refreshRunningApps() {
        let applications = NSWorkspace.shared.runningApplications.filter { !$0.isTerminated }
        let ids = Set(applications.compactMap(\.bundleIdentifier))
        if ids != runningBundleIDs { runningBundleIDs = ids }
        let candidates = applications.filter {
            $0.activationPolicy == .regular && $0.processIdentifier != ProcessInfo.processInfo.processIdentifier
        }.sorted {
            let first = $0.launchDate ?? .distantPast, second = $1.launchDate ?? .distantPast
            return first == second ? $0.processIdentifier < $1.processIdentifier : first < second
        }.compactMap { app -> LauncherItem? in
            guard let url = app.bundleURL else { return nil }
            return LauncherItem(name: app.localizedName ?? url.deletingPathExtension().lastPathComponent,
                                path: url.path, bundleIdentifier: app.bundleIdentifier)
        }
        let snapshot = RunningAppList.ordered(candidates, preferred: items, previous: runningItems)
        if snapshot != runningItems { runningItems = snapshot }
        preparePaletteIcons()
    }

    private func persist() {
        preparePaletteIcons()
        guard canPersist else { return }
        do { try file.save(configuration) }
        catch { message = "配置未能保存：\(error.localizedDescription)" }
    }

    private func preparePaletteIcons() {
        paletteIcons.prepareCatalog(items + runningItems + catalogItems, size: CGFloat(configuration.iconSize))
    }
}
