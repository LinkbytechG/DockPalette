import AppKit
import ApplicationServices
import SwiftUI
import UniformTypeIdentifiers
import DockPaletteCore

struct SettingsView: View {
    @ObservedObject var store: ApplicationStore
    let preview: () -> Void
    @State private var search = ""
    @State private var draggingID: String?
    @State private var confirmImport = false
    @State private var confirmSync = false
    @State private var confirmRestore = false
    @State private var confirmStartOver = false
    @State private var recorderTarget: RecorderTarget?
    private enum RecorderTarget: String, Identifiable {
        case primary, additional
        var id: String { rawValue }
    }
    private var theme: PaletteTheme { store.configuration.theme }
    private var activation: ActivationConfiguration { store.configuration.activationSettings }

    /// Positions come from the full list, so filtered rows keep their real numbers without a lookup per row.
    private var filteredRows: [(offset: Int, element: LauncherItem)] {
        let rows = Array(store.items.enumerated())
        return search.isEmpty ? rows : rows.filter { $0.element.name.localizedCaseInsensitiveContains(search) }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                Image(systemName: "square.grid.3x3.fill").font(.system(size: 30)).foregroundStyle(.teal)
                    .frame(width: 58, height: 58).background(Color.teal.opacity(0.10), in: RoundedRectangle(cornerRadius: 15))
                VStack(alignment: .leading, spacing: 5) {
                    Text("DockPalette").font(.system(size: 25, weight: .bold, design: .rounded))
                    Text("常用应用，随手可达。").font(.system(size: 12)).foregroundStyle(.secondary)
                }
                Spacer()
                Button("预览面板", action: preview).controlSize(.large)
                    .buttonStyle(.borderedProminent).tint(theme.color)
            }.padding(24)

            TabView {
                applications.tabItem { Label("应用", systemImage: "square.grid.2x2") }
                controls.tabItem { Label("呼出方式", systemImage: "keyboard") }
                layout.tabItem { Label("面板布局", systemImage: "rectangle.grid.3x2") }
                modules.tabItem { Label("功能标签", systemImage: "sidebar.right") }
                about.tabItem { Label("关于", systemImage: "info.circle") }
            }.padding(.horizontal, 20).padding(.bottom, 16)

            if store.configurationReadFailed {
                HStack(alignment: .top) {
                    Image(systemName: "exclamationmark.triangle").foregroundStyle(.orange)
                    Text("配置文件无法读取，原文件已保留；恢复之前，所有更改都不会保存。").font(.system(size: 11))
                    Spacer()
                    Button("备份原文件并重新开始…") { confirmStartOver = true }.controlSize(.small)
                }
                .padding(12).background(Color.orange.opacity(0.08))
            }
            if let message = store.message {
                HStack(alignment: .top) {
                    Image(systemName: "info.circle").foregroundStyle(theme.color)
                    Text(message).font(.system(size: 11)).textSelection(.enabled)
                    Spacer()
                    Button { store.message = nil } label: { Image(systemName: "xmark") }.buttonStyle(.plain)
                }
                .padding(12).background(theme.color.opacity(0.06))
            }
        }
        .frame(minWidth: 700, minHeight: 570)
        .sheet(item: $recorderTarget, onDismiss: { store.isRecordingActivation = false }) { target in
            InputRecorderView(allowsMouse: target == .additional, onSave: { input in
                store.updateActivation {
                    if target == .primary { $0.setCustomInput(input) } else { $0.additionalInput = input }
                }
                recorderTarget = nil
            }, onCancel: { recorderTarget = nil })
        }
        .alert("重新导入 Dock？", isPresented: $confirmImport) {
            Button("取消", role: .cancel) {}
            Button("重新导入") { store.reimportDock() }
        } message: {
            Text("本面板的应用和顺序将替换为 Dock 当前固定的应用。原生 Dock 不会被修改。")
        }
        .alert("恢复导入前的列表？", isPresented: $confirmRestore) {
            Button("取消", role: .cancel) {}
            Button("恢复") { store.restorePreviousItems() }
        } message: {
            Text("应用列表将换回最近一次从 Dock 导入前的 \(store.previousItems?.count ?? 0) 个应用，并关闭跟随 Dock。当前列表会保留为备份，可以再换回来。")
        }
        .alert("备份原配置并重新开始？", isPresented: $confirmStartOver) {
            Button("取消", role: .cancel) {}
            Button("备份并重新开始") { store.backUpUnreadableConfigurationAndStartOver() }
        } message: {
            Text("无法读取的 state.json 会改名保存在同一文件夹，不会删除。随后从 Dock 重新导入应用，其他设置恢复默认。")
        }
        .alert("启用跟随 Dock？", isPresented: $confirmSync) {
            Button("取消", role: .cancel) {}
            Button("启用同步") { store.setFollowsDock(true) }
        } message: {
            Text("面板将使用 Dock 的固定应用及顺序，并自动跟随变化。同步期间不能独立增删和排序；关闭后保留最后一次同步结果。")
        }
        .paletteTheme(theme)
    }

    private var applications: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("\(store.items.count) 个应用 · 每行 \(store.configuration.columnCount) 个").font(.headline)
                    Text(store.configuration.followsDock ? "跟随 Dock 的固定应用及顺序" : "拖动列表调整位置；新增应用追加到末尾")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Toggle("跟随 Dock", isOn: Binding(get: { store.configuration.followsDock }, set: { enabled in
                    if enabled { confirmSync = true } else { store.setFollowsDock(false) }
                })).toggleStyle(.switch).controlSize(.small)
            }
            HStack {
                TextField("查找应用", text: $search).textFieldStyle(.roundedBorder)
                Button("从 Dock 重新导入…") { confirmImport = true }
                Button { store.chooseApplications() } label: { Label("添加应用…", systemImage: "plus") }
                    .disabled(store.configuration.followsDock)
            }
            if let previous = store.previousItems, !previous.isEmpty {
                HStack {
                    Text("最近一次从 Dock 导入替换了原来的 \(previous.count) 个应用。").font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Button("恢复导入前的列表…") { confirmRestore = true }.controlSize(.small)
                }
            }
            ScrollView {
                LazyVStack(spacing: 1) {
                    ForEach(filteredRows, id: \.element.id) { row in
                        let item = row.element
                        applicationRow(item, index: row.offset)
                            .onDrag {
                                guard !store.configuration.followsDock, search.isEmpty else { return NSItemProvider() }
                                draggingID = item.id
                                let provider = NSItemProvider()
                                provider.registerDataRepresentation(forTypeIdentifier: "local.jacky.DockPalette.item", visibility: .ownProcess) { completion in
                                    completion(Data(item.id.utf8), nil)
                                    return nil
                                }
                                return provider
                            }
                            .onDrop(of: [UTType(exportedAs: "local.jacky.DockPalette.item")], delegate: ApplicationDropDelegate(
                                target: item, store: store, draggingID: $draggingID, enabled: search.isEmpty && !store.configuration.followsDock))
                    }
                }
            }
            .background(.background, in: RoundedRectangle(cornerRadius: 9))
            .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(.primary.opacity(0.08)))
            if store.items.isEmpty {
                Text("还没有应用。点击“添加应用”或从 Dock 导入。").foregroundStyle(.secondary)
            }
        }.padding(16)
    }

    private func applicationRow(_ item: LauncherItem, index: Int) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "line.3.horizontal").font(.system(size: 10)).foregroundStyle(.tertiary)
            Text(String(format: "%02d", index + 1)).font(.system(size: 11, design: .monospaced))
                .foregroundStyle(.secondary).frame(width: 22)
            Image(nsImage: store.icon(for: item)).resizable().frame(width: 30, height: 30)
            VStack(alignment: .leading, spacing: 3) {
                Text(item.name).font(.system(size: 12, weight: .medium))
                Text(store.isMissing(item) ? "应用已移动或不再存在" : item.path)
                    .font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            }
            Spacer(minLength: 6)
            Button { store.move(item.id, offset: -1) } label: { Image(systemName: "chevron.up") }
                .disabled(index == 0 || store.configuration.followsDock).help("向前移动")
            Button { store.move(item.id, offset: 1) } label: { Image(systemName: "chevron.down") }
                .disabled(index == store.items.count - 1 || store.configuration.followsDock).help("向后移动")
            Button { store.remove(item.id) } label: { Image(systemName: "minus.circle") }
                .disabled(store.configuration.followsDock).help("从面板移除，不卸载应用")
                .accessibilityLabel("移除 \(item.name)")
        }
        .buttonStyle(.borderless)
        .padding(.horizontal, 12).padding(.vertical, 7)
        .background(index.isMultiple(of: 2) ? Color.primary.opacity(0.018) : Color.clear)
        .contentShape(Rectangle())
    }

    private var controls: some View {
        Form {
            Section {
                Toggle("启用快捷呼出", isOn: Binding(get: { activation.enabled }, set: { value in store.updateActivation { $0.enabled = value } }))
                Picker("呼出方案", selection: Binding(get: { activation.preset }, set: { value in store.updateActivation { $0.preset = value } })) {
                    ForEach(ActivationPreset.allCases, id: \.self) { Text($0.title).tag($0) }
                }.pickerStyle(.radioGroup).disabled(!activation.enabled)
                if activation.preset == .custom {
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("① 快捷键").font(.caption).foregroundStyle(.secondary)
                            Text(activation.customInput?.title ?? "尚未录入").lineLimit(2)
                        }
                        Spacer()
                        if activation.customInput != nil {
                            Button("清除") { store.updateActivation { $0.customInput = nil } }.buttonStyle(.borderless)
                        }
                        Button("录入快捷键…") { beginRecording(.primary) }
                    }.disabled(!activation.enabled)
                    Picker("② 鼠标动作", selection: Binding(get: { activation.customMouseAction }, set: { value in store.updateActivation { $0.customMouseAction = value } })) {
                        ForEach(activation.customMouseActionChoices, id: \.self) { Text($0.title).tag($0) }
                    }.disabled(!activation.enabled)
                    Text(activation.customMouseAction == .none
                         ? "只按录入的快捷键即可呼出，点击图标打开；再按一次收起。"
                         : "按住录入的快捷键，再完成所选鼠标动作即可呼出。")
                        .font(.caption).foregroundStyle(.secondary)
                    if activation.customInput?.isModifierOnly == true {
                        Text("只用修饰键时需要搭配鼠标动作，避免挡住同组合的系统快捷键。")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            } header: { Text("主要呼出方式") }
            Section {
                Toggle("启用额外设备按键 / 组合键", isOn: Binding(get: { activation.additionalEnabled }, set: { value in store.updateActivation { $0.additionalEnabled = value } }))
                    .disabled(!activation.enabled)
                HStack {
                    Text(activation.additionalInput?.title ?? "尚未录入").foregroundStyle(activation.additionalInput == nil ? .secondary : .primary)
                    Spacer()
                    if activation.additionalInput != nil {
                        Button("清除") { store.updateActivation { $0.additionalInput = nil } }.buttonStyle(.borderless)
                    }
                    Button("录入设备按键…") { beginRecording(.additional) }
                }.disabled(!activation.enabled || !activation.additionalEnabled)
                Text("可录入鼠标前进 / 后退键、中键、F1–F20 或设备映射的快捷键。按一次呼出，点击图标打开；与上方方案同时可用。")
                    .font(.caption).foregroundStyle(.secondary)
                DisclosureGroup("设备按键录不到？") {
                    Text("部分设备软件会接管侧键或媒体键。可在 Logi Options / Options+ 等软件中，把目标按键映射为一个空闲快捷键，再在这里录入该快捷键。不同鼠标的按钮编号可能不同，请按实际按键录入。")
                        .font(.caption).foregroundStyle(.secondary)
                    Link("罗技：自定义前进 / 后退按钮", destination: URL(string: "https://support.logi.com/hc/en-sg/articles/360023359813-How-to-customize-mouse-buttons-with-Logitech-Options")!)
                        .font(.caption)
                }
            } header: { Text("额外设备按键（可选）") }
            Section {
                Picker("打开方式", selection: Binding(get: { store.configuration.gestureOpeningMode }, set: store.setGestureOpeningMode)) {
                    ForEach(GestureOpeningMode.allCases, id: \.self) { Text($0.title).tag($0) }
                }.disabled(!activation.enabled || activation.primary?.usesHoldToOpen != true)
                Text(activation.primary?.usesHoldToOpen != true
                     ? "按一次展开，点击图标打开；再按一次或 Esc 收起。也支持方向键和 Return。"
                     : store.configuration.gestureOpeningMode == .click
                     ? "手势呼出后松开按键，面板保持显示，点击图标打开。Esc 或点击面板外关闭。"
                     : "手势呼出后继续按住快捷键，移到图标后松键打开；未选中图标则关闭。Esc 取消。")
                    .font(.caption).foregroundStyle(.secondary)
                Text("无鼠标动作和额外设备按键始终使用点击打开。")
                    .font(.caption).foregroundStyle(.secondary)
            } header: { Text("呼出之后") }
            if let status = store.activationStatus {
                Section {
                    Text(status).font(.caption).foregroundStyle(.secondary)
                    if store.mouseAccessNeeded {
                        Button("打开辅助功能权限设置…") {
                            let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
                            _ = AXIsProcessTrustedWithOptions(options)
                            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
                        }
                    }
                } header: { Text("呼出状态") }
            }
        }.formStyle(.grouped)
    }

    private func beginRecording(_ target: RecorderTarget) {
        store.isRecordingActivation = true
        recorderTarget = target
    }

    private var layout: some View {
        Form {
            Section {
                VStack(alignment: .leading, spacing: 12) {
                    Text("共用图标外观").font(.caption).foregroundStyle(.secondary)
                    layoutNumberControls
                    Divider()
                    Text("各区域行数").font(.caption).foregroundStyle(.secondary)
                    HStack(alignment: .top, spacing: 16) {
                        layoutRowsPicker("APP 每页行数", value: store.configuration.rowCount, set: store.setRowCount)
                        layoutRowsPicker("Dock 上方固定行数", value: store.configuration.dockFixedRows, set: store.setDockFixedRows)
                        layoutRowsPicker("Dock 下方运行行数", value: store.configuration.dockRunningRows, set: store.setDockRunningRows)
                    }
                    Text("DOCK 上下各自翻页。屏幕不足时自动减少实际行数，保存的行数不变；布局修改下次呼出生效。")
                        .font(.caption).foregroundStyle(.secondary)
                    Divider()
                    layoutPreview
                }.padding(.vertical, 4)
            } header: { Text("图标排列") }
            Section {
                Picker("显示屏幕", selection: Binding(get: { store.configuration.placement.screen }, set: store.setScreenTarget)) {
                    ForEach(PaletteScreenTarget.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                if store.configuration.placement.screen == .specified {
                    specifiedDisplayPicker
                }
                Picker("面板位置", selection: Binding(get: { store.configuration.placement.position }, set: store.setPanelPosition)) {
                    ForEach(PalettePosition.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                Text(placementExplanation).font(.caption).foregroundStyle(.secondary)
                Text("下次呼出生效，面板自动避开屏幕边缘。图标区支持触控板双指左右滑动、鼠标按住拖动或点击页码翻页；隐藏名字后，悬停仍可查看应用名称。")
                    .font(.caption).foregroundStyle(.secondary)
            } header: { Text("显示位置") }
        }.formStyle(.grouped).onAppear { store.refreshDisplays() }
    }

    private var layoutNumberControls: some View {
        HStack(alignment: .bottom, spacing: 16) {
            layoutNumberPicker("每行图标数", selection: Binding(get: { store.configuration.columnCount }, set: store.setColumnCount),
                               range: PaletteLayout.columnRange, suffix: "个")
            layoutNumberPicker("图标大小", selection: Binding(get: { store.configuration.iconSize }, set: store.setIconSize),
                               range: PaletteLayout.iconSizeRange, suffix: "px")
            layoutNumberPicker("图标间距", selection: Binding(get: { store.configuration.iconSpacing }, set: store.setIconSpacing),
                               range: PaletteLayout.iconSpacingRange, suffix: "px")
            layoutNameToggle.frame(height: 30)
        }
    }

    private func layoutRowsPicker(_ title: String, value: Int, set: @escaping (Int) -> Void) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            layoutNumberPicker(title, selection: Binding(get: { value }, set: set), range: PaletteLayout.rowRange, suffix: "行")
            Text("每页最多 \(value * store.configuration.columnCount) 个").font(.caption).foregroundStyle(.secondary)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private var specifiedDisplayPicker: some View {
        let placement = store.configuration.placement
        return Picker("指定屏幕", selection: Binding(get: { placement.displayID ?? "" }, set: store.setSpecifiedDisplay)) {
            if !store.displays.contains(where: { $0.id == placement.displayID }) {
                Text(placement.displayID == nil ? "暂无可用屏幕" : "\(placement.displayName ?? "已选屏幕")（未连接）")
                    .tag(placement.displayID ?? "")
            }
            ForEach(Array(store.displays.enumerated()), id: \.element.id) { index, display in
                Text("\(index + 1). \(display.name)\(display.isPrimary ? "（主屏幕）" : "")").tag(display.id)
            }
        }
    }

    private var placementExplanation: String {
        let placement = store.configuration.placement
        var parts: [String] = []
        if placement.screen == .specified {
            parts.append("指定屏幕未连接时临时跟随鼠标，重新连接后恢复。")
        } else if placement.screen == .primary {
            parts.append("主屏幕跟随 macOS 的主显示器设置。")
        }
        if placement.position == .nearPointer {
            parts.append(placement.screen == .pointer ? "面板靠近鼠标出现。" : "鼠标在目标屏幕时靠近鼠标，否则在目标屏幕居中。")
        } else {
            parts.append("面板在所选屏幕的固定位置出现。")
        }
        return parts.joined()
    }

    private var modules: some View {
        Form {
            Section {
                ForEach(Array(store.configuration.modules.enumerated()), id: \.element.id) { index, module in
                    HStack {
                        Text(module.title).font(.headline).frame(width: 54, alignment: .leading)
                        Text(module.summary)
                        Spacer()
                        if index == 0 { Text("默认打开").font(.caption).foregroundStyle(theme.color) }
                        Button { store.moveModule(module.id, offset: -1) } label: { Image(systemName: "arrow.up") }
                            .disabled(index == 0).accessibilityLabel("上移 \(module.title) 标签")
                        Button { store.moveModule(module.id, offset: 1) } label: { Image(systemName: "arrow.down") }
                            .disabled(index == store.configuration.modules.count - 1).accessibilityLabel("下移 \(module.title) 标签")
                    }
                }
                Text("右侧标签按此顺序从上到下排列。每次呼出打开第一项、清空搜索并回到第一页。面板内用 ⌘1 / ⌘2 或 Control + Tab 切换标签。")
                    .font(.caption).foregroundStyle(.secondary)
            } header: { Text("标签顺序") }
            Section {
                HStack {
                    Text("搜索范围")
                    Spacer()
                    Picker("搜索范围", selection: Binding(get: { store.configuration.searchScope }, set: store.setSearchScope)) {
                        ForEach(PaletteSearchScope.allCases, id: \.self) { scope in
                            Text(scope.title).tag(scope)
                        }
                    }.labelsHidden().pickerStyle(.segmented).frame(width: 270)
                }
                Text(store.configuration.searchScope.summary).font(.caption).foregroundStyle(.secondary)
            } header: { Text("搜索") }
            Section {
                Toggle("按住组合键滚动鼠标，切换侧边标签", isOn: Binding(
                    get: { store.configuration.tabSwitching.scrollEnabled },
                    set: { value in store.updateTabSwitching { $0.scrollEnabled = value } }))
                HStack(spacing: 8) {
                    Text("按住").foregroundStyle(.secondary)
                    ForEach(GestureModifier.allCases, id: \.self) { modifier in
                        Toggle(modifier.rawValue, isOn: Binding(
                            get: { store.configuration.tabSwitching.scrollModifiers.contains(modifier) },
                            set: { enabled in store.updateTabSwitching {
                                if enabled { $0.scrollModifiers.insert(modifier) }
                                else { $0.scrollModifiers.remove(modifier) }
                            } }))
                            .toggleStyle(.button).controlSize(.small)
                            .accessibilityLabel("标签滚轮组合键 \(modifier.rawValue)")
                    }
                    Text("＋ 滚轮").foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                }.disabled(!store.configuration.tabSwitching.scrollEnabled)
                Text(store.configuration.tabSwitching.scrollModifiers.isEmpty
                     ? "至少选择一个组合键后，滚轮切换才会生效。"
                     : "默认 Control＋滚轮。仅在面板内生效：向上选上一个标签，向下选下一个，首尾循环；一次连续滚动只切换一次。Tab 仍选择图标，Control＋Tab 切换标签。")
                    .font(.caption).foregroundStyle(.secondary)
            } header: { Text("标签切换") }
            Section {
                ForEach(store.configuration.modules) { module in
                    TabAppearanceSettings(store: store, module: module)
                }
                Text("点击色块选择颜色，预览和面板立即更新。每个标签可分别设置选中与未选中的底色、文字颜色。恢复默认后随系统深浅色外观显示。")
                    .font(.caption).foregroundStyle(.secondary)
            } header: { Text("标签颜色") }
            Section {
                LabeledContent("未固定的运行应用", value: "\(store.unfixedRunningItems.count) 个应用")
                Text("DOCK 上方显示固定列表，下方只显示未固定的运行应用，重复项保留在上方。两个区域分别翻页，搜索同时筛选；行数在“面板布局”中独立设置。每次呼出、进入 DOCK 或应用启动/退出时刷新，固定位置保持不变。")
                    .font(.caption).foregroundStyle(.secondary)
            } header: { Text("DOCK · 固定与运行中") }
            Section {
                LabeledContent("应用数量", value: "\(store.catalogItems.count)")
                LabeledContent("来源", value: store.catalogSource)
                Button(store.catalogLoading ? "正在刷新…" : "刷新应用列表") { store.refreshCatalog(force: true) }
                    .disabled(store.catalogLoading)
                Text("优先读取 Launchpad 应用列表，再补入应用目录中的新应用；数据库不可用时使用应用目录。文件夹内的应用展开显示，已卸载的条目会被过滤。Dock 标签保留原有列表与顺序。")
                    .font(.caption).foregroundStyle(.secondary)
            } header: { Text("App 标签") }
        }.formStyle(.grouped)
    }

    private func layoutNumberPicker(_ title: String, selection: Binding<Int>, range: ClosedRange<Int>, suffix: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).foregroundStyle(.secondary).fixedSize()
            LayoutNumberControl(title: title, selection: selection, range: range, suffix: suffix)
        }.font(.system(size: 12)).frame(maxWidth: .infinity, alignment: .leading)
    }

    private var layoutNameToggle: some View {
        Toggle("显示 App 名字", isOn: Binding(get: { store.configuration.showsAppNames }, set: store.setShowsAppNames))
            .toggleStyle(.checkbox).font(.system(size: 12)).fixedSize()
    }

    private var layoutPreview: some View {
        let metrics = store.configuration.gridMetrics
        let items = Array(store.items.prefix(metrics.columns * 2))
        return VStack(alignment: .leading, spacing: 10) {
            Text("前两行预览").font(.caption).foregroundStyle(.secondary)
            if items.isEmpty {
                Text("添加应用后将在这里显示预览。").foregroundStyle(.secondary).padding(.vertical, 20)
            } else {
                GeometryReader { geometry in
                    ScrollView(.horizontal) {
                        LazyVGrid(columns: Array(repeating: GridItem(.fixed(metrics.tileWidth), spacing: metrics.spacing), count: metrics.columns), spacing: metrics.spacing) {
                            ForEach(items) { item in
                                PaletteItemContent(icon: store.icon(for: item), name: item.name,
                                                   running: item.bundleIdentifier.map { store.runningBundleIDs.contains($0) } ?? false,
                                                   metrics: metrics)
                                    .help(item.name).accessibilityElement(children: .ignore).accessibilityLabel(item.name)
                            }
                        }
                        .frame(width: metrics.gridWidth).padding(8)
                        .frame(minWidth: geometry.size.width, alignment: .center)
                    }
                }
                .frame(height: metrics.contentHeight(itemCount: items.count) + 32)
                .id(metrics)
            }
        }
    }

    private var about: some View {
        Form {
            Section {
                ThemeSettings(store: store)
            } header: { Text("主题设置") }
            Section {
                VStack(alignment: .leading, spacing: 14) {
                    Text("DockPalette \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "开发版")")
                        .font(.title2.weight(.semibold))
                    Text("一个为多屏与全屏工作准备的轻量快捷启动面板。")
                    Text("应用已运行时切换到应用，未运行时启动。目标窗口保留原有屏幕位置，Space 切换遵循 macOS 与目标应用的行为。")
                        .foregroundStyle(.secondary)
                    Divider()
                    Label("只读取 Dock 的固定应用，不修改原生 Dock", systemImage: "checkmark.shield")
                    Label("配置保存在本机，无账户、无联网服务", systemImage: "internaldrive")
                    Label("菜单栏图标随时可以打开面板和设置", systemImage: "menubar.rectangle")
                }.font(.system(size: 13)).padding(.vertical, 6)
            }
        }.formStyle(.grouped)
    }
}

private struct ApplicationDropDelegate: DropDelegate {
    let target: LauncherItem
    let store: ApplicationStore
    @Binding var draggingID: String?
    let enabled: Bool
    func validateDrop(info: DropInfo) -> Bool { enabled && draggingID != nil }
    func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: .move) }
    func performDrop(info: DropInfo) -> Bool {
        guard enabled, let id = draggingID else { return false }
        store.move(id, to: target.id)
        draggingID = nil
        return true
    }
}
