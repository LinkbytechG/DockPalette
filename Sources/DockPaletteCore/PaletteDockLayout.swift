import Foundation

public enum PaletteGridRegion: String, Sendable { case primary, running }

/// Each Dock region has an explicit row limit; small displays reduce rows before shrinking icons.
public struct PaletteDockLayout: Equatable, Sendable {
    public static let defaultFixedRows = 4
    public static let defaultRunningRows = 2
    public static let panelChrome: CGFloat = 114
    public static let dividerHeight: CGFloat = 13
    public let fixedHeight: CGFloat
    public let runningHeight: CGFloat
    public let headerHeight: CGFloat
    public let gridTopInset: CGFloat
    public let metrics: PaletteLayout.GridMetrics
    public let fixedRows: Int
    public let runningRows: Int

    /// A unified search grid occupies the existing Dock panel without resizing it.
    public var searchRows: Int {
        let height = fixedHeight + runningHeight + Self.dividerHeight - 32 - 12
        return max(1, Int(floor((height + metrics.spacing) / (metrics.tileHeight + metrics.spacing))))
    }

    public static func preferredPanelHeight(metrics: PaletteLayout.GridMetrics, fixedRows: Int, runningRows: Int) -> CGFloat {
        let fixed = PaletteLayout.clampedRowCount(fixedRows), running = PaletteLayout.clampedRowCount(runningRows)
        return panelChrome + dividerHeight + 2 * (28 + 12)
            + metrics.contentHeight(itemCount: fixed * metrics.columns)
            + metrics.contentHeight(itemCount: running * metrics.columns)
    }

    public init(contentHeight: CGFloat, metrics requested: PaletteLayout.GridMetrics,
                fixedRows requestedFixed: Int = defaultFixedRows, runningRows requestedRunning: Int = defaultRunningRows) {
        let fixed = PaletteLayout.clampedRowCount(requestedFixed), running = PaletteLayout.clampedRowCount(requestedRunning)
        let available = max(1, contentHeight - Self.dividerHeight)
        let compact = available < 2 * (28 + 12 + requested.tileHeight)
        headerHeight = compact ? 22 : 28
        gridTopInset = compact ? 6 : 12
        let names = requested.showsAppNames && !compact
        let insets = PaletteLayout.metrics(showsAppNames: names, runningDotSize: Int(requested.runningDotSize)).verticalInsets
        let maximumIcon = max(16, floor((available - 2 * (headerHeight + gridTopInset)) / 2 - insets))
        metrics = PaletteLayout.metrics(columns: requested.columns, iconSize: Int(min(requested.iconSize, maximumIcon)),
                                        iconSpacing: Int(requested.spacing), showsAppNames: names, runningDotSize: Int(requested.runningDotSize))
        let rowBudget = max(2, Int((available - 2 * (headerHeight + gridTopInset) + 2 * metrics.spacing) / (metrics.tileHeight + metrics.spacing)))
        var fittedFixed = fixed, fittedRunning = running
        if fixed + running > rowBudget {
            fittedFixed = min(fixed, max(1, Int((Double(rowBudget) * Double(fixed) / Double(fixed + running)).rounded())))
            fittedRunning = min(running, max(1, rowBudget - fittedFixed))
            fittedFixed = min(fixed, max(1, rowBudget - fittedRunning))
        }
        self.fixedRows = fittedFixed
        self.runningRows = fittedRunning
        let fixedContent = metrics.contentHeight(itemCount: fittedFixed * metrics.columns) + headerHeight + gridTopInset
        let runningContent = metrics.contentHeight(itemCount: fittedRunning * metrics.columns) + headerHeight + gridTopInset
        let spare = max(0, available - fixedContent - runningContent)
        fixedHeight = fixedContent + spare * CGFloat(fittedFixed) / CGFloat(fittedFixed + fittedRunning)
        runningHeight = runningContent + spare * CGFloat(fittedRunning) / CGFloat(fittedFixed + fittedRunning)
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
