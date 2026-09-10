import Foundation
import CoreGraphics

public enum PaletteLayout {
    public static let defaultColumns = 5
    public static let columnRange = 1...40
    public static let defaultRows = 6
    public static let rowRange = 1...20
    public static let tabRailWidth: CGFloat = 44
    public static let pagedChromeHeight: CGFloat = 170
    public static let defaultIconSize = 46
    public static let iconSizeRange = 16...128
    public static let defaultIconSpacing = 8
    public static let iconSpacingRange = 0...80
    public static let chromeHeight: CGFloat = 118

    public struct GridMetrics: Hashable, Sendable {
        public let columns: Int
        public let iconSize: CGFloat
        public let spacing: CGFloat
        public let showsAppNames: Bool
        public let runningDotSize: CGFloat
        public var horizontalInset: CGFloat { 4 }
        public var topInset: CGFloat { 4 }
        public var nameSpacing: CGFloat { 2 }
        public var nameHeight: CGFloat { 14 }
        // The default dot sits inside the ten-point lower band, with three points on each side.
        public var indicatorBandHeight: CGFloat { max(10, runningDotSize + 6) }
        public var verticalInsets: CGFloat { topInset + (showsAppNames ? nameSpacing + nameHeight : 0) + indicatorBandHeight }
        public var tileWidth: CGFloat { showsAppNames ? max(80, iconSize + 2 * horizontalInset) : iconSize + 2 * horizontalInset }
        public var tileHeight: CGFloat { iconSize + verticalInsets }
        public var gridWidth: CGFloat { CGFloat(columns) * tileWidth + CGFloat(columns - 1) * spacing }
        public var contentWidth: CGFloat { gridWidth + 32 }
        public func rowCount(itemCount: Int) -> Int { max(1, (max(0, itemCount) - 1) / columns + 1) }
        public func contentHeight(itemCount: Int) -> CGFloat {
            let rows = rowCount(itemCount: itemCount)
            return CGFloat(rows) * tileHeight + CGFloat(rows - 1) * spacing
        }
    }

    public static func metrics(columns: Int = defaultColumns, iconSize: Int = defaultIconSize,
                                iconSpacing: Int = defaultIconSpacing, showsAppNames: Bool = true,
                                runningDotSize: Int = PaletteTheme.defaultDotSize) -> GridMetrics {
        GridMetrics(columns: clampedColumnCount(columns), iconSize: CGFloat(clampedIconSize(iconSize)),
                    spacing: CGFloat(clampedIconSpacing(iconSpacing)), showsAppNames: showsAppNames,
                    runningDotSize: CGFloat(PaletteTheme(dotSize: runningDotSize).dotSize))
    }

    public static func clampedColumnCount(_ value: Int) -> Int {
        min(max(value, columnRange.lowerBound), columnRange.upperBound)
    }

    public static func clampedRowCount(_ value: Int) -> Int { min(max(value, rowRange.lowerBound), rowRange.upperBound) }

    public struct PagedPresentation: Sendable {
        public let frame: CGRect
        public let metrics: GridMetrics
        public let rows: Int
        public var capacity: Int { metrics.columns * rows }
    }

    public static func pagedPresentation(pointer: CGPoint, visibleFrame: CGRect, columns: Int, rows: Int,
                                         iconSize: Int, iconSpacing: Int, showsAppNames: Bool,
                                         position: PalettePosition = .nearPointer, supportsDockSplit: Bool = false,
                                         fixedRows: Int = PaletteDockLayout.defaultFixedRows, runningRows: Int = PaletteDockLayout.defaultRunningRows,
                                         runningDotSize: Int = PaletteTheme.defaultDotSize) -> PagedPresentation {
        let safe = visibleFrame.insetBy(dx: min(16, visibleFrame.width / 10), dy: min(16, visibleFrame.height / 10))
        let insets = metrics(showsAppNames: showsAppNames, runningDotSize: runningDotSize).verticalInsets
        let maximumIconHeight = Int(max(16, safe.height - pagedChromeHeight - insets))
        let requested = metrics(columns: columns, iconSize: min(iconSize, maximumIconHeight), iconSpacing: iconSpacing,
                                showsAppNames: showsAppNames, runningDotSize: runningDotSize)
        // Pagination absorbs overflow. Keep the chosen icon size and fit whole cells on the active display.
        let availableWidth = max(1, safe.width - tabRailWidth - 40)
        let fitColumns = max(1, Int((availableWidth + requested.spacing) / (requested.tileWidth + requested.spacing)))
        let fitted = metrics(columns: min(requested.columns, fitColumns), iconSize: Int(requested.iconSize),
                             iconSpacing: iconSpacing, showsAppNames: showsAppNames, runningDotSize: runningDotSize)
        let availableHeight = max(1, safe.height - pagedChromeHeight)
        let fitRows = max(1, Int((availableHeight + fitted.spacing) / (fitted.tileHeight + fitted.spacing)))
        let pageRows = min(clampedRowCount(rows), fitRows)
        let width = min(safe.width, max(460, fitted.gridWidth + 40) + tabRailWidth)
        let idealHeight = supportsDockSplit
            ? PaletteDockLayout.preferredPanelHeight(metrics: fitted, fixedRows: fixedRows, runningRows: runningRows)
            : CGFloat(pageRows) * fitted.tileHeight + CGFloat(pageRows - 1) * fitted.spacing + pagedChromeHeight
        let height = min(safe.height, max(280, idealHeight))
        let desired: CGPoint
        switch position {
        case .nearPointer: desired = CGPoint(x: pointer.x - (width - tabRailWidth) / 2, y: pointer.y + 30 - height)
        case .center: desired = CGPoint(x: safe.midX - width / 2, y: safe.midY - height / 2)
        case .topCenter: desired = CGPoint(x: safe.midX - width / 2, y: safe.maxY - height)
        case .bottomCenter: desired = CGPoint(x: safe.midX - width / 2, y: safe.minY)
        }
        let x = min(max(desired.x, safe.minX), safe.maxX - width)
        let y = min(max(desired.y, safe.minY), safe.maxY - height)
        return PagedPresentation(frame: CGRect(x: x, y: y, width: width, height: height), metrics: fitted, rows: pageRows)
    }

    /// Keep the current top edge and horizontal center when switching between independently sized modules.
    public static func resizedFrame(_ frame: CGRect, size: CGSize, visibleFrame: CGRect) -> CGRect {
        let safe = visibleFrame.insetBy(dx: min(16, visibleFrame.width / 10), dy: min(16, visibleFrame.height / 10))
        let width = min(size.width, safe.width), height = min(size.height, safe.height)
        return CGRect(x: min(max(frame.midX - width / 2, safe.minX), safe.maxX - width),
                      y: min(max(frame.maxY - height, safe.minY), safe.maxY - height), width: width, height: height)
    }

    public static func clampedIconSize(_ value: Int) -> Int {
        min(max(value, iconSizeRange.lowerBound), iconSizeRange.upperBound)
    }

    public static func clampedIconSpacing(_ value: Int) -> Int {
        min(max(value, iconSpacingRange.lowerBound), iconSpacingRange.upperBound)
    }

    public static func frame(itemCount: Int, pointer: CGPoint, visibleFrame: CGRect,
                             columns: Int = defaultColumns, iconSize: Int = defaultIconSize,
                             iconSpacing: Int = defaultIconSpacing, showsAppNames: Bool = true) -> CGRect {
        let metrics = metrics(columns: columns, iconSize: iconSize, iconSpacing: iconSpacing, showsAppNames: showsAppNames)
        let safe = visibleFrame.insetBy(dx: min(16, visibleFrame.width / 10),
                                        dy: min(16, visibleFrame.height / 10))
        // Leave room for a vertical scroller without shrinking the fixed-width icon cells.
        let width = min(max(400, metrics.contentWidth + 16), safe.width)
        let horizontalScroller: CGFloat = metrics.contentWidth > width - 16 ? 16 : 0
        let idealHeight = chromeHeight + metrics.contentHeight(itemCount: itemCount) + horizontalScroller
        let height = min(idealHeight, safe.height)
        // Start the pointer over the header, avoiding an accidental gesture selection.
        let desired = CGPoint(x: pointer.x - width / 2, y: pointer.y + 26 - height)
        return CGRect(x: min(max(desired.x, safe.minX), safe.maxX - width),
                      y: min(max(desired.y, safe.minY), safe.maxY - height),
                      width: width, height: height)
    }

    public static func nextIndex(current: Int?, count: Int, horizontal: Int = 0, vertical: Int = 0,
                                 columns: Int = defaultColumns) -> Int? {
        guard count > 0 else { return nil }
        guard let current else { return 0 }
        if horizontal != 0 { return min(max(current + horizontal, 0), count - 1) }
        return min(max(current + vertical * clampedColumnCount(columns), 0), count - 1)
    }
}
