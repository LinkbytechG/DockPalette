import AppKit
import SwiftUI
import DockPaletteCore

/// Tab order, visibility, added app-group tabs, search scope, wheel switching and tab colors.
struct TabsSettings: View {
    @Environment(\.paletteTheme) private var theme
    @ObservedObject var store: ApplicationStore
    @State private var editing: EditorTarget?
    @State private var confirmDelete: PaletteModule?

    struct EditorTarget: Identifiable {
        let moduleID: String?
        var id: String { moduleID ?? "new" }
    }

    private var configuration: PaletteConfiguration { store.configuration }

    private var tabSwitchingSummary: String {
        let switching = configuration.tabSwitching
        let common = "仅在面板内生效，方向和系统滚动方向一致（像滚动列表：内容往上走选下一个标签），首尾循环；一次连续滚动只切换一次。"
        if switching.scrollWithoutModifiers {
            return "直接上下滚动即可切换标签，左右滑动和拖动仍用来翻页。" + common
        }
        if switching.scrollModifiers.isEmpty { return "至少选择一个组合键或“无需按键”，滚轮切换才会生效。" }
        return "默认 Control＋滚轮。" + common + "Tab 仍选择图标，Control＋Tab 切换标签。"
    }

    var body: some View {
        Form {
            Section {
                ForEach(Array(configuration.allModules.enumerated()), id: \.element.id) { index, module in
                    orderRow(module, index: index)
                }
                HStack {
                    Button { editing = EditorTarget(moduleID: nil) } label: { Label("新增标签…", systemImage: "plus") }
                    Spacer()
                }
                Text("右侧标签按此顺序从上到下排列，每次呼出打开第一个显示的标签。关掉“显示”的标签不出现在面板里，也不占 ⌘ 数字快捷键和切换；全局搜索仍会找到其中的应用。最多同时显示 \(PaletteModules.maxVisible) 个，至少保留 1 个。")
                    .font(.caption).foregroundStyle(.secondary)
            } header: { Text("标签顺序") }
            Section {
                HStack {
                    Text("搜索范围")
                    Spacer()
                    Picker("搜索范围", selection: Binding(get: { configuration.searchScope }, set: store.setSearchScope)) {
                        ForEach(PaletteSearchScope.allCases, id: \.self) { scope in
                            Text(scope.title).tag(scope)
                        }
                    }.labelsHidden().pickerStyle(.segmented).frame(width: 270)
                }
                Text(configuration.searchScope.summary).font(.caption).foregroundStyle(.secondary)
            } header: { Text("搜索") }
            Section {
                Toggle("滚动鼠标切换侧边标签", isOn: Binding(
                    get: { configuration.tabSwitching.scrollEnabled },
                    set: { value in store.updateTabSwitching { $0.scrollEnabled = value } }))
                HStack(spacing: 8) {
                    Text("组合").foregroundStyle(.secondary)
                    Toggle("无需按键", isOn: Binding(
                        get: { configuration.tabSwitching.scrollWithoutModifiers },
                        set: { enabled in store.updateTabSwitching {
                            $0.scrollWithoutModifiers = enabled
                            if enabled { $0.scrollModifiers.removeAll() }
                        } }))
                        .toggleStyle(.button).controlSize(.small)
                        .accessibilityLabel("标签滚轮无需按键")
                    ForEach(GestureModifier.allCases, id: \.self) { modifier in
                        Toggle(modifier.rawValue, isOn: Binding(
                            get: { configuration.tabSwitching.scrollModifiers.contains(modifier) },
                            set: { enabled in store.updateTabSwitching {
                                if enabled { $0.scrollModifiers.insert(modifier); $0.scrollWithoutModifiers = false }
                                else { $0.scrollModifiers.remove(modifier) }
                            } }))
                            .toggleStyle(.button).controlSize(.small)
                            .accessibilityLabel("标签滚轮组合键 \(modifier.rawValue)")
                    }
                    Text("＋ 滚轮").foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                }.disabled(!configuration.tabSwitching.scrollEnabled)
                Text(tabSwitchingSummary).font(.caption).foregroundStyle(.secondary)
            } header: { Text("标签切换") }
            Section {
                ForEach(configuration.allModules) { module in
                    TabAppearanceSettings(store: store, module: module)
                }
                Text("点击色块选择颜色，预览和面板立即更新。每个标签可分别设置选中与未选中的底色、文字颜色。恢复默认后随系统深浅色外观显示。")
                    .font(.caption).foregroundStyle(.secondary)
            } header: { Text("标签颜色") }
        }
        .formStyle(.grouped)
        .sheet(item: $editing) { target in
            CustomTabEditor(store: store, moduleID: target.moduleID) { editing = nil }
        }
        .alert("删除标签“\(confirmDelete?.title ?? "")”？", isPresented: Binding(get: { confirmDelete != nil }, set: { if !$0 { confirmDelete = nil } })) {
            Button("取消", role: .cancel) { confirmDelete = nil }
            Button("删除", role: .destructive) {
                if let module = confirmDelete { store.removeCustomModule(module.id) }
                confirmDelete = nil
            }
        } message: {
            Text("只删除这个标签和它的应用列表、颜色设置，不卸载任何应用。")
        }
    }

    private func orderRow(_ module: PaletteModule, index: Int) -> some View {
        let visible = configuration.isModuleVisible(module.id)
        let count = configuration.allModules.count
        // Row-specific items sit after the summary so the arrows and the switch line up in every row.
        return HStack {
            Text(module.title).font(.headline).frame(width: 72, alignment: .leading)
            Text(module.summary).lineLimit(1)
            if module.id == configuration.modules.first?.id { Text("默认打开").font(.caption).foregroundStyle(theme.color) }
            if !module.isBuiltIn {
                Button { editing = EditorTarget(moduleID: module.id) } label: { Label("编辑", systemImage: "pencil") }
                    .buttonStyle(.borderedProminent).tint(theme.color).controlSize(.small)
                    .help("修改名称和应用").accessibilityLabel("编辑 \(module.title) 标签")
                Button(role: .destructive) { confirmDelete = module } label: { Label("删除", systemImage: "trash") }
                    .buttonStyle(.bordered).controlSize(.small)
                    .help("删除这个标签，不卸载应用").accessibilityLabel("删除 \(module.title) 标签")
            }
            Spacer()
            Button { store.moveModule(module.id, offset: -1) } label: { Image(systemName: "arrow.up") }
                .buttonStyle(.borderless).disabled(index == 0).accessibilityLabel("上移 \(module.title) 标签")
            Button { store.moveModule(module.id, offset: 1) } label: { Image(systemName: "arrow.down") }
                .buttonStyle(.borderless).disabled(index == count - 1).accessibilityLabel("下移 \(module.title) 标签")
            // A labelled toggle in a grouped form stretches across the row; keep the switch at its own width.
            Text("显示").font(.caption).foregroundStyle(.secondary)
            Toggle("显示", isOn: Binding(get: { visible }, set: { store.setModule(module.id, visible: $0) }))
                .toggleStyle(.switch).controlSize(.small).labelsHidden().fixedSize()
                .disabled(visible ? configuration.modules.count <= 1 : configuration.modules.count >= PaletteModules.maxVisible)
                .help(visible ? "从面板侧栏隐藏；全局搜索仍会找到其中的应用" : "在面板侧栏显示")
                .accessibilityLabel("显示 \(module.title) 标签")
        }
        .foregroundStyle(visible ? .primary : .secondary)
    }
}

/// Creates or edits an app-group tab: a name that fits the rail and its own ordered apps.
struct CustomTabEditor: View {
    @Environment(\.paletteTheme) private var theme
    @ObservedObject var store: ApplicationStore
    let moduleID: String?
    let done: () -> Void
    @State private var title: String
    @State private var items: [LauncherItem]
    @State private var choosing = false

    init(store: ApplicationStore, moduleID: String?, done: @escaping () -> Void) {
        self.store = store; self.moduleID = moduleID; self.done = done
        let existing = store.configuration.customModules.first { $0.id == moduleID }
        _title = State(initialValue: existing?.title ?? "")
        _items = State(initialValue: existing?.items ?? [])
    }

    private var titleValid: Bool { PaletteCustomModule.normalizedTitle(title) != nil }
    private var width: Int { PaletteCustomModule.titleWidth(title.trimmingCharacters(in: .whitespacesAndNewlines)) }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(moduleID == nil ? "新增标签" : "编辑标签").font(.title2.weight(.semibold))
            HStack(spacing: 10) {
                Text("名称").foregroundStyle(.secondary).frame(width: 40, alignment: .leading)
                TextField("例如：常用工具", text: $title).textFieldStyle(.roundedBorder).frame(width: 220)
                Text("\(width) / \(PaletteCustomModule.maxTitleWidth)").font(.caption.monospacedDigit())
                    .foregroundStyle(width > PaletteCustomModule.maxTitleWidth ? Color.orange : Color.secondary)
            }
            Text("侧栏是竖排文字，名称最多 4 个汉字或 8 个字母（一个汉字算 2）。")
                .font(.caption).foregroundStyle(titleValid || title.isEmpty ? Color.secondary : Color.orange)
            HStack(spacing: 10) {
                Text("类型").foregroundStyle(.secondary).frame(width: 40, alignment: .leading)
                Text("应用组")
                Text("随记、查词以后再加入").font(.caption).foregroundStyle(.secondary)
            }
            HStack {
                Text("应用 · \(items.count) 个").foregroundStyle(.secondary)
                Spacer()
                Button("从全部应用中选择…") { choosing = true }
                Button("从访达添加…") { items = LauncherItem.unique(items + store.pickApplications()) }
            }
            ScrollView {
                LazyVStack(spacing: 1) {
                    ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                        HStack(spacing: 10) {
                            Image(nsImage: store.icon(for: item)).resizable().frame(width: 24, height: 24)
                            Text(item.name).font(.system(size: 12))
                            Spacer()
                            Button { move(index, by: -1) } label: { Image(systemName: "chevron.up") }.disabled(index == 0)
                            Button { move(index, by: 1) } label: { Image(systemName: "chevron.down") }.disabled(index == items.count - 1)
                            Button { items.remove(at: index) } label: { Image(systemName: "minus.circle") }
                                .accessibilityLabel("移除 \(item.name)")
                        }
                        .buttonStyle(.borderless)
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .background(index.isMultiple(of: 2) ? Color.primary.opacity(0.018) : Color.clear)
                    }
                }
            }
            .frame(height: 220)
            .background(.background, in: RoundedRectangle(cornerRadius: 9))
            .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(.primary.opacity(0.08)))
            .overlay { if items.isEmpty { Text("还没有应用。可以先创建，之后再添加。").font(.caption).foregroundStyle(.secondary) } }
            HStack {
                Button("取消", action: done)
                Spacer()
                Button(moduleID == nil ? "创建" : "保存", action: save)
                    .buttonStyle(.borderedProminent).tint(theme.color).disabled(!titleValid)
            }
        }
        .padding(24).frame(width: 540)
        .sheet(isPresented: $choosing) {
            AppChooser(store: store, existing: Set(items.map(\.id))) { picked in
                items = LauncherItem.unique(items + picked)
                choosing = false
            } cancel: { choosing = false }
        }
    }

    private func move(_ index: Int, by offset: Int) {
        guard items.indices.contains(index + offset) else { return }
        items.swapAt(index, index + offset)
    }

    private func save() {
        let saved = moduleID.map { store.updateCustomModule($0, title: title, items: items) }
            ?? store.addCustomModule(title: title, items: items)
        if saved { done() }
    }
}

/// Checks apps from everything DockPalette knows: the scan, the APP list and the Dock list.
struct AppChooser: View {
    @ObservedObject var store: ApplicationStore
    let existing: Set<String>
    let done: ([LauncherItem]) -> Void
    let cancel: () -> Void
    @State private var search = ""
    @State private var picked: [String] = []

    private var candidates: [LauncherItem] {
        let all = LauncherItem.unique(store.catalogItems + store.appsList.all + store.dockList.all)
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        return search.isEmpty ? all : all.filter { $0.name.localizedCaseInsensitiveContains(search) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("从全部应用中选择").font(.title3.weight(.semibold))
            TextField("查找应用", text: $search).textFieldStyle(.roundedBorder)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 1) {
                    ForEach(candidates) { item in
                        let already = existing.contains(item.id)
                        Toggle(isOn: Binding(get: { already || picked.contains(item.id) }, set: { on in
                            if on { picked.append(item.id) } else { picked.removeAll { $0 == item.id } }
                        })) {
                            HStack(spacing: 8) {
                                Image(nsImage: store.icon(for: item)).resizable().frame(width: 22, height: 22)
                                Text(item.name).font(.system(size: 12))
                                if already { Text("已在标签中").font(.caption).foregroundStyle(.secondary) }
                            }
                        }
                        .toggleStyle(.checkbox).disabled(already)
                        .padding(.horizontal, 10).padding(.vertical, 4)
                    }
                }
            }
            .background(.background, in: RoundedRectangle(cornerRadius: 9))
            .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(.primary.opacity(0.08)))
            HStack {
                Button("取消", action: cancel)
                Spacer()
                Button("加入 \(picked.count) 个") {
                    let all = LauncherItem.unique(store.catalogItems + store.appsList.all + store.dockList.all)
                    done(picked.compactMap { id in all.first { $0.id == id } })
                }
                .buttonStyle(.borderedProminent).disabled(picked.isEmpty)
            }
        }
        .padding(20).frame(width: 460, height: 540)
    }
}
