extends Node
## Night lockdown: the reward floor closes every reinforcement channel and drops the
## overflow banked by the population cap. Also pins the simplified guidance: arrow
## only, no black fog and no breadcrumb dashes.
var game: GameRoot
var flow: MainFlowCoordinator
var battle: BattleRoot
var manager: WaveManager
var player: PlayerController
var evacuation: NightEvacuation
var checks := 0
var failures: Array[String] = []


func _ready() -> void:
	WindowSettings._startup_applied = true
	get_tree().root.unfocusable = true
	_run.call_deferred()


func check(ok: bool, label: String) -> void:
	checks += 1
	print("PASS " if ok else "FAIL ",label)
	if not ok: failures.append(label)


func frames(count := 4) -> void:
	for i in count: await get_tree().process_frame


func boot() -> void:
	flow = game.get_main_flow_coordinator()
	flow.enter_battle_selection("character_void_hunter",["weapon_void_blade"])
	await frames()
	check(flow.confirm_character_selection(),"enter real battle")
	await frames(12)
	battle = (game.get_node("SceneDirector") as GameSceneDirector).battle_root
	if flow.current_state==MainFlowCoordinator.STATE_COMBAT_GUIDE:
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


func freeze_enemies() -> void:
	for enemy in EnemyRegistry.get_registered_enemies(): enemy.set_physics_process(false)


## Production cleanup fades for 0.2 seconds; these counts need an empty registry now.
func free_enemies() -> void:
	for enemy in EnemyRegistry.get_registered_enemies().duplicate(): enemy.free()


func _run() -> void:
	CampProgression.begin_transient_session()
	L10n.set_locale("zh_CN",false)
	get_tree().root.size = Vector2i(1920,1080)
	game = load("res://scenes/core/game_root.tscn").instantiate()
	get_tree().root.add_child(game)
	get_tree().current_scene = game
	await frames(12)
	await boot()
	var groups: Array = manager.current_wave.get("spawn_groups",[]).duplicate(true)
	check(not groups.is_empty(),"the sample night keeps real spawn groups")

	# 1. Night opens the arena; the lockdown waits for the reward floor.
	manager.wave_time_left = 0.0
	manager._process(0.01)
	check(evacuation.active,"night starts when the wave timer expires")
	check(not evacuation.lockdown and not evacuation.is_locked_down(),"the arena is open when night begins")
	var floor_seconds := 15.0 + 24.0 * log(1.0 / 0.2) / log(2.0)
	check(is_equal_approx(evacuation.lockdown_start_elapsed(),floor_seconds),"the lockdown follows the reward floor")
	check(absf(evacuation.lockdown_start_elapsed() - 70.7260) < 0.01,"the reward floor lands at 70.7 seconds")

	# 2. Reinforcements still arrive before the floor.
	evacuation.elapsed = 20.0
	evacuation.spawn_timers.fill(0.0)
	var spawned_before := evacuation.spawned_count
	manager._process(0.02)
	freeze_enemies()
	check(evacuation.spawned_count > spawned_before,"reinforcements still arrive before the floor")
	check(not evacuation.lockdown,"one reinforcement batch does not lock the arena")

	# 3. A capped arena banks the owed bodies without exceeding the limit.
	var witness := evacuation.spawn_deferred("enemy_mutated_grub")
	check(witness != null,"the open arena still pays an owed body")
	if witness != null: witness.set_physics_process(false)
	var original_limit: int = manager._difficulty.enemy_limit
	manager._difficulty.enemy_limit = manager.get_living_enemy_count()
	evacuation.spawn_timers.fill(0.0)
	manager._process(0.02)
	freeze_enemies()
	check(manager.pending_spawn_count() > 0,"a capped arena banks the owed bodies")
	check(manager.get_living_enemy_count() <= int(manager._difficulty.enemy_limit),"banked bodies never push the population past the limit")
	var banked := manager.pending_spawn_count()
	check(banked <= WaveManager.PENDING_SPAWN_LIMIT,"the backlog stays bounded")

	# 4. Pause freezes the clock, so it cannot reach the lockdown either.
	manager._difficulty.enemy_limit = original_limit
	evacuation.elapsed = floor_seconds - 5.0
	GameGlobal.set_runtime_flag("battle_runtime_paused", true)
	manager._process(30.0)
	check(not evacuation.lockdown and is_equal_approx(evacuation.elapsed,floor_seconds - 5.0),"pause cannot reach the lockdown")
	GameGlobal.set_runtime_flag("battle_runtime_paused", false)

	# 5. Crossing the floor closes every channel and drops the backlog.
	evacuation.elapsed = floor_seconds - 0.2
	manager._process(0.1)
	check(not evacuation.lockdown,"the last tenth before the floor is still open")
	evacuation.elapsed = floor_seconds - 0.05
	var hp_before := player.current_hp
	manager._process(0.1)
	check(evacuation.lockdown and evacuation.is_locked_down(),"the reward floor starts the lockdown")
	check(manager.pending_spawn_count() == 0,"the banked overflow is discarded with the channels")
	check(banked > 0,"the discard above removed a real backlog")
	check(player.current_hp == hp_before,"the lockdown deals no damage on its own")
	check(witness != null and is_instance_valid(witness) and witness.is_alive(),"bodies already in the arena keep living")

	# 6. Nothing reopens: ordinary, flank and announced pursuit are all silent.
	free_enemies()
	await frames()
	evacuation.spawn_timers.fill(0.0)
	evacuation.next_flank_at = evacuation.elapsed
	evacuation.next_hunter_at = evacuation.elapsed
	var spawned_at_lockdown := evacuation.spawned_count
	for i in 20: manager._process(0.5)
	check(manager.get_living_enemy_count() == 0,"no body enters the arena after the lockdown")
	check(evacuation.spawned_count == spawned_at_lockdown,"every spawn channel stays closed")
	check(manager.pending_spawn_count() == 0,"nothing is banked behind the lockdown")
	check(evacuation.spawn_deferred("enemy_mutated_grub") == null,"the owed-body payout refuses new bodies")
	check(evacuation.spawn_multiplier() > 1.0,"the night clock keeps running behind the lockdown")

	# 7. The night overlay keeps drawing, without any fog and without breadcrumbs.
	evacuation.elapsed = floor_seconds + 2.0
	evacuation.visual.refresh()
	var material: ShaderMaterial = evacuation.visual.night_material
	check(material.get_shader_parameter("fog_enabled") == null,"the night shader has no fog mask")
	check(evacuation.visual.get("fog_banner") == null,"there is no black-fog banner")
	check(not evacuation.visual.has_method("_sync_black_fog") and not evacuation.visual.has_method("_sync_fog_banner"),"fog syncing is gone")
	check(not evacuation.visual.has_method("_draw_guide_dashes"),"the breadcrumb dashes are gone")
	check(evacuation.visual.show_arrow,"the bunker arrow still points the way")
	check(evacuation.visual.guide_layer.visible and not is_zero_approx(evacuation.visual.guide_scale),"the arrow layer stays live during the lockdown")
	check(not evacuation.visual.distance_label.text.is_empty() and not evacuation.visual.distance_label.text.begins_with("ui."),"the arrow keeps its localized distance caption")
	check(not player.has_method("apply_black_fog_damage"),"the player has no fog damage path anymore")

	# 8. The next night clears the lockdown and spawns again.
	evacuation.reset()
	check(not evacuation.lockdown and not evacuation.is_locked_down(),"the next wave clears the lockdown")
	check(evacuation.lockdown_start_elapsed() > 0.0,"the trigger point survives the reset")
	manager.wave_time_left = 0.0
	manager._process(0.01)
	check(evacuation.active and not evacuation.lockdown,"a fresh night reopens the arena")
	evacuation.spawn_timers.fill(0.0)
	var reopened := evacuation.spawned_count
	manager._process(0.02)
	freeze_enemies()
	check(evacuation.spawned_count > reopened,"the reopened night spawns again")

	CampProgression.end_transient_session()
	print("NIGHT_LOCKDOWN checks=",checks," failures=",failures.size())
	game.queue_free()
	await frames(8)
	get_tree().quit(0 if failures.is_empty() else 1)
