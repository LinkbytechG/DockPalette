# 功能模块扩展

0.5.0 提供 DOCK / APP，运行应用作为 DOCK 的下半区域。常用应用配置与全量应用目录分开存储，搜索和页码属于面板本次会话；不保存临时搜索内容。

## 注册与顺序

`PaletteModules.registered` 定义稳定 ID、标签标题、说明、搜索提示和内容类型。`PaletteConfiguration.moduleOrder` 保存 ID 顺序，不将功能绑定到固定的“第一个 / 第二个”位置。升级会补入新注册模块、删除重复 ID，并保留暂时不可用模块的 ID；界面只显示当前已注册模块。

未来增加随记或词典时，新增模块描述和内容类型，在 `PaletteView` 的内容分发处接入专用 SwiftUI View。笔记和词典的数据与服务应由自己的模块持有，不能放入 `LauncherItem` 或借用 Dock 应用配置。页码、图标大小等应用网格设置只用于 `.applicationGrid` 内容。

## 呼出入口

`PaletteController.show(gesture:moduleID:)` 接受可选模块 ID。不传时打开设置中第一项；指定已注册 ID 时直接打开目标功能，面板已显示时也可跳转。模块切换会重置搜索、两个区域的页码与选中状态。旧 running 定向入口映射至 DOCK；配置排序同样将 running 映射为 dock 并去重，保留原颜色字典。

当前全局手势继续调用默认入口；⌘1 / ⌘2、Control + Tab 是面板内局部快捷键。后续为随记 / 查词增加独立全局快捷键时，应把目标模块 ID 作为绑定配置，复用定向入口，并沿用现有录入暂停、冲突提示和取消规则。本版不预占更多全局快捷键。

## 应用数据

`ApplicationStore.items(for:)` 为固定、全部和运行应用三个数据源提供数据；运行数据源 ID 不再注册成标签。DOCK 来自已有配置；APP 来自 `AppCatalog` 的后台快照。`LaunchpadReader` 仅打开只读 SQLite 连接，读取当前 ROOTPAGE 子树、展开文件夹、排除 HOLDINGPAGE 与历史根节点；数据库不兼容时退回应用目录。扫描不会更新系统数据库或 Dock 偏好。

运行区域使用 `NSWorkspace.runningApplications` 快照，只保留未终止且 activationPolicy 为 regular 的应用，排除本应用，按 bundle identifier / 路径去重。`RunningAppList` 优先采用 DOCK 常用列表顺序，其余沿用前次运行列表顺序，新项目追加；元数据始终来自最新快照。`ApplicationStore.refreshRunningApps` 在面板显示、DOCK 进入和 workspace 启动/退出通知时刷新，仅在快照变化时发布，不扫描磁盘目录、不修改持久化应用列表。

`PaletteInteraction` 管理当前模块、搜索、选中项、页码和拖动抑制。`AppSearch` 与 `PalettePaging` 是可测试的纯逻辑，屏幕布局由 `PaletteLayout.pagedPresentation` 计算。只渲染当前页及相邻页，拖动超出 40 点并呈水平意图时翻页；结束后短暂抑制点击，避免拖动变成启动操作。

## 搜索范围

0.5.9 增加持久化的 `PaletteConfiguration.searchScope`，缺失时默认 `currentTab`，可在功能标签设置中选 `global`。全局搜索仅在输入非空白查询时启用，使用各应用数据源已缓存的 `AppSearchIndex`，筛选后按身份与路径去重，固定来源优先。运行来源在全局搜索中保留原始元数据，DOCK 局部搜索仍先排除完整固定列表中的重复项。应用数据更新时重新筛选，鼠标悬停和翻页动画不扫描目录或重建索引。

全局结果使用当前窗口内的一整片分页网格；DOCK 的 `searchRows` 从现有窗口高度计算，不因输入改变窗口大小。清空、空白查询、切换标签或再次呼出恢复原布局和首页。范围变化保留查询、清空选中项和页码。应用网格来源由 `PaletteModules.applicationSearchSources` 提供；未来笔记/词典使用各自的搜索结果类型和打开动作，不应直接加入应用图标结果列表。

## DOCK 上下分区

`PaletteConfiguration.dockFixedRows / dockRunningRows` 保存独立的两区行数（默认 4 / 2，各 1～20），旧配置缺失时补默认。`PaletteDockLayout` 按指定行数计算区域高度及容量；超出屏幕时减少行数，极短面板才缩小图标并隐藏名字。APP 的 rowCount 独立保留；控制器在每次呼出时计算两种布局，切换标签时保持窗口顶部和水平中心、调整尺寸并避开屏幕边缘，跨屏拖动后按当前屏幕重新适配。

`PaletteInteraction` 用 `PaletteGridRegion` 区分两份结果、页码及当前操作区域，共享查询和单个选中项；运行索引先经 `RunningAppList.excludingFixed` 按完整固定列表的身份或标准化路径去重，再接受查询，避免搜索别名使重复项回流。固定列表与原始运行列表变化时都重建运行索引。运行列表更新只校正运行区域页码，不改变固定页码或固定选择。统一搜索与每次呼出重置两页，`PaletteDockNavigation` 处理键盘跨分隔线。`PaletteAppPages` 接受 region，滚动会话也带 region 标识；两区复用图标缓存、邻页渲染和鼠标/触控板输入，各自维护位移。
