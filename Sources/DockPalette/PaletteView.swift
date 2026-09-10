import AppKit
import SwiftUI
import DockPaletteCore

@MainActor
final class PaletteInteraction: ObservableObject {
    @Published var selectedID: String?
    @Published var keyboardSelectionID: String?
    @Published var presentationID = UUID()
    @Published var gestureOpeningMode: GestureOpeningMode?
    var opensOnRelease: Bool { gestureOpeningMode == .release }
    var pointerAtOpen = CGPoint.zero
    var select: ((String) -> Void)?
    func hover(_ id: String) {
        let pointer = NSEvent.mouseLocation
        if opensOnRelease && hypot(pointer.x - pointerAtOpen.x, pointer.y - pointerAtOpen.y) < 4 { return }
        selectedID = id
    }
}

struct PaletteView: View {
    @ObservedObject var store: ApplicationStore
    @ObservedObject var interaction: PaletteInteraction
    let openSettings: () -> Void
    private var metrics: PaletteLayout.GridMetrics { store.configuration.gridMetrics }
    private var columns: [GridItem] {
        Array(repeating: GridItem(.fixed(metrics.tileWidth), spacing: metrics.spacing), count: metrics.columns)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 9) {
                Image(systemName: "square.grid.3x3.fill")
                    .font(.system(size: 16, weight: .semibold)).foregroundStyle(.teal)
                Text("DockPalette").font(.system(size: 15, weight: .semibold, design: .rounded))
                Text("\(store.items.count)").font(.system(size: 11, weight: .medium, design: .monospaced))
                    .foregroundStyle(.secondary).padding(.horizontal, 7).padding(.vertical, 3)
                    .background(.primary.opacity(0.055), in: Capsule())
                Spacer()
                Button(action: openSettings) { Image(systemName: "slider.horizontal.3") }
                    .buttonStyle(.plain).foregroundStyle(.secondary)
                    .help("管理应用与呼出方式").accessibilityLabel("打开设置")
            }
            .padding(.horizontal, 22).frame(height: 56)

            Divider().padding(.horizontal, 20)
            if store.items.isEmpty {
                VStack(spacing: 9) {
                    Image(systemName: "square.dashed").font(.system(size: 28)).foregroundStyle(.secondary)
                    Text("把常用应用放到手边").font(.headline)
                    Button("添加应用…", action: openSettings).buttonStyle(.borderedProminent)
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollViewReader { proxy in
                    GeometryReader { geometry in
                        ScrollView([.horizontal, .vertical]) {
                            LazyVGrid(columns: columns, spacing: metrics.spacing) {
                                ForEach(store.items) { item in
                                    tile(item).id(item.id)
                                }
                            }
                            .frame(width: metrics.gridWidth)
                            .padding(.horizontal, 16).padding(.vertical, 12)
                            .frame(minWidth: geometry.size.width)
                        }
                        .onChange(of: interaction.keyboardSelectionID) { id in
                            if let id { proxy.scrollTo(id) }
                        }
                    }
                }.id(interaction.presentationID)
            }
            Divider().padding(.horizontal, 20)
            HStack(spacing: 6) {
                Circle().fill(.teal).frame(width: 5, height: 5)
                Text(interaction.opensOnRelease ? "移动选择 · 松开组合键打开" : "点击打开 · 方向键选择 · ↩ 确认")
                Spacer()
                Text("esc 关闭").foregroundStyle(.tertiary)
            }
            .font(.system(size: 11)).foregroundStyle(.secondary)
            .padding(.horizontal, 22).frame(height: 36)
        }
        .background(VisualEffectBackground())
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(.white.opacity(0.18), lineWidth: 1))
    }

    private func tile(_ item: LauncherItem) -> some View {
        let selected = interaction.selectedID == item.id
        let running = item.bundleIdentifier.map { store.runningBundleIDs.contains($0) } ?? false
        return Button { interaction.select?(item.id) } label: {
            PaletteItemContent(icon: store.icon(for: item), name: item.name, running: running, metrics: metrics, selected: selected)
            .background(selected ? Color.teal.opacity(0.15) : Color.clear,
                        in: RoundedRectangle(cornerRadius: 13, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 13).strokeBorder(selected ? Color.teal.opacity(0.35) : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onContinuousHover { phase in
            switch phase {
            case .active: interaction.hover(item.id)
            case .ended:
                if interaction.opensOnRelease && interaction.selectedID == item.id { interaction.selectedID = nil }
            }
        }
        .help(item.name)
        .accessibilityLabel(item.name)
        .accessibilityValue(running ? "正在运行" : "未运行")
    }
}

/// Shared by settings and the launcher so size, spacing and name visibility preview accurately.
struct PaletteItemContent: View {
    let icon: NSImage
    let name: String
    let running: Bool
    let metrics: PaletteLayout.GridMetrics
    var selected = false

    var body: some View {
        VStack(spacing: 4) {
            Image(nsImage: icon).resizable().interpolation(.high)
                .frame(width: metrics.iconSize, height: metrics.iconSize)
                .shadow(color: .black.opacity(0.12), radius: 3, y: 2)
            if metrics.showsAppNames {
                Text(name).font(.system(size: 11, weight: selected ? .semibold : .regular))
                    .lineLimit(1).truncationMode(.tail).frame(maxWidth: .infinity)
            }
            Circle().fill(running ? Color.teal : Color.clear).frame(width: 4, height: 4)
        }
        .padding(.horizontal, 4)
        .frame(width: metrics.tileWidth, height: metrics.tileHeight)
    }
}

private struct VisualEffectBackground: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .popover
        view.blendingMode = .behindWindow
        view.state = .active
        return view
    }
    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}
