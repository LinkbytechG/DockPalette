import AppKit
import SwiftUI

/// AppKit owns the field editor, so focus can be restored when a cached tab is reattached.
struct PaletteSearchField: NSViewRepresentable {
    let query: String
    let placeholder: String
    let focusID: UUID
    let onChange: (String) -> Void

    final class Field: NSTextField {
        var attached: (() -> Void)?
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            attached?()
        }
    }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        var onChange: (String) -> Void
        var focusID: UUID
        private var appliedFocusID: UUID?

        init(_ owner: PaletteSearchField) { onChange = owner.onChange; focusID = owner.focusID }

        func controlTextDidChange(_ notification: Notification) {
            guard let field = notification.object as? NSTextField else { return }
            // Unconfirmed pinyin/kana would briefly filter to "no matches"; wait until the input method commits.
            if (field.currentEditor() as? NSTextView)?.hasMarkedText() == true { return }
            onChange(field.stringValue)
        }

        func requestFocus(_ field: NSTextField) {
            guard appliedFocusID != focusID else { return }
            // Wait until the new host is attached and its nonactivating panel has become key.
            DispatchQueue.main.async { [weak self, weak field] in
                guard let self, let field, let window = field.window, window.isKeyWindow,
                      !field.isHiddenOrHasHiddenAncestor,
                      self.appliedFocusID != self.focusID else { return }
                if window.makeFirstResponder(field) { self.appliedFocusID = self.focusID }
            }
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> Field {
        let field = Field()
        field.isEditable = true
        field.isSelectable = true
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.font = .systemFont(ofSize: 17)
        field.textColor = .labelColor
        field.cell?.isScrollable = true
        field.setContentHuggingPriority(.defaultLow, for: .horizontal)
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        field.setAccessibilityLabel("搜索应用")
        field.delegate = context.coordinator
        field.attached = { [weak field, weak coordinator = context.coordinator] in
            if let field { coordinator?.requestFocus(field) }
        }
        return field
    }

    func updateNSView(_ field: Field, context: Context) {
        context.coordinator.onChange = onChange
        context.coordinator.focusID = focusID
        if field.stringValue != query { field.stringValue = query }
        field.placeholderString = placeholder
        context.coordinator.requestFocus(field)
    }
}
