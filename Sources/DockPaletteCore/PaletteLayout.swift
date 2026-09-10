import Foundation
import CoreGraphics

public enum PaletteLayout {
    public static let defaultColumns = 5
    public static let columnRange = 3...8
    public static let rowHeight: CGFloat = 90
    public static let rowSpacing: CGFloat = 8
    public static let chromeHeight: CGFloat = 116

    public static func clampedColumnCount(_ value: Int) -> Int {
        min(max(value, columnRange.lowerBound), columnRange.upperBound)
    }

    public static func frame(itemCount: Int, pointer: CGPoint, visibleFrame: CGRect,
                             columns: Int = defaultColumns) -> CGRect {
        let columns = clampedColumnCount(columns)
        let safe = visibleFrame.insetBy(dx: min(16, visibleFrame.width / 10),
                                        dy: min(16, visibleFrame.height / 10))
        let rows = max(1, (itemCount + columns - 1) / columns)
        let idealHeight = chromeHeight + CGFloat(rows) * rowHeight + CGFloat(rows - 1) * rowSpacing
        let width = min(max(400, CGFloat(columns) * 112), safe.width)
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
