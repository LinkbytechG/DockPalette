import AppKit
import SwiftUI
import DockPaletteCore

private final class LauncherPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

/// The panel never activates the app, so like a menu every click acts at once instead of only focusing.
private final class PaletteHostingView: NSHostingView<PaletteView> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

@MainActor
final class PaletteController: NSObject, NSWindowDelegate {
    private let store: ApplicationStore
    private struct ModuleView {
        let interaction: PaletteInteraction
        let hosting: PaletteHostingView
    }
    private var moduleViews: [String: ModuleView] = [:]
    private var activeModuleID = PaletteModules.dock
    private var interaction: PaletteInteraction { moduleView(for: activeModuleID).interaction }
    private let content = NSView()
    private var panel: LauncherPanel!
    private var globalClickMonitor: Any?
    private var localMonitor: Any?
    private var configurationAtOpen: PaletteConfiguration?
    private var windowDrag: (frame: CGRect, pointer: CGPoint)?
    private var tabPress = false
    private var tabScroll = PaletteTabScroll()
    private let inputSources = InputSourceSwitcher()
    var onOpenSettings: (() -> Void)?
    var onCancelGesture: (() -> Void)?
    var onDismiss: (() -> Void)?
    /// A click on the Dock icon first reaches the outside-click monitor; remember it so that click closes the panel.
    private var outsideClickDismissal = Date.distantPast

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
        panel.isMovable = true
        panel.isMovableByWindowBackground = false
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .none
        panel.delegate = self
        content.autoresizesSubviews = false
        panel.contentView = content
        globalClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.panel.isVisible else { return }
                self.outsideClickDismissal = Date()
                self.dismiss()
            }
        }
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .scrollWheel, .leftMouseDown, .leftMouseDragged, .leftMouseUp, .rightMouseDown]) { [weak self] event in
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

    private func moduleView(for id: String) -> ModuleView {
        if let existing = moduleViews[id] { return existing }
        let interaction = PaletteInteraction()
        interaction.connect(to: store)
        interaction.activateModule(id)
        interaction.select = { [weak self] item in self?.launch(item) }
        interaction.requestModule = { [weak self] module in self?.activateModule(module) }
        interaction.requestSearchFocus = { [weak self] in self?.focusSearch() }
        let hosting = PaletteHostingView(rootView: PaletteView(store: store, interaction: interaction) { [weak self] in
            self?.dismiss()
            self?.onOpenSettings?()
        })
        // PaletteLayout owns the bounds; no intrinsic/min/max probes are needed.
        hosting.sizingOptions = []
        let view = ModuleView(interaction: interaction, hosting: hosting)
        moduleViews[id] = view
        return view
    }

    private func mount(_ view: ModuleView, frame: CGRect) {
        // Retain mounted hosts as well as their models. Reattaching a host on every switch
        // makes AppKit/SwiftUI rebuild focus responders even when the grid itself is cached.
        for child in content.subviews where child !== view.hosting { child.isHidden = true }
        if panel.frame != frame { panel.setFrame(frame, display: false) }
        let bounds = CGRect(origin: .zero, size: frame.size)
        if view.hosting.frame != bounds { view.hosting.frame = bounds }
        if view.hosting.superview !== content {
            view.hosting.isHidden = true
            content.addSubview(view.hosting)
        }
        view.hosting.isHidden = false
    }

    private func focusSearch() {
        guard panel.isVisible else { return }
        interaction.searchFocusID = UUID()
    }

    func toggle() {
        if panel.isVisible { dismiss() } else { show(gesture: false) }
    }

    /// Clicking the Dock icon toggles the panel. The same click already closed an open panel as an
    /// outside click before the app is asked to reopen, so do not show it again right away.
    /// Returns whether the panel is open afterwards.
    @discardableResult
    func toggleFromDock() -> Bool {
        if panel.isVisible { dismiss(); return false }
        guard Date().timeIntervalSince(outsideClickDismissal) > 0.5 else { return false }
        show(gesture: false)
        return panel.isVisible
    }

    func show(gesture: Bool, moduleID: String? = nil) {
        store.refreshRunningApps()
        // This target is also the entry point for future module-specific shortcut bindings.
        let requestedModule = moduleID == PaletteModules.running ? PaletteModules.dock : moduleID
        let target = store.configuration.modules.first { $0.id == requestedModule }?.id
            ?? store.configuration.modules.first?.id ?? PaletteModules.dock
        if panel.isVisible {
            if moduleID != nil { activateModule(target) }
            return
        }
        store.refreshDockIfNeeded()
        store.refreshCatalog()
        store.refreshDisplays()
        let pointer = NSEvent.mouseLocation
        let config = store.configuration
        guard let screen = config.placement.resolvedDisplay(in: store.displays, pointer: pointer) else { return }
        configurationAtOpen = config
        tabScroll.reset()
        tabPress = false
        let (app, dock, dockLayout) = presentations(config: config, pointer: pointer, visibleFrame: screen.visibleFrame,
                                                    position: config.placement.resolvedPosition(on: screen, pointer: pointer))
        activeModuleID = target
        let view = moduleView(for: target)
        mount(view, frame: target == PaletteModules.dock ? dock.frame : app.frame)
        view.interaction.begin(moduleID: target, layout: app, mode: gesture ? config.gestureOpeningMode : nil, pointer: pointer, dockLayout: dockLayout)
        panel.makeKeyAndOrderFront(nil)
        focusSearch()
        if config.searchUsesEnglishInput { inputSources.selectEnglish() }
    }

    private func presentations(config: PaletteConfiguration, pointer: CGPoint, visibleFrame: CGRect, position: PalettePosition)
        -> (PaletteLayout.PagedPresentation, PaletteLayout.PagedPresentation, PaletteDockLayout) {
        func presentation(split: Bool) -> PaletteLayout.PagedPresentation {
            PaletteLayout.pagedPresentation(pointer: pointer, visibleFrame: visibleFrame,
                                             columns: config.columnCount, rows: config.rowCount, iconSize: config.iconSize,
                                             iconSpacing: config.iconSpacing, showsAppNames: config.showsAppNames,
                                             position: position, supportsDockSplit: split,
                                             fixedRows: config.dockFixedRows, runningRows: config.dockRunningRows,
                                             runningDotSize: config.theme.dotSize)
        }
        let app = presentation(split: false), dock = presentation(split: true)
        let dockLayout = PaletteDockLayout(contentHeight: dock.frame.height - PaletteDockLayout.panelChrome, metrics: dock.metrics,
                                           fixedRows: config.dockFixedRows, runningRows: config.dockRunningRows)
        return (app, dock, dockLayout)
    }

    private func activateModule(_ id: String) {
        guard panel.isVisible, let config = configurationAtOpen, let screen = panel.screen else { return }
        guard id != activeModuleID, store.configuration.modules.contains(where: { $0.id == id }) else { return }
        if id == PaletteModules.dock { store.refreshRunningApps() }
        // Refit on the current screen if the user dragged the panel to another display.
        let (app, dock, dockLayout) = presentations(config: config, pointer: .zero, visibleFrame: screen.visibleFrame, position: .center)
        activeModuleID = id
        let view = moduleView(for: id)
        let size = id == PaletteModules.dock ? dock.frame.size : app.frame.size
        let frame = PaletteLayout.resizedFrame(panel.frame, size: size, visibleFrame: screen.visibleFrame)
        mount(view, frame: frame)
        // Publish query/page resets after resizing; setFrame must not flush a dirty grid tree.
        view.interaction.begin(moduleID: id, layout: app, mode: nil, pointer: NSEvent.mouseLocation, dockLayout: dockLayout)
        focusSearch()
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
        tabPress = false
        tabScroll.reset()
        panel.orderOut(nil)
        // Before a launch, so the opened app gets the user's own input source back.
        inputSources.restore()
        interaction.selectedID = nil
        onCancelGesture?()
        onDismiss?()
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
        if event.type == .scrollWheel {
            guard event.window === panel, windowDrag == nil, NSEvent.pressedMouseButtons & 1 == 0 else {
                tabScroll.reset()
                return event
            }
            switch PaletteTabScrollInput.receive(event, configuration: store.configuration.tabSwitching, tracker: &tabScroll) {
            case .passThrough: return event
            case .consumed: return nil
            case .switchTab(let delta):
                cycleModule(delta)
                return nil
            }
        }
        if event.type == .leftMouseDown, event.window === panel,
           let index = PaletteModules.tabIndex(at: event.locationInWindow, size: panel.frame.size,
                                               count: store.configuration.modules.count) {
            // Switch on press here rather than in SwiftUI, so no first-click focus rule or held
            // Control (a context click) can swallow it. The matching drag/up events are consumed too.
            tabPress = true
            activateModule(store.configuration.modules[index].id)
            return nil
        }
        if tabPress, event.type == .leftMouseDragged || event.type == .leftMouseUp {
            if event.type == .leftMouseUp { tabPress = false }
            return nil
        }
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
        if flags.contains(.command), event.keyCode == 3 { focusSearch(); return nil }
        let modules = store.configuration.modules
        let tabKeys: [UInt16] = [18, 19, 20, 21, 23, 22, 26, 28, 25]
        if flags == .command, let index = tabKeys.firstIndex(of: event.keyCode) {
            if modules.indices.contains(index) { activateModule(modules[index].id) }
            return nil
        }
        if event.keyCode == 48, flags == .control || flags == [.control, .shift] {
            cycleModule(flags.contains(.shift) ? -1 : 1)
            return nil
        }
        if !flags.intersection([.command, .option, .control]).isEmpty { return event }
        let items = interaction.results(in: store)
        let current = items.firstIndex { $0.id == interaction.selectedID }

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
            interaction.navigate(horizontal: event.keyCode == 123 ? -1 : 1)
        case 125: interaction.navigate(vertical: 1)
        case 126: interaction.navigate(vertical: -1)
        case 48:
            interaction.navigate(horizontal: event.modifierFlags.contains(.shift) ? -1 : 1)
        default: return event
        }
        return nil
    }

    private func cycleModule(_ delta: Int) {
        if let id = PaletteTabSwitching.destination(current: interaction.moduleID,
                                                     order: store.configuration.modules.map(\.id), delta: delta) {
            activateModule(id)
        }
    }
}
