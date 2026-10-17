import AppKit
import SwiftUI
import DockPaletteCore

/// The DOCK tab's fixed list, managed like the APP list: follow the Dock or keep an independent list,
/// hide, add, remove and reorder. Reading the Dock is read-only; nothing here changes the system Dock.
struct DockSettings: View {
    @Environment(\.paletteTheme) private var theme
    @ObservedObject var store: ApplicationStore
    @State private var search = ""
    @State private var showsHidden = false
    @State private var draggingID: String?
    @State private var confirmFollow = false
    @State private var confirmResync = false
    @State private var confirmRestore = false

    private var follows: Bool { store.configuration.followsDock }
    private var hiddenCount: Int { store.dockList.all.count - store.dockList.visible.count }
    private var reorderable: Bool { !follows && search.isEmpty }

    /// Positions come from the full list, so filtered rows keep their real numbers.
    private var rows: [(offset: Int, element: LauncherItem)] {
        Array(store.dockList.all.enumerated()).filter { row in
            (showsHidden || !store.isDockItemHidden(row.element))
                && (search.isEmpty || row.element.name.localizedCaseInsensitiveContains(search))
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("\(store.dockList.visible.count) 个应用" + (hiddenCount > 0 ? " · 已隐藏 \(hiddenCount) 个" : "")
                         + " · 每行 \(store.configuration.columnCount) 个").font(.headline)
                    Text(follows
                         ? "按 Dock 固定的应用及顺序显示，Dock 变化时自动更新。可以隐藏、添加应用，不能排序。"
                         : "列表由你维护：可以拖动或上下移动排序、移除；新增应用追加到末尾。")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
            }
            HStack(spacing: 10) {
                Text("同步方式").foregroundStyle(.secondary)
                Picker("同步方式", selection: Binding(get: { follows }, set: { follow in
                    if follow { confirmFollow = true } else { store.setFollowsDock(false) }
                })) {
                    Text("跟随 Dock").tag(true)
                    Text("独立维护").tag(false)
                }.labelsHidden().pickerStyle(.segmented).fixedSize()
                Spacer()
                Text("面板显示").foregroundStyle(.secondary)
                Toggle("固定应用", isOn: regionBinding(.primary)).toggleStyle(.switch).controlSize(.small).fixedSize()
                    .disabled(store.configuration.dockShowsFixed && !store.configuration.dockShowsRunning)
                    .help("在 DOCK 标签中显示固定应用区域")
                Toggle("运行中", isOn: regionBinding(.running)).toggleStyle(.switch).controlSize(.small).fixedSize()
                    .disabled(store.configuration.dockShowsRunning && !store.configuration.dockShowsFixed)
                    .help("在 DOCK 标签中显示运行中的应用区域")
            }
            HStack {
                TextField("查找应用", text: $search).textFieldStyle(.roundedBorder)
                if follows {
                    Button("立即同步") { store.syncDockNow() }
                } else {
                    Button("从 Dock 重新同步…") { confirmResync = true }
                }
                Button { store.chooseApplications() } label: { Label("添加应用…", systemImage: "plus") }
                Toggle("显示已隐藏", isOn: $showsHidden).toggleStyle(.checkbox)
            }
            if let previous = store.previousItems, !previous.isEmpty {
                HStack {
                    Text("最近一次从 Dock 同步替换了原来的 \(previous.count) 个应用。").font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Button("恢复之前的列表…") { confirmRestore = true }.controlSize(.small)
                }
            }
            ScrollView {
                LazyVStack(spacing: 1) {
                    ForEach(rows, id: \.element.id) { row in
                        itemRow(row.element, index: row.offset)
                            .onDrag { reorderDragProvider(row.element.id, enabled: reorderable, dragging: $draggingID) }
                            .onDrop(of: [ReorderDropDelegate.type], delegate: ReorderDropDelegate(
                                targetID: row.element.id, draggingID: $draggingID, enabled: reorderable, move: store.move(_:to:)))
                    }
                }
            }
            .background(.background, in: RoundedRectangle(cornerRadius: 9))
            .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(.primary.opacity(0.08)))
            if store.dockList.all.isEmpty {
                Text("还没有应用。点击“添加应用”，或改为跟随 Dock。").foregroundStyle(.secondary)
            }
            Text("面板的 DOCK 标签上方显示这个列表，下方显示未固定的运行应用（现在 \(store.unfixedRunningItems.count) 个），重复项只留在上方；隐藏的应用运行时显示在下方，全局搜索仍能找到。“面板显示”可以关掉其中一个区域（至少保留一个），剩下的区域占满整个面板；只显示运行中时，固定的应用正在运行也会列出。行数在“面板布局”中设置。")
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding(16)
        .alert("改为跟随 Dock？", isPresented: $confirmFollow) {
            Button("取消", role: .cancel) {}
            Button("改为跟随") { store.setFollowsDock(true) }
        } message: {
            Text("面板将使用 Dock 的固定应用及顺序，并自动跟随变化。现在的列表会保存，可以恢复；隐藏的应用保持隐藏。跟随时可以隐藏和添加，不能排序。原生 Dock 不会被修改。")
        }
        .alert("从 Dock 重新同步？", isPresented: $confirmResync) {
            Button("取消", role: .cancel) {}
            Button("重新同步") { store.reimportDock() }
        } message: {
            Text("列表的应用和顺序将替换为 Dock 当前固定的应用。原来的列表会保存，可以恢复；隐藏的应用保持隐藏。原生 Dock 不会被修改。")
        }
        .alert("恢复之前的列表？", isPresented: $confirmRestore) {
            Button("取消", role: .cancel) {}
            Button("恢复") { store.restorePreviousItems() }
        } message: {
            Text("列表将换回最近一次同步前的 \(store.previousItems?.count ?? 0) 个应用，并改为独立维护。当前列表会保存，可以再换回来。")
        }
    }

    private func regionBinding(_ region: PaletteGridRegion) -> Binding<Bool> {
        Binding(get: { store.configuration.showsDockRegion(region) }, set: { store.setDockRegion(region, visible: $0) })
    }

    private func itemRow(_ item: LauncherItem, index: Int) -> some View {
        let hidden = store.isDockItemHidden(item)
        let removable = store.canRemoveDockItem(item)
        return HStack(spacing: 10) {
            if !follows {
                Image(systemName: "line.3.horizontal").font(.system(size: 10)).foregroundStyle(.tertiary)
            }
            Text(String(format: "%02d", index + 1)).font(.system(size: 11, design: .monospaced))
                .foregroundStyle(.secondary).frame(width: 22)
            Image(nsImage: store.icon(for: item)).resizable().frame(width: 30, height: 30).opacity(hidden ? 0.45 : 1)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(item.name).font(.system(size: 12, weight: .medium))
                    if hidden { badge("已隐藏") }
                    if follows && removable { badge("手动添加") }
                }
                Text(store.isMissing(item) ? "应用已移动或不再存在" : item.path)
                    .font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            }.opacity(hidden ? 0.6 : 1)
            Spacer(minLength: 6)
            if !follows {
                Button { store.move(item.id, offset: -1) } label: { Image(systemName: "chevron.up") }
                    .disabled(!reorderable || index == 0).help("向前移动")
                Button { store.move(item.id, offset: 1) } label: { Image(systemName: "chevron.down") }
                    .disabled(!reorderable || index == store.dockList.all.count - 1).help("向后移动")
            }
            Toggle("显示", isOn: Binding(get: { !hidden }, set: { store.setDockItemHidden(item, hidden: !$0) }))
                .toggleStyle(.switch).controlSize(.mini).labelsHidden()
                .help(hidden ? "在 DOCK 标签中显示" : "不在 DOCK 标签中显示；全局搜索仍能找到")
                .accessibilityLabel("在 DOCK 中显示 \(item.name)")
            Button { store.remove(item.id) } label: { Image(systemName: "minus.circle") }
                .disabled(!removable)
                .help(follows ? "跟随时只能移除手动添加的应用；Dock 中固定的应用请关掉显示" : "从面板移除，不卸载应用")
                .accessibilityLabel("移除 \(item.name)")
        }
        .buttonStyle(.borderless)
        .padding(.horizontal, 12).padding(.vertical, 7)
        .background(index.isMultiple(of: 2) ? Color.primary.opacity(0.018) : Color.clear)
        .contentShape(Rectangle())
    }

    private func badge(_ text: String) -> some View {
        Text(text).font(.system(size: 9)).foregroundStyle(.secondary)
            .padding(.horizontal, 5).padding(.vertical, 1)
            .background(.primary.opacity(0.06), in: Capsule())
    }
}
