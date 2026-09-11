import Foundation

public struct PaletteModule: Identifiable, Equatable, Sendable {
    public enum Content: Sendable { case applicationGrid }
    public let id: String
    public let title: String
    public let summary: String
    public let searchPlaceholder: String
    public let content: Content
}

public enum PaletteModules {
    public static let dock = "dock"
    public static let apps = "apps"
    public static let running = "running"
    public static let registered: [PaletteModule] = [
        PaletteModule(id: dock, title: "DOCK", summary: "固定应用 + 运行中", searchPlaceholder: "搜索固定与运行中的应用…", content: .applicationGrid),
        PaletteModule(id: apps, title: "APP", summary: "Launchpad / 全部应用", searchPlaceholder: "搜索全部应用…", content: .applicationGrid)
    ]
    public static let defaultOrder = registered.map(\.id)

    // Application search has its own source list; future notes/dictionary modules
    // must supply their own result types instead of being treated as app icons.
    public static var applicationSearchSources: [String] {
        registered.filter { $0.content == .applicationGrid }.flatMap {
            $0.id == dock ? [dock, running] : [$0.id]
        }
    }

    // Keep unknown IDs in storage so a temporarily unavailable module does not lose its position.
    public static func normalizedOrder(_ order: [String]) -> [String] {
        var seen = Set<String>()
        return (order + defaultOrder).map { $0 == running ? dock : $0 }.filter { !$0.isEmpty && seen.insert($0).inserted }
    }
    public static func ordered(_ order: [String]) -> [PaletteModule] {
        normalizedOrder(order).compactMap { id in registered.first { $0.id == id } }
    }

    public static func tabHeight(availableHeight: Double, count: Int) -> Double {
        min(84, max(24, (availableHeight - 84 - Double(max(0, count - 1)) * 6) / Double(max(1, count))))
    }
}

public enum PaletteSearchScope: String, Codable, CaseIterable, Sendable {
    case currentTab, global

    public var title: String { self == .currentTab ? "当前标签" : "全局（全部标签）" }
    public var summary: String {
        self == .currentTab
            ? "搜索当前标签的所有页面。DOCK 同时搜索固定与运行中的应用。"
            : "合并搜索 DOCK 与 APP 中的应用，重复应用只显示一次。清空搜索后恢复当前标签布局。"
    }

    public func searchesGlobally(query: String) -> Bool {
        self == .global && !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

public enum AppSearch {
    public static func filter(_ items: [LauncherItem], query: String) -> [LauncherItem] {
        let terms = normalized(query).split(whereSeparator: \.isWhitespace)
        guard !terms.isEmpty else { return items }
        return items.filter { item in
            let filename = URL(fileURLWithPath: item.path).deletingPathExtension().lastPathComponent
            let text = normalized(item.name + " " + filename + " " + (item.bundleIdentifier ?? ""))
            return terms.allSatisfy { text.contains($0) }
        }
    }
    fileprivate static func normalized(_ value: String) -> String {
        value.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: .current)
    }
}

/// Build when the catalog changes, not during hover or a page-drag frame.
public struct AppSearchIndex: Sendable {
    private let items: [LauncherItem]
    private let searchableText: [String]

    public init(_ items: [LauncherItem]) {
        self.items = items
        searchableText = items.map { item in
            let filename = URL(fileURLWithPath: item.path).deletingPathExtension().lastPathComponent
            return AppSearch.normalized(item.name + " " + filename + " " + (item.bundleIdentifier ?? ""))
        }
    }

    public func filter(query: String) -> [LauncherItem] {
        let terms = AppSearch.normalized(query).split(whereSeparator: \.isWhitespace)
        guard !terms.isEmpty else { return items }
        return items.indices.compactMap { index in
            terms.allSatisfy { searchableText[index].contains($0) } ? items[index] : nil
        }
    }
}

public enum PalettePaging {
    public static func pageCount(itemCount: Int, capacity: Int) -> Int {
        guard itemCount > 0 else { return 1 }
        return (itemCount - 1) / max(1, capacity) + 1
    }
    public static func range(page: Int, itemCount: Int, capacity: Int) -> Range<Int> {
        let count = max(0, itemCount), size = max(1, capacity)
        let bounded = min(max(0, page), pageCount(itemCount: count, capacity: size) - 1)
        let start = min(count, bounded * size)
        return start..<(start + min(size, count - start))
    }
    public static func dragDirection(x: Double, y: Double) -> Int {
        guard abs(x) >= 40, abs(x) > abs(y) * 1.2 else { return 0 }
        return x < 0 ? 1 : -1
    }
}
