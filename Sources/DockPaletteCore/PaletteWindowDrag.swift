import Foundation

public enum PaletteWindowDrag {
    /// AppKit window coordinates: origin is bottom-left. The tab rail and text editor are excluded.
    public static func canStart(at point: CGPoint, size: CGSize) -> Bool {
        let bodyWidth = size.width - PaletteLayout.tabRailWidth
        guard point.x >= 0, point.x < bodyWidth, point.y >= 0, point.y <= size.height else { return false }
        if point.y < 48 || point.y >= size.height - 12 { return true }
        return (22...52).contains(point.x) && (size.height - 50...size.height - 14).contains(point.y)
    }

    public static func origin(initialFrame: CGRect, startPointer: CGPoint, currentPointer: CGPoint) -> CGPoint {
        CGPoint(x: initialFrame.minX + currentPointer.x - startPointer.x,
                y: initialFrame.minY + currentPointer.y - startPointer.y)
    }
}
