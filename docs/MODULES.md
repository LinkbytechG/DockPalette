# 功能模块扩展

0.3.0 先提供 DOCK / APP。常用应用配置与全量应用目录分开存储，搜索和页码属于面板本次会话；不保存临时搜索内容。

## 注册与顺序

`PaletteModules.registered` 定义稳定 ID、标签标题、搜索提示和内容类型。`PaletteConfiguration.moduleOrder` 保存 ID 顺序，不将功能绑定到固定的“第一个 / 第二个”位置。升级会补入新注册模块、删除重复 ID，并保留暂时不可用模块的 ID；界面只显示当前已注册模块。

未来增加随记或词典时，新增模块描述和内容类型，在 `PaletteView` 的内容分发处接入专用 SwiftUI View。笔记和词典的数据与服务应由自己的模块持有，不能放入 `LauncherItem` 或借用 Dock 应用配置。页码、图标大小等应用网格设置只用于 `.applicationGrid` 内容。

## 呼出入口

`PaletteController.show(gesture:moduleID:)` 接受可选模块 ID。不传时打开设置中第一项；指定已注册 ID 时直接打开目标功能，面板已显示时也可跳转。模块切换会重置搜索、页码与选中状态。

当前全局手势继续调用默认入口；⌘1 / ⌘2、Control + Tab 是面板内局部快捷键。后续为随记 / 查词增加独立全局快捷键时，应把目标模块 ID 作为绑定配置，复用定向入口，并沿用现有录入暂停、冲突提示和取消规则。本版不预占更多全局快捷键。

## 应用数据

`ApplicationStore.items(for:)` 为两个应用网格提供数据。DOCK 来自已有配置；APP 来自 `AppCatalog` 的后台快照。`LaunchpadReader` 仅打开只读 SQLite 连接，读取当前 ROOTPAGE 子树、展开文件夹、排除 HOLDINGPAGE 与历史根节点；数据库不兼容时退回应用目录。扫描不会更新系统数据库或 Dock 偏好。

`PaletteInteraction` 管理当前模块、搜索、选中项、页码和拖动抑制。`AppSearch` 与 `PalettePaging` 是可测试的纯逻辑，屏幕布局由 `PaletteLayout.pagedPresentation` 计算。只渲染当前页及相邻页，拖动超出 40 点并呈水平意图时翻页；结束后短暂抑制点击，避免拖动变成启动操作。
