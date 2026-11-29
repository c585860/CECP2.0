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
	_image.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_image.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	add_child(_image)
	_image.draw.connect(_paint)
	hide()


func clear_preview() -> void:
	hide()
	_preview = {}


func update_preview(preview: Dictionary, tiles_enabled: bool) -> void:
	var rect: Rect2i = preview.get("rect", Rect2i())
	var clip: Rect2i = rect.intersection(preview.get("clip", rect))
	if not clip.has_area():
		clear_preview()
		return
	var cell := Vector2i(_terminal.cell_w, _terminal.cell_h)
	_preview = preview
	_tiles_enabled = tiles_enabled
	position = Vector2(clip.position * cell)
	size = Vector2(clip.size * cell)
	_image.position = Vector2((rect.position - clip.position) * cell)
	_image.size = Vector2(rect.size * cell)
	show()
	_image.queue_redraw()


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
