import AppKit
import SwiftUI
import Combine
import DockPaletteCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var store: ApplicationStore!
    private var palette: PaletteController!
    private var activation: ActivationController!
    private var statusItem: NSStatusItem!
    private var settingsWindow: NSWindow?
    private var subscriptions = Set<AnyCancellable>()

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        let identifier = Bundle.main.bundleIdentifier ?? "local.jacky.DockPalette"
        // An instance with its own data directory is a test copy; it may run beside the everyday one.
        let isolated = StoreEnvironment.isolatedDataPath(ProcessInfo.processInfo.environment) != nil
        if !isolated, NSRunningApplication.runningApplications(withBundleIdentifier: identifier).contains(where: { $0.processIdentifier != ProcessInfo.processInfo.processIdentifier }) {
            NSApp.terminate(nil)
            return
        }
        store = ApplicationStore()
        palette = PaletteController(store: store)
        activation = ActivationController()
        palette.onOpenSettings = { [weak self] in self?.showSettings() }
        palette.onCancelGesture = { [weak self] in self?.activation.cancel() }
        activation.onToggle = { [weak self] in self?.palette.toggle() }
        activation.onShow = { [weak self] in self?.palette.show(gesture: true) }
        activation.onFinish = { [weak self] in self?.palette.finishGesture() }
        activation.onStatus = { [weak self] text, needsAccess in
            guard let store = self?.store else { return }
            if store.activationStatus != text { store.activationStatus = text }
            if store.mouseAccessNeeded != needsAccess { store.mouseAccessNeeded = needsAccess }
        }
        configureApplicationMenu()
        configureMenu()
        store.$configuration.map(\.activationSettings).removeDuplicates()
            .combineLatest(store.$isRecordingActivation.removeDuplicates())
            .sink { [weak self] settings, recording in
                self?.palette.dismiss()
                self?.activation.configure(settings, suspended: recording)
            }.store(in: &subscriptions)

        if CommandLine.arguments.contains("--show") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { self.palette.show(gesture: false) }
        } else if store.isFirstLaunch || store.message != nil {
            showSettings()
        }
    }

    func applicationWillTerminate(_ notification: Notification) { store?.flushPendingSave() }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showSettings()
        return true
    }

    private func configureMenu() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = NSImage(systemSymbolName: "square.grid.3x3.fill", accessibilityDescription: "DockPalette")
        statusItem.button?.toolTip = "DockPalette · 快捷启动"
        let menu = NSMenu()
        menu.addItem(withTitle: "显示快捷面板", action: #selector(togglePalette), keyEquivalent: "")
        menu.addItem(withTitle: "管理应用与设置…", action: #selector(showSettings), keyEquivalent: ",")
        menu.addItem(.separator())
        menu.addItem(withTitle: "退出 DockPalette", action: #selector(quit), keyEquivalent: "q")
        menu.items.forEach { $0.target = self }
        statusItem.menu = menu
    }

    private func configureApplicationMenu() {
        let menuBar = NSMenu()
        let appEntry = NSMenuItem()
        let appMenu = NSMenu(title: "DockPalette")
        let settings = appMenu.addItem(withTitle: "DockPalette 设置…", action: #selector(showSettings), keyEquivalent: ",")
        settings.target = self
        appMenu.addItem(.separator())
        let quitItem = appMenu.addItem(withTitle: "退出 DockPalette", action: #selector(quit), keyEquivalent: "q")
        quitItem.target = self
        appEntry.submenu = appMenu
        menuBar.addItem(appEntry)
        let editEntry = NSMenuItem()
        let editMenu = NSMenu(title: "编辑")
        for (title, action, key) in [("剪切", "cut:", "x"), ("复制", "copy:", "c"),
                                     ("粘贴", "paste:", "v"), ("全选", "selectAll:", "a")] {
            editMenu.addItem(withTitle: title, action: Selector(action), keyEquivalent: key)
        }
        editEntry.submenu = editMenu
        menuBar.addItem(editEntry)
        NSApp.mainMenu = menuBar
    }

    @objc private func togglePalette() {
        // Wait for NSMenu tracking to end before making the nonactivating panel key.
        DispatchQueue.main.async { self.palette.toggle() }
    }
    @objc private func quit() { NSApp.terminate(nil) }
    @objc private func showSettings() {
        palette.dismiss()
        if settingsWindow == nil {
            let root = SettingsView(store: store) { [weak self] in self?.palette.show(gesture: false) }
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 760, height: 660),
                                  styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
            window.title = "DockPalette — 管理应用与设置"
            window.contentView = NSHostingView(rootView: root)
            window.minSize = NSSize(width: 720, height: 620)
            window.isReleasedWhenClosed = false
            window.center()
            settingsWindow = window
        }
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }
}
