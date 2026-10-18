import Foundation

public struct PaletteModule: Identifiable, Equatable, Sendable {
    public enum Content: Sendable { case applicationGrid }
    public let id: String
    public let title: String
    public let summary: String
    public let searchPlaceholder: String
    public let content: Content
    public var isBuiltIn: Bool { PaletteModules.defaultOrder.contains(id) }

    public init(id: String, title: String, summary: String, searchPlaceholder: String, content: Content) {
        self.id = id; self.title = title; self.summary = summary
        self.searchPlaceholder = searchPlaceholder; self.content = content
    }
}

/// A tab the user added: a named group of apps with its own order. It never borrows the Dock or APP lists.
public struct PaletteCustomModule: Codable, Equatable, Identifiable, Sendable {
    public static let idPrefix = "custom-"
    /// The rail shows titles rotated in a narrow column: four CJK characters or eight letters.
    public static let maxTitleWidth = 8
    public let id: String
    public var title: String
    public var items: [LauncherItem]

    public init(id: String = Self.idPrefix + UUID().uuidString.lowercased(), title: String, items: [LauncherItem] = []) {
        self.id = id; self.title = title; self.items = items
    }

    public var module: PaletteModule {
        PaletteModule(id: id, title: title, summary: "自定义应用组 · \(items.count) 个应用",
                      searchPlaceholder: "搜索“\(title)”中的应用…", content: .applicationGrid)
    }

    /// A CJK, full-width or emoji character counts as two.
    public static func titleWidth(_ title: String) -> Int {
        title.reduce(0) { width, character in
            let wide = character.unicodeScalars.contains { scalar in
                switch scalar.value {
                case 0x1100...0x115F, 0x2E80...0xA4CF, 0xAC00...0xD7A3, 0xF900...0xFAFF, 0xFE30...0xFE4F,
                     0xFF00...0xFF60, 0xFFE0...0xFFE6, 0x1F300...0x1FAFF, 0x20000...0x3FFFD: return true
                default: return false
                }
            }
            return width + (wide ? 2 : 1)
        }
    }

    /// The trimmed title, or nil when it is empty or too wide for the rail.
    public static func normalizedTitle(_ title: String) -> String? {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, titleWidth(trimmed) <= maxTitleWidth else { return nil }
        return trimmed
    }
}

public enum PaletteModules {
    public static let dock = "dock"
    public static let apps = "apps"
    public static let running = "running"
    /// The rail stays readable with this many tabs on a default-height panel.
    public static let maxVisible = 6
    public static let registered: [PaletteModule] = [
        PaletteModule(id: dock, title: "DOCK", summary: "固定应用 + 运行中", searchPlaceholder: "搜索固定与运行中的应用…", content: .applicationGrid),
        PaletteModule(id: apps, title: "APP", summary: "Launchpad / 全部应用", searchPlaceholder: "搜索全部应用…", content: .applicationGrid)
    ]
    public static let defaultOrder = registered.map(\.id)

    // Application search has its own source list; future notes/dictionary modules
    // must supply their own result types instead of being treated as app icons.
    // Hidden tabs are included: hiding a tab only removes it from the rail.
    public static func applicationSearchSources(custom: [String] = []) -> [String] {
        registered.filter { $0.content == .applicationGrid }.flatMap {
            $0.id == dock ? [dock, running] : [$0.id]
        } + custom
    }

    // Keep unknown IDs in storage so a temporarily unavailable module does not lose its position.
    public static func normalizedOrder(_ order: [String]) -> [String] {
        var seen = Set<String>()
        return (order + defaultOrder).map { $0 == running ? dock : $0 }.filter { !$0.isEmpty && seen.insert($0).inserted }
    }
    /// Every tab in order, built-in and custom. A custom tab missing from the order goes last.
    public static func ordered(_ order: [String], custom: [PaletteCustomModule] = []) -> [PaletteModule] {
        let available = registered + custom.map(\.module)
        return normalizedOrder(order + custom.map(\.id)).compactMap { id in available.first { $0.id == id } }
    }

    /// The rail's first tab starts below the search bar; tabs are stacked with a fixed gap.
    public static let tabRailTop: Double = 72
    public static let tabSpacing: Double = 6

    public static func tabHeight(availableHeight: Double, count: Int) -> Double {
        min(84, max(24, (availableHeight - 84 - Double(max(0, count - 1)) * tabSpacing) / Double(max(1, count))))
    }

    /// The tab under a point in AppKit window coordinates (bottom-left origin), matching the rail PaletteView draws.
    public static func tabIndex(at point: CGPoint, size: CGSize, count: Int) -> Int? {
        guard count > 0, point.x >= size.width - PaletteLayout.tabRailWidth, point.x < size.width else { return nil }
        let fromTop = Double(size.height - point.y) - tabRailTop
        let height = tabHeight(availableHeight: Double(size.height), count: count)
        guard fromTop >= 0 else { return nil }
        let index = Int(fromTop / (height + tabSpacing))
        guard index < count, fromTop - Double(index) * (height + tabSpacing) < height else { return nil }
        return index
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

/// Build when the catalog changes, not during hover or a page-drag frame.
public struct AppSearchIndex: Sendable {
    private let items: [LauncherItem]
    private let searchableText: [String]

    public init(_ items: [LauncherItem]) {
        self.items = items
        searchableText = items.map { item in
            let filename = URL(fileURLWithPath: item.path).deletingPathExtension().lastPathComponent
            return Self.normalized(item.name + " " + filename + " " + (item.bundleIdentifier ?? ""))
        }
    }

    /// Matches localized names, English file names and bundle identifiers, ignoring case, accents and width.
    public func filter(query: String) -> [LauncherItem] {
        let terms = Self.normalized(query).split(whereSeparator: \.isWhitespace)
        guard !terms.isEmpty else { return items }
        return items.indices.compactMap { index in
            terms.allSatisfy { searchableText[index].contains($0) } ? items[index] : nil
        }
    }

    private static func normalized(_ value: String) -> String {
        value.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: .current)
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
