extends VBoxContainer

# Mode B: Gridless Freeform Physical Organizer Tray (Unpacking / furniture-packing style).
# - Authentic CCB dark terminal styling, ZERO sound effects.
# - Supports single-pocket view, unified multi-pocket view (e.g. wallet's bills + cards + coins together!),
#   ground tile view, and adjacent vehicle cargo view.
# - Free pixel placement (NO rigid grid), 8px soft magnetic alignment (Alt disables snap),
#   solid AABB collision detection, direct drop-into-[+] sub-container icon support,
#   R / wheel 90-degree rotation, double-click container to open nested window, and one-click [整理].

const Tiles = preload("res://scripts/undead_tiles.gd")
const VUI = preload("res://scripts/ccb_vanilla_theme.gd")

signal drag_started(tray: VBoxContainer, item: Dictionary, grab_offset: Vector2, rot_steps: int, item_px_size: Vector2)
signal open_container_requested(item: Dictionary)
signal item_context_action(action: String, item: Dictionary, tray: VBoxContainer)
signal context_menu_requested(item: Dictionary, entry_idx: int, tray: VBoxContainer, global_pos: Vector2)
signal item_selected(item: Dictionary, tray: VBoxContainer)
signal item_hovered(item: Dictionary, tray: VBoxContainer)
signal layout_dirty()

const COL_BG_CANVAS := Color(0.03, 0.035, 0.045, 1.0)
const COL_FRAME := Color(0.28, 0.31, 0.36, 1.0)
const COL_RULER := Color(0.22, 0.25, 0.30, 0.85)
const COL_ITEM_BG := Color(0.075, 0.09, 0.115, 0.96)
const COL_ITEM_HOVER := Color(0.10, 0.16, 0.20, 0.98)
const COL_ITEM_BORDER := Color(0.38, 0.42, 0.48, 1.0)
const COL_ITEM_CONT_BORDER := Color(0.86, 0.74, 0.24, 1.0)
const COL_CYAN := Color(0.31, 0.90, 0.98, 1.0)
const COL_GREEN := Color(0.24, 0.88, 0.34, 1.0)
const COL_YELLOW := Color(0.98, 0.86, 0.25, 1.0)
const COL_RED := Color(0.96, 0.28, 0.28, 1.0)
const COL_TEXT := Color(0.90, 0.92, 0.95, 1.0)
const COL_DIM := Color(0.55, 0.58, 0.62, 1.0)

const INNER_PAD := 4.0
const SNAP_DIST := 8.0
const ITEM_GAP := 2.0

# Tray identity & target metadata
var tray_kind := "pocket" # "pocket" | "ground" | "vehicle"
var tray_key := ""        # Persistent layout key in cecp_bag_layouts.json
var container_handle := ""
var container_id := ""
var container_name := ""
var pocket_idx := 0       # -1 means unified ALL-pockets mode (C++ auto-routes to best compatible pocket!)
var _all_pockets: Array = []
var ground_dx := 0
var ground_dy := 0
var veh_part_idx := -1

# Real CCB physical pocket metrics (0 for max_len_mm means unlimited)
var max_vol_ml := 10000
var used_vol_ml := 0
var rem_vol_ml := 10000
var max_wt_g := 30000
var used_wt_g := 0
var rem_wt_g := 30000
var max_len_mm := 0
var is_rigid := false
var is_sealed := false
var is_holster := false
var is_watertight := false

# Physical scaling (pixels per mm inside this tray)
var px_per_mm := 0.55
var preferred_canvas_size := Vector2(320.0, 210.0)

# Live items & freeform placements: Array of { item, sig, rect: Rect2, rot: int, pkt_label: String }
var _entries: Array[Dictionary] = []
var _hover_idx := -1
var _selected_handle := ""
var _dragging_handle := ""
var filter_query := ""

# Ghost preview during active drag over this tray
var _ghost_active := false
var _ghost_rect := Rect2()
var _ghost_ok := true
var _ghost_reason := ""
var _ghost_into_sub := false
var _ghost_item: Dictionary = {}
var _ghost_rot := 0

# Shared references from CcbWindowManager
var _ui_font: Font
var _layout_store: Dictionary = {}
var _pending_drop_ref: Dictionary = {} # { tray_key, item_id, nx, ny, rot }

# UI nodes
var _metrics_lbl: Label
var _flags_lbl: Label
var _vol_bar: Control
var _wt_bar: Control
var _pack_btn: Button
var _canvas: Control


func setup(p_font: Font, p_layout_store: Dictionary, p_pending_drop: Dictionary) -> void:
	_ui_font = p_font
	_layout_store = p_layout_store
	_pending_drop_ref = p_pending_drop
	add_theme_constant_override("separation", 3)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	_build_ui()


func _build_ui() -> void:
	var top_row := HBoxContainer.new()
	top_row.add_theme_constant_override("separation", 6)
	add_child(top_row)

	_metrics_lbl = Label.new()
	_metrics_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_metrics_lbl.clip_text = true
	if _ui_font != null:
		_metrics_lbl.add_theme_font_override("font", _ui_font)
	_metrics_lbl.add_theme_font_size_override("font_size", 11)
	_metrics_lbl.add_theme_color_override("font_color", COL_TEXT)
	top_row.add_child(_metrics_lbl)

	_pack_btn = Button.new()
	_pack_btn.text = "[整理]"
	_pack_btn.focus_mode = Control.FOCUS_NONE
	_pack_btn.tooltip_text = "自动紧凑排列当前容器内物品（不消耗游戏回合）"
	if _ui_font != null:
		_pack_btn.add_theme_font_override("font", _ui_font)
	_pack_btn.add_theme_font_size_override("font_size", 11)
	var sb_n := StyleBoxFlat.new()
	sb_n.bg_color = Color(0.08, 0.10, 0.13, 1.0)
	sb_n.border_color = Color(0.32, 0.42, 0.48, 1.0)
	sb_n.set_border_width_all(1)
	sb_n.content_margin_left = 5
	sb_n.content_margin_right = 5
	sb_n.content_margin_top = 1
	sb_n.content_margin_bottom = 1
	var sb_h := sb_n.duplicate()
	sb_h.bg_color = Color(0.10, 0.22, 0.28, 1.0)
	sb_h.border_color = COL_CYAN
	_pack_btn.add_theme_stylebox_override("normal", sb_n)
	_pack_btn.add_theme_stylebox_override("hover", sb_h)
	_pack_btn.add_theme_stylebox_override("pressed", sb_h)
	_pack_btn.add_theme_color_override("font_color", COL_CYAN)
	_pack_btn.pressed.connect(auto_pack_items)
	top_row.add_child(_pack_btn)

	# Dual CCB capacity bars (volume + weight)
	var bars_row := HBoxContainer.new()
	bars_row.add_theme_constant_override("separation", 6)
	add_child(bars_row)

	_vol_bar = Control.new()
	_vol_bar.custom_minimum_size = Vector2(80.0, 5.0)
	_vol_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_vol_bar.draw.connect(_draw_vol_bar)
	bars_row.add_child(_vol_bar)

	_wt_bar = Control.new()
	_wt_bar.custom_minimum_size = Vector2(60.0, 5.0)
	_wt_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_wt_bar.draw.connect(_draw_wt_bar)
	bars_row.add_child(_wt_bar)

	_flags_lbl = Label.new()
	_flags_lbl.clip_text = true
	if _ui_font != null:
		_flags_lbl.add_theme_font_override("font", _ui_font)
	_flags_lbl.add_theme_font_size_override("font_size", 10)
	_flags_lbl.add_theme_color_override("font_color", COL_DIM)
	add_child(_flags_lbl)

	# Freeform Mode B interior canvas
	_canvas = Control.new()
	_canvas.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_canvas.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_canvas.custom_minimum_size = Vector2(180.0, 110.0)
	_canvas.clip_contents = true
	_canvas.mouse_filter = Control.MOUSE_FILTER_STOP
	_canvas.draw.connect(_draw_canvas)
	_canvas.gui_input.connect(_on_canvas_gui_input)
	_canvas.mouse_exited.connect(func():
		if _hover_idx != -1:
			_hover_idx = -1
			_canvas.tooltip_text = ""
			item_hovered.emit({}, self)
			_canvas.queue_redraw())
	_canvas.resized.connect(_on_canvas_resized)
	add_child(_canvas)
	apply_theme_colors()


func apply_theme_colors() -> void:
	var pri := VUI.accent_primary()
	var sec := VUI.accent_secondary()
	if _pack_btn != null:
		var sb_n := _pack_btn.get_theme_stylebox("normal") as StyleBoxFlat
		if sb_n != null:
			var n2 := sb_n.duplicate() as StyleBoxFlat
			n2.border_color = sec
			_pack_btn.add_theme_stylebox_override("normal", n2)
			var h2 := n2.duplicate() as StyleBoxFlat
			h2.bg_color = VUI.button_hover_bg()
			h2.border_color = pri
			_pack_btn.add_theme_stylebox_override("hover", h2)
			_pack_btn.add_theme_stylebox_override("pressed", h2)
		_pack_btn.add_theme_color_override("font_color", pri)
	if _canvas != null:
		_canvas.queue_redraw()


func rotate_entry_in_place(entry_idx: int) -> bool:
	if entry_idx < 0 or entry_idx >= _entries.size():
		return false
	var e: Dictionary = _entries[entry_idx]
	var next_rot := (int(e["rot"]) + 1) & 3
	var cw := _get_canvas_size()
	var sz := compute_item_px_size(e["item"], next_rot)
	var r: Rect2 = e["rect"]
	var cand := Rect2(_clamp_item_pos(r.position, sz, cw), sz)
	if not _collides_list(cand, _entries, str(e["item"].get("h", ""))):
		commit_local_rearrange(str(e["item"].get("h", "")), cand, next_rot)
		return true
	return false


func get_item_global_center(item_h: String) -> Vector2:
	if _canvas == null:
		return Vector2.ZERO
	for e in _entries:
		if str((e["item"] as Dictionary).get("h", "")) == item_h:
			var r: Rect2 = e["rect"]
			return _canvas.get_global_transform() * r.get_center()
	return _canvas.get_global_rect().get_center()


func set_filter_query(q: String) -> void:
	var nq := q.strip_edges().to_lower()
	if filter_query != nq:
		filter_query = nq
		if _canvas != null:
			_canvas.queue_redraw()


func set_selected_handle(h: String) -> void:
	if _selected_handle != h:
		_selected_handle = h
		if _canvas != null:
			_canvas.queue_redraw()


func get_active_item() -> Dictionary:
	if _hover_idx >= 0 and _hover_idx < _entries.size():
		return _entries[_hover_idx]["item"]
	if not _selected_handle.is_empty():
		for e in _entries:
			var it: Dictionary = e["item"]
			if str(it.get("h", "")) == _selected_handle:
				return it
	return {}


func get_all_items() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for e in _entries:
		var it: Dictionary = e["item"]
		out.append(it)
	return out


func open_context_menu_for_item(item_h: String, viewport_pos: Vector2 = Vector2(-1.0, -1.0)) -> bool:
	for i in range(_entries.size()):
		var it: Dictionary = _entries[i]["item"]
		if str(it.get("h", "")) == item_h:
			_selected_handle = item_h
			item_selected.emit(it, self)
			var gpos := viewport_pos if viewport_pos.x >= 0.0 else get_item_global_center(item_h)
			context_menu_requested.emit(it, i, self, gpos)
			return true
	return false


func configure_pocket(parent_item: Dictionary, pkt: Dictionary) -> void:
	tray_kind = "pocket"
	container_handle = str(parent_item.get("h", ""))
	container_id = str(parent_item.get("id", "bag"))
	container_name = str(parent_item.get("name", "容器")).split(" > ")[0]
	pocket_idx = int(pkt.get("idx", 0))
	_all_pockets = parent_item.get("pockets", [])
	tray_key = "pkt:%s:%d" % [container_id, pocket_idx]

	max_vol_ml = maxi(1, int(pkt.get("max_vol_ml", 1000)))
	used_vol_ml = maxi(0, int(pkt.get("used_vol_ml", 0)))
	rem_vol_ml = maxi(0, int(pkt.get("rem_vol_ml", 0)))
	max_wt_g = maxi(0, int(pkt.get("max_wt_g", 0)))
	used_wt_g = maxi(0, int(pkt.get("used_wt_g", 0)))
	rem_wt_g = maxi(0, int(pkt.get("rem_wt_g", 0)))
	max_len_mm = maxi(0, int(pkt.get("max_len_mm", 0)))
	is_rigid = bool(pkt.get("rigid", false))
	is_sealed = bool(pkt.get("sealed", false))
	is_holster = bool(pkt.get("holster", false))
	is_watertight = bool(pkt.get("watertight", false))

	_compute_physical_tray_dimensions()
	_update_header_ui()
	_sync_items(pkt.get("items", []), {})


func configure_container_all_pockets(parent_item: Dictionary) -> void:
	# Unified view across ALL container pockets (e.g., wallet bills + cards + coins together!).
	tray_kind = "pocket"
	container_handle = str(parent_item.get("h", ""))
	container_id = str(parent_item.get("id", "bag"))
	container_name = str(parent_item.get("name", "容器")).split(" > ")[0]
	pocket_idx = -1
	var pkts: Array = parent_item.get("pockets", [])
	_all_pockets = pkts
	tray_key = "pkt:%s:all" % container_id

	max_vol_ml = 0
	used_vol_ml = 0
	rem_vol_ml = 0
	max_wt_g = 0
	used_wt_g = 0
	rem_wt_g = 0
	max_len_mm = 0
	is_rigid = false
	is_sealed = true
	is_holster = false
	is_watertight = false

	var merged_items: Array = []
	var pkt_labels_by_h: Dictionary = {}
	for pi in range(pkts.size()):
		var pkt: Dictionary = pkts[pi]
		max_vol_ml += maxi(0, int(pkt.get("max_vol_ml", 0)))
		used_vol_ml += maxi(0, int(pkt.get("used_vol_ml", 0)))
		rem_vol_ml += maxi(0, int(pkt.get("rem_vol_ml", 0)))
		max_wt_g += maxi(0, int(pkt.get("max_wt_g", 0)))
		used_wt_g += maxi(0, int(pkt.get("used_wt_g", 0)))
		rem_wt_g += maxi(0, int(pkt.get("rem_wt_g", 0)))
		var pl := int(pkt.get("max_len_mm", 0))
		if pl > max_len_mm:
			max_len_mm = pl
		if bool(pkt.get("rigid", false)): is_rigid = true
		if not bool(pkt.get("sealed", false)): is_sealed = false
		if bool(pkt.get("watertight", false)): is_watertight = true
		var pnm := str(pkt.get("hint", ""))
		if pnm.is_empty():
			pnm = "口袋#%d" % (pi + 1)
		for it_raw in pkt.get("items", []):
			if it_raw is Dictionary:
				merged_items.append(it_raw)
				pkt_labels_by_h[str((it_raw as Dictionary).get("h", ""))] = pnm
	if pkts.is_empty():
		is_sealed = false
	max_vol_ml = maxi(1, max_vol_ml)

	_compute_physical_tray_dimensions()
	_update_header_ui()
	_sync_items(merged_items, pkt_labels_by_h)


func configure_ground(g_dict: Dictionary) -> void:
	tray_kind = "ground"
	container_handle = ""
	_all_pockets = []
	ground_dx = int(g_dict.get("dx", 0))
	ground_dy = int(g_dict.get("dy", 0))
	container_name = str(g_dict.get("label", "脚下"))
	tray_key = "gnd:%d,%d" % [ground_dx, ground_dy]

	max_vol_ml = maxi(1000, int(g_dict.get("max_vol_ml", 1000000)))
	used_vol_ml = maxi(0, int(g_dict.get("used_vol_ml", 0)))
	rem_vol_ml = maxi(0, max_vol_ml - used_vol_ml)
	max_wt_g = 0
	used_wt_g = 0
	rem_wt_g = 99999999
	max_len_mm = 0
	is_rigid = false
	is_sealed = false
	is_holster = false
	is_watertight = false

	preferred_canvas_size = Vector2(360.0, 220.0)
	px_per_mm = 0.24
	_update_header_ui()
	_sync_items(g_dict.get("items", []), {})


func configure_vehicle(v_dict: Dictionary) -> void:
	tray_kind = "vehicle"
	container_handle = ""
	_all_pockets = []
	ground_dx = int(v_dict.get("dx", 0))
	ground_dy = int(v_dict.get("dy", 0))
	veh_part_idx = int(v_dict.get("part_idx", 0))
	container_name = "%s·%s" % [str(v_dict.get("veh_name", "载具")), str(v_dict.get("part_name", "货箱"))]
	tray_key = "veh:%s:%d" % [str(v_dict.get("veh_name", "v")), veh_part_idx]

	max_vol_ml = maxi(1000, int(v_dict.get("max_vol_ml", 50000)))
	used_vol_ml = maxi(0, int(v_dict.get("used_vol_ml", 0)))
	rem_vol_ml = maxi(0, max_vol_ml - used_vol_ml)
	max_wt_g = 0
	used_wt_g = 0
	rem_wt_g = 99999999
	max_len_mm = 0
	is_rigid = true
	is_sealed = false
	is_holster = false
	is_watertight = false

	preferred_canvas_size = Vector2(380.0, 230.0)
	px_per_mm = 0.26
	_update_header_ui()
	_sync_items(v_dict.get("items", []), {})


func _compute_physical_tray_dimensions() -> void:
	var vol_l := maxf(0.15, float(max_vol_ml) / 1000.0)
	var eff_len_mm := float(max_len_mm) if max_len_mm > 0 else maxf(140.0, pow(float(max_vol_ml), 0.3333333) * 18.0)
	var len_cm := clampf(eff_len_mm / 10.0, 10.0, 180.0)
	var cross_cm := clampf(sqrt(maxf(4.0, (vol_l * 1000.0) / maxf(10.0, len_cm))), 6.0, len_cm)
	var aspect := clampf(len_cm / maxf(6.0, cross_cm), 0.85, 2.2)
	if is_holster:
		aspect = clampf(aspect, 1.45, 2.35)
	var area_px := clampf(28000.0 + sqrt(minf(vol_l, 200.0)) * 25000.0, 32000.0, 128000.0)
	var w := clampf(sqrt(area_px * aspect), 250.0, 480.0)
	var h := clampf(area_px / w, 150.0, 320.0)
	preferred_canvas_size = Vector2(roundf(w), roundf(h))
	px_per_mm = clampf((w - INNER_PAD * 4.0) / maxf(160.0, minf(eff_len_mm, 1500.0)), 0.20, 0.90)


func get_recommended_window_size() -> Vector2:
	return Vector2(preferred_canvas_size.x + 20.0, preferred_canvas_size.y + 106.0)


static func _fmt_vol_l(vol_ml: int) -> String:
	var l := float(vol_ml) / 1000.0
	if l >= 99999.0:
		return "∞"
	if l >= 1000.0:
		return "%.0fkL" % (l / 1000.0)
	if l >= 100.0:
		return "%.0fL" % l
	return "%.2fL" % l


static func _fmt_wt_kg(wt_g: int) -> String:
	var kg := float(wt_g) / 1000.0
	if kg >= 99999.0:
		return "∞"
	if kg >= 1000.0:
		return "%.0ft" % (kg / 1000.0)
	return "%.1fkg" % kg


func _update_header_ui() -> void:
	if _metrics_lbl == null:
		return
	if tray_kind == "pocket":
		var wt_txt := (" | 负重 %s/%s" % [_fmt_wt_kg(used_wt_g), _fmt_wt_kg(max_wt_g)]) if max_wt_g > 0 else ""
		var len_cm := int(round(float(max_len_mm) / 10.0))
		var len_txt := "不限" if (max_len_mm <= 0 or len_cm >= 999) else ("%dcm" % len_cm)
		_metrics_lbl.text = "容积 %s/%s%s | 限长 %s" % [_fmt_vol_l(used_vol_ml), _fmt_vol_l(max_vol_ml), wt_txt, len_txt]
		var tags: PackedStringArray = []
		if pocket_idx < 0 and _all_pockets.size() > 1:
			tags.append("[全部%d隔层·自动分拣]" % _all_pockets.size())
		if is_rigid: tags.append("[刚性]")
		if is_watertight: tags.append("[防水]")
		if is_holster: tags.append("[枪套]")
		if is_sealed: tags.append("[密封]")
		tags.append("自由摆放 · R/滚轮旋转 · 双击/拖入容器")
		_flags_lbl.text = " ".join(tags)
		_wt_bar.visible = max_wt_g > 0
	else:
		_metrics_lbl.text = "%s · 容积 %s/%s · 物品 %d 件" % [container_name, _fmt_vol_l(used_vol_ml), _fmt_vol_l(max_vol_ml), _entries.size()]
		_flags_lbl.text = "拖入整理或拖出放入背包 · 右键快速操作"
		_wt_bar.visible = false
	_vol_bar.queue_redraw()
	_wt_bar.queue_redraw()


func _draw_vol_bar() -> void:
	var sz := _vol_bar.size
	_vol_bar.draw_rect(Rect2(Vector2.ZERO, sz), Color(0.10, 0.12, 0.15, 1.0), true)
	var ratio := clampf(float(used_vol_ml) / float(maxi(1, max_vol_ml)), 0.0, 1.0)
	var col := COL_CYAN if ratio < 0.75 else (COL_YELLOW if ratio < 0.94 else COL_RED)
	if ratio > 0.0:
		_vol_bar.draw_rect(Rect2(0.0, 0.0, sz.x * ratio, sz.y), col, true)
	_vol_bar.draw_rect(Rect2(0.5, 0.5, sz.x - 1.0, sz.y - 1.0), Color(0.28, 0.32, 0.38, 1.0), false, 1.0)


func _draw_wt_bar() -> void:
	var sz := _wt_bar.size
	_wt_bar.draw_rect(Rect2(Vector2.ZERO, sz), Color(0.10, 0.12, 0.15, 1.0), true)
	var ratio := clampf(float(used_wt_g) / float(maxi(1, max_wt_g)), 0.0, 1.0)
	var col := COL_GREEN if ratio < 0.75 else (COL_YELLOW if ratio < 0.94 else COL_RED)
	if ratio > 0.0:
		_wt_bar.draw_rect(Rect2(0.0, 0.0, sz.x * ratio, sz.y), col, true)
	_wt_bar.draw_rect(Rect2(0.5, 0.5, sz.x - 1.0, sz.y - 1.0), Color(0.28, 0.32, 0.38, 1.0), false, 1.0)


func compute_item_px_size(item: Dictionary, rot_steps: int) -> Vector2:
	var vol_ml := maxf(5.0, float(item.get("vol_ml", 100)))
	var len_mm := maxf(28.0, float(item.get("len_mm", 80)))
	var cube_mm := pow(vol_ml, 0.3333333) * 10.0
	var long_mm := maxf(len_mm, cube_mm * 1.15)
	var thickness_mm := maxf(22.0, cube_mm * 0.85)
	var area_mm2 := maxf(1200.0, (vol_ml * 1000.0) / thickness_mm)
	var short_mm := clampf(area_mm2 / maxf(25.0, long_mm), long_mm * 0.28, long_mm)

	var cw := _get_canvas_size()
	var eff_max_len := float(max_len_mm) if max_len_mm > 0 else 450.0
	var scale := clampf((cw.x - INNER_PAD * 4.0) / maxf(160.0, minf(eff_max_len, 1500.0)), 0.20, 0.85)
	if tray_kind != "pocket":
		scale = 0.24

	var w := clampf(roundf(long_mm * scale), 44.0, maxf(56.0, cw.x - INNER_PAD * 2.0 - 4.0))
	var h := clampf(roundf(short_mm * scale), 36.0, maxf(46.0, cw.y - INNER_PAD * 2.0 - 4.0))
	if (rot_steps & 1) == 1:
		var tmp := w
		w = clampf(h, 36.0, maxf(46.0, cw.x - INNER_PAD * 2.0 - 4.0))
		h = clampf(tmp, 36.0, maxf(46.0, cw.y - INNER_PAD * 2.0 - 4.0))
	return Vector2(w, h)


func _get_canvas_size() -> Vector2:
	if _canvas != null and _canvas.size.x >= 40.0 and _canvas.size.y >= 40.0:
		return _canvas.size
	return preferred_canvas_size


func _sync_items(items_arr: Array, pkt_labels_by_h: Dictionary) -> void:
	var prev_by_handle: Dictionary = {}
	for e in _entries:
		prev_by_handle[str(e["item"].get("h", ""))] = e

	var saved_tray: Dictionary = _layout_store.get(tray_key, {})
	var cw := _get_canvas_size()
	var usable_w := maxf(40.0, cw.x - INNER_PAD * 2.0)
	var usable_h := maxf(40.0, cw.y - INNER_PAD * 2.0)

	var new_entries: Array[Dictionary] = []
	var id_ordinals: Dictionary = {}
	var unplaced: Array[Dictionary] = []

	for raw in items_arr:
		if not (raw is Dictionary):
			continue
		var it: Dictionary = raw
		var iid := str(it.get("id", "item"))
		var ord_idx := int(id_ordinals.get(iid, 0))
		id_ordinals[iid] = ord_idx + 1
		var sig := "%s#%d" % [iid, ord_idx]
		var h := str(it.get("h", ""))
		var plbl := str(pkt_labels_by_h.get(h, ""))

		var placed := false
		var target_rect := Rect2()
		var target_rot := 0

		if not _pending_drop_ref.is_empty() and str(_pending_drop_ref.get("tray_key", "")) == tray_key and str(_pending_drop_ref.get("item_id", "")) == iid:
			target_rot = int(_pending_drop_ref.get("rot", 0)) & 3
			var sz := compute_item_px_size(it, target_rot)
			var px := INNER_PAD + float(_pending_drop_ref.get("nx", 0.0)) * usable_w
			var py := INNER_PAD + float(_pending_drop_ref.get("ny", 0.0)) * usable_h
			target_rect = Rect2(_clamp_item_pos(Vector2(px, py), sz, cw), sz)
			_pending_drop_ref.clear()
			if not _collides_list(target_rect, new_entries):
				placed = true

		if not placed and prev_by_handle.has(h):
			var pe: Dictionary = prev_by_handle[h]
			target_rot = int(pe.get("rot", 0)) & 3
			var sz := compute_item_px_size(it, target_rot)
			var pr: Rect2 = pe["rect"]
			target_rect = Rect2(_clamp_item_pos(pr.position, sz, cw), sz)
			if not _collides_list(target_rect, new_entries):
				placed = true

		if not placed and saved_tray.has(sig):
			var sd: Dictionary = saved_tray[sig]
			target_rot = int(sd.get("rot", 0)) & 3
			var sz := compute_item_px_size(it, target_rot)
			var px := INNER_PAD + float(sd.get("nx", 0.0)) * usable_w
			var py := INNER_PAD + float(sd.get("ny", 0.0)) * usable_h
			target_rect = Rect2(_clamp_item_pos(Vector2(px, py), sz, cw), sz)
			if not _collides_list(target_rect, new_entries):
				placed = true

		if placed:
			new_entries.append({"item": it, "sig": sig, "rect": target_rect, "rot": target_rot, "pkt_label": plbl})
		else:
			unplaced.append({"item": it, "sig": sig, "pkt_label": plbl})

	for u in unplaced:
		var it: Dictionary = u["item"]
		var fit := _find_open_spot(it, new_entries, cw)
		new_entries.append({
			"item": it,
			"sig": u["sig"],
			"rect": fit["rect"],
			"rot": fit["rot"],
			"pkt_label": u["pkt_label"],
		})

	_entries = new_entries
	_save_tray_positions_to_store(false)
	_update_header_ui()
	if _canvas != null:
		_canvas.queue_redraw()


func _clamp_item_pos(pos: Vector2, sz: Vector2, cw: Vector2) -> Vector2:
	var max_x := maxf(INNER_PAD, cw.x - INNER_PAD - sz.x)
	var max_y := maxf(INNER_PAD, cw.y - INNER_PAD - sz.y)
	return Vector2(clampf(pos.x, INNER_PAD, max_x), clampf(pos.y, INNER_PAD, max_y))


func _collides_list(r: Rect2, list: Array[Dictionary], ignore_handle := "") -> bool:
	var shrink := r.grow(-0.5)
	for e in list:
		if not ignore_handle.is_empty() and str(e["item"].get("h", "")) == ignore_handle:
			continue
		var er: Rect2 = e["rect"]
		if shrink.intersects(er.grow(-0.5)):
			return true
	return false


func _find_open_spot(it: Dictionary, placed: Array[Dictionary], cw: Vector2) -> Dictionary:
	var xs: Array[float] = [INNER_PAD]
	var ys: Array[float] = [INNER_PAD]
	for e in placed:
		var r: Rect2 = e["rect"]
		xs.append(r.end.x + ITEM_GAP)
		xs.append(r.position.x)
		ys.append(r.end.y + ITEM_GAP)
		ys.append(r.position.y)
	xs.sort()
	ys.sort()

	for rot in [0, 1]:
		var sz := compute_item_px_size(it, rot)
		for y: float in ys:
			if y + sz.y > cw.y - INNER_PAD + 0.5:
				continue
			for x: float in xs:
				if x + sz.x > cw.x - INNER_PAD + 0.5:
					continue
				var cand := Rect2(Vector2(x, y), sz)
				if not _collides_list(cand, placed):
					return {"rect": cand, "rot": rot}

	for rot in [0, 1]:
		var sz := compute_item_px_size(it, rot)
		var y := INNER_PAD
		while y + sz.y <= cw.y - INNER_PAD + 0.5:
			var x := INNER_PAD
			while x + sz.x <= cw.x - INNER_PAD + 0.5:
				var cand := Rect2(Vector2(x, y), sz)
				if not _collides_list(cand, placed):
					return {"rect": cand, "rot": rot}
				x += 12.0
			y += 12.0

	var sz0 := compute_item_px_size(it, 0)
	var idx := placed.size()
	var fx := INNER_PAD + fmod(float(idx) * 14.0, maxf(16.0, cw.x - sz0.x - INNER_PAD * 2.0))
	var fy := INNER_PAD + fmod(float(idx) * 10.0, maxf(16.0, cw.y - sz0.y - INNER_PAD * 2.0))
	return {"rect": Rect2(Vector2(fx, fy), sz0), "rot": 0}


func auto_pack_items() -> void:
	if _entries.is_empty():
		return
	var cw := _get_canvas_size()
	var sorted := _entries.duplicate()
	sorted.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var sa := compute_item_px_size(a["item"], 0)
		var sb := compute_item_px_size(b["item"], 0)
		var ma := maxf(sa.x, sa.y)
		var mb := maxf(sb.x, sb.y)
		if not is_equal_approx(ma, mb):
			return ma > mb
		return (sa.x * sa.y) > (sb.x * sb.y)
	)
	var packed: Array[Dictionary] = []
	for e in sorted:
		var fit := _find_open_spot(e["item"], packed, cw)
		packed.append({
			"item": e["item"],
			"sig": e["sig"],
			"rect": fit["rect"],
			"rot": fit["rot"],
			"pkt_label": e.get("pkt_label", ""),
		})
	_entries = packed
	_save_tray_positions_to_store(true)
	if _canvas != null:
		_canvas.queue_redraw()


func _save_tray_positions_to_store(emit_dirty: bool) -> void:
	if tray_key.is_empty():
		return
	var cw := _get_canvas_size()
	var uw := maxf(40.0, cw.x - INNER_PAD * 2.0)
	var uh := maxf(40.0, cw.y - INNER_PAD * 2.0)
	var d: Dictionary = {}
	for e in _entries:
		var r: Rect2 = e["rect"]
		d[str(e["sig"])] = {
			"nx": clampf((r.position.x - INNER_PAD) / uw, 0.0, 1.0),
			"ny": clampf((r.position.y - INNER_PAD) / uh, 0.0, 1.0),
			"rot": int(e["rot"]) & 3,
		}
	_layout_store[tray_key] = d
	if emit_dirty:
		layout_dirty.emit()


func _on_canvas_resized() -> void:
	var cw := _get_canvas_size()
	for e in _entries:
		var sz := compute_item_px_size(e["item"], int(e["rot"]))
		var r: Rect2 = e["rect"]
		e["rect"] = Rect2(_clamp_item_pos(r.position, sz, cw), sz)
	if _canvas != null:
		_canvas.queue_redraw()


func set_dragging_handle(h: String) -> void:
	if _dragging_handle != h:
		_dragging_handle = h
		if _canvas != null:
			_canvas.queue_redraw()


func clear_ghost() -> void:
	if _ghost_active:
		_ghost_active = false
		_ghost_into_sub = false
		if _canvas != null:
			_canvas.queue_redraw()


func contains_global_point(gpos: Vector2) -> bool:
	if _canvas == null or not is_visible_in_tree():
		return false
	return _canvas.get_global_rect().has_point(gpos)


func update_drag_hover(gpos: Vector2, drag_item: Dictionary, grab_offset: Vector2,
		rot_steps: int, from_same_tray: bool) -> Dictionary:
	var cw := _get_canvas_size()
	var local_mouse := _canvas.make_canvas_position_local(gpos)
	var drag_h := str(drag_item.get("h", ""))

	# Direct drop onto a [+] sub-container icon inside this tray (e.g. drop bill straight onto Wallet icon!)
	var hit_idx := _hit_test_entry(local_mouse)
	if hit_idx >= 0:
		var sub_entry: Dictionary = _entries[hit_idx]
		var sub_it: Dictionary = sub_entry["item"]
		var sub_h := str(sub_it.get("h", ""))
		if sub_h != drag_h and bool(sub_it.get("is_container", false)) and (sub_it.get("pockets", []) as Array).size() > 0:
			var sub_nm := str(sub_it.get("name", "容器")).split(" > ")[0]
			var sub_r: Rect2 = sub_entry["rect"]
			_ghost_active = true
			_ghost_rect = sub_r
			_ghost_ok = true
			_ghost_into_sub = true
			_ghost_reason = "松手放入「%s」" % sub_nm
			_ghost_item = drag_item
			_ghost_rot = rot_steps
			_canvas.queue_redraw()
			return {
				"ok": true,
				"into_subcontainer": sub_it,
				"reason": _ghost_reason,
				"rect": sub_r,
				"rot": rot_steps,
			}

	var sz := compute_item_px_size(drag_item, rot_steps)
	var raw_pos := local_mouse - grab_offset
	var snapped_pos := raw_pos if Input.is_key_pressed(KEY_ALT) else _magnetic_align(raw_pos, sz, drag_h, cw)
	snapped_pos = _clamp_item_pos(snapped_pos, sz, cw)
	var cand_rect := Rect2(snapped_pos, sz)

	var res := validate_drop(drag_item, cand_rect, rot_steps, from_same_tray)
	_ghost_active = true
	_ghost_rect = cand_rect
	_ghost_ok = bool(res["ok"])
	_ghost_into_sub = false
	_ghost_reason = str(res["reason"])
	_ghost_item = drag_item
	_ghost_rot = rot_steps
	_canvas.queue_redraw()
	return res


func _magnetic_align(raw_pos: Vector2, sz: Vector2, ignore_handle: String, cw: Vector2) -> Vector2:
	var sx := raw_pos.x
	var sy := raw_pos.y
	var best_dx := SNAP_DIST + 1.0
	var best_dy := SNAP_DIST + 1.0

	var x_edges: Array[float] = [INNER_PAD, cw.x - INNER_PAD - sz.x]
	var y_edges: Array[float] = [INNER_PAD, cw.y - INNER_PAD - sz.y]
	for e in _entries:
		if str(e["item"].get("h", "")) == ignore_handle:
			continue
		var r: Rect2 = e["rect"]
		x_edges.append(r.position.x)
		x_edges.append(r.end.x + ITEM_GAP)
		x_edges.append(r.position.x - sz.x - ITEM_GAP)
		x_edges.append(r.end.x - sz.x)
		y_edges.append(r.position.y)
		y_edges.append(r.end.y + ITEM_GAP)
		y_edges.append(r.position.y - sz.y - ITEM_GAP)
		y_edges.append(r.end.y - sz.y)

	for tx in x_edges:
		var d := absf(raw_pos.x - tx)
		if d < best_dx:
			best_dx = d
			sx = tx
	for ty in y_edges:
		var d := absf(raw_pos.y - ty)
		if d < best_dy:
			best_dy = d
			sy = ty
	return Vector2(roundf(sx), roundf(sy))


func _can_any_pocket_accept(drag_item: Dictionary) -> Dictionary:
	if _all_pockets.is_empty():
		return {"ok": true, "reason": ""}
	var item_vol := int(drag_item.get("vol_ml", 0))
	var item_wt := int(drag_item.get("wt_g", 0))
	var item_len := int(drag_item.get("len_mm", 0))
	var is_liq := bool(drag_item.get("is_liquid", false))
	var last_err := ""
	for p_raw in _all_pockets:
		if not (p_raw is Dictionary):
			continue
		var p: Dictionary = p_raw
		if bool(p.get("sealed", false)):
			last_err = "目标容器已密封"
			continue
		if is_liq and not bool(p.get("watertight", false)):
			last_err = "非防水容器无法盛放液体"
			continue
		var plen := int(p.get("max_len_mm", 0))
		if plen > 0 and item_len > plen:
			last_err = "物品过长 (%dcm > 限长%dcm)" % [int(round(item_len / 10.0)), int(round(plen / 10.0))]
			continue
		var pvol := int(p.get("rem_vol_ml", 0))
		if item_vol > pvol:
			last_err = "容积不足 (需%s > 剩%s)" % [_fmt_vol_l(item_vol), _fmt_vol_l(pvol)]
			continue
		var pmwt := int(p.get("max_wt_g", 0))
		var prwt := int(p.get("rem_wt_g", 0))
		if pmwt > 0 and item_wt > prwt:
			last_err = "承重不足 (需%s > 剩%s)" % [_fmt_wt_kg(item_wt), _fmt_wt_kg(prwt)]
			continue
		return {"ok": true, "reason": ""}
	return {"ok": false, "reason": last_err if not last_err.is_empty() else "容器无法容纳此物品"}


func validate_drop(drag_item: Dictionary, cand_rect: Rect2, rot_steps: int, from_same_tray: bool) -> Dictionary:
	var ih := str(drag_item.get("h", ""))
	# 1. Solid AABB collision against siblings inside this tray
	var shrink := cand_rect.grow(-0.5)
	for e in _entries:
		if str(e["item"].get("h", "")) == ih:
			continue
		var er: Rect2 = e["rect"]
		if shrink.intersects(er.grow(-0.5)):
			return {
				"ok": false,
				"reason": "与「%s」位置重叠" % str(e["item"].get("name", "物品")),
				"rect": cand_rect,
				"rot": rot_steps,
			}

	# 2. Real CCB physical pocket rules (for cross-container transfers)
	if not from_same_tray and tray_kind == "pocket":
		if ih == container_handle:
			return {"ok": false, "reason": "无法将容器放入自身", "rect": cand_rect, "rot": rot_steps}
		# Allow C++ multi-pocket auto-routing if ANY pocket on this container can physically fit the item!
		if not _all_pockets.is_empty():
			var chk := _can_any_pocket_accept(drag_item)
			if not bool(chk["ok"]):
				return {"ok": false, "reason": str(chk["reason"]), "rect": cand_rect, "rot": rot_steps}
		else:
			if is_sealed:
				return {"ok": false, "reason": "目标隔层已密封", "rect": cand_rect, "rot": rot_steps}
			if bool(drag_item.get("is_liquid", false)) and not is_watertight:
				return {"ok": false, "reason": "非防水容器无法盛放液体", "rect": cand_rect, "rot": rot_steps}
			var item_len := int(drag_item.get("len_mm", 0))
			if max_len_mm > 0 and item_len > max_len_mm:
				return {
					"ok": false,
					"reason": "物品过长 (%dcm > 限长%dcm)" % [int(round(item_len / 10.0)), int(round(max_len_mm / 10.0))],
					"rect": cand_rect,
					"rot": rot_steps,
				}
			var item_vol := int(drag_item.get("vol_ml", 0))
			if item_vol > rem_vol_ml:
				return {
					"ok": false,
					"reason": "容积不足 (需%s > 剩%s)" % [_fmt_vol_l(item_vol), _fmt_vol_l(rem_vol_ml)],
					"rect": cand_rect,
					"rot": rot_steps,
				}
			var item_wt := int(drag_item.get("wt_g", 0))
			if max_wt_g > 0 and item_wt > rem_wt_g:
				return {
					"ok": false,
					"reason": "承重不足 (需%s > 剩%s)" % [_fmt_wt_kg(item_wt), _fmt_wt_kg(rem_wt_g)],
					"rect": cand_rect,
					"rot": rot_steps,
				}
	elif not from_same_tray and tray_kind == "vehicle":
		var item_vol := int(drag_item.get("vol_ml", 0))
		if item_vol > rem_vol_ml:
			return {
				"ok": false,
				"reason": "载具货箱容积不足",
				"rect": cand_rect,
				"rot": rot_steps,
			}

	return {"ok": true, "reason": "", "rect": cand_rect, "rot": rot_steps}


func commit_local_rearrange(item_handle: String, new_rect: Rect2, new_rot: int) -> void:
	for e in _entries:
		if str(e["item"].get("h", "")) == item_handle:
			e["rect"] = new_rect
			e["rot"] = new_rot & 3
			break
	clear_ghost()
	_save_tray_positions_to_store(true)
	_canvas.queue_redraw()


func compute_normalized_drop(rect: Rect2, rot_steps: int, item_id: String) -> Dictionary:
	var cw := _get_canvas_size()
	var uw := maxf(40.0, cw.x - INNER_PAD * 2.0)
	var uh := maxf(40.0, cw.y - INNER_PAD * 2.0)
	return {
		"tray_key": tray_key,
		"item_id": item_id,
		"nx": clampf((rect.position.x - INNER_PAD) / uw, 0.0, 1.0),
		"ny": clampf((rect.position.y - INNER_PAD) / uh, 0.0, 1.0),
		"rot": rot_steps & 3,
	}


func _hit_test_entry(local_pos: Vector2) -> int:
	for i in range(_entries.size() - 1, -1, -1):
		var r: Rect2 = _entries[i]["rect"]
		if r.has_point(local_pos):
			return i
	return -1


func _on_canvas_gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		var mm: InputEventMouseMotion = event
		var hit := _hit_test_entry(mm.position)
		if hit != _hover_idx:
			_hover_idx = hit
			if hit >= 0:
				var e: Dictionary = _entries[hit]
				var it: Dictionary = e["item"]
				item_hovered.emit(it, self)
				var v_l := float(it.get("vol_ml", 0)) / 1000.0
				var l_cm := float(it.get("len_mm", 0)) / 10.0
				var w_kg := float(it.get("wt_g", 0)) / 1000.0
				var plbl := str(e.get("pkt_label", ""))
				var pkt_info := ("\n所在隔层: %s" % plbl) if not plbl.is_empty() else ""
				var extra := "\n[双击打开子容器 / 直接将物品拖到此处放入]" if (bool(it.get("is_container", false)) and (it.get("pockets", []) as Array).size() > 0) else "\n[双击或按 e 查看详细属性]"
				_canvas.tooltip_text = "%s\n容积: %.3f L | 长度: %.0f cm | 重量: %.3f kg%s\n左键拖动 | R/滚轮旋转 | 右键动作菜单 | 快捷键 e/a/E/R/r/U/w/W/d/t/*%s" % [
					str(it.get("name", "")), v_l, l_cm, w_kg, pkt_info, extra
				]
			else:
				item_hovered.emit({}, self)
				_canvas.tooltip_text = ""
			_canvas.queue_redraw()
	elif event is InputEventMouseButton:
		var mb: InputEventMouseButton = event
		var hit := _hit_test_entry(mb.position)
		if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed and hit >= 0:
			var e: Dictionary = _entries[hit]
			var it: Dictionary = e["item"]
			_selected_handle = str(it.get("h", ""))
			item_selected.emit(it, self)
			_canvas.queue_redraw()
			if mb.double_click:
				if bool(it.get("is_container", false)) and (it.get("pockets", []) as Array).size() > 0:
					open_container_requested.emit(it)
				else:
					item_context_action.emit("inspect", it, self)
				_canvas.accept_event()
				return
			var r: Rect2 = e["rect"]
			drag_started.emit(self, it, mb.position - r.position, int(e["rot"]), r.size)
			_canvas.accept_event()
			return
		if mb.button_index == MOUSE_BUTTON_RIGHT and mb.pressed and hit >= 0:
			var e: Dictionary = _entries[hit]
			var it: Dictionary = e["item"]
			_selected_handle = str(it.get("h", ""))
			item_selected.emit(it, self)
			_canvas.queue_redraw()
			context_menu_requested.emit(it, hit, self, _canvas.get_global_transform() * mb.position)
			_canvas.accept_event()
			return


func _draw_canvas() -> void:
	var cw := _canvas.size
	_canvas.draw_rect(Rect2(Vector2.ZERO, cw), COL_BG_CANVAS, true)

	var step_px := maxf(24.0, px_per_mm * 100.0)
	var tx := INNER_PAD + step_px
	while tx < cw.x - INNER_PAD:
		_canvas.draw_line(Vector2(tx, 1.0), Vector2(tx, 5.0), COL_RULER, 1.0)
		tx += step_px
	var ty := INNER_PAD + step_px
	while ty < cw.y - INNER_PAD:
		_canvas.draw_line(Vector2(1.0, ty), Vector2(5.0, ty), COL_RULER, 1.0)
		ty += step_px

	_canvas.draw_rect(Rect2(0.5, 0.5, cw.x - 1.0, cw.y - 1.0), COL_FRAME, false, 1.0)

	if _entries.is_empty() and not _ghost_active:
		if _ui_font != null:
			var empty_txt := "(空容器 — 拖入物品自由摆放)" if tray_kind == "pocket" else "(此处无物品 — 可拖入放下)"
			_canvas.draw_string(_ui_font, Vector2(10.0, cw.y * 0.5 + 4.0), empty_txt,
				HORIZONTAL_ALIGNMENT_CENTER, cw.x - 20.0, 11, COL_DIM)

	var pri := VUI.accent_primary()
	for i in range(_entries.size()):
		var e: Dictionary = _entries[i]
		var it: Dictionary = e["item"]
		var h := str(it.get("h", ""))
		var nm_full := str(it.get("name", ""))
		var is_being_dragged := (not _dragging_handle.is_empty() and h == _dragging_handle)
		var is_selected := (not _selected_handle.is_empty() and h == _selected_handle)
		var is_fav := bool(it.get("favorite", false))
		var filter_match := filter_query.is_empty() or (nm_full.to_lower().find(filter_query) >= 0) or (str(it.get("id", "")).to_lower().find(filter_query) >= 0)
		var dimmed := (not filter_query.is_empty()) and (not filter_match)
		var r: Rect2 = e["rect"]
		var rot := int(e["rot"]) & 3
		var is_cont := bool(it.get("is_container", false)) and (it.get("pockets", []) as Array).size() > 0

		var bg := COL_ITEM_HOVER if (i == _hover_idx or is_selected) else COL_ITEM_BG
		var bd := pri if (i == _hover_idx or is_selected) else (COL_YELLOW if (not filter_query.is_empty() and filter_match) else (COL_ITEM_CONT_BORDER if is_cont else COL_ITEM_BORDER))
		var bd_w := 1.5 if (is_selected or (not filter_query.is_empty() and filter_match)) else 1.0
		if is_being_dragged:
			bg.a = 0.25
			bd.a = 0.35
		elif dimmed:
			bg.a = 0.35
			bd.a = 0.25

		_canvas.draw_rect(r, bg, true)
		_canvas.draw_rect(Rect2(r.position + Vector2(0.5, 0.5), r.size - Vector2.ONE), bd, false, bd_w)

		var sprite_sz := clampf(minf(r.size.x, r.size.y - 12.0), 18.0, 56.0)
		var sp_center := Vector2(r.position.x + r.size.x * 0.5, r.position.y + (r.size.y - 11.0) * 0.5 + 1.0)
		var tint := Color(1.0, 1.0, 1.0, 0.25 if (is_being_dragged or dimmed) else 1.0)
		_canvas.draw_set_transform(sp_center, float(rot) * PI * 0.5, Vector2.ONE)
		Tiles.draw_at_subtile(_canvas, str(it.get("sprite", it.get("id", ""))),
			Vector2(-sprite_sz * 0.5, -sprite_sz * 0.5), sprite_sz, 0, -1, 0, tint)
		_canvas.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

		if _ui_font != null and r.size.x >= 32.0:
			var txt_col := COL_TEXT if (not is_being_dragged and not dimmed) else Color(0.6, 0.6, 0.6, 0.35)
			_canvas.draw_string(_ui_font, Vector2(r.position.x + 3.0, r.end.y - 3.0), nm_full,
				HORIZONTAL_ALIGNMENT_LEFT, r.size.x - 6.0, 10, txt_col)

		var qty := int(it.get("qty", 1))
		if qty > 1 and _ui_font != null:
			var qtxt := "x%d" % qty
			_canvas.draw_string(_ui_font, Vector2(r.position.x + 2.0, r.position.y + 10.0), qtxt,
				HORIZONTAL_ALIGNMENT_RIGHT, r.size.x - 4.0, 10, pri)

		if is_cont and _ui_font != null:
			_canvas.draw_string(_ui_font, Vector2(r.position.x + 3.0, r.position.y + 10.0), "[+]",
				HORIZONTAL_ALIGNMENT_LEFT, 24.0, 10, COL_YELLOW)

		if is_fav and _ui_font != null:
			var fx := r.position.x + (25.0 if is_cont else 3.0)
			_canvas.draw_string(_ui_font, Vector2(fx, r.position.y + 10.0), "★",
				HORIZONTAL_ALIGNMENT_LEFT, 14.0, 10, COL_YELLOW)

	# Ghost placement preview during active drag
	if _ghost_active:
		var gcol := (COL_YELLOW if _ghost_into_sub else COL_GREEN) if _ghost_ok else COL_RED
		var gfill := Color(gcol.r, gcol.g, gcol.b, 0.24)
		_canvas.draw_rect(_ghost_rect, gfill, true)
		_canvas.draw_rect(Rect2(_ghost_rect.position + Vector2(0.5, 0.5), _ghost_rect.size - Vector2.ONE), gcol, false, 2.0)
		if not _ghost_reason.is_empty() and _ui_font != null:
			var tip_w := minf(cw.x - 12.0, maxf(120.0, float(_ghost_reason.length()) * 11.0 + 16.0))
			var tip_x := clampf(_ghost_rect.position.x, 4.0, maxf(4.0, cw.x - tip_w - 4.0))
			var tip_y := _ghost_rect.position.y - 20.0
			if tip_y < 4.0:
				tip_y = minf(cw.y - 20.0, _ghost_rect.end.y + 4.0)
			var tip_bg := Color(0.06, 0.12, 0.06, 0.96) if _ghost_ok else Color(0.14, 0.03, 0.03, 0.96)
			var tip_fg := COL_YELLOW if _ghost_into_sub else Color(1.0, 0.80, 0.80, 1.0)
			_canvas.draw_rect(Rect2(tip_x, tip_y, tip_w, 17.0), tip_bg, true)
			_canvas.draw_rect(Rect2(tip_x + 0.5, tip_y + 0.5, tip_w - 1.0, 16.0), gcol, false, 1.0)
			_canvas.draw_string(_ui_font, Vector2(tip_x + 4.0, tip_y + 12.5), _ghost_reason,
				HORIZONTAL_ALIGNMENT_LEFT, tip_w - 8.0, 10, tip_fg)
