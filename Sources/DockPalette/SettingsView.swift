import AppKit
import ApplicationServices
import SwiftUI
import DockPaletteCore

struct SettingsView: View {
    @ObservedObject var store: ApplicationStore
    let preview: () -> Void
    @State private var confirmStartOver = false
    @State private var recorderTarget: RecorderTarget?
    private enum RecorderTarget: String, Identifiable {
        case primary, additional
        var id: String { rawValue }
    }
    private var theme: PaletteTheme { store.configuration.theme }
    private var activation: ActivationConfiguration { store.configuration.activationSettings }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                DockPaletteLogo(size: 58)
                VStack(alignment: .leading, spacing: 5) {
                    Text("DockPalette").font(.system(size: 25, weight: .bold, design: .rounded))
                    Text("常用应用，随手可达。").font(.system(size: 12)).foregroundStyle(.secondary)
                }
                Spacer()
                Button("预览面板", action: preview).controlSize(.large)
                    .buttonStyle(.borderedProminent).tint(theme.color)
            }.padding(24)

            TabView {
                DockSettings(store: store).tabItem { Label("Dock", systemImage: "dock.rectangle") }
                AppsSettings(store: store).tabItem { Label("APP", systemImage: "square.grid.2x2") }
                controls.tabItem { Label("呼出方式", systemImage: "keyboard") }
                layout.tabItem { Label("面板布局", systemImage: "rectangle.grid.3x2") }
                TabsSettings(store: store).tabItem { Label("标签", systemImage: "sidebar.right") }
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
        .alert("备份原配置并重新开始？", isPresented: $confirmStartOver) {
            Button("取消", role: .cancel) {}
            Button("备份并重新开始") { store.backUpUnreadableConfigurationAndStartOver() }
        } message: {
            Text("无法读取的 state.json 会改名保存在同一文件夹，不会删除。随后从 Dock 重新导入应用，其他设置恢复默认。")
        }
        .paletteTheme(theme)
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
                    Text("DOCK 上下各自翻页；新增的标签与 APP 使用相同的每页行数。屏幕不足时自动减少实际行数，保存的行数不变；布局修改下次呼出生效。")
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
        let items = Array(store.dockList.visible.prefix(metrics.columns * 2))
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
                Toggle("打开面板时切换到英文输入法", isOn: Binding(get: { store.configuration.searchUsesEnglishInput },
                                                         set: store.setSearchUsesEnglishInput))
                Text("打开面板时切换到最近用过的英文键盘（例如 ABC），搜索框直接输入英文；面板关闭后恢复原来的输入法。面板打开期间仍可以用 Control + 空格切换输入法。")
                    .font(.caption).foregroundStyle(.secondary)
            } header: { Text("搜索输入法") }
            Section {
                Toggle("在 Dock 显示 DockPalette 图标", isOn: Binding(get: { store.configuration.showsDockIcon },
                                                                set: store.setShowsDockIcon))
                Text("打开后，DockPalette 运行时在 Dock 显示图标：点击图标呼出快捷面板，再点一次收起；右键图标可打开设置。这里只显示本应用自己的图标，不修改系统 Dock 的设置。想让图标在退出后也留在 Dock，可在图标的右键菜单中选“选项 → 在程序坞中保留”。")
                    .font(.caption).foregroundStyle(.secondary)
            } header: { Text("Dock 图标") }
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
