import AppKit
import SwiftUI
import DockPaletteCore

struct PaletteView: View {
    @ObservedObject var store: ApplicationStore
    @ObservedObject var interaction: PaletteInteraction
    let openSettings: () -> Void
    @FocusState private var searchFocused: Bool
    private var results: [LauncherItem] { interaction.filteredItems }
    private var module: PaletteModule { store.configuration.modules.first { $0.id == interaction.moduleID } ?? PaletteModules.registered[0] }
    private var pageCount: Int { PalettePaging.pageCount(itemCount: results.count, capacity: interaction.capacity) }

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            VStack(spacing: 0) {
                searchBar
                Divider().padding(.horizontal, 20)
                switch module.content {
                case .applicationGrid:
                    PaletteAppPages(interaction: interaction, iconCache: store.paletteIcons,
                                    runningIDs: store.runningBundleIDs, catalogLoading: store.catalogLoading)
                }
                pageControls
                Divider().padding(.horizontal, 20)
                footer
            }
            .background(VisualEffectBackground())
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 22).strokeBorder(.white.opacity(0.2)))
            tabRail
        }
        .onChange(of: interaction.presentationID) { _ in searchFocused = true }
        .onChange(of: interaction.searchFocusID) { _ in searchFocused = true }
        .onAppear { searchFocused = true }
    }

    private var searchBar: some View {
        HStack(spacing: 12) {
            Image(systemName: "square.grid.3x3.fill").font(.system(size: 22)).foregroundStyle(.teal)
                .frame(width: 30, height: 36)
                .overlay(WindowDragHandle())
            HStack(spacing: 6) {
                TextField(module.searchPlaceholder, text: Binding(get: { interaction.query }, set: interaction.updateQuery))
                    .textFieldStyle(.plain).font(.system(size: 17)).focused($searchFocused)
                    .accessibilityLabel("搜索应用")
                if !interaction.query.isEmpty {
                    Button { interaction.updateQuery(""); searchFocused = true } label: { Image(systemName: "xmark.circle.fill") }
                        .buttonStyle(.plain).foregroundStyle(.secondary).accessibilityLabel("清空搜索")
                }
            }
            Button(action: openSettings) { Image(systemName: "slider.horizontal.3").font(.system(size: 17)) }
                .buttonStyle(.plain).foregroundStyle(.secondary).help("管理应用与设置").accessibilityLabel("打开设置")
        }.padding(.horizontal, 22).frame(height: 64)
        .overlay(alignment: .top) { WindowDragHandle().frame(height: 12) }
    }

    private var tabRail: some View {
        GeometryReader { geometry in
            let height = PaletteModules.tabHeight(availableHeight: geometry.size.height, count: store.configuration.modules.count)
            VStack(spacing: 6) {
                ForEach(store.configuration.modules) { tab in
                    Button { interaction.activateModule(tab.id) } label: {
                        PaletteTabLabel(title: tab.title,
                                        appearance: store.configuration.tabAppearances[tab.id] ?? PaletteTabAppearance(),
                                        selected: interaction.moduleID == tab.id, height: height)
                    }
                    .buttonStyle(.plain).accessibilityLabel("切换到 \(tab.title)")
                    .accessibilityValue(interaction.moduleID == tab.id ? "已选中" : "")
                    .help(tab.summary)
                }
            }.padding(.top, 72)
            .frame(width: PaletteLayout.tabRailWidth)
        }.frame(width: PaletteLayout.tabRailWidth)
    }

    private var pageControls: some View {
        HStack(spacing: 12) {
            Button { turnPage(-1) } label: { Image(systemName: "chevron.left") }
                .disabled(interaction.page == 0).accessibilityLabel("上一页")
            if pageCount <= 9 {
                HStack(spacing: 4) {
                    ForEach(0..<pageCount, id: \.self) { page in
                        Button { turnPage(page - interaction.page) } label: {
                            Circle().fill(page == interaction.page ? Color.teal : Color.primary.opacity(0.18))
                                .frame(width: 6, height: 6).frame(width: 16, height: 22).contentShape(Rectangle())
                        }.accessibilityLabel("第 \(page + 1) 页").accessibilityValue(page == interaction.page ? "当前页" : "")
                    }
                }
            }
            Text("\(interaction.page + 1) / \(pageCount)").monospacedDigit().foregroundStyle(.secondary)
                .accessibilityLabel("第 \(interaction.page + 1) 页，共 \(pageCount) 页")
            Button { turnPage(1) } label: { Image(systemName: "chevron.right") }
                .disabled(interaction.page == pageCount - 1).accessibilityLabel("下一页")
        }.buttonStyle(.plain).font(.system(size: 11)).frame(height: 32)
    }

    private func turnPage(_ direction: Int) {
        withAnimation(.easeOut(duration: 0.18)) { interaction.turnPage(direction, count: results.count) }
    }

    private var footer: some View {
        HStack(spacing: 8) {
            Text("DockPalette").font(.system(size: 13, weight: .semibold, design: .rounded))
            Text("\(results.count)").font(.system(size: 11, design: .monospaced)).foregroundStyle(.secondary)
            Spacer(minLength: 4)
            Text(interaction.opensOnRelease ? "移动选择 · 松键打开" : "点击打开 · 双指滑动 / 拖动翻页")
                .font(.system(size: 10)).foregroundStyle(.secondary)
            Text("esc 关闭").font(.system(size: 10)).foregroundStyle(.tertiary)
        }.padding(.horizontal, 20).frame(height: 48)
        .overlay(WindowDragHandle())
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
