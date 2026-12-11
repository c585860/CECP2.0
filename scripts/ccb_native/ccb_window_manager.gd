extends Control

# Authentic CCB-style Modular Free-Floating Desktop & Mode B Spatial Organizer Manager.
# - Breaks CCB's monolithic sidebar into 8 independent draggable/resizable/collapsible/lockable modules:
#   [小地图] [生命] [属性] [环境] [罗盘] [日志] [装备] [地面]
# - Dynamic multi-pocket spatial container windows (with [全部] + per-pocket tabs & auto-pocket routing).
# - Direct drag-into-[+] sub-container icon support.
# - ZERO sound effects (strict user requirement).

signal ccb_command_requested(key_code: int, key_text: String)
signal reset_hosted_windows_requested()
signal ui_theme_changed()

const FloatWindow = preload("res://scripts/ccb_native/ccb_float_window.gd")
const SpatialTray = preload("res://scripts/ccb_native/ccb_spatial_tray.gd")
const VUI = preload("res://scripts/ccb_vanilla_theme.gd")
const Tiles = preload("res://scripts/undead_tiles.gd")

const INV_ACT_TRANSFER_POCKET := 1
const INV_ACT_DROP_GROUND     := 2
const INV_ACT_WIELD           := 3
const INV_ACT_WEAR            := 4
const INV_ACT_TAKEOFF         := 5
const INV_ACT_TRANSFER_VEH    := 6
const INV_ACT_REFRESH         := 7
const INV_ACT_USE             := 8
const INV_ACT_EAT             := 9
const INV_ACT_READ            := 10
const INV_ACT_RELOAD          := 11
const INV_ACT_UNLOAD          := 12
const INV_ACT_THROW           := 13
const INV_ACT_DISASSEMBLE     := 14
const INV_ACT_FAVORITE        := 15
const INV_ACT_PICKUP_AUTO     := 16
const INV_ACT_INSPECT         := 17

const SRC_WIELDED := 0
const SRC_WORN    := 1
const SRC_POCKET  := 2
const SRC_GROUND  := 3
const SRC_VEHICLE := 4

const TASKBAR_H := 24.0

const COL_BG := Color(0.02, 0.02, 0.03, 0.96)
const COL_BORDER := Color(0.38, 0.40, 0.45, 1.0)
const COL_CYAN := Color(0.31, 0.90, 0.98, 1.0)
const COL_GREEN := Color(0.26, 0.90, 0.34, 1.0)
const COL_YELLOW := Color(0.98, 0.86, 0.25, 1.0)
const COL_RED := Color(0.96, 0.28, 0.28, 1.0)
const COL_TEXT := Color(0.90, 0.92, 0.95, 1.0)
const COL_DIM := Color(0.55, 0.58, 0.62, 1.0)

var desktop_enabled := true
var hud_hidden := false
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
var _log_filter := "all"
var _log_filter_btns: Dictionary = {}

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

# 9. Native Character Sheet module (char_sheet)
var _char_tab := "parts" # "parts" | "skills" | "traits" | "effects"
var _char_tab_btns: Dictionary = {}
var _char_summary_lbl: Label
var _char_body_vbox: VBoxContainer

# 10. Native Armor Layers module (armor_layers)
var _armor_summary_lbl: Label
var _armor_list_vbox: VBoxContainer

# 11. Unified Window Hub & UI Theme Customizer (window_hub)
var _hub_module_btns: Dictionary = {}
var _hub_hp_mode_btns: Dictionary = {}
var _theme_pri_picker: ColorPickerButton
var _theme_sec_picker: ColorPickerButton

# 14. Native Vehicle Dashboard / Speedometer module (vehicle_hud)
var _vehicle_canvas: Control
var _vehicle_hud_data: Dictionary = {}
var _vehicle_was_active := false

# 12. Permanent Native Mouse View module (mouse_view — replaces blinking vanilla live_view!)
var _mv_scroll: ScrollContainer
var _mv_vbox: VBoxContainer
var _mv_last_sig := ""

# 13. Independent Draggable Native Item Detail Window (item_detail)
var _detail_icon_ctrl: Control
var _detail_name_lbl: Label
var _detail_meta_lbl: Label
var _detail_rtl: RichTextLabel
var _detail_actions_flow: HFlowContainer
var _detail_item_handle := ""
var _detail_item_sprite := ""
var _detail_item_name := ""
var _last_inspect_seq := 0

# Unified in-viewport right-click context menu (exact cursor pos, live hotkeys, 1-click switch!)
var _ctx_panel: PanelContainer
var _ctx_vbox: VBoxContainer
var _ctx_item: Dictionary = {}
var _ctx_source := ""
var _ctx_tray: SpatialTray = null
var _ctx_entry_idx := -1
var _ctx_entries: Array[Dictionary] = []
var _ctx_sel_idx := 0
var _hovered_item: Dictionary = {}
var _hovered_tray: SpatialTray = null
var _selected_item: Dictionary = {}
var _inv_search_edit: LineEdit
var _ground_pickup_all_btn: Button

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
	VUI.load_ui_colors(_user_dir)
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

	_ctx_panel = PanelContainer.new()
	_ctx_panel.visible = false
	_ctx_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_ctx_vbox = VBoxContainer.new()
	_ctx_vbox.add_theme_constant_override("separation", 1)
	_ctx_panel.add_child(_ctx_vbox)
	add_child(_ctx_panel)
	_style_ctx_panel()

	set_process(true)


func set_engine(p_engine: RefCounted) -> void:
	_engine = p_engine


func set_user_dir(p_user_dir: String) -> void:
	if p_user_dir != _user_dir and not p_user_dir.is_empty():
		_user_dir = p_user_dir
		VUI.load_ui_colors(_user_dir)
		_load_layouts()
		apply_theme_colors()


func is_minimap_window_active() -> bool:
	if not desktop_enabled or hud_hidden or not visible:
		return false
	var w: FloatWindow = _windows.get("minimap")
	return w != null and w.visible


func update_terminal_frame(_term_frame: Dictionary, _cw: int, _ch: int) -> void:
	# Modular HUD windows pull structured live data directly from C++ bridge_inventory.cpp!
	pass


func toggle_desktop_mode() -> bool:
	# Unified Free-Window Desktop is ALWAYS primary (no fallback to legacy fixed sidebar).
	# F6 toggles clean HUD visibility for unobstructed map view.
	hud_hidden = not hud_hidden
	visible = desktop_enabled and not hud_hidden
	if visible:
		_refresh_from_engine(true)
		_sync_taskbar_states()
	else:
		_cancel_drag()
	return not hud_hidden


func set_desktop_enabled(en: bool) -> void:
	desktop_enabled = en
	visible = desktop_enabled and not hud_hidden
	if visible:
		_refresh_from_engine(true)
		_sync_taskbar_states()
	else:
		_cancel_drag()


func toggle_window_by_id(wid: String) -> bool:
	if not desktop_enabled:
		desktop_enabled = true
	if hud_hidden:
		hud_hidden = false
		visible = true
	_refresh_from_engine(true)
	_toggle_window(wid)
	var w: FloatWindow = _windows.get(wid)
	return w != null and w.visible


func toggle_minimap_window() -> bool:
	return toggle_window_by_id("minimap")


func is_backpack_organizer_open() -> bool:
	var weq: FloatWindow = _windows.get("equip")
	var wgnd: FloatWindow = _windows.get("ground")
	return (not _bag_windows.is_empty()) or (weq != null and weq.visible) or (wgnd != null and wgnd.visible)


func toggle_backpack_organizer() -> bool:
	if is_backpack_organizer_open() and not hud_hidden:
		_close_all_bag_windows()
		var weq: FloatWindow = _windows.get("equip")
		if weq != null:
			weq.visible = false
		var wgnd: FloatWindow = _windows.get("ground")
		if wgnd != null:
			wgnd.visible = false
		_sync_taskbar_states()
		_save_window_layouts()
		return false
	open_backpack_organizer()
	return true


func toggle_ground_window() -> bool:
	if not desktop_enabled:
		desktop_enabled = true
	if hud_hidden:
		hud_hidden = false
		visible = true
	_refresh_from_engine(true)
	var wgnd: FloatWindow = _windows.get("ground")
	if wgnd == null:
		return false
	if wgnd.visible:
		wgnd.visible = false
		_sync_taskbar_states()
		_save_window_layouts()
		return false
	# Auto-select first ground or vehicle tab that contains items if current selection is empty
	var g_arr: Array = _inv_data.get("ground", [])
	var v_arr: Array = _inv_data.get("vehicles", [])
	var cur_has_items := false
	for raw in g_arr:
		if raw is Dictionary:
			var g: Dictionary = raw
			var k := "gnd:%d,%d" % [int(g.get("dx", 0)), int(g.get("dy", 0))]
			if k == _ground_selected_key and ((g.get("items", []) as Array).size() > 0):
				cur_has_items = true
				break
	if not cur_has_items:
		for raw in g_arr:
			if raw is Dictionary and ((raw as Dictionary).get("items", []) as Array).size() > 0:
				var g: Dictionary = raw
				_ground_selected_key = "gnd:%d,%d" % [int(g.get("dx", 0)), int(g.get("dy", 0))]
				cur_has_items = true
				break
	if not cur_has_items:
		for raw in v_arr:
			if raw is Dictionary and ((raw as Dictionary).get("items", []) as Array).size() > 0:
				var v: Dictionary = raw
				_ground_selected_key = "veh:%d,%d,%d" % [int(v.get("dx", 0)), int(v.get("dy", 0)), int(v.get("part_idx", 0))]
				break
	_update_ground_window()
	_show_window("ground")
	_save_window_layouts()
	return true


func close_top_transient_window() -> bool:
	if not desktop_enabled or hud_hidden or not visible:
		return false
	# Close open item_detail, spatial bag windows, or transient panel windows
	var transient_ids := ["item_detail", "window_hub", "char_sheet", "armor_layers", "equip", "ground"]
	# First check the currently focused window if it's a bag or transient panel
	if _bag_windows.has(_focused_win_id):
		var bw: FloatWindow = _bag_windows[_focused_win_id]["win"]
		_bag_windows.erase(_focused_win_id)
		bw.queue_free()
		_sync_taskbar_states()
		return true
	if transient_ids.has(_focused_win_id):
		var fw: FloatWindow = _windows.get(_focused_win_id)
		if fw != null and fw.visible:
			fw.visible = false
			_sync_taskbar_states()
			_save_window_layouts()
			return true
	# Otherwise close top-most open bag window or transient panel in z-order
	var children := _windows_layer.get_children()
	for i in range(children.size() - 1, -1, -1):
		var ch := children[i]
		if not (ch is FloatWindow) or not ch.visible:
			continue
		var fw: FloatWindow = ch
		if _bag_windows.has(fw.win_id):
			_bag_windows.erase(fw.win_id)
			fw.queue_free()
			_sync_taskbar_states()
			return true
		if transient_ids.has(fw.win_id):
			fw.visible = false
			_sync_taskbar_states()
			_save_window_layouts()
			return true
	return false


func open_backpack_organizer() -> void:
	if not desktop_enabled:
		desktop_enabled = true
	hud_hidden = false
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
	if not desktop_enabled or hud_hidden:
		visible = false
		return
	var should_show := terrain_unoccluded
	if visible != should_show:
		visible = should_show
		if not should_show:
			close_context_menu()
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
	_update_char_sheet_window()
	_update_armor_layers_window()
	_update_vehicle_hud_window()
	_update_open_bag_windows()
	_update_item_detail_from_snapshot()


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
	# 1. Minimap module (keep nearest-neighbor sharp pixel rendering; allow shrinking down to 84x88!)
	var w_map := _create_window("minimap", "小地图", Rect2(8, 8, 176, 196), Vector2(84, 88), true, false)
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

	# 6. Message Log module (with category filter tabs: 全部 / 战斗 / 对话 / 物资)
	var w_log := _create_window("log", "消息日志", Rect2(8, 466, 360, 170), Vector2(230, 118))
	var log_root := VBoxContainer.new()
	log_root.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	log_root.size_flags_vertical = Control.SIZE_EXPAND_FILL
	log_root.add_theme_constant_override("separation", 3)
	w_log.get_body_host().add_child(log_root)

	var log_tab_row := HBoxContainer.new()
	log_tab_row.add_theme_constant_override("separation", 3)
	log_root.add_child(log_tab_row)
	for tab_spec in [["all", "全部"], ["combat", "战斗"], ["speech", "对话"], ["loot", "物资"]]:
		var tid := str(tab_spec[0])
		var tlbl := str(tab_spec[1])
		var tb := Button.new()
		tb.text = tlbl
		tb.focus_mode = Control.FOCUS_NONE
		tb.custom_minimum_size = Vector2(44, 20)
		_style_log_filter_btn(tb, tid == _log_filter)
		tb.pressed.connect(func():
			_log_filter = tid
			_log_last_sig = ""
			for k in _log_filter_btns:
				_style_log_filter_btn(_log_filter_btns[k], str(k) == _log_filter)
			_update_log_window())
		log_tab_row.add_child(tb)
		_log_filter_btns[tid] = tb

	_log_scroll = ScrollContainer.new()
	_log_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_log_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	log_root.add_child(_log_scroll)
	_log_vbox = VBoxContainer.new()
	_log_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_log_vbox.add_theme_constant_override("separation", 1)
	_log_scroll.add_child(_log_vbox)

	# 7. Equipment & Containers module
	var w_eq := _create_window("equip", "装备与容器", Rect2(716, 8, 290, 354), Vector2(236, 210))
	var eq_vbox := VBoxContainer.new()
	eq_vbox.add_theme_constant_override("separation", 5)
	w_eq.get_body_host().add_child(eq_vbox)

	var search_row := HBoxContainer.new()
	search_row.add_theme_constant_override("separation", 4)
	eq_vbox.add_child(search_row)
	_inv_search_edit = LineEdit.new()
	_inv_search_edit.placeholder_text = "搜索背包物品 (/ 或 f 聚焦 · Esc 清除)"
	_inv_search_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_inv_search_edit.clear_button_enabled = true
	if _ui_font != null:
		_inv_search_edit.add_theme_font_override("font", _ui_font)
	VUI.style_line_edit(_inv_search_edit)
	_inv_search_edit.add_theme_font_size_override("font_size", 11)
	_inv_search_edit.text_changed.connect(_on_inv_search_changed)
	search_row.add_child(_inv_search_edit)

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

	var g_top := HBoxContainer.new()
	g_top.add_theme_constant_override("separation", 4)
	g_vbox.add_child(g_top)

	var tab_scroll := ScrollContainer.new()
	tab_scroll.custom_minimum_size = Vector2(0.0, 24.0)
	tab_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tab_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	g_top.add_child(tab_scroll)

	_ground_tabs_hbox = HBoxContainer.new()
	_ground_tabs_hbox.add_theme_constant_override("separation", 4)
	tab_scroll.add_child(_ground_tabs_hbox)

	_ground_pickup_all_btn = _make_ccb_btn("全部收入背包", COL_GREEN)
	_ground_pickup_all_btn.tooltip_text = "将当前页签内的所有物品自动收入穿戴背包中"
	_ground_pickup_all_btn.pressed.connect(_pickup_all_ground_items)
	g_top.add_child(_ground_pickup_all_btn)

	_ground_tray = SpatialTray.new()
	_ground_tray.setup(_ui_font, _bag_layout_store, _pending_drop)
	_connect_tray_signals(_ground_tray)
	g_vbox.add_child(_ground_tray)

	# 9. Native Character Sheet module (部位/技能/特质与生化/状态)
	_build_char_sheet_window()

	# 10. Native Armor Layers module (穿戴分层/累赘/保暖/覆盖)
	_build_armor_layers_window()

	# 11. Unified Window Hub (全部自由窗口 + 全部托管原版功能窗口统一入口)
	_build_window_hub()

	# 12. Permanent Native Mouse View module (常驻可拖动/缩放的鼠标悬停方块详情窗)
	_build_mouse_view_window()

	# 13. Independent Draggable Native Item Detail Window (物品详细属性 + 快捷动作)
	_build_item_detail_window()

	# 14. Native Vehicle Dashboard / Speedometer module (驾驶载具时自动弹出的现代化仪表盘)
	_build_vehicle_hud_window()

	_apply_saved_or_default_window_states()


func _build_mouse_view_window() -> void:
	var w_mv := _create_window("mouse_view", "鼠标视图", Rect2(1014, 468, 258, 168), Vector2(104, 80))
	_mv_scroll = ScrollContainer.new()
	_mv_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_mv_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	w_mv.get_body_host().add_child(_mv_scroll)
	_mv_vbox = VBoxContainer.new()
	_mv_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_mv_vbox.add_theme_constant_override("separation", 2)
	_mv_scroll.add_child(_mv_vbox)
	var hint := Label.new()
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.text = "将鼠标移至地图方块，即可实时显示地形、家具、物品、怪物与光照信息。"
	_style_label(hint, 11, COL_DIM)
	_mv_vbox.add_child(hint)


func _build_item_detail_window() -> void:
	var w_det := _create_window("item_detail", "物品详情", Rect2(268, 64, 386, 446), Vector2(210, 190))
	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 5)
	w_det.get_body_host().add_child(root)

	var hdr := HBoxContainer.new()
	hdr.add_theme_constant_override("separation", 8)
	root.add_child(hdr)

	_detail_icon_ctrl = Control.new()
	_detail_icon_ctrl.custom_minimum_size = Vector2(36.0, 36.0)
	_detail_icon_ctrl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_detail_icon_ctrl.draw.connect(_draw_detail_icon)
	hdr.add_child(_detail_icon_ctrl)

	var hdr_txt := VBoxContainer.new()
	hdr_txt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hdr_txt.add_theme_constant_override("separation", 2)
	hdr.add_child(hdr_txt)

	_detail_name_lbl = Label.new()
	_detail_name_lbl.clip_text = true
	_detail_name_lbl.text = "未选择物品"
	if _ui_font != null:
		_detail_name_lbl.add_theme_font_override("font", VUI.interface_font_medium())
	_detail_name_lbl.add_theme_font_size_override("font_size", 13)
	_detail_name_lbl.add_theme_color_override("font_color", COL_CYAN)
	hdr_txt.add_child(_detail_name_lbl)

	_detail_meta_lbl = Label.new()
	_detail_meta_lbl.clip_text = true
	_detail_meta_lbl.text = "在物品栏悬停/选中物品后按 e 或右键 → 查看详细属性"
	_style_label(_detail_meta_lbl, 10, COL_DIM)
	hdr_txt.add_child(_detail_meta_lbl)

	var info_panel := _make_ccb_subpanel()
	info_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(info_panel)

	_detail_rtl = RichTextLabel.new()
	_detail_rtl.bbcode_enabled = true
	_detail_rtl.scroll_active = true
	_detail_rtl.selection_enabled = true
	_detail_rtl.fit_content = false
	_detail_rtl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_detail_rtl.size_flags_vertical = Control.SIZE_EXPAND_FILL
	if _ui_font != null:
		_detail_rtl.add_theme_font_override("normal_font", _ui_font)
		_detail_rtl.add_theme_font_override("bold_font", VUI.interface_font_bold())
	_detail_rtl.add_theme_font_size_override("normal_font_size", 11)
	_detail_rtl.add_theme_font_size_override("bold_font_size", 11)
	_detail_rtl.add_theme_color_override("default_color", COL_TEXT)
	info_panel.add_child(_detail_rtl)

	_detail_actions_flow = HFlowContainer.new()
	_detail_actions_flow.add_theme_constant_override("h_separation", 4)
	_detail_actions_flow.add_theme_constant_override("v_separation", 4)
	root.add_child(_detail_actions_flow)


func _build_vehicle_hud_window() -> void:
	var w_veh := _create_window("vehicle_hud", "载具仪表盘", Rect2(440, 514, 324, 138), Vector2(216, 104))
	_vehicle_canvas = Control.new()
	_vehicle_canvas.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_vehicle_canvas.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_vehicle_canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_vehicle_canvas.draw.connect(_draw_vehicle_canvas)
	w_veh.get_body_host().add_child(_vehicle_canvas)


func _update_vehicle_hud_window() -> void:
	var hud: Dictionary = _inv_data.get("hud", {})
	var veh_raw = hud.get("vehicle", {})
	var vd: Dictionary = veh_raw if (veh_raw is Dictionary) else {}
	_vehicle_hud_data = vd
	var active := bool(vd.get("active", false))
	var w_veh: FloatWindow = _windows.get("vehicle_hud")
	if w_veh != null:
		if active and not _vehicle_was_active:
			w_veh.visible = true
			if w_veh.is_collapsed:
				w_veh.set_collapsed(false)
			_sync_taskbar_states()
		elif not active and _vehicle_was_active:
			w_veh.visible = false
			_sync_taskbar_states()
		if active:
			var vname := str(vd.get("name", "载具"))
			w_veh.set_title_text("载具仪表盘", vname)
		else:
			w_veh.set_title_text("载具仪表盘", "")
	_vehicle_was_active = active
	if _vehicle_canvas != null:
		_vehicle_canvas.queue_redraw()


func _draw_vehicle_canvas() -> void:
	if _ui_font == null or _vehicle_canvas == null:
		return
	var sz := _vehicle_canvas.size
	var pri := VUI.accent_primary()
	var sec := VUI.accent_secondary()
	var active := bool(_vehicle_hud_data.get("active", false))
	if not active:
		_vehicle_canvas.draw_string(_ui_font, Vector2(8.0, 26.0), "当前未驾驶载具",
			HORIZONTAL_ALIGNMENT_LEFT, sz.x - 16.0, 12, COL_DIM)
		_vehicle_canvas.draw_string(_ui_font, Vector2(8.0, 46.0), "坐到驾驶位后按 ^ 操控载具，此处会自动亮起车速与仪表。",
			HORIZONTAL_ALIGNMENT_LEFT, sz.x - 16.0, 10, COL_DIM)
		return

	var spd := int(_vehicle_hud_data.get("speed", 0))
	var cruise := int(_vehicle_hud_data.get("cruise", 0))
	var safe_spd := maxi(1, int(_vehicle_hud_data.get("safe_speed", 60)))
	var max_spd := maxi(safe_spd, int(_vehicle_hud_data.get("max_speed", 100)))
	var unit := str(_vehicle_hud_data.get("unit", "km/h"))
	var skidding := bool(_vehicle_hud_data.get("skidding", false))
	var eng_on := bool(_vehicle_hud_data.get("engine_on", false))
	var lights_on := bool(_vehicle_hud_data.get("lights_on", false))
	var strain_pct := int(_vehicle_hud_data.get("strain_pct", 0))
	var az := str(_vehicle_hud_data.get("azimuth", "N"))
	var hdg := int(_vehicle_hud_data.get("heading_deg", 0))
	var fuel_pct := int(_vehicle_hud_data.get("fuel_pct", -1))
	var bat_pct := int(_vehicle_hud_data.get("battery_pct", -1))

	var spd_col := pri
	if skidding or strain_pct >= 35:
		spd_col = COL_RED
	elif strain_pct > 0:
		spd_col = COL_YELLOW
	elif spd == 0:
		spd_col = COL_TEXT

	# Row 1: Big digital speedometer + cruise + status badges
	var bold_f := VUI.interface_font_bold()
	var spd_str := "%d" % spd
	_vehicle_canvas.draw_string(bold_f, Vector2(8.0, 31.0), spd_str, HORIZONTAL_ALIGNMENT_LEFT, 96.0, 26, spd_col)
	var unit_x := 8.0 + bold_f.get_string_size(spd_str, HORIZONTAL_ALIGNMENT_LEFT, -1.0, 26).x + 5.0
	_vehicle_canvas.draw_string(_ui_font, Vector2(unit_x, 29.0), unit, HORIZONTAL_ALIGNMENT_LEFT, 52.0, 11, COL_DIM)

	# Right side: cruise target + heading + skidding alert
	var right_x := maxf(unit_x + 42.0, sz.x * 0.44)
	var right_w := maxf(40.0, sz.x - right_x - 6.0)
	var cr_col := COL_YELLOW if cruise != spd else pri
	var cr_txt := "巡航目标: %d %s" % [cruise, unit]
	_vehicle_canvas.draw_string(_ui_font, Vector2(right_x, 15.0), cr_txt, HORIZONTAL_ALIGNMENT_LEFT, right_w, 11, cr_col)
	var hdg_txt := "航向: %s (%d°)" % [az, hdg]
	if skidding:
		hdg_txt = "⚠ 打滑失控!  " + hdg_txt
	_vehicle_canvas.draw_string(_ui_font, Vector2(right_x, 31.0), hdg_txt, HORIZONTAL_ALIGNMENT_LEFT, right_w, 10,
		COL_RED if skidding else COL_TEXT)

	# Row 2: Visual speed bar (0..max_spd) with safe_speed tick & cruise target marker!
	var bar_x := 8.0
	var bar_y := 44.0
	var bar_w := maxf(60.0, sz.x - 16.0)
	var bar_h := 12.0
	_vehicle_canvas.draw_rect(Rect2(bar_x, bar_y, bar_w, bar_h), Color(0.06, 0.08, 0.10, 1.0), true)
	var spd_ratio := clampf(absf(float(spd)) / float(max_spd), 0.0, 1.0)
	if spd_ratio > 0.005:
		_vehicle_canvas.draw_rect(Rect2(bar_x + 1.0, bar_y + 1.0, (bar_w - 2.0) * spd_ratio, bar_h - 2.0), spd_col, true)
	# Safe speed vertical notch
	var safe_x := bar_x + clampf(float(safe_spd) / float(max_spd), 0.05, 0.98) * bar_w
	_vehicle_canvas.draw_line(Vector2(safe_x, bar_y - 2.0), Vector2(safe_x, bar_y + bar_h + 2.0), COL_YELLOW, 1.5)
	# Cruise velocity target triangle pointer
	if cruise != 0:
		var cr_x := bar_x + clampf(absf(float(cruise)) / float(max_spd), 0.0, 1.0) * bar_w
		var tri := PackedVector2Array([
			Vector2(cr_x, bar_y - 1.0),
			Vector2(cr_x - 4.0, bar_y - 6.0),
			Vector2(cr_x + 4.0, bar_y - 6.0),
		])
		_vehicle_canvas.draw_colored_polygon(tri, Color(1.0, 0.94, 0.40, 0.95))
	_vehicle_canvas.draw_rect(Rect2(bar_x, bar_y, bar_w, bar_h), Color(sec.r, sec.g, sec.b, 0.85), false, 1.0)

	# Row 3: Status indicators (Engine / Headlights / Safe speed)
	var r3_y := 71.0
	var eng_s := "引擎:运行" if eng_on else "引擎:熄火"
	var lgt_s := "车灯:开" if lights_on else "车灯:关"
	var safe_s := "安全:%d%s" % [safe_spd, unit]
	_vehicle_canvas.draw_string(_ui_font, Vector2(8.0, r3_y), eng_s, HORIZONTAL_ALIGNMENT_LEFT, 74.0, 10, COL_GREEN if eng_on else COL_DIM)
	_vehicle_canvas.draw_string(_ui_font, Vector2(82.0, r3_y), lgt_s, HORIZONTAL_ALIGNMENT_LEFT, 60.0, 10, COL_YELLOW if lights_on else COL_DIM)
	_vehicle_canvas.draw_string(_ui_font, Vector2(144.0, r3_y), safe_s, HORIZONTAL_ALIGNMENT_RIGHT, maxf(60.0, sz.x - 152.0), 10, COL_DIM)

	# Row 4: Fuel & Battery mini bars
	var r4_y := 80.0
	var draw_gauge := func(gx: float, gw: float, lbl: String, pct: int, default_col: Color):
		var col := COL_RED if pct < 15 else (COL_YELLOW if pct < 35 else default_col)
		var txt := "%s %d%%" % [lbl, pct] if pct >= 0 else "%s --" % lbl
		_vehicle_canvas.draw_string(_ui_font, Vector2(gx, r4_y + 10.0), txt, HORIZONTAL_ALIGNMENT_LEFT, gw, 10, col if pct >= 0 else COL_DIM)
		var by := r4_y + 13.0
		_vehicle_canvas.draw_rect(Rect2(gx, by, gw, 6.0), Color(0.06, 0.08, 0.10, 1.0), true)
		if pct > 0:
			_vehicle_canvas.draw_rect(Rect2(gx + 1.0, by + 1.0, (gw - 2.0) * (float(pct) / 100.0), 4.0), col, true)
		_vehicle_canvas.draw_rect(Rect2(gx, by, gw, 6.0), Color(sec.r, sec.g, sec.b, 0.7), false, 1.0)

	var half_g := (bar_w - 10.0) * 0.5
	draw_gauge.call(bar_x, half_g, "燃油", fuel_pct, COL_GREEN)
	draw_gauge.call(bar_x + half_g + 10.0, half_g, "电量", bat_pct, COL_CYAN)


func _sync_hp_mode_buttons() -> void:
	var cur := VUI.get_hp_bar_mode()
	var pri := VUI.accent_primary()
	var sec := VUI.accent_secondary()
	for mid_v in _hub_hp_mode_btns:
		var mid := str(mid_v)
		var btn: Button = _hub_hp_mode_btns[mid_v]
		var active := (mid == cur)
		var sb := btn.get_theme_stylebox("normal").duplicate() as StyleBoxFlat
		sb.border_color = pri if active else Color(sec.r * 0.72, sec.g * 0.72, sec.b * 0.78, 0.90)
		sb.bg_color = VUI.button_active_bg() if active else Color(0.05, 0.06, 0.08, 1.0)
		btn.add_theme_stylebox_override("normal", sb)
		btn.add_theme_color_override("font_color", pri if active else COL_TEXT)


func _draw_detail_icon() -> void:
	if _detail_icon_ctrl == null:
		return
	var sz := _detail_icon_ctrl.size
	_detail_icon_ctrl.draw_rect(Rect2(Vector2.ZERO, sz), Color(0.05, 0.06, 0.08, 1.0), true)
	_detail_icon_ctrl.draw_rect(Rect2(0.5, 0.5, sz.x - 1.0, sz.y - 1.0), VUI.accent_secondary(), false, 1.0)
	if not _detail_item_sprite.is_empty():
		Tiles.draw_at_subtile(_detail_icon_ctrl, _detail_item_sprite, Vector2(3.0, 3.0), minf(sz.x, sz.y) - 6.0)


func _update_item_detail_from_snapshot() -> void:
	var insp: Dictionary = _inv_data.get("inspected", {})
	var iseq := int(insp.get("seq", 0))
	if iseq > _last_inspect_seq:
		_last_inspect_seq = iseq
		_detail_item_handle = str(insp.get("h", ""))
		_detail_item_name = str(insp.get("name", ""))
		_detail_item_sprite = str(insp.get("sprite", ""))
		if _detail_rtl != null:
			_detail_rtl.text = VUI.ccb_markup_to_bbcode(str(insp.get("info", "")))
			_detail_rtl.scroll_to_line(0)
		_refresh_item_detail_header_and_actions()
		_show_window("item_detail")
		return
	var w_det: FloatWindow = _windows.get("item_detail")
	if w_det != null and w_det.visible and not _detail_item_handle.is_empty():
		_refresh_item_detail_header_and_actions()


func _refresh_item_detail_header_and_actions() -> void:
	if _detail_name_lbl == null or _detail_actions_flow == null:
		return
	var live_it := _find_live_container(_detail_item_handle)
	var is_fav := bool(live_it.get("favorite", false)) if not live_it.is_empty() else false
	var disp_name := str(live_it.get("name", _detail_item_name)) if not live_it.is_empty() else _detail_item_name
	_detail_name_lbl.text = ("★ " if is_fav else "") + disp_name
	_detail_name_lbl.add_theme_color_override("font_color", COL_YELLOW if is_fav else VUI.accent_primary())
	if not live_it.is_empty():
		_detail_item_sprite = str(live_it.get("sprite", live_it.get("id", _detail_item_sprite)))
		var v_l := float(live_it.get("vol_ml", 0)) / 1000.0
		var w_kg := float(live_it.get("wt_g", 0)) / 1000.0
		var l_cm := float(live_it.get("len_mm", 0)) / 10.0
		var sk := int(live_it.get("source_kind", SRC_GROUND))
		var loc_txt := "手持" if sk == SRC_WIELDED else ("穿戴" if sk == SRC_WORN else ("背包" if sk == SRC_POCKET else ("载具" if sk == SRC_VEHICLE else "地面")))
		_detail_meta_lbl.text = "位置: %s  |  容积 %.3fL  |  重量 %.3fkg  |  长度 %.0fcm" % [loc_txt, v_l, w_kg, l_cm]
	else:
		_detail_meta_lbl.text = "物品已不在当前视野或已消耗"
	if _detail_icon_ctrl != null:
		_detail_icon_ctrl.queue_redraw()

	for ch in _detail_actions_flow.get_children():
		ch.queue_free()
	if live_it.is_empty():
		return

	var sk := int(live_it.get("source_kind", SRC_GROUND))
	var add_btn := func(lbl: String, act: String, col: Color):
		var b := _make_ccb_btn(lbl, col)
		var it_cap := live_it
		b.pressed.connect(func(): _perform_item_action(act, it_cap))
		_detail_actions_flow.add_child(b)

	if bool(live_it.get("is_container", false)) and (live_it.get("pockets", []) as Array).size() > 0:
		add_btn.call("打开隔层(Enter)", "open_container", COL_YELLOW)
	if bool(live_it.get("can_use", false)):
		add_btn.call("使用(a)", "use", COL_GREEN)
	if bool(live_it.get("can_eat", false)):
		add_btn.call("吃喝(E)", "eat", COL_GREEN)
	if bool(live_it.get("can_read", false)):
		add_btn.call("阅读(R)", "read", COL_CYAN)
	if bool(live_it.get("can_reload", false)):
		add_btn.call("装弹/充电(r)", "reload", COL_CYAN)
	if bool(live_it.get("can_unload", false)):
		add_btn.call("卸载(U)", "unload", COL_TEXT)
	if bool(live_it.get("can_disassemble", false)):
		add_btn.call("拆解(()", "disassemble", COL_YELLOW)
	if sk == SRC_GROUND or sk == SRC_VEHICLE:
		add_btn.call("收入背包(g)", "pickup_auto", COL_GREEN)
	if sk != SRC_WIELDED:
		add_btn.call("手持(w)", "wield", COL_TEXT)
	if sk == SRC_WORN:
		add_btn.call("脱下(T)", "takeoff", COL_DIM)
	elif bool(live_it.get("is_armor", false)):
		add_btn.call("穿戴(W)", "wear", COL_TEXT)
	add_btn.call("投掷(t)", "throw", COL_TEXT)
	if sk != SRC_GROUND:
		add_btn.call("丢弃(d)", "drop", COL_RED)
	add_btn.call("取消收藏(*)" if is_fav else "收藏(*)", "favorite", COL_YELLOW)


func _on_inv_search_changed(q: String) -> void:
	if _ground_tray != null:
		_ground_tray.set_filter_query(q)
	for bkey in _bag_windows:
		var t: SpatialTray = _bag_windows[bkey]["tray"]
		if t != null:
			t.set_filter_query(q)
	_update_equip_window()


func _pickup_all_ground_items() -> void:
	if _ground_tray == null:
		return
	var items := _ground_tray.get_all_items()
	if items.is_empty():
		_show_feedback(false, "当前页签没有可拾取的物品")
		return
	var n := mini(items.size(), 64)
	for i in range(n):
		var h := str(items[i].get("h", ""))
		if not h.is_empty():
			_dispatch_inv_action(INV_ACT_PICKUP_AUTO, h, "", -1, 0, 0, -1)
	_show_feedback(true, "已尝试将 %d 件物品收入背包" % n)


func _style_ctx_panel() -> void:
	if _ctx_panel == null:
		return
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.025, 0.03, 0.04, 0.98)
	sb.border_color = VUI.accent_primary()
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(0)
	sb.content_margin_left = 4
	sb.content_margin_right = 4
	sb.content_margin_top = 4
	sb.content_margin_bottom = 4
	_ctx_panel.add_theme_stylebox_override("panel", sb)


func is_context_menu_open() -> bool:
	return _ctx_panel != null and _ctx_panel.visible


func close_context_menu() -> void:
	if _ctx_panel != null:
		_ctx_panel.visible = false
	_ctx_entries.clear()
	_ctx_item = {}
	_ctx_tray = null
	_ctx_entry_idx = -1


func _sync_ctx_highlight() -> void:
	var pri := VUI.accent_primary()
	var act_bg := VUI.button_hover_bg()
	for i in range(_ctx_entries.size()):
		var btn: Button = _ctx_entries[i]["btn"]
		var is_sel := (i == _ctx_sel_idx)
		var sb := StyleBoxFlat.new()
		sb.bg_color = act_bg if is_sel else Color(0.0, 0.0, 0.0, 0.0)
		sb.border_color = pri if is_sel else Color(0.0, 0.0, 0.0, 0.0)
		sb.set_border_width_all(1 if is_sel else 0)
		sb.set_corner_radius_all(0)
		sb.content_margin_left = 7
		sb.content_margin_right = 8
		sb.content_margin_top = 3
		sb.content_margin_bottom = 3
		btn.add_theme_stylebox_override("normal", sb)
		btn.add_theme_stylebox_override("hover", sb)
		btn.add_theme_stylebox_override("pressed", sb)
		btn.add_theme_color_override("font_color", Color.WHITE if is_sel else COL_TEXT)


func _execute_ctx_action(action: String) -> void:
	var it := _ctx_item
	var tray := _ctx_tray
	var eidx := _ctx_entry_idx
	close_context_menu()
	if it.is_empty():
		return
	if action == "rotate_90":
		if tray != null:
			tray.rotate_entry_in_place(eidx)
		return
	_perform_item_action(action, it)


func open_item_context_menu(it: Dictionary, source_kind: String, tray: SpatialTray,
		entry_idx: int, global_pos: Vector2) -> void:
	if _ctx_panel == null or _ctx_vbox == null or it.is_empty():
		return
	_ctx_item = it
	_ctx_source = source_kind
	_ctx_tray = tray
	_ctx_entry_idx = entry_idx
	_selected_item = it
	_ctx_entries.clear()
	_style_ctx_panel()

	for ch in _ctx_vbox.get_children():
		ch.queue_free()

	# Crisp item title header
	var hdr := Label.new()
	var nm_short := str(it.get("name", "物品"))
	if nm_short.length() > 24:
		nm_short = nm_short.substr(0, 23) + "…"
	hdr.text = ("★ " if bool(it.get("favorite", false)) else "") + nm_short
	_style_label(hdr, 11, VUI.accent_primary())
	hdr.custom_minimum_size = Vector2(168.0, 0.0)
	_ctx_vbox.add_child(hdr)
	_ctx_vbox.add_child(VUI.divider(VUI.accent_secondary()))

	var add_sep := func():
		_ctx_vbox.add_child(VUI.divider(Color(0.28, 0.32, 0.38, 0.85)))

	var add_entry := func(lbl: String, action: String, hotkey: String):
		var idx := _ctx_entries.size()
		var btn := Button.new()
		btn.text = lbl
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		btn.focus_mode = Control.FOCUS_NONE
		if _ui_font != null:
			btn.add_theme_font_override("font", _ui_font)
		btn.add_theme_font_size_override("font_size", 12)
		btn.custom_minimum_size = Vector2(168.0, 22.0)
		btn.mouse_entered.connect(func():
			_ctx_sel_idx = idx
			_sync_ctx_highlight())
		btn.pressed.connect(func():
			_execute_ctx_action(action))
		_ctx_vbox.add_child(btn)
		_ctx_entries.append({
			"action": action,
			"label": lbl,
			"hotkey": hotkey,
			"btn": btn,
		})

	add_entry.call("查看详细属性 (e)", "inspect", "e")
	if bool(it.get("is_container", false)) and (it.get("pockets", []) as Array).size() > 0:
		add_entry.call("打开容器隔层 (Enter)", "open_container", "Enter")

	var added_use := false
	if bool(it.get("can_use", false)):
		if not added_use: add_sep.call(); added_use = true
		add_entry.call("使用 / 激活 (a)", "use", "a")
	if bool(it.get("can_eat", false)):
		if not added_use: add_sep.call(); added_use = true
		add_entry.call("食用 / 饮用 (E)", "eat", "E")
	if bool(it.get("can_read", false)):
		if not added_use: add_sep.call(); added_use = true
		add_entry.call("阅读 (R)", "read", "R")
	if bool(it.get("can_reload", false)):
		if not added_use: add_sep.call(); added_use = true
		add_entry.call("装弹 / 充电 (r)", "reload", "r")
	if bool(it.get("can_unload", false)):
		if not added_use: add_sep.call(); added_use = true
		add_entry.call("卸载内容 (U)", "unload", "U")
	if bool(it.get("can_disassemble", false)):
		if not added_use: add_sep.call(); added_use = true
		add_entry.call("拆解 (()", "disassemble", "(")

	add_sep.call()
	if source_kind == "ground" or source_kind == "vehicle":
		add_entry.call("收入背包 (g)", "pickup_auto", "g")
	if source_kind != "wielded":
		add_entry.call("手持 (w)", "wield", "w")
	if source_kind == "worn":
		add_entry.call("脱下 (T)", "takeoff", "T")
	elif bool(it.get("is_armor", false)):
		add_entry.call("穿戴 (W)", "wear", "W")
	add_entry.call("投掷 (t)", "throw", "t")
	if source_kind != "ground" or (tray != null and (tray.ground_dx != 0 or tray.ground_dy != 0)):
		add_entry.call("丢弃到脚下 (d)", "drop", "d")

	add_sep.call()
	var is_fav := bool(it.get("favorite", false))
	add_entry.call("取消收藏 (*)" if is_fav else "收藏 (*)", "favorite", "*")
	if tray != null:
		add_entry.call("旋转 90° (0回合)", "rotate_90", "")

	_ctx_sel_idx = 0
	_sync_ctx_highlight()
	_ctx_panel.visible = true
	_ctx_panel.reset_size()
	var msz := _ctx_panel.get_combined_minimum_size()
	msz.x = maxf(msz.x, 182.0)
	var local_p := global_pos - global_position
	var max_w := maxf(200.0, size.x)
	var max_h := maxf(200.0, size.y - TASKBAR_H)
	var px := local_p.x + 4.0
	var py := local_p.y + 4.0
	if px + msz.x > max_w - 4.0:
		px = local_p.x - msz.x - 4.0
	if py + msz.y > max_h - 4.0:
		py = local_p.y - msz.y - 4.0
	px = clampf(px, 4.0, maxf(4.0, max_w - msz.x - 4.0))
	py = clampf(py, 4.0, maxf(4.0, max_h - msz.y - 4.0))
	_ctx_panel.position = Vector2(roundf(px), roundf(py))
	_ctx_panel.size = msz
	move_child(_ctx_panel, get_child_count() - 1)


func update_mouse_view_lines(lines: Array) -> void:
	if _mv_vbox == null or lines.is_empty():
		return
	var sig := ""
	for entry in lines:
		if entry is Dictionary:
			sig += str((entry as Dictionary).get("text", "")) + "\n"
	if sig == _mv_last_sig:
		return
	_mv_last_sig = sig
	for ch in _mv_vbox.get_children():
		ch.queue_free()
	for entry in lines:
		if not (entry is Dictionary):
			continue
		var d: Dictionary = entry
		var lbl := Label.new()
		lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		lbl.text = str(d.get("text", ""))
		var col: Color = d.get("color", COL_TEXT)
		_style_label(lbl, 11, col)
		_mv_vbox.add_child(lbl)


func _build_char_sheet_window() -> void:
	var w_cs := _create_window("char_sheet", "角色总览", Rect2(268, 48, 412, 468), Vector2(310, 290))
	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 5)
	w_cs.get_body_host().add_child(root)

	_char_summary_lbl = Label.new()
	_char_summary_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_style_label(_char_summary_lbl, 11, COL_CYAN)
	root.add_child(_char_summary_lbl)

	var tabs := HBoxContainer.new()
	tabs.add_theme_constant_override("separation", 4)
	root.add_child(tabs)
	var tab_specs := [
		["parts", "部位与属性"],
		["skills", "技能"],
		["traits", "特质/生化"],
		["effects", "状态效果"],
	]
	for ts in tab_specs:
		var tid: String = ts[0]
		var tlbl: String = ts[1]
		var b := _make_ccb_btn(tlbl, COL_TEXT)
		b.pressed.connect(func():
			_char_tab = tid
			_sync_char_tab_buttons()
			_update_char_sheet_window())
		tabs.add_child(b)
		_char_tab_btns[tid] = b
	_sync_char_tab_buttons()

	var sub := _make_ccb_subpanel()
	sub.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(sub)

	var scroll := ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sub.add_child(scroll)

	_char_body_vbox = VBoxContainer.new()
	_char_body_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_char_body_vbox.add_theme_constant_override("separation", 4)
	scroll.add_child(_char_body_vbox)

	var foot := HBoxContainer.new()
	foot.add_theme_constant_override("separation", 6)
	root.add_child(foot)
	var b_vanilla := _make_ccb_btn("打开原版角色交互 (@)", COL_CYAN)
	b_vanilla.pressed.connect(func(): ccb_command_requested.emit(ord("@"), "@"))
	foot.add_child(b_vanilla)
	var b_bio := _make_ccb_btn("生化开关 (p)", COL_TEXT)
	b_bio.pressed.connect(func(): ccb_command_requested.emit(ord("p"), "p"))
	foot.add_child(b_bio)
	var b_mut := _make_ccb_btn("变异 ([)", COL_TEXT)
	b_mut.pressed.connect(func(): ccb_command_requested.emit(ord("["), "["))
	foot.add_child(b_mut)


func _sync_char_tab_buttons() -> void:
	for tid_v in _char_tab_btns:
		var tid := str(tid_v)
		var btn: Button = _char_tab_btns[tid_v]
		var active: bool = (tid == _char_tab)
		var sb := btn.get_theme_stylebox("normal").duplicate() as StyleBoxFlat
		sb.border_color = COL_CYAN if active else Color(0.30, 0.32, 0.36, 1.0)
		sb.bg_color = Color(0.06, 0.16, 0.21, 1.0) if active else Color(0.05, 0.06, 0.08, 1.0)
		btn.add_theme_stylebox_override("normal", sb)
		btn.add_theme_color_override("font_color", COL_CYAN if active else COL_TEXT)


func _build_armor_layers_window() -> void:
	var w_arm := _create_window("armor_layers", "装备层级与负重", Rect2(320, 72, 420, 420), Vector2(310, 260))
	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 5)
	w_arm.get_body_host().add_child(root)

	_armor_summary_lbl = Label.new()
	_armor_summary_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_style_label(_armor_summary_lbl, 11, COL_CYAN)
	root.add_child(_armor_summary_lbl)

	var sub := _make_ccb_subpanel()
	sub.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(sub)

	var scroll := ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sub.add_child(scroll)

	_armor_list_vbox = VBoxContainer.new()
	_armor_list_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_armor_list_vbox.add_theme_constant_override("separation", 4)
	scroll.add_child(_armor_list_vbox)

	var foot := HBoxContainer.new()
	foot.add_theme_constant_override("separation", 6)
	root.add_child(foot)
	var b_sort := _make_ccb_btn("打开原版层级排序 (+)", COL_CYAN)
	b_sort.pressed.connect(func(): ccb_command_requested.emit(ord("+"), "+"))
	foot.add_child(b_sort)
	var b_bag := _make_ccb_btn("整理背包 (i/F5)", COL_GREEN)
	b_bag.pressed.connect(open_backpack_organizer)
	foot.add_child(b_bag)


func _build_window_hub() -> void:
	var w_hub := _create_window("window_hub", "窗口中心 · 统一自由窗口与配色", Rect2(270, 44, 560, 490), Vector2(420, 360))
	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 6)
	w_hub.get_body_host().add_child(root)

	var scroll := ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(scroll)

	var body := VBoxContainer.new()
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 8)
	scroll.add_child(body)

	var hdr1 := Label.new()
	hdr1.text = "一、自由桌面模块（可同时多开 / 任意拖动 / 锁定 / 记忆位置）"
	hdr1.add_theme_font_override("font", VUI.interface_font_medium())
	hdr1.add_theme_font_size_override("font_size", VUI.FONT_SIZE_BODY)
	hdr1.add_theme_color_override("font_color", COL_CYAN)
	body.add_child(hdr1)

	var g1 := GridContainer.new()
	g1.columns = 4
	g1.add_theme_constant_override("h_separation", 6)
	g1.add_theme_constant_override("v_separation", 5)
	body.add_child(g1)

	var mod_specs := [
		["minimap", "小地图 (F9)"],
		["status", "生命与状态"],
		["attrs", "属性与战斗"],
		["env", "环境与时间"],
		["compass", "罗盘与周围"],
		["mouse_view", "鼠标视图"],
		["log", "消息日志"],
		["equip", "装备与容器"],
		["ground", "周围地面/载具"],
		["char_sheet", "角色总览"],
		["armor_layers", "装备层级"],
		["vehicle_hud", "载具仪表盘"],
	]
	for ms in mod_specs:
		var wid: String = ms[0]
		var wlbl: String = ms[1]
		var b := _make_ccb_btn(wlbl, COL_TEXT)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.pressed.connect(func(): _toggle_window(wid))
		g1.add_child(b)
		_hub_module_btns[wid] = b

	var b_org := _make_ccb_btn("模式B 自由背包 (i/F5)", COL_GREEN)
	b_org.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b_org.pressed.connect(func():
		open_backpack_organizer()
		var wh: FloatWindow = _windows.get("window_hub")
		if wh != null:
			wh.visible = false
			_sync_taskbar_states())
	g1.add_child(b_org)

	var hdr2 := Label.new()
	hdr2.text = "二、核心功能窗口（统一自由窗口壳打开，标题栏拖动 / [X] 关闭）"
	hdr2.add_theme_font_override("font", VUI.interface_font_medium())
	hdr2.add_theme_font_size_override("font_size", VUI.FONT_SIZE_BODY)
	hdr2.add_theme_color_override("font_color", COL_YELLOW)
	body.add_child(hdr2)

	var g2 := GridContainer.new()
	g2.columns = 4
	g2.add_theme_constant_override("h_separation", 6)
	g2.add_theme_constant_override("v_separation", 5)
	body.add_child(g2)

	var fn_specs := [
		["制作 (&)", ord("&"), "&"],
		["建造 (*)", ord("*"), "*"],
		["附近列表 (V)", ord("V"), "V"],
		["区域管理 (Y)", ord("Y"), "Y"],
		["变异 ([)", ord("["), "["],
		["生化插件 (p)", ord("p"), "p"],
		["大地图 (m)", ord("m"), "m"],
		["高级物品栏 (/)", ord("/"), "/"],
		["原版角色 (@)", ord("@"), "@"],
		["装备排序 (+)", ord("+"), "+"],
		["任务日志 (M)", ord("M"), "M"],
		["士气面板 (v)", ord("v"), "v"],
		["阵营关系 (#)", ord("#"), "#"],
		["成就/击杀 ())", ord(")"), ")"],
		["查看周围 (;)", ord(";"), ";"],
		["系统/设置 (Esc)", 27, ""],
	]
	for fs in fn_specs:
		var lbl: String = fs[0]
		var kc: int = fs[1]
		var kt: String = fs[2]
		var b := _make_ccb_btn(lbl, COL_TEXT)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.pressed.connect(func():
			var wh: FloatWindow = _windows.get("window_hub")
			if wh != null:
				wh.visible = false
				_sync_taskbar_states()
			ccb_command_requested.emit(kc, kt))
		g2.add_child(b)

	# --- Section 3: Customizable Window UI Primary & Secondary Colors ---
	var hdr3 := Label.new()
	hdr3.text = "三、窗口 UI 配色设置（主色调 / 副色调 · 实时生效并自动保存）"
	hdr3.add_theme_font_override("font", VUI.interface_font_medium())
	hdr3.add_theme_font_size_override("font_size", VUI.FONT_SIZE_BODY)
	hdr3.add_theme_color_override("font_color", COL_CYAN)
	body.add_child(hdr3)

	var picker_row := HBoxContainer.new()
	picker_row.add_theme_constant_override("separation", 8)
	body.add_child(picker_row)

	var l_pri := Label.new()
	l_pri.text = "主色调:"
	_style_label(l_pri, 11, COL_TEXT)
	picker_row.add_child(l_pri)

	_theme_pri_picker = ColorPickerButton.new()
	_theme_pri_picker.edit_alpha = false
	_theme_pri_picker.color = VUI.accent_primary()
	_theme_pri_picker.custom_minimum_size = Vector2(56.0, 22.0)
	_theme_pri_picker.focus_mode = Control.FOCUS_NONE
	_theme_pri_picker.color_changed.connect(func(c: Color):
		VUI.set_ui_colors(c, VUI.accent_secondary(), _user_dir)
		apply_theme_colors())
	picker_row.add_child(_theme_pri_picker)

	var l_sec := Label.new()
	l_sec.text = "副色调:"
	_style_label(l_sec, 11, COL_TEXT)
	picker_row.add_child(l_sec)

	_theme_sec_picker = ColorPickerButton.new()
	_theme_sec_picker.edit_alpha = false
	_theme_sec_picker.color = VUI.accent_secondary()
	_theme_sec_picker.custom_minimum_size = Vector2(56.0, 22.0)
	_theme_sec_picker.focus_mode = Control.FOCUS_NONE
	_theme_sec_picker.color_changed.connect(func(c: Color):
		VUI.set_ui_colors(VUI.accent_primary(), c, _user_dir)
		apply_theme_colors())
	picker_row.add_child(_theme_sec_picker)

	var b_rst_col := _make_ccb_btn("恢复默认配色", COL_DIM)
	b_rst_col.pressed.connect(func():
		VUI.reset_ui_colors(_user_dir)
		apply_theme_colors()
		_show_feedback(true, "已恢复默认赛博青蓝窗口配色"))
	picker_row.add_child(b_rst_col)

	var preset_row := HBoxContainer.new()
	preset_row.add_theme_constant_override("separation", 5)
	body.add_child(preset_row)
	for raw_pr in VUI.UI_THEME_PRESETS:
		var pr: Dictionary = raw_pr
		var pname: String = str(pr["name"])
		var pcol: Color = pr["primary"]
		var scol: Color = pr["secondary"]
		var pb := _make_ccb_btn(pname, pcol)
		pb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		pb.pressed.connect(func():
			VUI.set_ui_colors(pcol, scol, _user_dir)
			apply_theme_colors()
			_show_feedback(true, "已切换窗口主题：%s" % pname))
		preset_row.add_child(pb)

	# --- Section 4: Combat Floating Damage & Monster HP Bar Display Mode ---
	var hdr4 := Label.new()
	hdr4.text = "四、战斗表现与怪物血条显示模式（受击自由飘字 + 现代化平滑扣血条）"
	hdr4.add_theme_font_override("font", VUI.interface_font_medium())
	hdr4.add_theme_font_size_override("font_size", VUI.FONT_SIZE_BODY)
	hdr4.add_theme_color_override("font_color", COL_YELLOW)
	body.add_child(hdr4)

	var hp_row := HBoxContainer.new()
	hp_row.add_theme_constant_override("separation", 5)
	body.add_child(hp_row)
	for raw_hm in VUI.HP_BAR_MODES:
		var m_id: String = str(raw_hm[0])
		var m_lbl: String = str(raw_hm[1])
		var hb := _make_ccb_btn(m_lbl, COL_TEXT)
		hb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		hb.pressed.connect(func():
			VUI.set_hp_bar_mode(m_id, _user_dir)
			_sync_hp_mode_buttons()
			ui_theme_changed.emit()
			_show_feedback(true, "怪物血条显示已切换：%s" % m_lbl))
		hp_row.add_child(hb)
		_hub_hp_mode_btns[m_id] = hb
	_sync_hp_mode_buttons()

	var foot := HBoxContainer.new()
	foot.add_theme_constant_override("separation", 6)
	root.add_child(foot)
	var b_rst_desk := _make_ccb_btn("重置桌面模块排版", COL_YELLOW)
	b_rst_desk.pressed.connect(reset_default_layout)
	foot.add_child(b_rst_desk)
	var b_rst_hosted := _make_ccb_btn("重置托管窗口位置", COL_DIM)
	b_rst_hosted.pressed.connect(func():
		reset_hosted_windows_requested.emit()
		_show_feedback(true, "已重置所有托管功能窗口位置"))
	foot.add_child(b_rst_hosted)


func _create_window(id: String, title: String, init_rect: Rect2, min_sz: Vector2, closable := true, proportional := true) -> FloatWindow:
	var w := FloatWindow.new()
	w.setup(id, title, _ui_font, init_rect, min_sz, closable, true, proportional)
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
		["window_hub", "窗口中心"],
		["minimap", "小地图"],
		["status", "生命"],
		["attrs", "属性"],
		["env", "环境"],
		["compass", "罗盘"],
		["mouse_view", "鼠标"],
		["log", "日志"],
		["equip", "装备"],
		["ground", "地面"],
		["char_sheet", "角色"],
		["armor_layers", "层级"],
		["vehicle_hud", "载具"],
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


func _style_log_filter_btn(btn: Button, active: bool) -> void:
	if _ui_font != null:
		btn.add_theme_font_override("font", _ui_font)
	btn.add_theme_font_size_override("font_size", 10)
	var sb_n := StyleBoxFlat.new()
	sb_n.bg_color = Color(0.16, 0.24, 0.30, 0.96) if active else Color(0.08, 0.10, 0.13, 0.90)
	sb_n.border_color = COL_CYAN if active else Color(0.28, 0.32, 0.38, 0.85)
	sb_n.set_border_width_all(1)
	sb_n.set_content_margin_all(2)
	var sb_h := sb_n.duplicate() as StyleBoxFlat
	sb_h.bg_color = Color(0.20, 0.30, 0.38, 0.98)
	btn.add_theme_stylebox_override("normal", sb_n)
	btn.add_theme_stylebox_override("hover", sb_h)
	btn.add_theme_stylebox_override("pressed", sb_h)
	btn.add_theme_color_override("font_color", COL_CYAN if active else COL_TEXT)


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
	if wid == "char_sheet":
		_update_char_sheet_window()
	elif wid == "armor_layers":
		_update_armor_layers_window()
	_sync_taskbar_states()


func _toggle_window(wid: String) -> void:
	var w: FloatWindow = _windows.get(wid)
	if w == null:
		return
	w.visible = not w.visible
	if w.visible:
		_on_window_focused(w)
		if wid == "char_sheet":
			_update_char_sheet_window()
		elif wid == "armor_layers":
			_update_armor_layers_window()
	_sync_taskbar_states()
	_save_window_layouts()


func apply_theme_colors() -> void:
	var pri := VUI.accent_primary()
	var sec := VUI.accent_secondary()
	if _theme_pri_picker != null and _theme_pri_picker.color != pri:
		_theme_pri_picker.color = pri
	if _theme_sec_picker != null and _theme_sec_picker.color != sec:
		_theme_sec_picker.color = sec
	for wid in _windows:
		(_windows[wid] as FloatWindow).apply_theme_colors()
	for bkey in _bag_windows:
		var bw: FloatWindow = _bag_windows[bkey]["win"]
		bw.apply_theme_colors()
		var bt: SpatialTray = _bag_windows[bkey]["tray"]
		if bt != null:
			bt.apply_theme_colors()
	if _ground_tray != null:
		_ground_tray.apply_theme_colors()
	_style_ctx_panel()
	_sync_hp_mode_buttons()
	if _vehicle_canvas != null:
		_vehicle_canvas.queue_redraw()
	if _detail_icon_ctrl != null:
		_detail_icon_ctrl.queue_redraw()
	if _taskbar_panel != null:
		var tsb := _taskbar_panel.get_theme_stylebox("panel") as StyleBoxFlat
		if tsb != null:
			var tsb2 := tsb.duplicate() as StyleBoxFlat
			tsb2.border_color = sec
			_taskbar_panel.add_theme_stylebox_override("panel", tsb2)
	_sync_taskbar_states()
	_sync_char_tab_buttons()
	ui_theme_changed.emit()


func _sync_taskbar_states() -> void:
	var pri := VUI.accent_primary()
	var sec := VUI.accent_secondary()
	var act_bg := VUI.button_active_bg()
	var dim_bd := Color(sec.r * 0.72, sec.g * 0.72, sec.b * 0.78, 1.0)
	for wid in _taskbar_btns:
		var btn: Button = _taskbar_btns[wid]
		var w: FloatWindow = _windows.get(wid)
		var is_open := (w != null and w.visible)
		var sb := btn.get_theme_stylebox("normal").duplicate() as StyleBoxFlat
		sb.border_color = pri if is_open else dim_bd
		sb.bg_color = act_bg if is_open else Color(0.05, 0.06, 0.08, 1.0)
		btn.add_theme_stylebox_override("normal", sb)
		btn.add_theme_color_override("font_color", pri if is_open else COL_DIM)
	for wid in _hub_module_btns:
		var btn: Button = _hub_module_btns[wid]
		var w: FloatWindow = _windows.get(wid)
		var is_open := (w != null and w.visible)
		var sb := btn.get_theme_stylebox("normal").duplicate() as StyleBoxFlat
		sb.border_color = pri if is_open else dim_bd
		sb.bg_color = act_bg if is_open else Color(0.05, 0.06, 0.08, 1.0)
		btn.add_theme_stylebox_override("normal", sb)
		btn.add_theme_color_override("font_color", pri if is_open else COL_TEXT)


func _update_char_sheet_window() -> void:
	var w: FloatWindow = _windows.get("char_sheet")
	if w == null or not w.visible or _char_body_vbox == null:
		return
	var hud: Dictionary = _inv_data.get("hud", {})
	if hud.is_empty():
		return
	_char_summary_lbl.text = "%s  |  力:%d 敏:%d 智:%d 感:%d  |  速:%d 专:%d 士:%+d 痛:%d  |  能量:%d/%dkJ" % [
		str(hud.get("name", "幸存者")),
		int(hud.get("str", 8)), int(hud.get("dex", 8)), int(hud.get("int", 8)), int(hud.get("per", 8)),
		int(hud.get("speed", 100)), int(hud.get("focus", 100)), int(hud.get("morale", 0)), int(hud.get("pain", 0)),
		int(hud.get("power_kj", 0)), int(hud.get("max_power_kj", 0)),
	]
	for ch in _char_body_vbox.get_children():
		ch.queue_free()

	if _char_tab == "parts":
		var parts: Array = hud.get("parts", [])
		for raw_p in parts:
			if not (raw_p is Dictionary):
				continue
			var p: Dictionary = raw_p
			var hp := int(p.get("hp", 0))
			var mx := maxi(1, int(p.get("max", 100)))
			var enc := int(p.get("encumb", 0))
			var tc := int(p.get("temp_c", 20))
			var wet := int(p.get("wet_pct", 0))
			var ratio := clampf(float(hp) / float(mx), 0.0, 1.0)
			var col := COL_GREEN if ratio >= 0.7 else (COL_YELLOW if ratio >= 0.35 else COL_RED)
			var lbl := Label.new()
			lbl.text = "%s   HP %d/%d   累赘:%d   体温:%d°C%s" % [
				str(p.get("label", "")), hp, mx, enc, tc, ("   潮湿:%d%%" % wet if wet > 0 else "")
			]
			_style_label(lbl, 11, col)
			_char_body_vbox.add_child(lbl)
		var info := Label.new()
		info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		info.text = "武术流派: %s  |  姿态: %s  |  负重: %.1f/%.1fkg  |  容积: %.2f/%.2fL" % [
			str(hud.get("style", "无流派")),
			str(hud.get("move_mode", "步行")),
			float(hud.get("weight_g", 0)) / 1000.0, float(hud.get("weight_cap_g", 1000)) / 1000.0,
			float(hud.get("vol_ml", 0)) / 1000.0, float(hud.get("vol_cap_ml", 1000)) / 1000.0,
		]
		_style_label(info, 11, COL_TEXT)
		_char_body_vbox.add_child(info)
	elif _char_tab == "skills":
		var skills: Array = hud.get("skills", [])
		if skills.is_empty():
			var empty_l := Label.new()
			empty_l.text = "(暂无技能数据)"
			_style_label(empty_l, 11, COL_DIM)
			_char_body_vbox.add_child(empty_l)
		else:
			for raw_s in skills:
				if not (raw_s is Dictionary):
					continue
				var s: Dictionary = raw_s
				var lv := int(s.get("level", 0))
				var th := int(s.get("theory", 0))
				var pr := int(s.get("progress", 0))
				var lbl := Label.new()
				var th_str := " (理论 %d)" % th if th != lv else ""
				lbl.text = "%-10s  Lv.%d%s  [%d%%]" % [str(s.get("name", "")), lv, th_str, pr]
				_style_label(lbl, 11, COL_CYAN if lv > 0 else COL_DIM)
				_char_body_vbox.add_child(lbl)
	elif _char_tab == "traits":
		var traits: Array = hud.get("traits", [])
		var t_hdr := Label.new()
		t_hdr.text = "特质与变异 (%d):" % traits.size()
		_style_label(t_hdr, 11, COL_YELLOW)
		_char_body_vbox.add_child(t_hdr)
		if traits.is_empty():
			var el := Label.new()
			el.text = "  (无)"
			_style_label(el, 11, COL_DIM)
			_char_body_vbox.add_child(el)
		else:
			for raw_t in traits:
				if raw_t is Dictionary:
					var td: Dictionary = raw_t
					var lbl := Label.new()
					lbl.text = "  • %s%s" % [str(td.get("name", "")), " [激活]" if bool(td.get("active", false)) else ""]
					_style_label(lbl, 11, COL_GREEN if bool(td.get("active", false)) else COL_TEXT)
					_char_body_vbox.add_child(lbl)
		var bios: Array = hud.get("bionics", [])
		var b_hdr := Label.new()
		b_hdr.text = "已安装生化插件 CBM (%d):" % bios.size()
		_style_label(b_hdr, 11, COL_CYAN)
		_char_body_vbox.add_child(b_hdr)
		if bios.is_empty():
			var el2 := Label.new()
			el2.text = "  (无)"
			_style_label(el2, 11, COL_DIM)
			_char_body_vbox.add_child(el2)
		else:
			for raw_b in bios:
				if raw_b is Dictionary:
					var bd: Dictionary = raw_b
					var lbl := Label.new()
					lbl.text = "  ⚡ %s%s" % [str(bd.get("name", "")), " [运行中]" if bool(bd.get("active", false)) else ""]
					_style_label(lbl, 11, COL_CYAN if bool(bd.get("active", false)) else COL_TEXT)
					_char_body_vbox.add_child(lbl)
	elif _char_tab == "effects":
		var effs: Array = hud.get("effects", [])
		if effs.is_empty():
			var el := Label.new()
			el.text = "当前无异常状态效果。"
			_style_label(el, 11, COL_GREEN)
			_char_body_vbox.add_child(el)
		else:
			for raw_e in effs:
				if raw_e is Dictionary:
					var ed: Dictionary = raw_e
					var lbl := Label.new()
					lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
					var desc := str(ed.get("desc", ""))
					lbl.text = "• %s%s" % [str(ed.get("name", "")), (" — " + desc if not desc.is_empty() else "")]
					_style_label(lbl, 11, COL_YELLOW)
					_char_body_vbox.add_child(lbl)


func _update_armor_layers_window() -> void:
	var w: FloatWindow = _windows.get("armor_layers")
	if w == null or not w.visible or _armor_list_vbox == null:
		return
	var worn_arr: Array = _inv_data.get("worn", [])
	var hud: Dictionary = _inv_data.get("hud", {})
	var parts: Array = hud.get("parts", [])
	var enc_parts: PackedStringArray = []
	for raw_p in parts:
		if raw_p is Dictionary:
			var p: Dictionary = raw_p
			enc_parts.append("%s:%d" % [str(p.get("label", "")), int(p.get("encumb", 0))])
	_armor_summary_lbl.text = "已穿戴 %d 件  |  部位累赘: %s" % [worn_arr.size(), " ".join(enc_parts)]

	for ch in _armor_list_vbox.get_children():
		ch.queue_free()

	if worn_arr.is_empty():
		var el := Label.new()
		el.text = "(当前未穿戴任何衣物或装备)"
		_style_label(el, 11, COL_DIM)
		_armor_list_vbox.add_child(el)
		return

	for raw_it in worn_arr:
		if not (raw_it is Dictionary):
			continue
		var it: Dictionary = raw_it
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 5)
		_armor_list_vbox.add_child(row)

		var layer_txt := "[%s]" % str(it.get("layer", "常规"))
		var l_tag := Label.new()
		l_tag.text = layer_txt
		l_tag.custom_minimum_size = Vector2(54.0, 0.0)
		_style_label(l_tag, 10, COL_YELLOW if layer_txt == "[背负]" else (COL_CYAN if layer_txt == "[外层]" else COL_DIM))
		row.add_child(l_tag)

		var nm := Label.new()
		nm.text = "%s  累:%d 覆:%d%% 暖:%d" % [
			str(it.get("name", "")),
			int(it.get("encumb", 0)),
			int(it.get("coverage", 0)),
			int(it.get("warmth", 0)),
		]
		nm.clip_text = true
		nm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_style_label(nm, 11, COL_TEXT)
		row.add_child(nm)

		var pkts: Array = it.get("pockets", [])
		if not pkts.is_empty():
			var b_open := _make_ccb_btn("口袋", COL_CYAN)
			b_open.pressed.connect(func(): open_container_pocket_window(it, -1))
			row.add_child(b_open)

		var b_off := _make_ccb_btn("脱下", COL_DIM)
		var h_str := str(it.get("h", ""))
		b_off.pressed.connect(func(): _dispatch_inv_action(INV_ACT_TAKEOFF, h_str, "", -1, 0, 0, -1))
		row.add_child(b_off)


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
	var rad_v := int(hud.get("radiation", 0))
	var pkill_v := int(hud.get("pkill", 0))
	var eyes_env := int(hud.get("eyes_env", 0))
	var mouth_env := int(hud.get("mouth_env", 0))
	var extra_line := "防化(眼/口):%d/%d" % [eyes_env, mouth_env]
	if rad_v > 0:
		extra_line += "  辐射:%d" % rad_v
	if pkill_v > 0:
		extra_line += "  止痛:%d" % pkill_v
	_status_stats_lbl.text = "疼痛:%d  专注:%d  士气:%d  疲惫:%s\n饥饿:%s  口渴:%s  睡意:%s\n%s" % [
		int(hud.get("pain", 0)),
		int(hud.get("focus", 100)),
		int(hud.get("morale", 0)),
		wear_txt, hung_txt, thir_txt, slp_txt, extra_line,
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
		# Per-limb medical trauma pills (bleeding, bite, infection, broken, bandaged, disinfected)
		var badge_x := bx + 2.0
		var bleed_i := int(p.get("bleed", 0))
		var bite_b := int(p.get("bite", 0)) != 0
		var inf_b := int(p.get("infected", 0)) != 0
		var brk_b := int(p.get("broken", 0)) != 0
		var bnd_b := int(p.get("bandaged", 0)) != 0
		var dis_b := int(p.get("disinfected", 0)) != 0
		var tags: Array = []
		if brk_b: tags.append(["折", Color(0.95, 0.25, 0.25, 1.0)])
		if bleed_i > 0: tags.append(["血%d" % bleed_i if bleed_i > 1 else "血", Color(1.0, 0.18, 0.22, 1.0)])
		if inf_b: tags.append(["染", Color(0.82, 0.30, 0.96, 1.0)])
		elif bite_b: tags.append(["咬", Color(0.98, 0.66, 0.22, 1.0)])
		if bnd_b: tags.append(["包", Color(0.36, 0.90, 0.58, 1.0)])
		if dis_b: tags.append(["消", Color(0.40, 0.84, 0.98, 1.0)])
		for tg in tags:
			var t_str := str(tg[0])
			var t_col: Color = tg[1]
			var tw := _ui_font.get_string_size(t_str, HORIZONTAL_ALIGNMENT_LEFT, -1.0, 9).x + 4.0
			if badge_x + tw > bx + bw - 2.0:
				break
			_status_bars_canvas.draw_rect(Rect2(badge_x, y + 2.0, tw, 11.0), Color(0.05, 0.06, 0.08, 0.86), true)
			_status_bars_canvas.draw_string(_ui_font, Vector2(badge_x + 2.0, y + 11.0), t_str,
				HORIZONTAL_ALIGNMENT_LEFT, -1.0, 9, t_col)
			badge_x += tw + 2.0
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

	# Row 5: Martial Arts Style (or compact vehicle telemetry while driving!)
	var veh_raw = h.get("vehicle", {})
	if veh_raw is Dictionary and bool((veh_raw as Dictionary).get("active", false)):
		var vd: Dictionary = veh_raw
		var vspd := int(vd.get("speed", 0))
		var vcr := int(vd.get("cruise", 0))
		var vunit := str(vd.get("unit", "km/h"))
		var vskid := bool(vd.get("skidding", false))
		var vcol := COL_RED if vskid else (COL_YELLOW if int(vd.get("strain_pct", 0)) > 0 else COL_CYAN)
		var skid_s := " [打滑!]" if vskid else ""
		_attrs_canvas.draw_string(_ui_font, Vector2(4, y), "车速: %d%s (巡航:%d)%s" % [vspd, vunit, vcr, skid_s],
			HORIZONTAL_ALIGNMENT_LEFT, sz.x - 8, 11, vcol)
	else:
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
	var sig := "%s|%d|%s" % [_log_filter, msgs.size(), str(msgs[msgs.size() - 1]) if not msgs.is_empty() else ""]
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
		var sev := str(raw.get("sev", "info"))
		var cat := str(raw.get("cat", "system"))
		if _log_filter != "all" and cat != _log_filter:
			continue
		var ts := str(raw.get("ts", ""))
		var lbl := Label.new()
		lbl.text = ("%s %s" % [ts, txt]).strip_edges()
		lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		var col := COL_TEXT
		match sev:
			"bad":
				col = Color(0.98, 0.42, 0.40, 1.0)
			"warn":
				col = COL_YELLOW
			"good":
				col = COL_GREEN
			_:
				if cat == "speech":
					col = Color(0.68, 0.88, 1.0, 1.0)
				elif "伤" in txt or "痛" in txt or "血" in txt or "死" in txt or "危险" in txt or "攻击" in txt or "击中" in txt:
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

	var search_q := _inv_search_edit.text.strip_edges().to_lower() if _inv_search_edit != null else ""
	for raw in worn_arr:
		if not (raw is Dictionary):
			continue
		var it: Dictionary = raw
		var nm_str := str(it.get("name", ""))
		var id_str := str(it.get("id", ""))
		var matched := search_q.is_empty() or (nm_str.to_lower().find(search_q) >= 0) or (id_str.to_lower().find(search_q) >= 0)
		var card := _make_ccb_subpanel()
		card.mouse_filter = Control.MOUSE_FILTER_STOP
		if not matched:
			card.modulate = Color(1.0, 1.0, 1.0, 0.35)
		var it_cap := it
		card.gui_input.connect(func(ev: InputEvent):
			if ev is InputEventMouseButton:
				var mb: InputEventMouseButton = ev
				if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
					_selected_item = it_cap
					if mb.double_click:
						if (it_cap.get("pockets", []) as Array).size() > 0:
							open_container_pocket_window(it_cap, -1)
						else:
							_perform_item_action("inspect", it_cap)
						card.accept_event()
				elif mb.button_index == MOUSE_BUTTON_RIGHT and mb.pressed:
					open_item_context_menu(it_cap, "worn", null, -1, mb.global_position)
					card.accept_event())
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
		var fav_prefix := "★ " if bool(it.get("favorite", false)) else ""
		nm.text = fav_prefix + nm_str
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
			_selected_item = _wield_item_data
			if mb.double_click:
				if bool(_wield_item_data.get("is_container", false)) and (_wield_item_data.get("pockets", []) as Array).size() > 0:
					open_container_pocket_window(_wield_item_data, -1)
				else:
					_perform_item_action("inspect", _wield_item_data)
				_wield_drop_panel.accept_event()
				return
			_begin_drag(null, "wielded", _wield_item_data, Vector2(28.0, 20.0), 0, Vector2(56.0, 42.0))
			_wield_drop_panel.accept_event()
		elif mb.button_index == MOUSE_BUTTON_RIGHT and mb.pressed:
			open_item_context_menu(_wield_item_data, "wielded", null, -1, mb.global_position)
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
	if _inv_search_edit != null and not _inv_search_edit.text.is_empty():
		tray.set_filter_query(_inv_search_edit.text)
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
	tray.context_menu_requested.connect(func(item: Dictionary, entry_idx: int, src_tray: SpatialTray, gpos: Vector2):
		open_item_context_menu(item, src_tray.tray_kind, src_tray, entry_idx, gpos))
	tray.item_selected.connect(func(item: Dictionary, src_tray: SpatialTray):
		_selected_item = item
		var sel_h := str(item.get("h", ""))
		for t in _all_active_trays():
			if t != src_tray:
				t.set_selected_handle("")
		src_tray.set_selected_handle(sel_h))
	tray.item_hovered.connect(func(item: Dictionary, src_tray: SpatialTray):
		if item.is_empty():
			if _hovered_tray == src_tray:
				_hovered_item = {}
				_hovered_tray = null
		else:
			_hovered_item = item
			_hovered_tray = src_tray)
	tray.layout_dirty.connect(func():
		_bag_save_dirty = true
		_bag_save_timer = 0.35)


func _on_tray_context_action(action: String, item: Dictionary, _tray: SpatialTray) -> void:
	_perform_item_action(action, item)


func _perform_item_action(action: String, item: Dictionary) -> void:
	var h := str(item.get("h", ""))
	if h.is_empty():
		return
	match action:
		"open_container":
			open_container_pocket_window(item, -1)
		"inspect":
			_dispatch_inv_action(INV_ACT_INSPECT, h, "", -1, 0, 0, -1)
		"use":
			_dispatch_inv_action(INV_ACT_USE, h, "", -1, 0, 0, -1)
		"eat":
			_dispatch_inv_action(INV_ACT_EAT, h, "", -1, 0, 0, -1)
		"read":
			_dispatch_inv_action(INV_ACT_READ, h, "", -1, 0, 0, -1)
		"reload":
			_dispatch_inv_action(INV_ACT_RELOAD, h, "", -1, 0, 0, -1)
		"unload":
			_dispatch_inv_action(INV_ACT_UNLOAD, h, "", -1, 0, 0, -1)
		"disassemble":
			_dispatch_inv_action(INV_ACT_DISASSEMBLE, h, "", -1, 0, 0, -1)
		"pickup_auto":
			_dispatch_inv_action(INV_ACT_PICKUP_AUTO, h, "", -1, 0, 0, -1)
		"wield":
			_dispatch_inv_action(INV_ACT_WIELD, h, "", -1, 0, 0, -1)
		"wear":
			_dispatch_inv_action(INV_ACT_WEAR, h, "", -1, 0, 0, -1)
		"takeoff":
			_dispatch_inv_action(INV_ACT_TAKEOFF, h, "", -1, 0, 0, -1)
		"throw":
			_dispatch_inv_action(INV_ACT_THROW, h, "", -1, 0, 0, -1)
		"drop":
			_dispatch_inv_action(INV_ACT_DROP_GROUND, h, "", -1, 0, 0, -1)
		"favorite":
			_dispatch_inv_action(INV_ACT_FAVORITE, h, "", -1, 0, 0, -1)


func is_text_input_focused() -> bool:
	if _inv_search_edit == null or not is_inside_tree():
		return false
	return get_viewport().gui_get_focus_owner() == _inv_search_edit


func _is_inventory_window_id(wid: String) -> bool:
	return wid == "equip" or wid == "ground" or wid == "item_detail" or _bag_windows.has(wid)


func _is_point_over_inventory_window(gpos: Vector2) -> bool:
	for child in _windows_layer.get_children():
		if child is FloatWindow and child.visible:
			var fw: FloatWindow = child
			if _is_inventory_window_id(fw.win_id) and fw.get_global_rect().has_point(gpos):
				return true
	return false


func _is_pointer_over_inventory_window() -> bool:
	return _is_point_over_inventory_window(get_global_mouse_position())


func get_active_inventory_item() -> Dictionary:
	if not _hovered_item.is_empty():
		var live_h := _find_live_container(str(_hovered_item.get("h", "")))
		if not live_h.is_empty():
			return live_h
	if _focused_win_id == "item_detail" and not _detail_item_handle.is_empty():
		var live_d := _find_live_container(_detail_item_handle)
		if not live_d.is_empty():
			return live_d
	if _bag_windows.has(_focused_win_id):
		var bt: SpatialTray = _bag_windows[_focused_win_id]["tray"]
		if bt != null:
			var it := bt.get_active_item()
			if not it.is_empty():
				return it
	elif _focused_win_id == "ground" and _ground_tray != null:
		var git := _ground_tray.get_active_item()
		if not git.is_empty():
			return git
	if not _selected_item.is_empty():
		var live_s := _find_live_container(str(_selected_item.get("h", "")))
		if not live_s.is_empty():
			return live_s
	return {}


func _cycle_inventory_window_focus() -> bool:
	var inv_wins: Array[FloatWindow] = []
	for wid in ["equip", "ground", "item_detail"]:
		var w: FloatWindow = _windows.get(wid)
		if w != null and w.visible:
			inv_wins.append(w)
	for bkey in _bag_windows:
		var bw: FloatWindow = _bag_windows[bkey]["win"]
		if bw != null and bw.visible:
			inv_wins.append(bw)
	if inv_wins.size() <= 1:
		return false
	var cur_idx := -1
	for i in range(inv_wins.size()):
		if inv_wins[i].win_id == _focused_win_id:
			cur_idx = i
			break
	var next_w := inv_wins[(cur_idx + 1) % inv_wins.size()]
	_on_window_focused(next_w)
	return true


func handle_inventory_hotkey(kev: InputEventKey) -> bool:
	if not desktop_enabled or hud_hidden or not visible:
		return false
	if is_text_input_focused():
		if kev.keycode == KEY_ESCAPE:
			if not _inv_search_edit.text.is_empty():
				_inv_search_edit.text = ""
				_on_inv_search_changed("")
			_inv_search_edit.release_focus()
			return true
		if kev.keycode == KEY_ENTER or kev.keycode == KEY_KP_ENTER:
			_inv_search_edit.release_focus()
			return true
		return false

	# Only capture inventory shortcuts when an inventory window is focused or hovered!
	var inv_focused := _is_inventory_window_id(_focused_win_id) and (
		(_windows.has(_focused_win_id) and (_windows[_focused_win_id] as FloatWindow).visible) or _bag_windows.has(_focused_win_id))
	var inv_hovered := _is_pointer_over_inventory_window()
	if not inv_focused and not inv_hovered:
		return false

	if kev.keycode == KEY_TAB:
		return _cycle_inventory_window_focus()

	var ch := char(kev.unicode) if kev.unicode > 0 else ""
	if ch.is_empty() and kev.keycode >= KEY_A and kev.keycode <= KEY_Z:
		var base := ord("A") if kev.shift_pressed else ord("a")
		ch = char(base + (kev.keycode - KEY_A))
	elif ch.is_empty():
		if kev.shift_pressed and kev.keycode == KEY_8:
			ch = "*"
		elif kev.shift_pressed and kev.keycode == KEY_9:
			ch = "("
		elif not kev.shift_pressed and kev.keycode == KEY_SLASH:
			ch = "/"

	if ch == "/" or ch == "f":
		_show_window("equip")
		if _inv_search_edit != null:
			_inv_search_edit.grab_focus()
			_inv_search_edit.select_all()
		return true

	var it := get_active_inventory_item()
	if it.is_empty():
		return false

	if kev.keycode == KEY_ENTER or kev.keycode == KEY_KP_ENTER:
		if bool(it.get("is_container", false)) and (it.get("pockets", []) as Array).size() > 0:
			_perform_item_action("open_container", it)
		else:
			_perform_item_action("inspect", it)
		return true

	match ch:
		"e":
			_perform_item_action("inspect", it)
			return true
		"a":
			if bool(it.get("can_use", false)):
				_perform_item_action("use", it)
			else:
				_show_feedback(false, "该物品无法直接使用")
			return true
		"E":
			if bool(it.get("can_eat", false)):
				_perform_item_action("eat", it)
			else:
				_show_feedback(false, "该物品不可食用/饮用")
			return true
		"R":
			if bool(it.get("can_read", false)):
				_perform_item_action("read", it)
			else:
				_show_feedback(false, "该物品无法阅读")
			return true
		"r":
			if bool(it.get("can_reload", false)):
				_perform_item_action("reload", it)
			else:
				_show_feedback(false, "该物品无法装弹/充电")
			return true
		"U":
			if bool(it.get("can_unload", false)):
				_perform_item_action("unload", it)
			else:
				_show_feedback(false, "该物品无可卸载内容")
			return true
		"w":
			_perform_item_action("wield", it)
			return true
		"W":
			if bool(it.get("is_armor", false)):
				_perform_item_action("wear", it)
			else:
				_show_feedback(false, "该物品无法穿戴")
			return true
		"T":
			if int(it.get("source_kind", -1)) == SRC_WORN:
				_perform_item_action("takeoff", it)
			else:
				_show_feedback(false, "该物品未处于穿戴状态")
			return true
		"d":
			_perform_item_action("drop", it)
			return true
		"t":
			_perform_item_action("throw", it)
			return true
		"(":
			if bool(it.get("can_disassemble", false)):
				_perform_item_action("disassemble", it)
			else:
				_show_feedback(false, "该物品无法拆解")
			return true
		"*":
			_perform_item_action("favorite", it)
			return true
		"g":
			var sk := int(it.get("source_kind", -1))
			if sk == SRC_GROUND or sk == SRC_VEHICLE:
				_perform_item_action("pickup_auto", it)
				return true
			return false
	return false


# ==============================================================================
# Global Mode B Drag & Drop Coordinator (ZERO sound effects!)
# ==============================================================================

func _begin_drag(src_tray: SpatialTray, src_kind: String, item: Dictionary,
		grab_offset: Vector2, rot_steps: int, item_px_size: Vector2) -> void:
	close_context_menu()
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
	if _theme_pri_picker != null and _theme_pri_picker.get_popup() != null and _theme_pri_picker.get_popup().visible:
		return true
	if _theme_sec_picker != null and _theme_sec_picker.get_popup() != null and _theme_sec_picker.get_popup().visible:
		return true
	if _ctx_panel != null and _ctx_panel.visible and _ctx_panel.get_global_rect().has_point(viewport_pos):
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

	# 1. In-viewport Right-Click Context Menu: supports live hotkeys + instant 1-click switch to another item!
	if _ctx_panel != null and _ctx_panel.visible:
		if event is InputEventKey:
			var kev: InputEventKey = event
			if not kev.pressed:
				return false
			if kev.keycode == KEY_ESCAPE:
				close_context_menu()
				return true
			if kev.keycode == KEY_UP and not _ctx_entries.is_empty():
				_ctx_sel_idx = (_ctx_sel_idx - 1 + _ctx_entries.size()) % _ctx_entries.size()
				_sync_ctx_highlight()
				return true
			if kev.keycode == KEY_DOWN and not _ctx_entries.is_empty():
				_ctx_sel_idx = (_ctx_sel_idx + 1) % _ctx_entries.size()
				_sync_ctx_highlight()
				return true
			if (kev.keycode == KEY_ENTER or kev.keycode == KEY_KP_ENTER) and _ctx_sel_idx >= 0 and _ctx_sel_idx < _ctx_entries.size():
				_execute_ctx_action(str(_ctx_entries[_ctx_sel_idx]["action"]))
				return true
			var ch := char(kev.unicode) if kev.unicode > 0 else ""
			if ch.is_empty() and kev.keycode >= KEY_A and kev.keycode <= KEY_Z:
				var base := ord("A") if kev.shift_pressed else ord("a")
				ch = char(base + (kev.keycode - KEY_A))
			elif ch.is_empty():
				if kev.shift_pressed and kev.keycode == KEY_8:
					ch = "*"
				elif kev.shift_pressed and kev.keycode == KEY_9:
					ch = "("
			if not ch.is_empty():
				for entry in _ctx_entries:
					if str(entry["hotkey"]) == ch:
						_execute_ctx_action(str(entry["action"]))
						return true
				# Key not available on this item: close cleanly or ignore without leaking to map
				close_context_menu()
				return true
		elif event is InputEventMouseButton:
			var mb: InputEventMouseButton = event
			if mb.pressed:
				var gpos := mb.position
				if _ctx_panel.get_global_rect().has_point(gpos):
					return false # Let the clicked button inside the menu fire normally
				close_context_menu()
				# Right-click over an inventory window passes straight through so the newly clicked item's menu opens immediately!
				if mb.button_index == MOUSE_BUTTON_RIGHT and _is_point_over_inventory_window(gpos):
					return false
				return true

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
		"attrs":        {"x": right_x, "y": 8.0, "w": right_w, "h": 152.0, "open": true, "collapsed": false, "locked": false},
		"env":          {"x": right_x, "y": 166.0, "w": right_w, "h": 128.0, "open": true, "collapsed": false, "locked": false},
		"compass":      {"x": right_x, "y": 300.0, "w": right_w, "h": 134.0, "open": true, "collapsed": false, "locked": false},
		"mouse_view":   {"x": right_x, "y": 440.0, "w": right_w, "h": maxf(160.0, vh - 446.0), "open": true, "collapsed": false, "locked": false},
		"equip":        {"x": maxf(268.0, right_x - 296.0), "y": 8.0, "w": 288.0, "h": 348.0, "open": false, "collapsed": false, "locked": false},
		"ground":       {"x": maxf(268.0, right_x - 338.0), "y": maxf(364.0, vh - 278.0), "w": 330.0, "h": 270.0, "open": false, "collapsed": false, "locked": false},
		"item_detail":  {"x": 268.0, "y": 64.0, "w": 386.0, "h": 446.0, "open": false, "collapsed": false, "locked": false},
		"char_sheet":   {"x": 268.0, "y": 48.0, "w": 412.0, "h": 468.0, "open": false, "collapsed": false, "locked": false},
		"armor_layers": {"x": 456.0, "y": 96.0, "w": 420.0, "h": 420.0, "open": false, "collapsed": false, "locked": false},
		"vehicle_hud":  {"x": clampf((vw - 324.0) * 0.5, 260.0, maxf(260.0, vw - 332.0)), "y": maxf(8.0, vh - 146.0), "w": 324.0, "h": 138.0, "open": false, "collapsed": false, "locked": false},
		"window_hub":   {"x": clampf((vw - 560.0) * 0.5, 40.0, maxf(40.0, vw - 560.0)), "y": 44.0, "w": 560.0, "h": 540.0, "open": false, "collapsed": false, "locked": false},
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
