import AppKit
import SwiftUI
import DockPaletteCore

/// Offset is local to the page strip. A drag frame does not invalidate the search bar, footer or catalog.
struct PaletteAppPages: View {
    @Environment(\.paletteTheme) private var theme
    @ObservedObject var interaction: PaletteInteraction
    let iconCache: PaletteIconCache
    let runningIDs: Set<String>
    let catalogLoading: Bool
    var region: PaletteGridRegion = .primary
    var topInset: CGFloat = 12
    @State private var dragOffset: CGFloat = 0
    @State private var isScrolling = false
    @State private var scrollContentRevision = UUID()
    private var results: [LauncherItem] { interaction.items(in: region) }
    private var capacity: Int { interaction.capacity(in: region) }
    private var pageCount: Int { PalettePaging.pageCount(itemCount: results.count, capacity: capacity) }
    private var pageIndex: Int { min(interaction.page(in: region), pageCount - 1) }

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                if results.isEmpty {
                    VStack(spacing: 10) {
                        if interaction.moduleID == PaletteModules.apps && catalogLoading { ProgressView() }
                        Image(systemName: interaction.query.isEmpty ? "square.grid.3x3" : "magnifyingglass")
                            .font(.system(size: 28)).foregroundStyle(.secondary)
                        Text(!interaction.query.isEmpty ? "没有匹配的应用" : catalogLoading && interaction.moduleID == PaletteModules.apps ? "正在读取应用…" : region == .running ? "当前没有运行中的 Dock 应用" : "这里还没有应用")
                            .foregroundStyle(.secondary)
                    }.frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ForEach(max(0, pageIndex - 1)...min(pageCount - 1, pageIndex + 1), id: \.self) { page in
                        PalettePageGrid(items: Array(results[PalettePaging.range(page: page, itemCount: results.count, capacity: capacity)]),
                                        metrics: interaction.metrics, selectedID: interaction.selection(in: region),
                                        runningIDs: runningIDs, iconCache: iconCache, interaction: interaction, region: region, topInset: topInset, theme: theme)
                            .equatable()
                            .frame(width: geometry.size.width, height: geometry.size.height, alignment: .top)
                            .offset(x: CGFloat(page - pageIndex) * geometry.size.width + dragOffset)
                            .accessibilityHidden(page != pageIndex)
                    }
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height).contentShape(Rectangle()).clipped()
            .background(TrackpadPagingView(contextID: .init(presentation: interaction.presentationID,
                                                           module: interaction.moduleID + "." + region.rawValue, query: interaction.query,
                                                           contentRevision: scrollContentRevision),
                                          enabled: pageCount > 1 && (!interaction.isDragging || isScrolling)) { update in
                handleScroll(update, width: geometry.size.width)
            })
            .highPriorityGesture(DragGesture(minimumDistance: 8)
                .onChanged { value in
                    guard !isScrolling else { return }
                    guard abs(value.translation.width) > abs(value.translation.height) else { return }
                    interaction.beginDrag(in: region)
                    let atEdge = (pageIndex == 0 && value.translation.width > 0) || (pageIndex == pageCount - 1 && value.translation.width < 0)
                    dragOffset = value.translation.width * (atEdge ? 0.2 : 1)
                }
                .onEnded { value in
                    guard !isScrolling else { return }
                    withAnimation(.easeOut(duration: 0.2)) {
                        interaction.turnPage(PalettePaging.dragDirection(x: value.translation.width, y: value.translation.height), count: results.count, in: region)
                        dragOffset = 0
                    }
                    interaction.finishDrag()
                })
        }
        .onAppear { prepareAdjacentIcons() }
        .onChange(of: interaction.presentationID) { _ in resetScroll(); prepareAdjacentIcons() }
        .onChange(of: interaction.moduleID) { _ in resetScroll() }
        .onChange(of: interaction.query) { _ in resetScroll() }
        .onChange(of: results) { _ in resetScroll(); prepareAdjacentIcons() }
        .onChange(of: interaction.metrics) { _ in resetScroll(); prepareAdjacentIcons() }
        .onChange(of: pageIndex) { _ in resetScroll(); prepareAdjacentIcons() }
    }

    private func resetScroll() {
        scrollContentRevision = UUID()
        dragOffset = 0
        if isScrolling { isScrolling = false; interaction.finishDrag() }
    }

    private func handleScroll(_ update: PaletteScrollPaging.Update, width: CGFloat) {
        switch update {
        case .ignored: break
        case .tracking(let x):
            if !isScrolling {
                isScrolling = true
                interaction.gestureOpeningMode = nil
                interaction.beginDrag(in: region)
            }
            let atEdge = (pageIndex == 0 && x > 0) || (pageIndex == pageCount - 1 && x < 0)
            dragOffset = min(max(x, -width), width) * (atEdge ? 0.2 : 1)
        case .finished(let direction):
            guard isScrolling || direction != 0 else { return }
            interaction.gestureOpeningMode = nil
            withAnimation(.easeOut(duration: 0.2)) {
                interaction.turnPage(direction, count: results.count, in: region)
                dragOffset = 0
            }
            isScrolling = false
            interaction.finishDrag()
        }
    }

    private func prepareAdjacentIcons() {
        // Explicitly warm neighbors even when LazyVGrid keeps an offscreen page unmaterialized.
        for page in [pageIndex, pageIndex + 1, pageIndex - 1] where (0..<pageCount).contains(page) {
            for item in results[PalettePaging.range(page: page, itemCount: results.count, capacity: capacity)] {
                _ = iconCache.asset(for: item, size: interaction.metrics.iconSize)
            }
        }
    }
}

/// SwiftUI reuses the page's contents while only its translation changes.
private struct PalettePageGrid: View, Equatable {
    let items: [LauncherItem]
    let metrics: PaletteLayout.GridMetrics
    let selectedID: String?
    let runningIDs: Set<String>
    let iconCache: PaletteIconCache
    let interaction: PaletteInteraction
    let region: PaletteGridRegion
    let topInset: CGFloat
    let theme: PaletteTheme

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.items == rhs.items && lhs.metrics == rhs.metrics && lhs.selectedID == rhs.selectedID
            && lhs.region == rhs.region && lhs.topInset == rhs.topInset && lhs.theme == rhs.theme
            && lhs.runningIDs == rhs.runningIDs && lhs.iconCache === rhs.iconCache && lhs.interaction === rhs.interaction
    }

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.fixed(metrics.tileWidth), spacing: metrics.spacing), count: metrics.columns), spacing: metrics.spacing) {
            ForEach(items) { item in tile(item) }
        }.frame(width: metrics.gridWidth).padding(.top, topInset)
    }

    private func tile(_ item: LauncherItem) -> some View {
        let selected = selectedID == item.id
        let running = item.bundleIdentifier.map { runningIDs.contains($0) } ?? false
        return Button { interaction.open(item.id, in: region) } label: {
            VStack(spacing: 4) {
                PreparedPaletteIcon(asset: iconCache.asset(for: item, size: metrics.iconSize))
                    .frame(width: metrics.iconSize, height: metrics.iconSize)
                    .shadow(color: .black.opacity(0.12), radius: 3, y: 2)
                if metrics.showsAppNames {
                    Text(item.name).font(.system(size: 11, weight: selected ? .semibold : .regular))
                        .lineLimit(1).truncationMode(.tail).frame(maxWidth: .infinity)
                }
                RunningAppIndicator(running: running, theme: theme)
            }
            .padding(.horizontal, 4)
            .frame(width: metrics.tileWidth, height: metrics.tileHeight)
            .background(selected ? theme.color.opacity(0.15) : Color.clear, in: RoundedRectangle(cornerRadius: 13))
            .overlay(RoundedRectangle(cornerRadius: 13).strokeBorder(selected ? theme.color.opacity(0.35) : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onContinuousHover { phase in
            switch phase {
            case .active: interaction.hover(item.id, in: region)
            case .ended: if interaction.opensOnRelease && interaction.selection(in: region) == item.id { interaction.selectedID = nil }
            }
        }
        .help(item.name).accessibilityLabel(item.name).accessibilityValue(running ? "正在运行" : "未运行")
    }
}
