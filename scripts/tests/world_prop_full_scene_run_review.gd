extends Node
## Review-only: the full pending prop set in the production battle scene, with the
## twelve tree/plant props on their 2x pixel grid drawn at 2x, and the game actually
## running (waves on, player physics on) so the frames show real combat, not a pose.
##
##   --scene res://scenes/tests/world_prop_full_scene_run_review.tscn
##   --assets=<folder with the 1x stone/rubble PNGs>
##   --trees-2x=<folder with the 2x tree PNGs>
##   --frame=<72x72 character frame>
##   --capture-dir=<folder for the frames>

const DISPLAY := 2.0
const TREES := ["conifer_tall", "conifer_broad", "conifer_young", "tree_sapling",
	"sapling_twin", "shrub_round", "shrub_spiky", "tree_dead_large", "tree_dead_medium",
	"tree_bare_forked", "tree_bare_gnarled", "stump_dead"]

## Trees are now 4x their original art size on screen, so the two dead trees frame the
## shot from the side edges instead of sitting behind the player.
const LAYOUT := [
	["tree_dead_large", -770.0, 70.0],
	["tree_dead_medium", 810.0, 225.0],
	["conifer_tall", -180.0, -175.0],
	["conifer_young", 40.0, -160.0],
	["conifer_broad", 185.0, -140.0],
	["tree_sapling", 335.0, -120.0],
	["sapling_twin", 110.0, -55.0],
	["tree_bare_forked", -390.0, -45.0],
	["tree_bare_gnarled", -490.0, 45.0],
	["stump_dead", -300.0, 65.0],
	["shrub_round", -120.0, 160.0],
	["shrub_spiky", 30.0, 225.0],
	["rock_boulder", 620.0, -40.0],
	["boulder_round", 720.0, 60.0],
	["rock_cluster_three", 560.0, 120.0],
	["rock_split", 660.0, 185.0],
	["rock_small", 600.0, 235.0],
	["chunk_angular", 745.0, 255.0],
	["stone_single", 520.0, 265.0],
	["slab_flat", 625.0, 305.0],
	["rock_medium", -455.0, 205.0],
	["rock_stacked_pair", -545.0, 305.0],
	["rubble_brick_pile", -560.0, -65.0],
	["rubble_heap_low", -430.0, 145.0],
	["rubble_brick_scatter", -185.0, 320.0],
	["pebble_cluster", -40.0, 380.0],
	["pebbles_handful", 205.0, 400.0],
]

var output := ""
var asset_dir := ""
var tree_dir := ""
var frame_path := ""
var game: GameRoot
var battle: BattleRoot
var player: PlayerController
var ground: CavernSunlightBackdrop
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
		elif arg.begins_with("--trees-2x="):
			tree_dir = arg.trim_prefix("--trees-2x=")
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
		if not layer.visible or layer.layer < 0:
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
	print("[run_scene] saved %s %s" % [name, str(image.get_size())])


func _capture_clean(name: String) -> void:
	var hidden := _hud()
	if DisplayServer.get_name() != "headless":
		RenderingServer.frame_pre_draw.connect(func() -> void:
			for layer: CanvasLayer in hidden: layer.hide()
		, CONNECT_ONE_SHOT)
	await _capture(name)
	for layer: CanvasLayer in hidden: layer.show()


func _place(name: String, folder: String, contact: Vector2) -> void:
	var path := folder.path_join(name + ".png")
	var image := Image.load_from_file(path)
	if image == null or image.is_empty():
		check(false, "load " + path)
		return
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
	report.append({"name": name, "source": path,
		"frame": [image.get_width(), image.get_height()],
		"art": [used.size.x, used.size.y],
		"screen": [used.size.x * 2, used.size.y * 2],
		"contact": [contact.x, contact.y]})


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
	player._sync_camera()
	player.camera_2d.zoom = Vector2.ONE
	player.camera_2d.reset_smoothing()
	player.camera_2d.force_update_scroll()
	ground._update_area()
	await frames(18)
	_swap_player()
	await frames(8)

	for entry: Array in LAYOUT:
		var name := str(entry[0])
		var folder := tree_dir if TREES.has(name) else asset_dir
		_place(name, folder, Vector2(float(entry[1]), float(entry[2])))
	await frames(30)
	ground._update_area()
	await frames(10)
	check(report.size() == LAYOUT.size(), "all pending props placed")
	await _capture("scene_2x_clean")

	# Real run: waves and player physics back on, no art overrides.
	battle.wave_manager.set_process(true)
	player.set_physics_process(true)
	var marks := [40, 150, 260]
	var previous := 0
	var index := 0
	for mark: int in marks:
		await frames(mark - previous)
		previous = mark
		await _capture("run_%02d" % index)
		print("[run_scene] run_%02d enemies=%d wave=%.1f" % [index,
			battle.wave_manager.enemy_root.get_child_count(),
			battle.wave_manager.wave_time_left])
		index += 1
	await _capture_clean("run_clean")

	print("[run_scene] props=%d checks=%d failures=%s" % [report.size(), checks, str(failures)])
	if not output.is_empty():
		var file := FileAccess.open(output.path_join("verification.json"), FileAccess.WRITE)
		file.store_string(JSON.stringify({"checks": checks, "failures": failures,
			"captures": captures, "display_scale": DISPLAY, "props": report,
			"production_scene": true, "waves_running": true}, "\t"))
		file.close()
	flow.enter_start_page()
	await frames(6)
	game.queue_free()
	await frames(4)
	CampProgression.end_transient_session()
	get_tree().quit(0 if failures.is_empty() else 1)
