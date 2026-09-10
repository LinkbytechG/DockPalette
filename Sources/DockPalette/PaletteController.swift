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
    private var windowDrag: (frame: CGRect, pointer: CGPoint)?
    var onOpenSettings: (() -> Void)?
    var onCancelGesture: (() -> Void)?

    init(store: ApplicationStore) {
        self.store = store
        super.init()
        interaction.connect(to: store)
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
        panel.isMovable = true
        panel.isMovableByWindowBackground = false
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
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .leftMouseDown, .leftMouseDragged, .leftMouseUp, .rightMouseDown]) { [weak self] event in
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

    func show(gesture: Bool, moduleID: String? = nil) {
        store.refreshRunningApps()
        // This target is also the entry point for future module-specific shortcut bindings.
        let target = store.configuration.modules.first { $0.id == moduleID }?.id
            ?? store.configuration.modules.first?.id ?? PaletteModules.dock
        if panel.isVisible {
            if moduleID != nil { interaction.activateModule(target) }
            return
        }
        store.refreshDockIfNeeded()
        store.refreshCatalog()
        store.refreshDisplays()
        let pointer = NSEvent.mouseLocation
        let config = store.configuration
        guard let screen = config.placement.resolvedDisplay(in: store.displays, pointer: pointer) else { return }
        let layout = PaletteLayout.pagedPresentation(pointer: pointer, visibleFrame: screen.visibleFrame,
                                                     columns: config.columnCount, rows: config.rowCount, iconSize: config.iconSize,
                                                     iconSpacing: config.iconSpacing, showsAppNames: config.showsAppNames,
                                                     position: config.placement.resolvedPosition(on: screen, pointer: pointer))
        interaction.begin(moduleID: target, layout: layout, mode: gesture ? config.gestureOpeningMode : nil, pointer: pointer)
        panel.setFrame(layout.frame, display: true)
        panel.makeKeyAndOrderFront(nil)
    }

    func finishGesture() {
        guard panel.isVisible, let mode = interaction.gestureOpeningMode else { return }
        switch mode.actionOnRelease(hasSelection: interaction.selectedID != nil) {
        case .keepOpen: break
        case .openSelection:
            if let id = interaction.selectedID { interaction.open(id) }
        case .dismiss: dismiss()
        }
    }

    func dismiss() {
        guard panel.isVisible else { return }
        windowDrag = nil
        panel.orderOut(nil)
        interaction.selectedID = nil
        onCancelGesture?()
    }

    func windowDidResignKey(_ notification: Notification) { dismiss() }
    @objc private func screenChanged() { dismiss() }

    private func launch(_ id: String) {
        guard let item = interaction.results(in: store).first(where: { $0.id == id }) else { return }
        dismiss()
        store.launch(item)
    }

    private func handle(_ event: NSEvent) -> NSEvent? {
        guard panel.isVisible else { return event }
        if event.type == .leftMouseDown, event.window === panel,
           PaletteWindowDrag.canStart(at: event.locationInWindow, size: panel.frame.size) {
            windowDrag = (panel.frame, panel.convertPoint(toScreen: event.locationInWindow))
            interaction.beginWindowDrag()
            return nil
        }
        if let drag = windowDrag {
            if event.type == .leftMouseDragged {
                let pointer = panel.convertPoint(toScreen: event.locationInWindow)
                panel.setFrameOrigin(PaletteWindowDrag.origin(initialFrame: drag.frame, startPointer: drag.pointer, currentPointer: pointer))
                return nil
            }
            if event.type == .leftMouseUp {
                windowDrag = nil
                interaction.finishWindowDrag()
                return nil
            }
        }
        if event.type == .rightMouseDown || (event.type == .leftMouseDown && event.window !== panel) {
            dismiss()
            return event
        }
        guard event.type == .keyDown, event.window === panel else { return event }
        // Let the field editor finish Chinese/Japanese composition before handling navigation or Return.
        let editor = panel.firstResponder as? NSTextView
        if editor?.hasMarkedText() == true { return event }
        let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
        if flags.contains(.command), event.keyCode == 3 { interaction.searchFocusID = UUID(); return nil }
        let modules = store.configuration.modules
        let tabKeys: [UInt16] = [18, 19, 20, 21, 23, 22, 26, 28, 25]
        if flags == .command, let index = tabKeys.firstIndex(of: event.keyCode) {
            if modules.indices.contains(index) { interaction.activateModule(modules[index].id) }
            return nil
        }
        if event.keyCode == 48, flags.contains(.control), let index = modules.firstIndex(where: { $0.id == interaction.moduleID }) {
            let delta = flags.contains(.shift) ? modules.count - 1 : 1
            interaction.activateModule(modules[(index + delta) % modules.count].id)
            return nil
        }
        if !flags.intersection([.command, .option, .control]).isEmpty { return event }
        let items = interaction.results(in: store)
        let current = items.firstIndex { $0.id == interaction.selectedID }
        let columns = interaction.metrics.columns
        var next: Int?
        switch event.keyCode {
        case 53: dismiss(); return nil
        case 36, 76:
            if let id = interaction.selectedID { interaction.open(id) }
            else if !interaction.query.isEmpty, let first = items.first { interaction.open(first.id) }
            return nil
        case 116, 121:
            interaction.turnPage(event.keyCode == 121 ? 1 : -1, count: items.count)
            return nil
        case 123, 124:
            if editor != nil && !interaction.query.isEmpty && current == nil { return event }
            next = PaletteLayout.nextIndex(current: current, count: items.count, horizontal: event.keyCode == 123 ? -1 : 1, columns: columns)
        case 125: next = PaletteLayout.nextIndex(current: current, count: items.count, vertical: 1, columns: columns)
        case 126: next = PaletteLayout.nextIndex(current: current, count: items.count, vertical: -1, columns: columns)
        case 48:
            next = PaletteLayout.nextIndex(current: current, count: items.count,
                                           horizontal: event.modifierFlags.contains(.shift) ? -1 : 1, columns: columns)
        default: return event
        }
        if let next {
            // Starting keyboard selection after a page turn begins on the visible page.
            interaction.selectIndex(current == nil ? min(interaction.page * interaction.capacity, max(0, items.count - 1)) : next, in: items)
        }
        return nil
    }
}
