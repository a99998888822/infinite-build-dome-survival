extends Node
## Capture the flat ground litter from a few camera positions and report how many pieces
## the screen carries. Usage (GPU, private desktop):
##   python scripts/tools/run_godot_background.py --godot <exe> --log <log> --timeout 300 -- `
##     --path . --scene res://scenes/reviews/ground_decor_review.tscn `
##     --rendering-method gl_compatibility --rendering-driver opengl3_angle `
##     --resolution 1920x1080 --quit-after 4000 -- --capture-dir=<dir>
##
## The litter is decoration only, so this review checks what a player actually sees: the
## pieces per screen, that they sit on the ground under the grass and that none of them
## reads as an obstacle.

const POSITIONS: Array[Vector2] = [
	Vector2(0, 0), Vector2(640, 120), Vector2(-720, -160), Vector2(240, 420),
]

var output := ""
var game: GameRoot
var flow: MainFlowCoordinator
var battle: BattleRoot
var player: PlayerController
var ground: CavernSunlightBackdrop
var records: Array[Dictionary] = []

func _ready() -> void:
	WindowSettings._startup_applied = true
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--capture-dir="): output = arg.trim_prefix("--capture-dir=")
	_run.call_deferred()

func frames(count: int = 4) -> void:
	for i in count: await get_tree().process_frame

## Litter whose contact point is inside the visible world and below the far fade. The
## threshold is the same `ground_fade_end()` the decoration receiver uses, so this counts
## the pieces a player actually sees instead of including the faded band.
func litter_on_screen() -> Array:
	var visible: Rect2 = ground.get_viewport().get_canvas_transform().affine_inverse()*ground.get_viewport_rect()
	var opaque_from: float = ground.horizon.ground_fade_end()
	var result: Array = []
	for nodes: Array in ground.cells.values():
		for node: Node in nodes:
			if not node is Sprite2D or not node.has_meta("scenery"): continue
			var entry: Dictionary = node.get_meta("scenery")
			if str(entry.kind) != "ground_decor": continue
			if not visible.has_point(entry.point): continue
			var screen: Vector2 = ground.world_to_ui*entry.point
			if screen.y <= opaque_from: continue
			result.append({"id":entry.source_id,"screen":[screen.x,screen.y]})
	return result

func move_to(point: Vector2) -> void:
	player.global_position = point
	player._sync_camera()
	player.camera_2d.force_update_scroll()
	for i in 600:
		if ground.is_initial_stream_ready() and ground._retiring_nodes.is_empty(): break
		await frames(1)
	await frames(4)

func shot(label: String) -> void:
	var pieces := litter_on_screen()
	records.append({"file":label+".png","litter":pieces.size(),"pieces":pieces})
	print("[ground_decor_review] %s litter=%d pieces=%s" % [label,pieces.size(),JSON.stringify(pieces)])
	if output.is_empty() or DisplayServer.get_name() == "headless": return
	await RenderingServer.frame_post_draw
	get_tree().root.get_texture().get_image().save_png(output.path_join(label+".png"))

func _run() -> void:
	CampProgression.begin_transient_session()
	CombatSettings.combat_guide_seen = true
	if not output.is_empty(): DirAccess.make_dir_recursive_absolute(output)
	game = load("res://scenes/core/game_root.tscn").instantiate() as GameRoot
	get_tree().root.add_child(game)
	get_tree().current_scene = game
	await frames(12)
	flow = game.get_main_flow_coordinator()
	flow.enter_battle_selection("character_void_hunter", ["weapon_void_blade"])
	await frames()
	flow.confirm_character_selection()
	await frames(16)
	battle = (game.get_node("SceneDirector") as GameSceneDirector).battle_root as BattleRoot
	player = battle.player
	ground = get_tree().get_first_node_in_group("battle_cavern") as CavernSunlightBackdrop
	if ground == null:
		print("[ground_decor_review] no battle backdrop")
		get_tree().quit(1)
		return
	battle.wave_manager.set_process(false)
	battle.wave_manager.clear_battle_entities()
	player.set_physics_process(false)
	player._clear_move_input()
	# Cloud time is frozen so two captures of the same spot stay comparable.
	GameGlobal.set_runtime_flag("battle_runtime_paused", true)
	ground.environment_time = 12.0
	var index := 0
	for point: Vector2 in POSITIONS:
		await move_to(point)
		ground._update_area()
		await frames(2)
		await shot("litter_%02d" % index)
		index += 1
	await move_to(POSITIONS[0])
	ground.environment_time = 0.0
	ground._update_area()
	await frames(2)
	await shot("litter_night_cloud")
	GameGlobal.set_runtime_flag("battle_runtime_paused", false)
	if not output.is_empty():
		var file := FileAccess.open(output.path_join("review.json"), FileAccess.WRITE)
		if file != null:
			file.store_string(JSON.stringify(records, "\t"))
			file.close()
	flow.enter_start_page()
	await frames(10)
	CampProgression.end_transient_session()
	print("GROUND_DECOR_REVIEW_COMPLETE frames=", records.size())
	get_tree().quit(0)
