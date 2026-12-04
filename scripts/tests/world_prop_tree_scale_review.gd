extends Node
## Review-only: drops candidate tree sprites into the production battle scene at
## 1x and 2x and photographs them, so pending art can be judged at scene scale.
##
## The sprites are read straight from disk with Image.load_from_file: nothing is
## imported, listed in a scenery config or wired into the battle. The frames keep the
## production ground shader, sun/cloud lighting, cast shadows on the depth-sorted
## scenery root and the real player for scale.
##
## Runs on the private desktop through scripts/tools/run_godot_background.py:
##   --scene res://scenes/tests/world_prop_tree_scale_review.tscn
##   --tree-assets=<absolute folder holding the source PNGs>
##   --capture-dir=<folder for the frames>

const CANDIDATES := [
	"conifer_tall", "conifer_broad", "tree_sapling",
	"sapling_twin", "shrub_round", "shrub_spiky",
]
const DEFAULT_ASSET_DIR := "res://artifacts/incoming/desktop_pending_trees/assets"
const CLOSEUP_CANDIDATE := "conifer_tall"
const LABEL_WIDTH := 240.0

var output := ""
var asset_dir := DEFAULT_ASSET_DIR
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
		elif arg.begins_with("--tree-assets="):
			asset_dir = arg.trim_prefix("--tree-assets=")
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
		var screen: Vector2 = ground.world_to_ui * (entry.point as Vector2)
		label.position = screen - Vector2(LABEL_WIDTH * 0.5, 0.0)


func _label(text: String, size: int, color: Color, width := LABEL_WIDTH) -> Label:
	var label := Label.new()
	label.text = text
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.custom_minimum_size = Vector2(width, 24)
	label.size = Vector2(width, 24)
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", color)
	label.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.94))
	label.add_theme_constant_override("outline_size", 5)
	overlay.add_child(label)
	return label


func _tag(text: String, world_point: Vector2, color := Color(0.98, 0.96, 0.9),
		size := 18, width := LABEL_WIDTH) -> void:
	labels.append({"label": _label(text, size, color, width), "point": world_point})


func _load_sprite(name: String) -> Dictionary:
	var path := asset_dir.path_join(name + ".png")
	var image := Image.load_from_file(path)
	if image == null or image.is_empty():
		check(false, "load " + path)
		return {}
	image.convert(Image.FORMAT_RGBA8)
	var texture := ImageTexture.create_from_image(image)
	return {"texture": texture, "size": Vector2(image.get_size()),
		"used": image.get_used_rect(), "source": path}


## Mirrors CavernPopulationBackdrop._make_solid for an arbitrary texture: the anchor
## is the visible bottom of the artwork, so every sprite stands on its contact line.
func _place_sprite(name: String, data: Dictionary, contact: Vector2, factor: float) -> Sprite2D:
	var sprite := Sprite2D.new()
	sprite.name = "Tree_%s_%dx" % [name, int(factor)]
	sprite.texture = data.texture
	sprite.position = contact
	sprite.scale = Vector2.ONE * factor
	sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	sprite.material = ground.decoration_material
	var used: Rect2i = data.used
	var anchor := Vector2(used.get_center().x, used.end.y)
	sprite.offset = data.size * 0.5 - anchor
	sprite.set_meta("scenery", {"kind": "prop", "index": 1, "name": name, "scale": factor})
	ground.roots.add_child(sprite)
	# Production contact/cast shadow plus the sun receiver material, exactly like a
	# scenery prop the backdrop builds itself.
	ground._decorate_solid(sprite, [sprite] as Array[Node])
	return sprite


func _world_rect(sprite: Sprite2D) -> Rect2:
	var size: Vector2 = sprite.texture.get_size()
	var top_left := sprite.position + (sprite.offset - size * 0.5) * sprite.scale
	return Rect2(top_left, size * sprite.scale)


func _screen_rect(rect: Rect2) -> Rect2:
	var basis := Vector2(ground.world_to_ui.x.length(), ground.world_to_ui.y.length())
	return Rect2(ground.world_to_ui * rect.position, rect.size * basis)


func _clear_placed() -> void:
	for entry: Dictionary in placed:
		(entry.sprite as Sprite2D).queue_free()
	for entry: Dictionary in labels:
		(entry.label as Label).queue_free()
	placed.clear()
	labels.clear()


func _hud_layers() -> Array[CanvasLayer]:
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
	print("[tree_scale] saved %s %s" % [name, str(image.get_size())])


func _capture_clean(name: String) -> void:
	var hidden := _hud_layers()
	if DisplayServer.get_name() != "headless":
		RenderingServer.frame_pre_draw.connect(func() -> void:
			for layer: CanvasLayer in hidden: layer.hide()
		, CONNECT_ONE_SHOT)
	await _capture(name)
	for layer: CanvasLayer in hidden: layer.show()


func _set_zoom(zoom: float, point: Vector2) -> void:
	player.global_position = point
	player._sync_camera()
	player.camera_2d.zoom = Vector2.ONE * zoom
	player.camera_2d.reset_smoothing()
	player.camera_2d.force_update_scroll()
	ground._update_area()


## Two rows (1x above, 2x below) of the candidate sprites around the player.
func _build_rows(spacing: float, row_1x: float, row_2x: float, layout: String) -> void:
	_clear_placed()
	var feet := 0.0
	var columns := CANDIDATES.size()
	for row: Dictionary in [{"factor": 1.0, "offset": row_1x},
			{"factor": 2.0, "offset": row_2x}]:
		var factor: float = row.factor
		var contact_y := feet + float(row.offset)
		for i in columns:
			var name: String = CANDIDATES[i]
			var data := _load_sprite(name)
			if data.is_empty():
				continue
			var contact := Vector2((i - (columns - 1) * 0.5) * spacing, contact_y)
			var sprite := _place_sprite(name, data, contact, factor)
			var tag := "%s %s" % [name, "1x" if is_equal_approx(factor, 1.0) else "2x"]
			_tag(tag, contact + Vector2(0.0, 8.0), Color(0.98, 0.96, 0.9),
				15 if spacing < 200.0 else 17, spacing)
			placed.append({"name": name, "factor": factor, "layout": layout, "sprite": sprite,
				"used": data.used, "size": data.size, "source": data.source, "contact": contact})


func _measure(layout: String) -> void:
	ground._update_area()
	var collected: Array[Dictionary] = []
	for entry: Dictionary in placed:
		if entry.layout != layout:
			continue
		var sprite := entry.sprite as Sprite2D
		var screen := _screen_rect(_world_rect(sprite))
		var row := {"layout": layout, "name": entry.name, "scale": entry.factor,
			"texture": [int(entry.size.x), int(entry.size.y)],
			"visible": [int(entry.used.size.x), int(entry.used.size.y)],
			"world_contact": [entry.contact.x, entry.contact.y],
			"world_height": _world_rect(sprite).size.y,
			"screen_height": screen.size.y, "screen_width": screen.size.x,
			"screen_rect": [screen.position.x, screen.position.y, screen.size.x, screen.size.y]}
		report.append(row)
		collected.append(row)
	var names: Array[String] = []
	for row: Dictionary in collected:
		if not names.has(str(row.name)): names.append(str(row.name))
	for name: String in names:
		var one := 0.0
		var two := 0.0
		for row: Dictionary in collected:
			if row.name != name: continue
			if is_equal_approx(row.scale, 1.0): one = row.screen_height
			if is_equal_approx(row.scale, 2.0): two = row.screen_height
		check(one > 0.0 and two > 0.0, "both scales rendered for " + name + " (" + layout + ")")
		if one > 0.0 and two > 0.0:
			check(absf(two / one - 2.0) < 0.12, "2x is twice the 1x screen height for " + name + " (" + layout + ")")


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
	check(flow.get_current_state() == MainFlowCoordinator.STATE_WAVE_COMBAT, "battle reached wave combat")
	player = battle.player
	ground = get_tree().get_first_node_in_group("battle_cavern") as CavernSunlightBackdrop
	check(ground != null and ground.initialized, "production battle backdrop initialized")
	if ground == null or player == null:
		get_tree().quit(1)
		return
	battle.wave_manager.set_process(false)
	battle.wave_manager.clear_enemies()
	player.set_physics_process(false)
	overlay = CanvasLayer.new()
	overlay.layer = 40
	add_child(overlay)

	# 1) Whole-scene framing at 1:1, player between the two rows.
	_set_zoom(1.0, Vector2.ZERO)
	await frames(24)
	_build_rows(230.0, 70.0, 200.0, "scene")
	await frames(30)
	await _measure("scene")
	await _capture("scene_rows_hud")
	await _capture_clean("scene_rows_clean")

	# 2) Same comparison at 2x camera zoom (each world pixel becomes 2 screen pixels),
	#    tightened so all six candidates of both rows stay in frame.
	_set_zoom(2.0, Vector2.ZERO)
	await frames(16)
	_build_rows(150.0, 62.0, 152.0, "zoom2")
	await frames(30)
	await _measure("zoom2")
	await _capture_clean("rows_zoom2")

	# 3) Pixel-level pair: the same sprite at 1x and 2x, 4x camera zoom.
	_clear_placed()
	_set_zoom(4.0, Vector2.ZERO)
	await frames(12)
	var closeup := _load_sprite(CLOSEUP_CANDIDATE)
	if not closeup.is_empty():
		var one := Vector2(-130.0, 74.0)
		var two := Vector2(110.0, 74.0)
		var sprite_1x := _place_sprite(CLOSEUP_CANDIDATE, closeup, one, 1.0)
		var sprite_2x := _place_sprite(CLOSEUP_CANDIDATE, closeup, two, 2.0)
		_tag("%s  1x" % CLOSEUP_CANDIDATE, one + Vector2(0.0, 6.0), Color(0.98, 0.96, 0.9), 20)
		_tag("%s  2x" % CLOSEUP_CANDIDATE, two + Vector2(0.0, 6.0), Color(0.98, 0.96, 0.9), 20)
		placed.append({"name": CLOSEUP_CANDIDATE, "factor": 1.0, "layout": "pair", "sprite": sprite_1x,
			"used": closeup.used, "size": closeup.size, "source": closeup.source, "contact": one})
		placed.append({"name": CLOSEUP_CANDIDATE, "factor": 2.0, "layout": "pair", "sprite": sprite_2x,
			"used": closeup.used, "size": closeup.size, "source": closeup.source, "contact": two})
	await frames(30)
	await _measure("pair")
	await _capture_clean("pair_zoom4")

	print("[tree_scale] measured %d placements, %d checks, %d failures" % [report.size(), checks, failures.size()])
	if not output.is_empty():
		var file := FileAccess.open(output.path_join("verification.json"), FileAccess.WRITE)
		file.store_string(JSON.stringify({"checks": checks, "failures": failures,
			"captures": captures, "asset_dir": asset_dir, "candidates": CANDIDATES,
			"placements": report, "production_scene": true, "art_overrides": false,
			"hud_hidden_for_clean_shots": true}, "\t"))
		file.close()
	print("[tree_scale] failures: ", failures)
	flow.enter_start_page()
	await frames(6)
	game.queue_free()
	await frames(4)
	CampProgression.end_transient_session()
	get_tree().quit(0 if failures.is_empty() else 1)
