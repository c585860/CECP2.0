extends SceneTree

const Toolbar = preload("res://scripts/ccb_native/ccb_host_toolbar.gd")

var _failed := false


func _initialize() -> void:
	_run.call_deferred()


func _check(condition: bool, message: String) -> void:
	if not condition:
		_failed = true
		push_error(message)


func _settle() -> void:
	# Container sorting and minimum-size propagation are deferred.
	for frame in range(3):
		await process_frame


func _run() -> void:
	var host := Control.new()
	host.size = Vector2(900, 100)
	root.add_child(host)
	var toolbar := Toolbar.new()
	host.add_child(toolbar)
	var action := toolbar.add_action("Map (surface)", func(): pass, "F7")
	var plain := toolbar.add_action("Options", func(): pass)
	plain.tooltip_text = "Change preferences"

	await _settle()
	_check(action.text == "Map (surface) (F7)", "Wide toolbar should show the shortcut")
	host.size.x = toolbar.get_minimum_size().x - 1
	await _settle()
	_check(action.text == "Map (surface)", "Compact labels must preserve parentheses in captions")
	_check(toolbar.size.x <= host.size.x, "Compact toolbar should fit its host")
	action.set_caption("Map (underground)")
	await _settle()
	_check(action.text == "Map (underground)" and action.tooltip_text == "Map (underground) (F7)",
			"Changing state in compact mode should refresh the label and shortcut hint")
	host.size.x = 900
	await _settle()
	_check(action.text == "Map (underground) (F7)", "Widening should restore the current full label")
	_check(plain.text == "Options" and plain.tooltip_text == "Change preferences",
			"A plain button's tooltip is independent of its label")
	host.queue_free()
	await process_frame
	if not _failed:
		print("Toolbar layout checks passed")
	quit(1 if _failed else 0)
