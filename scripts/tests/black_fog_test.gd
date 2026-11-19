extends Node
## Black fog: trigger timing, shrink speed, damage tiers, reset and UI wiring.
## Drives the real night evacuation through a real battle, with no stand-in art.
var game: GameRoot
var flow: MainFlowCoordinator
var battle: BattleRoot
var manager: WaveManager
var player: PlayerController
var evacuation: NightEvacuation
var checks := 0
var failures := 0
var output := "res://artifacts/previews/black_fog"


func _ready() -> void:
	WindowSettings._startup_applied = true
	get_tree().root.unfocusable = true
	_run.call_deferred()


func check(ok: bool, label: String) -> void:
	checks += 1
	print("PASS " if ok else "FAIL ", label)
	if not ok: failures += 1


func frames(count := 4) -> void:
	for i in count: await get_tree().process_frame


func boot() -> void:
	flow = game.get_main_flow_coordinator()
	flow.enter_battle_selection("character_void_hunter", ["weapon_void_blade"])
	await frames()
	check(flow.confirm_character_selection(), "enter real battle")
	await frames(12)
	battle = (game.get_node("SceneDirector") as GameSceneDirector).battle_root
	if flow.current_state == MainFlowCoordinator.STATE_COMBAT_GUIDE:
		battle.combat_guide.skip_button.pressed.emit()
		await frames()
	manager = battle.wave_manager
	player = battle.player
	evacuation = manager.evacuation as NightEvacuation
	manager.set_process(false)
	manager.set_physics_process(false)
	battle.set_process(false)
	battle.set_physics_process(false)
	player.set_physics_process(false)
	manager.clear_enemies()
	await frames()
	evacuation.set_physics_process(false)


func teleport(point: Vector2) -> void:
	player.global_position += point - evacuation.foot_position()
	evacuation.previous_foot = evacuation.foot_position()
	player._sync_camera()
	player.camera_2d.force_update_scroll()
	await frames()


func start_night() -> void:
	manager.wave_time_left = 0.0
	manager._process(0.01)
	check(evacuation.active, "night starts when the wave timer expires")
	# Keep damage measurements exact: no reinforcement or flank hits may land on
	# top of the fog tick we are asserting.
	manager.current_wave["spawn_groups"] = []
	evacuation.next_flank_at = 1000000.0
	evacuation.next_hunter_at = 1000000.0
	manager.clear_enemies()


func _run() -> void:
	CampProgression.begin_transient_session()
	L10n.set_locale("zh_CN", false)
	get_tree().root.size = Vector2i(1920, 1080)
	MobileProfile.apply_to_window(get_tree().root)
	game = load("res://scenes/core/game_root.tscn").instantiate()
	get_tree().root.add_child(game)
	get_tree().current_scene = game
	await frames(12)
	await boot()
	var night_groups: Array = manager.current_wave.get("spawn_groups", []).duplicate(true)
	start_night()
	player.modifier_stack.set_base_stat("max_hp", 500.0)
	player.current_hp = 500
	player.modifier_stack.set_base_stat("move_speed", 140.0)

	# 1. The fog waits for the reward floor.
	var reward_floor := 15.0 + 24.0 * log(1.0 / 0.2) / log(2.0)
	check(is_equal_approx(evacuation.fog_start_elapsed(), reward_floor), "fog start follows the reward floor")
	check(absf(evacuation.fog_start_elapsed() - 70.7260) < 0.01, "reward floor lands at 70.7 seconds")
	evacuation.elapsed = reward_floor - 1.0
	manager._process(0.5)
	check(not evacuation.fog_active, "no fog before the reward floor")

	# 2. Crossing the floor starts a circle behind the player.
	evacuation.elapsed = reward_floor - 0.1
	var projection := Vector2(1.0, float(evacuation.config.fog_ground_ratio))
	var reach := ((evacuation.foot_position() - evacuation.ring_center) / projection).length()
	manager._process(0.2)
	check(evacuation.fog_active, "fog appears once the reward floor is reached")
	check(absf(evacuation.fog_radius - (reach + 1000.0 - 90.0 * 0.2)) < 0.5, "fog starts one padding behind the player")
	check(is_equal_approx(evacuation.fog_shrink_speed(), 90.0), "shrink speed trails the move speed by fifty")
	check(evacuation.fog_inside(evacuation.foot_position()), "activation places the player inside the circle")
	var saved_position := player.global_position
	for offset in [Vector2(0, 3000), Vector2(0, -3000), Vector2(3000, 2000), Vector2(-3000, -2000)]:
		player.global_position += evacuation.ring_center + offset - evacuation.foot_position()
		evacuation._begin_black_fog()
		check(evacuation.fog_inside(evacuation.foot_position()), "fog starts behind distant player at %s" % offset)
		check(is_equal_approx(evacuation.fog_radius - (offset / projection).length(), 1000.0), "projected padding is preserved at %s" % offset)
	player.global_position = saved_position
	evacuation.previous_foot = evacuation.foot_position()

	# 3. Shrink rate, floor speed and minimum radius.
	evacuation.fog_radius = 2000.0
	manager._process(1.0)
	check(absf(evacuation.fog_radius - 1910.0) < 0.5, "one second closes ninety units at 140 move speed")
	player.modifier_stack.set_base_stat("move_speed", 40.0)
	check(is_equal_approx(evacuation.fog_shrink_speed(), 30.0), "slow builds are floored so the ring never grows")
	player.modifier_stack.set_base_stat("move_speed", 140.0)
	evacuation.fog_radius = 380.0
	manager._process(1.0)
	check(is_equal_approx(evacuation.fog_radius, 360.0), "the circle stops at the configured minimum radius")

	# 4. Damage tiers only tick outside the circle.
	evacuation.fog_radius = 4000.0
	evacuation.fog_exposure = 0.0
	evacuation.fog_damage_remainder = 0.0
	await teleport(evacuation.ring_center + Vector2(6000.0, 0.0))
	var hp_before := player.current_hp
	for i in 6:
		manager._process(0.5)
	check(evacuation.fog_exposure >= 2.99 and player.current_hp == hp_before - 3, "first ten seconds cost one health per second")
	evacuation.fog_exposure = 10.0
	evacuation.fog_damage_remainder = 0.0
	hp_before = player.current_hp
	manager._process(1.0)
	check(evacuation.fog_damage_per_second() == 2 and player.current_hp == hp_before - 2, "second tier costs two per second")
	evacuation.fog_exposure = 20.0
	evacuation.fog_damage_remainder = 0.0
	hp_before = player.current_hp
	manager._process(1.0)
	check(evacuation.fog_damage_per_second() == 3 and player.current_hp == hp_before - 3, "third tier costs three per second")

	# 5. Inside is safe, but the accrued tier survives leaving the fog.
	evacuation.fog_radius = 4000.0
	await teleport(evacuation.ring_center + Vector2(0.0, -600.0))
	hp_before = player.current_hp
	var exposure_before := evacuation.fog_exposure
	manager._process(2.0)
	check(evacuation.fog_inside(evacuation.foot_position()), "the sample point sits inside the circle")
	check(player.current_hp == hp_before and is_equal_approx(evacuation.fog_exposure, exposure_before), "inside the circle neither damage nor exposure grows")
	await teleport(evacuation.ring_center + Vector2(6000.0, 0.0))
	manager._process(1.0)
	check(evacuation.fog_exposure > exposure_before, "leaving the fog does not reset the accrued time")
	check(evacuation.fog_damage_per_second() == 3, "the accrued tier persists after re-entering the fog")

	# 6. Shields, armor and invincibility do not soften the fog.
	player.current_shield = 99
	player.current_shield_capacity = 99
	player._invincibility_timer = 5.0
	hp_before = player.current_hp
	check(player.apply_black_fog_damage(4) == 4 and player.current_hp == hp_before - 4, "fog damage bypasses shield, armor and invincibility")
	check(player.current_shield == 99, "shield value is untouched by fog damage")
	player._invincibility_timer = 0.0
	player.current_shield = 0
	player.current_shield_capacity = 0
	player.evacuation_sheltered = true
	check(player.apply_black_fog_damage(5) == 0, "sheltered players are immune to the fog")
	player.evacuation_sheltered = false

	# 7. Pause freezes the ring and the damage clock.
	evacuation.fog_radius = 3000.0
	evacuation.fog_damage_remainder = 0.0
	GameGlobal.set_runtime_flag("battle_runtime_paused", true)
	hp_before = player.current_hp
	manager._process(5.0)
	check(is_equal_approx(evacuation.fog_radius, 3000.0) and player.current_hp == hp_before, "pause freezes shrink and damage")
	GameGlobal.set_runtime_flag("battle_runtime_paused", false)

	# 8. Visual wiring: shader uniforms, banner, and the sparse guide line.
	evacuation.visual.refresh()
	var material: ShaderMaterial = evacuation.visual.night_material
	check(bool(material.get_shader_parameter("fog_enabled")), "night shader receives the fog mask")
	var screen_rx: float = (material.get_shader_parameter("fog_radius") as Vector2).x
	check(screen_rx > 0.0 and (material.get_shader_parameter("fog_center") as Vector2).is_finite(), "screen-space centre and radius are live")
	check(evacuation.visual.fog_banner.visible and not evacuation.visual.fog_banner.text.is_empty(), "top banner explains the black fog")
	check(not evacuation.visual.fog_banner.text.begins_with("ui."), "banner is localized, not a raw key")
	check(evacuation.visual.fog_banner.get_parent() == evacuation.visual.guide_layer, "banner draws above the night overlay")
	var guide_layer: CanvasLayer = evacuation.visual.guide_layer
	check(guide_layer.layer > evacuation.visual.night_layer.layer, "guide dashes stay readable inside the fog")
	check(evacuation.active and guide_layer.visible, "night and guidance stay live while the fog runs")

	# 9. GPU evidence: the fog wall and the view from inside the fog.
	if DisplayServer.get_name() != "headless" and "--review" in OS.get_cmdline_user_args():
		await capture_review()

	# 10. Wave reset clears the accrued time.
	evacuation.reset()
	check(not evacuation.fog_active and is_zero_approx(evacuation.fog_radius), "night reset removes the fog")
	check(is_zero_approx(evacuation.fog_exposure) and is_zero_approx(evacuation.fog_damage_remainder), "next wave clears the accrued exposure")
	check(not evacuation.visual.fog_banner.visible, "reset hides the banner")
	check(not bool(material.get_shader_parameter("fog_enabled")), "reset disables the shader mask")

	# Lethal fog resets spawn_timers synchronously through player.died. Keep real
	# spawn groups populated so continuing the old advance() would raise an error.
	manager.current_wave["spawn_groups"] = night_groups
	manager.running = true
	evacuation.active = true
	evacuation.fog_active = true
	evacuation.fog_radius = 360.0
	evacuation.spawn_timers.resize(night_groups.size())
	evacuation.spawn_timers.fill(0.0)
	player.global_position += evacuation.ring_center + Vector2(6000, 0) - evacuation.foot_position()
	evacuation.previous_foot = evacuation.foot_position()
	player.current_hp = 1
	player.remaining_revives = 0
	manager._process(1.1)
	check(not player.alive and not evacuation.active, "lethal fog ends the active night")
	check(evacuation.spawn_timers.is_empty(), "death clears spawn timers without continuing reinforcement processing")

	CampProgression.end_transient_session()
	print("BLACK_FOG_TEST checks=", checks, " failures=", failures)
	get_tree().quit(1 if failures else 0)


## GPU evidence captured from the live night: the elliptical dense-to-thin wall, the
## player standing at its inner edge, and a close-up of the sparse dashed guide.
func capture_review() -> void:
	DirAccess.make_dir_recursive_absolute(output)
	player.camera_2d.zoom = Vector2(1.0, 1.0)
	evacuation.fog_exposure = 2.0
	evacuation.fog_radius = 520.0
	await teleport(evacuation.ring_center + Vector2(180.0, -110.0))
	evacuation.visual.refresh()
	await frames(6)
	await RenderingServer.frame_post_draw
	check(get_tree().root.get_texture().get_image().save_png(output.path_join("night_fog_06_gradient_wall.png")) == OK, "capture fog gradient wall")
	evacuation.fog_exposure = 12.0
	evacuation.fog_radius = 620.0
	await teleport(evacuation.ring_center + Vector2(400.0, -240.0))
	evacuation.visual.refresh()
	await frames(6)
	await RenderingServer.frame_post_draw
	check(get_tree().root.get_texture().get_image().save_png(output.path_join("night_fog_07_player_rim.png")) == OK, "capture fog player rim")
	# Close-up on the player rim + breadcrumbs so the dashes are unmistakable.
	player.camera_2d.zoom = Vector2(2.1, 2.1)
	player._sync_camera()
	player.camera_2d.force_update_scroll()
	evacuation.visual.refresh()
	await frames(8)
	await RenderingServer.frame_post_draw
	check(get_tree().root.get_texture().get_image().save_png(output.path_join("night_fog_08_dash_close.png")) == OK, "capture fog dash close-up")
