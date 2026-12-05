extends SceneTree

const Creator = preload("res://scripts/ccb_native/ccb_creator_view.gd")
const Terminal = preload("res://scripts/ccb_native/ccb_terminal_overlay.gd")

var failed := false


func _initialize() -> void:
	_run.call_deferred()


func _check(condition: bool, message: String) -> void:
	if not condition:
		failed = true
		push_error(message)


func _run() -> void:
	var terminal := Terminal.new()
	var creator := Creator.new()
	root.add_child(terminal)
	root.add_child(creator)
	var page := {
		"tab": 2, "tabs": ["Points", "Scenario", "Profession", "Background", "Stats", "Traits", "Skills", "Summary"],
		"lang": "en", "expanded": true, "name": "Alex", "gender": "Male", "outfit": "Female",
		"age": "25", "scenario": "Evacuee", "profession": "Survivor", "balance": "", "rating": "",
		"filterable": true, "reroll": false, "browse": "", "next_key": "Tab", "list": "Professions",
		"focused": 9, "title": "Student", "action": "Choose", "lines": [], "scroll": 0,
	}
	var listing := {"filter": "s", "total": 12, "rows": [
		[3, "Survivor", true, true, ""], [9, "Student", false, true, ""],
	]}
	var frame := {"valid": true, "generation": 1, "creator": [page, listing]}
	terminal.update_frame(frame)
	creator.present(frame, terminal.creator_dialog_only)
	_check(creator.visible and not terminal.visible, "The character page owns the full viewport")
	_check(creator.rows.is_selected(1) and creator.rows.get_item_text(0).begins_with("✓")
			and creator.rows.get_item_custom_fg_color(0) == Creator.GREEN, "Browsing must preserve the applied choice")

	var fewer := listing.duplicate(true)
	fewer.rows.remove_at(0)
	frame.creator = [page, fewer]
	creator.present(frame, false)
	var counts := creator.list_header.find_children("*", "Label", true, false)
	_check(counts.any(func(label: Label) -> bool: return label.text == "1/12 items"),
			"The same filter can yield a different number of rows")

	frame = {"valid": true, "generation": 2, "creator_dialog": 0}
	terminal.update_frame(frame)
	creator.present(frame, terminal.creator_dialog_only)
	_check(creator.visible and not terminal.visible and creator.generation < 0,
			"A tab transition must keep the completed page on screen")

	var rect := Rect2i(8, 4, 20, 6)
	frame.creator_dialog = 14
	frame.windows = [{"id": 14, "owner_id": 14, "rect": rect, "clip": rect, "blocking": true}]
	frame.modal_rect = rect
	terminal.update_frame(frame)
	creator.present(frame, terminal.creator_dialog_only)
	_check(creator.visible and creator.input_shield.visible and terminal.visible and terminal.creator_dialog_only,
			"A native prompt must be drawn over a non-interactive character page")
	_check(terminal.modal_contains(Vector2i(9, 5)) and not terminal.modal_contains(Vector2i.ZERO),
			"Only the foreground prompt should receive terminal pointer input")

	frame = {"valid": true, "generation": 3}
	terminal.update_frame(frame)
	creator.present(frame, terminal.creator_dialog_only)
	_check(not creator.visible and terminal.visible and not terminal.creator_dialog_only,
			"Leaving character creation must restore the normal terminal")
	creator.queue_free()
	terminal.queue_free()
	await process_frame
	if not failed:
		print("Character creator view checks passed")
	quit(1 if failed else 0)
