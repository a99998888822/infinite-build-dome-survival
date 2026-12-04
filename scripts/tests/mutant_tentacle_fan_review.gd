extends Node
## Real active cast of the mutant tentacle against a fixed fan of enemies.
## Saves one frame per rendered frame plus a receipt of who was inside the fan.
## Fixtures only place bodies and health; the cast, contact and damage are the
## production path.
##
##   godot --path . --scene res://scenes/tests/mutant_tentacle_fan_review.tscn -- \
##     --capture-dir=res://artifacts/reviews/mutant_tentacle_fan_20261201/fan --transient-session

var capture_dir := ""
var game: GameRoot
var battle: BattleRoot
var units: Array[EnemyController] = []
var damage_rows: Array[Dictionary] = []
var failures := 0
var title: Label
var receipt: Label


func _ready() -> void:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--capture-dir="):
			capture_dir = argument.trim_prefix("--capture-dir=")
	_run.call_deferred()


func frames(count: int) -> void:
	for index in count:
		await get_tree().process_frame


func _run() -> void:
	if capture_dir.is_empty() or not OS.get_cmdline_user_args().has("--transient-session"):
		get_tree().quit(2)
		return
	if DisplayServer.get_name() != "headless" and not OS.get_cmdline_user_args().has("--background-capture"):
		get_tree().quit(2)
		return
	process_mode = Node.PROCESS_MODE_ALWAYS
	OS.low_processor_usage_mode = false
	Engine.max_fps = 60
	if DisplayServer.get_name() != "headless":
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	CampProgression.begin_transient_session()
	CombatSettings.combat_guide_seen = true
	preload("res://scripts/tests/cast_policy_test_support.gd").apply(false)
	seed(1016)
	game = load("res://scenes/core/game_root.tscn").instantiate() as GameRoot
	get_tree().root.add_child(game)
	get_tree().current_scene = game
	await frames(12)
	get_tree().root.size = Vector2i(1152, 648)
	var flow := game.get_main_flow_coordinator()
	flow.enter_battle_selection("character_void_hunter", [])
	await frames(4)
	if not flow.confirm_character_selection():
		get_tree().quit(3)
		return
	battle = (game.get_node("SceneDirector") as GameSceneDirector).battle_root as BattleRoot
	battle.wave_manager.set_process(false)
	battle.player._invincibility_timer = 10000
	for enemy in EnemyRegistry.get_registered_enemies().duplicate():
		enemy.free()
	for runtime in get_tree().get_nodes_in_group("weapon_runtime_effects"):
		runtime.queue_free()
	for weapon in battle.loadout.weapon_instances.duplicate():
		battle.loadout.remove_weapon(weapon.weapon_id)
	await frames(4)
	_layer()
	DirAccess.make_dir_recursive_absolute(capture_dir)
	if not battle.loadout.equip_weapon("weapon_mutant_tentacle"):
		push_error("FAN_REVIEW cannot equip weapon_mutant_tentacle")
		failures += 1
	var weapon := battle.loadout.get_weapon_instance("weapon_mutant_tentacle")
	weapon.runtime_stats["crit_chance"] = 0
	var origin := battle.player.global_position
	# Six bodies inside the 160 degree / 210 ground fan and two outside it.
	for point in [Vector2(70, 0), Vector2(125, 12), Vector2(150, -62), Vector2(175, 48), Vector2(200, 0), Vector2(105, 92), Vector2(-70, 0), Vector2(275, 0)]:
		_spawn("enemy_mutated_grub", origin + point)
	title.text = "异化触手 · 扇形扫击 160°/210（前锋命中帧）\n灰点：扇内 6 只 / 扇外 2 只（背后、超距）"
	receipt.text = "等待施放"
	await get_tree().create_timer(0.4, true, false, true).timeout
	var images: Array[Image] = []
	var stamps: Array[float] = []
	var cast_frames: Array[int] = []
	var started := Time.get_ticks_usec()
	# Two identical swings, each with the cooldown gate cleared, so the review
	# also has a short loop without the 3.5s active cooldown in the middle.
	var next_cast := 500000
	while Time.get_ticks_usec() - started < 3000000:
		if cast_frames.size() < 2 and Time.get_ticks_usec() - started >= next_cast:
			if not cast_frames.is_empty():
				battle.loadout.active_casting.state_for(weapon).remaining = 0.0
			cast_frames.append(images.size())
			if not battle.loadout.active_casting.cast(weapon, origin + Vector2(200, 0)):
				push_error("FAN_REVIEW cast rejected")
				failures += 1
			receipt.text = "触手已出手 ×%d" % cast_frames.size()
			next_cast += 900000
		if DisplayServer.get_name() == "headless":
			await get_tree().process_frame
		else:
			await RenderingServer.frame_post_draw
			images.append(get_tree().root.get_texture().get_image())
			stamps.append((Time.get_ticks_usec() - started) / 1000.0)
	var inside := units.filter(func(unit): return unit.current_hp < 100000).size()
	receipt.text = "命中 %d 只 / 扇内 6 只 / 扇外 2 只保持满血" % inside
	await RenderingServer.frame_post_draw
	if DisplayServer.get_name() != "headless":
		images.append(get_tree().root.get_texture().get_image())
		stamps.append((Time.get_ticks_usec() - started) / 1000.0)
		for index in images.size():
			images[index].save_png(capture_dir.path_join("frame_%04d.png" % index))
	var report := {"weapon": "weapon_mutant_tentacle", "cast_frame": cast_frames[0] if not cast_frames.is_empty() else -1,
		"cast_frames": cast_frames, "frames": images.size(),
		"frame_times_ms": stamps,
		"arc_degrees": weapon.get_tentacle_arc_degrees(), "reach": weapon.get_attack_range(),
		"inside_hits": inside, "failures": failures,
		"enemies": units.map(func(unit): return {"offset": [unit.global_position.x - origin.x, unit.global_position.y - origin.y], "hp": unit.current_hp}),
		"damage": damage_rows}
	FileAccess.open(capture_dir.path_join("receipt.json"), FileAccess.WRITE).store_string(JSON.stringify(report, "\t"))
	print("MUTANT_TENTACLE_FAN_REVIEW inside=", inside, " frames=", images.size(), " failures=", failures, " ", JSON.stringify(report.damage))
	AudioManager.stop_combat_sfx()
	AudioManager.stop_bgm()
	game.queue_free()
	await frames(8)
	CampProgression.end_transient_session()
	get_tree().quit(0 if failures == 0 and inside > 0 else 1)


func _layer() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 100
	add_child(layer)
	title = Label.new()
	title.position = Vector2(24, 40)
	title.add_theme_font_size_override("font_size", 18)
	title.add_theme_constant_override("outline_size", 5)
	layer.add_child(title)
	receipt = Label.new()
	receipt.position = Vector2(24, 96)
	receipt.add_theme_font_size_override("font_size", 18)
	receipt.add_theme_constant_override("outline_size", 5)
	layer.add_child(receipt)


func _spawn(id: String, at: Vector2) -> void:
	var unit := battle.wave_manager.spawn_enemy(id, at)
	unit.current_hp = 100000
	unit.set_physics_process(false)
	unit.sprite.show()
	unit.damage_received.connect(func(source: String, damage: int):
		damage_rows.append({"offset": [unit.global_position.x, unit.global_position.y], "source": source, "damage": damage}))
	units.append(unit)
