extends SceneTree

const Host = preload("res://scripts/ccb_native/ccb_native_host.gd")
const Tiles = preload("res://scripts/undead_tiles.gd")
const OUT := "res://build/crafting-acceptance-shots"
var host: Host
var engine: RefCounted
var failures := 0


func _initialize() -> void:
	call_deferred("_run")


func check(ok: bool, label: String) -> void:
	print("[", "PASS" if ok else "FAIL", "] ", label)
	if not ok:
		failures += 1


func frame() -> Dictionary:
	return engine.poll_terminal_frame()


func find_text(f: Dictionary, needle: String, skip := Vector2i(-1, -1)) -> Vector2i:
	var data: PackedByteArray = f.get("cells", PackedByteArray())
	for y in range(f.get("rows", 0)):
		var line := ""
		var positions := PackedInt32Array()
		for x in range(f.cols):
			var off: int = (y * f.cols + x) * 16
			if data[off + 13] & 8:
				continue
			var cp := data.decode_u32(off)
			line += char(cp) if cp >= 32 else " "
			positions.append(x)
		var start := line.find(needle)
		while start >= 0:
			var pos := Vector2i(positions[start], y)
			if pos != skip:
				return pos
			start = line.find(needle, start + 1)
	return Vector2i(-1, -1)


func has(label: String) -> bool:
	return find_text(frame(), label).x >= 0


func check_menu_padding(last: bool) -> void:
	var f := frame()
	var data: PackedByteArray = f.cells
	var start := Vector2i(f.cols, f.rows)
	var end := Vector2i(-1, -1)
	var blue_min := int(f.cols)
	var blue_max := -1
	var title := find_text(f, "主菜单")
	var row := find_text(f, "导出向" if last else "查看帮助")
	for y in range(f.rows):
		for x in range(f.cols):
			var off: int = (y * f.cols + x) * 16
			if not (data[off + 13] & 2):
				continue
			start = start.min(Vector2i(x, y))
			end = end.max(Vector2i(x, y))
			if y == row.y and data.decode_u32(off + 8) != 0xff000000:
				blue_min = mini(blue_min, x)
				blue_max = maxi(blue_max, x)
	print("[ESC] frame=", start, "..", end, " row=", row, " blue=", blue_min, "..", blue_max)
	check(blue_min - start.x == 2 and end.x - blue_max == 2, "Esc 选中行左右各两格")
	check(title.x == blue_min and title.y - start.y == 1, "Esc 标题对齐且上方留一行")
	if last:
		check(end.y - row.y == 1, "Esc 末项可见且下方留一行")


func wait_ui(seconds := 0.25) -> void:
	await create_timer(seconds).timeout


func key(code: int, txt := "") -> void:
	engine.send_key(code, txt, false, false, false)
	await wait_ui()


func click(label: String) -> void:
	var p := find_text(frame(), label)
	check(p.x >= 0, "控件可见 " + label)
	if p.x < 0:
		return
	await mouse_at(p, MOUSE_BUTTON_LEFT)


func mouse_at(p: Vector2i, button: MouseButton, times := 1) -> void:
	var term := host._term_overlay
	var viewport_pos := term.get_global_transform_with_canvas() * ((Vector2(p) + Vector2(0.5, 0.5)) * Vector2(term.cell_w, term.cell_h))
	var pos := root.get_final_transform() * viewport_pos
	var motion := InputEventMouseMotion.new()
	motion.position = pos
	root.push_input(motion)
	await wait_ui(0.08)
	if button == MOUSE_BUTTON_NONE:
		return
	for i in times:
		var event := InputEventMouseButton.new()
		event.position = pos
		event.button_index = button
		event.pressed = true
		root.push_input(event)
		if button == MOUSE_BUTTON_LEFT:
			await wait_ui(0.08)
			event = event.duplicate()
			event.pressed = false
			root.push_input(event)
		await wait_ui(0.05)
	await wait_ui()


func region_text(rect: Rect2i) -> String:
	var f := frame()
	var data: PackedByteArray = f.cells
	var lines := PackedStringArray()
	for y in range(rect.position.y, mini(f.rows, rect.end.y)):
		var line := ""
		for x in range(rect.position.x, mini(f.cols, rect.end.x)):
			var cp := data.decode_u32((y * int(f.cols) + x) * 16)
			line += char(cp) if cp >= 32 else " "
		lines.append(line.rstrip(" "))
	return "\n".join(lines)


func check_wheel(rect: Rect2i, label: String) -> void:
	var pos := rect.get_center()
	await mouse_at(pos, MOUSE_BUTTON_WHEEL_UP, 8)
	var top := region_text(rect)
	await mouse_at(pos, MOUSE_BUTTON_WHEEL_DOWN)
	check(top != region_text(rect), label + " 向下滚动")
	await mouse_at(pos, MOUSE_BUTTON_WHEEL_UP)
	check(top == region_text(rect), label + " 向上回到原位")


func check_quality_links() -> void:
	await key(ord("f"), "f")
	engine.send_text_input("刺槌棒球棍")
	await wait_ui()
	await key(10, "\n")
	check(preview_id() == "goedendag_bat", "截图配方刺槌棒球棍")
	if preview_id() != "goedendag_bat":
		await key(ord("r"), "r")
		return
	var links := find_text(frame(), "[?]")
	check(links.x >= 0, "所需工具问号可见")
	if links.x >= 0:
		var qualities := ["锤打", "切割", "研磨", "钻孔"]
		for i in qualities.size():
			var p := links + Vector2i(0, i)
			var quality_pos := find_text(frame(), qualities[i])
			var result_region := Rect2i(int(frame().cols * 0.77), 12, 30, 15)
			var result_before := region_text(result_region)
			await mouse_at(p + Vector2i(-2, 0), MOUSE_BUTTON_NONE)
			var idle_fg: int = frame().cells.decode_u32((p.y * int(frame().cols) + p.x) * 16 + 4)
			var hover_ok := true
			for dx in range(-2, 5):
				await mouse_at(p + Vector2i(dx, 0), MOUSE_BUTTON_NONE)
				var f := frame()
				var fg: int = f.cells.decode_u32((p.y * int(f.cols) + p.x) * 16 + 4)
				hover_ok = hover_ok and ((fg != idle_fg) == (dx >= 0 and dx < 3))
			check(hover_ok, qualities[i] + " 悬停精确覆盖三个字符格")
			for dx in [-1, 3]:
				await mouse_at(p + Vector2i(dx, 0), MOUSE_BUTTON_LEFT)
				check(preview_id() == "goedendag_bat", qualities[i] + " 相邻空格 %d" % dx)
				if preview_id().is_empty():
					await key(27)
			await mouse_at(p + Vector2i(i % 3, 0), MOUSE_BUTTON_LEFT)
			check(preview_id().is_empty() and find_text(frame(), qualities[i], quality_pos).x >= 0, qualities[i] + " 可见字符打开对应详情")
			if preview_id().is_empty():
				if i == 0:
					await capture("craft-quality-providers")
				if i == 1:
					var background := Rect2i(2, 5, 25, 24)
					var before := region_text(background)
					await check_wheel(Rect2i(int(frame().cols / 2) - 12, 9, 24, 18), "工具详情弹窗")
					check(region_text(background) == before, "弹窗滚动时配方列表保持原位")
					await mouse_at(result_region.get_center(), MOUSE_BUTTON_WHEEL_DOWN, 2)
				await key(27)
				if i == 1:
					check(region_text(result_region) == result_before, "弹窗外滚轮不会改变底层成品位置")
		await capture("craft-quality-links")
		var first_quality := find_text(frame(), "锤打")
		await key(32, " ")
		await key(10, "\n")
		check(preview_id().is_empty() and find_text(frame(), "锤打", first_quality).x >= 0, "键盘导航打开首行工具详情")
		await key(27)
		await key(27)
	var right := find_text(frame(), "配方成品")
	if right.x >= 0:
		await check_wheel(Rect2i(int(frame().cols * 0.72), right.y, int(frame().cols * 0.26), frame().rows - right.y - 3), "成品属性")
	root.size = Vector2i(952, 530)
	await wait_ui(0.8)
	await check_wheel(Rect2i(45, 12, 68, 10), "窄窗制作需求")
	await mouse_at(Vector2i(60, 17), MOUSE_BUTTON_WHEEL_DOWN, 3)
	var scrolled := find_text(frame(), "[?]")
	var footer := find_text(frame(), "帮助")
	check(scrolled.x >= 0 and scrolled.y != footer.y, "滚动后工具问号可见")
	if scrolled.x >= 0 and scrolled.y != footer.y:
		await mouse_at(scrolled + Vector2i.RIGHT, MOUSE_BUTTON_LEFT)
		check(preview_id().is_empty() and (has("Other items:") or has("其他物品")), "窄窗滚动后点击问号打开工具详情")
		await key(27)
	await click("成品")
	await check_wheel(Rect2i(45, 12, 68, 10), "窄窗成品")
	await click("制作需求")
	root.size = Vector2i(1500, 900)
	await wait_ui(0.8)
	await key(ord("r"), "r")


func capture(name: String) -> void:
	if DisplayServer.get_name() == "headless":
		return
	await RenderingServer.frame_post_draw
	var file := ProjectSettings.globalize_path(OUT.path_join(name + ".png"))
	check(root.get_texture().get_image().save_png(file) == OK, name)


func preview_id() -> String:
	return str(frame().get("preview", {}).get("item_id", ""))


func inspect_item(label: String) -> String:
	var id := preview_id()
	var tile := Tiles.resolve_tile_id(id)
	check(not id.is_empty() and host._craft_preview.visible, label + " 帧内预览 " + id)
	check(not tile.is_empty(), label + " 当前图集 " + tile)
	check(has("制作时间") and has("成功率") and has("成品"), label + " 需求和属性")
	return id


func _run() -> void:
	root.size = Vector2i(1500, 900)
	host = Host.new()
	root.add_child(host)
	host.build(ThemeDB.fallback_font)
	engine = ClassDB.instantiate(&"CcbEngine")
	host.engine = engine
	var dir := ProjectSettings.globalize_path("res://build/crafting-test-%d" % OS.get_process_id())
	DirAccess.make_dir_recursive_absolute(dir.path_join("config"))
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	var options := FileAccess.open(dir.path_join("config/options.json"), FileAccess.WRITE)
	options.store_string(JSON.stringify([{"name": "USE_LANG", "value": "zh_CN"}, {"name": "TILES", "value": "UNDEAD_PEOPLE"}]))
	options.close()
	check(engine.start(host.resolve_ccb_root(), dir, 160, 40), "隔离测试存档")
	host.activate()
	var deadline := Time.get_ticks_msec() + 60000
	while Time.get_ticks_msec() < deadline and (engine.get_status() != "ready" or not has("直接游戏")):
		await wait_ui()
	await key(ord("D"), "D")
	deadline = Time.get_ticks_msec() + 75000
	while Time.get_ticks_msec() < deadline and not frame().get("has_terrain", false):
		if has("[Y]") or has("[是]"):
			await key(ord("Y"), "Y")
		elif has("直接游戏") and has("新游戏"):
			await key(10, "\n")
		elif has("选择") or has("(0)") or has("继续") or has("空格"):
			await key(10, "\n")
		else:
			await wait_ui()
	check(frame().get("has_terrain", false), "已进入游戏")
	if failures:
		await capture("startup-failure")
		host.shutdown_engine()
		quit(1)
		return
	await key(27)
	check(has("主菜单"), "Esc 主菜单")
	check_menu_padding(false)
	await capture("esc-menu")
	await key(0x103)
	check_menu_padding(true)
	await capture("esc-last")
	await key(27)
	await key(ord("&"), "&")
	await wait_ui(0.8)
	var wide := frame()
	var favorites := find_text(wide, "收藏")
	var search := find_text(wide, "搜索配方名称")
	var result := find_text(wide, "配方成品")
	check(int(wide.cols) >= 120 and favorites.x >= 0 and search.x >= 0 and result.x > search.x,
			"宽窗分类、搜索和成品三处入口")
	check(find_text(wide, "制作").y != favorites.y and search.y == favorites.y + 4,
			"分类栏从收藏开始，下方紧接面板和搜索框")
	check(not has("配方库") and not has("个配方") and not has(" 成品 "),
			"宽窗省去重复栏标题和总数")
	var first := inspect_item("配方一")
	await capture("craft-wide")
	var list_top := find_text(frame(), "▾ ")
	if list_top.x >= 0:
		await check_wheel(Rect2i(list_top, Vector2i(int(frame().cols * 0.20), frame().rows - list_top.y - 4)), "配方列表")
		check(preview_id() == first, "滚配方列表保留选择")
	await key(0x102)
	var second := inspect_item("配方二")
	check(first != second, "切换配方改变成品 ID")
	await capture("craft-second")
	await key(0x105)
	check(has("搜索配方名称"), "键盘选择子类")
	var was_empty := has("可制作 0")
	await click("▾ ")
	check(preview_id().is_empty() and has("可制作"), "收起分组后清空当前配方")
	await click("▸ ")
	check(preview_id() == first, "再次展开分组选择首个配方")
	await click("可制作")
	check(has("可制作") and (not was_empty or preview_id().is_empty()), "仅显示可制作配方")
	await click("全部 ")
	await click("搜索配方名称")
	check(preview_id().is_empty() and not host._craft_preview.visible, "搜索弹窗遮挡预览")
	engine.send_text_input("zzzz_no_recipe")
	await wait_ui()
	await key(10, "\n")
	check(has("zzzz_no_recipe") and preview_id().is_empty() and not has("制作时间"), "零结果清空详情")
	await key(ord("r"), "r")
	check(not preview_id().is_empty(), "重置后恢复当前分类")
	if has("自制长柄锤"):
		await key(ord("f"), "f")
		engine.send_text_input("自制长柄锤")
		await wait_ui()
		await key(10, "\n")
		check(has("自制长柄锤") and preview_id() == "homemade_polehammer", "原生搜索接受中文输入并回显")
		await key(ord("r"), "r")
	if was_empty:
		await key(10, "\n")
		check(preview_id().is_empty(), "原生确认弹窗遮挡预览")
		await key(27)
	await key(ord("b"), "b")
	check(has("2 x ") and has("批量") and not preview_id().is_empty(), "批量数量行")
	var batch_pos := find_text(frame(), "2 x ")
	if batch_pos.x >= 0:
		await check_wheel(Rect2i(batch_pos, Vector2i(28, 16)), "批量列表")
	await key(0x102)
	check(has("×3"), "批量第三行与计算数量同步")
	await key(27)
	await check_quality_links()
	root.size = Vector2i(960, 680)
	await wait_ui(0.8)
	check(int(frame().cols) == 120 and has("成品"), "120 列保留三栏")
	root.size = Vector2i(952, 680)
	await wait_ui(0.8)
	check(int(frame().cols) == 119, "119 列进入双栏")
	await capture("craft-narrow")
	await key(ord(">"), ">")
	check(preview_id().is_empty() and has("配方成品") and has("材质"), "键盘切到窄窗成品页")
	await capture("craft-narrow-result")
	await click("制作需求")
	check(not preview_id().is_empty(), "鼠标返回制作需求页")
	root.size = Vector2i(680, 570)
	await wait_ui(0.8)
	await check_wheel(Rect2i(14, 1, 63, 3), "大类标签")
	var subtab := find_text(frame(), "最近")
	if subtab.x < 0:
		subtab = find_text(frame(), "钝击")
	check(subtab.x >= 0, "子类标签可见")
	if subtab.x >= 0:
		await check_wheel(Rect2i(3, subtab.y, 22, 1), "子类标签")
	await key(27)
	check(preview_id().is_empty(), "退出制作清除预览")
	host.shutdown_engine()
	print("[RESULT] failures=", failures)
	quit(0 if failures == 0 else 1)
