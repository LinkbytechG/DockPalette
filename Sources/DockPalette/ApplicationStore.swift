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
    /// Scans the app folders, reading Launchpad's database first when asked. Read-only.
    var loadCatalog: @Sendable (_ excluding: String?, _ includesLaunchpad: Bool) -> AppCatalogSnapshot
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
             loadCatalog: { AppCatalog.load(excluding: $0, includesLaunchpad: $1) },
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

/// Every tab owns an interaction model. Share the normalized search text instead of building it per tab.
@MainActor
final class SearchIndexCache {
    private var entries: [(items: [LauncherItem], index: AppSearchIndex)] = []

    func index(for items: [LauncherItem]) -> AppSearchIndex {
        if let hit = entries.first(where: { $0.items == items }) { return hit.index }
        let index = AppSearchIndex(items)
        entries.insert((items, index), at: 0)
        if entries.count > 16 { entries.removeLast() }
        return index
    }
}

/// A tab's lists, published together so each panel re-indexes once per change.
struct TabItemList: Equatable {
    var visible: [LauncherItem] = []
    /// Hidden apps included: a global search still finds them.
    var all: [LauncherItem] = []
    /// APP only: installed since an independent list last offered new apps.
    var new: [LauncherItem] = []
}

@MainActor
final class ApplicationStore: ObservableObject {
    static let customTitleRule = "标签名称不能为空，最多 4 个汉字或 8 个字母。"

    @Published private(set) var configuration = PaletteConfiguration() {
        didSet {
            if oldValue.apps != configuration.apps { recomputeApps() }
            if oldValue.dockAllItems != configuration.dockAllItems || oldValue.dockHidden != configuration.dockHidden { recomputeDock() }
            guard oldValue.items != configuration.items || oldValue.iconSize != configuration.iconSize
                    || oldValue.customModules != configuration.customModules else { return }
            if oldValue.items != configuration.items {
                let ids = Set((dockList.all + appsList.all + customItems).map(\.id))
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
    /// The raw scan. The APP tab shows `appsList`, which applies following, hiding and the independent list.
    @Published private(set) var catalogItems: [LauncherItem] = []
    @Published private(set) var appsList = TabItemList()
    /// The DOCK tab's fixed list after following, hiding and hand-added apps; `items` is the stored list itself.
    @Published private(set) var dockList = TabItemList()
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
    /// A forced scan asked for while another was running, for example after the source changed.
    private var catalogRefreshQueued = false
    /// An independent APP list waits for a complete scan with the chosen source before it is replaced.
    private var pendingAppsResync = false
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
        // Property observers do not run during init.
        recomputeDock()
        recomputeApps()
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
    /// Running apps the DOCK tab shows below its fixed list; a hidden fixed app may appear here.
    var unfixedRunningItems: [LauncherItem] { RunningAppList.excludingFixed(runningItems, fixed: dockList.visible) }

    func items(for moduleID: String) -> [LauncherItem] {
        switch moduleID {
        case PaletteModules.dock: return dockList.visible
        case PaletteModules.apps: return appsList.visible
        case PaletteModules.running: return runningItems
        default: return configuration.customModules.first { $0.id == moduleID }?.items ?? []
        }
    }

    func refreshCatalog(force: Bool = false) {
        guard !catalogLoading else {
            if force { catalogRefreshQueued = true }
            return
        }
        guard force || Date().timeIntervalSince(lastCatalogRefresh) > 30 else { return }
        catalogLoading = true
        catalogGeneration += 1
        let generation = catalogGeneration
        let identifier = environment.ownBundleIdentifier
        let includesLaunchpad = configuration.apps.source.includesLaunchpad
        let load = environment.loadCatalog
        Task { [weak self] in
            let snapshot = await Task.detached(priority: .utility) { load(identifier, includesLaunchpad) }.value
            self?.finishCatalog(snapshot, generation: generation, includesLaunchpad: includesLaunchpad)
        }
        let timeout = environment.catalogTimeout
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(timeout * 1_000_000_000))
            self?.abandonCatalog(generation: generation)
        }
    }

    private func finishCatalog(_ snapshot: AppCatalogSnapshot, generation: Int, includesLaunchpad: Bool) {
        // A newer scan supersedes this one. A scan that only timed out is still the newest result.
        guard generation == catalogGeneration else { return }
        // A temporary scan failure must not erase an already usable catalog.
        if (!snapshot.items.isEmpty || catalogItems.isEmpty), snapshot.items != catalogItems {
            catalogItems = snapshot.items
            missingItems.removeAll()
        }
        if catalogSource != snapshot.source { catalogSource = snapshot.source }
        lastCatalogRefresh = Date()
        if catalogLoading { catalogLoading = false }
        let currentSource = includesLaunchpad == configuration.apps.source.includesLaunchpad
        if pendingAppsResync && currentSource { completeAppsResync(snapshot.items) }
        recomputeApps()
        if catalogRefreshQueued || !currentSource {
            catalogRefreshQueued = false
            refreshCatalog(force: true)
        }
    }

    private func abandonCatalog(generation: Int) {
        guard generation == catalogGeneration, catalogLoading else { return }
        catalogLoading = false
        lastCatalogRefresh = Date()
        catalogSource = "应用目录读取超时，暂用上次结果"
        if pendingAppsResync {
            pendingAppsResync = false
            message = "应用目录读取超时，APP 列表未改动。"
        }
    }

    private func recomputeDock() {
        let next = TabItemList(visible: configuration.dockVisibleItems, all: configuration.dockAllItems)
        guard next != dockList else { return }
        dockList = next
        missingItems.removeAll()
        preparePaletteIcons()
    }

    private func recomputeApps() {
        let apps = configuration.apps
        let next = TabItemList(visible: apps.visibleItems(catalog: catalogItems), all: apps.allItems(catalog: catalogItems),
                            new: apps.newItems(catalog: catalogItems))
        guard next != appsList else { return }
        appsList = next
        missingItems.removeAll()
        preparePaletteIcons()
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
        let listed = configuration.allModules.map(\.id)
        guard let index = listed.firstIndex(of: id), listed.indices.contains(index + offset) else { return }
        var order = PaletteModules.normalizedOrder(configuration.moduleOrder + configuration.customModules.map(\.id))
        guard let source = order.firstIndex(of: id), let target = order.firstIndex(of: listed[index + offset]) else { return }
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

    /// Following replaces the list with the Dock's (the old one is kept for restore); leaving keeps what the tab held.
    func setFollowsDock(_ enabled: Bool) {
        guard enabled else {
            update { $0.stopFollowingDock() }
            return
        }
        do { try applyDock() }
        catch { message = "\(error.localizedDescription)未启用跟随 Dock。"; return }
        dockFailure = nil
        nextDockAttempt = .distantPast
        set(\.followsDock, true)
    }

    /// Reads the Dock now instead of waiting for the next check, skipping any retry delay.
    func syncDockNow() {
        nextDockAttempt = .distantPast
        dockFailure = nil
        refreshDockIfNeeded()
    }

    func setDockItemHidden(_ item: LauncherItem, hidden: Bool) { update { $0.setDockItem(item.id, hidden: hidden) } }

    func setDockRegion(_ region: PaletteGridRegion, visible: Bool) {
        var applied = false
        update { applied = $0.setDockRegion(region, visible: visible) }
        if !applied { message = "固定应用和运行中至少要显示一个。" }
    }

    func setSearchUsesEnglishInput(_ value: Bool) { set(\.searchUsesEnglishInput, value) }
    func setShowsDockIcon(_ value: Bool) { set(\.showsDockIcon, value) }
    func isDockItemHidden(_ item: LauncherItem) -> Bool { configuration.isDockItemHidden(item) }
    func canRemoveDockItem(_ item: LauncherItem) -> Bool { configuration.canRemoveDockItem(item) }

    var previousItems: [LauncherItem]? { configuration.previousItems }

    /// Swaps back to the list from before the last Dock import. Following stops, or the next sync would undo it.
    func restorePreviousItems() {
        guard let previous = configuration.previousItems, !previous.isEmpty else { return }
        update {
            $0.previousItems = $0.items
            $0.items = previous
            $0.dockAdded = []
            $0.followsDock = false
        }
        icons.removeAll()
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
        let urls = openApplicationPanel()
        if !urls.isEmpty { addApplications(urls) }
    }

    /// While following, added apps stay after the Dock's pinned apps; otherwise they go to the end of the list.
    func addApplications(_ urls: [URL]) {
        var count = 0
        update { count = $0.addDockItems(launcherItems(from: urls)) }
        message = "已添加 \(count) 个应用。"
    }

    /// Lets the user pick app bundles from Finder; DockPalette itself is never offered back.
    func pickApplications() -> [LauncherItem] { launcherItems(from: openApplicationPanel()) }

    func launcherItems(from urls: [URL]) -> [LauncherItem] {
        urls.compactMap { url -> LauncherItem? in
            guard url.isFileURL, url.pathExtension.lowercased() == "app", let bundle = Bundle(url: url),
                  !AppBundleInfo.isSameApp(bundle.bundleIdentifier, as: environment.ownBundleIdentifier) else { return nil }
            return LauncherItem(name: AppBundleInfo.displayName(of: bundle, at: url), path: url.path,
                                bundleIdentifier: bundle.bundleIdentifier)
        }
    }

    private func openApplicationPanel() -> [URL] {
        let picker = NSOpenPanel()
        picker.title = "添加应用"
        picker.prompt = "添加"
        picker.allowedContentTypes = [.applicationBundle]
        picker.canChooseFiles = true
        picker.canChooseDirectories = false
        picker.allowsMultipleSelection = true
        picker.directoryURL = URL(fileURLWithPath: "/Applications")
        return picker.runModal() == .OK ? picker.urls : []
    }

    // MARK: APP tab

    /// Switching to an independent list starts from what the tab shows; a new source triggers a fresh scan.
    func selectAppsSync(mode: PaletteAppsConfiguration.Mode, source: PaletteAppsConfiguration.Source) {
        let sourceChanged = source != configuration.apps.source
        update { $0.apps.select(mode: mode, source: source, catalog: catalogItems) }
        if sourceChanged { refreshCatalog(force: true) }
    }

    /// Scans again with the chosen source and replaces the independent list only with that complete result.
    func resyncApps(source: PaletteAppsConfiguration.Source) {
        guard configuration.apps.mode == .independent else { return }
        set(\.apps.source, source)
        pendingAppsResync = true
        refreshCatalog(force: true)
    }

    private func completeAppsResync(_ catalog: [LauncherItem]) {
        pendingAppsResync = false
        guard !catalog.isEmpty else {
            message = "应用目录没有读到任何应用，APP 列表未改动。"
            return
        }
        update { $0.apps.resync(catalog: catalog) }
        message = "已重新同步 APP 列表，共 \(configuration.apps.items.count) 个应用；原来的列表可以恢复。"
    }

    func setAppHidden(_ item: LauncherItem, hidden: Bool) { update { $0.apps.setHidden(item.id, hidden) } }
    func isAppHidden(_ item: LauncherItem) -> Bool { configuration.apps.isHidden(item) }
    func canRemoveApp(_ item: LauncherItem) -> Bool { configuration.apps.canRemove(item, catalog: catalogItems) }
    func removeApp(_ id: String) { update { $0.apps.remove(id, catalog: catalogItems) } }
    func moveApp(_ id: String, to targetID: String) { update { $0.apps.move(id, to: targetID) } }
    func moveApp(_ id: String, offset: Int) { update { $0.apps.move(id, offset: offset) } }

    func chooseAppsApplications() {
        let picked = pickApplications()
        guard !picked.isEmpty else { return }
        addAppsApplications(picked)
    }

    func addAppsApplications(_ picked: [LauncherItem]) {
        var count = 0
        update { count = $0.apps.add(picked, catalog: catalogItems) }
        message = "已在 APP 中添加 \(count) 个应用。"
    }

    func acceptNewApps() { update { $0.apps.acceptNew(catalog: catalogItems) } }
    func ignoreNewApps() { update { $0.apps.ignoreNew(catalog: catalogItems) } }

    func restorePreviousApps() {
        let count = configuration.apps.previousItems?.count ?? 0
        guard count > 0 else { return }
        update { $0.apps.restorePrevious(catalog: catalogItems) }
        message = "已恢复之前的 \(count) 个应用，APP 改为独立维护。"
    }

    // MARK: Tabs

    func setModule(_ id: String, visible: Bool) {
        var applied = false
        update { applied = $0.setModule(id, visible: visible) }
        guard !applied else { return }
        message = visible ? "最多同时显示 \(PaletteModules.maxVisible) 个标签，请先隐藏一个。" : "至少要保留一个显示的标签。"
    }

    @discardableResult
    func addCustomModule(title: String, items: [LauncherItem]) -> Bool {
        var id: String?
        update { id = $0.addCustomModule(title: title, items: items) }
        guard let id else {
            message = Self.customTitleRule
            return false
        }
        if configuration.hiddenModules.contains(id) {
            message = "已有 \(PaletteModules.maxVisible) 个标签在显示，新标签先隐藏；在“标签”页打开显示即可。"
        }
        return true
    }

    @discardableResult
    func updateCustomModule(_ id: String, title: String, items: [LauncherItem]) -> Bool {
        guard PaletteCustomModule.normalizedTitle(title) != nil else {
            message = Self.customTitleRule
            return false
        }
        update { $0.updateCustomModule(id, title: title, items: items) }
        return configuration.customModules.contains { $0.id == id }
    }

    func removeCustomModule(_ id: String) { update { $0.removeCustomModule(id) } }

    /// While following, only hand-added apps can be removed; hide pinned ones instead.
    func remove(_ id: String) { update { $0.removeDockItem(id) } }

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
        let matches = LauncherItem.unique(dockList.all + runningItems + appsList.all + customItems).filter {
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
        let snapshot = RunningAppList.ordered(candidates, preferred: dockList.all, previous: runningItems)
        guard snapshot != runningItems else { return }
        runningItems = snapshot
        preparePaletteIcons()
    }

    /// Applies several changes as one edit; nothing is written when they leave the configuration as it was.
    private func update(_ change: (inout PaletteConfiguration) -> Void) {
        var next = configuration
        change(&next)
        guard next != configuration else { return }
        configuration = next
        persist()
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

    private var customItems: [LauncherItem] { configuration.customModules.flatMap(\.items) }

    private func preparePaletteIcons() {
        paletteIcons.prepareCatalog(dockList.all + runningItems + appsList.all + customItems, size: CGFloat(configuration.iconSize))
    }
}
