extends Control

# Authentic CCB-style draggable, resizable, collapsible, lockable floating desktop window.
# Supports 10px magnetic snapping to viewport edges & sibling windows (hold Alt to disable snap).

signal focused(win: Control)
signal closed(win: Control)
signal geometry_changed(win: Control)

const VUI = preload("res://scripts/ccb_vanilla_theme.gd")

const TITLE_H := 23.0
const RESIZE_MARGIN := 6.0
const SNAP_DIST := 10.0

const COL_BG := Color(0.015, 0.018, 0.025, 0.96)
const COL_TITLE_BG := Color(0.055, 0.065, 0.085, 1.0)
const COL_TITLE_FOCUSED := Color(0.055, 0.145, 0.185, 1.0)
const COL_BORDER := Color(0.41, 0.43, 0.48, 1.0)
const COL_BORDER_FOCUSED := Color(0.28, 0.85, 0.94, 1.0)
const COL_TEXT := Color(0.88, 0.90, 0.92, 1.0)
const COL_CYAN := Color(0.31, 0.90, 0.98, 1.0)
const COL_DIM := Color(0.55, 0.58, 0.62, 1.0)
const COL_YELLOW := Color(0.98, 0.86, 0.25, 1.0)

var win_id := ""
var win_title := ""
var min_win_size := Vector2(96.0, 72.0)
var max_win_size := Vector2(1260.0, 880.0)
var base_body_size := Vector2(240.0, 200.0)
var proportional_scale := true
var content_scale := 1.0
var is_focused := false
var is_collapsed := false
var is_locked := false
var closable := true
var resizable := true
var _expanded_height := 240.0

var _ui_font: Font
var _title_bar: Control
var _title_lbl: Label
var _sub_lbl: Label
var _collapse_btn: Button
var _lock_btn: Button
var _close_btn: Button
var _body_clip: Control
var _body_host: MarginContainer

var _dragging := false
var _drag_offset := Vector2.ZERO
var _resize_edge := Vector2i.ZERO # x: -1 left / 1 right, y: -1 top / 1 bottom
var _resize_start_mouse := Vector2.ZERO
var _resize_start_rect := Rect2()


func setup(p_id: String, p_title: String, p_font: Font, p_init_rect: Rect2,
		p_min_size := Vector2(104.0, 76.0), p_closable := true, p_resizable := true, p_proportional := true) -> void:
	win_id = p_id
	win_title = p_title
	_ui_font = p_font
	proportional_scale = p_proportional
	base_body_size = Vector2(maxf(80.0, p_init_rect.size.x - 4.0), maxf(56.0, p_init_rect.size.y - TITLE_H - 4.0))
	if proportional_scale:
		# Allow shrinking smoothly down to ~38% of base size while scaling internal content proportionally!
		min_win_size = Vector2(
			clampf(p_init_rect.size.x * 0.38, 88.0, maxf(88.0, p_min_size.x)),
			clampf(p_init_rect.size.y * 0.38, 68.0, maxf(68.0, p_min_size.y))
		).round()
	else:
		min_win_size = Vector2(maxf(84.0, p_min_size.x), maxf(68.0, p_min_size.y))
	closable = p_closable
	resizable = p_resizable
	position = p_init_rect.position
	size = Vector2(maxf(p_init_rect.size.x, min_win_size.x), maxf(p_init_rect.size.y, min_win_size.y))
	_expanded_height = size.y
	clip_contents = true
	mouse_filter = Control.MOUSE_FILTER_STOP
	_build_chrome()
	if not resized.is_connected(_update_body_scale):
		resized.connect(_update_body_scale)
	_update_body_scale()


func _build_chrome() -> void:
	# Header bar
	_title_bar = Control.new()
	_title_bar.position = Vector2(1.0, 1.0)
	_title_bar.size = Vector2(maxf(40.0, size.x - 2.0), TITLE_H)
	_title_bar.anchor_left = 0.0
	_title_bar.anchor_right = 1.0
	_title_bar.offset_left = 1.0
	_title_bar.offset_right = -1.0
	_title_bar.offset_top = 1.0
	_title_bar.offset_bottom = 1.0 + TITLE_H
	_title_bar.mouse_filter = Control.MOUSE_FILTER_PASS
	add_child(_title_bar)

	var hbox := HBoxContainer.new()
	hbox.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	hbox.offset_left = 6.0
	hbox.offset_right = -4.0
	hbox.add_theme_constant_override("separation", 4)
	hbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_title_bar.add_child(hbox)

	_title_lbl = Label.new()
	_title_lbl.text = win_title
	_title_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_title_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_title_lbl.clip_text = true
	_title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_title_lbl.add_theme_font_override("font", VUI.interface_font_medium())
	_title_lbl.add_theme_font_size_override("font_size", VUI.FONT_SIZE_TITLE)
	_title_lbl.add_theme_color_override("font_color", VUI.accent_primary() if is_focused else COL_TEXT)
	hbox.add_child(_title_lbl)

	_sub_lbl = Label.new()
	_sub_lbl.text = ""
	_sub_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_sub_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_sub_lbl.add_theme_font_override("font", VUI.interface_font())
	_sub_lbl.add_theme_font_size_override("font_size", VUI.FONT_SIZE_COMPACT)
	_sub_lbl.add_theme_color_override("font_color", COL_DIM)
	hbox.add_child(_sub_lbl)

	_collapse_btn = _make_chrome_btn("-")
	_collapse_btn.tooltip_text = "折叠/展开"
	_collapse_btn.pressed.connect(toggle_collapsed)
	hbox.add_child(_collapse_btn)

	_lock_btn = _make_chrome_btn("L")
	_lock_btn.tooltip_text = "锁定/解锁窗口位置"
	_lock_btn.pressed.connect(toggle_locked)
	hbox.add_child(_lock_btn)

	if closable:
		_close_btn = _make_chrome_btn("X")
		_close_btn.tooltip_text = "关闭窗口"
		_close_btn.pressed.connect(func():
			visible = false
			closed.emit(self))
		hbox.add_child(_close_btn)

	# Body clip + scalable host container below title bar
	_body_clip = Control.new()
	_body_clip.clip_contents = true
	_body_clip.mouse_filter = Control.MOUSE_FILTER_PASS
	add_child(_body_clip)

	_body_host = MarginContainer.new()
	_body_host.position = Vector2.ZERO
	_body_host.add_theme_constant_override("margin_left", 4)
	_body_host.add_theme_constant_override("margin_right", 4)
	_body_host.add_theme_constant_override("margin_top", 4)
	_body_host.add_theme_constant_override("margin_bottom", 4)
	_body_host.mouse_filter = Control.MOUSE_FILTER_PASS
	_body_clip.add_child(_body_host)
	_update_body_scale()
	queue_redraw()


func _update_body_scale() -> void:
	if _body_clip == null or _body_host == null:
		return
	_body_clip.visible = not is_collapsed
	if is_collapsed:
		return
	var avail := Vector2(maxf(24.0, size.x - 4.0), maxf(20.0, size.y - TITLE_H - 4.0))
	_body_clip.position = Vector2(2.0, TITLE_H + 2.0)
	_body_clip.size = avail
	if not proportional_scale or base_body_size.x <= 1.0 or base_body_size.y <= 1.0:
		content_scale = 1.0
		_body_host.scale = Vector2.ONE
		_body_host.position = Vector2.ZERO
		_body_host.size = avail
		return
	var sx := avail.x / base_body_size.x
	var sy := avail.y / base_body_size.y
	content_scale = clampf(minf(sx, sy), 0.35, 2.2)
	_body_host.scale = Vector2(content_scale, content_scale)
	_body_host.position = Vector2.ZERO
	_body_host.size = (avail / content_scale).round()


func _make_chrome_btn(txt: String) -> Button:
	var btn := Button.new()
	btn.text = txt
	btn.focus_mode = Control.FOCUS_NONE
	btn.custom_minimum_size = Vector2(18.0, 17.0)
	if _ui_font != null:
		btn.add_theme_font_override("font", _ui_font)
	btn.add_theme_font_size_override("font_size", 10)
	var sb_n := StyleBoxFlat.new()
	sb_n.bg_color = Color(0.08, 0.09, 0.11, 1.0)
	sb_n.border_color = Color(0.32, 0.34, 0.38, 1.0)
	sb_n.set_border_width_all(1)
	sb_n.set_content_margin_all(1)
	var sb_h := sb_n.duplicate()
	sb_h.bg_color = Color(0.14, 0.24, 0.28, 1.0)
	sb_h.border_color = COL_BORDER_FOCUSED
	btn.add_theme_stylebox_override("normal", sb_n)
	btn.add_theme_stylebox_override("hover", sb_h)
	btn.add_theme_stylebox_override("pressed", sb_h)
	btn.add_theme_color_override("font_color", COL_TEXT)
	return btn


func get_body_host() -> MarginContainer:
	return _body_host


func set_title_text(t: String, sub := "") -> void:
	win_title = t
	if _title_lbl != null:
		_title_lbl.text = t
	if _sub_lbl != null:
		_sub_lbl.text = sub


func set_focused_state(val: bool) -> void:
	if is_focused == val:
		return
	is_focused = val
	if _title_lbl != null:
		_title_lbl.add_theme_color_override("font_color", VUI.accent_primary() if is_focused else COL_TEXT)
	queue_redraw()


func apply_theme_colors() -> void:
	var pri := VUI.accent_primary()
	var sec := VUI.accent_secondary()
	if _title_lbl != null:
		_title_lbl.add_theme_color_override("font_color", pri if is_focused else COL_TEXT)
	for btn: Button in [_collapse_btn, _lock_btn, _close_btn]:
		if btn == null:
			continue
		var sb_n := StyleBoxFlat.new()
		sb_n.bg_color = Color(sec.r * 0.16, sec.g * 0.16, sec.b * 0.19, 1.0)
		sb_n.border_color = Color(sec.r * 0.78, sec.g * 0.78, sec.b * 0.82, 1.0)
		sb_n.set_border_width_all(1)
		sb_n.set_content_margin_all(1)
		var sb_h := sb_n.duplicate() as StyleBoxFlat
		sb_h.bg_color = VUI.button_hover_bg()
		sb_h.border_color = pri
		btn.add_theme_stylebox_override("normal", sb_n)
		btn.add_theme_stylebox_override("hover", sb_h)
		btn.add_theme_stylebox_override("pressed", sb_h)
	queue_redraw()


func toggle_collapsed() -> void:
	set_collapsed(not is_collapsed)


func set_collapsed(val: bool) -> void:
	if is_collapsed == val:
		return
	is_collapsed = val
	if is_collapsed:
		_expanded_height = maxf(size.y, min_win_size.y)
		if _body_clip != null:
			_body_clip.visible = false
		size = Vector2(size.x, TITLE_H + 2.0)
		if _collapse_btn != null:
			_collapse_btn.text = "+"
	else:
		if _body_clip != null:
			_body_clip.visible = true
		size = Vector2(size.x, maxf(_expanded_height, min_win_size.y))
		if _collapse_btn != null:
			_collapse_btn.text = "-"
	_update_body_scale()
	_clamp_to_parent()
	queue_redraw()
	geometry_changed.emit(self)


func toggle_locked() -> void:
	set_locked(not is_locked)


func set_locked(val: bool) -> void:
	is_locked = val
	if _lock_btn != null:
		_lock_btn.add_theme_color_override("font_color", COL_YELLOW if is_locked else COL_TEXT)
	queue_redraw()
	geometry_changed.emit(self)


func serialize_state() -> Dictionary:
	return {
		"x": roundf(position.x),
		"y": roundf(position.y),
		"w": roundf(size.x),
		"h": roundf(_expanded_height if is_collapsed else size.y),
		"open": visible,
		"collapsed": is_collapsed,
		"locked": is_locked,
	}


func apply_state(d: Dictionary) -> void:
	if d.is_empty():
		return
	var w := clampf(float(d.get("w", size.x)), min_win_size.x, max_win_size.x)
	var h := clampf(float(d.get("h", _expanded_height)), min_win_size.y, max_win_size.y)
	_expanded_height = h
	position = Vector2(float(d.get("x", position.x)), float(d.get("y", position.y)))
	size = Vector2(w, h)
	set_locked(bool(d.get("locked", false)))
	set_collapsed(bool(d.get("collapsed", false)))
	visible = bool(d.get("open", visible))
	_update_body_scale()
	_clamp_to_parent()
	queue_redraw()


func _draw() -> void:
	var pri := VUI.accent_primary()
	var sec := VUI.accent_secondary()
	var r := Rect2(Vector2.ZERO, size)
	draw_rect(r, COL_BG, true)
	# Title bar fill
	var tr := Rect2(1.0, 1.0, maxf(0.0, size.x - 2.0), TITLE_H)
	draw_rect(tr, VUI.title_focused_bg() if is_focused else VUI.title_unfocused_bg(), true)
	# Divider under title bar
	if not is_collapsed:
		draw_line(Vector2(1.0, TITLE_H + 1.5), Vector2(size.x - 1.0, TITLE_H + 1.5),
			pri.lerp(sec, 0.45) if is_focused else Color(sec.r * 0.58, sec.g * 0.58, sec.b * 0.62, 1.0), 1.0)
	# Crisp 1px CCB border
	draw_rect(Rect2(0.5, 0.5, size.x - 1.0, size.y - 1.0),
		pri if is_focused else sec, false, 1.0)
	# Subtle bottom-right resize corner ticks
	if resizable and not is_collapsed and not is_locked:
		var c := pri if is_focused else sec
		draw_line(Vector2(size.x - 9.0, size.y - 2.0), Vector2(size.x - 2.0, size.y - 9.0), c, 1.0)
		draw_line(Vector2(size.x - 5.0, size.y - 2.0), Vector2(size.x - 2.0, size.y - 5.0), c, 1.0)


func _detect_resize_edge(local_pos: Vector2) -> Vector2i:
	if not resizable or is_collapsed or is_locked:
		return Vector2i.ZERO
	var ex := 0
	var ey := 0
	if local_pos.x <= RESIZE_MARGIN:
		ex = -1
	elif local_pos.x >= size.x - RESIZE_MARGIN:
		ex = 1
	if local_pos.y >= size.y - RESIZE_MARGIN:
		ey = 1
	elif local_pos.y <= 3.0:
		ey = -1
	# Larger corner grab at bottom-right
	if local_pos.x >= size.x - 12.0 and local_pos.y >= size.y - 12.0:
		ex = 1
		ey = 1
	return Vector2i(ex, ey)


func _update_cursor_for_edge(edge: Vector2i) -> void:
	if edge == Vector2i.ZERO:
		mouse_default_cursor_shape = Control.CURSOR_ARROW
	elif (edge.x == -1 and edge.y == -1) or (edge.x == 1 and edge.y == 1):
		mouse_default_cursor_shape = Control.CURSOR_FDIAGSIZE
	elif (edge.x == 1 and edge.y == -1) or (edge.x == -1 and edge.y == 1):
		mouse_default_cursor_shape = Control.CURSOR_BDIAGSIZE
	elif edge.x != 0:
		mouse_default_cursor_shape = Control.CURSOR_HSIZE
	else:
		mouse_default_cursor_shape = Control.CURSOR_VSIZE


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				focused.emit(self)
				var edge := _detect_resize_edge(mb.position)
				if edge != Vector2i.ZERO:
					_resize_edge = edge
					_resize_start_mouse = get_global_mouse_position()
					_resize_start_rect = Rect2(position, size)
					accept_event()
					return
				if mb.position.y <= TITLE_H + 2.0:
					if mb.double_click:
						toggle_collapsed()
						accept_event()
						return
					if not is_locked:
						_dragging = true
						_drag_offset = get_global_mouse_position() - global_position
						accept_event()
						return
			else:
				if _dragging or _resize_edge != Vector2i.ZERO:
					_dragging = false
					_resize_edge = Vector2i.ZERO
					if not is_collapsed:
						_expanded_height = size.y
					geometry_changed.emit(self)
					accept_event()
					return
	elif event is InputEventMouseMotion:
		var mm: InputEventMouseMotion = event
		if _dragging:
			var parent_ctrl := get_parent() as Control
			var p_origin := parent_ctrl.global_position if parent_ctrl != null else Vector2.ZERO
			var target_pos := get_global_mouse_position() - _drag_offset - p_origin
			if not Input.is_key_pressed(KEY_ALT):
				target_pos = _snap_position(target_pos)
			position = target_pos
			_clamp_to_parent()
			accept_event()
			return
		if _resize_edge != Vector2i.ZERO:
			var delta := get_global_mouse_position() - _resize_start_mouse
			var r := _resize_start_rect
			if _resize_edge.x == 1:
				r.size.x = clampf(r.size.x + delta.x, min_win_size.x, max_win_size.x)
			elif _resize_edge.x == -1:
				var new_w := clampf(r.size.x - delta.x, min_win_size.x, max_win_size.x)
				r.position.x += (r.size.x - new_w)
				r.size.x = new_w
			if _resize_edge.y == 1:
				r.size.y = clampf(r.size.y + delta.y, min_win_size.y, max_win_size.y)
			elif _resize_edge.y == -1:
				var new_h := clampf(r.size.y - delta.y, min_win_size.y, max_win_size.y)
				r.position.y += (r.size.y - new_h)
				r.size.y = new_h
			position = r.position
			size = r.size
			_expanded_height = size.y
			_update_body_scale()
			_clamp_to_parent()
			queue_redraw()
			accept_event()
			return
		_update_cursor_for_edge(_detect_resize_edge(mm.position))


func _snap_position(cand: Vector2) -> Vector2:
	var parent_ctrl := get_parent() as Control
	if parent_ctrl == null:
		return cand
	var pw := parent_ctrl.size.x
	var ph := parent_ctrl.size.y - 26.0 # Leave room for slim bottom taskbar
	var sx := cand.x
	var sy := cand.y
	var best_dx := SNAP_DIST + 1.0
	var best_dy := SNAP_DIST + 1.0

	# Viewport edges
	if absf(cand.x) < best_dx:
		best_dx = absf(cand.x); sx = 0.0
	if absf((cand.x + size.x) - pw) < best_dx:
		best_dx = absf((cand.x + size.x) - pw); sx = pw - size.x
	if absf(cand.y) < best_dy:
		best_dy = absf(cand.y); sy = 0.0
	if absf((cand.y + size.y) - ph) < best_dy:
		best_dy = absf((cand.y + size.y) - ph); sy = ph - size.y

	# Sibling floating windows (edge-to-edge & aligned edges!)
	for child in parent_ctrl.get_children():
		if child == self or not child.has_method("serialize_state"):
			continue
		var sib: Control = child
		if not sib.visible:
			continue
		var sr := Rect2(sib.position, sib.size)
		var x_targets := [sr.position.x, sr.end.x, sr.position.x - size.x, sr.end.x - size.x]
		for tx: float in x_targets:
			var d := absf(cand.x - tx)
			if d < best_dx:
				best_dx = d
				sx = tx
		var y_targets := [sr.position.y, sr.end.y, sr.position.y - size.y, sr.end.y - size.y]
		for ty: float in y_targets:
			var d := absf(cand.y - ty)
			if d < best_dy:
				best_dy = d
				sy = ty
	return Vector2(roundf(sx), roundf(sy))


func _clamp_to_parent() -> void:
	var parent_ctrl := get_parent() as Control
	if parent_ctrl == null:
		return
	var pw := maxf(320.0, parent_ctrl.size.x)
	var ph := maxf(240.0, parent_ctrl.size.y - 26.0)
	position.x = clampf(position.x, 0.0, maxf(0.0, pw - minf(size.x, pw)))
	position.y = clampf(position.y, 0.0, maxf(0.0, ph - TITLE_H - 4.0))
