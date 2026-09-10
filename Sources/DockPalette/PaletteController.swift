import AppKit
import SwiftUI
import DockPaletteCore

private final class LauncherPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

@MainActor
final class PaletteController: NSObject, NSWindowDelegate {
    private let store: ApplicationStore
    private let interaction = PaletteInteraction()
    private var panel: LauncherPanel!
    private var globalClickMonitor: Any?
    private var localMonitor: Any?
    var onOpenSettings: (() -> Void)?
    var onCancelGesture: (() -> Void)?

    init(store: ApplicationStore) {
        self.store = store
        super.init()
        panel = LauncherPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                              backing: .buffered, defer: false)
        panel.title = "DockPalette 快捷启动"
        panel.level = .popUpMenu
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isMovable = false
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .none
        panel.delegate = self
        panel.contentView = NSHostingView(rootView: PaletteView(store: store, interaction: interaction) { [weak self] in
            self?.dismiss()
            self?.onOpenSettings?()
        })
        interaction.select = { [weak self] id in self?.launch(id) }
        globalClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            MainActor.assumeIsolated { self?.dismiss() }
        }
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .leftMouseDown, .rightMouseDown]) { [weak self] event in
            let consumed = MainActor.assumeIsolated {
                guard let self else { return false }
                return self.handle(event) == nil
            }
            return consumed ? nil : event
        }
        NotificationCenter.default.addObserver(self, selector: #selector(screenChanged),
                                               name: NSApplication.didChangeScreenParametersNotification, object: nil)
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(screenChanged),
                                                          name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(screenChanged),
                                                          name: NSWorkspace.willSleepNotification, object: nil)
    }

    func toggle() {
        if panel.isVisible { dismiss() } else { show(gesture: false) }
    }

    func show(gesture: Bool) {
        guard !panel.isVisible else { return }
        store.refreshDockIfNeeded()
        let pointer = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(pointer) }) ?? NSScreen.main else { return }
        interaction.gestureOpeningMode = gesture ? store.configuration.gestureOpeningMode : nil
        interaction.selectedID = nil
        interaction.keyboardSelectionID = nil
        interaction.pointerAtOpen = pointer
        interaction.presentationID = UUID()
        let frame = PaletteLayout.frame(itemCount: store.items.count, pointer: pointer,
                                        visibleFrame: screen.visibleFrame, columns: store.configuration.columnCount,
                                        iconSize: store.configuration.iconSize, iconSpacing: store.configuration.iconSpacing,
                                        showsAppNames: store.configuration.showsAppNames)
        panel.setFrame(frame, display: true)
        panel.makeKeyAndOrderFront(nil)
    }

    func finishGesture() {
        guard panel.isVisible, let mode = interaction.gestureOpeningMode else { return }
        switch mode.actionOnRelease(hasSelection: interaction.selectedID != nil) {
        case .keepOpen: break
        case .openSelection:
            if let id = interaction.selectedID { launch(id) }
        case .dismiss: dismiss()
        }
    }

    func dismiss() {
        guard panel.isVisible else { return }
        panel.orderOut(nil)
        interaction.selectedID = nil
        onCancelGesture?()
    }

    func windowDidResignKey(_ notification: Notification) { dismiss() }
    @objc private func screenChanged() { dismiss() }

    private func launch(_ id: String) {
        guard let item = store.items.first(where: { $0.id == id }) else { dismiss(); return }
        dismiss()
        store.launch(item)
    }

    private func handle(_ event: NSEvent) -> NSEvent? {
        guard panel.isVisible else { return event }
        if event.type == .rightMouseDown || (event.type == .leftMouseDown && event.window !== panel) {
            dismiss()
            return event
        }
        guard event.type == .keyDown, event.window === panel else { return event }
        let current = store.items.firstIndex { $0.id == interaction.selectedID }
        let columns = store.configuration.columnCount
        var next: Int?
        switch event.keyCode {
        case 53: dismiss(); return nil
        case 36, 76:
            if let id = interaction.selectedID { launch(id) }
            return nil
        case 123: next = PaletteLayout.nextIndex(current: current, count: store.items.count, horizontal: -1, columns: columns)
        case 124: next = PaletteLayout.nextIndex(current: current, count: store.items.count, horizontal: 1, columns: columns)
        case 125: next = PaletteLayout.nextIndex(current: current, count: store.items.count, vertical: 1, columns: columns)
        case 126: next = PaletteLayout.nextIndex(current: current, count: store.items.count, vertical: -1, columns: columns)
        case 48:
            next = PaletteLayout.nextIndex(current: current, count: store.items.count,
                                           horizontal: event.modifierFlags.contains(.shift) ? -1 : 1, columns: columns)
        default: return event
        }
        if let next {
            interaction.selectedID = store.items[next].id
            interaction.keyboardSelectionID = store.items[next].id
        }
        return nil
    }
}
