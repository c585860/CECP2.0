extends SceneTree

const Effects = preload("res://scripts/ccb_native/ccb_world_effects.gd")
const Terminal = preload("res://scripts/ccb_native/ccb_terminal_overlay.gd")
const Preview = preload("res://scripts/ccb_native/ccb_craft_preview.gd")
const Tiles = preload("res://scripts/undead_tiles.gd")
const FONT = preload("res://art/fonts/SarasaFixedSC-Regular.ttf")

var errors := 0
var surface := SubViewport.new()
var map_layer := Control.new()
var effects := Effects.new()
var view_origin := Vector2(51, 68)
var zoom := 32
var snapshot := {"valid": true, "origin": Vector2i(51, 68), "size": Vector2i(3, 3), "tile_stride": 48}


func _initialize() -> void:
	call_deferred("run")


func check(ok: bool, label: String) -> void:
	print("[", "PASS" if ok else "FAIL", "] ", label)
	if not ok:
		errors += 1


func pixels() -> Image:
	await RenderingServer.frame_post_draw
	return surface.get_texture().get_image()


func draw_map() -> void:
	effects.draw_overlays(map_layer, snapshot, view_origin, zoom, FONT)


func run() -> void:
	surface.size = Vector2i(240, 140)
	surface.transparent_bg = true
	surface.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(surface)
	surface.add_child(map_layer)
	map_layer.size = surface.size
	map_layer.draw.connect(draw_map)
	var cells := PackedByteArray()
	cells.resize(9 * 48)
	var offset := 4 * 48
	cells[offset + 24] = Effects.TILE_FLAG_OVERLAY
	cells[offset + 44] = Effects.OV_SOUND
	cells.encode_u32(offset + 32, 63)
	cells.encode_u32(offset + 36, 0xff00ffff)
	snapshot.tiles = cells
	effects.sync_snapshot(snapshot)
	for scale_px in [16, 32, 52]:
		zoom = scale_px
		view_origin = Vector2(50.5, 68.25)
		map_layer.queue_redraw()
		var img := await pixels()
		var center := (Vector2(52.5, 69.5) - view_origin) * zoom
		var whole := img.get_used_rect()
		check(whole.has_area() and Vector2(whole.get_center()).distance_to(center) <= 1.5, "声音标记世界坐标与圆心 %d px" % zoom)
		# Only the glyph is opaque. The animated ring has lower alpha.
		for y in range(img.get_height()):
			for x in range(img.get_width()):
				if img.get_pixel(x, y).a < 0.72:
					img.set_pixel(x, y, Color.TRANSPARENT)
		var glyph := img.get_used_rect()
		check(glyph.has_area() and Vector2(glyph.get_center()).distance_to(center) <= 1.5, "问号字形居中 %d px" % zoom)
	snapshot.has_overlays = false
	effects.sync_snapshot(snapshot)
	map_layer.queue_redraw()
	check(not (await pixels()).get_used_rect().has_area(), "移除声音后清空标记")
	map_layer.hide()

	var term := Terminal.new()
	surface.add_child(term)
	term.configure_font(FONT, 8, 20, 16)
	var preview := Preview.new()
	term.add_child(preview)
	var reference := Control.new()
	surface.add_child(reference)
	reference.position = Vector2(120, 0)
	reference.draw.connect(func() -> void:
		var baseline := roundf((60.0 + FONT.get_ascent(16) - FONT.get_descent(16)) * 0.5)
		reference.draw_string(FONT, Vector2(0, baseline), "暂无贴图", HORIZONTAL_ALIGNMENT_CENTER, 88, 16, Color.LIGHT_GRAY))
	var item := {"rect": Rect2i(0, 0, 11, 3), "item_id": "nonexistent_preview_fixture", "variant": "", "fallback_cp": 63, "fallback_fg": 0xffffffff}
	preview.update_preview(item, true)
	var missing := await pixels()
	var area := Rect2i(0, 0, 88, 60)
	var expected := missing.get_region(Rect2i(120, 0, 88, 60))
	check(expected.get_used_rect().has_area() and missing.get_region(area).get_data() == expected.get_data(), "缺图时实际像素显示「暂无贴图」")
	item.item_id = "bat"
	preview.update_preview(item, false)
	check((await pixels()).get_region(area).get_data() == expected.get_data(), "关闭贴图时显示「暂无贴图」")
	check(Tiles.set_active_tileset("builtin_undead_people"), "加载测试图集")
	preview.update_preview(item, true)
	var product := (await pixels()).get_region(area)
	check(product.get_used_rect().has_area() and product.get_data() != expected.get_data(), "切回有图成品后绘制真实贴图")
	var broken: Dictionary = Tiles.get_tile_entry(Tiles.resolve_tile_id("bat")).duplicate(true)
	broken.fg = 2147483647
	broken.bg = []
	Tiles._tiles["missing_sprite_fixture"] = broken
	item.item_id = "missing_sprite_fixture"
	preview.update_preview(item, true)
	check((await pixels()).get_region(area).get_data() == expected.get_data(), "图集条目无有效画面时显示「暂无贴图」")
	item.clip = Rect2i(0, 1, 11, 2)
	preview.update_preview(item, true)
	var cropped := (await pixels()).get_region(area)
	var bottom := Rect2i(0, 20, 88, 40)
	check(not cropped.get_region(Rect2i(0, 0, 88, 20)).get_used_rect().has_area() and
			cropped.get_region(bottom).get_data() == expected.get_region(bottom).get_data(), "滚动裁剪文字时保留原始基线")
	preview.clear_preview()
	check(not (await pixels()).get_region(area).get_used_rect().has_area(), "清空预览后无残留")
	print("[RESULT] failures=", errors)
	quit(int(errors != 0))
