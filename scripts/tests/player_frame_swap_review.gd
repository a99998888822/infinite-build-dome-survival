extends Node
## Review-only: swap the player's rendered art for the supplied sheet's frame 1 and
## show it at the 2x display scale in the production battle scene.
##
## Nothing is imported and no shipped asset changes: the frame is read with
## Image.load_from_file, written onto the live player Sprite2D, and the depth proxy
## recomputes the foot anchor for the new texture. Ground, sun receiver material,
## camera and collision body all stay the production ones.
##
##   --scene res://scenes/tests/player_frame_swap_review.tscn
##   --frame=<absolute path to a 72x72 PNG>
##   --tree-assets=<folder with the 1.5x tree PNGs>   (optional context row)
##   --capture-dir=<folder for the frames>

const DISPLAY_SCALE := 2.0
const TREE_DISPLAY := 2.0
const TREES := ["tree_sapling", "conifer_tall"]
const LABEL_WIDTH := 260.0

var output := ""
var frame_path := ""
var tree_dir := ""
var game: GameRoot
var battle: BattleRoot
var player: PlayerController
var ground: CavernSunlightBackdrop
var overlay: CanvasLayer
var labels: Array[Dictionary] = []
var report: Dictionary = {}
var captures: Array[String] = []
var checks := 0
var failures: Array[String] = []


func _ready() -> void:
	WindowSettings._startup_applied = true
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--capture-dir="):
			output = arg.trim_prefix("--capture-dir=")
		elif arg.begins_with("--frame="):
			frame_path = arg.trim_prefix("--frame=")
		elif arg.begins_with("--tree-assets="):
			tree_dir = arg.trim_prefix("--tree-assets=")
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


func _tag(text: String, world_point: Vector2, size := 18, color := Color(0.98, 0.96, 0.9)) -> void:
	var label := Label.new()
	label.text = text
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.custom_minimum_size = Vector2(LABEL_WIDTH, 24)
	label.size = Vector2(LABEL_WIDTH, 24)
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", color)
	label.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.94))
	label.add_theme_constant_override("outline_size", 5)
	overlay.add_child(label)
	labels.append({"label": label, "point": world_point})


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
	print("[player_frame] saved %s %s" % [name, str(image.get_size())])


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


## Screen rect of the pixels the player sprite actually draws, via the world -> UI
## transform the backdrop already publishes.
func _player_screen_rect() -> Rect2:
	var sprite := player.sprite
	var texture := sprite.texture
	var image := texture.get_image()
	if image.is_compressed():
		image.decompress()
	var grid := Vector2i(sprite.hframes, sprite.vframes)
	var frame_size := Vector2(image.get_size()) / Vector2(grid)
	var used := image.get_region(Rect2i(Vector2i(sprite.frame % grid.x, sprite.frame / grid.x) * Vector2i(frame_size), Vector2i(frame_size))).get_used_rect()
	var world_scale: Vector2 = player.visual_anchor.global_scale * sprite.scale
	var origin_offset: Vector2 = sprite.offset + Vector2(used.position) - frame_size * 0.5
	var top_left: Vector2 = player.visual_anchor.global_position + origin_offset * world_scale
	var basis: Vector2 = Vector2(ground.world_to_ui.x.length(), ground.world_to_ui.y.length())
	var screen: Vector2 = ground.world_to_ui * top_left
	return Rect2(screen, Vector2(used.size) * world_scale * basis)


func _place_tree(name: String, contact: Vector2, tag: String) -> void:
	var image := Image.load_from_file(tree_dir.path_join(name + ".png"))
	if image == null or image.is_empty():
		check(false, "load tree " + name)
		return
	image.convert(Image.FORMAT_RGBA8)
	var used := image.get_used_rect()
	var sprite := Sprite2D.new()
	sprite.texture = ImageTexture.create_from_image(image)
	sprite.position = contact
	sprite.scale = Vector2.ONE * TREE_DISPLAY
	sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	sprite.material = ground.decoration_material
	sprite.offset = Vector2(image.get_size()) * 0.5 - Vector2(used.get_center().x, used.end.y)
	sprite.set_meta("scenery", {"kind": "prop", "index": 1, "name": name})
	ground.roots.add_child(sprite)
	ground._decorate_solid(sprite, [sprite] as Array[Node])
	_tag(tag, contact + Vector2(0.0, 8.0))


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

	_zoom(2.0)
	await frames(24)
	ground._update_area()
	await frames(6)
	var before := _player_screen_rect()
	var before_zoom: float = player.camera_2d.zoom.y
	report["before"] = {"texture": player.sprite.texture.resource_path,
		"screen_at_zoom2": [snappedf(before.size.x, 0.1), snappedf(before.size.y, 0.1)],
		"screen_1x": [snappedf(before.size.x / before_zoom, 0.1), snappedf(before.size.y / before_zoom, 0.1)],
		"display_scale": player.visual_anchor.scale.x}
	await _capture_clean("player_before_zoom2")

	# Swap in the supplied frame: one 72x72 cell, drawn at 2x.
	var image := Image.load_from_file(frame_path)
	check(image != null and not image.is_empty(), "load supplied frame")
	if image == null or image.is_empty():
		get_tree().quit(1)
		return
	image.convert(Image.FORMAT_RGBA8)
	var used := image.get_used_rect()
	var texture := ImageTexture.create_from_image(image)
	player.action_animator.enabled = false
	player.sprite.texture = texture
	player.sprite.hframes = 1
	player.sprite.vframes = 1
	player.sprite.frame = 0
	player.sprite.offset = Vector2.ZERO
	player.sprite.centered = true
	player.sprite.flip_h = false
	player.sprite.scale = Vector2.ONE
	player.visual_anchor.scale = Vector2(DISPLAY_SCALE, DISPLAY_SCALE)
	ground._update_area()
	await frames(20)
	ground._update_area()
	await frames(6)
	var after := _player_screen_rect()
	var after_zoom: float = player.camera_2d.zoom.y
	report["after"] = {"texture": frame_path, "frame": [int(image.get_width()), int(image.get_height())],
		"art": [used.size.x, used.size.y],
		"screen_at_zoom2": [snappedf(after.size.x, 0.1), snappedf(after.size.y, 0.1)],
		"screen_1x": [snappedf(after.size.x / after_zoom, 0.1), snappedf(after.size.y / after_zoom, 0.1)],
		"display_scale": DISPLAY_SCALE}
	check(is_equal_approx(player.visual_anchor.scale.x, DISPLAY_SCALE), "player drawn at 2x")
	check(absf(after.size.y / after_zoom - used.size.y * DISPLAY_SCALE) <= 2.0,
		"1:1 screen height matches art x 2")
	_tag("frame 1 @ 2x", Vector2(0.0, 96.0), 20)
	await _capture_clean("player_after_zoom2")

	_zoom(1.0)
	await frames(20)
	await _capture_clean("player_after_zoom1")

	if not tree_dir.is_empty():
		_place_tree("tree_sapling", Vector2(-210.0, 46.0), "tree_sapling 1.5x @2x")
		_place_tree("conifer_tall", Vector2(210.0, 46.0), "conifer_tall 1.5x @2x")
		_tag("player @ 2x", Vector2(0.0, 8.0), 20, Color(0.99, 0.86, 0.42))
		await frames(24)
		await _capture_clean("player_with_trees_zoom1")

	print("[player_frame] checks=%d failures=%s" % [checks, str(failures)])
	if not output.is_empty():
		var file := FileAccess.open(output.path_join("verification.json"), FileAccess.WRITE)
		file.store_string(JSON.stringify({"checks": checks, "failures": failures,
			"captures": captures, "display_scale": DISPLAY_SCALE, "report": report,
			"production_scene": true}, "\t"))
		file.close()
	flow.enter_start_page()
	await frames(6)
	game.queue_free()
	await frames(4)
	CampProgression.end_transient_session()
	get_tree().quit(0 if failures.is_empty() else 1)
