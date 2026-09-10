import AppKit
import SwiftUI
import DockPaletteCore

struct PaletteView: View {
    @ObservedObject var store: ApplicationStore
    @ObservedObject var interaction: PaletteInteraction
    let openSettings: () -> Void
    @FocusState private var searchFocused: Bool
    @State private var dragOffset: CGFloat = 0
    private var results: [LauncherItem] { interaction.results(in: store) }
    private var module: PaletteModule { store.configuration.modules.first { $0.id == interaction.moduleID } ?? PaletteModules.registered[0] }
    private var pageCount: Int { PalettePaging.pageCount(itemCount: results.count, capacity: interaction.capacity) }
    private var pageIndex: Int { min(interaction.page, pageCount - 1) }

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            VStack(spacing: 0) {
                searchBar
                Divider().padding(.horizontal, 20)
                switch module.content {
                case .applicationGrid: appPages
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
        .onChange(of: interaction.presentationID) { _ in dragOffset = 0; searchFocused = true }
        .onChange(of: interaction.searchFocusID) { _ in searchFocused = true }
        .onChange(of: results.map(\.id)) { _ in interaction.reconcile(results) }
        .onAppear { searchFocused = true }
    }

    private var searchBar: some View {
        HStack(spacing: 12) {
            Image(systemName: "square.grid.3x3.fill").font(.system(size: 22)).foregroundStyle(.teal)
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
    }

    private var tabRail: some View {
        VStack(spacing: 6) {
            ForEach(store.configuration.modules) { tab in
                Button { interaction.activateModule(tab.id); dragOffset = 0 } label: {
                    Text(tab.title).font(.system(size: 13, weight: .bold)).fixedSize()
                        .rotationEffect(.degrees(-90)).frame(width: 36, height: 84)
                        .foregroundStyle(interaction.moduleID == tab.id ? Color.white : Color.primary.opacity(0.7))
                        .background(interaction.moduleID == tab.id ? Color.teal : Color(nsColor: .windowBackgroundColor).opacity(0.95),
                                    in: RoundedRectangle(cornerRadius: 7))
                }
                .buttonStyle(.plain).accessibilityLabel("切换到 \(tab.title)")
                .accessibilityValue(interaction.moduleID == tab.id ? "已选中" : "")
                .help(tab.id == PaletteModules.dock ? "Dock 常用应用" : "全部应用")
            }
        }.padding(.top, 72).frame(width: PaletteLayout.tabRailWidth)
    }

    private var appPages: some View {
        GeometryReader { geometry in
            ZStack {
                if results.isEmpty {
                    VStack(spacing: 10) {
                        if interaction.moduleID == PaletteModules.apps && store.catalogLoading { ProgressView() }
                        Image(systemName: interaction.query.isEmpty ? "square.grid.3x3" : "magnifyingglass")
                            .font(.system(size: 28)).foregroundStyle(.secondary)
                        Text(!interaction.query.isEmpty ? "没有匹配的应用" : store.catalogLoading && interaction.moduleID == PaletteModules.apps ? "正在读取应用…" : "这里还没有应用")
                            .foregroundStyle(.secondary)
                    }.frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ForEach(max(0, pageIndex - 1)...min(pageCount - 1, pageIndex + 1), id: \.self) { page in
                        pageGrid(page)
                            .frame(width: geometry.size.width, height: geometry.size.height, alignment: .top)
                            .offset(x: CGFloat(page - pageIndex) * geometry.size.width + dragOffset)
                            .accessibilityHidden(page != pageIndex)
                    }
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height).contentShape(Rectangle()).clipped()
            .highPriorityGesture(DragGesture(minimumDistance: 8)
                .onChanged { value in
                    guard abs(value.translation.width) > abs(value.translation.height) else { return }
                    interaction.isDragging = true
                    interaction.selectedID = nil
                    let atEdge = (interaction.page == 0 && value.translation.width > 0) || (interaction.page == pageCount - 1 && value.translation.width < 0)
                    dragOffset = value.translation.width * (atEdge ? 0.2 : 1)
                }
                .onEnded { value in
                    withAnimation(.easeOut(duration: 0.18)) {
                        interaction.turnPage(PalettePaging.dragDirection(x: value.translation.width, y: value.translation.height), count: results.count)
                        dragOffset = 0
                    }
                    interaction.finishDrag()
                })
        }
    }

    private func pageGrid(_ page: Int) -> some View {
        let metrics = interaction.metrics
        let range = PalettePaging.range(page: page, itemCount: results.count, capacity: interaction.capacity)
        return LazyVGrid(columns: Array(repeating: GridItem(.fixed(metrics.tileWidth), spacing: metrics.spacing), count: metrics.columns), spacing: metrics.spacing) {
            ForEach(Array(results[range])) { item in tile(item) }
        }.frame(width: metrics.gridWidth).padding(.top, 12)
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
            Text(interaction.opensOnRelease ? "移动选择 · 松键打开" : "点击打开 · 左右拖动翻页")
                .font(.system(size: 10)).foregroundStyle(.secondary)
            Text("esc 关闭").font(.system(size: 10)).foregroundStyle(.tertiary)
        }.padding(.horizontal, 20).frame(height: 48)
    }

    private func tile(_ item: LauncherItem) -> some View {
        let selected = interaction.selectedID == item.id
        let running = item.bundleIdentifier.map { store.runningBundleIDs.contains($0) } ?? false
        return Button { interaction.open(item.id) } label: {
            PaletteItemContent(icon: store.icon(for: item), name: item.name, running: running, metrics: interaction.metrics, selected: selected)
                .background(selected ? Color.teal.opacity(0.15) : Color.clear, in: RoundedRectangle(cornerRadius: 13))
                .overlay(RoundedRectangle(cornerRadius: 13).strokeBorder(selected ? Color.teal.opacity(0.35) : .clear))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onContinuousHover { phase in
            switch phase {
            case .active: interaction.hover(item.id)
            case .ended: if interaction.opensOnRelease && interaction.selectedID == item.id { interaction.selectedID = nil }
            }
        }
        .help(item.name).accessibilityLabel(item.name).accessibilityValue(running ? "正在运行" : "未运行")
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
