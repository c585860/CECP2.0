# 大灾变窗口分层与内边距交接

打开「创建世界」时，启动菜单应整页退场。按 Esc 中止创建时，创建页留在原位并压暗，只有最上面的确认框保持原亮度、接收操作。截图里的正文贴着边框，「否」挤到右边，解决这两个问题的入口分别在终端合成层和原生弹窗布局层。本文适用于桌面大灾变 CCB 路径，实机视觉验收由项目负责人操作。[修复前截图](docs/screenshots/terminal-ui/worldgen-modal-before.png)

## 界面应当怎样叠放

| 从后到前 | 绘制和输入规则 |
| --- | --- |
| 地图与游戏 HUD | 地形格由 2D 或 3D 视口显示。前景窗口覆盖的区域连空白格也要覆盖，避免地图、准星或旧字透出来。 |
| 当前页面 | 创建世界这类页面有自己的整屏背景。居中的表单可以比屏幕窄，两侧也属于当前页面。退出整页才恢复启动菜单。 |
| 阻塞窗口 | 当前页上覆盖一层 45% 黑色遮罩，窗口本身不透明。打开下一层确认或帮助时，亮度和输入归属随栈顶切换。关闭一层返回其直接父层。 |
| 属于栈顶的浮层 | 下拉列表等交互浮层可在所属窗口外响应点击。只读提示随所属窗口显示，提示区域本身不扩大鼠标可操作范围。 |

原生桥接在 UI 线程按真实绘制顺序记录窗口、可见范围和所属关系。ImTui 的 Child 随父窗口提交，curses 的列表栏、说明栏等子窗随同一个根窗口刷新。ImTui 绘制完成时，平台后端调用 `capture_window_layers()` 保存各层。随后每次发布字符帧时，`composite_window_layers()` 将已采集的窗口叠到当前 curses 底图上。输入轮询触发的发布也走这条路径。Godot 通过与字符帧同代的 `ccb_copy_terminal_windows_v1` 取得窗口列表，用同一组格坐标裁剪边框、遮罩和鼠标热区。[窗口记录接口](native/ccb_bridge/bridge_window_layers.hpp) · [窗口合成](native/ccb_bridge/bridge_window_layers.cpp) · [平台绘制入口](native/ccb_bridge/platform_imgui.cpp) · [帧协议](native/ccb_bridge/ccb_bridge_api.h) · [Godot 桥接](native/ccb_engine_gd.cpp) · [终端绘制](scripts/ccb_native/ccb_terminal_overlay.gd)

## 统一的窗口内边距

| 布局对象 | 度量和实现 |
| --- | --- |
| 标准独立窗口 | 整页表单、多栏列表和长说明的边框内左右各留 **2 列**，上下各留 **1 行**。curses 的线框本身占一格，首个正文的本地坐标为 `(3, 2)`。ImTui 和 Godot 的像素细边框不另占一整格。 |
| 开始页上拉栏、短选项菜单 | 边框内左右各留 **1 列**，首尾不加空行。开始页按最长选项、选中标记和快捷键定宽，切换栏目后重新锚定在按钮上方。Godot 启动器每项至少 24 像素高。普通自适应列表在最多 8 项、单列、无说明和标签页时也使用紧凑菜单布局。 |
| 「设置 → 键位」和各界面的 `?` 帮助 | 根窗左右各留 **1 列**。标题独占一行，说明紧接标题，底部到最后一项为止。按未筛选的操作数定高，长表在固定的标题、说明和筛选栏下滚动。Godot 启动器「键位一览」、轻量预览按键帮助和地图右键选单沿用紧凑外框。 |
| 短确认框、单行输入框 | 独立窗口左右各留 **1 列**，上下各留 **1 行**。单行问题下一行直接放按钮。无说明的单行输入框使用相同留白，嵌入在父窗口中的输入栏沿用父布局。 |
| 长确认框 | 根据本次翻译和实际键名测量格宽。正文或按钮需要换行时使用标准留白，正文与按钮在空间允许时隔一行。按钮整体靠右，长正文可滚动。全屏确认使用标准布局。 |
| 有边框的 Godot 大灾变窗口 | 普通网格 8×20 像素，左右 16、上下 20 像素。可用宽度不足 640 或高度不足 480 时切换到 7×16 网格，对应左右 14、上下 16 像素。 |
| 嵌套内容 | 内容栏、滚动区、嵌入式输入框共用外窗给出的内容矩形。地图画布、常驻 HUD 和工具按钮使用各自的控件间距。标题占边框或独立标题栏，由控件类型决定。 |

原生代码从 `standard_padding`、`short_dialog_padding` 和 `short_menu_padding` 取间距。ImTui 在根窗口开始绘制时应用该窗口的测量值。折行、滚动高度和鼠标热区均来自同一内容矩形。中文和混排文本按显示格宽测量，颜色标签不占格。Godot 启动器上拉栏使用 `short_menu_box()`，标准外窗使用 `window_box()` 或 `set_window_margins()`。[终端间距常量](native/ccb_bridge/bridge_window_layout.hpp) · [确认框布局](native/ccb_bridge/query_popup_layout.inc) · [输入框布局](native/ccb_bridge/string_input_layout.inc) · [Godot 主题](scripts/ccb_vanilla_theme.gd)

## 修改入口

| 现象或任务 | 应看哪里 |
| --- | --- |
| 加载提示、进度文字或浮动文字发虚 | 游戏主题和原生终端共用 `interface_font()` 返回的更纱黑体。Unifont 补缺字。加载页提示及状态均为 16 像素，长文可换行。2D、3D 战斗飘字及输入法预编辑文字在绘制前将基线对齐到输出像素。排查时先核对实际控件使用的字体和字号，再检查窗口缩放后的基线位置。[字体与对齐](scripts/ccb_vanilla_theme.gd) · [加载页](scripts/ccb_native/ccb_native_host.gd) |
| 创建页漏出启动菜单、底部帮助和操作键挤在一起 | 向导整个生命周期持有整屏背景。表单在内容区排版，短屏保持所选项目可见，绘制与命中共用位置。[世界向导补丁](native/ccb_bridge/patch_worldfactory.py) · [表单布局](native/ccb_bridge/worldgen_form.inc) |
| 通用确认、文本输入或选择列表贴边 | 从 `query_popup`、`string_input_popup` 或 `uilist` 的布局入口调整。修改格子绘制时同步核对文字起点、按钮背景和点击格。[弹窗补丁](native/ccb_bridge/patch_popup.py) · [选择列表](native/ccb_bridge/patch_uilist.py) · [ImTui 格绘制](native/ccb_bridge/patch_imtui_cells.py) |
| 键位菜单下方大片空白、说明挤到按钮或筛选时窗口跳动 | 原生两个入口共用 `keybindings_ui`。打开时按译文、键名及操作数测量，宽度最多 100 列，窗口缩放时按当前可用宽度重新折行。筛选只更新列表。标题行的 `[X]` 绘制和命中共用三列。Godot 的 `KeyHelpScroll` 按正文折行后的高度和标题实际占用分配滚动区。[键位窗口布局](native/ccb_bridge/keybindings_layout.inc) · [输入上下文补丁](native/ccb_bridge/patch_input_context.py) · [Godot 主题](scripts/ccb_vanilla_theme.gd) |
| 确认框外的点击、滚轮、长按或输入法落到父页 | 核对栈顶窗口 ID 和可交互区域。宿主拦截框外事件，原生输入层也验证归属。换层时清理旧的重复键和鼠标状态，预编辑文本只跟随有效光标。[原生输入](native/ccb_bridge/platform_input.cpp) · [Godot 宿主](scripts/ccb_native/ccb_native_host.gd) |
| 设置、物品栏、消息等手写窗口坐标不齐 | 给独立窗口算一次外框和内容矩形。多栏界面用内部实际宽度切分，在 resize 回调中重算可见行、滚动和热区。先提交父框，再提交子窗。[通用 curses 窗口](native/ccb_bridge/patch_curses_windows.py) · [建造、对话与角色面板](native/ccb_bridge/patch_curses_panels.py) · [高级物品管理和穿戴分层](native/ccb_bridge/patch_equipment_windows.py) |
| 角色数据页（`@`）的边线、交点或留白 | 页眉单独占一行。各区在缩放时登记完整矩形，父窗通过 `border_helper` 统一绘制共享网格。子窗刷新正文，右端留一列给快捷键和滚动条与边线之间的空隙。80×24 下复用顶部留白，保留底部列表的可选行。排查断线可先切换属性和技能，再开关键位帮助，观察同一处交点。[角色页布局](native/ccb_bridge/patch_curses_panels.py) |
| 义体、突变管理或小型文字报告 | 义体与突变页面共用外窗度量，内部标签、列表和详情各自分配宽高。士气、血液分析和启动菜单的长文也按可见行计算，长文沿用各自的输入上下文。[义体与突变](native/ccb_bridge/patch_body_windows.py) · [文字窗口入口](native/ccb_bridge/bridge_scrollable_text.hpp) · [启动菜单](native/ccb_bridge/patch_main_menu.py) |
| 日记或熟练度页面的分区互相覆盖 | 日记的日期、正文和编辑栏共用一个模态所有者。熟练度页先留出标题及快捷键行，再分配双栏，窄屏下按实际尺寸滚动。[日记与熟练度](native/ccb_bridge/patch_journal_windows.py) |
| 启动器或大灾变轻量预览里的独立窗口 | 启动器和角色创建使用大灾变主题的窗口外壳，预览中的物品、技能等面板通过主界面的共享容器布局。盛水数量使用单独的 Godot 确认窗。[启动器](scripts/main_menu.gd) · [角色创建](scripts/char_creator.gd) · [共享容器](scripts/main.gd) · [数量确认](scripts/item_ui.gd) |
| 新增页面、模态或更新上游 | 优先复用上述控件。自绘阻塞窗口为其实际输入循环登记 `ModalScope`，整页切换用页面背景。同一窗口内部的说明栏和分隔线随根窗口绘制。上游代码通过 CMake 生成桌面适配版，补丁应核对替换目标，生成文件位于本地构建目录。[UI 生命周期补丁](native/ccb_bridge/patch_ui_manager.py) · [构建注册表](native/ccb_bridge/CMakeLists.txt) |

## 容易踩到的问题

- **两层一起发暗，或弹出后留有旧边线。** 核对栈顶 ID 和所属窗口区域。先从遮罩中扣除顶层可见矩形，再扣其浮层。一个像素只能压暗一次，父边线也要按遮挡裁剪。
- **中文看着对齐却点不到。** 用同一套格坐标计算绘制与命中。经缩放的 Godot 鼠标坐标需先转为终端局部坐标。ImTui 的按钮格原点和中文宽字符的续格都值得检查。
- **缩小窗口后最后一项消失。** 用减去边框、上下留白和固定操作行后的真实高度分页。对长列表和说明保留滚动，尺寸变化后钳制滚动位置。双栏界面应把奇数宽度的余列分给其中一栏。
- **快速关闭再打开时读到旧浮层。** 字符和窗口元数据使用同一个 generation。代次失配时丢弃这次读取，下一帧重取。单看上次保存的矩形可能把新页面的输入也挡掉。
- **拉取新版 CCB 后生成失败。** 根据报错定位补丁锚点，对照新版原函数迁移，确认生成源仍进入 CMake 的编译目标。多个弹窗出现相同问题时，应先检查它们共用的控件。

## 构建与验收

从项目根目录，在可使用 MSVC x64、CMake 和 Ninja 的 Developer PowerShell 中运行以下命令。本工作区的 UCRT64 工具链位于 `build/toolchain/tuna`。脚本构建 `bin/ccb_bridge.dll` 和 `bin/cangling.dll`，重新启动项目即可加载这对产物。[构建脚本](tools/build_release.ps1)

```powershell
.\tools\build_release.ps1 -BuildOnly -ToolchainDir (Resolve-Path 'build\toolchain\tuna\msys64\ucrt64\bin')
```

本轮已完成两份 DLL 的增量编译。80×24 和 160×34 的无图形终端检查都测得中文「中止生成世界」确认框为 36×4 格，原先为 38×5 格。从上到下是空行、问题、按钮、空行。两档均验证了点击「否」、键盘 Y/N 和叠开帮助后返回。多行模组说明保留了标准留白。Godot 启动器另核对了短菜单随内容收缩，以及键盘滚动到长菜单最后一项。其他语言或键位按实际文案重新测量。

通用控件的调用方会继承新规范。自行用 curses 硬编码坐标的独立页面仍依赖各自的适配，本文在「修改入口」列出本轮覆盖的窗口族。其余手绘页面尚未逐个实机核对。仓库全量脚本扫描另检出既有的 `scripts/city.gd` 第 251 行 `_set` 签名错误，大灾变本轮的两份 DLL 编译和窗口检查均已通过。

补充检查覆盖了 80×24 和 160×34 终端。在「中止生成世界」确认框按 `?`，中文键位帮助均为 70×16 格，9 项操作全部可见。在开始页「设置 → 键位」按 End 能到末项，筛选至零项再取消后恢复列表，点击标题栏 `[X]` 的左括号能关闭。Godot 无图形检查覆盖了宽窗口下的内容定高和短窗口下的正文滚动。

收尾回归覆盖了两种边界情况。在确认框外按下鼠标，拖到「否」上松开，应留在确认框；随后直接点击「否」应返回。窗口失焦时，宿主用坐标 `(-1, -1)` 取消已转发的鼠标按键，并结束相机拖动。在 560×410 窗口启用 3D 后，工具栏保留一行，空间不足时将 F 键提示收入按钮的悬停说明。窗口加宽后会恢复完整标签。

工具栏的样式、宽度测量和快捷键显示由 `ccb_host_toolbar.gd` 管理。宿主通过 `add_action()` 传入标题、回调和可选快捷键，通过 `set_caption()` 更新状态文字。按钮和 F8、F9 共用各自的宿主动作。修改工具栏后，可用 Godot 的 `--headless --path . --script tools/verify_ccb_toolbar.gd` 核对窄屏标题、悬停说明和拉宽后的恢复行为。[工具栏](scripts/ccb_native/ccb_host_toolbar.gd) · [宿主动作](scripts/ccb_native/ccb_native_host.gd) · [回归脚本](tools/verify_ccb_toolbar.gd)

实机可沿以下路径抽查。

1. 在大灾变开始页依次指向「新游戏」「世界」或「设置」。上拉栏应在当前按钮上方随选项收缩，首尾紧凑，最后一项可用方向键和鼠标选中。
2. 进入「创建世界」并按 Esc。确认问题和按钮相邻，父页压暗。按 `?` 看键位说明和最后一项是否清晰，再按 Esc 返回确认框。点框外应留在此层，选「否」回到表单。
