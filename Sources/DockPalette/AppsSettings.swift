import AppKit
import SwiftUI
import UniformTypeIdentifiers
import DockPaletteCore

/// The APP tab's list, managed like the Dock list: follow the scan or keep an independent list,
/// hide, add, remove and reorder. Nothing here writes to Launchpad or the app folders.
struct AppsSettings: View {
    @Environment(\.paletteTheme) private var theme
    @ObservedObject var store: ApplicationStore
    @State private var search = ""
    @State private var showsHidden = false
    @State private var draggingID: String?
    @State private var confirmFollow: PaletteAppsConfiguration.Source?
    @State private var confirmResync = false
    @State private var confirmRestore = false

    private enum Sync: Hashable { case follow(PaletteAppsConfiguration.Source), independent }
    private var apps: PaletteAppsConfiguration { store.configuration.apps }
    private var sync: Sync { apps.mode == .follow ? .follow(apps.source) : .independent }
    private var hiddenCount: Int { store.appsList.all.count - store.appsList.visible.count }
    private var reorderable: Bool { apps.mode == .independent && search.isEmpty }

    /// Positions come from the full list, so filtered rows keep their real numbers.
    private var rows: [(offset: Int, element: LauncherItem)] {
        Array(store.appsList.all.enumerated()).filter { row in
            (showsHidden || !store.isAppHidden(row.element))
                && (search.isEmpty || row.element.name.localizedCaseInsensitiveContains(search))
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("\(store.appsList.visible.count) 个应用" + (hiddenCount > 0 ? " · 已隐藏 \(hiddenCount) 个" : "")).font(.headline)
                    Text(summary).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if store.catalogLoading { ProgressView().controlSize(.small) }
                Text("实际来源：\(store.catalogSource)").font(.caption).foregroundStyle(.secondary)
            }
            HStack(spacing: 10) {
                Text("同步方式").foregroundStyle(.secondary)
                Picker("同步方式", selection: Binding(get: { sync }, set: choose)) {
                    Text("跟随 Launchpad + 应用目录").tag(Sync.follow(.launchpadAndFolders))
                    Text("跟随应用目录").tag(Sync.follow(.folders))
                    Text("独立维护").tag(Sync.independent)
                }.labelsHidden().pickerStyle(.segmented)
            }
            HStack {
                TextField("查找应用", text: $search).textFieldStyle(.roundedBorder)
                if apps.mode == .independent {
                    Button("重新同步…") { confirmResync = true }.disabled(store.catalogLoading)
                } else {
                    Button(store.catalogLoading ? "正在刷新…" : "刷新") { store.refreshCatalog(force: true) }
                        .disabled(store.catalogLoading)
                }
                Button { store.chooseAppsApplications() } label: { Label("添加应用…", systemImage: "plus") }
                Toggle("显示已隐藏", isOn: $showsHidden).toggleStyle(.checkbox)
            }
            if !store.appsList.new.isEmpty { newAppsBanner }
            if let previous = apps.previousItems, !previous.isEmpty {
                HStack {
                    Text("上次替换前的列表有 \(previous.count) 个应用。").font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Button("恢复之前的列表…") { confirmRestore = true }.controlSize(.small)
                }
            }
            ScrollView {
                LazyVStack(spacing: 1) {
                    ForEach(rows, id: \.element.id) { row in
                        appRow(row.element, index: row.offset)
                            .onDrag { reorderDragProvider(row.element.id, enabled: reorderable, dragging: $draggingID) }
                            .onDrop(of: [ReorderDropDelegate.type], delegate: ReorderDropDelegate(
                                targetID: row.element.id, draggingID: $draggingID, enabled: reorderable,
                                move: store.moveApp(_:to:)))
                    }
                }
            }
            .background(.background, in: RoundedRectangle(cornerRadius: 9))
            .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(.primary.opacity(0.08)))
            if store.appsList.all.isEmpty {
                Text(store.catalogLoading ? "正在读取应用…" : "还没有应用。点击“添加应用”，或改为跟随扫描结果。").foregroundStyle(.secondary)
            }
        }
        .padding(16)
        .alert("改为跟随扫描结果？", isPresented: Binding(get: { confirmFollow != nil }, set: { if !$0 { confirmFollow = nil } })) {
            Button("取消", role: .cancel) { confirmFollow = nil }
            Button("改为跟随") {
                if let source = confirmFollow { store.selectAppsSync(mode: .follow, source: source) }
                confirmFollow = nil
            }
        } message: {
            Text("APP 将按\(confirmFollow?.title ?? "")的扫描结果显示，新装、卸载自动更新。现在的独立列表会保存，可以恢复；隐藏的应用保持隐藏。")
        }
        .alert("重新同步 APP 列表？", isPresented: $confirmResync) {
            Button("取消", role: .cancel) {}
            Button("从 Launchpad + 应用目录") { store.resyncApps(source: .launchpadAndFolders) }
            Button("只用应用目录") { store.resyncApps(source: .folders) }
        } message: {
            Text("重新扫描后用结果替换现在的列表。原来的列表会保存，可以恢复；隐藏的应用保持隐藏。")
        }
        .alert("恢复之前的列表？", isPresented: $confirmRestore) {
            Button("取消", role: .cancel) {}
            Button("恢复") { store.restorePreviousApps() }
        } message: {
            Text("APP 将换回之前的 \(apps.previousItems?.count ?? 0) 个应用并改为独立维护。当前的独立列表会保存，可以再换回来。")
        }
    }

    private var summary: String {
        switch sync {
        case .follow(.launchpadAndFolders):
            return "按 Launchpad 的排列，再补入应用目录中的应用；新装、卸载自动更新。只能隐藏扫描到的应用，不能排序。"
        case .follow:
            return "按名称列出应用目录中的全部应用；新装、卸载自动更新。只能隐藏扫描到的应用，不能排序。"
        case .independent:
            return "列表由你维护：可以拖动或上下移动排序、移除；新装的应用在上方提示，不会自动加入。"
        }
    }

    private func choose(_ next: Sync) {
        switch next {
        case .follow(let source):
            if apps.mode == .independent { confirmFollow = source } else { store.selectAppsSync(mode: .follow, source: source) }
        case .independent:
            store.selectAppsSync(mode: .independent, source: apps.source)
        }
    }

    private var newAppsBanner: some View {
        let fresh = store.appsList.new
        let names = fresh.prefix(3).map(\.name).joined(separator: "、") + (fresh.count > 3 ? " 等" : "")
        return HStack {
            Image(systemName: "sparkles").foregroundStyle(theme.color)
            Text("发现 \(fresh.count) 个新安装的应用：\(names)").font(.caption).lineLimit(1).truncationMode(.tail)
            Spacer()
            Button("忽略") { store.ignoreNewApps() }.controlSize(.small)
            Button("全部加入") { store.acceptNewApps() }.controlSize(.small)
        }
        .padding(8).background(theme.color.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
    }

    private func appRow(_ item: LauncherItem, index: Int) -> some View {
        let hidden = store.isAppHidden(item)
        let removable = store.canRemoveApp(item)
        return HStack(spacing: 10) {
            if apps.mode == .independent {
                Image(systemName: "line.3.horizontal").font(.system(size: 10)).foregroundStyle(.tertiary)
            }
            Image(nsImage: store.icon(for: item)).resizable().frame(width: 30, height: 30).opacity(hidden ? 0.45 : 1)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(item.name).font(.system(size: 12, weight: .medium))
                    if hidden { badge("已隐藏") }
                    if apps.mode == .follow && removable { badge("手动添加") }
                }
                Text(store.isMissing(item) ? "应用已移动或不再存在" : item.path)
                    .font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            }.opacity(hidden ? 0.6 : 1)
            Spacer(minLength: 6)
            if apps.mode == .independent {
                Button { store.moveApp(item.id, offset: -1) } label: { Image(systemName: "chevron.up") }
                    .disabled(!reorderable || index == 0).help("向前移动")
                Button { store.moveApp(item.id, offset: 1) } label: { Image(systemName: "chevron.down") }
                    .disabled(!reorderable || index == store.appsList.all.count - 1).help("向后移动")
            }
            Toggle("显示", isOn: Binding(get: { !hidden }, set: { store.setAppHidden(item, hidden: !$0) }))
                .toggleStyle(.switch).controlSize(.mini).labelsHidden()
                .help(hidden ? "在 APP 标签中显示" : "不在 APP 标签中显示；全局搜索仍能找到")
                .accessibilityLabel("在 APP 中显示 \(item.name)")
            Button { store.removeApp(item.id) } label: { Image(systemName: "minus.circle") }
                .disabled(!removable)
                .help(apps.mode == .follow ? "跟随时只能移除手动添加的应用；扫描到的应用请关掉显示" : "从 APP 列表移除，不卸载应用")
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

/// Drag-to-reorder for the settings lists. Items travel only inside this process.
struct ReorderDropDelegate: DropDelegate {
    static let type = UTType(exportedAs: "local.jacky.DockPalette.item")
    let targetID: String
    @Binding var draggingID: String?
    let enabled: Bool
    let move: (String, String) -> Void

    func validateDrop(info: DropInfo) -> Bool { enabled && draggingID != nil }
    func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: .move) }
    func performDrop(info: DropInfo) -> Bool {
        guard enabled, let id = draggingID else { return false }
        move(id, targetID)
        draggingID = nil
        return true
    }
}

func reorderDragProvider(_ id: String, enabled: Bool, dragging: Binding<String?>) -> NSItemProvider {
    guard enabled else { return NSItemProvider() }
    dragging.wrappedValue = id
    let provider = NSItemProvider()
    provider.registerDataRepresentation(forTypeIdentifier: ReorderDropDelegate.type.identifier, visibility: .ownProcess) { completion in
        completion(Data(id.utf8), nil)
        return nil
    }
    return provider
}
