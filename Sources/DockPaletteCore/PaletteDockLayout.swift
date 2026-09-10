import Foundation

public enum PaletteGridRegion: String, Sendable { case primary, running }

/// A shared panel keeps its size while the Dock tab divides its content into two pagers.
public struct PaletteDockLayout: Equatable, Sendable {
    public static let panelChrome: CGFloat = 114
    public static let dividerHeight: CGFloat = 13
    public let fixedHeight: CGFloat
    public let runningHeight: CGFloat
    public let headerHeight: CGFloat
    public let gridTopInset: CGFloat
    public let metrics: PaletteLayout.GridMetrics
    public let fixedRows: Int
    public let runningRows: Int

    public static func minimumPanelHeight(metrics: PaletteLayout.GridMetrics) -> CGFloat {
        panelChrome + dividerHeight + (28 + 12 + metrics.tileHeight) / 0.4
    }

    public init(contentHeight: CGFloat, metrics requested: PaletteLayout.GridMetrics) {
        let available = max(1, contentHeight - Self.dividerHeight)
        let compact = available < 240
        headerHeight = compact ? 22 : 28
        gridTopInset = compact ? 6 : 12
        let names = requested.showsAppNames && !compact
        let maximumIcon = max(16, floor(available * 0.4 - headerHeight - gridTopInset - (names ? 44 : 24)))
        metrics = PaletteLayout.metrics(columns: requested.columns, iconSize: Int(min(requested.iconSize, maximumIcon)),
                                        iconSpacing: Int(requested.spacing), showsAppNames: names)
        let minimum = headerHeight + gridTopInset + metrics.tileHeight
        fixedHeight = min(max(available * 0.6, minimum), max(minimum, available - minimum))
        runningHeight = max(1, available - fixedHeight)
        fixedRows = max(1, Int((fixedHeight - headerHeight - gridTopInset + metrics.spacing) / (metrics.tileHeight + metrics.spacing)))
        runningRows = max(1, Int((runningHeight - headerHeight - gridTopInset + metrics.spacing) / (metrics.tileHeight + metrics.spacing)))
    }
}

public enum PaletteDockNavigation {
    public struct Selection: Equatable, Sendable {
        public let region: PaletteGridRegion
        public let index: Int
        public init(region: PaletteGridRegion, index: Int) { self.region = region; self.index = index }
    }

    /// Traverse both lists, retaining the column when moving vertically across the divider.
    public static func next(current: Selection, fixedCount: Int, runningCount: Int,
                            horizontal: Int = 0, vertical: Int = 0, columns: Int) -> Selection? {
        let width = max(1, columns)
        let count = current.region == .primary ? fixedCount : runningCount
        guard count > 0 else { return nil }
        let delta = horizontal != 0 ? horizontal : vertical * width
        let next = current.index + delta
        if current.region == .primary && next >= count && runningCount > 0 {
            return Selection(region: .running, index: horizontal != 0 ? 0 : min(current.index % width, runningCount - 1))
        }
        if current.region == .running && next < 0 && fixedCount > 0 {
            let lastRow = (fixedCount - 1) / width * width
            return Selection(region: .primary, index: horizontal != 0 ? fixedCount - 1 : min(lastRow + current.index % width, fixedCount - 1))
        }
        return Selection(region: current.region, index: min(max(0, next), count - 1))
    }
}
