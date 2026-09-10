import AppKit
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

    private var filteredItems: [LauncherItem] {
        search.isEmpty ? store.items : store.items.filter { $0.name.localizedCaseInsensitiveContains(search) }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                Image(systemName: "square.grid.3x3.fill").font(.system(size: 30)).foregroundStyle(.teal)
                    .frame(width: 58, height: 58).background(.teal.opacity(0.10), in: RoundedRectangle(cornerRadius: 15))
                VStack(alignment: .leading, spacing: 5) {
                    Text("DockPalette").font(.system(size: 25, weight: .bold, design: .rounded))
                    Text("常用应用，随手可达。").font(.system(size: 12)).foregroundStyle(.secondary)
                }
                Spacer()
                Button("预览面板", action: preview).controlSize(.large)
                    .buttonStyle(.borderedProminent).tint(.teal)
            }.padding(24)

            TabView {
                applications.tabItem { Label("应用", systemImage: "square.grid.2x2") }
                controls.tabItem { Label("呼出方式", systemImage: "keyboard") }
                layout.tabItem { Label("面板布局", systemImage: "rectangle.grid.3x2") }
                about.tabItem { Label("关于", systemImage: "info.circle") }
            }.padding(.horizontal, 20).padding(.bottom, 16)

            if let message = store.message {
                HStack(alignment: .top) {
                    Image(systemName: "info.circle").foregroundStyle(.teal)
                    Text(message).font(.system(size: 11)).textSelection(.enabled)
                    Spacer()
                    Button { store.message = nil } label: { Image(systemName: "xmark") }.buttonStyle(.plain)
                }
                .padding(12).background(.teal.opacity(0.06))
            }
        }
        .frame(minWidth: 700, minHeight: 570)
        .alert("重新导入 Dock？", isPresented: $confirmImport) {
            Button("取消", role: .cancel) {}
            Button("重新导入") { store.reimportDock() }
        } message: {
            Text("本面板的应用和顺序将替换为 Dock 当前固定的应用。原生 Dock 不会被修改。")
        }
        .alert("启用跟随 Dock？", isPresented: $confirmSync) {
            Button("取消", role: .cancel) {}
            Button("启用同步") { store.setFollowsDock(true) }
        } message: {
            Text("面板将使用 Dock 的固定应用及顺序，并自动跟随变化。同步期间不能独立增删和排序；关闭后保留最后一次同步结果。")
        }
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
            ScrollView {
                LazyVStack(spacing: 1) {
                    ForEach(filteredItems) { item in
                        applicationRow(item)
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

    private func applicationRow(_ item: LauncherItem) -> some View {
        let index = store.items.firstIndex(where: { $0.id == item.id }) ?? 0
        return HStack(spacing: 10) {
            Image(systemName: "line.3.horizontal").font(.system(size: 10)).foregroundStyle(.tertiary)
            Text(String(format: "%02d", index + 1)).font(.system(size: 11, design: .monospaced))
                .foregroundStyle(.secondary).frame(width: 22)
            Image(nsImage: store.icon(for: item)).resizable().frame(width: 30, height: 30)
            VStack(alignment: .leading, spacing: 3) {
                Text(item.name).font(.system(size: 12, weight: .medium))
                Text(store.resolvedURL(for: item) == nil ? "应用已移动或不再存在" : item.path)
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
                Toggle("启用按住组合键的手势", isOn: Binding(get: { store.configuration.gestureEnabled }, set: store.setGestureEnabled))
                Picker("手势组合键", selection: Binding(get: { store.configuration.gestureChord }, set: store.setGestureChord)) {
                    ForEach(GestureChord.allCases, id: \.self) { Text($0.title).tag($0) }
                }.disabled(!store.configuration.gestureEnabled)
                Picker("打开方式", selection: Binding(get: { store.configuration.gestureOpeningMode }, set: store.setGestureOpeningMode)) {
                    ForEach(GestureOpeningMode.allCases, id: \.self) { Text($0.title).tag($0) }
                }.disabled(!store.configuration.gestureEnabled)
                Text(store.configuration.gestureOpeningMode == .click
                     ? "按住组合键并移动鼠标呼出，松开后面板保持显示，点击图标打开。Esc 或点击面板外关闭。"
                     : "按住组合键并移动鼠标呼出，移到图标后松键打开。Esc 取消，松键时未选中图标则关闭。")
                    .font(.caption).foregroundStyle(.secondary)
                Text("如果同时运行 Charmstone，请为两者使用不同的手势组合键。")
                    .font(.caption).foregroundStyle(.secondary)
            } header: { Text("组合键与鼠标") }
            Section {
                Picker("呼出快捷键", selection: Binding(get: { store.configuration.shortcut }, set: store.setShortcut)) {
                    ForEach(ShortcutPreset.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                Text("按一次展开，点击图标打开；再按一次或 Esc 收起。也支持方向键和 Return。")
                    .font(.caption).foregroundStyle(.secondary)
            } header: { Text("普通快捷键（可选）") }
        }.formStyle(.grouped)
    }

    private var layout: some View {
        Form {
            Section {
                Picker("每行图标数", selection: Binding(get: { store.configuration.columnCount }, set: store.setColumnCount)) {
                    ForEach(Array(PaletteLayout.columnRange), id: \.self) { Text("\($0) 列").tag($0) }
                }.pickerStyle(.segmented)
                Text("默认 5 列。修改后下次呼出生效，应用顺序保持不变。")
                    .font(.caption).foregroundStyle(.secondary)
                if !store.items.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("前两行预览").font(.caption).foregroundStyle(.secondary)
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: store.configuration.columnCount), spacing: 12) {
                            ForEach(Array(store.items.prefix(store.configuration.columnCount * 2))) { item in
                                VStack(spacing: 5) {
                                    Image(nsImage: store.icon(for: item)).resizable().frame(width: 28, height: 28)
                                    Text(item.name).font(.system(size: 10)).lineLimit(1).truncationMode(.tail)
                                }.frame(maxWidth: .infinity)
                            }
                        }
                    }.padding(.vertical, 8)
                }
            } header: { Text("图标排列") }
            Section {
                LabeledContent("显示位置", value: "鼠标所在屏幕，靠近鼠标")
                Text("面板宽度随列数调整，靠近屏幕边缘时向内避让。高度不足时可滚动，应用数量没有上限。")
                    .font(.caption).foregroundStyle(.secondary)
            } header: { Text("面板") }
        }.formStyle(.grouped)
    }

    private var about: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("DockPalette \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "开发版")")
                .font(.title2.weight(.semibold))
            Text("一个为多屏与全屏工作准备的轻量快捷启动面板。")
            Text("应用已运行时切换到应用，未运行时启动。目标窗口保留原有屏幕位置，Space 切换遵循 macOS 与目标应用的行为。")
                .foregroundStyle(.secondary)
            Divider()
            Label("只读取 Dock 的固定应用，不修改原生 Dock", systemImage: "checkmark.shield")
            Label("配置保存在本机，无账户、无联网服务", systemImage: "internaldrive")
            Label("菜单栏图标随时可以打开面板和设置", systemImage: "menubar.rectangle")
            Spacer()
        }.font(.system(size: 13)).padding(24).frame(maxWidth: .infinity, alignment: .leading)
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
