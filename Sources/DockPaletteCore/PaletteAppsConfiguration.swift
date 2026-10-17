import Foundation

/// The APP tab's own list. Following keeps the scan as the source of truth; an independent list belongs to the user.
/// Neither mode writes to Launchpad or the app folders.
public struct PaletteAppsConfiguration: Codable, Equatable, Sendable {
    public enum Mode: String, Codable, CaseIterable, Sendable { case follow, independent }

    public enum Source: String, Codable, CaseIterable, Sendable {
        case launchpadAndFolders, folders
        public var title: String { self == .launchpadAndFolders ? "Launchpad + 应用目录" : "应用目录" }
        public var includesLaunchpad: Bool { self == .launchpadAndFolders }
    }

    public var mode = Mode.follow
    public var source = Source.launchpadAndFolders
    /// The independent list in the user's order. Unused while following.
    public var items: [LauncherItem] = []
    /// Apps added by hand while following; they stay after the scanned apps.
    public var added: [LauncherItem] = []
    /// Identities hidden from the APP tab. Hidden apps keep their place and still match a global search.
    public var hidden: [String] = []
    /// Scanned identities an independent list has already offered, so a deleted app is not offered again.
    public var seen: [String] = []
    /// The independent list before a re-sync or a switch to following replaced it.
    public var previousItems: [LauncherItem]?
    public init() {}

    private enum CodingKeys: String, CodingKey { case mode, source, items, added, hidden, seen, previousItems }

    /// Lists are strict, as the Dock list is: an unreadable list stops the load and leaves the file untouched.
    /// Choices fall back on their own, so a value from another version cannot block the file.
    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        mode = values.lenient(Mode.self, forKey: .mode) ?? .follow
        source = values.lenient(Source.self, forKey: .source) ?? .launchpadAndFolders
        items = try values.decodeIfPresent([LauncherItem].self, forKey: .items) ?? []
        added = try values.decodeIfPresent([LauncherItem].self, forKey: .added) ?? []
        hidden = values.lenient([String].self, forKey: .hidden) ?? []
        seen = values.lenient([String].self, forKey: .seen) ?? []
        previousItems = values.lenient([LauncherItem].self, forKey: .previousItems)
    }

    /// Every app the tab holds, hidden ones included, in display order.
    public func allItems(catalog: [LauncherItem]) -> [LauncherItem] {
        mode == .follow ? LauncherItem.unique(catalog + added) : items
    }

    public func visibleItems(catalog: [LauncherItem]) -> [LauncherItem] {
        let hiddenIDs = Set(hidden)
        return allItems(catalog: catalog).filter { !hiddenIDs.contains($0.id) }
    }

    public func isHidden(_ item: LauncherItem) -> Bool { hidden.contains(item.id) }

    /// Newly installed apps an independent list has not offered yet.
    public func newItems(catalog: [LauncherItem]) -> [LauncherItem] {
        guard mode == .independent else { return [] }
        let known = Set(seen), ids = Set(items.map(\.id)), paths = Set(items.map(\.path))
        return catalog.filter { !known.contains($0.id) && !ids.contains($0.id) && !paths.contains($0.path) }
    }

    /// While following, a scanned app would return on the next scan, so only hand-added apps can be removed.
    public func canRemove(_ item: LauncherItem, catalog: [LauncherItem]) -> Bool {
        switch mode {
        case .independent: return items.contains { $0.id == item.id }
        case .follow:
            return added.contains { $0.id == item.id } && !catalog.contains { $0.id == item.id || $0.path == item.path }
        }
    }

    public mutating func setHidden(_ id: String, _ hide: Bool) {
        if hide {
            if !hidden.contains(id) { hidden.append(id) }
        } else {
            hidden.removeAll { $0 == id }
        }
    }

    /// Returns how many apps were new to the list. Re-adding a hidden app shows it again.
    @discardableResult
    public mutating func add(_ additions: [LauncherItem], catalog: [LauncherItem]) -> Int {
        let existing = allItems(catalog: catalog)
        let ids = Set(existing.map(\.id)), paths = Set(existing.map(\.path))
        let fresh = LauncherItem.unique(additions).filter { !ids.contains($0.id) && !paths.contains($0.path) }
        for item in additions { setHidden(item.id, false) }
        switch mode {
        case .follow: added += fresh
        case .independent:
            items += fresh
            seen = Self.merged(seen, fresh.map(\.id))
        }
        return fresh.count
    }

    @discardableResult
    public mutating func remove(_ id: String, catalog: [LauncherItem]) -> Bool {
        guard let item = allItems(catalog: catalog).first(where: { $0.id == id }), canRemove(item, catalog: catalog) else { return false }
        if mode == .follow { added.removeAll { $0.id == id } } else { items.removeAll { $0.id == id } }
        hidden.removeAll { $0 == id }
        return true
    }

    /// Reordering belongs to independent lists; a followed list keeps the scan order.
    public mutating func move(_ id: String, to targetID: String) {
        guard mode == .independent, id != targetID,
              let source = items.firstIndex(where: { $0.id == id }),
              let destination = items.firstIndex(where: { $0.id == targetID }) else { return }
        let item = items.remove(at: source)
        items.insert(item, at: destination)
    }

    public mutating func move(_ id: String, offset: Int) {
        guard let index = items.firstIndex(where: { $0.id == id }), items.indices.contains(index + offset) else { return }
        move(id, to: items[index + offset].id)
    }

    /// Switching to an independent list starts from exactly what the tab showed; leaving one keeps it for restore.
    public mutating func select(mode newMode: Mode, source newSource: Source, catalog: [LauncherItem]) {
        switch (mode, newMode) {
        case (.follow, .independent):
            items = allItems(catalog: catalog)
            added = []
            seen = catalog.map(\.id)
        case (.independent, .follow):
            if !items.isEmpty { previousItems = items }
            items = []
        default: break
        }
        mode = newMode
        source = newSource
    }

    /// Replaces an independent list with the scan, keeping the old list for restore and hidden apps hidden.
    public mutating func resync(catalog: [LauncherItem]) {
        guard mode == .independent, !catalog.isEmpty else { return }
        if !items.isEmpty { previousItems = items }
        items = LauncherItem.unique(catalog)
        seen = catalog.map(\.id)
    }

    public mutating func acceptNew(catalog: [LauncherItem]) {
        let fresh = newItems(catalog: catalog)
        items += fresh
        seen = Self.merged(seen, fresh.map(\.id))
    }

    public mutating func ignoreNew(catalog: [LauncherItem]) {
        seen = Self.merged(seen, newItems(catalog: catalog).map(\.id))
    }

    /// Swaps the saved list back in as an independent list; the list it replaces becomes the new backup.
    public mutating func restorePrevious(catalog: [LauncherItem]) {
        guard let previous = previousItems, !previous.isEmpty else { return }
        previousItems = mode == .independent && !items.isEmpty ? items : nil
        items = previous
        added = []
        mode = .independent
        seen = Self.merged(seen, catalog.map(\.id))
    }

    private static func merged(_ base: [String], _ additions: [String]) -> [String] {
        var known = Set(base)
        return base + additions.filter { known.insert($0).inserted }
    }
}
