extends Node
## Real battle scene capture for reviewing the procedural ground in situ.
##
## Boots the production game, enters a real battle, parks the player at a few
## positions and saves frames to --capture-dir. Runs on the private desktop through
## scripts/tools/run_godot_background.py, so it never takes focus.

var output := "res://artifacts/previews/terrain_battle_review"
var trial_shader := ""
var trial_params := {}
var gif_frames := 0
var rolls: Array[float] = []
var seam_modes: Array[float] = []
var seam_bands: Array[float] = []
var shadow_test := false
var shadow_debug := false
var obstacle_sheet := false
var opening_only := false
var layout_seed := 0
var game: GameRoot
var battle: BattleRoot
var player: PlayerController
var ground: CavernSunlightBackdrop


func _ready() -> void:
	WindowSettings._startup_applied = true
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--capture-dir="):
			output = arg.trim_prefix("--capture-dir=")
		elif arg.begins_with("--ground-shader="):
			trial_shader = arg.trim_prefix("--ground-shader=")
		elif arg.begins_with("--obstacle-sheet"):
			obstacle_sheet = true
		elif arg == "--opening-only":
			opening_only = true
		elif arg.begins_with("--layout-seed="):
			layout_seed = int(arg.trim_prefix("--layout-seed="))
		elif arg.begins_with("--shadow-debug"):
			shadow_debug = true
		elif arg.begins_with("--shadow-test"):
			shadow_test = true
		elif arg.begins_with("--seam="):
			# --seam=mode:band,mode:band  (mode 0 = ordered checker, 1 = speckle)
			for piece in arg.trim_prefix("--seam=").split(","):
				seam_modes.append(float(piece.split(":")[0]))
				seam_bands.append(float(piece.split(":")[1]))
		elif arg.begins_with("--rolls="):
			for piece in arg.trim_prefix("--rolls=").split(","):
				rolls.append(float(piece))
		elif arg.begins_with("--gif="):
			gif_frames = int(arg.trim_prefix("--gif="))
		elif arg.begins_with("--param="):
			# --param=name:value for trial shaders
			var pair := arg.trim_prefix("--param=").split(":")
			if pair.size() == 2:
				trial_params[pair[0]] = float(pair[1])
	if layout_seed > 0:
		get_tree().node_added.connect(func(node: Node) -> void:
			if node is CavernSunlightBackdrop: node.population_seed = layout_seed
		)
	run.call_deferred()


func frames(count: int = 4) -> void:
	for _i in count:
		await get_tree().process_frame


func shot(name: String) -> void:
	await frames(3)
	await RenderingServer.frame_post_draw
	var image := get_tree().root.get_texture().get_image()
	if image == null:
		push_error("no frame for " + name)
		return
	image.save_png(output.path_join(name + ".png"))
	print("[terrain_review] saved %s %s" % [name, str(image.get_size())])


## Config anchors are stored as two-element arrays; _make_solid expects a Vector2.
func _vec(value: Variant) -> Vector2:
	if value is Vector2: return value
	var pair: Array = value
	return Vector2(float(pair[0]), float(pair[1]))
func run() -> void:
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
	print("[terrain_review] enter battle: ", flow.confirm_character_selection())
	ground = get_tree().get_first_node_in_group("battle_cavern") as CavernSunlightBackdrop
	# Optional trial shader: --ground-shader=res://shaders/terrain/<trial>.gdshader
	# swaps the ground material after setup so a prototype can be judged in the real
	# scene without touching the production file.
	if trial_shader != "":
		var shader := load(trial_shader) as Shader
		if shader != null:
			ground.ground_material.shader = shader
			for key: String in trial_params:
				ground.ground_material.set_shader_parameter(key, float(trial_params[key]))
			ground._update_area()
			print("[terrain_review] ground shader swapped to ", trial_shader)
		else:
			push_error("trial shader not found: " + trial_shader)
	await frames(16)
	battle = (game.get_node("SceneDirector") as GameSceneDirector).battle_root
	if flow.get_current_state() == MainFlowCoordinator.STATE_COMBAT_GUIDE:
		battle.combat_guide.skip_button.pressed.emit()
		await frames()
	player = battle.player
	player.set_physics_process(false)
	battle.wave_manager.set_process(false)
	battle.wave_manager.clear_enemies()
	await frames(8)
	if opening_only:
		var variants: Array[String] = []
		for entry: Dictionary in ground._plan_battle_obstacles(ground._obstacle_seed_value()):
			variants.append(entry.source_id)
		print("[terrain_review] opening seed=%d obstacles=%d %s" % [ground.population_seed, variants.size(), variants])
		await shot("battle_opening")
		get_tree().quit()
		return
	# Stop in several world positions so the review shows different ground patches,
	# including both grass-heavy and soil-heavy areas.
	# Stop in several world positions so the review shows different ground patches,
	# including both grass-heavy and soil-heavy areas, plus one stop well outside the
	# curated opening composition where the meadow streams its own obstacles.
	var stops := [Vector2(0.0, 0.0), Vector2(680.0, 240.0), Vector2(-620.0, 310.0),
		Vector2(140.0, -360.0), Vector2(2600.0, 1500.0)]
	var index := 0
	for point: Vector2 in stops:
		player.global_position = point
		player._sync_camera()
		player.camera_2d.force_update_scroll()
		ground._update_area()
		await frames(24)
		await shot("battle_ground_%d" % index)
		index += 1
	await shot("battle_ground_wide")
	# Per-wave regeneration: the obstacle field rerolls on every wave start, so the same
	# camera should come back with a different set of groves.
	player.global_position = stops[0]
	player._sync_camera()
	player.camera_2d.force_update_scroll()
	ground._update_area()
	await frames(20)
	battle.wave_manager.wave_started.emit("review_reroll", 10)
	await frames(40)
	ground._update_area()
	await frames(20)
	await shot("battle_wave_reroll")
	# Sun/cloud sweep at a fixed camera. The scene only advances environment_time
	# while combat is running, and this capture stops the battle, so the clouds sit
	# at t=0 and the view can easily land in a flat lit area. Advancing the time here
	# walks real cloud shadows across the ground so their dithered steps are visible.
	player.global_position = stops[0]
	player._sync_camera()
	player.camera_2d.force_update_scroll()
	ground._update_area()
	await frames(10)
	for sun_t in [0.0, 14.0, 30.0, 46.0]:
		ground.environment_time = sun_t
		ground._update_area()
		await frames(6)
		await shot("battle_sun_%02d" % int(sun_t))
	# Debug frame: red marks everywhere the boundary checker fires. It has to trace
	# only the shadow outlines; anything else means the dither leaked.
	ground.environment_time = 0.0
	ground._update_area()
	await frames(6)
	ground.ground_material.set_shader_parameter("debug_mode", 1.0)
	await frames(4)
	await shot("battle_dither_mask")
	# Field mask: white = grass, black = soil. The CPU port used for tuft placement is
	# validated against this frame.
	ground.ground_material.set_shader_parameter("debug_mode", 2.0)
	await frames(4)
	await shot("battle_field_mask")
	ground.ground_material.set_shader_parameter("debug_mode", 0.0)
	await frames(4)
	# Seam style comparison: same camera and seed, only the border style changes.
	for seam_index in seam_modes.size():
		var mode := seam_modes[seam_index]
		var band := seam_bands[seam_index] if seam_index < seam_bands.size() else 0.008
		ground.ground_material.set_shader_parameter("seam_mode", mode)
		ground.ground_material.set_shader_parameter("seam_band", band)
		await frames(10)
		await shot("seam_%d_%03d" % [int(mode), int(round(band * 1000.0))])
	# Per-battle look: re-roll the terrain + cloud pattern and capture each one.
	for roll: float in rolls:
		ground.apply_environment(roll)
		await frames(12)
		await shot("battle_roll_%02d" % int(roll))
		print("[terrain_review] roll %d seed=%.2f cloud=%s phase=%.1f" % [
			int(roll), ground.terrain_seed, str(ground.cloud_shift), ground.phase_start])
	# Animated review: advance the cloud time a little every frame.
	if gif_frames > 0:
		var t := 0.0
		for i in gif_frames:
			t += 1.2
			ground.environment_time = t
			ground._update_area()
			await frames(3)
			await RenderingServer.frame_post_draw
			var frame := get_tree().root.get_texture().get_image()
			if frame != null:
				frame.save_png(output.path_join("gif_%03d.png" % i))
		print("[terrain_review] gif frames: ", gif_frames)
	# Frame a wide flat prop (the dead log) so its cast shadow can be checked.
	# Spawn one dead log for the test: the per-battle layout only places a prop in some
	# cells, and the shadow direction has to be reviewable every run.
	var log_point := player.global_position + Vector2(0.0, -240.0)
	var log_entry := {"kind": "prop", "index": 1, "scale": 2.0, "flip": false,
		"anchor": Vector2(34.5, 31.0), "point": ground.decals.to_local(log_point)}
	ground._make_solid(log_entry, [])
	if log_point != Vector2.INF:
		# Put the sun at its brightest phase so the cast shadow is not washed out.
		ground.environment_time = 0.0
		ground._update_area()
		await frames(6)
		# Cast shadow direction follows the hero: shoot the log with him on each side.
		for side in [-1.0, 1.0]:
			player.global_position = log_point + Vector2(380.0 * side, 70.0)
			player._sync_camera()
			player.camera_2d.force_update_scroll()
			ground._update_area()
			await frames(20)
			await shot("shadow_hero_%s" % ("left" if side < 0.0 else "right"))
			print("[terrain_review] shadow hero on %s of log, log_screen=%s" % [
				"left" if side < 0.0 else "right",
				str((ground.cells as Dictionary).size())])
		player.global_position = log_point + Vector2(0.0, 150.0)
		player._sync_camera()
		player.camera_2d.force_update_scroll()
		ground._update_area()
		await frames(24)
		await shot("battle_log_shadow")
		print("[terrain_review] log at ", str(log_point))
# Scene inventory: proves the ground shader swap did not drop the scenery.
	# Debug view: paint every cast shadow bright so its overlap with the obstacle can be
	# measured in the screenshot.
	if shadow_debug:
		var debug_shader := Shader.new()
		debug_shader.code = "shader_type canvas_item;\nrender_mode unshaded;\nvoid fragment(){ COLOR = vec4(1.0, 0.2, 0.2, texture(TEXTURE, UV).a); }\n"
		var painted := 0
		for key: Vector2i in ground.cells:
			for node: Node in ground.cells[key]:
				if not (node is Sprite2D) or not node.has_meta("scenery"): continue
				var scenery: Dictionary = node.get_meta("scenery")
				if str(scenery.kind) != "cast_shadow": continue
				var debug_material := ShaderMaterial.new()
				debug_material.shader = debug_shader
				(node as Sprite2D).material = debug_material
				painted += 1
		await frames(6)
		await shot("shadow_debug")
		print("[terrain_review] shadow debug painted %d" % painted)
	# Obstacle sheet: spawn every prop and rubble variant in a grid so each shadow can be
	# reviewed in one frame, instead of waiting for the random layout to place them.
	if obstacle_sheet:
		ground.environment_time = 0.0
		ground._update_area()
		await frames(8)
		var base := player.global_position
		var spawned: Array = []
		for i in ground.config.props.size():
			ground._make_solid({"kind": "prop", "index": i, "scale": 2.0, "flip": false,
				"anchor": _vec(ground.config.props[i].anchor),
				"point": ground.decals.to_local(base + Vector2(-220.0 + i * 300.0, -150.0))}, [])
			spawned.append([str(ground.config.props[i].id),
				base + Vector2(-220.0 + i * 300.0, -150.0)])
		for i in ground.config.rubble.size():
			ground._make_solid({"kind": "rubble", "index": i, "scale": 2.0, "flip": false,
				"anchor": _vec(ground.config.rubble[i].anchor),
				"point": ground.decals.to_local(base + Vector2(-330.0 + (i % 6) * 130.0, 30.0 + (i / 6) * 110.0))}, [])
			spawned.append([str(ground.config.rubble[i].id),
				base + Vector2(-330.0 + (i % 6) * 130.0, 30.0 + (i / 6) * 110.0)])
		for side in [-1.0, 1.0]:
			player.global_position = base + Vector2(360.0 * side, 260.0)
			player._sync_camera()
			player.camera_2d.force_update_scroll()
			ground._update_area()
			await frames(16)
			for entry: Array in spawned:
				var world: Vector2 = entry[1]
				var screen := get_viewport().get_canvas_transform() * world
				print("[obstacle_screen] %s %s" % [str(entry[0]),
					"%d,%d" % [int(screen.x), int(screen.y)]])
			await shot("obstacle_sheet_%s" % ("hero_left" if side < 0.0 else "hero_right"))
	var kinds := {}
	var multimeshes := 0
	var blade_total := 0
	for key: Vector2i in ground.cells:
		for node: Node in ground.cells[key]:
			if node is MultiMeshInstance2D:
				multimeshes += 1
				var mm := (node as MultiMeshInstance2D).multimesh
				if mm != null:
					blade_total += mm.instance_count
			elif node is Sprite2D and node.has_meta("scenery"):
				var entry: Dictionary = node.get_meta("scenery")
				var kind := str(entry.kind)
				kinds[kind] = int(kinds.get(kind, 0)) + 1
				if kind == "prop":
					print("[terrain_review] prop index=%d at %s screen=%s" % [
						int(entry.index), str(node.global_position),
						str(node.get_global_transform_with_canvas().origin)])
	print("[terrain_review] scenery kinds: ", kinds, " grass_batches=", multimeshes, " blades=", blade_total)
	print("[terrain_review] done, ground shader=", ground.ground_material.shader.resource_path,
		" tone_dim=", ground.ground_material.get_shader_parameter("tone_dim"))
	flow.enter_start_page()
	await frames(4)
	game.queue_free()
	await frames(4)
	CampProgression.end_transient_session()
	get_tree().quit(0)
