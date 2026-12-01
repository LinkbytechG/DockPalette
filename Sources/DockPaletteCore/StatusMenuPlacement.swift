import Foundation

/// AppKit opens a status item's menu under the frame the system records for the item. With several
/// displays or a folded, crowded menu bar, that frame can be parked elsewhere (often the screen's
/// top-right corner) while the user clicked the icon they can see.
public enum StatusMenuPlacement {
    public static let menuTopPadding = 6.0

    /// Screen coordinates (bottom-left origin). Nil when the click landed on the recorded item, so the
    /// system placement is right; otherwise the menu's top-left corner, just below the menu bar under the pointer.
    public static func fallbackOrigin(itemFrame: CGRect?, pointer: CGPoint, screenFrame: CGRect,
                                      visibleFrame: CGRect, barThickness: Double) -> CGPoint? {
        if let itemFrame, itemFrame.insetBy(dx: -2, dy: -2).contains(pointer) { return nil }
        // visibleFrame excludes a shown menu bar (taller on displays with a camera notch); a hidden one reserves nothing.
        let barHeight = max(barThickness, Double(screenFrame.maxY - visibleFrame.maxY))
        let barBottom = Double(screenFrame.maxY) - barHeight
        // Align the menu's left edge with the icon's, as the system does, assuming the pointer is near its middle.
        // popUp puts the first item at the point and pads the menu window about 5 points above it,
        // so step down to leave the window just below the bar like the system's menu.
        return CGPoint(x: Double(pointer.x) - barThickness / 2, y: min(Double(pointer.y), barBottom) - menuTopPadding)
    }
}
