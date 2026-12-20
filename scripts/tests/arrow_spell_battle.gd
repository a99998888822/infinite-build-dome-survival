extends GameRoot

const PROGRAM = preload("res://scripts/weapons/arrow_spell_program.gd")
const BOW = preload("res://scripts/weapons/program_wooden_bow.gd")
const BATTLE_SCENE = preload("res://scenes/tests/program_battle_world.tscn")
const TARGET_SCENE = preload("res://scenes/enemy/mutated_grub.tscn")
const BOW_ID := "weapon_void_blade"
const SPAWN_INTERVAL := 0.8
const LIVING_ENEMY_LIMIT := 8
const FULL_DECK: Array[StringName] = [&"spell_crit", &"chain_lightning", &"terminal_echo"]
const FIXTURE_MULTIPLIER := 0.40
const FOREGROUND := [
	{"texture": "res://assets/sprites/background/cavern/foreground_0.png", "corner": [0, 0], "offset": [-20, -38], "display_scale": 2},
	{"texture": "res://assets/sprites/background/cavern/foreground_1.png", "corner": [1, 0], "offset": [-234, -20], "display_scale": 2},
	{"texture": "res://assets/sprites/background/cavern/foreground_2.png", "corner": [0, 1], "offset": [-2, -232], "display_scale": 2},
	{"texture": "res://assets/sprites/background/cavern/foreground_3.png", "corner": [1, 1], "offset": [-244, -210], "display_scale": 2},
]

var _failures := 0
var _battle: BattleRoot
var _bow: BOW
var _quick_enchantment_menu: FinancePopup
var _cooldown := 0.0
var _spawn_delay := 0.0
var _spawn_index := 0


func _ready() -> void:
	CampProgression.begin_transient_session()
	super._ready()
	set_process(false)
	_start.call_deferred()


func _start() -> void:
	var verify := OS.get_cmdline_user_args().has("--verify-program-battle")
	var battle := BATTLE_SCENE.instantiate() as BattleRoot
	_battle = battle
	var hud := battle.get_node("HUD") as BattleHud
	battle.get_node("BattleTopBar/EconomyPanel/FinanceRow").free()
	add_to_world(battle)
	var horizon := battle.get_node("BattleSky/DistantRuins") as CavernBattleHorizon
	horizon.set_foreground(FOREGROUND)
	var flow := get_main_flow_coordinator()
	battle.player.died.disconnect(flow._on_player_died)
	if not battle.player.initialize_from_character("character_void_hunter", [], [BOW_ID]):
		_fail("Player setup failed.")
		get_tree().quit(1)
		return
	battle.player.item_inventory.clear()
	battle.player.active_controls = false
	var bow := BOW.new()
	if not bow.initialize(BOW_ID, battle.player, {"base_load_cost": 20, "attachment_slots": 3}):
		_fail("Bow setup failed.")
		get_tree().quit(1)
		return
	var multiplier := FIXTURE_MULTIPLIER if verify else float(randi_range(30, 50)) / 100.0
	bow.plan = PROGRAM.compile(FULL_DECK, multiplier)
	bow.set_program_cards(multiplier)
	_bow = bow
	hud.standalone_weapon = bow
	hud.program_test_quick_cast = _quick_cast_from_slot
	hud.combat_bar.allow_automatic_slot_press = true
	hud.combat_bar.setup([bow])
	battle.esc_overlay.standalone_weapon = bow
	_setup_quick_enchantment(flow, bow)
	hud._weapon_damage_meter.set_single_weapon("木质弓箭", load("res://assets/ui/icons/weapons/weapon_wood_arrow.png"))
	flow._set_mode(MainFlowCoordinator.MODE_BATTLE)
	flow._set_battle_runtime_paused(false)
	flow._set_state(MainFlowCoordinator.STATE_FREE_COMBAT)
	hud._refresh_all()
	if verify:
		await _verify(battle, bow)
		print("ARROW_SPELL_BATTLE failures=%d" % _failures)
		get_tree().quit(0 if _failures == 0 else 1)
	else:
		set_process(true)


func _setup_quick_enchantment(flow: MainFlowCoordinator, bow: BOW) -> void:
	var layer := CanvasLayer.new()
	layer.layer = 30
	add_child(layer)
	_quick_enchantment_menu = preload("res://scenes/ui/finance/finance_popup.tscn").instantiate()
	_quick_enchantment_menu.show_economy_log = false
	layer.add_child(_quick_enchantment_menu)
	_quick_enchantment_menu.bind_flow(flow)
	_quick_enchantment_menu.workbench.standalone_weapon = bow
	flow.free_combat_quick_enchantment = true
	flow.modal_requested.connect(func(state: String, payload: Dictionary) -> void:
		if state == MainFlowCoordinator.STATE_QUICK_ENCHANTMENT:
			_quick_enchantment_menu.configure(payload)
			_quick_enchantment_menu.show_popup())
	flow.modal_closed.connect(func(state: String) -> void:
		if state == MainFlowCoordinator.STATE_QUICK_ENCHANTMENT:
			_quick_enchantment_menu.hide_popup())


func _process(delta: float) -> void:
	if not _battle.player.is_alive() or bool(GameGlobal.get_runtime_flag("battle_runtime_paused", false)):
		return
	_tick_spawning(delta)
	var was_cooling := _cooldown > 0.0
	_cooldown = maxf(0.0, _cooldown - delta)
	if was_cooling and _cooldown == 0.0:
		_bow.cooldown_ready_changed.emit(true)
	_refresh_cooldown()
	if _cooldown > 0.0 or not CombatSettings.is_weapon_automatic(_bow):
		return
	var closest := _nearest_target()
	if closest != null:
		_cast(closest.global_position)


func _nearest_target() -> EnemyController:
	var origin := _battle.player.global_position
	var closest: EnemyController
	var distance := BOW.ATTACK_RANGE ** 2
	for node in EnemyRegistry.get_registered_enemies():
		var enemy := node as EnemyController
		if enemy != null and enemy.is_alive():
			var candidate := origin.distance_squared_to(enemy.global_position)
			if candidate <= distance:
				closest = enemy
				distance = candidate
	return closest


func _living_enemy_count() -> int:
	var living := 0
	for child in _battle.enemy_root.get_children():
		if child is EnemyController and child.is_alive():
			living += 1
	return living


func _tick_spawning(delta: float) -> void:
	_spawn_delay = maxf(0.0, _spawn_delay - delta)
	if _spawn_delay > 0.0 or _living_enemy_count() >= LIVING_ENEMY_LIMIT:
		return
	_spawn_delay = SPAWN_INTERVAL
	var offset := Vector2.RIGHT.rotated(_spawn_index * TAU * 0.381966) * 280.0
	_spawn_index += 1
	_spawn_target(_battle, _battle.player.global_position + offset, false)


func _cast(point: Vector2) -> bool:
	if _battle == null or not _battle.player.is_alive() or _cooldown > 0.0 \
			or bool(GameGlobal.get_runtime_flag("battle_runtime_paused", false)):
		return false
	_launch(_battle, _bow, point, true)
	_cooldown = BOW.COOLDOWN
	_bow.cooldown_ready_changed.emit(false)
	_refresh_cooldown()
	return true


func _refresh_cooldown() -> void:
	var hud := _battle.hud as BattleHud
	hud.combat_bar.update_slot(0, _cooldown, BOW.COOLDOWN, false, false)


func _quick_cast_from_slot() -> void:
	var player := _battle.player
	var target := _nearest_target()
	var aim := target.global_position if target != null else player.global_position + player.last_move_direction
	_cast(aim)


func _unhandled_key_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo \
			and (event.keycode == KEY_1 or event.physical_keycode == KEY_1) and _battle != null:
		_cast(_battle.player.get_global_mouse_position())
		get_viewport().set_input_as_handled()


func _launch(battle: BattleRoot, bow: BOW, point: Vector2, spread := false) -> Node2D:
	var render_world := battle.player.get_parent().get_node("CombatRenderWorld") as Node2D
	return bow.launch(render_world, battle.player, point, spread)


func _verify(battle: BattleRoot, bow: BOW) -> void:
	battle.player.set_physics_process(false)
	await get_tree().process_frame
	await get_tree().process_frame
	for enemy in EnemyRegistry.get_registered_enemies().duplicate():
		enemy.free()
	for obstacle in BattleTerrainObstacle.active.duplicate():
		obstacle.free()
	battle.player.modifier_stack.set_base_stat("ranged_damage", 0)
	battle.player.modifier_stack.set_base_stat("damage_percent", 0)
	battle.player.modifier_stack.set_base_stat("crit_chance", 0)
	bow.crit_chance = 0
	var origin := battle.player.global_position
	var a := _spawn_target(battle, origin + Vector2(130, 0))
	var b := _spawn_target(battle, origin + Vector2(130, 300))
	var c := _spawn_target(battle, origin + Vector2(130, 600))
	if a == null or b == null or c == null:
		_fail("Could not create three fixed targets.")
		return
	await get_tree().physics_frame

	var chain: Array[StringName] = [&"chain_lightning"]
	bow.plan = PROGRAM.compile(chain, FIXTURE_MULTIPLIER)
	await _fire(battle, bow, a.global_position)
	_check([1000 - a.current_hp, 1000 - b.current_hp, 1000 - c.current_hp] == [17, 5, 0],
		"Base arrow hits A and unmodified lightning hits A and B.")

	a.current_hp = 1000
	b.current_hp = 1000
	var modified: Array[StringName] = [&"spell_crit", &"chain_lightning"]
	bow.plan = PROGRAM.compile(modified, FIXTURE_MULTIPLIER)
	await _fire(battle, bow, a.global_position)
	_check([1000 - a.current_hp, 1000 - b.current_hp, 1000 - c.current_hp] == [22, 10, 0],
		"Spell crit doubles lightning and preserves the base arrow hit.")

	a.current_hp = 1000
	b.current_hp = 1000
	bow.plan = PROGRAM.compile(FULL_DECK, FIXTURE_MULTIPLIER)
	await _fire(battle, bow, a.global_position, true)
	_check([1000 - a.current_hp, 1000 - b.current_hp, 1000 - c.current_hp] == [22, 20, 10],
		"In-flight plan resolves A to B, then echoes B to C with spell crit.")

	bow.plan = PROGRAM.compile(chain, FIXTURE_MULTIPLIER)
	a.current_hp = 1000
	b.current_hp = 1000
	b.global_position = a.global_position + Vector2(0, BOW.ATTACK_RANGE)
	c.global_position = a.global_position + Vector2(0, BOW.ATTACK_RANGE + 100)
	await _fire(battle, bow, a.global_position)
	_check(a.current_hp == 983 and b.current_hp == 995, "A link exactly at the bow range is valid.")
	a.current_hp = 1000
	b.current_hp = 1000
	b.global_position += Vector2.DOWN
	await _fire(battle, bow, a.global_position)
	_check(a.current_hp == 988 and b.current_hp == 1000, "A link beyond the bow range is rejected.")

	a.current_hp = 1000
	b.current_hp = 1000
	c.current_hp = 1000
	bow.plan = PROGRAM.compile(FULL_DECK, FIXTURE_MULTIPLIER)
	a.global_position = origin + Vector2(530, 80)
	b.global_position = origin + Vector2(530, 200)
	c.global_position = origin + Vector2(530, 700)
	await _fire(battle, bow, origin + Vector2(480, 0))
	_check([1000 - a.current_hp, 1000 - b.current_hp, 1000 - c.current_hp] == [10, 10, 0],
		"A natural miss echoes once from the nearest enemy to the endpoint.")

	a.current_hp = 1000
	b.current_hp = 1000
	await _fire(battle, bow, origin + Vector2(480, 0), false, true)
	_check(a.current_hp == 1000 and b.current_hp == 1000, "Cancelling the arrow does not echo.")
	var wall := StaticBody2D.new()
	battle.player.get_parent().add_child(wall)
	wall.global_position = origin + Vector2(300, 0)
	wall.collision_layer = 4
	var collider := CollisionShape2D.new()
	var wall_shape := RectangleShape2D.new()
	wall_shape.size = Vector2(30, 90)
	collider.shape = wall_shape
	wall.add_child(collider)
	await get_tree().physics_frame
	await _fire(battle, bow, origin + Vector2(480, 0))
	_check(a.current_hp == 1000 and b.current_hp == 1000, "Terrain collision does not echo.")
	wall.free()
	b.free()
	c.free()
	a.global_position = origin + Vector2(130, 0)
	await _fire(battle, bow, a.global_position)
	_check(a.current_hp == 988, "Without a link target only the base arrow hits.")
	a.current_hp = 1
	await _fire(battle, bow, a.global_position)
	await get_tree().process_frame
	_check(not a.is_alive() and battle.player.item_inventory.get_items().is_empty()
		and not battle.has_node("WaveManager") and battle.loadout == null
		and get_main_flow_coordinator().get_current_state() == MainFlowCoordinator.STATE_FREE_COMBAT,
		"Kill produces no legacy pickups, inventory, weapons, wave, or shop flow.")
	var quick_cast := InputEventKey.new()
	quick_cast.keycode = KEY_1
	quick_cast.pressed = true
	_unhandled_key_input(quick_cast)
	_check(is_equal_approx(_cooldown, BOW.COOLDOWN)
		and not _cast(origin + Vector2.RIGHT), "Quick cast starts the shared cooldown.")
	await _verify_hud(battle)
	_verify_continuous_spawns()


func _verify_hud(battle: BattleRoot) -> void:
	var hud := battle.hud as BattleHud
	var flow := get_main_flow_coordinator()
	var sky := battle.get_node("BattleSky/DistantRuins") as CavernBattleHorizon
	_check(hud.visible and hud.hp_bar.is_visible_in_tree() and hud.shield_bar.is_visible_in_tree()
		and hud.gold_label.is_visible_in_tree() and hud.quick_shop_button.is_visible_in_tree(),
		"Main HUD shows vitals, gold and quick enchantment.")
	_check(not hud.economy_panel.has_node("FinanceRow") and not flow.request_next_wave()
		and hud.combat_bar.weapons == [_bow] and hud.combat_bar.cards[0].is_visible_in_tree(),
		"Free combat keeps the original slot and gold without deposits or a wave.")
	await get_tree().process_frame
	var cooldown_before := _cooldown
	_click_control(hud.quick_shop_button)
	_check(flow.current_state == MainFlowCoordinator.STATE_QUICK_ENCHANTMENT
		and _quick_enchantment_menu.is_visible_in_tree() and _cooldown == cooldown_before
		and bool(GameGlobal.get_runtime_flag("battle_runtime_paused", false)),
		"Quick enchantment opens during cooldown and pauses combat.")
	var workbench := _quick_enchantment_menu.workbench
	_check(workbench._weapon_row.get_child_count() == 1 and workbench._slots.get_child_count() == 5
		and _quick_enchantment_menu.economy_log == null,
		"The enchantment workbench shows the standalone bow and its three cards without a log.")
	await get_tree().process_frame
	_click_control(_quick_enchantment_menu.start_button)
	_check(flow.current_state == MainFlowCoordinator.STATE_FREE_COMBAT
		and not _quick_enchantment_menu.visible
		and not bool(GameGlobal.get_runtime_flag("battle_runtime_paused", true)),
		"Closing quick enchantment resumes free combat.")
	_cooldown = 0.0
	_refresh_cooldown()
	await get_tree().process_frame
	_click_control(hud.combat_bar.cards[0])
	_check(_cooldown == BOW.COOLDOWN, "The bottom weapon slot takes a real click.")
	_check(not hud.battle_top_bar.has_node("WavePanel") and not hud.has_node("EconomyLogLayer")
		and not hud.has_node("WaveEndToast") and not hud.battle_top_bar.has_node("CleanupStatus")
		and not is_instance_valid(EvacuationBunker.current) and sky.foreground_root.get_child_count() == 4,
		"No wave UI, log, or bunker instance exists. Four foreground decorations remain.")
	hud._weapon_damage_meter.refresh()
	_check(int(hud._weapon_damage_meter._entries[0].damage) > 0,
		"Independent weapon hits feed the main damage meter.")
	hud.drawer_toggle_button.pressed.emit()
	_check(hud.is_stats_drawer_open(), "Main attribute drawer opens.")
	flow.request_esc_overlay()
	_check(battle.esc_overlay.visible and battle.esc_overlay.weapon_strip.get_node("StripPanel").visible
		and battle.esc_overlay.weapon_strip.weapon_list.get_child_count() == 1
		and bool(GameGlobal.get_runtime_flag("battle_runtime_paused", false)),
		"Esc shows the independent weapon strip and pauses combat.")
	var strip := battle.esc_overlay.weapon_strip
	await get_tree().process_frame
	strip._show_weapon_tooltip(_bow, strip.weapon_list.get_child(0))
	_check(strip.weapon_tooltip_label.text == _bow.build_full_stats_text()
		and strip._tooltip_attachment_rows.size() == 3, "ESC uses the new bow and card details.")
	_check(absf(hud.economy_panel.get_global_rect().get_center().y - strip.get_global_rect().get_center().y) <= 1.0,
		"ESC gold and weapon strip share a vertical center.")
	flow.close_esc_overlay()
	hud.settings_button.pressed.emit()
	_check(flow.get_current_state() == MainFlowCoordinator.STATE_BATTLE_UTILITY
		and battle.utility_overlay.visible, "Main settings opens from the HUD.")
	flow.close_battle_utility()
	await get_tree().process_frame
	_check(flow.get_current_state() == MainFlowCoordinator.STATE_FREE_COMBAT
		and not bool(GameGlobal.get_runtime_flag("battle_runtime_paused", true)),
		"Closing settings resumes the isolated battle.")


func _click_control(control: Control) -> void:
	var point := control.get_global_transform_with_canvas() * (control.size * 0.5)
	for pressed in [true, false]:
		var click := InputEventMouseButton.new()
		click.button_index = MOUSE_BUTTON_LEFT
		click.position = point
		click.global_position = point
		click.pressed = pressed
		get_viewport().push_input(click, true)


func _verify_continuous_spawns() -> void:
	for index in LIVING_ENEMY_LIMIT:
		_tick_spawning(SPAWN_INTERVAL)
	var first: EnemyController
	for child in _battle.enemy_root.get_children():
		if child is EnemyController and child.is_alive():
			first = child
			break
	if first == null:
		_fail("Continuous spawning did not create enemies.")
		return
	var base_hp: int = first.current_hp
	var spawned := _spawn_index
	_tick_spawning(SPAWN_INTERVAL)
	_check(_living_enemy_count() == LIVING_ENEMY_LIMIT and _spawn_index == spawned,
		"Continuous spawning stops at the living-enemy cap.")
	first.take_damage(base_hp)
	_tick_spawning(0.0)
	var newest := _battle.enemy_root.get_child(-1) as EnemyController
	_check(_living_enemy_count() == LIVING_ENEMY_LIMIT and _spawn_index == spawned + 1
		and is_instance_valid(first) and newest != null and newest.current_hp == base_hp,
		"A dead enemy releases its slot immediately and the replacement has the original HP.")


func _spawn_target(battle: BattleRoot, point: Vector2, fixed := true) -> EnemyController:
	var enemy := TARGET_SCENE.instantiate() as EnemyController
	enemy.auto_initialize_on_ready = false
	var root := battle.enemy_root
	enemy.position = root.to_local(point)
	root.add_child(enemy)
	if not enemy.initialize("enemy_mutated_grub", battle.player):
		enemy.queue_free()
		return null
	enemy.damage_received.connect(func(source_id: String, damage: int) -> void:
		if source_id == BOW_ID:
			var hud := battle.hud as BattleHud
			hud._weapon_damage_meter.add_single_weapon_damage(damage))
	if fixed:
		enemy.set_physics_process(false)
		enemy.current_hp = 1000
	return enemy


func _fire(battle: BattleRoot, bow: BOW, point: Vector2,
		check_snapshot := false, cancel := false) -> void:
	var arrow = _launch(battle, bow, point)
	if check_snapshot:
		var random: RandomNumberGenerator = arrow.random
		for fixture_seed in 32:
			random.seed = fixture_seed
			random.randi_range(0, 0)
			if random.randi_range(0, 1) == 1:
				random.seed = fixture_seed
				break
		bow.plan = null
	if cancel:
		arrow.cancel()
	for frame in 90:
		if not is_instance_valid(arrow) or not arrow.active:
			return
		await get_tree().physics_frame
	_fail("Arrow did not finish within 90 physics frames.")


func _check(ok: bool, label: String) -> void:
	if ok:
		print("PASS ", label)
	else:
		_fail(label)


func _fail(label: String) -> void:
	_failures += 1
	push_error("ARROW_SPELL_BATTLE: " + label)
