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
    @Published private(set) var page = 0
    @Published var metrics = PaletteLayout.metrics()
    @Published var rows = PaletteLayout.defaultRows
    @Published var isDragging = false
    @Published private(set) var filteredItems: [LauncherItem] = []
    private var indexes: [String: AppSearchIndex] = [:]
    private var subscriptions = Set<AnyCancellable>()
    private var waitingForWindowMouseUp = false
    private var suppressLaunchUntil = Date.distantPast
    var capacity: Int { metrics.columns * rows }
    var opensOnRelease: Bool { gestureOpeningMode == .release }
    var pointerAtOpen = CGPoint.zero
    var select: ((String) -> Void)?
    private var refreshModule: ((String) -> Void)?

    func connect(to store: ApplicationStore) {
        subscriptions.removeAll()
        refreshModule = { [weak store] id in
            if id == PaletteModules.running { store?.refreshRunningApps() }
        }
        store.$configuration.map(\.items).removeDuplicates().sink { [weak self] items in
            self?.replaceIndex(items, moduleID: PaletteModules.dock)
        }.store(in: &subscriptions)
        store.$catalogItems.removeDuplicates().sink { [weak self] items in
            self?.replaceIndex(items, moduleID: PaletteModules.apps)
        }.store(in: &subscriptions)
        store.$runningItems.removeDuplicates().sink { [weak self] items in
            self?.replaceIndex(items, moduleID: PaletteModules.running)
        }.store(in: &subscriptions)
    }

    private func replaceIndex(_ items: [LauncherItem], moduleID: String) {
        indexes[moduleID] = AppSearchIndex(items)
        if moduleID == self.moduleID { refreshResults() }
    }

    private func refreshResults() {
        let items = indexes[moduleID]?.filter(query: query) ?? []
        if items != filteredItems { filteredItems = items }
        reconcile(items)
    }

    func begin(moduleID: String, layout: PaletteLayout.PagedPresentation, mode: GestureOpeningMode?, pointer: CGPoint) {
        metrics = layout.metrics
        rows = layout.rows
        gestureOpeningMode = mode
        pointerAtOpen = pointer
        isDragging = false
        waitingForWindowMouseUp = false
        suppressLaunchUntil = .distantPast
        self.moduleID = moduleID
        query = ""
        page = 0
        selectedID = nil
        refreshResults()
        presentationID = UUID()
        searchFocusID = UUID()
    }
    func activateModule(_ id: String) {
        refreshModule?(id)
        guard id != moduleID else { return }
        moduleID = id
        query = ""
        page = 0
        selectedID = nil
        gestureOpeningMode = nil
        refreshResults()
        searchFocusID = UUID()
    }
    func updateQuery(_ value: String) {
        guard value != query else { return }
        query = value
        page = 0
        selectedID = nil
        gestureOpeningMode = nil
        refreshResults()
    }
    func results(in store: ApplicationStore) -> [LauncherItem] { filteredItems }
    func turnPage(_ delta: Int, count: Int) {
        let next = min(max(0, page + delta), PalettePaging.pageCount(itemCount: count, capacity: capacity) - 1)
        guard next != page else { return }
        page = next
        selectedID = nil
    }
    func reconcile(_ items: [LauncherItem]) {
        let next = min(page, PalettePaging.pageCount(itemCount: items.count, capacity: capacity) - 1)
        if next != page { page = next }
        if let selectedID, !items.contains(where: { $0.id == selectedID }) { self.selectedID = nil }
    }
    func selectIndex(_ index: Int, in items: [LauncherItem]) {
        guard items.indices.contains(index) else { return }
        page = index / capacity
        selectedID = items[index].id
    }
    func hover(_ id: String) {
        guard selectedID != id, allowsPointerInteraction else { return }
        let pointer = NSEvent.mouseLocation
        if opensOnRelease && hypot(pointer.x - pointerAtOpen.x, pointer.y - pointerAtOpen.y) < 4 { return }
        selectedID = id
    }
    func beginDrag() {
        guard !isDragging else { return }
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
    func finishDrag() {
        isDragging = false
        if selectedID != nil { selectedID = nil }
        pointerAtOpen = NSEvent.mouseLocation
        suppressLaunchUntil = Date().addingTimeInterval(0.2)
    }
    func open(_ id: String) {
        guard allowsPointerInteraction else { return }
        select?(id)
    }
}
