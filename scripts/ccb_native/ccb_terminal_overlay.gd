extends Control

# Renders the composite CCB terminal + ImTui cell framebuffer (16 bytes/cell)
# AND wraps ALL in-game CCB ImGui & Curses overlay panels (Construction *, Shift+V,
# Zone Manager Y, Mutations [, Bionics p, Crafting &, Advanced Inv /, Missions M,
# Factions #, Morale v, Character @, Options, Keybindings, Pause Menu, Mod Lua UIs, etc.)
# in unified, floating, draggable, resizable CCB Free-Window Chrome!
# - Cells flagged with CCB_CELL_TERRAIN (0x01) are left 100% transparent so the
#   Godot 4.5 GPU-lit, shadowed, weather-rendered vanilla tileset world shines through.
# - When has_terrain == false (e.g. Overmap m), the full curses background renders
#   first so Overmap is NEVER blacked out, while overlay dialogs/sidebars stay hosted.

signal hosted_offset_changed()
signal mouse_view_updated(lines: Array)

const CELL_STRIDE := 16
const FLAG_TERRAIN := 0x01
const FLAG_IMGUI := 0x02
const FLAG_CONT := 0x08
const VUI = preload("res://scripts/ccb_vanilla_theme.gd")

const CHROME_TITLE_H := 23.0
const CHROME_SNAP_DIST := 10.0
const CHROME_BTN_W := 22.0
const CHROME_MODE_W := 24.0
const CHROME_RESET_W := 34.0
const RESIZE_GRIP_SZ := 14.0

const COL_TITLE_BG := Color(0.055, 0.065, 0.085, 0.98)
const COL_TITLE_FOCUSED := Color(0.055, 0.145, 0.185, 0.98)
const COL_BORDER := Color(0.41, 0.43, 0.48, 1.0)
const COL_BORDER_FOCUSED := Color(0.28, 0.85, 0.94, 1.0)
const COL_CYAN := Color(0.31, 0.90, 0.98, 1.0)
const COL_TEXT := Color(0.88, 0.90, 0.92, 1.0)
const COL_BTN_BG := Color(0.08, 0.10, 0.13, 1.0)
const COL_BTN_HOVER := Color(0.14, 0.25, 0.30, 1.0)
const COL_CLOSE_HOVER := Color(0.42, 0.12, 0.14, 1.0)

const KNOWN_TITLE_ZH := {
	"crafting": "制作",
	"construction": "建造",
	"bionics": "生化插件",
	"mutations": "变异",
	"overmap_sidebar": "大地图图例",
	"surroundings": "附近物品与怪物",
	"zones": "区域管理",
	"morale": "士气",
	"missions": "任务",
	"factions": "阵营",
	"diary": "日记",
	"scores": "成就与击杀",
	"options": "游戏选项",
	"keybindings": "按键设置",
	"inventory": "物品栏",
	"advanced inventory": "高级物品栏",
}

var cols := 0
var rows := 0
var cell_w := 8
var cell_h := 20
var cells := PackedByteArray()
var cursor := Vector2i(-1, -1)
var has_terrain := false
var in_game := false
var cutout_enabled := true
var suppress_outside_rect := Rect2i()
var suppress_legacy_sidebar := false
var hosted_windows_enabled := true
var capture_mouse_view_to_native := true
var ui_font: Font
var text_size := 16
var font_baseline := 16.0
var ime_preedit := ""
var modal_rect := Rect2i()
var modal_owner := 0
var creator_dialog_only := false
var _windows: Array = []
var _modal_regions: Array = []
var _modal_input_regions: Array = []
var _col_cache: Dictionary = {}
var _glyph_cache: Dictionary = {}
var _cjk_batch_font: Font = null
var _ascii_batch_ok := false
var _cjk_batch_ok := false
var _ascii_max_run := 8
var _cjk_max_run := 12
var last_draw_string_calls := 0

# Hosted Free-Window drag, resize & persistence state
var _user_dir := ""
var _hosted_states: Dictionary = {}   # persist_key -> { "pos": Vector2, "scale": float, "max": bool }
var _chrome_entries: Array = []       # Array[Dictionary] in back-to-front draw order
var _group_transforms: Dictionary = {} # root_id (int) -> { "origin": Vector2, "scale": float, "body_rect": Rect2, "orig_rect": Rect2 }

var _drag_mode := "" # "" | "move" | "resize"
var _drag_root_id := 0
var _drag_persist_key := ""
var _drag_start_mouse := Vector2.ZERO
var _drag_start_pos := Vector2.ZERO
var _drag_start_scale := 1.0
var _drag_orig_rect := Rect2()
var _hover_btn_kind := "" # "" | "max" | "reset" | "close" | "resize"
var _hover_btn_root := 0


func set_user_dir(p_user_dir: String) -> void:
	if p_user_dir != _user_dir and not p_user_dir.is_empty():
		_user_dir = p_user_dir
		_load_hosted_states()


func set_ime_preedit(text: String) -> void:
	if ime_preedit != text:
		ime_preedit = text
		queue_redraw()


func _get_cached_color(rgba: int) -> Color:
	var c = _col_cache.get(rgba)
	if c != null:
		return c
	var col := _unpack_color(rgba)
	if _col_cache.size() < 512:
		_col_cache[rgba] = col
	return col


func _cell_background(rgba: int) -> Color:
	if creator_dialog_only:
		match rgba & 0xFFFFFF:
			0x000000: return Color("#171a21")
			0x121212: return Color("#292f3c")
	return _get_cached_color(rgba)


func _get_cached_glyph(cp: int) -> String:
	var s = _glyph_cache.get(cp)
	if s != null:
		return s
	var g := char(cp)
	if _glyph_cache.size() < 4096:
		_glyph_cache[cp] = g
	return g


func set_cutout_enabled(enabled: bool) -> void:
	if cutout_enabled != enabled:
		cutout_enabled = enabled
		queue_redraw()


func set_suppress_outside_rect(r: Rect2i) -> void:
	if suppress_outside_rect != r:
		suppress_outside_rect = r
		queue_redraw()


func set_suppress_legacy_sidebar(enabled: bool) -> void:
	if suppress_legacy_sidebar != enabled:
		suppress_legacy_sidebar = enabled
		queue_redraw()


func configure_font(f: Font, cw: int, ch: int, size_px: int) -> void:
	ui_font = f
	cell_w = maxi(6, cw)
	cell_h = maxi(12, ch)
	text_size = maxi(6, size_px)
	_cjk_batch_font = ui_font
	_ascii_batch_ok = false
	_cjk_batch_ok = false
	_ascii_max_run = 8
	_cjk_max_run = 12
	if ui_font != null:
		var a_adv := ui_font.get_string_size("AAAAAAAA", HORIZONTAL_ALIGNMENT_LEFT, -1.0, text_size).x / 8.0
		var i_adv := ui_font.get_string_size("iiiiiiii", HORIZONTAL_ALIGNMENT_LEFT, -1.0, text_size).x / 8.0
		var sp_adv := ui_font.get_string_size("        ", HORIZONTAL_ALIGNMENT_LEFT, -1.0, text_size).x / 8.0
		var is_mono := absf(a_adv - i_adv) <= 0.12 and absf(a_adv - sp_adv) <= 0.12
		var a_err := absf(a_adv - float(cell_w))
		if is_mono and a_err <= 0.40:
			_ascii_batch_ok = true
			_ascii_max_run = clampi(int(floor(1.6 / maxf(0.02, a_err))), 4, 48)

		var c0 := ui_font.get_string_size("中中中中", HORIZONTAL_ALIGNMENT_LEFT, -1.0, text_size).x / 4.0
		var c_pad := int(round(float(cell_w * 2) - c0))
		if c_pad != 0:
			var fv := FontVariation.new()
			fv.base_font = ui_font
			fv.spacing_glyph = c_pad
			_cjk_batch_font = fv
		var c_adv := _cjk_batch_font.get_string_size("中中中中中中中中", HORIZONTAL_ALIGNMENT_LEFT, -1.0, text_size).x / 8.0
		var c_err := absf(c_adv - float(cell_w * 2))
		if c_err <= 0.40:
			_cjk_batch_ok = true
			_cjk_max_run = clampi(int(floor(1.6 / maxf(0.02, c_err))), 4, 24)
		var ascent := ui_font.get_ascent(text_size)
		font_baseline = clampf((float(cell_h) + ascent - ui_font.get_descent(text_size)) * 0.5, 1.0, float(cell_h - 1))
	else:
		font_baseline = float(cell_h) * 0.82
	_rebuild_hosted_chrome()
	queue_redraw()


func update_frame(frame: Dictionary) -> void:
	if not bool(frame.get("valid", false)):
		return
	cols = int(frame.get("cols", 0))
	rows = int(frame.get("rows", 0))
	cells = frame.get("cells", PackedByteArray())
	cursor = frame.get("cursor", Vector2i(-1, -1))
	has_terrain = bool(frame.get("has_terrain", false))
	in_game = bool(frame.get("in_game", false))
	_windows = frame.get("windows", [])
	modal_rect = frame.get("modal_rect", Rect2i())
	_modal_regions = frame.get("modal_regions", [])
	_modal_input_regions = frame.get("modal_input_regions", _modal_regions)
	modal_owner = 0
	if modal_rect.has_area():
		for i in range(_windows.size() - 1, -1, -1):
			if _windows[i]["blocking"]:
				modal_owner = int(_windows[i]["id"])
				break
	var creator_suspended := frame.has("creator_dialog")
	if creator_suspended and modal_owner == 0:
		var front := int(frame.creator_dialog)
		for w: Dictionary in _windows:
			if int(w.id) == front:
				modal_owner = front
				modal_rect = w.clip
				break
	creator_dialog_only = creator_suspended and modal_rect.has_area()
	if creator_dialog_only:
		_windows = _windows.filter(func(w: Dictionary) -> bool: return int(w.id) == modal_owner or int(w.owner_id) == modal_owner)
		if _modal_regions.is_empty():
			_modal_input_regions = []
			for w: Dictionary in _windows:
				_modal_regions.append(w.clip)
				if w.get("accepts_input", int(w.id) == modal_owner):
					_modal_input_regions.append(w.clip)
	elif in_game and capture_mouse_view_to_native and not _windows.is_empty():
		var filtered: Array = []
		for w: Dictionary in _windows:
			if _is_mouse_view_window(w):
				var mv_lines := _extract_colored_window_lines(w.get("clip", Rect2i()))
				if not mv_lines.is_empty():
					mouse_view_updated.emit(mv_lines)
				continue
			filtered.append(w)
		_windows = filtered
	visible = creator_dialog_only or (not creator_suspended and not frame.has("creator"))
	_rebuild_hosted_chrome()
	z_index = 2 if has_hosted_windows() else (1 if creator_dialog_only else 0)
	queue_redraw()


func _is_hosted_wrapping_active() -> bool:
	return hosted_windows_enabled and in_game and (not creator_dialog_only) and (not _windows.is_empty())


func has_hosted_windows() -> bool:
	return not _chrome_entries.is_empty()


func has_panel_windows() -> bool:
	for ce: Dictionary in _chrome_entries:
		if not bool(ce.get("passive_hover", false)):
			return true
	return false


func get_active_window_transform() -> Dictionary:
	if not _is_hosted_wrapping_active() or _chrome_entries.is_empty():
		return {"origin": Vector2.ZERO, "scale": 1.0}
	if modal_owner != 0 and _group_transforms.has(modal_owner):
		return _group_transforms[modal_owner]
	var top: Dictionary = _chrome_entries[_chrome_entries.size() - 1]
	var rid := int(top.get("root_id", 0))
	return _group_transforms.get(rid, {"origin": Vector2.ZERO, "scale": 1.0})


func get_active_window_offset() -> Vector2:
	var xf := get_active_window_transform()
	return xf.get("origin", Vector2.ZERO)


func is_pointer_on_hosted_window(viewport_pos: Vector2) -> bool:
	if not _is_hosted_wrapping_active():
		return false
	var local := make_canvas_position_local(viewport_pos)
	for i in range(_chrome_entries.size() - 1, -1, -1):
		var ce: Dictionary = _chrome_entries[i]
		if (ce["titlebar_rect"] as Rect2).has_point(local) or (ce["body_rect"] as Rect2).has_point(local):
			return true
	for i in range(_windows.size() - 1, -1, -1):
		var w: Dictionary = _windows[i]
		var tr_clip := _transform_pixel_rect(_pixel_rect(w["clip"]), _transform_for_window(w))
		if tr_clip.has_point(local):
			return true
	return false


func reset_all_hosted_offsets() -> void:
	_hosted_states.clear()
	_save_hosted_states()
	_rebuild_hosted_chrome()
	hosted_offset_changed.emit()
	queue_redraw()


func handle_chrome_input(event: InputEvent) -> int:
	# Returns: 0 = not handled, 1 = consumed by drag/resize/toggle chrome, 2 = close [X] requested
	if _chrome_entries.is_empty():
		_drag_mode = ""
		_drag_root_id = 0
		return 0

	if event is InputEventMouseMotion:
		var mm: InputEventMouseMotion = event
		var local := make_canvas_position_local(mm.position)
		if _drag_mode == "move" and _drag_root_id != 0:
			var delta := local - _drag_start_mouse
			var cur_scale := _drag_start_scale
			var scaled_sz := _drag_orig_rect.size * cur_scale
			var new_pos := _clamp_body_pos(_drag_start_pos + delta, scaled_sz, not mm.alt_pressed)
			_hosted_states[_drag_persist_key] = {"pos": new_pos, "scale": cur_scale, "max": false}
			_rebuild_hosted_chrome()
			hosted_offset_changed.emit()
			queue_redraw()
			return 1
		if _drag_mode == "resize" and _drag_root_id != 0:
			var delta := local - _drag_start_mouse
			var sx := (_drag_orig_rect.size.x * _drag_start_scale + delta.x) / maxf(1.0, _drag_orig_rect.size.x)
			var sy := (_drag_orig_rect.size.y * _drag_start_scale + delta.y) / maxf(1.0, _drag_orig_rect.size.y)
			var target_scale := clampf(maxf(sx, sy), 0.35, 1.35)
			# Ensure scaled window fits inside viewport
			var max_fit := minf(maxf(0.35, size.x / maxf(1.0, _drag_orig_rect.size.x)),
				maxf(0.35, (size.y - CHROME_TITLE_H) / maxf(1.0, _drag_orig_rect.size.y)))
			target_scale = minf(target_scale, maxf(0.35, minf(1.35, max_fit)))
			var new_pos := _clamp_body_pos(_drag_start_pos, _drag_orig_rect.size * target_scale, false)
			_hosted_states[_drag_persist_key] = {"pos": new_pos, "scale": target_scale, "max": false}
			_rebuild_hosted_chrome()
			hosted_offset_changed.emit()
			queue_redraw()
			return 1
		var prev_kind := _hover_btn_kind
		var prev_root := _hover_btn_root
		_hover_btn_kind = ""
		_hover_btn_root = 0
		for i in range(_chrome_entries.size() - 1, -1, -1):
			var ce: Dictionary = _chrome_entries[i]
			var rid := int(ce["root_id"])
			if (ce["close_rect"] as Rect2).has_point(local):
				_hover_btn_kind = "close"
				_hover_btn_root = rid
				break
			var reset_r: Rect2 = ce["reset_rect"]
			if reset_r.has_area() and reset_r.has_point(local):
				_hover_btn_kind = "reset"
				_hover_btn_root = rid
				break
			var max_r: Rect2 = ce["max_rect"]
			if max_r.has_area() and max_r.has_point(local):
				_hover_btn_kind = "max"
				_hover_btn_root = rid
				break
			var grip_r: Rect2 = ce["resize_rect"]
			if grip_r.has_area() and grip_r.has_point(local):
				_hover_btn_kind = "resize"
				_hover_btn_root = rid
				break
		if _hover_btn_kind != prev_kind or _hover_btn_root != prev_root:
			queue_redraw()
		return 0

	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event
		var local := make_canvas_position_local(mb.position)
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if not mb.pressed:
				if not _drag_mode.is_empty():
					_drag_mode = ""
					_drag_root_id = 0
					_save_hosted_states()
					hosted_offset_changed.emit()
					queue_redraw()
					return 1
				return 0
			for i in range(_chrome_entries.size() - 1, -1, -1):
				var ce: Dictionary = _chrome_entries[i]
				var pkey := str(ce["persist_key"])
				var close_r: Rect2 = ce["close_rect"]
				if close_r.has_area() and close_r.has_point(local):
					return 2
				var reset_r: Rect2 = ce["reset_rect"]
				if reset_r.has_area() and reset_r.has_point(local):
					_hosted_states.erase(pkey)
					_save_hosted_states()
					_rebuild_hosted_chrome()
					hosted_offset_changed.emit()
					queue_redraw()
					return 1
				var max_r: Rect2 = ce["max_rect"]
				if max_r.has_area() and max_r.has_point(local):
					var is_max := bool(ce["maximized"])
					if is_max:
						_hosted_states.erase(pkey)
					else:
						_hosted_states[pkey] = {"pos": Vector2.ZERO, "scale": 1.0, "max": true}
					_save_hosted_states()
					_rebuild_hosted_chrome()
					hosted_offset_changed.emit()
					queue_redraw()
					return 1
				var grip_r: Rect2 = ce["resize_rect"]
				if grip_r.has_area() and grip_r.has_point(local):
					_drag_mode = "resize"
					_drag_root_id = int(ce["root_id"])
					_drag_persist_key = pkey
					_drag_start_mouse = local
					_drag_start_pos = (ce["body_rect"] as Rect2).position
					_drag_start_scale = float(ce["scale"])
					_drag_orig_rect = ce["orig_rect"]
					return 1
				var tb_r: Rect2 = ce["titlebar_rect"]
				if tb_r.has_point(local):
					if mb.double_click:
						var is_max2 := bool(ce["maximized"])
						if is_max2:
							_hosted_states.erase(pkey)
						else:
							_hosted_states[pkey] = {"pos": Vector2.ZERO, "scale": 1.0, "max": true}
						_save_hosted_states()
						_rebuild_hosted_chrome()
						hosted_offset_changed.emit()
						queue_redraw()
						return 1
					_drag_mode = "move"
					_drag_root_id = int(ce["root_id"])
					_drag_persist_key = pkey
					_drag_start_mouse = local
					_drag_start_pos = (ce["body_rect"] as Rect2).position
					_drag_start_scale = float(ce["scale"])
					_drag_orig_rect = ce["orig_rect"]
					return 1
	return 0


func _root_id_for_window(w: Dictionary) -> int:
	var oid := int(w.get("owner_id", 0))
	return oid if oid != 0 else int(w.get("id", 0))


func _transform_for_window(w: Dictionary) -> Dictionary:
	if not _is_hosted_wrapping_active():
		return {"origin": Vector2.ZERO, "scale": 1.0}
	var rid := _root_id_for_window(w)
	return _group_transforms.get(rid, {"origin": Vector2.ZERO, "scale": 1.0})


static func _transform_pixel_rect(r: Rect2, xf: Dictionary) -> Rect2:
	var sc := float(xf.get("scale", 1.0))
	var org: Vector2 = xf.get("origin", Vector2.ZERO)
	return Rect2(org + r.position * sc, r.size * sc)


func _is_mouse_view_window(w: Dictionary) -> bool:
	if bool(w.get("blocking", false)):
		return false
	var clip_i: Rect2i = w.get("clip", Rect2i())
	if not clip_i.has_area():
		return false
	var t := _clean_window_title(str(w.get("title", "")), clip_i)
	var tl := t.to_lower()
	return ("鼠标视图" in t) or ("mouse view" in tl)


func _extract_colored_window_lines(clip_rect: Rect2i) -> Array:
	var out: Array = []
	if cols <= 0 or rows <= 0 or cells.size() < cols * rows * CELL_STRIDE:
		return out
	# Skip top/bottom box border rows (row 0 = "< 鼠标视图 >", last row = bottom border)
	var y0 := maxi(0, clip_rect.position.y + 1)
	var y1 := mini(rows, clip_rect.end.y - 1)
	var x0 := maxi(0, clip_rect.position.x + 1)
	var x1 := mini(cols, clip_rect.end.x - 1)
	for y in range(y0, y1):
		var row_base := y * cols * CELL_STRIDE
		var line := ""
		var first_fg := 0
		var has_fg := false
		for x in range(x0, x1):
			var off := row_base + x * CELL_STRIDE
			if (cells.decode_u8(off + 13) & FLAG_CONT) != 0:
				continue
			var cp := cells.decode_u32(off)
			if cp >= 0x2500 and cp <= 0x257F:
				continue
			if cp < 32:
				line += " "
			else:
				if cp > 32 and not has_fg:
					first_fg = cells.decode_u32(off + 4)
					has_fg = true
				line += char(cp)
		var stripped := line.strip_edges()
		if not stripped.is_empty():
			var col := _get_cached_color(first_fg) if has_fg else Color(0.86, 0.88, 0.92, 1.0)
			out.append({"text": stripped, "color": col})
	return out


func _clean_window_title(raw_title: String, clip_rect: Rect2i) -> String:
	var t := raw_title.strip_edges()
	var lower := t.to_lower()
	if KNOWN_TITLE_ZH.has(lower):
		return KNOWN_TITLE_ZH[lower]
	var generic_ids := [
		"window", "popup", "uilist", "query_popup", "string_input_popup",
		"menu", "dialog", "imtui", "modal", "overlay", "panel",
	]
	var is_generic := t.is_empty() or generic_ids.has(lower) or lower.begins_with("debug") or lower.begins_with("imtui") or lower.begins_with("uilist")
	if not is_generic:
		return t
	# Extract localized Chinese/English title from top 3 rows of curses/ImTui cells
	if cols > 0 and rows > 0 and cells.size() >= cols * rows * CELL_STRIDE:
		var y_end := mini(rows, clip_rect.position.y + mini(3, clip_rect.size.y))
		for y in range(maxi(0, clip_rect.position.y), y_end):
			var line := ""
			var row_base := y * cols * CELL_STRIDE
			for x in range(maxi(0, clip_rect.position.x), mini(cols, clip_rect.end.x)):
				var off := row_base + x * CELL_STRIDE
				if (cells.decode_u8(off + 13) & FLAG_CONT) != 0:
					continue
				var cp := cells.decode_u32(off)
				if cp < 32 or (cp >= 0x2500 and cp <= 0x257F):
					if not line.is_empty() and not line.ends_with(" "):
						line += " "
					continue
				line += char(cp)
			var cleaned := line.strip_edges()
			if cleaned.length() >= 2:
				if cleaned.length() > 36:
					cleaned = cleaned.substr(0, 36) + "…"
				return cleaned
	return t if not t.is_empty() else "CCB 窗口"


func _clamp_body_pos(desired_pos: Vector2, scaled_sz: Vector2, enable_snap: bool) -> Vector2:
	var vp := size
	if vp.x <= 64.0 or vp.y <= 64.0:
		return desired_pos.round()
	var top_min := CHROME_TITLE_H if (scaled_sz.y + CHROME_TITLE_H <= vp.y + 1.0) else 0.0
	var max_x := maxf(0.0, vp.x - scaled_sz.x)
	var max_y := maxf(top_min, vp.y - scaled_sz.y)
	var p := Vector2(clampf(desired_pos.x, 0.0, max_x), clampf(desired_pos.y, top_min, max_y))
	if enable_snap:
		if absf(p.x) <= CHROME_SNAP_DIST:
			p.x = 0.0
		elif absf(p.x - max_x) <= CHROME_SNAP_DIST:
			p.x = max_x
		if absf(p.y - top_min) <= CHROME_SNAP_DIST:
			p.y = top_min
		elif absf(p.y - max_y) <= CHROME_SNAP_DIST:
			p.y = max_y
	return p.round()


func _compute_default_placement(orig_px: Rect2, is_overmap_sidebar: bool) -> Dictionary:
	var vp := size
	if vp.x <= 64.0 or vp.y <= 64.0:
		return {"pos": orig_px.position, "scale": 1.0, "max": false}
	if is_overmap_sidebar:
		# Keep Overmap legend neatly aligned on the right side without blocking the overmap grid
		return {"pos": orig_px.position, "scale": 1.0, "max": false}
	var fits_with_margin := (orig_px.size.x <= vp.x - 40.0) and (orig_px.size.y <= vp.y - CHROME_TITLE_H - 28.0)
	if fits_with_margin:
		var pos := orig_px.position
		if pos.y < CHROME_TITLE_H:
			pos.y = CHROME_TITLE_H + 8.0
		return {"pos": _clamp_body_pos(pos, orig_px.size, false), "scale": 1.0, "max": false}
	# Large / full-screen CCB panel (Construction *, Crafting &, Shift+V, Zone Manager Y,
	# Mutations [, Bionics p, Advanced Inv /, Character @, etc.) -> float cleanly with drag & resize room!
	var is_right_side_panel := (orig_px.position.x > vp.x * 0.30) and (orig_px.size.x < vp.x * 0.68)
	var fit_sc := minf((vp.x - 76.0) / maxf(1.0, orig_px.size.x), (vp.y - CHROME_TITLE_H - 44.0) / maxf(1.0, orig_px.size.y))
	var sc := clampf(fit_sc, 0.72, 0.88)
	var scaled_sz := orig_px.size * sc
	var def_pos: Vector2
	if is_right_side_panel:
		# Float Shift+V / Zone Manager Y cleanly on the right so the live GPU map on the left stays unobstructed!
		def_pos = Vector2(vp.x - scaled_sz.x - 18.0, CHROME_TITLE_H + 14.0)
	else:
		def_pos = Vector2((vp.x - scaled_sz.x) * 0.5, CHROME_TITLE_H + (vp.y - CHROME_TITLE_H - scaled_sz.y) * 0.5)
	return {"pos": _clamp_body_pos(def_pos, scaled_sz, false), "scale": sc, "max": false}


func _rebuild_hosted_chrome() -> void:
	_chrome_entries.clear()
	_group_transforms.clear()
	if not _is_hosted_wrapping_active():
		_drag_mode = ""
		_drag_root_id = 0
		return

	var primary_by_root: Dictionary = {}
	var order_roots: Array[int] = []
	for w: Dictionary in _windows:
		var clip_r: Rect2i = w.get("clip", Rect2i())
		if not clip_r.has_area():
			continue
		var rid := _root_id_for_window(w)
		var wid := int(w.get("id", 0))
		if not primary_by_root.has(rid):
			primary_by_root[rid] = w
			order_roots.append(rid)
		else:
			var cur: Dictionary = primary_by_root[rid]
			var cur_id := int(cur.get("id", 0))
			if wid == rid and cur_id != rid:
				primary_by_root[rid] = w
			elif bool(w.get("blocking", false)) and not bool(cur.get("blocking", false)):
				primary_by_root[rid] = w

	# Detect Overmap screen (contains OVERMAP_SIDEBAR / "大地图" ImGui pane alongside curses map grid)
	var is_overmap_screen := false
	if not has_terrain:
		for w_chk: Dictionary in _windows:
			var t_chk := str(w_chk.get("title", "")).strip_edges().to_lower()
			if t_chk == "overmap_sidebar" or t_chk == "大地图" or t_chk == "overmap":
				is_overmap_screen = true
				break

	# Detect full-screen multi-pane Trade screen (npctrade.cpp draws full-screen split columns
	# alongside a center header/status window; wrapping only a sub-window in floating chrome
	# creates a conflicting red frame right across the middle of both trade columns!).
	if not has_terrain and not is_overmap_screen and cols >= 40 and rows >= 10 and cells.size() >= cols * rows * CELL_STRIDE:
		var top_scan := ""
		var scan_rows := mini(rows, 12)
		for sy in range(scan_rows):
			var rbase := sy * cols * CELL_STRIDE
			for sx in range(cols):
				var off := rbase + sx * CELL_STRIDE
				if (cells.decode_u8(off + 13) & FLAG_CONT) != 0:
					continue
				var cp := cells.decode_u32(off)
				if cp >= 32:
					top_scan += char(cp)
			top_scan += "\n"
		var top_low := top_scan.to_lower()
		if ("自动平衡交易" in top_scan) or ("autobalance" in top_low) or (("交易" in top_scan) and ("单位价格" in top_scan or "price" in top_low or "bulk volume" in top_low or "总重量" in top_scan or "total weight" in top_low)):
			_drag_mode = ""
			_drag_root_id = 0
			return

	for rid: int in order_roots:
		var w: Dictionary = primary_by_root[rid]
		var rect_i: Rect2i = w.get("rect", Rect2i())
		var clip_i: Rect2i = w.get("clip", rect_i)
		if clip_i.size.x < 8 or clip_i.size.y < 2:
			continue
		if not bool(w.get("accepts_input", true)) and not bool(w.get("blocking", false)):
			continue
		var orig_px := _pixel_rect(rect_i)
		var raw_title := str(w.get("title", ""))
		var title := _clean_window_title(raw_title, clip_i)
		var title_lower := title.to_lower()
		var is_passive_hover := (not bool(w.get("blocking", false))) and (("鼠标视图" in title) or ("mouse view" in title_lower))
		if is_passive_hover:
			title = "鼠标视图"
		if is_overmap_screen and (title.begins_with("###") or raw_title.is_empty()):
			title = "大地图"
		var pkey := "hosted:" + title if not title.is_empty() else "hosted:#%d" % rid
		# On Overmap screen, keep the map grid and sidebar cleanly aligned 1:1 with zero overlap!
		var is_om_pane := is_overmap_screen and (raw_title.is_empty() or raw_title.strip_edges().to_lower() in ["overmap_sidebar", "大地图", "overmap"])

		var def := _compute_default_placement(orig_px, is_om_pane)
		if is_passive_hover and size.x > 64.0:
			# Park Mouse View cleanly at top-center between left/right HUD modules (still freely draggable!)
			var hv_sc := minf(1.0, (size.y - CHROME_TITLE_H - 60.0) / maxf(1.0, orig_px.size.y))
			hv_sc = clampf(hv_sc, 0.80, 1.0)
			var hv_sz := orig_px.size * hv_sc
			def = {"pos": _clamp_body_pos(Vector2((size.x - hv_sz.x) * 0.5, CHROME_TITLE_H + 8.0), hv_sz, false), "scale": hv_sc, "max": false}
		var saved: Dictionary = _hosted_states.get(pkey, {})
		var is_max := bool(saved.get("max", false))
		var sc: float
		var body_pos: Vector2
		if is_max:
			sc = minf(1.0, minf(size.x / maxf(1.0, orig_px.size.x), size.y / maxf(1.0, orig_px.size.y)))
			var max_sz := orig_px.size * sc
			body_pos = Vector2((size.x - max_sz.x) * 0.5, (size.y - max_sz.y) * 0.5).round()
		elif not saved.is_empty():
			sc = clampf(float(saved.get("scale", def["scale"])), 0.35, 1.35)
			body_pos = _clamp_body_pos(saved.get("pos", def["pos"]), orig_px.size * sc, false)
		else:
			sc = float(def["scale"])
			body_pos = def["pos"]

		var scaled_sz := (orig_px.size * sc).round()
		var body_px := Rect2(body_pos, scaled_sz)
		var draw_origin := body_px.position - orig_px.position * sc
		_group_transforms[rid] = {
			"origin": draw_origin,
			"scale": sc,
			"body_rect": body_px,
			"orig_rect": orig_px,
		}

		var tb_rect: Rect2
		var compact_bar := false
		if body_px.position.y >= CHROME_TITLE_H - 1.0:
			tb_rect = Rect2(body_px.position.x, body_px.position.y - CHROME_TITLE_H, body_px.size.x, CHROME_TITLE_H)
		else:
			compact_bar = true
			var pill_w := clampf(minf(body_px.size.x * 0.42, 260.0), 130.0, body_px.size.x)
			tb_rect = Rect2(body_px.end.x - pill_w, body_px.position.y, pill_w, CHROME_TITLE_H)

		var close_rect := Rect2() if is_passive_hover else Rect2(tb_rect.end.x - CHROME_BTN_W - 2.0, tb_rect.position.y + 2.0, CHROME_BTN_W, CHROME_TITLE_H - 4.0)
		var max_rect := Rect2() if is_passive_hover else Rect2(close_rect.position.x - CHROME_MODE_W - 3.0, tb_rect.position.y + 2.0, CHROME_MODE_W, CHROME_TITLE_H - 4.0)
		var reset_rect := Rect2()
		if not saved.is_empty() and tb_rect.size.x >= 150.0:
			var anchor_x := (max_rect.position.x if max_rect.has_area() else tb_rect.end.x) - CHROME_RESET_W - 3.0
			reset_rect = Rect2(anchor_x, tb_rect.position.y + 2.0, CHROME_RESET_W, CHROME_TITLE_H - 4.0)
		var resize_rect := Rect2()
		if not is_max and not compact_bar and not is_passive_hover:
			resize_rect = Rect2(body_px.end.x - RESIZE_GRIP_SZ, body_px.end.y - RESIZE_GRIP_SZ, RESIZE_GRIP_SZ, RESIZE_GRIP_SZ)
		# On Overmap, only draw chrome on the primary sidebar/modal so the map pane stays clean without duplicate bars
		if is_overmap_screen and raw_title.is_empty() and not bool(w.get("blocking", false)):
			continue

		_chrome_entries.append({
			"root_id": rid,
			"persist_key": pkey,
			"title": title,
			"draggable": true,
			"passive_hover": is_passive_hover,
			"maximized": is_max,
			"compact_bar": compact_bar,
			"scale": sc,
			"orig_rect": orig_px,
			"body_rect": body_px,
			"titlebar_rect": tb_rect,
			"max_rect": max_rect,
			"reset_rect": reset_rect,
			"close_rect": close_rect,
			"resize_rect": resize_rect,
		})


func _hosted_layout_path() -> String:
	return _user_dir.path_join("hosted_window_offsets.json") if not _user_dir.is_empty() else ""


func _load_hosted_states() -> void:
	_hosted_states.clear()
	var path := _hosted_layout_path()
	if path.is_empty() or not FileAccess.file_exists(path):
		return
	var txt := FileAccess.get_file_as_string(path)
	var parsed = JSON.parse_string(txt)
	if parsed is Dictionary:
		for k in parsed.keys():
			var v = parsed[k]
			if v is Dictionary and v.has("pos_x"):
				_hosted_states[str(k)] = {
					"pos": Vector2(float(v.get("pos_x", 0.0)), float(v.get("pos_y", 0.0))),
					"scale": clampf(float(v.get("scale", 1.0)), 0.35, 1.35),
					"max": bool(v.get("max", false)),
				}


func _save_hosted_states() -> void:
	var path := _hosted_layout_path()
	if path.is_empty():
		return
	var out: Dictionary = {}
	for k in _hosted_states.keys():
		var st: Dictionary = _hosted_states[k]
		var p: Vector2 = st.get("pos", Vector2.ZERO)
		out[k] = {
			"pos_x": roundf(p.x),
			"pos_y": roundf(p.y),
			"scale": snappedf(float(st.get("scale", 1.0)), 0.01),
			"max": bool(st.get("max", false)),
		}
	var fa := FileAccess.open(path, FileAccess.WRITE)
	if fa != null:
		fa.store_string(JSON.stringify(out, "\t"))
		fa.close()


func cell_at_viewport_position(viewport_pos: Vector2) -> Vector2i:
	var local := make_canvas_position_local(viewport_pos)
	if _is_hosted_wrapping_active():
		for i in range(_windows.size() - 1, -1, -1):
			var w: Dictionary = _windows[i]
			var xf := _transform_for_window(w)
			var tr_clip := _transform_pixel_rect(_pixel_rect(w["clip"]), xf)
			if tr_clip.has_point(local):
				var sc := maxf(0.01, float(xf.get("scale", 1.0)))
				var org: Vector2 = xf.get("origin", Vector2.ZERO)
				var unshifted := (local - org) / sc
				var c := Vector2i(floori(unshifted.x / cell_w), floori(unshifted.y / cell_h))
				return c if Rect2i(0, 0, cols, rows).has_point(c) else Vector2i(-1, -1)
		if modal_rect.has_area():
			return Vector2i(-1, -1)
	var cell := Vector2i(floori(local.x / cell_w), floori(local.y / cell_h))
	return cell if Rect2i(0, 0, cols, rows).has_point(cell) else Vector2i(-1, -1)


func is_terrain_cell(cell: Vector2i) -> bool:
	if not Rect2i(0, 0, cols, rows).has_point(cell):
		return false
	var off := (cell.y * cols + cell.x) * CELL_STRIDE + 13
	return off < cells.size() and (cells.decode_u8(off) & FLAG_TERRAIN) != 0


func modal_contains(cell: Vector2i) -> bool:
	if modal_rect.has_point(cell):
		return true
	for region: Rect2i in _modal_input_regions:
		if region.has_point(cell):
			return true
	return false


func _pixel_rect(grid: Rect2i) -> Rect2:
	var cell := Vector2i(cell_w, cell_h)
	return Rect2(Vector2(grid.position * cell), Vector2(grid.size * cell))


static func _subtract_rect(pieces: Array[Rect2], cover: Rect2) -> Array[Rect2]:
	var visible_pieces: Array[Rect2] = []
	for piece: Rect2 in pieces:
		var cut := piece.intersection(cover)
		if not cut.has_area():
			visible_pieces.append(piece)
			continue
		if cut.position.y > piece.position.y:
			visible_pieces.append(Rect2(piece.position, Vector2(piece.size.x, cut.position.y - piece.position.y)))
		if cut.end.y < piece.end.y:
			visible_pieces.append(Rect2(piece.position.x, cut.end.y, piece.size.x, piece.end.y - cut.end.y))
		if cut.position.x > piece.position.x:
			visible_pieces.append(Rect2(piece.position.x, cut.position.y, cut.position.x - piece.position.x, cut.size.y))
		if cut.end.x < piece.end.x:
			visible_pieces.append(Rect2(cut.end.x, cut.position.y, piece.end.x - cut.end.x, cut.size.y))
	return visible_pieces


func _draw_window_layers() -> void:
	var covers: Array[Rect2] = []
	for i in range(_windows.size() - 1, -1, -1):
		var window: Dictionary = _windows[i]
		var xf := _transform_for_window(window)
		var rect := _transform_pixel_rect(_pixel_rect(window["rect"]), xf)
		var clip := _transform_pixel_rect(_pixel_rect(window["clip"]), xf).intersection(rect)
		if not clip.has_area():
			continue
		if window["border"] and not _is_hosted_wrapping_active():
			var edges: Array[Rect2] = [
				Rect2(rect.position, Vector2(rect.size.x, 1)),
				Rect2(rect.position.x, rect.end.y - 1, rect.size.x, 1),
				Rect2(rect.position, Vector2(1, rect.size.y)),
				Rect2(rect.end.x - 1, rect.position.y, 1, rect.size.y),
			]
			for cover: Rect2 in covers:
				edges = _subtract_rect(edges, cover)
			for edge: Rect2 in edges:
				var visible_edge := edge.intersection(clip)
				if visible_edge.has_area():
					draw_rect(visible_edge, Color("#677389") if creator_dialog_only else Color(0.82, 0.82, 0.82))
		covers.append(clip)
	if modal_rect.has_area() and not creator_dialog_only:
		var shade: Array[Rect2] = [Rect2(Vector2.ZERO, size)]
		var modal_xf: Dictionary = _group_transforms.get(modal_owner, {"origin": Vector2.ZERO, "scale": 1.0}) if _is_hosted_wrapping_active() else {"origin": Vector2.ZERO, "scale": 1.0}
		shade = _subtract_rect(shade, _transform_pixel_rect(_pixel_rect(modal_rect), modal_xf))
		for region: Rect2i in _modal_regions:
			shade = _subtract_rect(shade, _transform_pixel_rect(_pixel_rect(region), modal_xf))
		for ce: Dictionary in _chrome_entries:
			shade = _subtract_rect(shade, ce["titlebar_rect"])
			shade = _subtract_rect(shade, ce["body_rect"])
		var shade_col := Color(0.0, 0.0, 0.0, 0.28) if _is_hosted_wrapping_active() else VUI.MODAL_SHADE
		for piece: Rect2 in shade:
			draw_rect(piece, shade_col)


func _draw_hosted_chrome() -> void:
	if _chrome_entries.is_empty():
		return
	var pri := VUI.accent_primary()
	var sec := VUI.accent_secondary()
	var title_font := VUI.interface_font_medium()
	var btn_font := VUI.interface_font()
	var top_idx := _chrome_entries.size() - 1
	for i in range(_chrome_entries.size()):
		var ce: Dictionary = _chrome_entries[i]
		var focused := (i == top_idx)
		var rid := int(ce["root_id"])
		var body_r: Rect2 = ce["body_rect"]
		var tb_r: Rect2 = ce["titlebar_rect"]
		var max_r: Rect2 = ce["max_rect"]
		var reset_r: Rect2 = ce["reset_rect"]
		var close_r: Rect2 = ce["close_rect"]
		var resize_r: Rect2 = ce["resize_rect"]
		var compact_bar := bool(ce["compact_bar"])
		var is_max := bool(ce["maximized"])
		var border_col := pri if focused else sec
		var title_bg := VUI.title_focused_bg() if focused else VUI.title_unfocused_bg()
		var btn_bg := Color(sec.r * 0.16, sec.g * 0.16, sec.b * 0.19, 1.0)
		var btn_bd := Color(sec.r * 0.78, sec.g * 0.78, sec.b * 0.82, 1.0)
		var btn_hov := VUI.button_hover_bg()

		# Outer sharp CCB border around window body
		draw_rect(body_r, border_col, false, 1.0)

		# Titlebar background & border
		draw_rect(tb_r, title_bg)
		draw_rect(tb_r, border_col, false, 1.0)
		if not compact_bar:
			draw_line(Vector2(tb_r.position.x, tb_r.end.y), Vector2(tb_r.end.x, tb_r.end.y), border_col, 1.0)

		# Title text (Sarasa Fixed SC Medium)
		var right_limit := tb_r.end.x - 6.0
		if close_r.has_area():
			right_limit = close_r.position.x - 6.0
		if max_r.has_area():
			right_limit = max_r.position.x - 6.0
		if reset_r.has_area():
			right_limit = reset_r.position.x - 6.0
		var max_title_w := maxf(24.0, right_limit - (tb_r.position.x + 8.0))
		var title_txt := "▪ " + str(ce["title"])
		var baseline_y := tb_r.position.y + (CHROME_TITLE_H + title_font.get_ascent(VUI.FONT_SIZE_TITLE) - title_font.get_descent(VUI.FONT_SIZE_TITLE)) * 0.5
		VUI.draw_text_crisp(self, title_font, Vector2(tb_r.position.x + 7.0, baseline_y), title_txt,
			HORIZONTAL_ALIGNMENT_LEFT, max_title_w, VUI.FONT_SIZE_TITLE, pri if focused else COL_TEXT)

		# [回中] reset button
		if reset_r.has_area():
			var hov_r := (_hover_btn_kind == "reset" and _hover_btn_root == rid)
			draw_rect(reset_r, btn_hov if hov_r else btn_bg)
			draw_rect(reset_r, pri if hov_r else btn_bd, false, 1.0)
			var rb_y := reset_r.position.y + (reset_r.size.y + btn_font.get_ascent(VUI.FONT_SIZE_TINY) - btn_font.get_descent(VUI.FONT_SIZE_TINY)) * 0.5
			VUI.draw_text_crisp(self, btn_font, Vector2(reset_r.position.x, rb_y), "回中",
				HORIZONTAL_ALIGNMENT_CENTER, reset_r.size.x, VUI.FONT_SIZE_TINY, pri if hov_r else COL_TEXT)

		# [满]/[窗] toggle button
		if max_r.has_area():
			var hov_m := (_hover_btn_kind == "max" and _hover_btn_root == rid)
			draw_rect(max_r, btn_hov if hov_m else btn_bg)
			draw_rect(max_r, pri if hov_m else btn_bd, false, 1.0)
			var mb_y := max_r.position.y + (max_r.size.y + btn_font.get_ascent(VUI.FONT_SIZE_TINY) - btn_font.get_descent(VUI.FONT_SIZE_TINY)) * 0.5
			VUI.draw_text_crisp(self, btn_font, Vector2(max_r.position.x, mb_y), "窗" if is_max else "满",
				HORIZONTAL_ALIGNMENT_CENTER, max_r.size.x, VUI.FONT_SIZE_TINY, pri if hov_m else COL_TEXT)

		# [X] close button
		if close_r.has_area():
			var hov_c := (_hover_btn_kind == "close" and _hover_btn_root == rid)
			draw_rect(close_r, COL_CLOSE_HOVER if hov_c else btn_bg)
			draw_rect(close_r, Color(0.95, 0.35, 0.35, 1.0) if hov_c else btn_bd, false, 1.0)
			var cb_y := close_r.position.y + (close_r.size.y + btn_font.get_ascent(VUI.FONT_SIZE_TINY) - btn_font.get_descent(VUI.FONT_SIZE_TINY)) * 0.5
			VUI.draw_text_crisp(self, btn_font, Vector2(close_r.position.x, cb_y), "X",
				HORIZONTAL_ALIGNMENT_CENTER, close_r.size.x, VUI.FONT_SIZE_TINY, Color.WHITE if hov_c else COL_TEXT)

		# Bottom-right resize grip notch
		if resize_r.has_area():
			var gc := pri if (_hover_btn_kind == "resize" and _hover_btn_root == rid) else sec
			var br := body_r.end - Vector2(2.0, 2.0)
			draw_line(br - Vector2(9.0, 0.0), br - Vector2(0.0, 9.0), gc, 1.0)
			draw_line(br - Vector2(5.0, 0.0), br - Vector2(0.0, 5.0), gc, 1.0)


static func _unpack_color(rgba: int) -> Color:
	var r := float(rgba & 0xFF) / 255.0
	var g := float((rgba >> 8) & 0xFF) / 255.0
	var b := float((rgba >> 16) & 0xFF) / 255.0
	var a := float((rgba >> 24) & 0xFF) / 255.0
	return Color(r, g, b, a)


func _draw_box_glyph(cp: int, px: float, py: float, col: Color) -> bool:
	var cw := float(cell_w)
	var ch := float(cell_h)
	var mx := floorf(px + cw * 0.5)
	var my := floorf(py + ch * 0.5)
	match cp:
		0x2500: # ─
			draw_rect(Rect2(px, my, cw, 1.0), col)
			return true
		0x2502: # │
			draw_rect(Rect2(mx, py, 1.0, ch), col)
			return true
		0x250C: # ┌
			draw_rect(Rect2(mx, my, cw - (mx - px), 1.0), col)
			draw_rect(Rect2(mx, my, 1.0, ch - (my - py)), col)
			return true
		0x2510: # ┐
			draw_rect(Rect2(px, my, (mx - px) + 1.0, 1.0), col)
			draw_rect(Rect2(mx, my, 1.0, ch - (my - py)), col)
			return true
		0x2514: # └
			draw_rect(Rect2(mx, py, 1.0, (my - py) + 1.0), col)
			draw_rect(Rect2(mx, my, cw - (mx - px), 1.0), col)
			return true
		0x2518: # ┘
			draw_rect(Rect2(mx, py, 1.0, (my - py) + 1.0), col)
			draw_rect(Rect2(px, my, (mx - px) + 1.0, 1.0), col)
			return true
		0x251C: # ├
			draw_rect(Rect2(mx, py, 1.0, ch), col)
			draw_rect(Rect2(mx, my, cw - (mx - px), 1.0), col)
			return true
		0x2524: # ┤
			draw_rect(Rect2(mx, py, 1.0, ch), col)
			draw_rect(Rect2(px, my, (mx - px) + 1.0, 1.0), col)
			return true
		0x252C: # ┬
			draw_rect(Rect2(px, my, cw, 1.0), col)
			draw_rect(Rect2(mx, my, 1.0, ch - (my - py)), col)
			return true
		0x2534: # ┴
			draw_rect(Rect2(px, my, cw, 1.0), col)
			draw_rect(Rect2(mx, py, 1.0, (my - py) + 1.0), col)
			return true
		0x253C: # ┼
			draw_rect(Rect2(px, my, cw, 1.0), col)
			draw_rect(Rect2(mx, py, 1.0, ch), col)
			return true
		_:
			return false


func _draw() -> void:
	var expected := cols * rows * CELL_STRIDE
	if cols <= 0 or rows <= 0 or cells.size() < expected or ui_font == null:
		return
	var grid := Rect2i(0, 0, cols, rows)
	last_draw_string_calls = 0
	if creator_dialog_only:
		for w: Dictionary in _windows:
			var region := grid.intersection(w.clip)
			if region.has_area():
				_draw_cells(region, false)
		_draw_window_layers()
	elif _is_hosted_wrapping_active():
		# Backdrop dimmer behind modals (keeps live GPU map visible behind floating windows!)
		# Never draw an unscaled duplicate copy of hosted windows when has_terrain == false!
		_draw_window_layers()
		# Drop shadows for floating windows
		for ce: Dictionary in _chrome_entries:
			var body_r: Rect2 = ce["body_rect"]
			var tb_r: Rect2 = ce["titlebar_rect"]
			if not bool(ce["compact_bar"]):
				var full_frame := Rect2(tb_r.position, Vector2(body_r.size.x, body_r.end.y - tb_r.position.y))
				draw_rect(Rect2(full_frame.position + Vector2(4.0, 4.0), full_frame.size), Color(0.0, 0.0, 0.0, 0.45))
		# Draw each hosted window cleanly at its dragged position & scale
		for w: Dictionary in _windows:
			var region := grid.intersection(w.clip)
			if not region.has_area():
				continue
			var xf := _transform_for_window(w)
			var org: Vector2 = xf.get("origin", Vector2.ZERO)
			var sc := float(xf.get("scale", 1.0))
			if org != Vector2.ZERO or absf(sc - 1.0) > 0.001:
				draw_set_transform(org, 0.0, Vector2(sc, sc))
			_draw_cells(region, false)
			if org != Vector2.ZERO or absf(sc - 1.0) > 0.001:
				draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		# Crisp CCB free-window titlebars, borders, [满/窗], [回中], [X], resize grip
		_draw_hosted_chrome()
	else:
		_draw_cells(grid, true)
		_draw_window_layers()
	_draw_preedit()


func _draw_cells(region: Rect2i, allow_suppress: bool) -> void:
	var cw := float(cell_w)
	var ch := float(cell_h)
	var screen := get_screen_transform()
	var sx := maxf(screen.x.x, 0.001)
	var sy := maxf(screen.y.y, 0.001)
	var glyph_x := PackedFloat32Array()
	glyph_x.resize(cols)
	for x in range(region.position.x, region.end.x):
		glyph_x[x] = (roundf(float(x) * cw * sx + screen.origin.x) - screen.origin.x) / sx

	var use_suppress := allow_suppress and cutout_enabled and has_terrain and suppress_outside_rect.has_area() and (suppress_legacy_sidebar or not modal_rect.has_area())

	# Pass 1: Batched horizontal background runs
	for y in range(region.position.y, region.end.y):
		var py := float(y) * ch
		var row_base := y * cols * CELL_STRIDE
		var run_start := -1
		var run_bg := 0
		for x in range(region.position.x, region.end.x):
			var off := row_base + x * CELL_STRIDE
			var flags := cells.decode_u8(off + 13)
			if (cutout_enabled and (flags & FLAG_TERRAIN) != 0) or (use_suppress and not suppress_outside_rect.has_point(Vector2i(x, y))):
				if run_start >= 0:
					draw_rect(Rect2(float(run_start) * cw, py, float(x - run_start) * cw, ch), _cell_background(run_bg))
					run_start = -1
				continue
			var bg := cells.decode_u32(off + 8)
			if run_start < 0:
				run_start = x
				run_bg = bg
			elif bg != run_bg:
				draw_rect(Rect2(float(run_start) * cw, py, float(x - run_start) * cw, ch), _cell_background(run_bg))
				run_start = x
				run_bg = bg
		if run_start >= 0:
			draw_rect(Rect2(float(run_start) * cw, py, float(region.end.x - run_start) * cw, ch), _cell_background(run_bg))

	# Pass 2: Batched horizontal text runs + horizontal box-line coalescing
	var ds_calls := 0
	var cjk_font := _cjk_batch_font if _cjk_batch_font != null else ui_font
	for y in range(region.position.y, region.end.y):
		var py := float(y) * ch
		var screen_y := (py + font_baseline) * sy + screen.origin.y
		var baseline_y := (roundf(screen_y) - screen.origin.y) / sy
		var row_base := y * cols * CELL_STRIDE
		var run_text := ""
		var run_x := -1
		var run_next_x := -1
		var run_fg := 0
		var run_kind := 0
		var hline_start := -1
		var hline_fg := 0

		for x in range(region.position.x, region.end.x):
			var off := row_base + x * CELL_STRIDE
			var flags := cells.decode_u8(off + 13)
			if (flags & FLAG_CONT) != 0:
				continue
			if (cutout_enabled and (flags & FLAG_TERRAIN) != 0) or (use_suppress and not suppress_outside_rect.has_point(Vector2i(x, y))):
				if run_x >= 0:
					draw_string(cjk_font if run_kind == 2 else ui_font, Vector2(glyph_x[run_x], baseline_y), run_text.strip_edges(false, true), HORIZONTAL_ALIGNMENT_LEFT, -1.0, text_size, _get_cached_color(run_fg))
					ds_calls += 1
					run_x = -1
					run_text = ""
				if hline_start >= 0:
					draw_rect(Rect2(float(hline_start) * cw, floorf(py + ch * 0.5), float(x - hline_start) * cw, 1.0), _get_cached_color(hline_fg))
					hline_start = -1
				continue

			var cp := cells.decode_u32(off)
			if cp <= 32:
				if hline_start >= 0:
					draw_rect(Rect2(float(hline_start) * cw, floorf(py + ch * 0.5), float(x - hline_start) * cw, 1.0), _get_cached_color(hline_fg))
					hline_start = -1
				if cp == 32 and run_x >= 0 and run_kind == 1 and x == run_next_x and run_text.length() < _ascii_max_run:
					run_text += " "
					run_next_x = x + 1
				elif run_x >= 0:
					draw_string(cjk_font if run_kind == 2 else ui_font, Vector2(glyph_x[run_x], baseline_y), run_text.strip_edges(false, true), HORIZONTAL_ALIGNMENT_LEFT, -1.0, text_size, _get_cached_color(run_fg))
					ds_calls += 1
					run_x = -1
					run_text = ""
				continue

			var fg_rgba := cells.decode_u32(off + 4)

			if cp == 0x2500:
				if run_x >= 0:
					draw_string(cjk_font if run_kind == 2 else ui_font, Vector2(glyph_x[run_x], baseline_y), run_text.strip_edges(false, true), HORIZONTAL_ALIGNMENT_LEFT, -1.0, text_size, _get_cached_color(run_fg))
					ds_calls += 1
					run_x = -1
					run_text = ""
				if hline_start < 0:
					hline_start = x
					hline_fg = fg_rgba
				elif fg_rgba != hline_fg:
					draw_rect(Rect2(float(hline_start) * cw, floorf(py + ch * 0.5), float(x - hline_start) * cw, 1.0), _get_cached_color(hline_fg))
					hline_start = x
					hline_fg = fg_rgba
				continue
			if hline_start >= 0:
				draw_rect(Rect2(float(hline_start) * cw, floorf(py + ch * 0.5), float(x - hline_start) * cw, 1.0), _get_cached_color(hline_fg))
				hline_start = -1

			if cp >= 0x2502 and cp <= 0x253C:
				if run_x >= 0:
					draw_string(cjk_font if run_kind == 2 else ui_font, Vector2(glyph_x[run_x], baseline_y), run_text.strip_edges(false, true), HORIZONTAL_ALIGNMENT_LEFT, -1.0, text_size, _get_cached_color(run_fg))
					ds_calls += 1
					run_x = -1
					run_text = ""
				if _draw_box_glyph(cp, float(x) * cw, py, _get_cached_color(fg_rgba)):
					continue

			var cwidth := cells.decode_u8(off + 12)
			var is_batch_ascii := _ascii_batch_ok and cwidth == 1 and cp >= 33 and cp <= 126
			var is_batch_cjk := _cjk_batch_ok and cwidth == 2 and cp >= 0x4E00 and cp <= 0x9FFF
			if is_batch_ascii or is_batch_cjk:
				var kind := 1 if is_batch_ascii else 2
				var step := 1 if is_batch_ascii else 2
				var max_len := _ascii_max_run if is_batch_ascii else _cjk_max_run
				if run_x >= 0 and run_kind == kind and run_fg == fg_rgba and x == run_next_x and run_text.length() < max_len:
					run_text += _get_cached_glyph(cp)
					run_next_x = x + step
				else:
					if run_x >= 0:
						draw_string(cjk_font if run_kind == 2 else ui_font, Vector2(glyph_x[run_x], baseline_y), run_text.strip_edges(false, true), HORIZONTAL_ALIGNMENT_LEFT, -1.0, text_size, _get_cached_color(run_fg))
						ds_calls += 1
					run_x = x
					run_next_x = x + step
					run_fg = fg_rgba
					run_kind = kind
					run_text = _get_cached_glyph(cp)
			else:
				if run_x >= 0:
					draw_string(cjk_font if run_kind == 2 else ui_font, Vector2(glyph_x[run_x], baseline_y), run_text.strip_edges(false, true), HORIZONTAL_ALIGNMENT_LEFT, -1.0, text_size, _get_cached_color(run_fg))
					ds_calls += 1
					run_x = -1
					run_text = ""
				draw_string(ui_font, Vector2(glyph_x[x], baseline_y), _get_cached_glyph(cp), HORIZONTAL_ALIGNMENT_LEFT, -1.0, text_size, _get_cached_color(fg_rgba))
				ds_calls += 1

		if run_x >= 0:
			draw_string(cjk_font if run_kind == 2 else ui_font, Vector2(glyph_x[run_x], baseline_y), run_text.strip_edges(false, true), HORIZONTAL_ALIGNMENT_LEFT, -1.0, text_size, _get_cached_color(run_fg))
			ds_calls += 1
		if hline_start >= 0:
			draw_rect(Rect2(float(hline_start) * cw, floorf(py + ch * 0.5), float(region.end.x - hline_start) * cw, 1.0), _get_cached_color(hline_fg))
	last_draw_string_calls += ds_calls


func _draw_preedit() -> void:
	if not ime_preedit.is_empty() and (not modal_rect.has_area() or modal_contains(cursor)):
		var cw := float(cell_w)
		var ch := float(cell_h)
		var cx := clampi(cursor.x, 0, maxi(0, cols - 1))
		var cy := clampi(cursor.y, 0, maxi(0, rows - 1))
		var xf := get_active_window_transform()
		var sc := float(xf.get("scale", 1.0))
		var org: Vector2 = xf.get("origin", Vector2.ZERO)
		var px := org.x + float(cx) * cw * sc
		var py := org.y + float(cy) * ch * sc
		var text_sz := ui_font.get_string_size(ime_preedit, HORIZONTAL_ALIGNMENT_LEFT, -1.0, text_size)
		var pill_w := maxf(cw * 2.0, text_sz.x + 10.0)
		var pill_h := ch + 4.0
		if px + pill_w > size.x - 4.0:
			px = maxf(4.0, size.x - pill_w - 4.0)
		var pill := Rect2(px, maxf(0.0, py - 2.0), pill_w, pill_h)
		draw_rect(pill, Color(0.08, 0.14, 0.24, 0.96))
		draw_rect(pill, Color(0.45, 0.82, 1.0, 0.95), false, 1.2)
		var baseline := VUI.snap_text_position(self, pill.position + Vector2(5.0, font_baseline + 1.0))
		draw_string(ui_font, baseline, ime_preedit, HORIZONTAL_ALIGNMENT_LEFT, -1.0, text_size, Color(0.96, 0.98, 1.0))
