import AppKit
import SwiftUI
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
    private var suppressLaunchUntil = Date.distantPast
    var capacity: Int { metrics.columns * rows }
    var opensOnRelease: Bool { gestureOpeningMode == .release }
    var pointerAtOpen = CGPoint.zero
    var select: ((String) -> Void)?

    func begin(moduleID: String, layout: PaletteLayout.PagedPresentation, mode: GestureOpeningMode?, pointer: CGPoint) {
        metrics = layout.metrics
        rows = layout.rows
        gestureOpeningMode = mode
        pointerAtOpen = pointer
        isDragging = false
        suppressLaunchUntil = .distantPast
        self.moduleID = moduleID
        query = ""
        page = 0
        selectedID = nil
        presentationID = UUID()
        searchFocusID = UUID()
    }
    func activateModule(_ id: String) {
        guard id != moduleID else { return }
        moduleID = id
        query = ""
        page = 0
        selectedID = nil
        gestureOpeningMode = nil
        searchFocusID = UUID()
    }
    func updateQuery(_ value: String) {
        guard value != query else { return }
        query = value
        page = 0
        selectedID = nil
        gestureOpeningMode = nil
    }
    func results(in store: ApplicationStore) -> [LauncherItem] { AppSearch.filter(store.items(for: moduleID), query: query) }
    func turnPage(_ delta: Int, count: Int) {
        let next = min(max(0, page + delta), PalettePaging.pageCount(itemCount: count, capacity: capacity) - 1)
        guard next != page else { return }
        page = next
        selectedID = nil
    }
    func reconcile(_ items: [LauncherItem]) {
        page = min(page, PalettePaging.pageCount(itemCount: items.count, capacity: capacity) - 1)
        if let selectedID, !items.contains(where: { $0.id == selectedID }) { self.selectedID = nil }
    }
    func selectIndex(_ index: Int, in items: [LauncherItem]) {
        guard items.indices.contains(index) else { return }
        page = index / capacity
        selectedID = items[index].id
    }
    func hover(_ id: String) {
        guard !isDragging, Date() >= suppressLaunchUntil else { return }
        let pointer = NSEvent.mouseLocation
        if opensOnRelease && hypot(pointer.x - pointerAtOpen.x, pointer.y - pointerAtOpen.y) < 4 { return }
        selectedID = id
    }
    func finishDrag() {
        isDragging = false
        selectedID = nil
        pointerAtOpen = NSEvent.mouseLocation
        suppressLaunchUntil = Date().addingTimeInterval(0.2)
    }
    func open(_ id: String) {
        guard !isDragging, Date() >= suppressLaunchUntil else { return }
        select?(id)
    }
}
