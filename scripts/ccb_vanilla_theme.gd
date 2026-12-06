extends RefCounted

# Pure Vanilla Cataclysm-Cleanwater-Bomb (CCB) Terminal / ImGui Visual Style.
# Strictly matches Cataclysm-Cleanwater-Bomb/data/raw/imgui_styles/default_style.json
# and src/color.cpp:
#  - Pure black #000000 background (ImGuiCol_WindowBg: [0, 0, 0, 1])
#  - 0px sharp rectangular corners (NO rounded cards, NO glassmorphism, NO pills!)
#  - 1px crisp white/50% borders (ImGuiCol_Border: [1, 1, 1, 0.5])
#  - Cobalt-blue selection highlight (ImGuiCol_Header: [0.04, 0.04, 0.86, 0.65])
#  - Exact classic 16-color curses semantic palette + <color_*> markup parser

const BG_BLACK := Color(0.0, 0.0, 0.0, 1.0)
const BG_PANEL := Color(0.0, 0.0, 0.0, 0.98)
const BG_SUB := Color(0.03, 0.03, 0.03, 0.98)
const BG_SELECT := Color(0.04, 0.04, 0.86, 0.65)
const BG_HOVER := Color(0.04, 0.04, 0.86, 0.38)
const BG_ACTIVE := Color(0.07, 0.11, 0.92, 0.85)
const BG_INPUT := Color(0.04, 0.04, 0.04, 1.0)

const BORDER := Color(1.0, 1.0, 1.0, 0.50)
const BORDER_BRIGHT := Color(1.0, 1.0, 1.0, 0.88)
const BORDER_DIM := Color(0.45, 0.45, 0.45, 0.55)
const MODAL_SHADE := Color(0.0, 0.0, 0.0, 0.45)
const DEFAULT_CELL := Vector2i(8, 20)
const COMPACT_CELL := Vector2i(7, 16)
const DEFAULT_GRID_MIN := Vector2i(640, 480)
const UI_FONT_PATH := "res://art/fonts/SarasaFixedSC-Regular.ttf"
const FALLBACK_FONT_PATH := "res://art/fonts/unifont.ttf"
const FONT_SIZE_TITLE := 13
const FONT_SIZE_BODY := 12
const FONT_SIZE_COMPACT := 11
const FONT_SIZE_TINY := 10
const DEFAULT_UI_PRIMARY := Color(0.31, 0.90, 0.98, 1.0)
const DEFAULT_UI_SECONDARY := Color(0.41, 0.43, 0.48, 1.0)
const UI_THEME_PRESETS := [
	{"name": "赛博青蓝", "primary": Color(0.31, 0.90, 0.98, 1.0), "secondary": Color(0.41, 0.43, 0.48, 1.0)},
	{"name": "终端翠绿", "primary": Color(0.24, 0.94, 0.44, 1.0), "secondary": Color(0.27, 0.45, 0.32, 1.0)},
	{"name": "琥珀废土", "primary": Color(0.96, 0.72, 0.22, 1.0), "secondary": Color(0.50, 0.40, 0.24, 1.0)},
	{"name": "绯红警戒", "primary": Color(0.98, 0.36, 0.38, 1.0), "secondary": Color(0.48, 0.28, 0.31, 1.0)},
	{"name": "幽紫夜影", "primary": Color(0.73, 0.50, 0.98, 1.0), "secondary": Color(0.39, 0.32, 0.50, 1.0)},
	{"name": "极简纯白", "primary": Color(0.92, 0.94, 0.96, 1.0), "secondary": Color(0.38, 0.40, 0.44, 1.0)},
]
const HP_BAR_MODES := [
	["smart", "智能(受伤+鼠标)"],
	["always", "始终显示"],
	["mouse", "仅鼠标附近"],
	["injured", "仅受伤"],
	["off", "关闭"],
]
static var _ui_primary: Color = DEFAULT_UI_PRIMARY
static var _ui_secondary: Color = DEFAULT_UI_SECONDARY
static var _hp_bar_mode := "smart"
static var _ui_font: Font
static var _ui_font_medium: FontVariation
static var _ui_font_bold: FontVariation
const SEPARATOR := Color(0.55, 0.23, 0.38, 0.80) # exact ImGuiCol_Separator from default_style.json!

# Classic 16-color curses palette (exact CCB color.cpp)
const C_BLACK := Color("000000")
const C_RED := Color("dd2222")
const C_GREEN := Color("00aa00")
const C_BROWN := Color("aa6600")
const C_BLUE := Color("2244dd")
const C_MAGENTA := Color("aa22aa")
const C_CYAN := Color("0099bb")
const C_LTGRAY := Color("cccccc")
const C_DKGRAY := Color("666666")
const C_LTRED := Color("ff5555")
const C_LTGREEN := Color("33ff33")
const C_YELLOW := Color("ffff55")
const C_LTBLUE := Color("5588ff")
const C_PINK := Color("ff77cc")
const C_LTCYAN := Color("55ffff")
const C_WHITE := Color("ffffff")

const TAG_HEX := {
	"color_black": "000000",
	"color_red": "dd2222",
	"color_green": "00aa00",
	"color_brown": "aa6600",
	"color_blue": "3355ee",
	"color_magenta": "bb44bb",
	"color_cyan": "00aacc",
	"color_light_gray": "cccccc",
	"color_dark_gray": "666666",
	"color_light_red": "ff5555",
	"color_light_green": "33ff33",
	"color_yellow": "ffff55",
	"color_light_blue": "5588ff",
	"color_pink": "ff77cc",
	"color_light_cyan": "55ffff",
	"color_white": "ffffff",
}


static func interface_font() -> Font:
	if _ui_font == null:
		var primary := _load_font(UI_FONT_PATH)
		var fallback := _load_font(FALLBACK_FONT_PATH)
		if primary != null:
			if fallback != null:
				primary.fallbacks = [fallback]
			_ui_font = primary
		elif fallback != null:
			_ui_font = fallback
		else:
			var system := SystemFont.new()
			system.font_names = PackedStringArray(["Microsoft YaHei UI", "Noto Sans Mono CJK SC", "monospace"])
			system.hinting = TextServer.HINTING_NORMAL
			system.subpixel_positioning = TextServer.SUBPIXEL_POSITIONING_DISABLED
			_ui_font = system
	return _ui_font


static func interface_font_medium() -> Font:
	if _ui_font_medium == null:
		var base := interface_font()
		var fv := FontVariation.new()
		fv.base_font = base
		fv.variation_embolden = 0.28
		_ui_font_medium = fv
	return _ui_font_medium


static func interface_font_bold() -> Font:
	if _ui_font_bold == null:
		var base := interface_font()
		var fv := FontVariation.new()
		fv.base_font = base
		fv.variation_embolden = 0.58
		_ui_font_bold = fv
	return _ui_font_bold


static func draw_text_crisp(canvas: CanvasItem, font: Font, pos: Vector2, text: String,
		align := HORIZONTAL_ALIGNMENT_LEFT, width := -1.0, font_size := FONT_SIZE_BODY, color := C_LTGRAY) -> void:
	if font == null or text.is_empty():
		return
	var snapped := snap_text_position(canvas, pos)
	canvas.draw_string(font, snapped, text, align, width, font_size, color)


static func accent_primary() -> Color:
	return _ui_primary


static func accent_secondary() -> Color:
	return _ui_secondary


static func title_focused_bg() -> Color:
	return Color(_ui_primary.r * 0.16, _ui_primary.g * 0.16, _ui_primary.b * 0.18, 0.98)


static func title_unfocused_bg() -> Color:
	return Color(_ui_secondary.r * 0.13, _ui_secondary.g * 0.13, _ui_secondary.b * 0.15, 0.98)


static func button_active_bg() -> Color:
	return Color(_ui_primary.r * 0.17, _ui_primary.g * 0.17, _ui_primary.b * 0.19, 1.0)


static func button_hover_bg() -> Color:
	return Color(_ui_primary.r * 0.25, _ui_primary.g * 0.25, _ui_primary.b * 0.28, 1.0)


static func set_ui_colors(primary: Color, secondary: Color, user_dir := "") -> void:
	_ui_primary = Color(primary.r, primary.g, primary.b, 1.0)
	_ui_secondary = Color(secondary.r, secondary.g, secondary.b, 1.0)
	if not user_dir.is_empty():
		save_ui_colors(user_dir)


static func reset_ui_colors(user_dir := "") -> void:
	set_ui_colors(DEFAULT_UI_PRIMARY, DEFAULT_UI_SECONDARY, user_dir)


static func get_hp_bar_mode() -> String:
	return _hp_bar_mode


static func set_hp_bar_mode(mode: String, user_dir := "") -> void:
	for entry in HP_BAR_MODES:
		if str(entry[0]) == mode:
			_hp_bar_mode = mode
			if not user_dir.is_empty():
				save_ui_colors(user_dir)
			return


static func load_ui_colors(user_dir: String) -> void:
	if user_dir.is_empty():
		return
	var path := user_dir.path_join("cecp_ui_theme.json")
	if not FileAccess.file_exists(path):
		return
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
	if parsed is Dictionary:
		var p_hex := str(parsed.get("primary", ""))
		var s_hex := str(parsed.get("secondary", ""))
		if not p_hex.is_empty():
			_ui_primary = Color.html(p_hex)
			_ui_primary.a = 1.0
		if not s_hex.is_empty():
			_ui_secondary = Color.html(s_hex)
			_ui_secondary.a = 1.0
		var hm := str(parsed.get("hp_bar_mode", ""))
		if not hm.is_empty():
			set_hp_bar_mode(hm)


static func save_ui_colors(user_dir: String) -> void:
	if user_dir.is_empty():
		return
	var path := user_dir.path_join("cecp_ui_theme.json")
	var out := {
		"primary": "#" + _ui_primary.to_html(false),
		"secondary": "#" + _ui_secondary.to_html(false),
		"hp_bar_mode": _hp_bar_mode,
	}
	var fa := FileAccess.open(path, FileAccess.WRITE)
	if fa != null:
		fa.store_string(JSON.stringify(out, "\t"))
		fa.close()


static func style_toolbar_button(button: Button, active := false) -> void:
	var pri := accent_primary()
	var sec := accent_secondary()
	var norm_bg := button_active_bg() if active else Color(0.045, 0.052, 0.068, 1.0)
	var norm_bd := Color(pri.r, pri.g, pri.b, 0.95) if active else Color(sec.r * 0.80, sec.g * 0.80, sec.b * 0.85, 0.92)
	var hov_bg := button_hover_bg() if active else Color(sec.r * 0.24, sec.g * 0.24, sec.b * 0.28, 1.0)
	var press_bg := Color(pri.r * 0.30, pri.g * 0.30, pri.b * 0.34, 1.0)
	button.add_theme_font_override("font", interface_font())
	button.add_theme_font_size_override("font_size", FONT_SIZE_BODY)
	button.add_theme_stylebox_override("normal", box(norm_bg, norm_bd, 7, 2, 1))
	button.add_theme_stylebox_override("hover", box(hov_bg, pri, 7, 2, 1))
	button.add_theme_stylebox_override("pressed", box(press_bg, C_WHITE, 7, 2, 1))
	button.add_theme_stylebox_override("disabled", box(BG_BLACK, Color(0.22, 0.22, 0.25, 0.6), 7, 2, 1))
	button.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	button.add_theme_color_override("font_color", pri if active else C_LTGRAY)
	button.add_theme_color_override("font_hover_color", C_WHITE)
	button.add_theme_color_override("font_pressed_color", C_YELLOW)
	button.add_theme_color_override("font_disabled_color", C_DKGRAY)


static func _load_font(path: String) -> FontFile:
	var font: FontFile
	if FileAccess.file_exists(path):
		font = FontFile.new()
		if font.load_dynamic_font(path) != OK:
			font = null
	if font == null and ResourceLoader.exists(path):
		font = load(path) as FontFile
	if font != null:
		font.antialiasing = TextServer.FONT_ANTIALIASING_GRAY
		font.hinting = TextServer.HINTING_NORMAL
		font.subpixel_positioning = TextServer.SUBPIXEL_POSITIONING_DISABLED
	return font


# Camera projection and window stretch can both put an overlay glyph between output pixels.
static func snap_text_position(canvas: CanvasItem, baseline: Vector2) -> Vector2:
	var screen := canvas.get_screen_transform()
	return screen.affine_inverse() * (screen * baseline).round()


static func box(bg := BG_BLACK, border := BORDER, pad_x := 8, pad_y := 6, border_w := 1) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(border_w)
	sb.set_corner_radius_all(0) # STRICT 0px sharp CCB corners!
	sb.content_margin_left = pad_x
	sb.content_margin_right = pad_x
	sb.content_margin_top = pad_y
	sb.content_margin_bottom = pad_y
	return sb


static func cell_size_for_area(area: Vector2) -> Vector2i:
	return COMPACT_CELL if area.x < DEFAULT_GRID_MIN.x or area.y < DEFAULT_GRID_MIN.y else DEFAULT_CELL


static func window_box(area: Vector2) -> StyleBoxFlat:
	var cell := cell_size_for_area(area)
	return box(BG_BLACK, BORDER_BRIGHT, cell.x * 2, cell.y)


static func short_menu_box(area: Vector2) -> StyleBoxFlat:
	return box(BG_BLACK, BORDER_BRIGHT, 1 + cell_size_for_area(area).x, 1)


# Keep the heading visible. Only the wrapped help text scrolls on short screens.
class KeyHelpScroll extends ScrollContainer:
	var available_area: Control
	var panel: PanelContainer
	var body: Control
	var fit_pending := false

	func _init(area: Control, window_panel: PanelContainer, content: Control) -> void:
		available_area = area
		panel = window_panel
		body = content
		horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		area.resized.connect(_queue_fit)
		body.minimum_size_changed.connect(_queue_fit)
		panel.minimum_size_changed.connect(_queue_fit)

	func _ready() -> void:
		_queue_fit()

	func _queue_fit() -> void:
		if not fit_pending and is_inside_tree():
			fit_pending = true
			_fit.call_deferred()

	func _fit() -> void:
		fit_pending = false
		if not is_inside_tree():
			return
		var header_height := panel.get_minimum_size().y - get_combined_minimum_size().y
		var limit := maxf(1, available_area.size.y - 8 - header_height)
		custom_minimum_size.y = minf(body.get_combined_minimum_size().y, limit)


static func add_window_body(area: Control, panel: PanelContainer, column: VBoxContainer, gap: int, fit_height: bool) -> VBoxContainer:
	var body := VBoxContainer.new()
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", gap)
	var scroll := KeyHelpScroll.new(area, panel, body) if fit_height else ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.follow_focus = true
	scroll.add_child(body)
	column.add_child(scroll)
	return body


static func set_window_margins(container: MarginContainer, area: Vector2) -> void:
	var cell := cell_size_for_area(area)
	container.add_theme_constant_override("margin_left", cell.x * 2)
	container.add_theme_constant_override("margin_right", cell.x * 2)
	container.add_theme_constant_override("margin_top", cell.y)
	container.add_theme_constant_override("margin_bottom", cell.y)


static func divider(col := BORDER_DIM) -> ColorRect:
	var line := ColorRect.new()
	line.color = col
	line.custom_minimum_size = Vector2(0, 1)
	line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return line


static func style_button(button: Button, selected := false, danger := false) -> void:
	var norm_bg := BG_SELECT if selected else BG_BLACK
	var norm_bd := BORDER_BRIGHT if selected else BORDER_DIM
	if danger and not selected:
		norm_bd = Color(0.85, 0.25, 0.25, 0.65)
	button.add_theme_stylebox_override("normal", box(norm_bg, norm_bd, 8, 3, 1))
	button.add_theme_stylebox_override("hover", box(BG_SELECT if selected else BG_HOVER, BORDER_BRIGHT, 8, 3, 1))
	button.add_theme_stylebox_override("pressed", box(BG_ACTIVE, C_WHITE, 8, 3, 1))
	button.add_theme_stylebox_override("disabled", box(BG_BLACK, Color(0.25, 0.25, 0.25, 0.5), 8, 3, 1))
	button.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	var fg := C_WHITE if selected else (C_LTRED if danger else C_LTGRAY)
	button.add_theme_color_override("font_color", fg)
	button.add_theme_color_override("font_hover_color", C_WHITE)
	button.add_theme_color_override("font_pressed_color", C_YELLOW)
	button.add_theme_color_override("font_disabled_color", C_DKGRAY)
	button.add_theme_font_size_override("font_size", 13)


static func style_row_button(button: Button, selected := false, fg := C_LTGRAY, pad_x := 6) -> void:
	var norm_bg := BG_SELECT if selected else Color(0, 0, 0, 0)
	var sb_n := StyleBoxFlat.new()
	sb_n.bg_color = norm_bg
	sb_n.set_border_width_all(0)
	sb_n.set_corner_radius_all(0)
	sb_n.content_margin_left = pad_x
	sb_n.content_margin_right = pad_x
	sb_n.content_margin_top = 2
	sb_n.content_margin_bottom = 2
	var sb_h := sb_n.duplicate() as StyleBoxFlat
	sb_h.bg_color = BG_SELECT if selected else BG_HOVER
	button.add_theme_stylebox_override("normal", sb_n)
	button.add_theme_stylebox_override("hover", sb_h)
	button.add_theme_stylebox_override("pressed", box(BG_ACTIVE, BORDER_BRIGHT, pad_x, 2, 0))
	button.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	button.add_theme_color_override("font_color", C_WHITE if selected else fg)
	button.add_theme_color_override("font_hover_color", C_WHITE)
	button.add_theme_color_override("font_pressed_color", C_YELLOW)
	button.add_theme_font_size_override("font_size", 13)
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT


static func style_line_edit(edit: LineEdit) -> void:
	edit.add_theme_stylebox_override("normal", box(BG_INPUT, BORDER, 6, 3, 1))
	edit.add_theme_stylebox_override("focus", box(BG_INPUT, C_LTCYAN, 6, 3, 1))
	edit.add_theme_color_override("font_color", C_WHITE)
	edit.add_theme_color_override("font_placeholder_color", C_DKGRAY)
	edit.add_theme_color_override("caret_color", C_LTCYAN)
	edit.add_theme_font_size_override("font_size", 13)


static func mk_lbl(parent: Node, text: String, size := 13, color := C_LTGRAY, wrap := false) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	if wrap:
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	if parent != null:
		parent.add_child(l)
	return l


static func ccb_markup_to_bbcode(raw: String) -> String:
	# Converts vanilla CCB <color_*> and semantic <good>/<bad>/<info>/<stat>/<header> tags to Godot BBCode.
	# Handles unclosed line-end tags cleanly as in Cataclysm-Cleanwater-Bomb/data/title/zh_CN.title!
	var semantic := {
		"good": "33ff33",
		"bad": "ff5555",
		"info": "55ffff",
		"neutral": "ffff55",
		"stat": "ffffff",
		"header": "ffffff",
		"bold": "ffffff",
	}
	var lines := raw.replace("\r\n", "\n").split("\n")
	var out_lines := PackedStringArray()
	for line in lines:
		var s := line.replace("[", "[lb]")
		var open_count := 0
		for tag: String in TAG_HEX:
			var tok := "<%s>" % tag
			if s.find(tok) >= 0:
				open_count += s.count(tok)
				s = s.replace(tok, "[color=#%s]" % TAG_HEX[tag])
		for stag: String in semantic:
			var stok := "<%s>" % stag
			var etok := "</%s>" % stag
			if s.find(stok) >= 0:
				open_count += s.count(stok)
				s = s.replace(stok, "[color=#%s]" % semantic[stag])
			if s.find(etok) >= 0:
				open_count -= s.count(etok)
				s = s.replace(etok, "[/color]")
		var close_hits := s.count("</color>")
		s = s.replace("</color>", "[/color]")
		open_count -= close_hits
		# Strip any unknown remaining <color_...> tags gracefully
		while true:
			var idx := s.find("<color_")
			if idx < 0:
				break
			var end_idx := s.find(">", idx)
			if end_idx < 0:
				break
			s = s.substr(0, idx) + "[color=#cccccc]" + s.substr(end_idx + 1)
			open_count += 1
		while open_count > 0:
			s += "[/color]"
			open_count -= 1
		out_lines.append(s)
	return "\n".join(out_lines)


static func curses_hp_bar(cur: int, max_v: int) -> Dictionary:
	# Exact vanilla CCB 5-pip ASCII limb bar: ||||| (green) -> ||||. -> |||.. -> ||... -> |.... -> .....
	var ratio := clampf(float(cur) / float(maxi(1, max_v)), 0.0, 1.0)
	var pips := int(ceilf(ratio * 5.0))
	if cur <= 0:
		pips = 0
	var bar := "|".repeat(pips) + ".".repeat(5 - pips)
	var col := C_LTGREEN
	if pips <= 1:
		col = C_LTRED
	elif pips == 2:
		col = C_RED
	elif pips == 3:
		col = C_YELLOW
	elif pips == 4:
		col = C_GREEN
	return {"text": bar, "color": col}
