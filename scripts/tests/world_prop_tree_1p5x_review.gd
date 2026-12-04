extends Node
## Review-only: the pending trees at 1.5x pixel density, displayed at 2x in the
## production battle scene, against the shipped 1x art displayed at the same 2x.
##
## Row A = shipped 1x art, row B = new 1.5x art, both drawn with sprite scale 2 and the
## production ground, sun receiver material, cast shadows and depth sorting. Nothing is
## imported or wired into a scenery config: the PNGs are read with Image.load_from_file.
##
##   --scene res://scenes/tests/world_prop_tree_1p5x_review.tscn
##   --one-x-dir=<folder with the shipped 1x PNGs>
##   --one-five-x-dir=<folder with the cropped 1.5x PNGs>
##   --capture-dir=<folder for the frames>

const CANDIDATES := [
	"conifer_tall", "conifer_broad", "conifer_young", "tree_sapling",
	"sapling_twin", "shrub_round", "shrub_spiky",
]
const DISPLAY := 2.0
const LABEL_WIDTH := 240.0
const PAIR_CANDIDATE := "conifer_tall"
## The 2x layout is tight, so the sparse middle column holds the short shrub and the
## tallest sapling stands off-centre; otherwise the tree would cover the player.
const ZOOM_ORDER := ["conifer_tall", "conifer_broad", "tree_sapling", "shrub_round",
	"shrub_spiky", "conifer_young", "sapling_twin"]

var output := ""
var one_x_dir := ""
var one_five_x_dir := ""
var game: GameRoot
var battle: BattleRoot
var player: PlayerController
var ground: CavernSunlightBackdrop
var overlay: CanvasLayer
var labels: Array[Dictionary] = []
var placed: Array[Dictionary] = []
var report: Array[Dictionary] = []
var captures: Array[String] = []
var checks := 0
var failures: Array[String] = []


func _ready() -> void:
	WindowSettings._startup_applied = true
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--capture-dir="):
			output = arg.trim_prefix("--capture-dir=")
		elif arg.begins_with("--one-x-dir="):
			one_x_dir = arg.trim_prefix("--one-x-dir=")
		elif arg.begins_with("--one-five-x-dir="):
			one_five_x_dir = arg.trim_prefix("--one-five-x-dir=")
	_run.call_deferred()


func frames(count: int = 6) -> void:
	for _i in count:
		await get_tree().process_frame


func check(ok: bool, label: String) -> void:
	checks += 1
	if ok: return
	failures.append(label)
	push_error(label)


func _process(_delta: float) -> void:
	if not is_instance_valid(ground) or not ground.initialized:
		return
	for entry: Dictionary in labels:
		var label := entry.label as Label
		if not is_instance_valid(label) or not label.visible:
			continue
		label.position = ground.world_to_ui * (entry.point as Vector2) - Vector2(LABEL_WIDTH * 0.5, 0.0)


func _tag(text: String, world_point: Vector2, color := Color(0.98, 0.96, 0.9),
		size := 16, width := LABEL_WIDTH) -> void:
	var label := Label.new()
	label.text = text
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.custom_minimum_size = Vector2(width, 22)
	label.size = Vector2(width, 22)
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", color)
	label.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.94))
	label.add_theme_constant_override("outline_size", 5)
	overlay.add_child(label)
	labels.append({"label": label, "point": world_point})


func _load(name: String, folder: String) -> Dictionary:
	var path := folder.path_join(name + ".png")
	var image := Image.load_from_file(path)
	if image == null or image.is_empty():
		check(false, "load " + path)
		return {}
	image.convert(Image.FORMAT_RGBA8)
	return {"texture": ImageTexture.create_from_image(image),
		"size": Vector2(image.get_size()), "used": image.get_used_rect(), "source": path}


## Mirrors CavernPopulationBackdrop._make_solid: the visible bottom row is the anchor.
func _place(name: String, data: Dictionary, contact: Vector2, tag_text: String, tag_size := 16,
		tag_width := LABEL_WIDTH) -> Sprite2D:
	var sprite := Sprite2D.new()
	sprite.name = tag_text.replace(" ", "_").replace("/", "_")
	sprite.texture = data.texture
	sprite.position = contact
	sprite.scale = Vector2.ONE * DISPLAY
	sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	sprite.material = ground.decoration_material
	var used: Rect2i = data.used
	sprite.offset = data.size * 0.5 - Vector2(used.get_center().x, used.end.y)
	sprite.set_meta("scenery", {"kind": "prop", "index": 1, "name": name})
	ground.roots.add_child(sprite)
	ground._decorate_solid(sprite, [sprite] as Array[Node])
	_tag(tag_text, contact + Vector2(0.0, 8.0), Color(0.98, 0.96, 0.9), tag_size, tag_width)
	return sprite


func _world_rect(sprite: Sprite2D) -> Rect2:
	var size: Vector2 = sprite.texture.get_size()
	return Rect2(sprite.position + (sprite.offset - size * 0.5) * sprite.scale, size * sprite.scale)


func _screen_rect(rect: Rect2) -> Rect2:
	var basis := Vector2(ground.world_to_ui.x.length(), ground.world_to_ui.y.length())
	return Rect2(ground.world_to_ui * rect.position, rect.size * basis)


func _clear() -> void:
	for entry: Dictionary in placed:
		(entry.sprite as Sprite2D).queue_free()
	for entry: Dictionary in labels:
		(entry.label as Label).queue_free()
	placed.clear()
	labels.clear()


func _hud() -> Array[CanvasLayer]:
	var layers: Array[CanvasLayer] = []
	for node: Node in get_tree().root.find_children("*", "CanvasLayer", true, false):
		var layer := node as CanvasLayer
		if layer == overlay or not layer.visible or layer.layer < 0:
			continue
		layers.append(layer)
	return layers


func _capture(name: String) -> void:
	if output.is_empty():
		return
	await RenderingServer.frame_post_draw
	var image := get_tree().root.get_texture().get_image()
	check(image.save_png(output.path_join(name + ".png")) == OK, "capture " + name)
	captures.append(name)
	print("[tree_1p5x] saved %s %s" % [name, str(image.get_size())])


func _capture_clean(name: String) -> void:
	var hidden := _hud()
	if DisplayServer.get_name() != "headless":
		RenderingServer.frame_pre_draw.connect(func() -> void:
			for layer: CanvasLayer in hidden: layer.hide()
		, CONNECT_ONE_SHOT)
	await _capture(name)
	for layer: CanvasLayer in hidden: layer.show()


func _zoom(value: float) -> void:
	player._sync_camera()
	player.camera_2d.zoom = Vector2.ONE * value
	player.camera_2d.reset_smoothing()
	player.camera_2d.force_update_scroll()
	ground._update_area()


func _rows(order: Array, spacing: float, y_one_x: float, y_one_five_x: float) -> void:
	_clear()
	var columns := order.size()
	for row: Dictionary in [
			{"dir": one_x_dir, "y": y_one_x, "suffix": "1x", "label": "shipped 1x art"},
			{"dir": one_five_x_dir, "y": y_one_five_x, "suffix": "1.5x", "label": "new 1.5x art"}]:
		for i in columns:
			var name: String = order[i]
			var data := _load(name, str(row.dir))
			if data.is_empty():
				continue
			var contact := Vector2((i - (columns - 1) * 0.5) * spacing, float(row.y))
			var text := "%s %s" % [name, row.suffix]
			var sprite := _place(name, data, contact, text, 14 if spacing < 200.0 else 16, spacing)
			placed.append({"name": name, "suffix": row.suffix, "sprite": sprite,
				"size": data.size, "source": data.source, "contact": contact})


func _measure() -> void:
	ground._update_area()
	for entry: Dictionary in placed:
		var screen := _screen_rect(_world_rect(entry.sprite as Sprite2D))
		report.append({"name": entry.name, "art": entry.suffix, "display": DISPLAY,
			"texture": [int(entry.size.x), int(entry.size.y)],
			"screen": [round(screen.size.x), round(screen.size.y)],
			"source": entry.source})


func _run() -> void:
	if not output.is_empty():
		DirAccess.make_dir_recursive_absolute(output)
	CampProgression.begin_transient_session()
	get_tree().root.unfocusable = true
	get_tree().root.size = Vector2i(1920, 1080)
	Engine.max_fps = 60
	if DisplayServer.get_name() != "headless":
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	game = load("res://scenes/core/game_root.tscn").instantiate() as GameRoot
	get_tree().root.add_child(game)
	get_tree().current_scene = game
	await frames(12)
	var flow := game.get_main_flow_coordinator()
	flow.enter_battle_selection("character_void_hunter", [])
	await frames()
	check(flow.confirm_character_selection(), "production character selection")
	await frames(16)
	battle = (game.get_node("SceneDirector") as GameSceneDirector).battle_root
	if flow.get_current_state() == MainFlowCoordinator.STATE_COMBAT_GUIDE:
		battle.combat_guide.skip_button.pressed.emit()
		await frames()
	check(flow.get_current_state() == MainFlowCoordinator.STATE_WAVE_COMBAT, "wave combat reached")
	player = battle.player
	ground = get_tree().get_first_node_in_group("battle_cavern") as CavernSunlightBackdrop
	check(ground != null and ground.initialized, "battle backdrop initialized")
	if ground == null or player == null:
		get_tree().quit(1)
		return
	battle.wave_manager.set_process(false)
	battle.wave_manager.clear_enemies()
	player.set_physics_process(false)
	player.global_position = Vector2.ZERO
	overlay = CanvasLayer.new()
	overlay.layer = 40
	add_child(overlay)

	# 1:1 camera: both rows at their real in-game size, player for reference.
	_zoom(1.0)
	await frames(20)
	_rows(CANDIDATES, 230.0, 150.0, 320.0)
	await frames(30)
	_measure()
	for name: String in CANDIDATES:
		var one := Vector2.ZERO
		var two := Vector2.ZERO
		for row: Dictionary in report:
			if row.name != name: continue
			if row.art == "1x": one = Vector2(row.screen[0], row.screen[1])
			if row.art == "1.5x": two = Vector2(row.screen[0], row.screen[1])
		check(one.x > 0.0 and two.x > 0.0, "both arts rendered for " + name)
		if one.x > 0.0 and two.x > 0.0:
			check(absf(two.y / one.y - 1.5) < 0.08, "1.5x art is 1.5x taller on screen for " + name)
	await _capture("scene_rows_hud")
	await _capture_clean("scene_rows_clean")

	# 2x camera: each world pixel becomes two screen pixels.
	_zoom(2.0)
	await frames(14)
	_rows(ZOOM_ORDER, 130.0, 70.0, 160.0)
	await frames(26)
	await _capture_clean("rows_zoom2")

	# Pair: the same tree in both densities, 2x display, close to the player.
	_clear()
	_zoom(2.0)
	await frames(10)
	var old_data := _load(PAIR_CANDIDATE, one_x_dir)
	var new_data := _load(PAIR_CANDIDATE, one_five_x_dir)
	if not old_data.is_empty():
		_place(PAIR_CANDIDATE, old_data, Vector2(-150.0, 90.0), "%s 1x art @ 2x" % PAIR_CANDIDATE, 18)
	if not new_data.is_empty():
		_place(PAIR_CANDIDATE, new_data, Vector2(150.0, 90.0), "%s 1.5x art @ 2x" % PAIR_CANDIDATE, 18)
	await frames(26)
	await _capture_clean("pair_zoom2")

	print("[tree_1p5x] %d placements, %d checks, %d failures" % [report.size(), checks, failures.size()])
	if not output.is_empty():
		var file := FileAccess.open(output.path_join("verification.json"), FileAccess.WRITE)
		file.store_string(JSON.stringify({"checks": checks, "failures": failures,
			"captures": captures, "display_scale": DISPLAY, "candidates": CANDIDATES,
			"one_x_dir": one_x_dir, "one_five_x_dir": one_five_x_dir,
			"placements": report, "production_scene": true}, "\t"))
		file.close()
	print("[tree_1p5x] failures: ", failures)
	flow.enter_start_page()
	await frames(6)
	game.queue_free()
	await frames(4)
	CampProgression.end_transient_session()
	get_tree().quit(0 if failures.is_empty() else 1)
