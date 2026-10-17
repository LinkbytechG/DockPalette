import AppKit
import SwiftUI
import Combine
import DockPaletteCore

@MainActor
final class PaletteInteraction: ObservableObject {
    @Published var selectedID: String?
    @Published var presentationID = UUID()
    @Published var searchFocusID = UUID()
    @Published var gestureOpeningMode: GestureOpeningMode?
    @Published private(set) var moduleID = PaletteModules.dock
    @Published private(set) var query = ""
    @Published private(set) var searchScope = PaletteSearchScope.currentTab
    @Published private(set) var page = 0
    @Published private(set) var runningPage = 0
    @Published private(set) var activeRegion = PaletteGridRegion.primary
    @Published private(set) var runningFilteredItems: [LauncherItem] = []
    @Published private(set) var dockLayout = PaletteDockLayout(contentHeight: 500, metrics: PaletteLayout.metrics())
    private var fullMetrics = PaletteLayout.metrics()
    private var fullRows = PaletteLayout.defaultRows
    @Published var metrics = PaletteLayout.metrics()
    @Published var rows = PaletteLayout.defaultRows
    @Published var isDragging = false
    @Published private(set) var filteredItems: [LauncherItem] = []
    private var fixedItems: [LauncherItem] = []
    private var allRunningItems: [LauncherItem] = []
    var requestModule: ((String) -> Void)?
    var requestSearchFocus: (() -> Void)?
    private var indexes: [String: AppSearchIndex] = [:]
    /// What a global search reads per source: hidden APP entries stay findable there.
    private var globalIndexes: [String: AppSearchIndex] = [:]
    private var customModuleIDs: [String] = []
    private var globalRunningIndex = AppSearchIndex([])
    private var sharedIndexes: SearchIndexCache?
    private var subscriptions = Set<AnyCancellable>()
    private var waitingForWindowMouseUp = false
    private var suppressLaunchUntil = Date.distantPast
    var capacity: Int { capacity(in: activeRegion) }
    var isGlobalSearching: Bool { searchScope.searchesGlobally(query: query) }
    /// DOCK-tab areas the user shows; with one of them off, DOCK is a single grid like APP.
    @Published private(set) var showsFixedSection = true
    @Published private(set) var showsRunningSection = true
    var isSplit: Bool { moduleID == PaletteModules.dock && !isGlobalSearching && showsFixedSection && showsRunningSection }
    /// Only the running area is shown, so the single DOCK grid lists every running app.
    var showsOnlyRunning: Bool { moduleID == PaletteModules.dock && !showsFixedSection }
    func items(in region: PaletteGridRegion) -> [LauncherItem] { region == .running ? runningFilteredItems : filteredItems }
    func page(in region: PaletteGridRegion) -> Int { region == .running ? runningPage : page }
    func capacity(in region: PaletteGridRegion) -> Int {
        metrics.columns * (region == .running ? dockLayout.runningRows : rows)
    }
    func selection(in region: PaletteGridRegion) -> String? { activeRegion == region ? selectedID : nil }
    func focus(_ region: PaletteGridRegion) {
        guard region != activeRegion else { return }
        activeRegion = region
        selectedID = nil
    }
    var opensOnRelease: Bool { gestureOpeningMode == .release }
    var pointerAtOpen = CGPoint.zero
    var select: ((String) -> Void)?
    private var refreshModule: ((String) -> Void)?

    func connect(to store: ApplicationStore) {
        subscriptions.removeAll()
        sharedIndexes = store.searchIndexes
        refreshModule = { [weak store] id in
            if id == PaletteModules.dock { store?.refreshRunningApps() }
        }
        store.$dockList.removeDuplicates().sink { [weak self] list in
            self?.replaceIndex(list.visible, moduleID: PaletteModules.dock, global: list.all)
        }.store(in: &subscriptions)
        store.$appsList.removeDuplicates().sink { [weak self] list in
            self?.replaceIndex(list.visible, moduleID: PaletteModules.apps, global: list.all)
        }.store(in: &subscriptions)
        store.$configuration.map(\.customModules).removeDuplicates().sink { [weak self] modules in
            self?.replaceCustomModules(modules)
        }.store(in: &subscriptions)
        store.$runningItems.removeDuplicates().sink { [weak self] items in
            self?.replaceIndex(items, moduleID: PaletteModules.running)
        }.store(in: &subscriptions)
        store.$configuration.map(\.searchScope).removeDuplicates().sink { [weak self] scope in
            self?.updateSearchScope(scope)
        }.store(in: &subscriptions)
        store.$configuration.map { [$0.dockShowsFixed, $0.dockShowsRunning] }.removeDuplicates().sink { [weak self] shown in
            self?.updateDockSections(fixed: shown[0], running: shown[1])
        }.store(in: &subscriptions)
    }

    private func index(_ items: [LauncherItem]) -> AppSearchIndex {
        sharedIndexes?.index(for: items) ?? AppSearchIndex(items)
    }

    /// `global` is what a global search may find for this source when it differs from the tab, e.g. hidden apps.
    func replaceIndex(_ items: [LauncherItem], moduleID: String, global: [LauncherItem]? = nil) {
        if moduleID == PaletteModules.dock { fixedItems = items }
        if moduleID == PaletteModules.running {
            allRunningItems = items
            globalRunningIndex = index(items)
        }
        if moduleID != PaletteModules.running {
            indexes[moduleID] = index(items)
            globalIndexes[moduleID] = global.map(index) ?? indexes[moduleID]
        }
        if moduleID == PaletteModules.dock || moduleID == PaletteModules.running {
            indexes[PaletteModules.running] = index(RunningAppList.excludingFixed(allRunningItems, fixed: fixedItems))
        }
        if isGlobalSearching || moduleID == self.moduleID || (self.moduleID == PaletteModules.dock && moduleID == PaletteModules.running) {
            refreshResults()
        }
    }

    func updateDockSections(fixed: Bool, running: Bool) {
        let next = (fixed || running) ? (fixed, running) : (true, false)
        guard next != (showsFixedSection, showsRunningSection) else { return }
        showsFixedSection = next.0
        showsRunningSection = next.1
        configureGrid()
        resetSelection()
        refreshResults()
        presentationID = UUID()
    }

    /// Custom tabs search like any other source, hidden ones included in a global search.
    func replaceCustomModules(_ modules: [PaletteCustomModule]) {
        let ids = modules.map(\.id), previous = customModuleIDs
        for stale in previous where !ids.contains(stale) {
            indexes[stale] = nil
            globalIndexes[stale] = nil
        }
        customModuleIDs = ids
        for module in modules {
            indexes[module.id] = index(module.items)
            globalIndexes[module.id] = indexes[module.id]
        }
        if isGlobalSearching || ids.contains(moduleID) || previous.contains(moduleID) { refreshResults() }
    }

    private func refreshResults() {
        let items: [LauncherItem]
        if isGlobalSearching {
            // Filter cached indexes before deduplication so names from either source
            // can match. This only runs for query/catalog changes, never drag frames.
            items = LauncherItem.unique(PaletteModules.applicationSearchSources(custom: customModuleIDs).flatMap {
                $0 == PaletteModules.running ? globalRunningIndex.filter(query: query) : globalIndexes[$0]?.filter(query: query) ?? []
            })
        } else if showsOnlyRunning {
            // Nothing is pinned above, so no running app is a duplicate.
            items = globalRunningIndex.filter(query: query)
        } else {
            items = indexes[moduleID]?.filter(query: query) ?? []
        }
        if items != filteredItems { filteredItems = items }
        let running = isSplit ? indexes[PaletteModules.running]?.filter(query: query) ?? [] : []
        if running != runningFilteredItems { runningFilteredItems = running }
        reconcile(items, in: .primary)
        reconcile(running, in: .running)
        if self.items(in: activeRegion).isEmpty {
            focus(filteredItems.isEmpty && !running.isEmpty ? .running : .primary)
        }
    }

    private func configureGrid() {
        let isDock = moduleID == PaletteModules.dock
        let nextMetrics = isDock ? dockLayout.metrics : fullMetrics
        let nextRows = isDock ? (isSplit ? dockLayout.fixedRows : dockLayout.searchRows) : fullRows
        if metrics != nextMetrics { metrics = nextMetrics }
        if rows != nextRows { rows = nextRows }
    }

    private func resetSelection() {
        page = 0
        runningPage = 0
        activeRegion = .primary
        selectedID = nil
    }

    func begin(moduleID: String, layout: PaletteLayout.PagedPresentation, mode: GestureOpeningMode?, pointer: CGPoint, dockLayout: PaletteDockLayout? = nil) {
        updateLayouts(app: layout, dock: dockLayout ?? PaletteDockLayout(contentHeight: layout.frame.height - PaletteDockLayout.panelChrome, metrics: layout.metrics))
        gestureOpeningMode = mode
        pointerAtOpen = pointer
        isDragging = false
        waitingForWindowMouseUp = false
        suppressLaunchUntil = .distantPast
        self.moduleID = moduleID
        query = ""
        configureGrid()
        resetSelection()
        refreshResults()
        presentationID = UUID()
        searchFocusID = UUID()
    }
    func updateLayouts(app: PaletteLayout.PagedPresentation, dock: PaletteDockLayout) {
        fullMetrics = app.metrics
        fullRows = app.rows
        if dockLayout != dock { dockLayout = dock }
        configureGrid()
    }

    func activateModule(_ id: String) {
        refreshModule?(id)
        guard id != moduleID else { return }
        moduleID = id
        query = ""
        configureGrid()
        resetSelection()
        gestureOpeningMode = nil
        refreshResults()
        searchFocusID = UUID()
    }
    func updateQuery(_ value: String) {
        guard value != query else { return }
        query = value
        configureGrid()
        resetSelection()
        gestureOpeningMode = nil
        refreshResults()
    }
    func updateSearchScope(_ value: PaletteSearchScope) {
        guard value != searchScope else { return }
        searchScope = value
        configureGrid()
        resetSelection()
        gestureOpeningMode = nil
        refreshResults()
        presentationID = UUID()
    }
    func results(in store: ApplicationStore) -> [LauncherItem] { items(in: activeRegion) }
    func turnPage(_ delta: Int, count: Int, in region: PaletteGridRegion? = nil) {
        let region = region ?? activeRegion
        focus(region)
        let next = min(max(0, page(in: region) + delta), PalettePaging.pageCount(itemCount: count, capacity: capacity(in: region)) - 1)
        guard next != page(in: region) else { return }
        setPage(next, in: region)
        selectedID = nil
    }
    private func setPage(_ value: Int, in region: PaletteGridRegion) {
        if region == .running { runningPage = value } else { page = value }
    }
    func reconcile(_ items: [LauncherItem], in region: PaletteGridRegion) {
        let next = min(page(in: region), PalettePaging.pageCount(itemCount: items.count, capacity: capacity(in: region)) - 1)
        if next != page(in: region) { setPage(next, in: region) }
        if activeRegion == region, let selectedID, !items.contains(where: { $0.id == selectedID }) { self.selectedID = nil }
    }
    func selectIndex(_ index: Int, in items: [LauncherItem]) {
        guard items.indices.contains(index) else { return }
        setPage(index / capacity, in: activeRegion)
        selectedID = items[index].id
    }
    func navigate(horizontal: Int = 0, vertical: Int = 0) {
        let items = self.items(in: activeRegion)
        guard !items.isEmpty else { return }
        guard let current = items.firstIndex(where: { $0.id == selectedID }) else {
            selectIndex(min(page(in: activeRegion) * capacity, items.count - 1), in: items)
            return
        }
        if isSplit, let next = PaletteDockNavigation.next(current: .init(region: activeRegion, index: current),
                                                          fixedCount: filteredItems.count, runningCount: runningFilteredItems.count,
                                                          horizontal: horizontal, vertical: vertical, columns: metrics.columns) {
            focus(next.region)
            selectIndex(next.index, in: self.items(in: next.region))
        } else if let next = PaletteLayout.nextIndex(current: current, count: items.count, horizontal: horizontal, vertical: vertical, columns: metrics.columns) {
            selectIndex(next, in: items)
        }
    }
    func hover(_ id: String, in region: PaletteGridRegion = .primary) {
        guard (selectedID != id || activeRegion != region), allowsPointerInteraction else { return }
        let pointer = NSEvent.mouseLocation
        if opensOnRelease && hypot(pointer.x - pointerAtOpen.x, pointer.y - pointerAtOpen.y) < 4 { return }
        focus(region)
        selectedID = id
    }
    func beginDrag(in region: PaletteGridRegion = .primary) {
        guard !isDragging else { return }
        focus(region)
        isDragging = true
        if selectedID != nil { selectedID = nil }
    }

    func beginWindowDrag() {
        gestureOpeningMode = nil
        if selectedID != nil { selectedID = nil }
        waitingForWindowMouseUp = true
    }

    func finishWindowDrag() {
        waitingForWindowMouseUp = false
        pointerAtOpen = NSEvent.mouseLocation
        suppressLaunchUntil = Date().addingTimeInterval(0.2)
    }

    private var allowsPointerInteraction: Bool {
        if waitingForWindowMouseUp {
            if NSEvent.pressedMouseButtons & 1 == 0 {
                waitingForWindowMouseUp = false
                suppressLaunchUntil = Date().addingTimeInterval(0.2)
            }
            return false
        }
        return !isDragging && Date() >= suppressLaunchUntil
    }
    func finishDrag(suppression: TimeInterval = 0.2) {
        isDragging = false
        if selectedID != nil { selectedID = nil }
        pointerAtOpen = NSEvent.mouseLocation
        suppressLaunchUntil = Date().addingTimeInterval(suppression)
    }
    func open(_ id: String, in region: PaletteGridRegion? = nil) {
        guard allowsPointerInteraction else { return }
        if let region { focus(region) }
        select?(id)
    }
}
