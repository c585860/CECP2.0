extends PanelContainer

const HEIGHT := 26
const FONT_SIZE := 12


class ActionButton extends Button:
	var _caption: String
	var _shortcut_label: String
	var _full_caption: String
	var _show_shortcut := true

	func _init(caption: String, shortcut_label: String) -> void:
		_shortcut_label = shortcut_label
		set_caption(caption)
		focus_mode = Control.FOCUS_NONE

	func set_caption(caption: String) -> void:
		if caption == _caption and not _full_caption.is_empty():
			return
		_caption = caption
		_full_caption = caption
		if not _shortcut_label.is_empty():
			_full_caption = "%s (%s)" % [caption, _shortcut_label]
			tooltip_text = _full_caption
		text = _full_caption if _show_shortcut else _caption

	func show_shortcut(enabled: bool) -> void:
		if _show_shortcut != enabled:
			_show_shortcut = enabled
			text = _full_caption if enabled else _caption

	func full_width() -> float:
		var width := get_minimum_size().x
		if text == _full_caption:
			return width
		var font := get_theme_font("font")
		var px := get_theme_font_size("font_size")
		var full := font.get_string_size(_full_caption, HORIZONTAL_ALIGNMENT_LEFT, -1, px)
		var shown := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, px)
		return width + full.x - shown.x


var _row := HBoxContainer.new()


func _init() -> void:
	anchor_right = 1.0
	offset_bottom = HEIGHT
	var panel := StyleBoxFlat.new()
	panel.bg_color = Color(0.04, 0.04, 0.05, 1.0)
	panel.border_color = Color(0.24, 0.24, 0.28, 1.0)
	panel.border_width_bottom = 1
	panel.set_content_margin_all(2)
	panel.content_margin_top = 1
	panel.content_margin_bottom = 1
	add_theme_stylebox_override("panel", panel)
	_row.alignment = BoxContainer.ALIGNMENT_END
	_row.add_theme_constant_override("separation", 6)
	add_child(_row)
	_row.minimum_size_changed.connect(_fit, CONNECT_DEFERRED)


func _enter_tree() -> void:
	get_parent_control().resized.connect(_fit)
	_fit.call_deferred()


func _exit_tree() -> void:
	get_parent_control().resized.disconnect(_fit)


func add_action(caption: String, action: Callable, shortcut_label := "") -> ActionButton:
	var button := ActionButton.new(caption, shortcut_label)
	button.add_theme_font_size_override("font_size", FONT_SIZE)
	button.pressed.connect(action)
	_row.add_child(button)
	return button


func _fit() -> void:
	if not is_inside_tree():
		return
	var buttons := _row.get_children()
	var full_width := get_theme_stylebox("panel").get_minimum_size().x
	var visible_count := 0
	for button: ActionButton in buttons:
		if button.visible:
			full_width += button.full_width()
			visible_count += 1
	full_width += maxi(0, visible_count - 1) * _row.get_theme_constant("separation")
	# The panel itself may already be wider than its host due to its minimum size.
	var fits := full_width <= get_parent_control().size.x
	for button: ActionButton in buttons:
		button.show_shortcut(fits)
