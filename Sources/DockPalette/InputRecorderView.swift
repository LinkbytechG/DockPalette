import AppKit
import SwiftUI
import DockPaletteCore

@MainActor
final class InputRecordingSession: ObservableObject {
    @Published var candidate: ActivationInput?
    @Published var hint: String?
    var onCancel: (() -> Void)?
    private var monitor: Any?
    private var peakModifiers = Set<GestureModifier>()
    private var capturedKey = false
    private let allowsMouse: Bool

    init(allowsMouse: Bool) { self.allowsMouse = allowsMouse }

    func start() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .flagsChanged, .otherMouseDown, .otherMouseUp]) { [weak self] event in
            let consumed = MainActor.assumeIsolated { self?.handle(event) ?? false }
            return consumed ? nil : event
        }
    }

    func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }

    private func handle(_ event: NSEvent) -> Bool {
        let modifiers = InputModifiers.read(event.modifierFlags)
        switch event.type {
        case .flagsChanged:
            if modifiers.isEmpty {
                if !capturedKey, !peakModifiers.isEmpty {
                    candidate = ActivationInput(modifiers: peakModifiers)
                    hint = nil
                }
                peakModifiers.removeAll(); capturedKey = false
            } else if modifiers.count > peakModifiers.count { peakModifiers = modifiers }
            return true
        case .keyDown:
            guard event.keyCode != 53 else { onCancel?(); return true }
            guard !event.isARepeat else { return true }
            capturedKey = true
            let label = Self.keyLabel(event)
            // Avoid reserving ordinary typing globally; dedicated function/navigation keys remain available.
            if modifiers.intersection([.command, .option, .control]).isEmpty && Self.specialKeyNames[event.keyCode] == nil {
                hint = "普通字符请搭配 Command、Option 或 Control；特殊功能键可以单独录入。"
                candidate = nil
            } else {
                candidate = ActivationInput(code: event.keyCode, modifiers: modifiers, keyLabel: label)
                hint = nil
            }
            return true
        case .otherMouseDown:
            guard allowsMouse, (2...31).contains(event.buttonNumber) else { return false }
            capturedKey = true
            candidate = ActivationInput(kind: .mouseButton, code: UInt16(event.buttonNumber), modifiers: modifiers)
            hint = nil
            return true
        case .otherMouseUp: return allowsMouse
        default: return false
        }
    }

    private static let specialKeyNames: [UInt16: String] = [
        36: "Return", 48: "Tab", 49: "Space", 51: "Delete", 76: "Enter", 117: "Forward Delete",
        123: "←", 124: "→", 125: "↓", 126: "↑", 115: "Home", 119: "End", 116: "Page Up", 121: "Page Down",
        122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6", 98: "F7", 100: "F8",
        101: "F9", 109: "F10", 103: "F11", 111: "F12", 105: "F13", 107: "F14", 113: "F15",
        106: "F16", 64: "F17", 79: "F18", 80: "F19", 90: "F20"
    ]
    private static func keyLabel(_ event: NSEvent) -> String {
        specialKeyNames[event.keyCode] ?? String((event.charactersIgnoringModifiers ?? "按键 \(event.keyCode)").uppercased().prefix(20))
    }
}

struct InputRecorderView: View {
    @Environment(\.paletteTheme) private var theme
    let allowsMouse: Bool
    let onSave: (ActivationInput) -> Void
    let onCancel: () -> Void
    @StateObject private var session: InputRecordingSession

    init(allowsMouse: Bool, onSave: @escaping (ActivationInput) -> Void, onCancel: @escaping () -> Void) {
        self.allowsMouse = allowsMouse; self.onSave = onSave; self.onCancel = onCancel
        _session = StateObject(wrappedValue: InputRecordingSession(allowsMouse: allowsMouse))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(allowsMouse ? "录入设备按键或组合键" : "录入快捷键").font(.title2.weight(.semibold))
            Text(allowsMouse
                 ? "保持此窗口在前台，按下鼠标侧键、中键或键盘特殊键，也可以输入键盘组合键。"
                 : "按下需要的快捷键；也可只按住修饰键，再全部松开。")
                .foregroundStyle(.secondary)
            Text(session.candidate?.title ?? "等待按键…")
                .font(.system(size: 20, weight: .medium, design: .rounded))
                .frame(maxWidth: .infinity, minHeight: 78)
                .background(theme.color.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
                .accessibilityLabel("已录入按键").accessibilityValue(session.candidate?.title ?? "等待按键")
            if let hint = session.hint { Text(hint).font(.caption).foregroundStyle(.orange) }
            if allowsMouse {
                Text("若设备软件接管了侧键，可先把该键映射为一个空闲快捷键，再在这里录入。录入期间快捷呼出暂停，Esc 取消。")
                    .font(.caption).foregroundStyle(.secondary)
            } else { Text("录入期间快捷呼出暂停；按 Esc 取消。点击“使用此按键”后保存。")
                .font(.caption).foregroundStyle(.secondary) }
            HStack {
                Button("取消", action: onCancel)
                Spacer()
                Button("使用此按键") { if let candidate = session.candidate { onSave(candidate) } }
                    .buttonStyle(.borderedProminent).tint(theme.color)
                    .disabled(session.candidate?.isValid != true)
            }
        }.padding(24).frame(width: 490)
            .onAppear { session.onCancel = onCancel; session.start() }
            .onDisappear { session.stop() }
    }
}
