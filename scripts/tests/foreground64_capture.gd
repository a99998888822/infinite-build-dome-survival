extends Node
## Review capture: the 64x64 corner artwork installed in the production battle
## scene at a chosen screen scale. Offsets anchor each visible corner exactly on
## the screen corner, so only the artwork size changes between runs. No other
## art, camera or gameplay override is applied here.

const REVIEW_DIR := "res://assets/sprites/background/cavern/foreground64_review/"

var game: GameRoot
var battle: BattleRoot
var player: PlayerController
var ground: CavernBattleBackdrop
var capture_dir := ""
var view := Vector2i(1920, 1080)
var shipped := false
var screen_scale := 2.0
var report := {"screen_scale": 2.0, "view": [], "assets": [], "captures": []}

func _ready() -> void:
	WindowSettings._startup_applied = true
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--capture-dir="): capture_dir = arg.trim_prefix("--capture-dir=")
		if arg.begins_with("--view="):
			var parts := arg.trim_prefix("--view=").split("x")
			if parts.size() == 2: view = Vector2i(int(parts[0]), int(parts[1]))
		if arg.begins_with("--scale="): screen_scale = float(arg.trim_prefix("--scale="))
		if arg == "--shipped": shipped = true
	report["screen_scale"] = screen_scale
	_run.call_deferred()

func frames(count := 6) -> void:
	for i in count: await get_tree().process_frame

func capture(name: String) -> void:
	if capture_dir.is_empty() or DisplayServer.get_name() == "headless": return
	await RenderingServer.frame_post_draw
	var image := get_tree().root.get_texture().get_image()
	if image.save_png(capture_dir.path_join(name)) != OK: push_error("capture " + name)
	report["captures"].append(name)
	print("CAPTURE ", name, " ", image.get_size())

func used_rect(texture: Texture2D) -> Rect2:
	var image := texture.get_image()
	if image.is_compressed(): image.decompress()
	var rect := image.get_used_rect()
	return Rect2(rect.position, rect.size)

func install_corners() -> void:
	var horizon := ground.horizon
	var patched: Array[Sprite2D] = []
	for index in 4:
		var sprite := horizon.foreground_root.get_child(index) as Sprite2D
		var path := REVIEW_DIR + "foreground_%d.png" % index
		var texture := load(path) as Texture2D
		var used := used_rect(texture)
		var row: Dictionary = horizon.config.foreground[index]
		var corner: Array = row.corner
		# Anchor the visible corner exactly on the screen corner: left/top corners
		# align the content's left/top edge, right/bottom corners align its
		# right/bottom edge, independent of the source resolution or scale.
		var offset := Vector2(
			-used.position.x * screen_scale if int(corner[0]) == 0 else -(used.position.x + used.size.x) * screen_scale,
			-used.position.y * screen_scale if int(corner[1]) == 0 else -(used.position.y + used.size.y) * screen_scale)
		row["texture"] = path
		row["display_scale"] = screen_scale
		row["offset"] = [offset.x, offset.y]
		sprite.texture = texture
		patched.append(sprite)
	horizon.configure_view(horizon.view_size, horizon.camera_x, horizon.camera_scale)
	for index in patched.size():
		var sprite := patched[index]
		var used := used_rect(sprite.texture)
		var bounds := Rect2(sprite.position + used.position * sprite.scale, used.size * sprite.scale)
		report["assets"].append({
			"texture": sprite.texture.resource_path,
			"texture_size": [sprite.texture.get_size().x, sprite.texture.get_size().y],
			"display_scale": sprite.scale.x,
			"position": [sprite.position.x, sprite.position.y],
			"opaque_bounds": [bounds.position.x, bounds.position.y, bounds.size.x, bounds.size.y],
			"filter": sprite.texture_filter,
			"config_offset": horizon.config.foreground[index]["offset"],
		})

func _run() -> void:
	if not capture_dir.is_empty(): DirAccess.make_dir_recursive_absolute(capture_dir)
	CampProgression.begin_transient_session()
	game = load("res://scenes/core/game_root.tscn").instantiate() as GameRoot
	get_tree().root.add_child(game)
	get_tree().current_scene = game
	await frames(12)
	get_tree().root.unfocusable = true
	get_tree().root.size = view
	get_tree().root.content_scale_size = view
	var flow := game.get_main_flow_coordinator()
	flow.enter_battle_selection("character_void_hunter",[])
	await frames()
	flow.confirm_character_selection()
	await frames(12)
	battle = (game.get_node("SceneDirector") as GameSceneDirector).battle_root
	if flow.get_current_state() == MainFlowCoordinator.STATE_COMBAT_GUIDE:
		battle.combat_guide.skip_button.pressed.emit()
		await frames()
	player = battle.player
	ground = get_tree().get_first_node_in_group("battle_cavern") as CavernBattleBackdrop
	if ground == null:
		push_error("production cave scene missing")
		get_tree().quit(1)
		return
	battle.wave_manager.set_process(false)
	battle.wave_manager.clear_enemies()
	player.set_physics_process(false)
	if shipped:
		# Reference frame: the shipped 128px corners at 2x, unchanged config.
		for index in 4:
			var sprite := ground.horizon.foreground_root.get_child(index) as Sprite2D
			var used := used_rect(sprite.texture)
			var bounds := Rect2(sprite.position + used.position * sprite.scale, used.size * sprite.scale)
			report["assets"].append({
				"texture": sprite.texture.resource_path,
				"texture_size": [sprite.texture.get_size().x, sprite.texture.get_size().y],
				"display_scale": sprite.scale.x,
				"position": [sprite.position.x, sprite.position.y],
				"opaque_bounds": [bounds.position.x, bounds.position.y, bounds.size.x, bounds.size.y],
				"filter": sprite.texture_filter,
				"config_offset": ground.horizon.config.foreground[index]["offset"],
			})
	else:
		install_corners()
	await frames(30)
	report["view"] = [ground.horizon.view_size.x, ground.horizon.view_size.y]
	# HUD-free frame: only the corner art, floor and player remain.
	var hidden: Array[CanvasLayer] = []
	for node: Node in get_tree().root.find_children("*","CanvasLayer",true,false):
		var layer := node as CanvasLayer
		if layer.layer >= 0 and layer.visible: hidden.append(layer)
	if not hidden.is_empty() and DisplayServer.get_name() != "headless":
		RenderingServer.frame_pre_draw.connect(func() -> void:
			for layer: CanvasLayer in hidden: layer.hide()
		, CONNECT_ONE_SHOT)
	var prefix := "shipped" if shipped else "foreground64_s%s" % String.num(screen_scale, 2).rstrip("0").rstrip(".")
	await capture(prefix + "_clear.png")
	for layer: CanvasLayer in hidden: layer.show()
	await frames(3)
	# Same frame with the production HUD back on, to judge corner weight in a
	# normal play view.
	await capture(prefix + "_hud.png")
	game.queue_free()
	await frames(4)
	AudioManager.stop_combat_sfx()
	AudioManager.stop_bgm()
	CampProgression.end_transient_session()
	if not capture_dir.is_empty():
		var file := FileAccess.open(capture_dir.path_join("foreground64_report.json"), FileAccess.WRITE)
		file.store_string(JSON.stringify(report, "\t"))
	print("FOREGROUND64_REVIEW ", JSON.stringify(report))
	get_tree().quit(0)
