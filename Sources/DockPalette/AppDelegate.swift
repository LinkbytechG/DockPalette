import AppKit
import SwiftUI
import Combine
import DockPaletteCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var store: ApplicationStore!
    private var palette: PaletteController!
    private var hotKey: HotKeyController!
    private var gesture: GestureController!
    private var statusItem: NSStatusItem!
    private var settingsWindow: NSWindow?
    private var subscriptions = Set<AnyCancellable>()

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        let identifier = Bundle.main.bundleIdentifier ?? "local.jacky.DockPalette"
        if NSRunningApplication.runningApplications(withBundleIdentifier: identifier).contains(where: { $0.processIdentifier != ProcessInfo.processInfo.processIdentifier }) {
            NSApp.terminate(nil)
            return
        }
        store = ApplicationStore()
        palette = PaletteController(store: store)
        gesture = GestureController()
        hotKey = HotKeyController()
        palette.onOpenSettings = { [weak self] in self?.showSettings() }
        palette.onCancelGesture = { [weak self] in self?.gesture.cancel() }
        hotKey.onTrigger = { [weak self] in self?.palette.toggle() }
        gesture.onShow = { [weak self] in self?.palette.show(gesture: true) }
        gesture.onFinish = { [weak self] in self?.palette.finishGesture() }
        configureApplicationMenu()
        configureMenu()
        store.$configuration.map(\.shortcut).removeDuplicates().sink { [weak self] shortcut in
            guard let self else { return }
            let result = self.hotKey.register(shortcut)
            if result != noErr {
                DispatchQueue.main.async { self.store.message = "快捷键 \(shortcut.title) 注册失败（\(result)）。请在“呼出方式”中选择其他组合，菜单栏入口仍可使用。" }
            }
        }.store(in: &subscriptions)
        store.$configuration.map { [$0.gestureEnabled ? "on" : "off", $0.gestureChord.rawValue] }
            .removeDuplicates().sink { [weak self] values in
                self?.gesture.configure(enabled: values[0] == "on", chord: GestureChord(rawValue: values[1]) ?? .commandOption)
            }.store(in: &subscriptions)

        if CommandLine.arguments.contains("--show") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { self.palette.show(gesture: false) }
        } else if store.isFirstLaunch || store.message != nil {
            showSettings()
        }
    }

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
