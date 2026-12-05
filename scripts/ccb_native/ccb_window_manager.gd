extends Control

# Authentic CCB-style Modular Free-Floating Desktop & Mode B Spatial Organizer Manager.
# - Breaks CCB's monolithic sidebar into 8 independent draggable/resizable/collapsible/lockable modules:
#   [小地图] [生命] [属性] [环境] [罗盘] [日志] [装备] [地面]
# - Dynamic multi-pocket spatial container windows (with [全部] + per-pocket tabs & auto-pocket routing).
# - Direct drag-into-[+] sub-container icon support.
# - ZERO sound effects (strict user requirement).

const FloatWindow = preload("res://scripts/ccb_native/ccb_float_window.gd")
const SpatialTray = preload("res://scripts/ccb_native/ccb_spatial_tray.gd")
const Tiles = preload("res://scripts/undead_tiles.gd")

const INV_ACT_TRANSFER_POCKET := 1
const INV_ACT_DROP_GROUND     := 2
const INV_ACT_WIELD           := 3
const INV_ACT_WEAR            := 4
const INV_ACT_TAKEOFF         := 5
const INV_ACT_TRANSFER_VEH    := 6
const INV_ACT_REFRESH         := 7

const TASKBAR_H := 24.0

const COL_BG := Color(0.02, 0.02, 0.03, 0.96)
const COL_BORDER := Color(0.38, 0.40, 0.45, 1.0)
const COL_CYAN := Color(0.31, 0.90, 0.98, 1.0)
const COL_GREEN := Color(0.26, 0.90, 0.34, 1.0)
const COL_YELLOW := Color(0.98, 0.86, 0.25, 1.0)
const COL_RED := Color(0.96, 0.28, 0.28, 1.0)
const COL_TEXT := Color(0.90, 0.92, 0.95, 1.0)
const COL_DIM := Color(0.55, 0.58, 0.62, 1.0)

var desktop_enabled := false
var _ui_font: Font
var _engine: RefCounted
var _user_dir := ""

var _windows_layer: Control
var _taskbar_panel: PanelContainer
var _taskbar_btns: Dictionary = {} # win_id -> Button
var _feedback_lbl: Label
var _feedback_timer := 0.0
var _last_feedback_seq := -1

var _drag_overlay: Control
var _windows: Dictionary = {} # win_id -> FloatWindow
var _focused_win_id := ""

# 1. Minimap module
var _minimap_tex_rect: TextureRect
var _minimap_tex: ImageTexture
var _minimap_last_seq := -1

# 2. Vitals / Status module
var _status_header_lbl: Label
var _status_bars_canvas: Control
var _status_stats_lbl: Label
var _status_parts_data: Array = []
var _status_hud_data: Dictionary = {}

# 3. Attributes & Combat module
var _attrs_canvas: Control
var _attrs_hud_data: Dictionary = {}
var _attrs_wield_name := "拳头"

# 4. Environment & Time module
var _env_canvas: Control
var _env_hud_data: Dictionary = {}

# 5. Tactical Compass / Nearby Creatures module
var _compass_canvas: Control
var _compass_entries: Array = []

# 6. Message Log module
var _log_scroll: ScrollContainer
var _log_vbox: VBoxContainer
var _log_last_sig := ""

# 7. Equipment & Containers module
var _wield_drop_panel: PanelContainer
var _wield_icon_ctrl: Control
var _wield_lbl: Label
var _wield_drop_btn: Button
var _wield_item_data: Dictionary = {}
var _worn_drop_panel: PanelContainer
var _worn_list_vbox: VBoxContainer

# 8. Ground & Vehicle Cargo module
var _ground_tabs_hbox: HBoxContainer
var _ground_tray: SpatialTray
var _ground_selected_key := "gnd:0,0"

# Dynamic unified multi-pocket container windows: key = "bag:<handle>" -> { win, tray, tabs_hbox, handle, sel_pkt }
# sel_pkt == -1 means unified ALL-pockets mode; >= 0 means specific pocket index
var _bag_windows: Dictionary = {}
var _bag_cascade_idx := 0

# Latest parsed HUD/Inventory JSON snapshot
var _last_inv_gen := -1
var _inv_data: Dictionary = {}

# Persistent layout stores
var _win_layout_store: Dictionary = {}
var _bag_layout_store: Dictionary = {}
var _pending_drop: Dictionary = {} # shared with SpatialTray
var _bag_save_dirty := false
var _bag_save_timer := 0.0

# Active drag state (Mode B freeform drag across ANY open tray / sub-container icon / wield / worn slot!)
var _drag_active := false
var _drag_source_tray: SpatialTray = null
var _drag_source_kind := "" # "tray" | "wielded"
var _drag_item: Dictionary = {}
var _drag_grab_offset := Vector2.ZERO
var _drag_rot := 0
var _drag_px_size := Vector2(64.0, 48.0)
var _drag_hover_tray: SpatialTray = null
var _drag_hover_res: Dictionary = {}
var _drag_hover_zone := "" # "" | "wield" | "wear"


func setup(p_font: Font, p_user_dir: String) -> void:
	_ui_font = p_font
	_user_dir = p_user_dir
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false

	_load_layouts()

	_windows_layer = Control.new()
	_windows_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_windows_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_windows_layer)

	_build_core_windows()
	_build_taskbar()

	_drag_overlay = Control.new()
	_drag_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_drag_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_drag_overlay.draw.connect(_draw_drag_overlay)
	add_child(_drag_overlay)

	set_process(true)


func set_engine(p_engine: RefCounted) -> void:
	_engine = p_engine


func set_user_dir(p_user_dir: String) -> void:
	if p_user_dir != _user_dir and not p_user_dir.is_empty():
		_user_dir = p_user_dir
		_load_layouts()


func is_minimap_window_active() -> bool:
	if not desktop_enabled or not visible:
		return false
	var w: FloatWindow = _windows.get("minimap")
	return w != null and w.visible


func update_terminal_frame(_term_frame: Dictionary, _cw: int, _ch: int) -> void:
	# Modular HUD windows pull structured live data directly from C++ bridge_inventory.cpp!
	pass


func toggle_desktop_mode() -> bool:
	set_desktop_enabled(not desktop_enabled)
	return desktop_enabled


func set_desktop_enabled(en: bool) -> void:
	desktop_enabled = en
	visible = desktop_enabled
	if desktop_enabled:
		_refresh_from_engine(true)
		_sync_taskbar_states()
	else:
		_cancel_drag()


func open_backpack_organizer() -> void:
	if not desktop_enabled:
		desktop_enabled = true
		visible = true
	_refresh_from_engine(true)
	_show_window("equip")
	_show_window("ground")

	if _bag_windows.is_empty():
		var worn_arr: Array = _inv_data.get("worn", [])
		var fallback_item: Dictionary = {}
		var opened := false
		for raw in worn_arr:
			if not (raw is Dictionary):
				continue
			var it: Dictionary = raw
			var pkts: Array = it.get("pockets", [])
			if pkts.is_empty():
				continue
			if fallback_item.is_empty():
				fallback_item = it
			var has_any := false
			for p_raw in pkts:
				if p_raw is Dictionary and ((p_raw as Dictionary).get("items", []) as Array).size() > 0:
					has_any = true
					break
			if has_any:
				open_container_pocket_window(it, -1)
				opened = true
				break
		if not opened and not fallback_item.is_empty():
			open_container_pocket_window(fallback_item, -1)
	_sync_taskbar_states()


func sync_visibility_for_modal(terrain_unoccluded: bool) -> void:
	if not desktop_enabled:
		visible = false
		return
	var should_show := terrain_unoccluded
	if visible != should_show:
		visible = should_show
		if not should_show:
			_cancel_drag()


func _process(delta: float) -> void:
	if _bag_save_dirty:
		_bag_save_timer -= delta
		if _bag_save_timer <= 0.0:
			_bag_save_dirty = false
			_save_bag_layouts()
	if _feedback_timer > 0.0:
		_feedback_timer -= delta
		if _feedback_timer <= 0.0 and _feedback_lbl != null:
			_feedback_lbl.text = ""
	if desktop_enabled and visible and _engine != null:
		_refresh_from_engine(false)


func _refresh_from_engine(force: bool) -> void:
	if _engine == null or not _engine.has_method("get_hud_inv_generation"):
		return
	var igen := int(_engine.get_hud_inv_generation())
	if not force and igen == _last_inv_gen:
		return
	if igen <= 0 and not force:
		return
	_last_inv_gen = igen
	var raw_json: String = str(_engine.poll_hud_inv_json())
	if raw_json.is_empty():
		return
	var parsed = JSON.parse_string(raw_json)
	if not (parsed is Dictionary):
		return
	_inv_data = parsed
	if not bool(_inv_data.get("valid", false)):
		return
	_apply_inv_snapshot()


func update_minimap_from_world(wsnap: Dictionary) -> void:
	if _minimap_tex_rect == null or not bool(wsnap.get("valid", false)):
		return
	var sz := int(wsnap.get("minimap_size", 0))
	if sz <= 0:
		return
	var seq := int(wsnap.get("minimap_seq", -1))
	if _minimap_tex != null and seq == _minimap_last_seq and not bool(wsnap.get("minimap_changed", false)):
		return
	var rgba: PackedByteArray = wsnap.get("minimap_rgba", PackedByteArray())
	if rgba.size() < sz * sz * 4:
		return
	var img := Image.create_from_data(sz, sz, false, Image.FORMAT_RGBA8, rgba)
	if _minimap_tex == null or _minimap_tex.get_size() != Vector2(sz, sz):
		_minimap_tex = ImageTexture.create_from_image(img)
		_minimap_tex_rect.texture = _minimap_tex
	else:
		_minimap_tex.update(img)
	_minimap_last_seq = seq


func _apply_inv_snapshot() -> void:
	var fb: Dictionary = _inv_data.get("feedback", {})
	var fseq := int(fb.get("seq", 0))
	if fseq > _last_feedback_seq:
		_last_feedback_seq = fseq
		var fmsg := str(fb.get("msg", ""))
		if not fmsg.is_empty():
			_show_feedback(bool(fb.get("ok", true)), fmsg)

	_update_status_window()
	_update_attrs_window()
	_update_env_window()
	_update_compass_window()
	_update_log_window()
	_update_equip_window()
	_update_ground_window()
	_update_open_bag_windows()


func _show_feedback(ok: bool, msg: String) -> void:
	if _feedback_lbl == null:
		return
	_feedback_lbl.text = "%s %s" % ["✓" if ok else "✗", msg]
	_feedback_lbl.add_theme_color_override("font_color", COL_GREEN if ok else COL_RED)
	_feedback_timer = 4.2


# ==============================================================================
# 8 Independent Modular CCB Floating Windows
# ==============================================================================

func _build_core_windows() -> void:
	# 1. Minimap module
	var w_map := _create_window("minimap", "小地图", Rect2(8, 8, 176, 196), Vector2(136, 152))
	_minimap_tex_rect = TextureRect.new()
	_minimap_tex_rect.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_minimap_tex_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_minimap_tex_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_minimap_tex_rect.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_minimap_tex_rect.size_flags_vertical = Control.SIZE_EXPAND_FILL
	w_map.get_body_host().add_child(_minimap_tex_rect)

	# 2. Vitals & Body-Part HP module
	var w_st := _create_window("status", "生命与状态", Rect2(8, 212, 248, 246), Vector2(226, 224))
	var st_vbox := VBoxContainer.new()
	st_vbox.add_theme_constant_override("separation", 3)
	w_st.get_body_host().add_child(st_vbox)

	_status_header_lbl = Label.new()
	_status_header_lbl.clip_text = true
	_style_label(_status_header_lbl, 11, COL_CYAN)
	st_vbox.add_child(_status_header_lbl)

	_status_bars_canvas = Control.new()
	_status_bars_canvas.custom_minimum_size = Vector2(204.0, 122.0)
	_status_bars_canvas.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_status_bars_canvas.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_status_bars_canvas.draw.connect(_draw_status_bars)
	st_vbox.add_child(_status_bars_canvas)

	_status_stats_lbl = Label.new()
	_status_stats_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_style_label(_status_stats_lbl, 10, COL_TEXT)
	st_vbox.add_child(_status_stats_lbl)

	# 3. Attributes & Combat module
	var w_at := _create_window("attrs", "属性与战斗", Rect2(1014, 8, 258, 158), Vector2(215, 134))
	_attrs_canvas = Control.new()
	_attrs_canvas.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_attrs_canvas.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_attrs_canvas.draw.connect(_draw_attrs_canvas)
	w_at.get_body_host().add_child(_attrs_canvas)

	# 4. Environment & Time module
	var w_env := _create_window("env", "环境与时间", Rect2(1014, 174, 258, 136), Vector2(210, 118))
	_env_canvas = Control.new()
	_env_canvas.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_env_canvas.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_env_canvas.draw.connect(_draw_env_canvas)
	w_env.get_body_host().add_child(_env_canvas)

	# 5. Tactical Compass / Visible Creatures module
	var w_cmp := _create_window("compass", "罗盘与周围", Rect2(1014, 318, 258, 148), Vector2(210, 118))
	_compass_canvas = Control.new()
	_compass_canvas.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_compass_canvas.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_compass_canvas.draw.connect(_draw_compass_canvas)
	w_cmp.get_body_host().add_child(_compass_canvas)

	# 6. Message Log module
	var w_log := _create_window("log", "消息日志", Rect2(8, 466, 360, 170), Vector2(230, 118))
	_log_scroll = ScrollContainer.new()
	_log_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_log_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	w_log.get_body_host().add_child(_log_scroll)
	_log_vbox = VBoxContainer.new()
	_log_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_log_vbox.add_theme_constant_override("separation", 1)
	_log_scroll.add_child(_log_vbox)

	# 7. Equipment & Containers module
	var w_eq := _create_window("equip", "装备与容器", Rect2(716, 8, 290, 354), Vector2(236, 210))
	var eq_vbox := VBoxContainer.new()
	eq_vbox.add_theme_constant_override("separation", 5)
	w_eq.get_body_host().add_child(eq_vbox)

	_wield_drop_panel = _make_ccb_subpanel()
	_wield_drop_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_wield_drop_panel.gui_input.connect(_on_wield_panel_input)
	eq_vbox.add_child(_wield_drop_panel)

	var wh := HBoxContainer.new()
	wh.add_theme_constant_override("separation", 6)
	_wield_drop_panel.add_child(wh)

	_wield_icon_ctrl = Control.new()
	_wield_icon_ctrl.custom_minimum_size = Vector2(26.0, 26.0)
	_wield_icon_ctrl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_wield_icon_ctrl.draw.connect(_draw_wield_icon)
	wh.add_child(_wield_icon_ctrl)

	_wield_lbl = Label.new()
	_wield_lbl.text = "手持: (空手) — 拖入物品以手持"
	_wield_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_wield_lbl.clip_text = true
	_style_label(_wield_lbl, 11, COL_TEXT)
	wh.add_child(_wield_lbl)

	_wield_drop_btn = _make_ccb_btn("放下", COL_DIM)
	_wield_drop_btn.visible = false
	_wield_drop_btn.pressed.connect(func():
		if not _wield_item_data.is_empty():
			_dispatch_inv_action(INV_ACT_DROP_GROUND, str(_wield_item_data.get("h", "")), "", -1, 0, 0, -1))
	wh.add_child(_wield_drop_btn)

	var worn_hdr := Label.new()
	worn_hdr.text = "穿戴装备与容器 (拖入装备穿戴 / 点击展开整理):"
	_style_label(worn_hdr, 10, COL_CYAN)
	eq_vbox.add_child(worn_hdr)

	_worn_drop_panel = _make_ccb_subpanel()
	_worn_drop_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	eq_vbox.add_child(_worn_drop_panel)

	var wscroll := ScrollContainer.new()
	wscroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	wscroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_worn_drop_panel.add_child(wscroll)

	_worn_list_vbox = VBoxContainer.new()
	_worn_list_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_worn_list_vbox.add_theme_constant_override("separation", 4)
	wscroll.add_child(_worn_list_vbox)

	# 8. Nearby Ground & Adjacent Vehicle Cargo module
	var w_gnd := _create_window("ground", "周围地面与载具", Rect2(668, 370, 338, 266), Vector2(260, 195))
	var g_vbox := VBoxContainer.new()
	g_vbox.add_theme_constant_override("separation", 4)
	w_gnd.get_body_host().add_child(g_vbox)

	var tab_scroll := ScrollContainer.new()
	tab_scroll.custom_minimum_size = Vector2(0.0, 24.0)
	tab_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	g_vbox.add_child(tab_scroll)

	_ground_tabs_hbox = HBoxContainer.new()
	_ground_tabs_hbox.add_theme_constant_override("separation", 4)
	tab_scroll.add_child(_ground_tabs_hbox)

	_ground_tray = SpatialTray.new()
	_ground_tray.setup(_ui_font, _bag_layout_store, _pending_drop)
	_connect_tray_signals(_ground_tray)
	g_vbox.add_child(_ground_tray)

	_apply_saved_or_default_window_states()


func _create_window(id: String, title: String, init_rect: Rect2, min_sz: Vector2, closable := true) -> FloatWindow:
	var w := FloatWindow.new()
	w.setup(id, title, _ui_font, init_rect, min_sz, closable, true)
	w.focused.connect(_on_window_focused)
	w.closed.connect(_on_window_closed)
	w.geometry_changed.connect(_on_window_geometry_changed)
	_windows_layer.add_child(w)
	_windows[id] = w
	return w


func _build_taskbar() -> void:
	_taskbar_panel = PanelContainer.new()
	_taskbar_panel.anchor_left = 0.0
	_taskbar_panel.anchor_right = 1.0
	_taskbar_panel.anchor_top = 1.0
	_taskbar_panel.anchor_bottom = 1.0
	_taskbar_panel.offset_top = -TASKBAR_H
	_taskbar_panel.offset_bottom = 0.0
	_taskbar_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.025, 0.028, 0.036, 0.98)
	sb.border_color = COL_BORDER
	sb.border_width_top = 1
	sb.content_margin_left = 6
	sb.content_margin_right = 8
	sb.content_margin_top = 2
	sb.content_margin_bottom = 2
	_taskbar_panel.add_theme_stylebox_override("panel", sb)
	add_child(_taskbar_panel)

	var hbox := HBoxContainer.new()
	hbox.add_theme_constant_override("separation", 4)
	_taskbar_panel.add_child(hbox)

	var tag := Label.new()
	tag.text = "[模块]"
	_style_label(tag, 11, COL_CYAN)
	hbox.add_child(tag)

	var specs := [
		["minimap", "小地图"],
		["status", "生命"],
		["attrs", "属性"],
		["env", "环境"],
		["compass", "罗盘"],
		["log", "日志"],
		["equip", "装备"],
		["ground", "地面"],
	]
	for sp in specs:
		var wid: String = sp[0]
		var wlbl: String = sp[1]
		var btn := _make_ccb_btn(wlbl, COL_TEXT)
		btn.pressed.connect(func():
			_toggle_window(wid))
		hbox.add_child(btn)
		_taskbar_btns[wid] = btn

	var sep := Label.new()
	sep.text = "|"
	_style_label(sep, 11, COL_DIM)
	hbox.add_child(sep)

	var save_btn := _make_ccb_btn("保存布局", COL_GREEN)
	save_btn.pressed.connect(func():
		_save_window_layouts()
		_save_bag_layouts()
		_show_feedback(true, "模块与背包排版已保存"))
	hbox.add_child(save_btn)

	var reset_btn := _make_ccb_btn("重置排版", COL_YELLOW)
	reset_btn.pressed.connect(reset_default_layout)
	hbox.add_child(reset_btn)

	var close_bags_btn := _make_ccb_btn("收起容器", COL_DIM)
	close_bags_btn.pressed.connect(_close_all_bag_windows)
	hbox.add_child(close_bags_btn)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hbox.add_child(spacer)

	_feedback_lbl = Label.new()
	_feedback_lbl.text = ""
	_style_label(_feedback_lbl, 11, COL_GREEN)
	hbox.add_child(_feedback_lbl)


func _make_ccb_subpanel() -> PanelContainer:
	var p := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.035, 0.04, 0.052, 0.96)
	sb.border_color = Color(0.28, 0.30, 0.35, 1.0)
	sb.set_border_width_all(1)
	sb.set_content_margin_all(4)
	p.add_theme_stylebox_override("panel", sb)
	return p


func _make_ccb_btn(txt: String, col := COL_TEXT) -> Button:
	var btn := Button.new()
	btn.text = txt
	btn.focus_mode = Control.FOCUS_NONE
	if _ui_font != null:
		btn.add_theme_font_override("font", _ui_font)
	btn.add_theme_font_size_override("font_size", 11)
	var sb_n := StyleBoxFlat.new()
	sb_n.bg_color = Color(0.06, 0.07, 0.09, 1.0)
	sb_n.border_color = Color(0.32, 0.34, 0.40, 1.0)
	sb_n.set_border_width_all(1)
	sb_n.content_margin_left = 5
	sb_n.content_margin_right = 5
	sb_n.content_margin_top = 1
	sb_n.content_margin_bottom = 1
	var sb_h := sb_n.duplicate()
	sb_h.bg_color = Color(0.10, 0.20, 0.25, 1.0)
	sb_h.border_color = COL_CYAN
	btn.add_theme_stylebox_override("normal", sb_n)
	btn.add_theme_stylebox_override("hover", sb_h)
	btn.add_theme_stylebox_override("pressed", sb_h)
	btn.add_theme_color_override("font_color", col)
	return btn


func _style_label(lbl: Label, font_sz: int, col: Color) -> void:
	if _ui_font != null:
		lbl.add_theme_font_override("font", _ui_font)
	lbl.add_theme_font_size_override("font_size", font_sz)
	lbl.add_theme_color_override("font_color", col)


func _on_window_focused(win: FloatWindow) -> void:
	_focused_win_id = win.win_id
	_windows_layer.move_child(win, _windows_layer.get_child_count() - 1)
	for wid in _windows:
		var w: FloatWindow = _windows[wid]
		w.set_focused_state(wid == _focused_win_id)
	for bkey in _bag_windows:
		var bw: FloatWindow = _bag_windows[bkey]["win"]
		bw.set_focused_state(bw.win_id == _focused_win_id)


func _on_window_closed(win: FloatWindow) -> void:
	if _bag_windows.has(win.win_id):
		var info: Dictionary = _bag_windows[win.win_id]
		_bag_windows.erase(win.win_id)
		var bw: FloatWindow = info["win"]
		bw.queue_free()
	_sync_taskbar_states()
	_save_window_layouts()


func _on_window_geometry_changed(_win: FloatWindow) -> void:
	_save_window_layouts()


func _show_window(wid: String) -> void:
	var w: FloatWindow = _windows.get(wid)
	if w == null:
		return
	w.visible = true
	if w.is_collapsed:
		w.set_collapsed(false)
	_on_window_focused(w)
	_sync_taskbar_states()


func _toggle_window(wid: String) -> void:
	var w: FloatWindow = _windows.get(wid)
	if w == null:
		return
	w.visible = not w.visible
	if w.visible:
		_on_window_focused(w)
	_sync_taskbar_states()
	_save_window_layouts()


func _sync_taskbar_states() -> void:
	for wid in _taskbar_btns:
		var btn: Button = _taskbar_btns[wid]
		var w: FloatWindow = _windows.get(wid)
		var is_open := (w != null and w.visible)
		var sb := btn.get_theme_stylebox("normal").duplicate() as StyleBoxFlat
		sb.border_color = COL_CYAN if is_open else Color(0.30, 0.32, 0.36, 1.0)
		sb.bg_color = Color(0.06, 0.14, 0.18, 1.0) if is_open else Color(0.05, 0.06, 0.08, 1.0)
		btn.add_theme_stylebox_override("normal", sb)
		btn.add_theme_color_override("font_color", COL_CYAN if is_open else COL_DIM)


# ==============================================================================
# Modular HUD Renderers (Vitals, Attributes, Environment, Compass, Log, Equip, Ground)
# ==============================================================================

func _update_status_window() -> void:
	var hud: Dictionary = _inv_data.get("hud", {})
	if hud.is_empty():
		return
	_status_hud_data = hud
	_status_parts_data = hud.get("parts", [])
	var sm := int(hud.get("safe_mode", 1))
	var sm_txt := "安全:开" if sm == 1 else ("安全:警报!" if sm == 2 else "安全:关")
	_status_header_lbl.text = "%s · %s · %s" % [
		str(hud.get("name", "幸存者")),
		str(hud.get("move_mode", "步行")),
		sm_txt,
	]
	var wear := int(hud.get("weariness", 0))
	var wear_txt := "正常" if wear == 0 else ("轻度疲惫" if wear == 1 else ("疲惫(%d)" % wear))
	var hung := int(hud.get("hunger", 0))
	var hung_txt := "正常" if hung < 70 else ("饥饿" if hung < 200 else "极饿")
	var thir := int(hud.get("thirst", 0))
	var thir_txt := "正常" if thir < 70 else ("口渴" if thir < 200 else "极渴")
	var slp := int(hud.get("sleepiness", 0))
	var slp_txt := "清醒" if slp < 190 else ("困倦" if slp < 380 else "疲乏")
	_status_stats_lbl.text = "疼痛:%d  专注:%d  士气:%d  疲惫:%s\n饥饿:%s  口渴:%s  睡意:%s" % [
		int(hud.get("pain", 0)),
		int(hud.get("focus", 100)),
		int(hud.get("morale", 0)),
		wear_txt, hung_txt, thir_txt, slp_txt,
	]
	_status_bars_canvas.queue_redraw()


func _draw_status_bars() -> void:
	if _ui_font == null:
		return
	var sz := _status_bars_canvas.size
	var y := 2.0
	var row_h := 17.0

	for raw in _status_parts_data:
		if not (raw is Dictionary):
			continue
		var p: Dictionary = raw
		var lbl := str(p.get("label", ""))
		var hp := int(p.get("hp", 0))
		var hp_max := maxi(1, int(p.get("max", 100)))
		var pct := clampf(float(hp) / float(hp_max), 0.0, 1.0)
		var col := COL_GREEN if pct >= 0.72 else (COL_YELLOW if pct >= 0.40 else COL_RED)

		_status_bars_canvas.draw_string(_ui_font, Vector2(2.0, y + 12.0), lbl,
			HORIZONTAL_ALIGNMENT_LEFT, 36.0, 11, COL_TEXT)
		var bx := 38.0
		var bw := maxf(40.0, sz.x - bx - 48.0)
		_status_bars_canvas.draw_rect(Rect2(bx, y + 3.0, bw, 10.0), Color(0.10, 0.12, 0.15, 1.0), true)
		if pct > 0.0:
			_status_bars_canvas.draw_rect(Rect2(bx, y + 3.0, bw * pct, 10.0), col, true)
		_status_bars_canvas.draw_rect(Rect2(bx + 0.5, y + 3.5, bw - 1.0, 9.0), Color(0.30, 0.34, 0.40, 1.0), false, 1.0)
		_status_bars_canvas.draw_string(_ui_font, Vector2(bx + bw + 4.0, y + 12.0), "%d/%d" % [hp, hp_max],
			HORIZONTAL_ALIGNMENT_RIGHT, 42.0, 10, col)
		y += row_h

	var stam := int(_status_hud_data.get("stamina", 10000))
	var stam_max := maxi(1, int(_status_hud_data.get("stamina_max", 10000)))
	var spct := clampf(float(stam) / float(stam_max), 0.0, 1.0)
	var scol := COL_CYAN if spct >= 0.5 else (COL_YELLOW if spct >= 0.25 else COL_RED)
	y += 3.0
	_status_bars_canvas.draw_string(_ui_font, Vector2(2.0, y + 12.0), "耐力",
		HORIZONTAL_ALIGNMENT_LEFT, 36.0, 11, COL_CYAN)
	var sbx := 38.0
	var sbw := maxf(40.0, sz.x - sbx - 48.0)
	_status_bars_canvas.draw_rect(Rect2(sbx, y + 3.0, sbw, 10.0), Color(0.10, 0.12, 0.15, 1.0), true)
	if spct > 0.0:
		_status_bars_canvas.draw_rect(Rect2(sbx, y + 3.0, sbw * spct, 10.0), scol, true)
	_status_bars_canvas.draw_rect(Rect2(sbx + 0.5, y + 3.5, sbw - 1.0, 9.0), Color(0.30, 0.34, 0.40, 1.0), false, 1.0)
	_status_bars_canvas.draw_string(_ui_font, Vector2(sbx + sbw + 4.0, y + 12.0), "%d%%" % int(round(spct * 100.0)),
		HORIZONTAL_ALIGNMENT_RIGHT, 42.0, 10, scol)


func _update_attrs_window() -> void:
	var hud: Dictionary = _inv_data.get("hud", {})
	if hud.is_empty():
		return
	_attrs_hud_data = hud
	var w_raw = _inv_data.get("wielded", null)
	_attrs_wield_name = str((w_raw as Dictionary).get("name", "拳头")) if (w_raw is Dictionary and not (w_raw as Dictionary).is_empty()) else "拳头"
	if _attrs_canvas != null:
		_attrs_canvas.queue_redraw()


static func _stat_color(cur: int, base: int) -> Color:
	if cur > base: return COL_GREEN
	if cur < base: return COL_RED
	return COL_TEXT


func _draw_attrs_canvas() -> void:
	if _ui_font == null or _attrs_hud_data.is_empty():
		return
	var sz := _attrs_canvas.size
	var half := sz.x * 0.5
	var y := 14.0
	var lh := 18.0
	var h := _attrs_hud_data

	# Row 1-2: STR / DEX / INT / PER
	var st_v := int(h.get("str", 8)); var st_b := int(h.get("str_base", 8))
	var dx_v := int(h.get("dex", 8)); var dx_b := int(h.get("dex_base", 8))
	var in_v := int(h.get("int", 8)); var in_b := int(h.get("int_base", 8))
	var pe_v := int(h.get("per", 8)); var pe_b := int(h.get("per_base", 8))

	_attrs_canvas.draw_string(_ui_font, Vector2(4, y), "力量: %d" % st_v, HORIZONTAL_ALIGNMENT_LEFT, half - 6, 11, _stat_color(st_v, st_b))
	_attrs_canvas.draw_string(_ui_font, Vector2(half + 4, y), "敏捷: %d" % dx_v, HORIZONTAL_ALIGNMENT_LEFT, half - 6, 11, _stat_color(dx_v, dx_b))
	y += lh
	_attrs_canvas.draw_string(_ui_font, Vector2(4, y), "智力: %d" % in_v, HORIZONTAL_ALIGNMENT_LEFT, half - 6, 11, _stat_color(in_v, in_b))
	_attrs_canvas.draw_string(_ui_font, Vector2(half + 4, y), "感知: %d" % pe_v, HORIZONTAL_ALIGNMENT_LEFT, half - 6, 11, _stat_color(pe_v, pe_b))
	y += lh

	# Row 3: Speed / Moves / Power
	var spd := int(h.get("speed", 100))
	var mv := int(h.get("moves", 0))
	var pwr := int(h.get("power_kj", 0))
	var mpwr := int(h.get("max_power_kj", 0))
	var pwr_txt := ("%d/%dkJ" % [pwr, mpwr]) if mpwr > 0 else "--"
	_attrs_canvas.draw_string(_ui_font, Vector2(4, y), "速度: %d (%d)" % [spd, mv], HORIZONTAL_ALIGNMENT_LEFT, half - 6, 11, COL_CYAN)
	_attrs_canvas.draw_string(_ui_font, Vector2(half + 4, y), "能量: %s" % pwr_txt, HORIZONTAL_ALIGNMENT_LEFT, half - 6, 11, COL_CYAN if mpwr > 0 else COL_DIM)
	y += lh

	# Row 4: Wielded
	_attrs_canvas.draw_string(_ui_font, Vector2(4, y), "手持: %s" % _attrs_wield_name, HORIZONTAL_ALIGNMENT_LEFT, sz.x - 8, 11, COL_YELLOW)
	y += lh

	# Row 5: Martial Arts Style
	_attrs_canvas.draw_string(_ui_font, Vector2(4, y), "流派: %s" % str(h.get("style", "无流派")), HORIZONTAL_ALIGNMENT_LEFT, sz.x - 8, 11, COL_TEXT)
	y += lh

	# Row 6: Weight & Volume summary
	var w_kg := float(h.get("weight_g", 0)) / 1000.0
	var wc_kg := float(h.get("weight_cap_g", 1000)) / 1000.0
	var v_l := float(h.get("vol_ml", 0)) / 1000.0
	var vc_l := float(h.get("vol_cap_ml", 0)) / 1000.0
	var vc_s := "∞" if vc_l >= 99999.0 else ("%.1fL" % vc_l)
	var wcol := COL_RED if w_kg > wc_kg else (COL_YELLOW if w_kg > wc_kg * 0.8 else COL_GREEN)
	_attrs_canvas.draw_string(_ui_font, Vector2(4, y), "负重:%.1f/%.1fkg  容积:%.1f/%s" % [w_kg, wc_kg, v_l, vc_s],
		HORIZONTAL_ALIGNMENT_LEFT, sz.x - 8, 10, wcol)


func _update_env_window() -> void:
	var hud: Dictionary = _inv_data.get("hud", {})
	if hud.is_empty():
		return
	_env_hud_data = hud
	if _env_canvas != null:
		_env_canvas.queue_redraw()


func _draw_env_canvas() -> void:
	if _ui_font == null or _env_hud_data.is_empty():
		return
	var sz := _env_canvas.size
	var half := sz.x * 0.5
	var y := 14.0
	var lh := 18.0
	var h := _env_hud_data

	_env_canvas.draw_string(_ui_font, Vector2(4, y), "地点: %s" % str(h.get("location", "荒野")), HORIZONTAL_ALIGNMENT_LEFT, sz.x - 8, 11, COL_CYAN)
	y += lh
	_env_canvas.draw_string(_ui_font, Vector2(4, y), "时间: %s" % str(h.get("time_str", "")), HORIZONTAL_ALIGNMENT_LEFT, sz.x - 8, 11, COL_TEXT)
	y += lh
	_env_canvas.draw_string(_ui_font, Vector2(4, y), "天气: %s" % str(h.get("weather_str", "")), HORIZONTAL_ALIGNMENT_LEFT, half - 4, 11, COL_TEXT)
	_env_canvas.draw_string(_ui_font, Vector2(half + 2, y), "光照: %s" % str(h.get("light_str", "")), HORIZONTAL_ALIGNMENT_LEFT, half - 6, 11, COL_YELLOW)
	y += lh
	_env_canvas.draw_string(_ui_font, Vector2(4, y), "月相: %s" % str(h.get("moon_str", "")), HORIZONTAL_ALIGNMENT_LEFT, half - 4, 11, COL_DIM)
	var tc := int(h.get("temp_c", 20))
	var tcol := COL_CYAN if tc <= 5 else (COL_RED if tc >= 34 else COL_GREEN)
	_env_canvas.draw_string(_ui_font, Vector2(half + 2, y), "温度: %d°C" % tc, HORIZONTAL_ALIGNMENT_LEFT, half - 6, 11, tcol)
	y += lh
	var wspd := int(h.get("wind_speed", 0))
	var wdir := str(h.get("wind_dir", "无风"))
	var wind_txt := "无风" if wspd <= 2 else ("%s %d级" % [wdir, clampi(wspd / 5, 1, 12)])
	_env_canvas.draw_string(_ui_font, Vector2(4, y), "风向: %s" % wind_txt, HORIZONTAL_ALIGNMENT_LEFT, sz.x - 8, 11, COL_TEXT)


func _update_compass_window() -> void:
	var hud: Dictionary = _inv_data.get("hud", {})
	_compass_entries = hud.get("compass", [])
	if _compass_canvas != null:
		_compass_canvas.queue_redraw()


func _draw_compass_canvas() -> void:
	if _ui_font == null:
		return
	var sz := _compass_canvas.size
	var dirs := ["西北", "北", "东北", "西", "东", "西南", "南", "东南"]
	var counts: Array[int] = [0, 0, 0, 0, 0, 0, 0, 0]
	var hostiles: Array[int] = [0, 0, 0, 0, 0, 0, 0, 0]
	for raw in _compass_entries:
		if raw is Dictionary:
			var d := clampi(int((raw as Dictionary).get("dir", 0)), 0, 7)
			counts[d] += 1
			if str((raw as Dictionary).get("att", "")) == "hostile":
				hostiles[d] += 1

	# Compact 3x3 directional summary grid at top
	var col_w := (sz.x - 8.0) / 3.0
	var grid_map := [[0, 1, 2], [3, -1, 4], [5, 6, 7]]
	var y := 13.0
	for r in range(3):
		for c in range(3):
			var idx: int = grid_map[r][c]
			var x := 4.0 + float(c) * col_w
			if idx < 0:
				_compass_canvas.draw_string(_ui_font, Vector2(x, y), "  [@] 自身", HORIZONTAL_ALIGNMENT_LEFT, col_w, 10, COL_CYAN)
			else:
				var cnt := counts[idx]
				var hcnt := hostiles[idx]
				var col := COL_RED if hcnt > 0 else (COL_GREEN if cnt > 0 else COL_DIM)
				var txt := "%s:%d" % [dirs[idx], cnt] if cnt > 0 else ("%s:-" % dirs[idx])
				_compass_canvas.draw_string(_ui_font, Vector2(x, y), txt, HORIZONTAL_ALIGNMENT_LEFT, col_w, 10, col)
		y += 15.0

	_compass_canvas.draw_line(Vector2(2.0, y - 6.0), Vector2(sz.x - 2.0, y - 6.0), Color(0.24, 0.28, 0.34, 1.0), 1.0)
	y += 7.0

	if _compass_entries.is_empty():
		_compass_canvas.draw_string(_ui_font, Vector2(4.0, y), "视野内无其他生物", HORIZONTAL_ALIGNMENT_LEFT, sz.x - 8.0, 10, COL_DIM)
		return

	for raw in _compass_entries:
		if y > sz.y - 4.0:
			break
		if not (raw is Dictionary):
			continue
		var cr: Dictionary = raw
		var d := clampi(int(cr.get("dir", 0)), 0, 7)
		var att := str(cr.get("att", "neutral"))
		var col := COL_RED if att == "hostile" else (COL_GREEN if att == "friendly" else COL_YELLOW)
		var line := "[%s %d格] %s" % [dirs[d], int(cr.get("dist", 1)), str(cr.get("name", ""))]
		_compass_canvas.draw_string(_ui_font, Vector2(4.0, y), line, HORIZONTAL_ALIGNMENT_LEFT, sz.x - 8.0, 10, col)
		y += 14.0


func _update_log_window() -> void:
	var hud: Dictionary = _inv_data.get("hud", {})
	var msgs: Array = hud.get("messages", [])
	var sig := "%d|%s" % [msgs.size(), str(msgs[msgs.size() - 1]) if not msgs.is_empty() else ""]
	if sig == _log_last_sig:
		return
	_log_last_sig = sig
	for c in _log_vbox.get_children():
		c.queue_free()
	for raw in msgs:
		if not (raw is Dictionary):
			continue
		var txt := str(raw.get("text", "")).strip_edges()
		if txt.is_empty():
			continue
		var ts := str(raw.get("ts", ""))
		var lbl := Label.new()
		lbl.text = ("%s %s" % [ts, txt]).strip_edges()
		lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		var col := COL_TEXT
		if "伤" in txt or "痛" in txt or "血" in txt or "死" in txt or "危险" in txt or "攻击" in txt or "击中" in txt:
			col = Color(0.98, 0.42, 0.40, 1.0)
		elif "警告" in txt or "发现" in txt or "听见" in txt or "饥饿" in txt or "口渴" in txt:
			col = COL_YELLOW
		elif "放入" in txt or "穿戴" in txt or "装备" in txt or "完成" in txt:
			col = COL_GREEN
		_style_label(lbl, 11, col)
		_log_vbox.add_child(lbl)
	call_deferred("_scroll_log_bottom")


func _scroll_log_bottom() -> void:
	if _log_scroll != null:
		var vb := _log_scroll.get_v_scroll_bar()
		if vb != null:
			_log_scroll.scroll_vertical = int(vb.max_value)


func _update_equip_window() -> void:
	var w_raw = _inv_data.get("wielded", null)
	if w_raw is Dictionary and not (w_raw as Dictionary).is_empty():
		_wield_item_data = w_raw
		var v_l := float(_wield_item_data.get("vol_ml", 0)) / 1000.0
		var w_kg := float(_wield_item_data.get("wt_g", 0)) / 1000.0
		_wield_lbl.text = "手持: %s (%.2fL %.1fkg)" % [str(_wield_item_data.get("name", "")), v_l, w_kg]
		_wield_lbl.add_theme_color_override("font_color", COL_CYAN)
		_wield_drop_btn.visible = true
	else:
		_wield_item_data = {}
		_wield_lbl.text = "手持: (空手) — 拖入任意物品以手持"
		_wield_lbl.add_theme_color_override("font_color", COL_DIM)
		_wield_drop_btn.visible = false
	_wield_icon_ctrl.queue_redraw()

	var worn_arr: Array = _inv_data.get("worn", [])
	for c in _worn_list_vbox.get_children():
		c.queue_free()

	if worn_arr.is_empty():
		var el := Label.new()
		el.text = "(未穿戴任何衣物或背包)"
		_style_label(el, 11, COL_DIM)
		_worn_list_vbox.add_child(el)
		return

	for raw in worn_arr:
		if not (raw is Dictionary):
			continue
		var it: Dictionary = raw
		var card := _make_ccb_subpanel()
		_worn_list_vbox.add_child(card)

		var cv := VBoxContainer.new()
		cv.add_theme_constant_override("separation", 3)
		card.add_child(cv)

		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 5)
		cv.add_child(row)

		var icon := Control.new()
		icon.custom_minimum_size = Vector2(22.0, 22.0)
		icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var sp_id := str(it.get("sprite", it.get("id", "")))
		icon.draw.connect(func():
			Tiles.draw_at_subtile(icon, sp_id, Vector2(1.0, 1.0), 20.0))
		row.add_child(icon)

		var nm := Label.new()
		nm.text = str(it.get("name", ""))
		nm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		nm.clip_text = true
		var pkts: Array = it.get("pockets", [])
		_style_label(nm, 11, COL_YELLOW if pkts.size() > 0 else COL_TEXT)
		row.add_child(nm)

		var item_h := str(it.get("h", ""))
		if pkts.size() > 0:
			var is_open := _bag_windows.has(_bag_win_key(item_h))
			var open_btn := _make_ccb_btn("打开", COL_CYAN if is_open else COL_GREEN)
			var it_copy_open := it
			open_btn.pressed.connect(func():
				open_container_pocket_window(it_copy_open, -1))
			row.add_child(open_btn)

		var off_btn := _make_ccb_btn("脱下", COL_DIM)
		off_btn.pressed.connect(func():
			_dispatch_inv_action(INV_ACT_TAKEOFF, item_h, "", -1, 0, 0, -1))
		row.add_child(off_btn)

		if pkts.size() > 0:
			var pflow := HFlowContainer.new()
			pflow.add_theme_constant_override("h_separation", 4)
			pflow.add_theme_constant_override("v_separation", 3)
			cv.add_child(pflow)
			for pi in range(pkts.size()):
				var pkt: Dictionary = pkts[pi]
				var u_s: String = SpatialTray._fmt_vol_l(int(pkt.get("used_vol_ml", 0)))
				var m_s: String = SpatialTray._fmt_vol_l(int(pkt.get("max_vol_ml", 0)))
				var cnt := (pkt.get("items", []) as Array).size()
				var plbl := _format_pocket_label(it, pkt, pi, pkts.size())
				var ptxt := "%s %s/%s (%d)" % [plbl, u_s, m_s, cnt]
				var pbtn := _make_ccb_btn(ptxt, COL_GREEN if cnt > 0 else COL_DIM)
				var it_copy := it
				var pkt_idx_val := pi
				pbtn.pressed.connect(func():
					open_container_pocket_window(it_copy, pkt_idx_val))
				pflow.add_child(pbtn)


func _draw_wield_icon() -> void:
	if _wield_item_data.is_empty():
		return
	var sp := str(_wield_item_data.get("sprite", _wield_item_data.get("id", "")))
	Tiles.draw_at_subtile(_wield_icon_ctrl, sp, Vector2(2.0, 2.0), 22.0)


func _on_wield_panel_input(event: InputEvent) -> void:
	if _wield_item_data.is_empty():
		return
	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event
		if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
			if mb.double_click and bool(_wield_item_data.get("is_container", false)) and (_wield_item_data.get("pockets", []) as Array).size() > 0:
				open_container_pocket_window(_wield_item_data, -1)
				_wield_drop_panel.accept_event()
				return
			_begin_drag(null, "wielded", _wield_item_data, Vector2(28.0, 20.0), 0, Vector2(56.0, 42.0))
			_wield_drop_panel.accept_event()


func _update_ground_window() -> void:
	for c in _ground_tabs_hbox.get_children():
		c.queue_free()

	var g_arr: Array = _inv_data.get("ground", [])
	var v_arr: Array = _inv_data.get("vehicles", [])
	var targets: Dictionary = {}
	var first_key := ""

	for raw in g_arr:
		if not (raw is Dictionary):
			continue
		var g: Dictionary = raw
		var k := "gnd:%d,%d" % [int(g.get("dx", 0)), int(g.get("dy", 0))]
		if first_key.is_empty():
			first_key = k
		targets[k] = {"kind": "ground", "data": g}
		var cnt := (g.get("items", []) as Array).size()
		var lbl := "%s(%d)" % [str(g.get("label", "地面")), cnt]
		var is_sel := (k == _ground_selected_key)
		var btn := _make_ccb_btn(lbl, COL_CYAN if is_sel else COL_TEXT)
		btn.pressed.connect(func():
			_ground_selected_key = k
			_update_ground_window())
		_ground_tabs_hbox.add_child(btn)

	for raw in v_arr:
		if not (raw is Dictionary):
			continue
		var v: Dictionary = raw
		var k := "veh:%d,%d,%d" % [int(v.get("dx", 0)), int(v.get("dy", 0)), int(v.get("part_idx", 0))]
		if first_key.is_empty():
			first_key = k
		targets[k] = {"kind": "vehicle", "data": v}
		var cnt := (v.get("items", []) as Array).size()
		var lbl := "[车]%s(%d)" % [str(v.get("part_name", "货箱")), cnt]
		var is_sel := (k == _ground_selected_key)
		var btn := _make_ccb_btn(lbl, COL_YELLOW if is_sel else COL_TEXT)
		btn.pressed.connect(func():
			_ground_selected_key = k
			_update_ground_window())
		_ground_tabs_hbox.add_child(btn)

	if not targets.has(_ground_selected_key):
		_ground_selected_key = first_key
	if targets.has(_ground_selected_key):
		var sel: Dictionary = targets[_ground_selected_key]
		if sel["kind"] == "ground":
			_ground_tray.configure_ground(sel["data"])
		else:
			_ground_tray.configure_vehicle(sel["data"])


# ==============================================================================
# Unified Multi-Pocket Spatial Container Windows (Wallet / Backpack / Pouch!)
# ==============================================================================

static func _bag_win_key(container_handle: String) -> String:
	return "bag:%s" % container_handle


static func _format_pocket_label(item_dict: Dictionary, pkt: Dictionary, pkt_idx: int, total_pkts: int) -> String:
	var hint := str(pkt.get("hint", "")).strip_edges()
	if not hint.is_empty():
		return hint
	var raw_p := str(pkt.get("name", "")).strip_edges()
	var item_nm := str(item_dict.get("name", "")).strip_edges()
	var base_nm := item_nm.split(" > ")[0].strip_edges()
	if raw_p.is_empty() or raw_p == item_nm or raw_p == base_nm:
		return "主隔层" if total_pkts <= 1 else ("口袋#%d" % (pkt_idx + 1))
	return raw_p


func open_container_pocket_window(item_dict: Dictionary, pkt_idx := -1) -> void:
	var pkts: Array = item_dict.get("pockets", [])
	if pkts.is_empty():
		_show_feedback(false, "该物品没有可用隔层")
		return
	var sel_pkt := pkt_idx
	if pkts.size() == 1:
		sel_pkt = 0
	elif sel_pkt >= pkts.size():
		sel_pkt = -1

	var h := str(item_dict.get("h", ""))
	var bkey := _bag_win_key(h)

	if _bag_windows.has(bkey):
		var info: Dictionary = _bag_windows[bkey]
		info["sel_pkt"] = sel_pkt
		_apply_bag_window_data(info, item_dict)
		var existing: FloatWindow = info["win"]
		existing.visible = true
		if existing.is_collapsed:
			existing.set_collapsed(false)
		_on_window_focused(existing)
		return

	var body_vbox := VBoxContainer.new()
	body_vbox.add_theme_constant_override("separation", 4)
	body_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body_vbox.size_flags_vertical = Control.SIZE_EXPAND_FILL

	var tab_scroll := ScrollContainer.new()
	tab_scroll.custom_minimum_size = Vector2(0.0, 24.0)
	tab_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	body_vbox.add_child(tab_scroll)

	var tabs_hbox := HBoxContainer.new()
	tabs_hbox.add_theme_constant_override("separation", 4)
	tab_scroll.add_child(tabs_hbox)

	var tray := SpatialTray.new()
	tray.setup(_ui_font, _bag_layout_store, _pending_drop)
	_connect_tray_signals(tray)
	body_vbox.add_child(tray)

	var info := {
		"win": null,
		"tray": tray,
		"tab_scroll": tab_scroll,
		"tabs_hbox": tabs_hbox,
		"handle": h,
		"sel_pkt": sel_pkt,
	}
	_apply_bag_window_data(info, item_dict)

	var rec_sz := tray.get_recommended_window_size()
	var vw := maxf(800.0, size.x)
	var vh := maxf(500.0, size.y - TASKBAR_H)
	var eq_w: FloatWindow = _windows.get("equip")
	var anchor_x := (eq_w.position.x - rec_sz.x - 10.0) if (eq_w != null and eq_w.visible) else (vw - rec_sz.x - 16.0)
	var cx := clampf(anchor_x - float((_bag_cascade_idx % 4) * 26), 266.0, maxf(266.0, vw - rec_sz.x - 12.0))
	var cy := clampf(10.0 + float((_bag_cascade_idx % 4) * 26), 10.0, maxf(10.0, vh - rec_sz.y - 12.0))
	_bag_cascade_idx += 1

	var bw := FloatWindow.new()
	bw.setup(bkey, _bag_window_title(item_dict, sel_pkt), _ui_font, Rect2(Vector2(cx, cy), rec_sz), Vector2(246.0, 186.0), true, true)
	bw.focused.connect(_on_window_focused)
	bw.closed.connect(_on_window_closed)
	bw.get_body_host().add_child(body_vbox)
	_windows_layer.add_child(bw)
	info["win"] = bw

	_bag_windows[bkey] = info
	_on_window_focused(bw)
	_update_equip_window()


func _bag_window_title(item_dict: Dictionary, sel_pkt: int) -> String:
	var base_nm := str(item_dict.get("name", "容器")).split(" > ")[0]
	var pkts: Array = item_dict.get("pockets", [])
	if sel_pkt < 0 or pkts.size() <= 1:
		return "%s · 全部隔层" % base_nm if pkts.size() > 1 else base_nm
	var pkt: Dictionary = pkts[clampi(sel_pkt, 0, pkts.size() - 1)]
	return "%s · %s" % [base_nm, _format_pocket_label(item_dict, pkt, sel_pkt, pkts.size())]


func _apply_bag_window_data(info: Dictionary, live_item: Dictionary) -> void:
	var pkts: Array = live_item.get("pockets", [])
	var tray: SpatialTray = info["tray"]
	var tab_scroll: ScrollContainer = info["tab_scroll"]
	var tabs_hbox: HBoxContainer = info["tabs_hbox"]
	var sel_pkt: int = int(info["sel_pkt"])
	if pkts.size() <= 1:
		sel_pkt = 0
		info["sel_pkt"] = 0
	elif sel_pkt >= pkts.size():
		sel_pkt = -1
		info["sel_pkt"] = -1

	tab_scroll.visible = pkts.size() > 1
	for c in tabs_hbox.get_children():
		c.queue_free()

	if pkts.size() > 1:
		var total_cnt := 0
		for p_raw in pkts:
			if p_raw is Dictionary:
				total_cnt += ((p_raw as Dictionary).get("items", []) as Array).size()
		var all_btn := _make_ccb_btn("全部(%d)" % total_cnt, COL_CYAN if sel_pkt < 0 else COL_TEXT)
		all_btn.pressed.connect(func():
			info["sel_pkt"] = -1
			var cur := _find_live_container(str(info["handle"]))
			if not cur.is_empty():
				_apply_bag_window_data(info, cur))
		tabs_hbox.add_child(all_btn)

		for pi in range(pkts.size()):
			var pkt: Dictionary = pkts[pi]
			var cnt := (pkt.get("items", []) as Array).size()
			var plbl := _format_pocket_label(live_item, pkt, pi, pkts.size())
			var btn := _make_ccb_btn("%s(%d)" % [plbl, cnt], COL_CYAN if sel_pkt == pi else (COL_GREEN if cnt > 0 else COL_DIM))
			var pi_cap := pi
			btn.pressed.connect(func():
				info["sel_pkt"] = pi_cap
				var cur := _find_live_container(str(info["handle"]))
				if not cur.is_empty():
					_apply_bag_window_data(info, cur))
			tabs_hbox.add_child(btn)

	if sel_pkt < 0:
		tray.configure_container_all_pockets(live_item)
	elif pkts.size() > 0:
		tray.configure_pocket(live_item, pkts[clampi(sel_pkt, 0, pkts.size() - 1)])

	var bw = info.get("win")
	if bw != null:
		(bw as FloatWindow).set_title_text(_bag_window_title(live_item, sel_pkt))


func _close_all_bag_windows() -> void:
	for bkey in _bag_windows.keys():
		var info: Dictionary = _bag_windows[bkey]
		var bw: FloatWindow = info["win"]
		bw.queue_free()
	_bag_windows.clear()
	_update_equip_window()


func _find_item_by_handle_recursive(items: Array, target_h: String) -> Dictionary:
	for raw in items:
		if not (raw is Dictionary):
			continue
		var it: Dictionary = raw
		if str(it.get("h", "")) == target_h:
			return it
		for p_raw in it.get("pockets", []):
			if p_raw is Dictionary:
				var found := _find_item_by_handle_recursive(p_raw.get("items", []), target_h)
				if not found.is_empty():
					return found
	return {}


func _find_live_container(target_h: String) -> Dictionary:
	var w_raw = _inv_data.get("wielded", null)
	if w_raw is Dictionary and not (w_raw as Dictionary).is_empty():
		var f := _find_item_by_handle_recursive([w_raw], target_h)
		if not f.is_empty():
			return f
	var f2 := _find_item_by_handle_recursive(_inv_data.get("worn", []), target_h)
	if not f2.is_empty():
		return f2
	for g_raw in _inv_data.get("ground", []):
		if g_raw is Dictionary:
			var f3 := _find_item_by_handle_recursive(g_raw.get("items", []), target_h)
			if not f3.is_empty():
				return f3
	for v_raw in _inv_data.get("vehicles", []):
		if v_raw is Dictionary:
			var f4 := _find_item_by_handle_recursive(v_raw.get("items", []), target_h)
			if not f4.is_empty():
				return f4
	return {}


func _update_open_bag_windows() -> void:
	var to_remove: Array[String] = []
	for bkey in _bag_windows.keys():
		var info: Dictionary = _bag_windows[bkey]
		var live_item := _find_live_container(str(info["handle"]))
		if live_item.is_empty() or (live_item.get("pockets", []) as Array).is_empty():
			to_remove.append(bkey)
			continue
		_apply_bag_window_data(info, live_item)
	for bkey in to_remove:
		var info: Dictionary = _bag_windows[bkey]
		_bag_windows.erase(bkey)
		(info["win"] as FloatWindow).queue_free()


func _connect_tray_signals(tray: SpatialTray) -> void:
	tray.drag_started.connect(func(src_tray: SpatialTray, item: Dictionary, grab_off: Vector2, rot: int, px_sz: Vector2):
		_begin_drag(src_tray, "tray", item, grab_off, rot, px_sz))
	tray.open_container_requested.connect(func(item: Dictionary):
		open_container_pocket_window(item, -1))
	tray.item_context_action.connect(_on_tray_context_action)
	tray.layout_dirty.connect(func():
		_bag_save_dirty = true
		_bag_save_timer = 0.35)


func _on_tray_context_action(action: String, item: Dictionary, _tray: SpatialTray) -> void:
	var h := str(item.get("h", ""))
	if h.is_empty():
		return
	match action:
		"wield":
			_dispatch_inv_action(INV_ACT_WIELD, h, "", -1, 0, 0, -1)
		"wear":
			_dispatch_inv_action(INV_ACT_WEAR, h, "", -1, 0, 0, -1)
		"drop":
			_dispatch_inv_action(INV_ACT_DROP_GROUND, h, "", -1, 0, 0, -1)


# ==============================================================================
# Global Mode B Drag & Drop Coordinator (ZERO sound effects!)
# ==============================================================================

func _begin_drag(src_tray: SpatialTray, src_kind: String, item: Dictionary,
		grab_offset: Vector2, rot_steps: int, item_px_size: Vector2) -> void:
	_drag_active = true
	_drag_source_tray = src_tray
	_drag_source_kind = src_kind
	_drag_item = item
	_drag_grab_offset = grab_offset
	_drag_rot = rot_steps & 3
	_drag_px_size = item_px_size
	_drag_hover_tray = null
	_drag_hover_res = {}
	_drag_hover_zone = ""
	if _drag_source_tray != null:
		_drag_source_tray.set_dragging_handle(str(item.get("h", "")))
	_update_drag_hover(get_global_mouse_position())
	_drag_overlay.queue_redraw()


func _cancel_drag() -> void:
	if not _drag_active:
		return
	_drag_active = false
	if _drag_source_tray != null:
		_drag_source_tray.set_dragging_handle("")
	for t in _all_active_trays():
		t.clear_ghost()
	_drag_source_tray = null
	_drag_hover_tray = null
	_drag_hover_res = {}
	_drag_hover_zone = ""
	_drag_item = {}
	_drag_overlay.queue_redraw()


func _rotate_active_drag(step: int) -> void:
	if not _drag_active:
		return
	var prev_rot := _drag_rot
	_drag_rot = (_drag_rot + step + 4) & 3
	if ((prev_rot ^ _drag_rot) & 1) == 1:
		_drag_px_size = Vector2(_drag_px_size.y, _drag_px_size.x)
		_drag_grab_offset = _drag_px_size * 0.5
	_update_drag_hover(get_global_mouse_position())
	_drag_overlay.queue_redraw()


func _all_active_trays() -> Array[SpatialTray]:
	var out: Array[SpatialTray] = []
	var children := _windows_layer.get_children()
	for i in range(children.size() - 1, -1, -1):
		var c := children[i]
		if not (c is FloatWindow) or not c.visible or c.is_collapsed:
			continue
		var fw: FloatWindow = c
		if fw.win_id == "ground":
			out.append(_ground_tray)
		elif _bag_windows.has(fw.win_id):
			out.append(_bag_windows[fw.win_id]["tray"])
	return out


func _update_drag_hover(gpos: Vector2) -> void:
	_drag_hover_tray = null
	_drag_hover_res = {}
	_drag_hover_zone = ""

	var trays := _all_active_trays()
	for t in trays:
		if _drag_hover_tray == null and t.contains_global_point(gpos):
			_drag_hover_tray = t
			var same := (t == _drag_source_tray)
			_drag_hover_res = t.update_drag_hover(gpos, _drag_item, _drag_grab_offset, _drag_rot, same)
			_drag_px_size = t.compute_item_px_size(_drag_item, _drag_rot)
		else:
			t.clear_ghost()

	if _drag_hover_tray == null:
		var w_eq: FloatWindow = _windows.get("equip")
		if w_eq != null and w_eq.visible and not w_eq.is_collapsed:
			if _wield_drop_panel.get_global_rect().has_point(gpos):
				_drag_hover_zone = "wield"
			elif _worn_drop_panel.get_global_rect().has_point(gpos):
				_drag_hover_zone = "wear"


func _finish_drag(gpos: Vector2) -> void:
	_update_drag_hover(gpos)
	var item_h := str(_drag_item.get("h", ""))
	var item_id := str(_drag_item.get("id", ""))

	if _drag_hover_tray != null:
		# Direct drop onto a [+] sub-container icon (e.g. drop bill/coin straight onto Wallet!)
		if _drag_hover_res.has("into_subcontainer"):
			var sub_it: Dictionary = _drag_hover_res["into_subcontainer"]
			_dispatch_inv_action(INV_ACT_TRANSFER_POCKET, item_h, str(sub_it.get("h", "")), -1, 0, 0, -1)
		elif bool(_drag_hover_res.get("ok", false)):
			var drop_rect: Rect2 = _drag_hover_res["rect"]
			var drop_rot := int(_drag_hover_res["rot"]) & 3
			if _drag_hover_tray == _drag_source_tray:
				_drag_hover_tray.commit_local_rearrange(item_h, drop_rect, drop_rot)
			else:
				var norm := _drag_hover_tray.compute_normalized_drop(drop_rect, drop_rot, item_id)
				_pending_drop.clear()
				for k in norm:
					_pending_drop[k] = norm[k]
				if _drag_hover_tray.tray_kind == "pocket":
					_dispatch_inv_action(INV_ACT_TRANSFER_POCKET, item_h,
						_drag_hover_tray.container_handle, _drag_hover_tray.pocket_idx, 0, 0, -1)
				elif _drag_hover_tray.tray_kind == "ground":
					_dispatch_inv_action(INV_ACT_DROP_GROUND, item_h, "", -1,
						_drag_hover_tray.ground_dx, _drag_hover_tray.ground_dy, -1)
				elif _drag_hover_tray.tray_kind == "vehicle":
					_dispatch_inv_action(INV_ACT_TRANSFER_VEH, item_h, "", -1,
						_drag_hover_tray.ground_dx, _drag_hover_tray.ground_dy, _drag_hover_tray.veh_part_idx)
		else:
			var reason := str(_drag_hover_res.get("reason", "无法放置于此处"))
			_show_feedback(false, reason)
	elif _drag_hover_zone == "wield":
		_dispatch_inv_action(INV_ACT_WIELD, item_h, "", -1, 0, 0, -1)
	elif _drag_hover_zone == "wear":
		if bool(_drag_item.get("is_armor", false)):
			_dispatch_inv_action(INV_ACT_WEAR, item_h, "", -1, 0, 0, -1)
		else:
			_show_feedback(false, "该物品无法穿戴")

	_cancel_drag()


func _dispatch_inv_action(kind: int, item_h: String, dst_cont: String, dst_pkt: int,
		dx: int, dy: int, veh_part: int) -> void:
	if _engine == null or not _engine.has_method("send_inv_action"):
		return
	_engine.send_inv_action(kind, item_h, dst_cont, dst_pkt, dx, dy, veh_part)


func _draw_drag_overlay() -> void:
	if not _drag_active or _drag_item.is_empty():
		return
	var gpos := get_global_mouse_position()
	var local_mouse := gpos - global_position
	var pos := local_mouse - _drag_grab_offset
	var r := Rect2(pos, _drag_px_size)

	if _drag_hover_zone == "wield" and _wield_drop_panel != null:
		var zr := _wield_drop_panel.get_global_rect()
		zr.position -= global_position
		_drag_overlay.draw_rect(zr, Color(0.24, 0.88, 0.34, 0.20), true)
		_drag_overlay.draw_rect(zr, COL_GREEN, false, 2.0)
	elif _drag_hover_zone == "wear" and _worn_drop_panel != null:
		var zr := _worn_drop_panel.get_global_rect()
		zr.position -= global_position
		var ok := bool(_drag_item.get("is_armor", false))
		var zc := COL_GREEN if ok else COL_RED
		_drag_overlay.draw_rect(zr, Color(zc.r, zc.g, zc.b, 0.18), true)
		_drag_overlay.draw_rect(zr, zc, false, 2.0)

	var border_col := COL_CYAN
	if _drag_hover_tray != null:
		border_col = (COL_YELLOW if _drag_hover_res.has("into_subcontainer") else COL_GREEN) if bool(_drag_hover_res.get("ok", false)) else COL_RED
	_drag_overlay.draw_rect(Rect2(pos + Vector2(3, 3), _drag_px_size), Color(0.0, 0.0, 0.0, 0.55), true)
	_drag_overlay.draw_rect(r, Color(0.08, 0.11, 0.15, 0.94), true)
	_drag_overlay.draw_rect(Rect2(r.position + Vector2(0.5, 0.5), r.size - Vector2.ONE), border_col, false, 1.5)

	var sprite_sz := clampf(minf(r.size.x, r.size.y - 12.0), 18.0, 56.0)
	var sp_center := Vector2(r.position.x + r.size.x * 0.5, r.position.y + (r.size.y - 10.0) * 0.5)
	_drag_overlay.draw_set_transform(sp_center, float(_drag_rot) * PI * 0.5, Vector2.ONE)
	Tiles.draw_at_subtile(_drag_overlay, str(_drag_item.get("sprite", _drag_item.get("id", ""))),
		Vector2(-sprite_sz * 0.5, -sprite_sz * 0.5), sprite_sz)
	_drag_overlay.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

	if _ui_font != null:
		_drag_overlay.draw_string(_ui_font, Vector2(r.position.x + 3.0, r.end.y - 3.0),
			str(_drag_item.get("name", "")), HORIZONTAL_ALIGNMENT_LEFT, r.size.x - 6.0, 10, COL_TEXT)
		var hint := "[R/滚轮 旋转] [Alt 取消吸附]"
		_drag_overlay.draw_string(_ui_font, Vector2(r.position.x, r.end.y + 12.0),
			hint, HORIZONTAL_ALIGNMENT_LEFT, 220.0, 10, COL_CYAN)


# ==============================================================================
# Input Routing
# ==============================================================================

func has_pointer_capture(viewport_pos: Vector2) -> bool:
	if not desktop_enabled or not visible:
		return false
	if _drag_active:
		return true
	if _taskbar_panel != null and _taskbar_panel.visible and _taskbar_panel.get_global_rect().has_point(viewport_pos):
		return true
	for child in _windows_layer.get_children():
		if child is FloatWindow and child.visible:
			if (child as FloatWindow).get_global_rect().has_point(viewport_pos):
				return true
	return false


func handle_host_input(event: InputEvent) -> bool:
	if not desktop_enabled or not visible:
		return false
	if not _drag_active:
		return false

	if event is InputEventMouseMotion:
		_update_drag_hover(get_global_mouse_position())
		_drag_overlay.queue_redraw()
		return true
	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event
		if mb.button_index == MOUSE_BUTTON_LEFT and not mb.pressed:
			_finish_drag(get_global_mouse_position())
			return true
		if mb.button_index == MOUSE_BUTTON_RIGHT and mb.pressed:
			_cancel_drag()
			return true
		if mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			_rotate_active_drag(1)
			return true
		if mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_rotate_active_drag(-1)
			return true
		return true
	if event is InputEventKey:
		var kev: InputEventKey = event
		if kev.pressed:
			if kev.keycode == KEY_R:
				_rotate_active_drag(1)
				return true
			if kev.keycode == KEY_ESCAPE:
				_cancel_drag()
				return true
	return false


# ==============================================================================
# Layout Persistence (user_data/cecp_window_layout.json & cecp_bag_layouts.json)
# ==============================================================================

func _win_layout_path() -> String:
	return _user_dir.path_join("cecp_window_layout.json") if not _user_dir.is_empty() else ""


func _bag_layout_path() -> String:
	return _user_dir.path_join("cecp_bag_layouts.json") if not _user_dir.is_empty() else ""


func _load_layouts() -> void:
	var wp := _win_layout_path()
	if not wp.is_empty() and FileAccess.file_exists(wp):
		var parsed = JSON.parse_string(FileAccess.get_file_as_string(wp))
		if parsed is Dictionary:
			_win_layout_store = parsed
	var bp := _bag_layout_path()
	if not bp.is_empty() and FileAccess.file_exists(bp):
		var parsed2 = JSON.parse_string(FileAccess.get_file_as_string(bp))
		if parsed2 is Dictionary:
			_bag_layout_store = parsed2


func _save_window_layouts() -> void:
	var wp := _win_layout_path()
	if wp.is_empty():
		return
	var out: Dictionary = {}
	for wid in _windows:
		out[wid] = (_windows[wid] as FloatWindow).serialize_state()
	_win_layout_store = out
	var f := FileAccess.open(wp, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(out, "\t"))
		f.close()


func _save_bag_layouts() -> void:
	var bp := _bag_layout_path()
	if bp.is_empty():
		return
	var f := FileAccess.open(bp, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(_bag_layout_store, "\t"))
		f.close()


func _default_layout_dict() -> Dictionary:
	var vw := maxf(960.0, size.x)
	var vh := maxf(540.0, size.y - TASKBAR_H)
	var right_w := 256.0
	var right_x := maxf(300.0, vw - right_w - 8.0)
	return {
		"minimap": {"x": 8.0, "y": 8.0, "w": 176.0, "h": 196.0, "open": true, "collapsed": false, "locked": false},
		"status":  {"x": 8.0, "y": 212.0, "w": 248.0, "h": 246.0, "open": true, "collapsed": false, "locked": false},
		"log":     {"x": 8.0, "y": maxf(466.0, vh - 172.0), "w": 360.0, "h": 164.0, "open": true, "collapsed": false, "locked": false},
		"attrs":   {"x": right_x, "y": 8.0, "w": right_w, "h": 156.0, "open": true, "collapsed": false, "locked": false},
		"env":     {"x": right_x, "y": 172.0, "w": right_w, "h": 134.0, "open": true, "collapsed": false, "locked": false},
		"compass": {"x": right_x, "y": 314.0, "w": right_w, "h": 146.0, "open": true, "collapsed": false, "locked": false},
		"equip":   {"x": maxf(268.0, right_x - 296.0), "y": 8.0, "w": 288.0, "h": 348.0, "open": false, "collapsed": false, "locked": false},
		"ground":  {"x": maxf(268.0, right_x - 338.0), "y": maxf(364.0, vh - 278.0), "w": 330.0, "h": 270.0, "open": false, "collapsed": false, "locked": false},
	}


func _apply_saved_or_default_window_states() -> void:
	var defs := _default_layout_dict()
	if _win_layout_store.is_empty():
		for wid in _windows:
			if defs.has(wid):
				(_windows[wid] as FloatWindow).apply_state(defs[wid])
		_sync_taskbar_states()
		return
	for wid in _windows:
		var w: FloatWindow = _windows[wid]
		if _win_layout_store.has(wid) and _win_layout_store[wid] is Dictionary:
			w.apply_state(_win_layout_store[wid])
		elif defs.has(wid):
			w.apply_state(defs[wid])
	_sync_taskbar_states()


func reset_default_layout() -> void:
	var defs := _default_layout_dict()
	for wid in _windows:
		if defs.has(wid):
			(_windows[wid] as FloatWindow).apply_state(defs[wid])
	_save_window_layouts()
	_sync_taskbar_states()
	_show_feedback(true, "已恢复默认 CCB 模块化桌面排版")
