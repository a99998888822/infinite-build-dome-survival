extends Node
## Capture a real equipped bow attack in the production battle scene.

const BOW := "weapon_void_blade"
const HP := 200
const CAPTURE_FRAMES := 84
const REVIEW_SIZE := Vector2i(1920, 1080)


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	var capture_dir := ""
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--capture-dir="):
			capture_dir = arg.trim_prefix("--capture-dir=")
	var capture := DisplayServer.get_name() != "headless"
	if capture and (capture_dir.is_empty() or not OS.get_cmdline_user_args().has("--background-capture")):
		_fail("background capture argument required")
		return
	if capture:
		DirAccess.make_dir_recursive_absolute(capture_dir)

	WindowSettings._startup_applied = true
	CampProgression.begin_transient_session()
	preload("res://scripts/tests/cast_policy_test_support.gd").apply(false)
	var game := (load("res://scenes/core/game_root.tscn") as PackedScene).instantiate() as GameRoot
	get_tree().root.add_child(game)
	get_tree().current_scene = game
	await _frames(12)
	get_tree().root.size = REVIEW_SIZE
	get_tree().root.content_scale_size = REVIEW_SIZE
	var flow := game.get_main_flow_coordinator()
	flow.enter_battle_selection("character_void_hunter", [BOW])
	await _frames(4)
	if not flow.confirm_character_selection():
		_fail("battle could not start")
		return
	await _frames(12)
	var battle := (game.get_node("SceneDirector") as GameSceneDirector).battle_root
	if flow.get_current_state() == MainFlowCoordinator.STATE_COMBAT_GUIDE:
		battle.combat_guide.skip_button.pressed.emit()
		await _frames(4)
	battle.set_process(false)
	battle.wave_manager.set_process(false)
	battle.wave_manager.clear_enemies()
	var player := flow.get_bound_player()
	var loadout := flow.get_bound_loadout()
	loadout.set_active_combat_enabled(true)
	player.camera_2d.zoom = Vector2(2, 2)
	player.camera_2d.offset = Vector2(111, 0)
	player.modifier_stack.set_base_stat("load_capacity", 200)
	var weapon := loadout.get_weapon_instance(BOW)
	if weapon == null:
		_fail("bow missing after battle setup")
		return
	for item in weapon.get_attached_item_instances():
		loadout.detach_item_from_weapon(BOW, item.item_instance_id)
	var scroll := player.item_inventory.add_item_from_base("scroll_ice_spike", "ice_spike_review")
	if scroll.is_empty() or not loadout.attach_item_to_weapon(BOW, scroll.item_instance_id):
		_fail("ice spike scroll could not be equipped: item=%s slots=%d compatible=%s affordable=%s" %
			[not scroll.is_empty(), weapon.get_attachment_slot_count(),
			weapon.get_attachment_incompatibility(scroll), loadout.can_afford_attachment(weapon, scroll)])
		return
	weapon.runtime_stats.crit_chance = 0
	var expected := weapon.calculate_damage_events()[0].get_elemental_damage(0.8)
	var first := _spawn(battle, player.global_position + Vector2(83, 0))
	var second := _spawn(battle, player.global_position + Vector2(188, 38))
	var third := _spawn(battle, player.global_position + Vector2(224, -83))
	if first == null or second == null or third == null:
		_fail("enemy fixtures could not spawn")
		return
	await _frames(8)
	var reported: Array[int] = []
	second.damage_received.connect(func(_source: String, amount: int): reported.append(amount))

	for index in CAPTURE_FRAMES:
		if index == 12 and not loadout.cast_weapon(weapon, first.global_position):
			_fail("equipped bow cast failed")
			return
		if capture:
			await RenderingServer.frame_post_draw
			var output := capture_dir.path_join("frame_%03d.png" % index)
			var image := get_viewport().get_texture().get_image()
			if image.get_size() != REVIEW_SIZE:
				_fail("unexpected capture size %s" % str(image.get_size()))
				return
			if image.save_png(output) != OK:
				_fail("could not write capture")
				return
		else:
			await get_tree().process_frame

	if first.current_hp >= HP or reported != [expected] or not second.has_status("slowed") or third.current_hp != HP:
		_fail("first=%d second=%d third=%d expected=%d actual=%s slowed=%s" %
			[first.current_hp, second.current_hp, third.current_hp, expected, reported, second.has_status("slowed")])
		return
	print("ICE_SPIKE_REVIEW_OK source_hp=%d target_damage=%d target_slowed=true third_hp=%d" %
		[first.current_hp, reported[0], third.current_hp])
	get_tree().quit()


func _spawn(battle: BattleRoot, position: Vector2) -> EnemyController:
	var enemy := battle.wave_manager.spawn_enemy("enemy_mutated_grub", position)
	if enemy != null:
		enemy.global_position = position
		enemy.current_hp = HP
		enemy.set_physics_process(false)
	return enemy


func _frames(count: int) -> void:
	for i in count:
		await get_tree().process_frame


func _fail(message: String) -> void:
	push_error("ICE_SPIKE_REVIEW_FAILED " + message)
	get_tree().quit(1)
