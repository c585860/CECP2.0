extends Control

const Tiles = preload("res://scripts/undead_tiles.gd")
const TerminalOverlay = preload("res://scripts/ccb_native/ccb_terminal_overlay.gd")

var _image := Control.new()
var _preview: Dictionary
var _tiles_enabled := false
var _terminal: TerminalOverlay


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	clip_contents = true
	_terminal = get_parent() as TerminalOverlay
	if _terminal != null and _terminal.has_signal("hosted_offset_changed"):
		_terminal.hosted_offset_changed.connect(sync_position)
	_image.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_image.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	add_child(_image)
	_image.draw.connect(_paint)
	hide()


func clear_preview() -> void:
	hide()
	_preview = {}


func sync_position() -> void:
	if _preview.is_empty() or _terminal == null:
		return
	var rect: Rect2i = _preview.get("rect", Rect2i())
	var clip: Rect2i = rect.intersection(_preview.get("clip", rect))
	if not clip.has_area():
		return
	var cell := Vector2i(_terminal.cell_w, _terminal.cell_h)
	var xf: Dictionary = _terminal.get_active_window_transform() if _terminal.has_method("get_active_window_transform") else {"origin": Vector2.ZERO, "scale": 1.0}
	var org: Vector2 = xf.get("origin", Vector2.ZERO)
	var sc := float(xf.get("scale", 1.0))
	position = org + Vector2(clip.position * cell) * sc
	size = Vector2(clip.size * cell) * sc
	_image.position = Vector2((rect.position - clip.position) * cell) * sc
	_image.size = Vector2(rect.size * cell) * sc
	_image.queue_redraw()


func update_preview(preview: Dictionary, tiles_enabled: bool) -> void:
	var rect: Rect2i = preview.get("rect", Rect2i())
	var clip: Rect2i = rect.intersection(preview.get("clip", rect))
	if not clip.has_area():
		clear_preview()
		return
	_preview = preview
	_tiles_enabled = tiles_enabled
	sync_position()
	show()


func _paint() -> void:
	if _preview.is_empty():
		return
	if _tiles_enabled:
		var base := str(_preview.item_id)
		var variant := str(_preview.variant)
		var resolved := ""
		if not variant.is_empty():
			resolved = Tiles.resolve_tile_id(base + "_var_" + variant)
		if resolved.is_empty():
			resolved = Tiles.resolve_tile_id(base)
		if not resolved.is_empty():
			if Tiles.draw_resolved_tile(_image, Tiles.get_tile_entry(resolved), Vector2.ZERO,
					1.0, 0, -1, 0, Color.WHITE, Vector2.ZERO, false, Tiles.LAYER_BOTH, _image.size):
				return
	var font: Font = _terminal.ui_font
	if font == null:
		return
	var message := "暂无贴图"
	var font_size := _terminal.text_size
	while font_size > 1 and font.get_string_size(message, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x > _image.size.x:
		font_size -= 1
	var baseline := (_image.size.y + font.get_ascent(font_size) - font.get_descent(font_size)) * 0.5
	_image.draw_string(font, Vector2(0, roundf(baseline)), message,
		HORIZONTAL_ALIGNMENT_CENTER, _image.size.x, font_size, Color.LIGHT_GRAY)
