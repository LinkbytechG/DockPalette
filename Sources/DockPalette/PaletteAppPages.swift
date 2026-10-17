import AppKit
import SwiftUI
import DockPaletteCore

/// Keep the continuous page position separate from the committed page and the cached grid contents.
struct PaletteAppPages: View {
    @Environment(\.paletteTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.paletteTabSwitching) private var tabSwitching
    @ObservedObject var interaction: PaletteInteraction
    let iconCache: PaletteIconCache
    let runningIDs: Set<String>
    let catalogLoading: Bool
    var region: PaletteGridRegion = .primary
    var topInset: CGFloat = 12
    @State private var motion = PalettePageMotion()
    @State private var isScrolling = false
    @State private var mouseAxis: Bool?
    @State private var mouseVelocity = PaletteDragVelocity()
    @State private var scrollContentRevision = UUID()
    private var results: [LauncherItem] { interaction.items(in: region) }
    private var capacity: Int { interaction.capacity(in: region) }
    private var pageCount: Int { PalettePaging.pageCount(itemCount: results.count, capacity: capacity) }
    private var pageIndex: Int { min(interaction.page(in: region), pageCount - 1) }
    private var now: Double { Date.timeIntervalSinceReferenceDate }

    var body: some View {
        GeometryReader { geometry in
            Group {
                if results.isEmpty {
                    VStack(spacing: 10) {
                        if interaction.moduleID == PaletteModules.apps && catalogLoading { ProgressView() }
                        Image(systemName: interaction.query.isEmpty ? "square.grid.3x3" : "magnifyingglass")
                            .font(.system(size: 28)).foregroundStyle(.secondary)
                        Text(!interaction.query.isEmpty ? "没有匹配的应用" : catalogLoading && interaction.moduleID == PaletteModules.apps ? "正在读取应用…" : region == .running ? "当前没有运行中的 Dock 应用" : interaction.showsOnlyRunning ? "当前没有运行中的应用" : "这里还没有应用")
                            .foregroundStyle(.secondary)
                    }.frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    PaletteMovingPageStrip(motion: motion, onFrame: finishFrame,
                                           strip: pageStrip(size: geometry.size))
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height).contentShape(Rectangle()).clipped()
            .background(TrackpadPagingView(contextID: .init(presentation: interaction.presentationID,
                                                           module: interaction.moduleID + "." + region.rawValue, query: interaction.query,
                                                           contentRevision: scrollContentRevision),
                                          enabled: pageCount > 1 && (!interaction.isDragging || interaction.activeRegion == region),
                                          tabSwitching: tabSwitching) { update in
                handleScroll(update, width: geometry.size.width)
            })
            .highPriorityGesture(DragGesture(minimumDistance: 8)
                .onChanged { value in
                    guard !isScrolling, !interaction.isDragging || interaction.activeRegion == region else { return }
                    if mouseAxis == nil {
                        if abs(value.translation.width) > abs(value.translation.height) * 1.2 { mouseAxis = true }
                        else if abs(value.translation.height) > abs(value.translation.width) * 1.2 { mouseAxis = false }
                    }
                    guard mouseAxis == true else { return }
                    if !motion.isDragging {
                        beginMotion()
                        mouseVelocity = PaletteDragVelocity()
                    }
                    mouseVelocity.add(position: value.translation.width, at: value.time.timeIntervalSinceReferenceDate)
                    motion.drag(translation: value.translation.width, width: geometry.size.width, pageCount: pageCount)
                }
                .onEnded { value in
                    defer { mouseAxis = nil }
                    guard !isScrolling, mouseAxis == true, motion.isDragging else { return }
                    let time = value.time.timeIntervalSinceReferenceDate
                    mouseVelocity.add(position: value.translation.width, at: time)
                    motion.drag(translation: value.translation.width, width: geometry.size.width, pageCount: pageCount)
                    settle(velocity: mouseVelocity.velocity(at: time), width: geometry.size.width)
                })
            .onChange(of: geometry.size) { _ in resetMotion() }
        }
        .onAppear { resetMotion(); prepareAdjacentIcons() }
        .onDisappear { resetMotion() }
        .onChange(of: interaction.presentationID) { _ in resetMotion(); prepareAdjacentIcons() }
        .onChange(of: interaction.moduleID) { _ in resetMotion() }
        .onChange(of: interaction.query) { _ in resetMotion() }
        .onChange(of: results) { _ in resetMotion(); prepareAdjacentIcons() }
        .onChange(of: interaction.metrics) { _ in resetMotion(); prepareAdjacentIcons() }
        .onChange(of: pageIndex) { page in
            // A gesture commits only after settling. Keyboard/buttons may retarget an in-flight spring.
            if motion.targetPage != page {
                scrollContentRevision = UUID()
                isScrolling = false
                mouseAxis = nil
                motion.move(to: page, at: now, pageCount: pageCount)
                if reduceMotion { motion.reset(page: page) }
            }
            prepareAdjacentIcons()
        }
    }

    private func pageStrip(size: CGSize) -> PalettePageStrip {
        PalettePageStrip(items: results, pages: motion.residentPages(pageCount: pageCount), capacity: capacity, pageIndex: pageIndex,
                         size: size, metrics: interaction.metrics, selectedID: interaction.selection(in: region),
                         runningIDs: runningIDs, iconCache: iconCache, interaction: interaction,
                         region: region, topInset: topInset, theme: theme)
    }

    private func beginMotion() {
        interaction.gestureOpeningMode = nil
        interaction.beginDrag(in: region)
        motion.beginDrag(at: now, pageCount: pageCount)
    }

    private func resetMotion() {
        if motion.isActive && interaction.isDragging && interaction.activeRegion == region { interaction.finishDrag() }
        motion.reset(page: pageIndex)
        isScrolling = false
        mouseAxis = nil
        mouseVelocity = PaletteDragVelocity()
        scrollContentRevision = UUID()
    }

    private func settle(velocity: Double, width: CGFloat, cancelled: Bool = false) {
        motion.release(velocity: velocity, width: width, pageCount: pageCount, at: now, cancelled: cancelled)
        isScrolling = false
        if reduceMotion {
            motion.reset(page: motion.targetPage)
            commitMotion()
        }
    }

    private func finishFrame(at time: Double) {
        // A failed completion check must not write @State and invalidate the entire pager each frame.
        var completed = motion
        if completed.finishIfSettled(at: time) {
            motion = completed
            commitMotion()
        }
    }

    private func commitMotion() {
        if motion.targetPage != pageIndex {
            interaction.turnPage(motion.targetPage - pageIndex, count: results.count, in: region)
        }
        if interaction.isDragging && interaction.activeRegion == region { interaction.finishDrag(suppression: 0.04) }
    }

    private func handleScroll(_ update: PaletteScrollPaging.Update, width: CGFloat) {
        switch update {
        case .ignored: break
        case .tracking(let x):
            if !isScrolling {
                isScrolling = true
                beginMotion()
            }
            motion.drag(translation: x, width: width, pageCount: pageCount)
        case .finished(let release):
            guard isScrolling else { return }
            if !release.cancelled { motion.drag(translation: release.translation, width: width, pageCount: pageCount) }
            settle(velocity: release.velocity, width: width, cancelled: release.cancelled)
        }
    }

    private func prepareAdjacentIcons(around target: Int? = nil) {
        let center = target ?? pageIndex
        for page in [center, center + 1, center - 1] where (0..<pageCount).contains(page) {
            for item in results[PalettePaging.range(page: page, itemCount: results.count, capacity: capacity)] {
                _ = iconCache.asset(for: item, size: interaction.metrics.iconSize)
            }
        }
    }
}

/// Prepare/equate outside the frame clock. Each frame translates one unchanged subtree;
/// app-array slicing, page layout and icon requests only run when its inputs actually change.
struct PaletteMovingPageStrip: View {
    let motion: PalettePageMotion
    let onFrame: (Double) -> Void
    let strip: PalettePageStrip

    var body: some View {
        let prepared = strip.equatable()
        PaletteMotionTimeline(motion: motion, onFrame: onFrame) { position in
            if motion.needsSlidingWindow {
                slidingStrip(at: position).equatable().offset(x: -position * strip.size.width)
            } else {
                prepared.offset(x: -position * strip.size.width)
            }
        }
    }

    private func slidingStrip(at position: Double) -> PalettePageStrip {
        var copy = strip
        copy.pages = PalettePageMotion.visiblePages(position: position,
                                                    pageCount: PalettePaging.pageCount(itemCount: strip.items.count, capacity: strip.capacity))
        return copy
    }
}

/// The full strip stays unchanged throughout ordinary drag/settle frames. Only its parent offset moves.
struct PalettePageStrip: View, Equatable {
    let items: [LauncherItem]
    var pages: ClosedRange<Int>
    let capacity: Int
    let pageIndex: Int
    let size: CGSize
    let metrics: PaletteLayout.GridMetrics
    let selectedID: String?
    let runningIDs: Set<String>
    let iconCache: PaletteIconCache
    let interaction: PaletteInteraction
    let region: PaletteGridRegion
    let topInset: CGFloat
    let theme: PaletteTheme

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.pages == rhs.pages && lhs.capacity == rhs.capacity && lhs.pageIndex == rhs.pageIndex
            && lhs.size == rhs.size && lhs.metrics == rhs.metrics && lhs.selectedID == rhs.selectedID
            && lhs.region == rhs.region && lhs.topInset == rhs.topInset && lhs.theme == rhs.theme
            && lhs.runningIDs == rhs.runningIDs && lhs.iconCache === rhs.iconCache
            && lhs.interaction === rhs.interaction && lhs.items == rhs.items
    }

    var body: some View {
        ZStack {
            ForEach(pages, id: \.self) { page in
                PalettePageGrid(items: Array(items[PalettePaging.range(page: page, itemCount: items.count, capacity: capacity)]),
                                metrics: metrics, selectedID: selectedID, runningIDs: runningIDs,
                                iconCache: iconCache, interaction: interaction, region: region,
                                topInset: topInset, theme: theme)
                    .equatable()
                    .frame(width: size.width, height: size.height, alignment: .top)
                    .offset(x: Double(page) * size.width)
                    .accessibilityHidden(page != pageIndex)
            }
        }.frame(width: size.width, height: size.height)
    }
}

/// SwiftUI reuses the page's contents while only its translation changes.
struct PalettePageGrid: View, Equatable {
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
        // The pager already limits us to three pages. Build each bounded page in full so its
        // cells are not created/discarded by lazy visibility checks while the page moves.
        VStack(spacing: metrics.spacing) {
            ForEach(0..<metrics.rowCount(itemCount: items.count), id: \.self) { row in
                HStack(spacing: metrics.spacing) {
                    ForEach(items[(row * metrics.columns)..<min(items.count, (row + 1) * metrics.columns)]) { item in
                        PaletteAppTile(item: item, metrics: metrics, selected: selectedID == item.id,
                                       running: item.bundleIdentifier.map { runningIDs.contains($0) } ?? false,
                                       iconCache: iconCache, interaction: interaction, region: region, theme: theme)
                            .equatable()
                    }
                }.frame(width: metrics.gridWidth, alignment: .leading)
            }
        }.frame(width: metrics.gridWidth).padding(.top, topInset)
    }
}

/// Hover changes only the old and new highlighted cells; the other icon subtrees stay intact.
private struct PaletteAppTile: View, Equatable {
    let item: LauncherItem
    let metrics: PaletteLayout.GridMetrics
    let selected: Bool
    let running: Bool
    let iconCache: PaletteIconCache
    let interaction: PaletteInteraction
    let region: PaletteGridRegion
    let theme: PaletteTheme

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.item == rhs.item && lhs.metrics == rhs.metrics && lhs.selected == rhs.selected && lhs.running == rhs.running
            && lhs.iconCache === rhs.iconCache && lhs.interaction === rhs.interaction && lhs.region == rhs.region && lhs.theme == rhs.theme
    }

    var body: some View {
        Button { interaction.open(item.id, in: region) } label: {
            PaletteTileContent(name: item.name, running: running, metrics: metrics, selected: selected) {
                PreparedPaletteIcon(asset: iconCache.asset(for: item, size: metrics.iconSize))
            }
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
