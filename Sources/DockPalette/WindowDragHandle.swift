import AppKit
import SwiftUI

/// Only installed over the logo, top margin and footer; search and paging keep their own gestures.
struct WindowDragHandle: NSViewRepresentable {
    func makeNSView(context: Context) -> HandleView { HandleView() }
    func updateNSView(_ view: HandleView, context: Context) {
        view.toolTip = "拖动移动面板；再次呼出使用设置中的位置"
    }

    final class HandleView: NSView {
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override var mouseDownCanMoveWindow: Bool { false }
        override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }
    }
}
