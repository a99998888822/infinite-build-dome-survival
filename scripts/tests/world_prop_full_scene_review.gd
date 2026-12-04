extends Node
## Review-only: one populated battle scene with every pending prop (12 trees/plants +
## 15 stones/rubble), the supplied character frame at 2x, and a second pass where the
## seven tree/plant sprites use the new 1.5x pixel set.
##
## Nothing is imported or wired into a scenery config: PNGs are read with
## Image.load_from_file and placed on the production depth-sorted scenery root, so
## ground, sun lighting, cast shadows and the player keep the real pipeline.
##
##   --scene res://scenes/tests/world_prop_full_scene_review.tscn
##   --assets=<folder with all pending 1x PNGs>
##   --trees-1p5x=<folder with the seven 1.5x PNGs>
##   --frame=<72x72 character frame>
##   --capture-dir=<folder for the frames>

const DISPLAY := 2.0
const TREES := ["conifer_tall", "conifer_broad", "conifer_young", "tree_sapling",
	"sapling_twin", "shrub_round", "shrub_spiky"]

## One curated clearing: a dead-tree copse on the left, a small conifer grove behind the
## player, a rock outcrop on the right, and loose rubble/pebbles along the front path.
## Coordinates are world units; the player stands at the origin.
const LAYOUT := [
	["tree_dead_large", -580.0, -215.0],
	["tree_dead_medium", 450.0, -235.0],
	["tree_bare_gnarled", -470.0, -120.0],
	["tree_bare_forked", -350.0, -55.0],
	["stump_dead", -300.0, 35.0],
	["conifer_tall", -90.0, -205.0],
	["conifer_young", 65.0, -190.0],
	["conifer_broad", 195.0, -170.0],
	["tree_sapling", 325.0, -145.0],
	["sapling_twin", 125.0, -105.0],
	["rock_boulder", 650.0, -75.0],
	["boulder_round", 745.0, 25.0],
	["rock_cluster_three", 585.0, 70.0],
	["rock_split", 705.0, 130.0],
	["rock_small", 615.0, 165.0],
	["chunk_angular", 775.0, 180.0],
	["stone_single", 545.0, 205.0],
	["slab_flat", 665.0, 245.0],
	["rock_medium", -430.0, 130.0],
	["rock_stacked_pair", -555.0, 215.0],
	["rubble_brick_pile", -505.0, -35.0],
	["rubble_heap_low", -385.0, 95.0],
	["rubble_brick_scatter", -255.0, 225.0],
	["shrub_round", -150.0, 200.0],
	["shrub_spiky", 45.0, 250.0],
	["pebble_cluster", -55.0, 305.0],
	["pebbles_handful", 165.0, 325.0],
]

var output := ""
var asset_dir := ""
var tree_dir := ""
var frame_path := ""
var game: GameRoot
var battle: BattleRoot
var player: PlayerController
var ground: CavernSunlightBackdrop
var overlay: CanvasLayer
var placed: Dictionary = {}
var report: Array[Dictionary] = []
var captures: Array[String] = []
var checks := 0
var failures: Array[String] = []


func _ready() -> void:
	WindowSettings._startup_applied = true
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--capture-dir="):
			output = arg.trim_prefix("--capture-dir=")
		elif arg.begins_with("--assets="):
			asset_dir = arg.trim_prefix("--assets=")
		elif arg.begins_with("--trees-1p5x="):
			tree_dir = arg.trim_prefix("--trees-1p5x=")
		elif arg.begins_with("--frame="):
			frame_path = arg.trim_prefix("--frame=")
	_run.call_deferred()


func frames(count: int = 6) -> void:
	for _i in count:
		await get_tree().process_frame


func check(ok: bool, label: String) -> void:
	checks += 1
	if ok: return
	failures.append(label)
	push_error(label)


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
	print("[full_scene] saved %s %s" % [name, str(image.get_size())])


func _capture_clean(name: String) -> void:
	var hidden := _hud()
	if DisplayServer.get_name() != "headless":
		RenderingServer.frame_pre_draw.connect(func() -> void:
			for layer: CanvasLayer in hidden: layer.hide()
		, CONNECT_ONE_SHOT)
	await _capture(name)
	for layer: CanvasLayer in hidden: layer.show()


## One scenery sprite: visible bottom row on the contact line, 2x display, production
## decoration material plus contact/cast shadow.
func _place(name: String, folder: String, contact: Vector2) -> Sprite2D:
	var path := folder.path_join(name + ".png")
	var image := Image.load_from_file(path)
	if image == null or image.is_empty():
		check(false, "load " + path)
		return null
	image.convert(Image.FORMAT_RGBA8)
	var used := image.get_used_rect()
	var sprite := Sprite2D.new()
	sprite.name = "Prop_" + name
	sprite.texture = ImageTexture.create_from_image(image)
	sprite.position = contact
	sprite.scale = Vector2.ONE * DISPLAY
	sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	sprite.material = ground.decoration_material
	sprite.offset = Vector2(image.get_size()) * 0.5 - Vector2(used.get_center().x, used.end.y)
	sprite.set_meta("scenery", {"kind": "prop", "index": 1, "name": name})
	ground.roots.add_child(sprite)
	ground._decorate_solid(sprite, [sprite] as Array[Node])
	report.append({"name": name, "folder": folder, "source": path,
		"frame": [image.get_width(), image.get_height()],
		"contact": [contact.x, contact.y]})
	return sprite


func _replace_tree(name: String) -> void:
	var old: Sprite2D = placed.get(name)
	var contact := old.position if old != null else Vector2.ZERO
	if old != null:
		old.queue_free()
	var sprite := _place(name, tree_dir, contact)
	if sprite != null:
		placed[name] = sprite


func _swap_player() -> void:
	var image := Image.load_from_file(frame_path)
	check(image != null and not image.is_empty(), "load character frame")
	if image == null or image.is_empty():
		return
	image.convert(Image.FORMAT_RGBA8)
	player.action_animator.enabled = false
	player.sprite.texture = ImageTexture.create_from_image(image)
	player.sprite.hframes = 1
	player.sprite.vframes = 1
	player.sprite.frame = 0
	player.sprite.offset = Vector2.ZERO
	player.sprite.centered = true
	player.sprite.scale = Vector2.ONE
	player.visual_anchor.scale = Vector2(DISPLAY, DISPLAY)
	ground._update_area()


func _zoom(value: float) -> void:
	player._sync_camera()
	player.camera_2d.zoom = Vector2.ONE * value
	player.camera_2d.reset_smoothing()
	player.camera_2d.force_update_scroll()
	ground._update_area()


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
	player.set_process(false)
	player.global_position = Vector2.ZERO
	overlay = CanvasLayer.new()
	overlay.layer = 40
	add_child(overlay)
	_zoom(1.0)
	await frames(20)
	_swap_player()
	await frames(10)

	for entry: Array in LAYOUT:
		var sprite := _place(str(entry[0]), asset_dir, Vector2(float(entry[1]), float(entry[2])))
		if sprite != null:
			placed[str(entry[0])] = sprite
	await frames(30)
	ground._update_area()
	await frames(10)
	check(report.size() == LAYOUT.size(), "all pending props placed")
	await _capture("scene_all_1x")
	await _capture_clean("scene_all_1x_clean")

	# Candidate: the seven tree/plant props at the new 1.5x pixel density, everything
	# else unchanged, identical camera and layout.
	for name: String in TREES:
		_replace_tree(name)
	await frames(26)
	ground._update_area()
	await frames(8)
	await _capture("scene_new_trees")
	await _capture_clean("scene_new_trees_clean")

	_zoom(1.6)
	await frames(20)
	await _capture_clean("scene_new_trees_zoom")

	print("[full_scene] props=%d checks=%d failures=%s" % [report.size(), checks, str(failures)])
	if not output.is_empty():
		var file := FileAccess.open(output.path_join("verification.json"), FileAccess.WRITE)
		file.store_string(JSON.stringify({"checks": checks, "failures": failures,
			"captures": captures, "display_scale": DISPLAY, "props": report,
			"tree_1p5x": TREES, "production_scene": true}, "\t"))
		file.close()
	flow.enter_start_page()
	await frames(6)
	game.queue_free()
	await frames(4)
	CampProgression.end_transient_session()
	get_tree().quit(0 if failures.is_empty() else 1)
