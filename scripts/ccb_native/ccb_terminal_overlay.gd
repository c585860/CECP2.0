extends Control

# Renders the composite CCB terminal + ImTui cell framebuffer (16 bytes/cell).
# Cells flagged with CCB_CELL_TERRAIN (0x01) are left 100% transparent so the
# Godot 4.5 GPU-lit, shadowed, weather-rendered vanilla tileset world shines through!

const CELL_STRIDE := 16
const FLAG_TERRAIN := 0x01
const FLAG_CONT := 0x08
const VUI = preload("res://scripts/ccb_vanilla_theme.gd")

var cols := 0
var rows := 0
# Grid metrics (cell_w x cell_h) drive backgrounds, boxes, hit tests and the IME
# position; text_size is only the font size used for glyphs and measurements.
var cell_w := 8
var cell_h := 20
var cells := PackedByteArray()
var cursor := Vector2i(-1, -1)
var has_terrain := false
var cutout_enabled := true
var suppress_outside_rect := Rect2i()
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


func configure_font(f: Font, cw: int, ch: int, size_px: int) -> void:
	ui_font = f
	# Cell metrics place the grid; size_px is the font's own logical size. Keeping
	# them apart lets the row height grow without inflating the glyphs.
	cell_w = maxi(6, cw)
	cell_h = maxi(12, ch)
	text_size = maxi(6, size_px)
	_cjk_batch_font = ui_font
	_ascii_batch_ok = false
	_cjk_batch_ok = false
	_ascii_max_run = 8
	_cjk_max_run = 12
	if ui_font != null:
		# Verify strict monospace ASCII advance (A == i == space) and compute drift-bounded batch run length (<=1.5px max drift)
		var a_adv := ui_font.get_string_size("AAAAAAAA", HORIZONTAL_ALIGNMENT_LEFT, -1.0, text_size).x / 8.0
		var i_adv := ui_font.get_string_size("iiiiiiii", HORIZONTAL_ALIGNMENT_LEFT, -1.0, text_size).x / 8.0
		var sp_adv := ui_font.get_string_size("        ", HORIZONTAL_ALIGNMENT_LEFT, -1.0, text_size).x / 8.0
		var is_mono := absf(a_adv - i_adv) <= 0.12 and absf(a_adv - sp_adv) <= 0.12
		var a_err := absf(a_adv - float(cell_w))
		if is_mono and a_err <= 0.40:
			_ascii_batch_ok = true
			_ascii_max_run = clampi(int(floor(1.6 / maxf(0.02, a_err))), 4, 48)

		# Build integer glyph-padded FontVariation for CJK double-width cells (e.g. 15px + 1px = 16px == 2 * cell_w!)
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
	queue_redraw()


func update_frame(frame: Dictionary) -> void:
	if not bool(frame.get("valid", false)):
		return
	cols = int(frame.get("cols", 0))
	rows = int(frame.get("rows", 0))
	cells = frame.get("cells", PackedByteArray())
	cursor = frame.get("cursor", Vector2i(-1, -1))
	has_terrain = bool(frame.get("has_terrain", false))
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
		# A secondary input window can be a regular ImGui root (e.g. a menu).
		# Give it the same hit-test bounds as a registered blocking dialog.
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
	# Never submit the full legacy grid behind a desktop creator or a tab in flight.
	visible = creator_dialog_only or (not creator_suspended and not frame.has("creator"))
	z_index = 1 if creator_dialog_only else 0
	queue_redraw()


func cell_at_viewport_position(viewport_pos: Vector2) -> Vector2i:
	var local := make_canvas_position_local(viewport_pos)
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


# Subtract opaque rectangles from both the dimmer and the four 1px border strips.
# The fragments never overlap, so nested windows dim the page exactly once.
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
		var rect := _pixel_rect(window["rect"])
		var clip := _pixel_rect(window["clip"]).intersection(rect)
		if not clip.has_area():
			continue
		if window["border"]:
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
		shade = _subtract_rect(shade, _pixel_rect(modal_rect))
		for region: Rect2i in _modal_regions:
			shade = _subtract_rect(shade, _pixel_rect(region))
		for piece: Rect2 in shade:
			draw_rect(piece, VUI.MODAL_SHADE)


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
		# The framebuffer is already composited. Only copy the foreground window
		# and its own children; gaps between windows must show the creator below.
		for w: Dictionary in _windows:
			var region := grid.intersection(w.clip)
			if region.has_area():
				_draw_cells(region)
	else:
		_draw_cells(grid)
	_draw_window_layers()
	_draw_preedit()

func _draw_cells(region: Rect2i) -> void:
	var cw := float(cell_w)
	var ch := float(cell_h)
	# Align text to output pixels even when the root canvas has a fractional scale.
	var screen := get_screen_transform()
	var sx := maxf(screen.x.x, 0.001)
	var sy := maxf(screen.y.y, 0.001)
	var glyph_x := PackedFloat32Array()
	glyph_x.resize(cols)
	for x in range(region.position.x, region.end.x):
		glyph_x[x] = (roundf(float(x) * cw * sx + screen.origin.x) - screen.origin.x) / sx

	var use_suppress := cutout_enabled and has_terrain and not modal_rect.has_area() and suppress_outside_rect.has_area()

	# Pass 1: Batched horizontal background runs (skipping terrain cutout & detached sidebar cells!)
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

	# Pass 2: Batched horizontal text runs + horizontal box-line coalescing (8-15x fewer draw_string calls!)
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
		var run_kind := 0 # 1 = ASCII batch, 2 = CJK batch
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
				# Keep single spaces inside an active ASCII run so whole words draw in ONE call!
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

			# Coalesce horizontal ─ (0x2500) box-drawing lines into a single draw_rect!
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
	# Pass 4: Live Chinese IME composition preedit pill right at the CCB text cursor
	if not ime_preedit.is_empty() and (not modal_rect.has_area() or modal_contains(cursor)):
		var cw := float(cell_w)
		var ch := float(cell_h)
		var cx := clampi(cursor.x, 0, maxi(0, cols - 1))
		var cy := clampi(cursor.y, 0, maxi(0, rows - 1))
		var px := float(cx) * cw
		var py := float(cy) * ch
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
