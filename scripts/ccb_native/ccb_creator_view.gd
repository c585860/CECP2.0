extends Control

# Pixel layout for the desktop creator. CCB owns all choices and modal input.
signal command(action: String, index: int)

const UI = preload("res://scripts/ccb_vanilla_theme.gd")
const PAPER := Color("#0b0d10")
const PANEL := Color("#111419")
const BAR := Color("#171a21")
const LINE := Color("#383f4b")
const BUTTON := Color("#242932")
const BLUE := Color("#243ea8")
const WHITE := Color("#f2f3f7")
const TEXT := Color("#cfd3dd")
const MUTED := Color("#a4aab8")
const CYAN := Color("#88d5dc")
const LINK := Color("#a6cbff")
const GREEN := Color("#008700")
const BRIGHT_GREEN := Color("#00ff00")
const BODY_SIZE := 16

var generation := -1
var page: Dictionary
var listing: Dictionary
var regular: Font
var medium: FontVariation
var bold: FontVariation
var input_shield: ColorRect
var scaffold: VBoxContainer
var top: VBoxContainer
var left: VBoxContainer
var list_header: VBoxContainer
var rows: ItemList
var detail_scroll: ScrollContainer
var details: VBoxContainer
var footer: PanelContainer
var extra: MenuButton
var menu_actions: Array[String] = []
var blank_icon: ImageTexture
var skin: Dictionary = {}
var last_width := -1
var last_focused := -1
var rows_signature: Array = []

func _ready() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	mouse_filter = MOUSE_FILTER_STOP
	regular = UI.interface_font()
	medium = FontVariation.new()
	medium.base_font = regular
	medium.variation_embolden = 0.35
	bold = FontVariation.new()
	bold.base_font = regular
	bold.variation_embolden = 0.85
	var image := Image.create_empty(20, 32, false, Image.FORMAT_RGBA8)
	blank_icon = ImageTexture.create_from_image(image)
	# The check uses the same game typeface as the row name; the transparent
	# icon gives ItemList the original board's row height without a raster icon.
	theme = Theme.new()
	theme.default_font = regular
	theme.default_font_size = BODY_SIZE
	input_shield = ColorRect.new()
	input_shield.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	input_shield.mouse_filter = MOUSE_FILTER_STOP
	input_shield.hide()
	add_child(input_shield)
	resized.connect(_on_resize)
	hide()

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), PAPER)

func _on_resize() -> void:
	if visible and not page.is_empty() and int(size.x) != last_width:
		_rebuild()

func present(frame: Dictionary, has_dialog: bool) -> void:
	if frame.has("creator_dialog"):
		generation = -1
		if is_instance_valid(extra) and extra.get_popup().visible:
			extra.get_popup().hide()
		input_shield.color = UI.MODAL_SHADE if has_dialog else Color.TRANSPARENT
		input_shield.show()
		show()
		return
	input_shield.hide()
	var snapshot: Array = frame.get("creator", [])
	if snapshot.size() != 2:
		if not visible:
			return
		hide()
		generation = -1
		page = {}
		listing = {}
		if scaffold:
			remove_child(scaffold)
			scaffold.queue_free()
			scaffold = null
		return
	var previous := page
	var previous_list := listing
	var opening := not visible
	page = snapshot[0]
	listing = snapshot[1]
	generation = int(frame.generation)
	show()
	if opening or previous.get("tab", -1) != page.tab or previous.get("expanded") != page.expanded or scaffold == null:
		_rebuild()
		return
	if previous == page and previous_list == listing:
		return
	if _header_changed(previous):
		_clear(top)
		_build_header()
	if previous_list != listing or previous.get("focused") != page.focused:
		_update_rows()
		if previous_list.get("filter") != listing.get("filter") or previous_list.get("category") != listing.get("category") or _list_count(previous_list) != _list_count(listing):
			_build_list_header()
	var summary_changed: bool = page.has("summary") and (previous.get("summary") != page.summary or _header_changed(previous))
	if summary_changed or previous.get("lines") != page.lines or previous.get("title") != page.title or previous.get("profession") != page.profession or previous.get("cost") != page.get("cost"):
		var old_scroll := detail_scroll.scroll_vertical
		_clear(details)
		_build_detail()
		detail_scroll.set_deferred("scroll_vertical", old_scroll if previous.focused == page.focused else 0)
	var steps := int(page.scroll) - int(previous.scroll)
	if steps:
		detail_scroll.set_deferred("scroll_vertical", detail_scroll.scroll_vertical + steps * maxi(40, int(detail_scroll.size.y) - 30))

func _header_changed(previous: Dictionary) -> bool:
	for k in ["name", "gender", "outfit", "age", "scenario", "profession", "rating", "balance"]:
		if previous.get(k) != page[k]:
			return true
	return false

func _zh(en: String, zh: String) -> String:
	return zh if page.lang == "zh_CN" else en

func _box(color: Color) -> StyleBoxFlat:
	if not skin.has(color):
		var style := StyleBoxFlat.new()
		style.bg_color = color
		skin[color] = style
	return skin[color]

func _clear(node: Node) -> void:
	for child in node.get_children():
		node.remove_child(child)
		child.queue_free()

func _panel(parent: Control, color: Color) -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", _box(color))
	parent.add_child(p)
	return p

func _margin(parent: Control, x: int, y: int) -> MarginContainer:
	var m := MarginContainer.new()
	for side in ["left", "right"]:
		m.add_theme_constant_override("margin_" + side, x)
	for side in ["top", "bottom"]:
		m.add_theme_constant_override("margin_" + side, y)
	parent.add_child(m)
	return m

func _column(parent: Control, gap: int = 0) -> VBoxContainer:
	var c := VBoxContainer.new()
	c.add_theme_constant_override("separation", gap)
	parent.add_child(c)
	return c

func _row(parent: Control, height: int, gap := 12) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.custom_minimum_size.y = height
	h.add_theme_constant_override("separation", gap)
	parent.add_child(h)
	return h

func _fill(parent: Control) -> void:
	var s := Control.new()
	s.mouse_filter = MOUSE_FILTER_IGNORE
	s.size_flags_horizontal = SIZE_EXPAND_FILL
	parent.add_child(s)

func _label(parent: Control, value: String, color := TEXT, px := BODY_SIZE, face: Font = null) -> Label:
	var l := Label.new()
	l.text = value
	l.add_theme_font_override("font", face if face else regular)
	l.add_theme_font_size_override("font_size", px)
	l.add_theme_color_override("font_color", color)
	parent.add_child(l)
	return l

func _button_skin(b: BaseButton, color: Color, fg := WHITE) -> void:
	b.focus_mode = FOCUS_NONE
	b.mouse_default_cursor_shape = CURSOR_POINTING_HAND
	b.add_theme_stylebox_override("normal", _box(color))
	b.add_theme_stylebox_override("hover", _box(Color("#313b50")))
	b.add_theme_stylebox_override("pressed", _box(BLUE))
	b.add_theme_color_override("font_color", fg)
	b.add_theme_font_override("font", medium)
	b.add_theme_font_size_override("font_size", 14)
	b.size_flags_vertical = SIZE_SHRINK_CENTER

func _button(parent: Control, title: String, action: String, w: int, h: int, color := BUTTON, fg := WHITE, index := -1) -> Button:
	var b := Button.new()
	b.text = title
	b.custom_minimum_size = Vector2(w, h)
	_button_skin(b, color, fg)
	b.pressed.connect(func(): command.emit(action, index))
	parent.add_child(b)
	return b

func _line(parent: Control) -> void:
	var line := ColorRect.new()
	line.color = LINE
	line.custom_minimum_size.y = 1
	line.mouse_filter = MOUSE_FILTER_IGNORE
	parent.add_child(line)

func _rebuild() -> void:
	last_width = int(size.x)
	if scaffold:
		remove_child(scaffold)
		scaffold.queue_free()
	scaffold = _column(self)
	scaffold.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	top = _column(scaffold)
	_build_header()
	var strip := _row(_margin(_panel(scaffold, PAPER), 16, 4), 39, 4)
	var tab_width := mini(91, maxi(45, int((size.x - 60) / 8)))
	for i in page.tabs.size():
		var active: bool = i == int(page.tab)
		var tab := _button(strip, page.tabs[i], "TAB", tab_width, 39, Color("#203994") if active else PAPER, WHITE if active else MUTED, i)
		tab.add_theme_font_size_override("font_size", BODY_SIZE)
	_line(scaffold)
	var body := _row(scaffold, 0, 0)
	body.size_flags_vertical = SIZE_EXPAND_FILL
	rows_signature = []
	last_focused = -1
	rows = null
	if int(page.tab) != 7:
		var sidebar := _panel(body, PANEL)
		sidebar.custom_minimum_size.x = floor(size.x * 0.301)
		left = _column(sidebar)
		list_header = _column(left)
		_build_list_header()
		var list_margin := _margin(left, 10, 10)
		list_margin.size_flags_vertical = SIZE_EXPAND_FILL
		rows = ItemList.new()
		rows.focus_mode = FOCUS_NONE
		rows.allow_reselect = true
		rows.fixed_icon_size = Vector2i(12, 38)
		rows.add_theme_constant_override("v_separation", 2)
		rows.add_theme_constant_override("icon_margin", 0)
		rows.add_theme_constant_override("inner_item_margin_left", 10)
		rows.add_theme_constant_override("inner_item_margin_top", 3)
		rows.add_theme_constant_override("inner_item_margin_bottom", 3)
		rows.add_theme_stylebox_override("panel", _box(PANEL))
		rows.add_theme_stylebox_override("selected", _box(BLUE))
		rows.add_theme_stylebox_override("selected_focus", _box(BLUE))
		rows.add_theme_color_override("font_color", TEXT)
		rows.add_theme_color_override("guide_color", Color.TRANSPARENT)
		rows.add_theme_color_override("font_selected_color", WHITE)
		rows.item_clicked.connect(_row_clicked)
		rows.item_activated.connect(func(index): command.emit("ACTIVATE", index))
		rows.draw.connect(_draw_row_notes)
		list_margin.add_child(rows)
		_update_rows()
		var divider := ColorRect.new()
		divider.custom_minimum_size.x = 1
		divider.color = LINE
		body.add_child(divider)
	var content := _panel(body, PAPER)
	content.size_flags_horizontal = SIZE_EXPAND_FILL
	detail_scroll = ScrollContainer.new()
	detail_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	content.add_child(detail_scroll)
	var overview := int(page.tab) == 7
	var pad := _margin(detail_scroll, 24 if overview else 25, 14 if overview else 20)
	pad.size_flags_horizontal = SIZE_EXPAND_FILL
	details = _column(pad, 10 if overview else 12)
	_build_detail()
	_line(scaffold)
	footer = _panel(scaffold, BAR)
	var foot := _row(_margin(footer, 20, 0), 46, 12)
	if not str(page.browse).is_empty():
		_label(foot, page.browse, LINK, 13)
		_label(foot, _zh("Browse", "浏览") + "　·", MUTED, 13)
	_label(foot, page.next_key, LINK, 13)
	_label(foot, _zh("Finish", "完成创建") if overview else _zh("Next", "下一页"), MUTED, 13)
	_fill(foot)
	_button(foot, _zh("‹  Previous", "‹  上一页"), "PREV_TAB", 104, 34)
	_button(foot, _zh("Finish", "完成创建") if int(page.tab) == 7 else _zh("Next  ›", "下一页  ›"), "NEXT_TAB", 112, 34, BLUE)
	move_child(input_shield, -1)

func _build_header() -> void:
	var title := _row(_margin(_panel(top, BAR), 24, 0), 53)
	_label(title, _zh("Create Character", "角色创建"), WHITE, 21, bold)
	_fill(title)
	if not str(page.balance).is_empty():
		_colored_label(title, page.balance)
	var area := _column(_margin(_panel(top, PANEL), 24, 0))
	var compact := size.x < (760 if page.lang == "zh_CN" else 920)
	var id := _row(area, 40, 8 if compact else 12)
	_label(id, _zh("Basic info", "基本信息"), WHITE, 15, medium)
	var name_text := str(page.name) if not str(page.name).is_empty() else _zh("Random name", "随机姓名")
	var name_label := _label(id, name_text, WHITE, BODY_SIZE, medium)
	name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	name_label.custom_minimum_size.x = minf(130 if size.x >= 1000 else 88, medium.get_string_size(name_text, HORIZONTAL_ALIGNMENT_LEFT, -1, BODY_SIZE).x + 2)
	name_label.tooltip_text = name_text
	_button(id, _zh("Rename", "改名"), "CHANGE_NAME", 60, 26)
	_identity_field(id, _zh("Gender", "角色性别"), page.gender, _zh("Change gender", "更换性别"), "CHANGE_GENDER", 80)
	if size.x >= 1000:
		_label(id, "·", MUTED)
		var who := _label(id, str(page.scenario) + "　/　" + str(page.profession), TEXT, 15, medium)
		who.size_flags_horizontal = SIZE_EXPAND_FILL
		who.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	else:
		_fill(id)
	var tools := _row(area, 32, 8) if compact else id
	_button(tools, _zh("Save template", "保存模板"), "SAVE_TEMPLATE", 80, 26)
	_build_menu(tools)
	if compact:
		_fill(tools)
	_button(tools, _zh("Collapse info  ▴", "收起基本信息 ▴") if page.expanded else _zh("Expand info  ▾", "展开基本信息 ▾"), "TOGGLE_TOP_BAR", 116, 26, PANEL, LINK)
	if page.expanded:
		var info := _row(area, 35, 12)
		_identity_field(info, _zh("Clothing gender", "服装性别"), page.outfit, _zh("Change clothing gender", "更换服装性别"), "CHANGE_OUTFIT", 104)
		_identity_field(info, _zh("Age", "年龄"), page.age, _zh("Edit age", "修改年龄"), "CHANGE_AGE", 80)
		var split_rating := size.x < 1160
		if not split_rating:
			_label(info, "│", LINE, 14)
		_ratings(_row(area, 30, 6) if split_rating else info)
	_line(top)

func _identity_field(parent: Control, label: String, value: String, caption: String, action: String, width: int) -> void:
	var field := _row(parent, 26, 8)
	_label(field, label, CYAN, 13, medium)
	_label(field, value, WHITE, 14)
	_button(field, caption, action, width, 26)

func _plain(s: String) -> String:
	var regex := RegEx.create_from_string("</?color[^>]*>")
	return regex.sub(s, "", true)

func _colored_label(parent: Control, source: String) -> void:
	var rating := source.replace("<color_c_", "<color_").strip_edges()
	var rich := RichTextLabel.new()
	rich.bbcode_enabled = true
	rich.fit_content = true
	rich.scroll_active = false
	rich.mouse_filter = MOUSE_FILTER_IGNORE
	rich.autowrap_mode = TextServer.AUTOWRAP_OFF
	rich.size_flags_vertical = SIZE_SHRINK_CENTER
	rich.add_theme_color_override("default_color", MUTED)
	rich.add_theme_font_override("normal_font", regular)
	rich.add_theme_font_size_override("normal_font_size", 13)
	rich.custom_minimum_size.x = regular.get_string_size(_plain(rating), HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x + 2
	rich.text = UI.ccb_markup_to_bbcode(rating).replace("#ff5555", "#f49c89").replace("#ffff55", "#ecc068")
	parent.add_child(rich)

func _ratings(parent: Control) -> void:
	var parts := str(page.rating).replace("|", "  ").split("  ", false)
	for part in parts:
		var entry := part.strip_edges()
		if entry.is_empty():
			continue
		var pivot := entry.find("<color")
		if pivot < 0:
			var label := _label(parent, entry.trim_suffix("：").trim_suffix(":"), MUTED, 13)
			label.custom_minimum_size.x = 32
		else:
			var group := _row(parent, 25, 7)
			group.custom_minimum_size.x = 88 if size.x >= 1000 else 72
			_label(group, entry.left(pivot).strip_edges().trim_suffix("：").trim_suffix(":"), MUTED, 13)
			_colored_label(group, entry.substr(pivot))

func _menu_item(menu: PopupMenu, title: String, action: String) -> void:
	menu.add_item(title, menu_actions.size())
	menu_actions.append(action)

func _build_menu(parent: Control) -> void:
	extra = MenuButton.new()
	extra.flat = false
	extra.text = _zh("More ▾", "更多 ▾")
	extra.tooltip_text = _zh("More character actions", "更多创角操作")
	extra.custom_minimum_size = Vector2(66, 26)
	_button_skin(extra, BUTTON)
	parent.add_child(extra)
	var popup := extra.get_popup()
	menu_actions = []
	_menu_item(popup, _zh("Random name", "随机姓名"), "RANDOMIZE_CHAR_NAME")
	_menu_item(popup, _zh("Random description", "随机描述"), "RANDOMIZE_CHAR_DESCRIPTION")
	_menu_item(popup, _zh("Reset calendar", "重置日历"), "RESET_CALENDAR")
	if page.filterable:
		_menu_item(popup, _zh("Filter list", "筛选列表"), "UILIST.FILTER")
	if page.reroll:
		_menu_item(popup, _zh("Reroll character", "重新随机角色"), "REROLL_CHARACTER")
		_menu_item(popup, _zh("Keep scenario", "保留场景重新随机"), "REROLL_CHARACTER_WITH_SCENARIO")
	_menu_item(popup, _zh("Keybindings", "键位帮助"), "HELP_KEYBINDINGS")
	popup.id_pressed.connect(func(i): command.emit(menu_actions[i], -1))

func _list_count(data: Dictionary) -> String:
	var total := int(data.get("total", 0))
	return str(total) if str(data.get("filter", "")).is_empty() else "%d/%d" % [data.get("rows", []).size(), total]

func _build_list_header() -> void:
	_clear(list_header)
	var head := _row(_margin(list_header, 20, 0), 53, 8)
	_label(head, page.list, WHITE, 17, medium)
	_fill(head)
	var filter := str(listing.get("filter", ""))
	_label(head, _list_count(listing) + _zh(" items", " 项"), MUTED, 13)
	_line(list_header)
	var cat := str(listing.get("category", ""))
	if not cat.is_empty():
		var catrow := _row(_margin(list_header, 12, 0), 28, 8)
		var prev := Button.new()
		prev.text = "‹"
		_button_skin(prev, PANEL, LINK)
		catrow.add_child(prev)
		prev.pressed.connect(func(): command.emit("UILIST.LEFT", -1))
		_label(catrow, cat, MUTED, 13)
		var next := Button.new()
		next.text = "›"
		_button_skin(next, PANEL, LINK)
		catrow.add_child(next)
		next.pressed.connect(func(): command.emit("UILIST.RIGHT", -1))
	if not filter.is_empty():
		_label(list_header, "  /  " + filter, LINK, 13)

func _row_clicked(index: int, _pos: Vector2, button: int) -> void:
	if button == MOUSE_BUTTON_LEFT:
		command.emit("BROWSE", index)

func _draw_row_notes() -> void:
	if not is_instance_valid(rows) or rows.item_count == 0:
		return
	var first := maxi(0, rows.get_item_at_position(Vector2(2, 1)))
	var last := mini(rows.item_count - 1, first + ceili(rows.size.y / 38.0) + 1)
	var scroll := rows.get_v_scroll_bar().value
	for i in range(first, last + 1):
		var note := str(rows.get_item_metadata(i))
		if note.is_empty():
			continue
		var rect := rows.get_item_rect(i)
		var y := rect.position.y - scroll + (rect.size.y - regular.get_height(13)) * 0.5 + regular.get_ascent(13)
		var x := rows.size.x - 16 - regular.get_string_size(note, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
		rows.draw_string(regular, Vector2(x, y), note, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, MUTED)

func _update_rows() -> void:
	if rows == null:
		return
	var data: Array = listing.get("rows", [])
	var changed := data != rows_signature
	var scroll := rows.get_v_scroll_bar().value
	if changed:
		rows.clear()
		rows_signature = data
		for item in data:
			var title := str(item[1])
			var note := str(item[4])
			var room := maxf(50, size.x * 0.301 - 88 - regular.get_string_size(note, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x)
			if not note.is_empty() and regular.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, BODY_SIZE).x > room:
				while title.length() > 1 and regular.get_string_size(title + "…", HORIZONTAL_ALIGNMENT_LEFT, -1, BODY_SIZE).x > room:
					title = title.left(-1)
				title += "…"
			var idx := rows.add_item(("✓   " if item[2] else "    ") + title, blank_icon)
			rows.set_item_metadata(idx, note)
			rows.set_item_tooltip(idx, str(item[1]))
			rows.set_item_custom_fg_color(idx, GREEN if item[2] else (TEXT if item[3] else MUTED))
		rows.get_v_scroll_bar().set_deferred("value", scroll)
	if not changed and last_focused >= 0 and last_focused < data.size():
		var old: Array = data[last_focused]
		rows.set_item_custom_fg_color(last_focused, GREEN if old[2] else (TEXT if old[3] else MUTED))
	last_focused = -1
	for i in data.size():
		if int(data[i][0]) == int(page.focused):
			last_focused = i
			rows.select(i)
			rows.add_theme_color_override("font_selected_color", BRIGHT_GREEN if data[i][2] else WHITE)
			rows.set_item_custom_fg_color(i, BRIGHT_GREEN if data[i][2] else WHITE)
			rows.ensure_current_is_visible()
			break

func _summary_section(parent: Control, title: String, tab := -1) -> VBoxContainer:
	var section := _column(_margin(_panel(parent, PANEL), 14, 8), 4)
	var heading := _row(section, 25, 8)
	_label(heading, title, WHITE, 17, medium)
	if tab >= 0:
		_fill(heading)
		_button(heading, _zh("Edit ", "调整") + title, "TAB", 78, 24, BUTTON, WHITE, tab)
	return section

func _summary_value(parent: Control, title: String, value: String, caption := "", action := "", index := -1) -> void:
	var row := _row(parent, 24, 9)
	_label(row, title, MUTED, 13).custom_minimum_size.x = 62 if page.lang == "zh_CN" else 90
	var content := _label(row, value, TEXT, 14)
	content.size_flags_horizontal = SIZE_EXPAND_FILL
	content.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	if not action.is_empty():
		_button(row, caption, action, 50, 22, BUTTON, WHITE, index).tooltip_text = caption + " · " + title

func _summary_tags(parent: Control, values: Array, selected := false) -> void:
	if values.is_empty():
		_label(parent, _zh("None", "无"), MUTED, 14)
		return
	var flow := HFlowContainer.new()
	flow.add_theme_constant_override("h_separation", 6)
	flow.add_theme_constant_override("v_separation", 5)
	parent.add_child(flow)
	for item in values:
		var value := str(item)
		if selected:
			value = "✓ " + value.trim_prefix("✓ ")
		var tag := _label(_margin(_panel(flow, BUTTON), 8, 2), value, Color("#88d5aa") if selected else TEXT, 14)
		# Long localized names wrap within their column, including modded entries.
		tag.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		tag.custom_minimum_size.x = minf(regular.get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x + 1, _summary_column_width() - 66)

func _summary_column_count() -> int:
	return 3 if size.x >= 1100 else (2 if size.x >= 800 else 1)

func _summary_column_width() -> float:
	var count := _summary_column_count()
	return (size.x - 64.0 - 12.0 * (count - 1)) / count

func _build_summary(data: Dictionary) -> void:
	var heading := _row(details, 36)
	_label(heading, _zh("Character summary", "角色总结"), WHITE, 25, bold)
	_fill(heading)
	_button(heading, _zh("Edit attributes", "调整属性"), "TAB", 84, 26, BUTTON, WHITE, 4)
	var metrics := _row(details, 52, 8)
	for stat: Array in data.stats:
		var tile := _panel(metrics, BAR)
		tile.size_flags_horizontal = SIZE_EXPAND_FILL
		var value := _row(_margin(tile, 12 if size.x < 800 else 16, 0), 52, 4)
		_label(value, str(stat[0]), MUTED, 15, medium)
		_fill(value)
		_label(value, str(int(stat[1])), WHITE, 25, bold)

	var group := _row(details, 0, 12)
	var columns: Array[VBoxContainer] = []
	for i in _summary_column_count():
		var column := _column(group, 10)
		column.size_flags_horizontal = SIZE_EXPAND_FILL
		columns.append(column)
	var fields: Dictionary = data.fields
	var start := _summary_section(columns[0], _zh("Starting conditions", "开局设定"))
	var change := _zh("Change", "更换")
	_summary_value(start, _zh("Scenario", "场景"), page.scenario, change, "TAB", 1)
	_summary_value(start, _zh("Profession", "职业"), page.profession, change, "TAB", 2)
	_summary_value(start, _zh("Location", "起始地点"), " · ".join(fields.get("location", [])), _zh("Select", "选择"), "CHOOSE_LOCATION")
	if data.has("outskirts"):
		_summary_value(start, _zh("Far outskirts", "远郊开局"), _zh("On", "开启") if data.outskirts else _zh("Off", "关闭"), _zh("Toggle", "切换"), "TOGGLE_START_OUTSKIRTS")
	if fields.has("city"):
		_summary_value(start, _zh("Starting city", "起始城市"), " · ".join(fields.city), _zh("Select", "选择"), "CHOOSE_CITY")
	_summary_value(start, _zh("Vehicle", "起始载具"), " · ".join(fields.get("vehicle", [])))
	var body := _summary_section(columns[0], _zh("Physical details", "身体信息"))
	var edit := _zh("Edit", "修改")
	_summary_value(body, _zh("Age", "年龄"), page.age, edit, "CHANGE_AGE")
	_summary_value(body, _zh("Height", "身高"), data.height, edit, "CHANGE_HEIGHT")
	_summary_value(body, _zh("Blood type", "血型"), data.blood, edit, "CHANGE_BLOOD_TYPE")

	var choices := columns[mini(1, columns.size() - 1)]
	_summary_tags(_summary_section(choices, page.tabs[3], 3), fields.get("backgrounds", []), true)
	_summary_tags(_summary_section(choices, page.tabs[5], 5), fields.get("traits", []), true)
	var training := columns.back() as VBoxContainer
	var skills: Array[String] = []
	for skill: Array in data.skills:
		skills.append("%s  %d" % [skill[0], int(skill[1])])
	_summary_tags(_summary_section(training, page.tabs[6], 6), skills)
	_summary_tags(_summary_section(training, _zh("Proficiencies", "专长")), fields.get("proficiencies", []))
	if fields.has("bionics"):
		_summary_tags(_summary_section(training, _zh("Bionics", "仿生装置")), fields.bionics)

func _build_detail() -> void:
	if page.has("summary"):
		_build_summary(page.summary)
		return
	var bar := _row(details, 48)
	var heading := _label(bar, str(page.title) if not str(page.title).is_empty() else (_zh("Summary", "总结") if int(page.tab) == 7 else _zh("No entries", "未找到任何条目")), WHITE, 28, bold)
	heading.size_flags_horizontal = SIZE_EXPAND_FILL
	heading.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	if int(page.focused) >= 0:
		if not str(page.action).is_empty():
			_button(bar, page.action, "CONFIRM", 122, 34)
		elif int(page.tab) in [4, 6]:
			_button(bar, "−", "DECREASE_VALUE", 36, 32)
			_button(bar, "+", "INCREASE_VALUE", 36, 32)
	_line(details)
	var source := _plain(str(page.get("origin", "")))
	for item in page.lines:
		var kind := str(item[0])
		var caption := str(item[1]).strip_edges()
		var value := str(item[2])
		if caption.is_empty() or (not source.is_empty() and caption == source):
			continue
		if kind == "button":
			if value not in ["CONFIRM","DECREASE_VALUE","INCREASE_VALUE"]:
				var row := _row(details, 28)
				_button(row, caption, value, 120, 26)
		elif kind == "pair":
			var line := _row(details, 48, 16)
			var name_label := _label(line, caption.trim_suffix(":").trim_suffix("："), CYAN, 15, medium)
			name_label.custom_minimum_size.x = 96
			var val := _label(line, value)
			val.size_flags_horizontal = SIZE_EXPAND_FILL
			val.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		elif kind == "accent":
			var section := _row(details, 32)
			_label(section, caption, CYAN, 15, medium)
			var rule := ColorRect.new()
			rule.color = BUTTON
			rule.custom_minimum_size.y = 1
			rule.size_flags_horizontal = SIZE_EXPAND_FILL
			rule.size_flags_vertical = SIZE_SHRINK_CENTER
			section.add_child(rule)
		else:
			var l := _label(details, caption, Color("#ffab9a") if kind == "warning" else (Color("#88d5aa") if kind == "green" else TEXT))
			l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	if page.has("rules"):
		var section := _row(details, 32)
		_label(section, _zh("Allocation rules", "分配规则"), CYAN, 15, medium)
		var rule := ColorRect.new()
		rule.color = BUTTON
		rule.custom_minimum_size.y = 1
		rule.size_flags_horizontal = SIZE_EXPAND_FILL
		rule.size_flags_vertical = SIZE_SHRINK_CENTER
		section.add_child(rule)
		var values := [_zh("Free allocation", "自由分配"), _zh("Free selection", "自由选择"), _zh("Free upgrades", "自由提升")]
		if page.rules == "single":
			values.fill(_zh("Shared pool", "共享点数池"))
		elif page.rules == "multi":
			values = [_zh("Stat points", "属性点"), _zh("Trait and remaining stat points", "特性点与剩余属性点"), _zh("Skill and remaining points", "技能点与其他剩余点数")]
		var captions := [_zh("Stats", "属性"), _zh("Traits", "特性"), _zh("Skills", "技能")]
		for i in values.size():
			var row := _row(details, 30)
			_label(row, captions[i], MUTED, 14).custom_minimum_size.x = 136
			_label(row, values[i])
	if page.has("cost"):
		_line(details)
		var foot := _row(details, 36, 12)
		_label(foot, _zh("Point impact", "点数影响"), MUTED, 13)
		_label(foot, str(int(page.cost)) + _zh(" pts", " 点"), TEXT, 14)
		_label(foot, "　" + _zh("Selected profession", "已选职业"), MUTED, 13)
		_label(foot, page.profession, Color("#88d5aa"), BODY_SIZE, medium)
		if not source.is_empty():
			foot.tooltip_text = source
	if page.has("unavailable"):
		var warning := _label(details, _plain(page.unavailable), Color("#ffab9a"))
		warning.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
