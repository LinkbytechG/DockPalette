import AppKit
import Combine
import DockPaletteCore
import UniformTypeIdentifiers

/// Everything the store reads from outside the process. Tests substitute a temporary directory,
/// a scripted Dock and a fixed catalog without touching the user's live settings.
struct StoreEnvironment {
    var dataDirectory: URL
    /// Read-only. Must never write to the Dock's preferences.
    var readDock: () throws -> [LauncherItem]
    var loadCatalog: @Sendable (String?) -> AppCatalogSnapshot
    var ownBundleIdentifier: String?
    /// Workspace notifications plus the Dock sync timer; off for tests.
    var monitorsSystem = true
    /// Coalesces rapid edits such as dragging a color wheel into one atomic write.
    var saveDelay: TimeInterval = 0.4
    /// A scan stuck on a network volume must not leave the catalog "loading" forever.
    var catalogTimeout: TimeInterval = 20

    static func live(processEnvironment: [String: String] = ProcessInfo.processInfo.environment) -> Self {
        Self(dataDirectory: dataDirectory(environment: processEnvironment,
                                          home: FileManager.default.homeDirectoryForCurrentUser,
                                          currentDirectory: FileManager.default.currentDirectoryPath),
             readDock: {
                 // cfprefsd holds the Dock's current values; the plist on disk is written lazily and can lag behind.
                 let value = CFPreferencesCopyAppValue("persistent-apps" as CFString, "com.apple.dock" as CFString)
                 return try DockImporter.parse(persistentApps: value)
             },
             loadCatalog: { AppCatalog.load(excluding: $0) },
             ownBundleIdentifier: Bundle.main.bundleIdentifier)
    }

    static let dataDirectoryVariable = "DOCKPALETTE_DATA_DIR"

    /// An empty value is ignored, `~` expands to the home folder, and a relative path is taken from the launch directory.
    static func dataDirectory(environment: [String: String], home: URL, currentDirectory: String) -> URL {
        guard let raw = isolatedDataPath(environment) else {
            return home.appendingPathComponent("Library/Application Support/DockPalette", isDirectory: true)
        }
        var path = raw
        if path == "~" { path = home.path }
        else if path.hasPrefix("~/") { path = home.path + String(path.dropFirst()) }
        let url = path.hasPrefix("/") ? URL(fileURLWithPath: path, isDirectory: true)
            : URL(fileURLWithPath: currentDirectory, isDirectory: true).appendingPathComponent(path, isDirectory: true)
        return url.standardizedFileURL
    }

    static func isolatedDataPath(_ environment: [String: String]) -> String? {
        guard let raw = environment[dataDirectoryVariable]?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else { return nil }
        return raw
    }
}

/// DOCK and APP each own an interaction model. Share the normalized search text instead of building it twice.
@MainActor
final class SearchIndexCache {
    private var entries: [(items: [LauncherItem], index: AppSearchIndex)] = []

    func index(for items: [LauncherItem]) -> AppSearchIndex {
        if let hit = entries.first(where: { $0.items == items }) { return hit.index }
        let index = AppSearchIndex(items)
        entries.insert((items, index), at: 0)
        if entries.count > 8 { entries.removeLast() }
        return index
    }
}

@MainActor
final class ApplicationStore: ObservableObject {
    @Published private(set) var configuration = PaletteConfiguration() {
        didSet {
            guard oldValue.items != configuration.items || oldValue.iconSize != configuration.iconSize else { return }
            if oldValue.items != configuration.items {
                let ids = Set(configuration.items.map(\.id))
                icons = icons.filter { ids.contains($0.key) }
                missingItems.removeAll()
            }
            preparePaletteIcons()
        }
    }
    @Published var message: String?
    @Published var isRecordingActivation = false
    @Published var activationStatus: String?
    @Published var mouseAccessNeeded = false
    /// The saved file could not be read. It is left untouched and nothing is written until the user starts over.
    @Published private(set) var configurationReadFailed = false
    @Published private(set) var runningBundleIDs = Set<String>()
    @Published private(set) var runningItems: [LauncherItem] = []
    @Published private(set) var catalogItems: [LauncherItem] = []
    @Published private(set) var catalogLoading = false
    @Published private(set) var catalogSource = "正在读取应用…"
    @Published private(set) var displays: [PaletteDisplay] = []
    let isFirstLaunch: Bool
    let paletteIcons = PaletteIconCache()
    let searchIndexes = SearchIndexCache()
    private let environment: StoreEnvironment
    private let file: ConfigurationFile
    private var lastCatalogRefresh = Date.distantPast
    private var catalogGeneration = 0
    private var pendingSave: DispatchWorkItem?
    private var syncTimer: Timer?
    private var observers: [NSObjectProtocol] = []
    private var icons: [String: NSImage] = [:]
    /// Settings rows ask on every redraw; the answer needs a file check and a LaunchServices lookup.
    private var missingItems: [String: Bool] = [:]
    private var dockFailure: (message: String, attempts: Int)?
    private var nextDockAttempt = Date.distantPast

    init(environment: StoreEnvironment = .live()) {
        self.environment = environment
        file = ConfigurationFile(url: environment.dataDirectory.appendingPathComponent("state.json"))
        isFirstLaunch = !FileManager.default.fileExists(atPath: file.url.path)
        do {
            if let saved = try file.load() {
                configuration = saved
                configuration.items = LauncherItem.unique(saved.items)
            } else {
                try applyDock()
            }
        } catch {
            if !isFirstLaunch { configurationReadFailed = true }
            message = isFirstLaunch
                ? "首次导入未完成：\(ConfigurationFile.describe(error))"
                : "配置读取失败的原因：\(ConfigurationFile.describe(error))"
        }
        flushPendingSave()
        refreshRunningApps()
        refreshCatalog()
        refreshDisplays()
        guard environment.monitorsSystem else { return }
        observers.append(NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                                                 object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshDisplays() }
        })
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            observers.append(NSWorkspace.shared.notificationCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                let launchedURL = name == NSWorkspace.didLaunchApplicationNotification ? app?.bundleURL : nil
                let launchedID = app?.bundleIdentifier
                MainActor.assumeIsolated {
                    self?.refreshRunningApps()
                    self?.refreshCatalog()
                    if let launchedURL { self?.applicationLaunched(at: launchedURL, bundleIdentifier: launchedID) }
                }
            })
        }
        syncTimer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshDockIfNeeded() }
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
        catalogGeneration += 1
        let generation = catalogGeneration
        let identifier = environment.ownBundleIdentifier
        let load = environment.loadCatalog
        Task { [weak self] in
            let snapshot = await Task.detached(priority: .utility) { load(identifier) }.value
            self?.finishCatalog(snapshot, generation: generation)
        }
        let timeout = environment.catalogTimeout
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(timeout * 1_000_000_000))
            self?.abandonCatalog(generation: generation)
        }
    }

    private func finishCatalog(_ snapshot: AppCatalogSnapshot, generation: Int) {
        // A newer scan supersedes this one. A scan that only timed out is still the newest result.
        guard generation == catalogGeneration else { return }
        // A temporary scan failure must not erase an already usable catalog.
        if (!snapshot.items.isEmpty || catalogItems.isEmpty), snapshot.items != catalogItems {
            catalogItems = snapshot.items
            missingItems.removeAll()
            preparePaletteIcons()
        }
        if catalogSource != snapshot.source { catalogSource = snapshot.source }
        lastCatalogRefresh = Date()
        if catalogLoading { catalogLoading = false }
    }

    private func abandonCatalog(generation: Int) {
        guard generation == catalogGeneration, catalogLoading else { return }
        catalogLoading = false
        lastCatalogRefresh = Date()
        catalogSource = "应用目录读取超时，暂用上次结果"
    }

    func setDockFixedRows(_ value: Int) { set(\.dockFixedRows, PaletteLayout.clampedRowCount(value)) }
    func setDockRunningRows(_ value: Int) { set(\.dockRunningRows, PaletteLayout.clampedRowCount(value)) }
    func setRowCount(_ value: Int) { set(\.rowCount, PaletteLayout.clampedRowCount(value)) }
    func refreshDisplays() {
        let connected = ScreenCatalog.connected()
        if connected != displays { displays = connected }
    }

    func setScreenTarget(_ value: PaletteScreenTarget) {
        refreshDisplays()
        var placement = configuration.placement
        placement.screen = value
        if value == .specified, placement.displayID == nil,
           let display = placement.resolvedDisplay(in: displays, pointer: NSEvent.mouseLocation) {
            placement.displayID = display.id
            placement.displayName = display.name
        }
        set(\.placement, placement)
    }

    func setSpecifiedDisplay(_ id: String) {
        guard let display = displays.first(where: { $0.id == id }) else { return }
        var placement = configuration.placement
        placement.displayID = id
        placement.displayName = display.name
        set(\.placement, placement)
    }

    func setPanelPosition(_ value: PalettePosition) { set(\.placement.position, value) }

    func moveModule(_ id: String, offset: Int) {
        let visible = configuration.modules.map(\.id)
        guard let index = visible.firstIndex(of: id), visible.indices.contains(index + offset) else { return }
        var order = PaletteModules.normalizedOrder(configuration.moduleOrder)
        guard let source = order.firstIndex(of: id), let target = order.firstIndex(of: visible[index + offset]) else { return }
        order.swapAt(source, target)
        set(\.moduleOrder, order)
    }

    /// Applies the Dock's pinned apps. Never writes to the Dock. A read failure, or a Dock that
    /// suddenly has no apps (reset, migration, a half-written state), keeps the current list.
    @discardableResult
    private func applyDock() throws -> Bool {
        let parsed = try environment.readDock()
        if parsed.isEmpty && !items.isEmpty { throw DockImportError.noApplications }
        let finder = LauncherItem(name: "访达", path: "/System/Library/CoreServices/Finder.app", bundleIdentifier: "com.apple.finder")
        let all = LauncherItem.unique([finder] + parsed).filter { !AppBundleInfo.isSameApp($0.bundleIdentifier, as: environment.ownBundleIdentifier) }
        guard configuration.items != all else { return false }
        if !configuration.items.isEmpty { configuration.previousItems = configuration.items }
        configuration.items = all
        icons.removeAll()
        persist()
        return true
    }

    func reimportDock() {
        do { try applyDock(); message = "已从 Dock 导入 \(items.count) 个应用。" }
        catch { message = "\(error.localizedDescription)现有列表未改动。" }
    }

    func refreshDockIfNeeded(now: Date = Date()) {
        guard configuration.followsDock, !configurationReadFailed, now >= nextDockAttempt else { return }
        do {
            try applyDock()
            if let dockFailure, message == dockFailure.message { message = nil }
            dockFailure = nil
            nextDockAttempt = .distantPast
        } catch {
            let text = "Dock 同步暂时失败，已保留现有列表：\(error.localizedDescription)"
            let attempts = (dockFailure?.attempts ?? 0) + 1
            // Show each distinct failure once instead of rewriting the banner on every retry.
            if dockFailure?.message != text { message = text }
            dockFailure = (text, attempts)
            nextDockAttempt = now.addingTimeInterval(min(60, 3 * pow(2, Double(attempts - 1))))
        }
    }

    func setFollowsDock(_ enabled: Bool) {
        if enabled {
            do { try applyDock() }
            catch { message = "\(error.localizedDescription)未启用跟随 Dock。"; return }
            dockFailure = nil
            nextDockAttempt = .distantPast
        }
        set(\.followsDock, enabled)
    }

    var previousItems: [LauncherItem]? { configuration.previousItems }

    /// Swaps back to the list from before the last Dock import. Following stops, or the next sync would undo it.
    func restorePreviousItems() {
        guard let previous = configuration.previousItems, !previous.isEmpty else { return }
        configuration.previousItems = configuration.items
        configuration.items = previous
        configuration.followsDock = false
        icons.removeAll()
        persist()
        message = "已恢复导入前的 \(previous.count) 个应用，并关闭跟随 Dock。"
    }

    /// Moves the unreadable file aside and starts over from the Dock, so changes can be saved again.
    func backUpUnreadableConfigurationAndStartOver() {
        guard configurationReadFailed else { return }
        do {
            let backup = try file.backUpUnreadableFile()
            configurationReadFailed = false
            configuration = PaletteConfiguration()
            var note = ""
            do { try applyDock() } catch { note = "Dock 导入未完成：\(error.localizedDescription)" }
            persist()
            flushPendingSave()
            message = "原配置已备份为 \(backup.lastPathComponent)，已使用新的配置。\(note)"
        } catch {
            message = "未能备份原配置，仍未写入任何更改：\(error.localizedDescription)"
        }
    }

    func setGestureOpeningMode(_ value: GestureOpeningMode) { set(\.gestureOpeningMode, value) }
    func updateActivation(_ change: (inout ActivationConfiguration) -> Void) {
        var value = configuration.activationSettings
        change(&value)
        set(\.activation, value)
    }
    func setColumnCount(_ value: Int) { set(\.columnCount, PaletteLayout.clampedColumnCount(value)) }
    func setIconSize(_ value: Int) { set(\.iconSize, PaletteLayout.clampedIconSize(value)) }
    func setIconSpacing(_ value: Int) { set(\.iconSpacing, PaletteLayout.clampedIconSpacing(value)) }
    func setShowsAppNames(_ value: Bool) { set(\.showsAppNames, value) }
    func setSearchScope(_ value: PaletteSearchScope) { set(\.searchScope, value) }
    func updateTabSwitching(_ change: (inout PaletteTabSwitching) -> Void) {
        var value = configuration.tabSwitching
        change(&value)
        set(\.tabSwitching, value)
    }

    func setThemeColor(_ color: PaletteRGBColor) { set(\.theme.accent, color) }
    func setRunningDotColor(_ color: PaletteRGBColor) { set(\.theme.runningDotColor, color) }
    func setRunningDotSize(_ value: Int) {
        var theme = configuration.theme
        theme.setDotSize(value)
        set(\.theme, theme)
    }
    func resetTheme() { set(\.theme, PaletteTheme()) }

    func setTabColor(_ color: PaletteRGBColor, for moduleID: String, role: PaletteTabColorRole) {
        var appearance = configuration.tabAppearances[moduleID] ?? PaletteTabAppearance()
        appearance[role] = color
        set(\.tabAppearances[moduleID], appearance)
    }

    func resetTabAppearance(_ moduleID: String) { set(\.tabAppearances[moduleID], nil) }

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
                  !AppBundleInfo.isSameApp(bundle.bundleIdentifier, as: environment.ownBundleIdentifier) else { return nil }
            return LauncherItem(name: AppBundleInfo.displayName(of: bundle, at: url), path: url.path,
                                bundleIdentifier: bundle.bundleIdentifier)
        }
        let previous = items.count
        set(\.items, LauncherItem.unique(items + additions))
        message = "已添加 \(items.count - previous) 个应用。"
    }

    func remove(_ id: String) {
        guard !configuration.followsDock else { return }
        set(\.items, items.filter { $0.id != id })
    }

    func move(_ id: String, to targetID: String) {
        guard !configuration.followsDock, id != targetID,
              let source = items.firstIndex(where: { $0.id == id }),
              let destination = items.firstIndex(where: { $0.id == targetID }) else { return }
        var reordered = items
        let item = reordered.remove(at: source)
        reordered.insert(item, at: destination)
        set(\.items, reordered)
    }

    func move(_ id: String, offset: Int) {
        guard let index = items.firstIndex(where: { $0.id == id }), items.indices.contains(index + offset) else { return }
        move(id, to: items[index + offset].id)
    }

    func isMissing(_ item: LauncherItem) -> Bool {
        let key = item.id + "|" + item.path
        if let cached = missingItems[key] { return cached }
        let missing = item.resolvedURL == nil
        missingItems[key] = missing
        return missing
    }

    func icon(for item: LauncherItem) -> NSImage {
        if let cached = icons[item.id] { return cached }
        let image = item.resolvedURL.map { NSWorkspace.shared.icon(forFile: $0.path) }
            ?? NSImage(named: NSImage.applicationIconName) ?? NSImage(size: NSSize(width: 48, height: 48))
        icons[item.id] = image
        return image
    }

    /// An app updated in place usually relaunches. Refresh its icons only if its bundle actually changed.
    private func applicationLaunched(at url: URL, bundleIdentifier: String?) {
        let path = url.standardizedFileURL.path
        let matches = LauncherItem.unique(items + runningItems + catalogItems).filter {
            $0.path == path || ($0.bundleIdentifier != nil && $0.bundleIdentifier == bundleIdentifier)
        }
        for item in matches where paletteIcons.reloadIfSourceChanged(item) {
            icons.removeValue(forKey: item.id)
        }
        missingItems.removeAll()
    }

    func launch(_ item: LauncherItem) {
        guard let url = item.resolvedURL else {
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
        guard snapshot != runningItems else { return }
        runningItems = snapshot
        preparePaletteIcons()
    }

    /// Writes only when the value changes, so redraw-driven bindings and repeated clicks stay free.
    private func set<Value: Equatable>(_ keyPath: WritableKeyPath<PaletteConfiguration, Value>, _ value: Value) {
        guard configuration[keyPath: keyPath] != value else { return }
        configuration[keyPath: keyPath] = value
        persist()
    }

    private func persist() {
        guard !configurationReadFailed else { return }
        pendingSave?.cancel()
        let work = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.saveNow() } }
        pendingSave = work
        DispatchQueue.main.asyncAfter(deadline: .now() + environment.saveDelay, execute: work)
    }

    /// Called on quit and wherever the file must be current before continuing.
    func flushPendingSave() {
        guard let pendingSave else { return }
        pendingSave.cancel()
        saveNow()
    }

    private func saveNow() {
        pendingSave = nil
        guard !configurationReadFailed else { return }
        do { try file.save(configuration) }
        catch { message = "配置未能保存：\(error.localizedDescription)" }
    }

    private func preparePaletteIcons() {
        paletteIcons.prepareCatalog(items + runningItems + catalogItems, size: CGFloat(configuration.iconSize))
    }
}
