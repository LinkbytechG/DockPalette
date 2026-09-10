import AppKit
import SwiftUI
import DockPaletteCore

extension PaletteTabAppearance {
    func color(for role: PaletteTabColorRole) -> Color {
        if let rgb = self[role] {
            return Color(.sRGB, red: Double(rgb.red) / 255, green: Double(rgb.green) / 255,
                         blue: Double(rgb.blue) / 255, opacity: 1)
        }
        switch role {
        case .selectedBackground: return .teal
        case .selectedText: return .white
        case .unselectedBackground: return Color(nsColor: .windowBackgroundColor).opacity(0.95)
        case .unselectedText: return Color.primary.opacity(0.7)
        }
    }
}

/// Shared by the real tab rail and the settings previews.
struct PaletteTabLabel: View {
    let title: String
    let appearance: PaletteTabAppearance
    let selected: Bool
    var width: CGFloat = 36
    var height: CGFloat = 84

    var body: some View {
        Text(title).font(.system(size: width < 36 ? 10 : 13, weight: .bold)).fixedSize()
            .rotationEffect(.degrees(-90)).frame(width: width, height: height)
            .foregroundStyle(appearance.color(for: selected ? .selectedText : .unselectedText))
            .background(appearance.color(for: selected ? .selectedBackground : .unselectedBackground),
                        in: RoundedRectangle(cornerRadius: 7))
    }
}

struct TabAppearanceSettings: View {
    @ObservedObject var store: ApplicationStore
    let module: PaletteModule
    private var appearance: PaletteTabAppearance {
        store.configuration.tabAppearances[module.id] ?? PaletteTabAppearance()
    }

    var body: some View {
        HStack(spacing: 16) {
            Text(module.title).font(.headline).frame(width: 44, alignment: .leading)
            colorRow("选中", background: .selectedBackground, text: .selectedText)
            colorRow("未选中", background: .unselectedBackground, text: .unselectedText)
            Spacer(minLength: 4)
            HStack(spacing: 8) {
                preview(selected: true)
                preview(selected: false)
            }.accessibilityElement(children: .ignore).accessibilityLabel("\(module.title) 标签颜色预览")
            Button("恢复默认") { store.resetTabAppearance(module.id) }
                .controlSize(.small).font(.caption)
                .disabled(store.configuration.tabAppearances[module.id] == nil)
                .accessibilityLabel("恢复 \(module.title) 默认颜色")
        }.padding(.vertical, 4)
    }

    private func colorRow(_ title: String, background: PaletteTabColorRole, text: PaletteTabColorRole) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            HStack(spacing: 10) {
                colorPicker("底色", state: title, role: background)
                colorPicker("文字", state: title, role: text)
            }
        }
    }

    private func colorPicker(_ title: String, state: String, role: PaletteTabColorRole) -> some View {
        HStack(spacing: 5) {
            Text(title).font(.caption)
            TabColorWell(color: Binding(get: { appearance.color(for: role) }, set: { color in
                guard let rgb = NSColor(color).usingColorSpace(.sRGB) else { return }
                func component(_ value: CGFloat) -> UInt8 { UInt8((min(1, max(0, value)) * 255).rounded()) }
                store.setTabColor(PaletteRGBColor(red: component(rgb.redComponent), green: component(rgb.greenComponent),
                                                 blue: component(rgb.blueComponent)), for: module.id, role: role)
            }), label: "\(module.title) \(state)\(title)")
            .frame(width: 28, height: 18)
        }
    }

    private func preview(selected: Bool) -> some View {
        VStack(spacing: 3) {
            PaletteTabLabel(title: module.title, appearance: appearance, selected: selected, width: 24, height: 44)
            Text(selected ? "选中" : "未选中").font(.caption2).foregroundStyle(.secondary)
        }
    }
}

private struct TabColorWell: NSViewRepresentable {
    @Binding var color: Color
    let label: String

    func makeNSView(context: Context) -> NearbyColorWell {
        let well = NearbyColorWell()
        well.controlSize = .mini
        well.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        well.setContentCompressionResistancePriority(.defaultLow, for: .vertical)
        well.colorWellStyle = .minimal
        well.pulldownTarget = well
        well.pulldownAction = #selector(NearbyColorWell.showPicker)
        well.target = context.coordinator
        well.action = #selector(Coordinator.changed(_:))
        well.isContinuous = true
        if #available(macOS 14, *) { well.supportsAlpha = false }
        return well
    }

    func updateNSView(_ well: NearbyColorWell, context: Context) {
        context.coordinator.binding = $color
        well.color = NSColor(color)
        well.setAccessibilityLabel(label)
    }

    static func dismantleNSView(_ well: NearbyColorWell, coordinator: Coordinator) { well.deactivate() }
    func sizeThatFits(_ proposal: ProposedViewSize, nsView: NearbyColorWell, context: Context) -> CGSize? {
        CGSize(width: 28, height: 18)
    }
    func makeCoordinator() -> Coordinator { Coordinator($color) }

    final class Coordinator: NSObject {
        var binding: Binding<Color>
        init(_ binding: Binding<Color>) { self.binding = binding }
        @objc func changed(_ sender: NSColorWell) { binding.wrappedValue = Color(nsColor: sender.color) }
    }
}

private final class NearbyColorWell: NSColorWell {
    override var intrinsicContentSize: NSSize { NSSize(width: 28, height: 18) }
    @objc func showPicker() { activate(true) }

    override func activate(_ exclusive: Bool) {
        super.activate(exclusive)
        let panel = NSColorPanel.shared
        panel.showsAlpha = false
        // The shared color panel can remember a different display. Bring it to the edited control.
        if let window, let screen = window.screen {
            let anchor = window.convertToScreen(convert(bounds, to: nil))
            let visible = screen.visibleFrame.insetBy(dx: 8, dy: 8)
            let x = min(max(anchor.maxX + 12, visible.minX), max(visible.minX, visible.maxX - panel.frame.width))
            let y = min(max(anchor.maxY - panel.frame.height, visible.minY), max(visible.minY, visible.maxY - panel.frame.height))
            panel.setFrameOrigin(NSPoint(x: x, y: y))
        }
        panel.makeKeyAndOrderFront(nil)
    }
}
