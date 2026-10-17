import Foundation

/// The DOCK tab's list follows the same rules as the APP tab: following the Dock keeps its pinned apps and order,
/// apps can be hidden or added by hand either way, and only an independent list can be reordered.
/// Nothing here writes to the Dock's preferences.
extension PaletteConfiguration {
    /// Every app the DOCK tab holds, hidden ones included, in display order.
    public var dockAllItems: [LauncherItem] { followsDock ? LauncherItem.unique(items + dockAdded) : items }

    public var dockVisibleItems: [LauncherItem] {
        let hidden = Set(dockHidden)
        return dockAllItems.filter { !hidden.contains($0.id) }
    }

    public func isDockItemHidden(_ item: LauncherItem) -> Bool { dockHidden.contains(item.id) }

    /// While following, a pinned app would return on the next sync, so only hand-added apps can be removed.
    public func canRemoveDockItem(_ item: LauncherItem) -> Bool {
        guard followsDock else { return items.contains { $0.id == item.id } }
        return dockAdded.contains { $0.id == item.id } && !items.contains { $0.id == item.id || $0.path == item.path }
    }

    public mutating func setDockItem(_ id: String, hidden: Bool) {
        if hidden {
            if !dockHidden.contains(id) { dockHidden.append(id) }
        } else {
            dockHidden.removeAll { $0 == id }
        }
    }

    /// Returns how many apps were new to the list. Adding a hidden app shows it again.
    @discardableResult
    public mutating func addDockItems(_ additions: [LauncherItem]) -> Int {
        let existing = dockAllItems
        let ids = Set(existing.map(\.id)), paths = Set(existing.map(\.path))
        let fresh = LauncherItem.unique(additions).filter { !ids.contains($0.id) && !paths.contains($0.path) }
        for item in additions { setDockItem(item.id, hidden: false) }
        if followsDock { dockAdded += fresh } else { items += fresh }
        return fresh.count
    }

    @discardableResult
    public mutating func removeDockItem(_ id: String) -> Bool {
        guard let item = dockAllItems.first(where: { $0.id == id }), canRemoveDockItem(item) else { return false }
        if followsDock { dockAdded.removeAll { $0.id == id } } else { items.removeAll { $0.id == id } }
        dockHidden.removeAll { $0 == id }
        return true
    }

    public func showsDockRegion(_ region: PaletteGridRegion) -> Bool {
        region == .running ? dockShowsRunning : dockShowsFixed
    }

    /// Shows or hides one DOCK-tab area. Returns false when it would leave both hidden.
    @discardableResult
    public mutating func setDockRegion(_ region: PaletteGridRegion, visible: Bool) -> Bool {
        let other = region == .running ? dockShowsFixed : dockShowsRunning
        guard visible || other else { return false }
        if region == .running { dockShowsRunning = visible } else { dockShowsFixed = visible }
        return true
    }

    /// Leaving the Dock keeps exactly what the tab held, hand-added apps included.
    public mutating func stopFollowingDock() {
        guard followsDock else { return }
        items = dockAllItems
        dockAdded = []
        followsDock = false
    }
}
