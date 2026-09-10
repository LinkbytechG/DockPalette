# DockPalette

原生 macOS 快捷启动面板。默认按住 **Option + Command** 并移动鼠标呼出，松键后面板保持显示，**点击图标打开**。也可在设置中切换为选中图标后松键打开。默认不注册 Option + 空格。

## 第一版功能

- 菜单栏常驻，可从菜单直接打开面板或设置。
- 默认 `⌥ + ⌘` 移动呼出，松键后点击打开；Esc 或点到面板外取消。
- 在“呼出方式 → 手势组合键”选择组合，支持 Control、Option、Shift、Command 中任意 2～4 个键（11 种组合），包含 Control + Option。选择后自动保存并生效。
- 在“呼出方式 → 组合键与鼠标 → 打开方式”选择“点击打开”或“松键打开”。0.1.0 配置升级后默认使用点击打开，原有应用和排序保留。
- 可选普通呼出快捷键（默认关闭），支持点击、方向键、Tab 和 Return。
- 在“面板布局 → 每行图标数”选择 3～8 列，默认 5 列，提供前两行预览。下次呼出时面板宽度与行数随设置调整，应用顺序保留；空间不足时滚动，应用数量不设上限。
- 首次导入原生 Dock 固定的应用及顺序（包含访达）。不会修改 Dock。
- 默认独立维护，支持添加、移除、拖动排序及上下移动；新增应用追加到末尾。
- 可选跟随 Dock，同步固定应用及顺序。启用前会确认；关闭后保留最后一次结果。
- 显示应用运行状态；点击已运行的应用切换过去，未运行时启动。
- 检测已移动的应用，尝试按 bundle identifier 找回；失败时提示重新添加。
- 本地配置，无账户、联网服务或第三方依赖。

如果 Charmstone 仍在运行，请先关闭其相同手势，或在任意一款工具中换成其他组合键，避免同时出现两个启动界面。

## 构建与运行

需要 macOS 13+、Xcode 或兼容的 Command Line Tools，以及 Swift 6.0+。当前包使用 Swift 5 语言兼容模式。

```sh
./scripts/build.sh
open build/DockPalette.app
```

构建脚本生成当前机器架构的原生 `.app`，并进行本机 ad-hoc 签名。产物是本地开发版本，尚未进行 Developer ID 签名或公证。可直接在项目的 `build` 目录运行。

也可以在 Xcode 中打开 `Package.swift` 查看和调试源代码。应用使用菜单栏模式；关闭设置窗口后仍继续运行，退出请使用菜单栏的“退出 DockPalette”。

测试：

```sh
swift test --scratch-path build/swift
```

## 配置与范围

配置：`~/Library/Application Support/DockPalette/state.json`。Dock 来源：`~/Library/Preferences/com.apple.dock.plist`。开发测试可通过 `DOCKPALETTE_DATA_DIR` 环境变量指定独立配置目录。

默认快捷键：**关闭**。默认手势：**Option + Command**。默认打开方式：**点击打开**。手势只读取当前修饰键状态及鼠标坐标，不记录输入内容，也不拦截鼠标跨屏。

跟随 Dock 是单向同步：只读取固定应用，不包含临时的最近应用、未固定的运行应用、文件夹堆栈、窗口缩略图或通知角标。读取失败时保留现有列表。用户配置损坏时保留文件并暂停写入，错误会显示在设置中。

应用打开后所在屏幕和 Space 由 macOS 与目标应用处理；本工具不移动原生 Dock，也不搬动目标应用窗口。面板使用非激活 NSPanel 与全屏辅助窗口行为，特殊独占全屏程序、系统安全界面不在首版保证范围内。

## 源代码结构

- `Sources/DockPaletteCore`：应用模型、Dock 配置解析、文件保存、面板布局、手势状态机。
- `Sources/DockPalette`：AppKit 生命周期、菜单栏与面板、SwiftUI 管理界面、快捷键、手势和应用启动。
- `Tests/DockPaletteCoreTests`：导入、排序身份、配置安全、屏幕边界及手势取消流程测试。
- `Resources`：应用包信息。
- `scripts`：原生应用打包与图标生成。
- `docs`：第一版范围与验证记录。
