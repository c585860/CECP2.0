#!/usr/bin/env python3
"""
Deterministic zh_CN .mo translation supplement tool for CECP2.0 / CCB.
Preserves all 70,913 existing translations in cataclysm-dda.mo and adds/completes
Chinese translations for newer CCB UI strings: Options, Graphics/Tileset/Minimap/Display,
Trade UI, Inventory UI, Item Categories, World/Mod Manager, Character Creator,
Advanced Inventory, Crafting GUI, and Scarlet Storm weather/events.
"""
import gettext
import io
import pathlib
import struct
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
MO_PATH = ROOT / "Cataclysm-Cleanwater-Bomb" / "lang" / "mo" / "zh_CN" / "LC_MESSAGES" / "cataclysm-dda.mo"
RELEASE_MO_PATH = ROOT / "release" / "ccb_data" / "lang" / "mo" / "zh_CN" / "LC_MESSAGES" / "cataclysm-dda.mo"

TRANSLATIONS: dict[str, str] = {
    # === Options Groups & Descriptions (Graphics / Sound / General / Interface / World / Android / Debug) ===
    "Tileset options": "贴图包选项",
    "Options regarding tileset.": "贴图包与图形渲染相关设置。",
    "Color overlay options": "色彩叠加选项",
    "Options regarding color overlay.": "夜视与光照色彩叠加相关设置。",
    "Pixel minimap options": "像素小地图选项",
    "Options regarding pixel minimap.": "像素小地图显示与缩放相关设置。",
    "Graphical display options": "图形显示选项",
    "Options regarding graphical display.": "窗口、渲染后端与图形显示相关设置。",
    "Soundpack options": "音效包选项",
    "Options regarding soundpack.": "音效包与音乐音量相关设置。",
    "Terminal display options": "终端显示选项",
    "Options regarding terminal display.": "终端行列尺寸与显示相关设置。",
    "ASCII graphic options": "ASCII 图形选项",
    "Options regarding ASCII graphic.": "字符界面与 ASCII 艺术图形相关设置。",
    "Font settings": "字体设置",
    "Animation options": "动画选项",
    "Options regarding animations.": "生物移动、受击、攻击与弹道动画设置。",
    "Occlusion options": "遮挡透视选项",
    "Options regarding occlusion.": "高大贴图遮挡透明化与收起设置。",
    "Auto pickup options": "自动拾取选项",
    "Options regarding auto pickup.": "自动拾取物品相关设置。",
    "Auto features options": "自动化功能选项",
    "Options regarding auto features.": "自动砸尸、自动挖掘、自动拾取等自动化设置。",
    "Player safety options": "玩家安全选项",
    "Options regarding player safety.": "危险提示与安全确认相关设置。",
    "Safe mode options": "安全模式选项",
    "Options regarding safe mode.": "安全模式警报与默认状态设置。",
    "Autosave options": "自动存档选项",
    "Options regarding autosave.": "自动保存频率与时机设置。",
    "Auto notes options": "自动标记选项",
    "Options regarding auto notes.": "大地图自动备注标记设置。",
    "Misc Options": "杂项选项",
    "Misc options": "杂项选项",
    "Miscellaneous options.": "其他杂项设置。",
    "Measurement units": "计量单位",
    "Options regarding measurement units.": "时间、重量、体积与温度单位设置。",
    "Naming options": "命名显示选项",
    "Options regarding the naming of items.": "物品名称与品牌显示相关设置。",
    "Accessibility options": "辅助功能选项",
    "Options regarding the accessibility.": "拼音检索、读屏与操作确认辅助设置。",
    "Vehicle interface options": "载具界面选项",
    "Options regarding vehicle interface.": "载具建造与驾驶界面相关设置。",
    "Sidebar interface options": "侧边栏界面选项",
    "Options regarding sidebar interface.": "右侧信息面板与状态栏设置。",
    "QOL options": "体验优化（QOL）选项",
    "Options regarding QOL.": "便捷交互与体验优化设置。",
    "Mouse control options": "鼠标控制选项",
    "Options regarding mouse control.": "鼠标点击与悬停控制相关设置。",
    "Inventory stats options": "背包统计选项",
    "Game world options": "游戏世界选项",
    "Character progression options": "角色成长选项",
    "Options regarding character skill progression.": "角色技能成长速率相关设置。",
    "Monster properties options": "怪物属性选项",
    "Options regarding monster properties.": "怪物演化、繁殖与属性设置。",
    "World time options": "世界时间选项",
    "Options regarding the passage of time in the world.": "季节长度与昼夜时间设置。",
    "Crop options": "农作物选项",
    "Options regarding crop growth, harvest yield and water consumption.": "农作物生长速度、产量与耗水设置。",
    "Android display options": "安卓显示选项",
    "Options regarding Android system bars and display insets.": "安卓系统状态栏与全面屏安全区设置。",
    "Android keyboard options": "安卓键盘选项",
    "Options regarding Android keyboard.": "安卓虚拟键盘相关设置。",
    "Android joystick options": "安卓摇杆选项",
    "Options regarding Android joystick.": "安卓虚拟摇杆相关设置。",
    "Android shortcut options": "安卓快捷键选项",
    "Options regarding Android shortcut.": "安卓快捷按钮相关设置。",
    "Android gestures options": "安卓手势选项",
    "Options regarding Android gestures.": "安卓触控与双指缩放手势设置。",
    "Shortcut screen options": "快捷屏幕选项",
    "Options regarding shortcut screen.": "快捷面板显示相关设置。",
    "Options regarding in-game shortcut.": "局内快捷按钮相关设置。",

    # === Options Items & Values ===
    "Performance": "性能",
    "HUD layout": "HUD 布局",
    "Previous": "上一项",
    "Next": "下一项",
    "This page is invalid": "此页面无效",
    "Colored lighting": "彩色光照",
    "Classic": "经典",
    "Smooth filtered": "平滑滤波",
    "Blend light into memory": "光照融入地图记忆",
    "Show overlay icons over creatures": "在生物上方显示状态图标",
    "Graphical vehicle display": "载具图形化显示",
    "Vehicle part colors": "载具部件着色",
    "If true, vehicle parts are drawn tinted with their assigned or painted colors.": "若开启，载具部件将按涂装或材质颜色着色绘制。",
    "Character creation preview": "创角界面贴图预览",
    "Experimental 3D renderer": "实验性 3D 渲染器",
    "3D distant terrain": "3D 远景地形",
    "GPU backend": "GPU 渲染后端",
    "software": "软件渲染",
    "Terminal size": "终端尺寸模式",
    "Automatic": "自动",
    "Manual": "手动",
    "Chinese glyph ranges in ImGui": "ImGui 加载完整中文字形",
    "If true, vector fonts may look better.": "若开启，矢量字体渲染会更清晰平滑。",
    "Enable ASCII art in item/monster descriptions": "在物品/怪物说明中启用 ASCII 插图",
    "Use tiles": "使用贴图包",
    "If true, renders the map using graphical tilesets with Godot GPU lighting.": "若开启，使用图形贴图包与 Godot GPU 动态光照渲染地图。",
    "Choose tileset": "选择贴图包",
    "Choose the tileset you want to use (drop new packs into gfx/ to auto-detect).": "选择要使用的贴图包（将新贴图包放入 gfx/ 目录即可自动识别）。",
    "Use separate tileset for far": "远景缩小时使用独立贴图包",
    "Submap prefetch distance": "子地图预取距离",
    "Render preparation workers": "渲染准备线程数",
    "Visibility calculation workers": "视野计算线程数",
    "Monster reachability preparation workers": "怪物寻路预计算线程数",
    "Legacy multithreading": "旧版多线程模式",
    "Shared worker pool size": "共享工作线程池大小",
    "Map generation": "地图生成模式",
    "North America": "北美地貌",
    "Classic random": "经典随机",
    "Monster evolution slowdown": "怪物演化减速倍率",
    "Egg-laying speed": "产卵速度",
    "Live-birth speed": "胎生速度",
    "Crop growth speed": "作物生长速度",
    "Multiplier for crop growth speed.  Higher values make crops grow faster.": "农作物生长速度倍率，数值越高长得越快。",
    "Crop harvest yield": "作物收获产量",
    "Multiplier for the number of crops harvested from a plant.": "单株作物收获产量倍率。",
    "Crop water consumption": "作物耗水量",
    "Crops can wither from overgrowth": "作物过熟枯萎",
    "Max item in square": "单格最大物品数",
    "How many items could place in one tile.": "单个地图格最多允许放置的物品数量。",
    "Default tile volume (L)": "单格默认容量（升）",
    "How many liters of item could place in one tile.": "单个地图格默认允许堆放的物品体积（升）。",
    "Pickup range": "拾取范围",
    "Faction territory permission checks": "派系领地权限检查",
    "Legacy Multipool": "传统多点数池",
    "Show values for character creation": "创角界面显示数值",
    "Handle occlusion by high sprites": "处理高大贴图遮挡",
    "Prevent occlusion via transparency": "半透明防遮挡",
    "Prevent occlusion by using semi-transparent sprites.": "通过半透明显示高大遮挡物来避免挡住角色。",
    "Prevent occlusion via retraction": "收起高大贴图防遮挡",
    "Prevent occlusion by retracting high sprites.": "通过临时压低/收起高大贴图来避免挡住角色。",
    "Minimum distance for auto occlusion handling": "自动遮挡处理最小距离",
    "Maximum distance for auto occlusion handling": "自动遮挡处理最大距离",
    "Warn if file integrity check fails": "文件完整性校验失败时警告",
    "Skip verification step during loading": "载入时跳过校验步骤",
    "No error popup": "禁止弹出报错窗口",
    "If enabled, debug message won't popup on the screen.": "若开启，调试报错信息将不再在屏幕弹窗打断游戏。",
    "Disable automatic pocket insertion by default": "默认禁用自动装入口袋",
    "Pulp or Dismember": "砸碎或肢解",
    "Pulp or Dismember Adjacent": "砸碎或肢解相邻尸体",
    "Pulp or Dismember Zombie Only": "仅砸碎或肢解丧尸",
    "Pulp or Dismember Adjacent Zombie Only": "仅砸碎或肢解相邻丧尸",
    "Acid hazard warnings": "酸液危险警告",
    "Force smart engine controller off": "强制关闭智能引擎控制器",
    "Safe mode default state": "安全模式默认状态",
    "The default state of safe mode when starting game.": "开始游戏时安全模式的默认开关状态。",
    "World data compression": "世界存档压缩",
    "If true, new worlds store data in a compressed format.": "若开启，新建世界将以压缩格式保存数据以节省磁盘空间。",
    "Show day/month": "显示月/日",
    "Show day/month instead of season in time displays.": "在时间显示中用具体月/日代替季节天数。",
    "Show vitamin masses": "显示维生素质量",
    "Item measure prefix": "物品计量前缀",
    "Unit": "单位",
    "Count": "数量",
    "Smart default display type": "智能默认显示方式",
    "Additional messages in the log": "日志显示额外消息",
    "If true, some additional messages will be shown in the sidebar message log.": "若开启，消息日志将显示更多额外事件提示。",
    "Items on the ground": "地面物品提示",
    "Special monster movement": "怪物特殊移动",
    "Monster attempts to free itself": "怪物挣脱束缚",
    "Monster/NPC attacking monster/NPC": "怪物/NPC 互相攻击",
    "Show drug brand names": "显示药品品牌名",
    "Use pinyin in search": "搜索支持拼音检索",
    "Unload your bow etc after canceling shooting": "取消瞄准后自动卸下弓箭等弹药",
    "If true, weapons like bow and slingshot will be unloaded when quitting aim UI.": "若开启，退出瞄准界面时会自动卸下弓/弹弓上的箭矢。",
    "Query on item disassembly": "拆解物品前询问确认",
    "If true, will query before disassembling items.": "若开启，拆解物品前会弹出确认提示。",
    "Query on terrain/furniture deconstruction": "拆除地形/家具前询问确认",
    "If true, will query before deconstructing terrain/furniture.": "若开启，拆除地形或家具前会弹出确认提示。",
    "Highlight unread items": "高亮未读物品",
    "If true, highlight unread items to allow tracking of newly discovered items.": "若开启，新发现的物品会被高亮显示便于追踪。",
    "Screen reader mode": "屏幕阅读器模式",
    "Show mod source": "显示模组来源",
    "Show item health": "显示物品耐久度",
    "Show item health bars, descriptions like reinforced, scratched etc. or both.": "显示物品耐久条、文字描述（如加固、划伤）或两者同时显示。",
    "Descriptions": "文字描述",
    "Favorited item's mark position": "收藏标记显示位置",
    "Prefix": "前缀",
    "Suffix": "后缀",
    "Enable mouse": "启用鼠标",
    "Enable input from mouse.": "启用鼠标点击与滚轮输入。",
    "Show max-sized spaces": "显示最大可用空间",
    "Display the max-sized pocket space when different from the current free space.": "当最大口袋空间与当前剩余空间不同时予以显示。",
    "Show 'other' spaces": "显示“其他”口袋空间",
    "Asynchronous projectiles": "异步弹道渲染",
    "Draw bullets as lines": "以射线绘制子弹弹道",
    "Creature movement animation": "生物移动动画",
    "Player movement animation": "玩家移动动画",
    "Player attack animation": "玩家攻击动画",
    "Player hit animation": "玩家受击动画",
    "Creature movement animation time": "生物移动动画时长",
    "Creature movement animation curve": "生物移动动画曲线",
    "Smooth": "平滑",
    "Parabola": "抛物线",
    "Leap": "跳跃",
    "Creature animation framerate": "生物动画帧率",
    "Creature hit animation": "生物受击动画",
    "Creature hit animation time": "生物受击动画时长",
    "Creature hit animation style": "生物受击动画样式",
    "Bounce": "回弹",
    "Knockback": "击退",
    "Creature attack animation": "生物攻击动画",
    "Creature attack animation time": "生物攻击动画时长",
    "Screen shake on loud sounds": "巨响屏幕震动",
    "If true, loud nearby sounds such as explosions shake the screen.": "若开启，附近的爆炸等巨响会引发屏幕震动。",
    "Screen shake threshold": "震屏音量阈值",
    "Screen shake intensity": "震屏强度",
    "Blinking effects speed": "闪烁效果速度",
    "The speed of every blinking effects in ms.": "所有闪烁提示效果的间隔毫秒数。",
    "Tap an option to change it.  Use the arrows to choose the previous or next value.": "点击选项进行修改，或使用方向键切换上一个/下一个数值。",
    "Select an option to change it. Use the arrows or keyboard to choose a value.": "选中选项后，使用方向键或键盘修改其数值。",
    "Long press selects a map tile": "长按选中地图格",
    "Tile selection zoom": "选格缩放倍率",
    "Continuous pinch zoom": "连续双指缩放",
    "Minimum map zoom": "最小地图缩放",
    "Maximum map zoom": "最大地图缩放",
    "Android system bars": "安卓系统栏",
    "Show system bars": "显示系统状态栏",
    "Edge-to-edge fullscreen": "全面屏无边框",
    "Confine display to safe area": "限制显示在安全区域内",

    # === Trade UI & Inventory UI (Screenshot 1!) ===
    "Bulk Volume:": "散装体积：",
    "Total Weight:": "总重量：",
    "Total Volume:": "总体积：",
    "Contents Weight:": "内容物重量：",
    "Largest Space Free:": "最大剩余空间：",
    "Largest Space": "最大空间",
    "Longest Space": "最长空间",
    "Selected": "已选",
    "Free: ": "剩余：",
    "Other: ": "其他：",
    "Won't sell their own equipment": "不出售自用装备",
    "inventory ui mode\x04categories": "按分类",
    "inventory ui mode\x04hierarchy": "按容器层级",
    "count\x04%1$s of %2$s": "%1$s / %2$s",
    "Destination has no pockets.": "目标物品没有可用口袋。",
    "Select pocket": "选择口袋",
    "%s - %s/%s | %d moves": "%s - %s/%s | %d 行动点",
    "%s contains no pockets that can contain item.": "%s 中没有能容纳该物品的口袋。",
    "Cannot put item in pocket: %s": "无法放入该口袋：%s",
    "Numpad ON": "小键盘已开启",
    "That is not an integer.": "输入的不是有效整数。",
    "%s well": "%s 槽",
    "magazine well": "弹匣井",
    "top up %s": "补满 %s",
    "ITEMS TO HAUL": "待拖拽物品",
    "Cannot haul contents of containers": "无法直接拖拽容器内的物品",

    # === Item Categories (item_category.json — fixes Screenshot 1 headers!) ===
    "Files": "电子文件",
    "Software": "软件",
    "Guns": "枪械",
    "Magazines": "弹匣",
    "Ammo": "弹药",
    "Weapons": "武器",
    "Tools": "工具",
    "Clothing": "衣物",
    "Food": "食物",
    "Drugs": "药品",
    "Manuals": "技能手册",
    "Books": "书籍",
    "Maps": "地图",
    "Mods": "配件/模组",
    "Mutagens": "诱变剂",
    "Bionics": "生化插件",
    "Currency": "货币",
    "Vehicle parts": "载具部件",
    "Other": "其他",
    "Fuel": "燃料",
    "Seeds": "种子",
    "Martial arts manuals": "武术秘籍",
    "Traps": "陷阱",
    "Chemical stuff": "化学制剂",
    "Spare parts": "零配件",
    "Containers": "容器",
    "Artifacts": "奇物",
    "Keys": "钥匙",
    "Corpses": "尸体",
    "Tool magazines": "工具电池/弹仓",
    "Armor": "护甲",
    "Exosuit": "外骨骼",
    "Items worn": "穿戴装备",
    "Integrated": "内置组件",
    "Bionic fuel source": "生化能源",
    "Weapon held": "手持武器",

    # === Advanced Inventory & Crafting GUI ===
    "Advanced inventory": "高级物品管理",
    "none": "无",
    "density": "密度",
    "offensive power": "攻击力",
    "barter value / volume": "交易价值/体积",
    "barter value / weight": "交易价值/重量",
    "amount": "数量",
    "The %s would spill if stored there.  Store its contents first?": "放入 %s 会导致内部液体洒出。是否先转移其内容物？",
    "Unwield the %s?": "收起手中的 %s？",
    "None of the items can be moved there.": "没有任何物品可以移动到此处。",
    "You already have everything in that container.": "该容器内已经装有所有这些物品。",
    "Source container isn't valid.": "源容器无效。",
    "Source container can't be unloaded.": "无法从源容器卸载。",
    "Destination container can't be reloaded.": "无法装填到目标容器。",
    "You can't put items there.": "无法把物品放到那里。",
    "Putting on everything from your inventory would be tricky.  Try equipping one by one.": "无法一次性穿戴背包里所有衣物，请逐件穿戴。",
    "room or weight capacity": "空间或负重上限",
    "weight capacity": "负重上限",
    "There isn't enough %s.  Attempt to move as much as you can?": "%s 不足，是否尽可能多地移动？",
    "You aren't dragging a vehicle.": "你当前没有拖拽任何载具。",
    "That isn't a container.": "那不是一个容器。",
    "You aren't in a container.": "你当前未选中任何容器。",
    "You can't put the %s inside itself.": "不能把 %s 放进它自己里面。",
    "The %s would spill; it must be on the ground or wielded.": "%s 会洒出，必须放在地上或拿在手里。",
    "The %1$s is already in the %2$s.": "%1$s 已经在 %2$s 里了。",
    "The %1$s is already there.": "%1$s 已经在那里了。",
    "Wield instead?": "改为手持？",
    "Could not put %1$s into %2$s.": "无法将 %1$s 放入 %2$s。",
    "Could not put %1$s into %2$s, %3$s.": "无法将 %1$s 放入 %2$s：%3$s。",
    "The %s is already in your inventory.  You may want to (U)nload": "%s 已经在你的背包里了，你可能想按 (U) 卸载。",
    "You have no space for the %s.": "你没有足够空间容纳 %s。",
    "Nothing to unload.": "没有可卸载的内容。",
    "There's no vehicle storage space there.": "该位置没有载具储物空间。",
    "Spilt liquids cannot be picked back up.  Try mopping them up instead.": "洒出的液体无法直接拾取，请使用拖把清理。",
    "No pocket can contain the %s.": "没有任何口袋装得下 %s。",
    "The destination is already full.": "目标位置已满。",
    "Value without modifier\x04base": "基础",
    "crafting gui\x04Activate": "激活",
    "crafting gui\x04Exit nav": "退出导航",
    "crafting gui\x04Back": "返回",

    # === World Factory / Mod Manager / Main Menu / Character Creator ===
    "Custom options": "自定义选项",
    "Random name": "随机名称",
    "Mods": "模组",
    "Advanced": "高级选项",
    "All mods": "全部模组",
    "Load order": "加载顺序",
    "Available mods": "可用模组",
    "Mod load order": "模组加载顺序",
    "Details": "详情",
    "Select a mod to view its details.": "选择一个模组以查看其详细说明。",
    "No active mods.": "当前无已启用模组。",
    "No matching mods.": "没有匹配的模组。",
    "Add": "添加",
    "Remove": "移除",
    "Move up": "上移",
    "Move down": "下移",
    "Save default": "设为默认",
    "Unable to create new world: %s conflicts with %s.": "无法创建世界：%s 与 %s 冲突。",
    "World name": "世界名称",
    "World name is empty. Randomize the name?": "世界名称为空，是否随机生成一个名称？",
    " --- conflicts with %s": " --- 与 %s 冲突",
    "Missing mod": "缺少模组",
    "World mods": "世界模组",
    "Mod conflict": "模组冲突",
    "Unable to add %s. It conflicts with %s.": "无法添加 %s：它与 %s 冲突。",
    "Unable to add mod": "无法添加模组",
    "This mod or one of its dependencies is unavailable. See the description for details.": "该模组或其依赖项不可用，请查看模组说明。",
    "Filter mods": "筛选模组",
    "Default mods": "默认模组",
    "Saved list of active mods as default.": "已将当前模组列表保存为默认配置。",
    "Advanced settings are active. Reset them before changing this slider.": "当前已启用高级自定义设置，调整此滑块前请先重置高级选项。",
    "Reset advanced options": "重置高级选项",
    "Currently using customized advanced options. Reset world options to defaults?": "当前使用了自定义高级选项，是否将世界选项重置为默认？",
    "Randomizing will replace customized advanced options.": "随机化将会覆盖你自定义的高级选项。",
    "Finish world": "完成世界创建",
    "World name is empty. A random name will be generated.": "世界名称为空，将自动随机生成。",
    "Abort world generation": "中止世界生成",
    "Abort": "中止",
    "Compressing maps [%d/%d]": "正在压缩地图 [%d/%d]",
    "Compressing overmaps [%d/%d]": "正在压缩大地图 [%d/%d]",
    "Compressing map memory [%d/%d]": "正在压缩地图记忆 [%d/%d]",
    "Compressing main save files [%d/%d]": "正在压缩主存档文件 [%d/%d]",
    "Cleaning up [%d/%d]": "正在清理临时文件 [%d/%d]",
    "Decompressing maps [%d/%d]": "正在解压地图 [%d/%d]",
    "Decompressing overmaps [%d/%d]": "正在解压大地图 [%d/%d]",
    "Decompressing map memory [%d/%d]": "正在解压地图记忆 [%d/%d]",
    "Decompressing main save files [%d/%d]": "正在解压主存档文件 [%d/%d]",
    "Main Menu": "主菜单",
    "Custom Character": "自定义角色",
    "Preset Character": "预设角色",
    "No entries found!": "未找到任何条目！",
    "Preview": "预览",
    "active": "已启用",
    "Transfer": "转移角色",
    "Point mode: Survivor (unlimited)": "点数模式：幸存者（无限制）",
    "Points remaining: %s": "剩余点数：%s",
    "Create any survivor you want.  Stats, traits and skills are not limited by points.": "自由创建任意幸存者，属性、特性与技能不受点数限制。",
    "Legacy single-pool creation.  Stats, traits, scenario, profession, backgrounds and skills all draw from one shared pool.": "传统单点数池模式：属性、特性、开局、职业与技能共用一个点数池。",
    "Legacy multiple-pool creation.  Stat points may pay for traits or skills, and trait points may pay for skills, but points cannot be borrowed in the opposite direction.": "传统多点数池模式：属性点可用于特性或技能，特性点可用于技能，不可逆向借用。",
    "Transferred characters bypass character creation.": "转移角色将跳过角色创建流程。",
    "Spendable points (shared, not additive) — stats: %1$s, traits: %2$s, skills: %3$s": "可用点数（共享非累加）— 属性：%1$s，特性：%2$s，技能：%3$s",
    "Select a style.\n": "请选择一种风格。\n",

    # === Scarlet Storm & Weather (CCB native storm alerts) ===
    "Strange Lung Irritation": "异常肺部刺激",
    "You've been breathing strange mist and fog, and it doesn't feel quite right.": "你吸入了诡异的猩红酸雾，肺部感到阵阵灼痛与不适。",
    "You suddenly feel like you can breath again.": "你突然觉得呼吸顺畅了许多。",
    "A wall of scarlet dust climbs out of the horizon, devouring the light.  Veins of crimson lightning fork through it, frozen for a tense breath.  Next you notice the smell - like a freshly chlorinated pool, with the aftertaste of battery acid.  It doesn't seem safe to breathe.\n\nIt's coming.":
        "一堵猩红的尘墙从地平线升起，吞噬了所有光线。暗红的闪电在其中分叉凝固，令人窒息。紧接着，你闻到一股刺鼻的气味——像刚洒满漂白氯水的泳池，还夹杂着蓄电池酸液的呛味。这空气绝对不能直接呼吸。\n\n它来了。",
    "You suddenly notice billowing, scarlet clouds that consume the horizon.  Crimson and yellow lightning strikes and lingers a moment.  Next you notice the smell - like a freshly chlorinated pool, with the aftertaste of battery acid.  It doesn't seem safe to breathe.\n\nSomething is coming.":
        "你猛然发觉翻涌的猩红云层正吞噬整个地平线，赤红与明黄的闪电劈落并诡异地滞留片刻。空气中迅速弥漫开氯水与蓄电池酸液般的刺鼻气息，绝不适合直接呼吸。\n\n有什么东西正在逼近。",
    "Dust and crimson mist roll across the sky.  Red and gold lightning splits the clouds, hanging and burning.  Next you notice the smell - like a freshly chlorinated pool, with the aftertaste of battery acid.  It doesn't seem safe to breathe.\n\nSomething is coming.":
        "尘埃与猩红浓雾席卷天际，红金交错的闪电撕裂云层并灼烧悬停。刺鼻的氯气与酸液味扑面而来，令人难以呼吸。\n\n某种灾厄正在逼近。",
    "The horizon boils with churning, scarlet clouds, vast beyond reckoning.  Crimson lightning cracks, silently, frozen for too long to be right.  Next you notice the smell - like a freshly chlorinated pool, with the aftertaste of battery acid.  It doesn't seem safe to breathe.\n\nSomething draws near.":
        "地平线上翻腾着浩瀚无垠的猩红风暴云，无声的赤红闪电在空中反常地定格良久。空气里涌来漂白剂与电池酸液的辛辣臭味，绝不安全。\n\n有东西正在靠近。",
    "You catch it first from the corner of your eye: a colossal storm, blood-red, swallowing the sky.  Next you notice the smell - like a freshly chlorinated pool, with the aftertaste of battery acid.  It doesn't seem safe to breathe.\n\nSomething is out there.":
        "眼角余光骤然掠过一场血红的庞大风暴，正将整片天空吞没。紧接着是泳池氯水混杂酸液般的刺鼻气息，呼吸已不再安全。\n\n外头有东西来了。",
    "A dense fog spills over the horizon like an open wound.  It almost seems to fall from normal storm clouds like a perverse waterfall.  Next you notice the smell - like a freshly chlorinated pool, with the aftertaste of battery acid.  It doesn't seem safe to breathe.\n\nLightning, first gold, then crimson, forks across the sky.  Something is coming.":
        "浓重的红雾如撕裂的伤口般漫过地平线，仿佛诡异的瀑布从乌云中倾泻而下。漂白水与酸液般的呛鼻气味迅速扩散，不宜直接吸入。\n\n先是金色、继而猩红的闪电划破长空——风暴正在迫近。",
    "You notice an enormous stain upon the sky - a churning scarlet cloud, swallowing everything.  Next you notice the smell - like a freshly chlorinated pool, with the aftertaste of battery acid.  It doesn't seem safe to breathe.\n\nIt's coming.":
        "天空仿佛被泼上一块巨大的血污——翻滚的猩红巨云正吞噬一切。空气中满是刺鼻的氯水与电池酸味，呼吸变得危险。\n\n它来了。",
    "At first it looks like smoke, then a storm cloud - scarlet fog, billowing and churning, and backed by crooked, yellow lightning.  Like a screaming face it vomits itself upon the horizon.  Next you notice the smell - like a freshly chlorinated pool, with the aftertaste of battery acid.  It doesn't seem safe to breathe.\n\nIt's coming.":
        "起初像浓烟，转瞬便化作翻滚咆哮的猩红风暴云，扭曲的黄色闪电在其间狂舞。刺鼻的氯气与酸液味扑面而来，呼吸极不安全。\n\n它来了。",
    "You notice the horizon vanish into scarlet fog.  Crimson and gold shatter the sky as a bolt of lightning crosses it, grasping at the clear skies surrounding the storm.  Next you notice the smell - like a freshly chlorinated pool, with the aftertaste of battery acid.  It doesn't seem safe to breathe.\n\nIt's coming.  Slowly.  But surely.":
        "地平线已彻底隐没在猩红迷雾之中，赤金闪电撕碎天空。漂白氯水与蓄电池酸液般的恶臭瞬间袭来，空气不再安全。\n\n它正缓慢而无可阻挡地逼近。",
    "The sky before you is consumed, replaced by a churning wall of scarlet storm clouds.  Lightning flashes several times.  It lingers for too long.  Too still.  Too easy.  Too silent.  Next you notice the smell - like a freshly chlorinated pool, with the aftertaste of battery acid.  It doesn't seem safe to breathe.\n\nSomething is out there.  Something is coming.":
        "眼前整片天空都被翻涌的猩红风暴墙吞噬，数道无声闪电反常地凝固在半空。紧接着涌来令人窒息的氯气与酸液味。\n\n外头有东西来了，风暴正在逼近。",
    "Early Portal Storm": "初期传送门风暴",
    "Distant Portal Storm": "远处传送门风暴",
    "Scarlet Storm": "猩红风暴",
    "Distant Scarlet Storm": "远处猩红风暴",
    "Approaching Scarlet Storm": "逼近的猩红风暴",
}


def read_mo(path: pathlib.Path) -> dict[bytes, bytes]:
    raw = path.read_bytes()
    magic, _rev, count, off_orig, off_trans = struct.unpack("<IIIII", raw[:20])
    if magic != 0x950412DE:
        raise ValueError(f"Unsupported .mo magic: {hex(magic)}")
    entries: dict[bytes, bytes] = {}
    for i in range(count):
        ol, oo = struct.unpack_from("<II", raw, off_orig + i * 8)
        tl, to = struct.unpack_from("<II", raw, off_trans + i * 8)
        entries[raw[oo : oo + ol]] = raw[to : to + tl]
    return entries


def write_mo(entries: dict[bytes, bytes]) -> bytes:
    keys = sorted(entries.keys())
    n = len(keys)
    header_size = 28
    orig_table_off = header_size
    trans_table_off = orig_table_off + n * 8
    str_off = trans_table_off + n * 8

    orig_meta = []
    trans_meta = []
    orig_blobs = bytearray()
    trans_blobs = bytearray()

    cur = str_off
    for k in keys:
        orig_meta.append((len(k), cur))
        orig_blobs.extend(k)
        orig_blobs.append(0)
        cur += len(k) + 1
    for k in keys:
        v = entries[k]
        trans_meta.append((len(v), cur))
        trans_blobs.extend(v)
        trans_blobs.append(0)
        cur += len(v) + 1

    out = bytearray()
    out.extend(struct.pack("<7I", 0x950412DE, 0, n, orig_table_off, trans_table_off, 0, 0))
    for length, offset in orig_meta:
        out.extend(struct.pack("<II", length, offset))
    for length, offset in trans_meta:
        out.extend(struct.pack("<II", length, offset))
    out.extend(orig_blobs)
    out.extend(trans_blobs)
    return bytes(out)


def main() -> int:
    if not MO_PATH.is_file():
        print(f"[FAIL] Base MO not found: {MO_PATH}", file=sys.stderr)
        return 1

    entries = read_mo(MO_PATH)
    before = len(entries)
    added = 0
    updated = 0
    for src, dst in TRANSLATIONS.items():
        kb = src.encode("utf-8")
        vb = dst.encode("utf-8")
        if kb not in entries:
            added += 1
            entries[kb] = vb
        elif entries[kb] != vb:
            updated += 1
            entries[kb] = vb

    blob = write_mo(entries)
    # Self-verify with Python's GNUTranslations before writing to disk!
    tr = gettext.GNUTranslations(io.BytesIO(blob))
    assert tr.gettext("Tileset options") == "贴图包选项"
    assert tr.gettext("Bulk Volume:") == "散装体积："
    assert tr.gettext("Won't sell their own equipment") == "不出售自用装备"
    assert tr.gettext("Items worn") == "穿戴装备"
    assert tr.pgettext("inventory ui mode", "categories") == "按分类"

    MO_PATH.write_bytes(blob)
    print(f"[OK] Patched {MO_PATH}: {before} -> {len(entries)} entries (+{added} added, {updated} updated)")

    if RELEASE_MO_PATH.parent.is_dir():
        RELEASE_MO_PATH.write_bytes(blob)
        print(f"[OK] Synced {RELEASE_MO_PATH}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
