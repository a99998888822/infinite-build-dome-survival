extends Node
## Movement input must survive a mobility weapon's displacement. Held direction
## keys and a held right-click order both keep walking after the cast, for every
## mobility weapon (continuous dash and instant blink alike).

const IDS := ["weapon_saber", "weapon_dash_blade", "weapon_star_tome", "weapon_hand_cannon"]
const WALK_FRAMES := 12
const MIN_CONTINUED := 5.0

var checks := 0
var failures := 0
var session: RecordingSession
var battle: BattleRoot
var player: PlayerController
var loadout: WeaponLoadout
var controller: ActiveCombatController
var rows: Array[Dictionary] = []


func _ready() -> void:
	_run.call_deferred()


func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok: failures += 1
	print("PASS " if ok else "FAIL ", label)


func frames(count := 3) -> void:
	for i in count: await get_tree().process_frame


func freeze() -> void:
	for body in get_tree().get_nodes_in_group("weapon_runtime_effects"):
		body.set_physics_process(false)


func step(count := 1) -> void:
	for i in count:
		player._physics_process(1.0 / 60.0)
		for body in get_tree().get_nodes_in_group("weapon_runtime_effects"):
			if not body.is_queued_for_deletion() and body.has_method("_physics_process"):
				body._physics_process(1.0 / 60.0)
		freeze()
		loadout.active_casting.tick(1.0 / 60.0)
		await get_tree().process_frame


func reset() -> void:
	for weapon in loadout.weapon_instances.duplicate(): loadout.remove_weapon(weapon.weapon_id)
	for body in EnemyRegistry.get_registered_enemies().duplicate(): body.free()
	await frames()
	loadout.active_casting.states.clear()
	player.alive = true
	player.current_hp = 1000
	player.global_position = Vector2.ZERO
	controller.right_held = false
	player._clear_move_input()
	player.action_animator.reset()
	GameGlobal.set_runtime_flag("battle_runtime_paused", false)
	await frames()


func hold_order(mode: String, destination: Vector2) -> void:
	# Mirrors the production controller: a held right-click re-issues its order
	# every frame, while held keys stay in the player's key table.
	if mode == "rmb" and controller.right_held:
		player.request_move(destination)


func run_case(weapon_id: String, mode: String) -> void:
	await reset()
	CombatSettings.set_option("keyboard_movement", mode == "keys", false)
	check(loadout.equip_weapon(weapon_id), "%s equips for %s" % [weapon_id, mode])
	var weapon := loadout.get_weapon_instance(weapon_id)
	controller.right_held = mode == "rmb"
	var held_point := Vector2(140, 0)
	if mode == "keys":
		var event := InputEventKey.new()
		event.physical_keycode = KEY_D
		event.pressed = true
		player.accept_move_key(event)
	else:
		player.request_move(held_point)
	for i in 30:
		hold_order(mode, held_point)
		await step()
	var casted := loadout.active_casting.cast(weapon, player.global_position + Vector2(200, 0))
	check(casted, "%s %s casts" % [weapon_id, mode])
	# Finish the displacement and any remaining weapon animation first.
	for i in 110:
		hold_order(mode, held_point)
		await step()
	var key_kept := bool(player._held_move_keys.get(KEY_D, false))
	var destination_kept := player.has_move_destination
	var right_kept := controller.right_held
	if mode == "keys":
		check(key_kept, "%s keys: held direction survives the displacement" % weapon_id)
	else:
		check(destination_kept, "%s rmb: held move order survives the displacement" % weapon_id)
		check(right_kept, "%s rmb: right button stays held after the displacement" % weapon_id)
	var before := player.global_position
	for i in WALK_FRAMES:
		hold_order(mode, held_point)
		await step()
	var continued := player.global_position.distance_to(before)
	check(continued >= MIN_CONTINUED, "%s %s keeps walking after the cast (%.1f px)" % [weapon_id, mode, continued])
	rows.append({"weapon": weapon_id, "mode": mode, "continued": snappedf(continued, 0.01),
		"key_kept": key_kept, "destination_kept": destination_kept, "right_held_kept": right_kept})


func _run() -> void:
	CampProgression.begin_transient_session()
	get_tree().root.size = Vector2i(1280, 720)
	get_tree().root.content_scale_size = Vector2i(1280, 720)
	session = RecordingSession.new()
	add_child(session)
	var config := RecordingSession.default_config()
	config.merge({"countdown": 0, "hud": false, "relics": [],
		"weapons": [{"id": "weapon_saber", "level": 1, "attachments": []}]}, true)
	var error := await session.prepare(config)
	check(error.is_empty() and session.begin(), "production battle prepared")
	if not error.is_empty():
		print("MOBILITY_INPUT_RETENTION prepare error: ", error)
		get_tree().quit(1)
		return
	battle = session.battle
	player = battle.player
	loadout = battle.loadout
	controller = battle.active_controller
	battle.set_process(false)
	battle.wave_manager.set_process(false)
	battle.wave_manager.clear_battle_entities()
	controller.set_process(false)
	loadout.set_process(false)
	player.set_physics_process(false)
	player.relic_system.clear()
	player.modifier_stack.clear()
	player.modifier_stack.set_base_stats({"max_hp": 1000, "move_speed": 150, "load_capacity": 1000, "crit_damage": 150})
	AudioServer.set_bus_mute(0, true)
	await frames(12)
	for id in IDS:
		for mode in ["keys", "rmb"]:
			await run_case(id, mode)
	print("MOBILITY_INPUT_RETENTION ", JSON.stringify(rows))
	print("MOBILITY_INPUT_RETENTION checks=%d failures=%d" % [checks, failures])
	await session.dispose()
	session.queue_free()
	await frames()
	CampProgression.end_transient_session()
	get_tree().quit(1 if failures else 0)
