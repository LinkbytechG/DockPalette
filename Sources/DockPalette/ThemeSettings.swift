import AppKit
import SwiftUI
import DockPaletteCore

extension PaletteRGBColor {
    var color: Color {
        Color(.sRGB, red: Double(red) / 255, green: Double(green) / 255, blue: Double(blue) / 255, opacity: 1)
    }

    init?(_ color: Color) {
        guard let rgb = NSColor(color).usingColorSpace(.sRGB) else { return nil }
        func component(_ value: CGFloat) -> UInt8 { UInt8((min(1, max(0, value)) * 255).rounded()) }
        self.init(red: component(rgb.redComponent), green: component(rgb.greenComponent), blue: component(rgb.blueComponent))
    }
}

extension PaletteTheme {
    var color: Color { accent?.color ?? .teal }
}

private struct PaletteThemeKey: EnvironmentKey {
    static let defaultValue = PaletteTheme()
}

extension EnvironmentValues {
    var paletteTheme: PaletteTheme {
        get { self[PaletteThemeKey.self] }
        set { self[PaletteThemeKey.self] = newValue }
    }
}

extension View {
    func paletteTheme(_ theme: PaletteTheme) -> some View {
        environment(\.paletteTheme, theme).tint(theme.color).accentColor(theme.color)
    }
}

struct RunningAppIndicator: View {
    let running: Bool
    let theme: PaletteTheme

    var body: some View {
        Circle().fill(running ? theme.color : .clear)
            .frame(width: CGFloat(theme.dotSize), height: CGFloat(theme.dotSize))
            .accessibilityHidden(true)
    }
}

struct ThemeSettings: View {
    @ObservedObject var store: ApplicationStore
    private var theme: PaletteTheme { store.configuration.theme }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 24) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("圆点 / 主题颜色").foregroundStyle(.secondary)
                    PaletteColorWell(color: Binding(get: { theme.color }, set: { color in
                        if let rgb = PaletteRGBColor(color) { store.setThemeColor(rgb) }
                    }), label: "圆点 / 主题颜色")
                    .frame(width: 28, height: 18).frame(height: 30)
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text("圆点大小").foregroundStyle(.secondary)
                    LayoutNumberControl(title: "圆点大小", selection: Binding(get: { theme.dotSize }, set: store.setRunningDotSize),
                                        range: PaletteTheme.dotSizeRange, suffix: "pt")
                }
                Spacer(minLength: 8)
                VStack(spacing: 4) {
                    if let item = store.items.first {
                        Image(nsImage: store.icon(for: item)).resizable().frame(width: 30, height: 30)
                    } else {
                        Image(systemName: "app.fill").font(.system(size: 30)).foregroundStyle(theme.color)
                    }
                    RunningAppIndicator(running: true, theme: theme)
                }.frame(width: 48, height: 54)
                    .accessibilityElement(children: .ignore).accessibilityLabel("运行圆点预览，\(theme.dotSize) 点")
                Button("恢复默认") { store.resetTheme() }
                    .controlSize(.small).disabled(theme == PaletteTheme())
                    .accessibilityLabel("恢复默认主题")
            }.font(.system(size: 12))
            Text("圆点标识正在运行的 App。颜色同步用于面板、选中高亮和设置中的主题色；单独设置的标签颜色保留。修改立即生效。")
                .font(.caption).foregroundStyle(.secondary)
        }.padding(.vertical, 4)
    }
}
