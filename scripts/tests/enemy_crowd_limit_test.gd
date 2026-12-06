extends Node
## Guards the crowd budget and the self-collision that keeps a crowd from stacking.
##
##   godot --headless --path . --scene res://scenes/tests/enemy_crowd_limit_test.tscn
##
## Two rules are checked against a real battle scene:
##   1. Enemy bodies collide with each other (layer 2) without changing the authored
##      hit shape, so two bodies converging on the player never occupy the same space
##      while weapon reach stays exactly what it was.
##   2. Only ordinary bodies spend the crowd budget: BattleDifficulty.ENEMY_LIMIT
##      ordinary enemies, with minibosses arriving on top of that cap.

const GRUB_RADIUS := 13.2
const GRUB_HEIGHT := 60.0
const BAT_RADIUS := 9.6

var checks := 0
var failures := 0
var manager: WaveManager
var player: PlayerController


func _ready() -> void:
	_run.call_deferred()


func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("FAIL " + label)
	print(("PASS " if ok else "FAIL ") + label)


func frames(count: int = 4) -> void:
	for _index in count:
		await get_tree().process_frame


func _run() -> void:
	CampProgression.begin_transient_session()
	var game := load("res://scenes/core/game_root.tscn").instantiate() as GameRoot
	get_tree().root.add_child(game)
	get_tree().current_scene = game
	await frames(12)
	var menu := game.find_child("MainMenuUIController", true, false) as MainMenuUIController
	check(menu != null, "real battle origin exists")
	if menu == null:
		_finish(game)
		return
	menu._on_start_battle_pressed()
	await frames()
	menu.character_confirm_button.pressed.emit()
	await menu.dungeon_loading.finished
	var flow := game.get_main_flow_coordinator()
	manager = flow._bound_wave_manager
	player = flow.get_bound_player()
	# The wave clock and the player stop so only the enemies under test move.
	manager.set_process(false)
	player.set_physics_process(false)
	player.active_controls = false
	player._invincibility_timer = 100000.0
	# Starter weapons would kill the fixtures mid-check; the crowd rules do not
	# depend on them.
	var loadout := flow.get_bound_loadout()
	for weapon in loadout.weapon_instances.duplicate():
		loadout.remove_weapon(weapon.weapon_id)
	await frames(2)
	await _test_self_collision()
	await _test_miniboss_dash()
	await _test_wolf_leap()
	await _test_player_enemy_overlap()
	await _test_player_contact_bounce()
	await _test_crowd_budget()
	_test_day_batch()
	_finish(game)


func _finish(game: GameRoot) -> void:
	AudioManager.stop_combat_sfx()
	print("ENEMY_CROWD_LIMIT_COMPLETE checks=%d failures=%d" % [checks, failures])
	if is_instance_valid(game):
		game.queue_free()
	get_tree().quit(1 if failures else 0)


func _test_self_collision() -> void:
	for enemy in EnemyRegistry.get_registered_enemies().duplicate():
		enemy.free()
	await frames(2)
	var origin := player.global_position
	var wall := manager.spawn_enemy("enemy_mutated_grub", origin + Vector2(160, 0))
	var mover := manager.spawn_enemy("enemy_mutated_grub", origin + Vector2(300, 0))
	check(wall != null and mover != null, "two ordinary bodies spawned for the spacing check")
	if wall == null or mover == null:
		return
	var body := wall.get_node_or_null("CollisionShape2D") as CollisionShape2D
	# The physics body is also the hit body: it must keep the authored capsule so
	# weapon reach and contact damage stay exactly what they were.
	check(body != null and body.shape is CapsuleShape2D
		and is_equal_approx((body.shape as CapsuleShape2D).radius, GRUB_RADIUS)
		and is_equal_approx((body.shape as CapsuleShape2D).height, GRUB_HEIGHT),
		"grub body keeps its authored capsule so hit reach is unchanged")
	check(mover.collision_mask & (1 << (EnemyController.ENEMY_BODY_LAYER - 1)) != 0,
		"enemies mask their own body layer so a crowd can push itself apart")
	_check_hit_reach(wall, body)
	# One stationary body in the path: the mover must stop at the authored width
	# instead of walking through it.
	wall.set_physics_process(false)
	for _step in 150:
		await get_tree().physics_frame
	var gap := (mover.global_position - wall.global_position)
	var expected := float((body.shape as CapsuleShape2D).height)
	check(absf(gap.x) >= expected - 2.0 and absf(gap.y) < 12.0,
		"a moving body stops at the authored capsule width (%.2f px of %.2f)" % [absf(gap.x), expected])
	check(not _bodies_overlap(wall, mover), "the two bodies never occupy the same space")
	wall.free()
	mover.free()
	await frames(2)
	var bat_wall := manager.spawn_enemy("enemy_echo_bat", origin + Vector2(160, 0))
	var bat_mover := manager.spawn_enemy("enemy_echo_bat", origin + Vector2(300, 0))
	if bat_wall != null and bat_mover != null:
		var bat_body := bat_wall.get_node_or_null("CollisionShape2D") as CollisionShape2D
		check(bat_body != null and bat_body.shape is CircleShape2D
			and is_equal_approx((bat_body.shape as CircleShape2D).radius, BAT_RADIUS),
			"bat body keeps its authored radius so hit reach is unchanged")
		check(bat_wall.collision_layer == EnemyController.ENEMY_BODY_LAYER
			and (bat_mover.collision_mask & (1 << (EnemyController.ENEMY_BODY_LAYER - 1))) != 0,
			"bats share the enemy body layer, so they cannot stack either")
		bat_wall.free()
		bat_mover.free()
	await frames(2)


## Weapon contact reads the same shape as the physics body, so pin the authored
## reach: a 2px probe still touches just inside the capsule and misses past it.
func _check_hit_reach(enemy: EnemyController, body: CollisionShape2D) -> void:
	var probe := CircleShape2D.new()
	probe.radius = 2.0
	var centre := body.global_position
	var half_width: float = float((body.shape as CapsuleShape2D).height) * 0.5
	var inside := AttackFootprint.body_overlaps(probe, Transform2D(0.0, centre + Vector2(half_width + 1.0, 0.0)), enemy)
	var outside := AttackFootprint.body_overlaps(probe, Transform2D(0.0, centre + Vector2(half_width + 5.0, 0.0)), enemy)
	check(inside and not outside, "weapon contact still stops at the authored capsule edge")


func _bodies_overlap(first: EnemyController, second: EnemyController) -> bool:
	var first_body := first.get_node_or_null("CollisionShape2D") as CollisionShape2D
	var second_body := second.get_node_or_null("CollisionShape2D") as CollisionShape2D
	if first_body == null or second_body == null or first_body.shape == null or second_body.shape == null:
		return false
	return first_body.shape.collide(first_body.global_transform, second_body.shape, second_body.global_transform)


func _test_miniboss_dash() -> void:
	for enemy in EnemyRegistry.get_registered_enemies().duplicate():
		enemy.free()
	await frames(2)
	var origin := player.global_position
	var knight := manager.spawn_enemy("enemy_elite_rusher", origin + Vector2(190, 0)) as EliteRusher
	var blocker := manager.spawn_enemy("enemy_mutated_grub", origin + Vector2(95, 0))
	check(knight != null and blocker != null, "a crowd body stands between a miniboss and the player")
	if knight == null or blocker == null:
		return
	# Scenery uses a separate collision layer from the bodies under test.
	knight.set_collision_mask_value(BattleTerrainObstacle.SCENERY_LAYER, false)
	var dash_distance := float(knight._profile.get("dash_distance", 240))
	# Allow the first charge to finish at either physics rate.
	for _step in ceili(5.3 * Engine.physics_ticks_per_second):
		await get_tree().physics_frame
		if knight.skill_state == "recover": break
	check(not knight._dash_blocked and knight._travelled >= dash_distance - 8.0,
		"a telegraphed dash is not body-blocked by the ordinary crowd (%.1f / %.1f px)" % [knight._travelled, dash_distance])
	if is_instance_valid(knight):
		knight.queue_free()
	if is_instance_valid(blocker):
		blocker.queue_free()
	await frames(3)


func _test_wolf_leap() -> void:
	var destination := player.global_position
	var start := destination - Vector2(260, 0)
	var obstacle_position := start + Vector2(130, -40)
	var wolf := manager.spawn_enemy("enemy_underworld_wolf", start) as UnderworldWolf
	var grub := manager.spawn_enemy("enemy_mutated_grub", obstacle_position)
	wolf.set_physics_process(false)
	grub.set_physics_process(false)
	wolf.set_collision_mask_value(BattleTerrainObstacle.SCENERY_LAYER, false)
	wolf.global_position = start
	grub.global_position = obstacle_position
	await get_tree().physics_frame
	var ground_mask := wolf.collision_mask
	await _step_wolf_leap(wolf)
	check(wolf.state == "land" and wolf.global_position.distance_to(destination) < 1.0 and wolf.collision_mask == ground_mask,
		"wolf clears an enemy body, lands at the warning, and restores ground collision")
	grub.free()

	var wall := StaticBody2D.new()
	wall.collision_layer = BattleTerrainObstacle.TERRAIN_MASK
	wall.position = obstacle_position
	var body := CollisionShape2D.new()
	var shape := RectangleShape2D.new()
	shape.size = Vector2(24, 112)
	body.shape = shape
	wall.add_child(body)
	wolf.get_parent().add_child(wall)
	wolf.global_position = start
	await get_tree().physics_frame
	await _step_wolf_leap(wolf)
	check(wolf.state == "land" and wolf.global_position.x < wall.global_position.x and wolf.global_position.x > start.x,
		"terrain still stops the wolf short of its warned landing point")
	wall.free()
	wolf.free()


func _step_wolf_leap(wolf: UnderworldWolf) -> void:
	wolf.transition("chase", &"idle")
	wolf.leap_cooldown = 0.0
	check(wolf.begin_skill("leap"), "wolf starts its leap at medium range")
	var delta := 1.0 / Engine.physics_ticks_per_second
	for _step in ceili(Engine.physics_ticks_per_second):
		await get_tree().physics_frame
		wolf._physics_process(delta)
		if wolf.state == "land": break


func _test_player_enemy_overlap() -> void:
	var origin := player.global_position
	# This approach puts the knight's offset capsule across the player's feet.
	var knight := manager.spawn_enemy("enemy_elite_rusher", origin + Vector2(0, 190)) as EliteRusher
	check(knight != null, "knight spawned below the player for the overlap check")
	if knight == null:
		return
	knight.set_collision_mask_value(BattleTerrainObstacle.SCENERY_LAYER, false)
	var idle_grub := manager.spawn_enemy("enemy_mutated_grub", origin + Vector2(6, 28))
	idle_grub.set_target_player(null)
	# Let any initial recovery against the player settle before starting the dash.
	for _step in 12:
		await get_tree().physics_frame
	knight.skill_state = "chase"
	knight._cooldown = 0.0
	player.set_physics_process(true)
	var maximum_displacement := 0.0
	var maximum_grub_step := 0.0
	var previous_grub_position := idle_grub.global_position
	for _step in ceili(1.5 * Engine.physics_ticks_per_second):
		await get_tree().physics_frame
		maximum_displacement = maxf(maximum_displacement, player.global_position.distance_to(origin))
		if knight.skill_state in ["dash", "recover"]:
			maximum_grub_step = maxf(maximum_grub_step, idle_grub.global_position.distance_to(previous_grub_position))
		previous_grub_position = idle_grub.global_position
	check(knight._travelled >= 200.0, "knight completes the charge across the player")
	check(maximum_displacement < 0.1, "an overlapping charge does not push the stationary player (%.2f px)" % maximum_displacement)
	check(maximum_grub_step < 1.0, "the passing knight does not displace a stationary enemy (%.2f px)" % maximum_grub_step)
	check(not idle_grub.get_collision_exceptions().has(knight) and not knight.get_collision_exceptions().has(idle_grub),
		"enemy body collisions resume once the knight clears the other body")
	idle_grub.free()
	knight.free()

	player.global_position = origin
	var grub := manager.spawn_enemy("enemy_mutated_grub", origin + Vector2(80, 14))
	check(grub != null, "normal enemy spawned for the walking collision check")
	if grub != null:
		grub.set_physics_process(false)
		player.set_mobile_move_direction(Vector2.RIGHT)
		for _step in Engine.physics_ticks_per_second:
			await get_tree().physics_frame
		var walked := player.global_position.x - origin.x
		check(walked > 10.0 and walked < 60.0, "walking still stops at a non-overlapping enemy (%.2f px)" % walked)
		check(player.get_collision_exceptions().is_empty(), "walk leaves no temporary collision exceptions")
		player.set_mobile_move_direction(Vector2.ZERO)
		player.global_position = origin + Vector2(80, 0)
		var knockback := PlayerEnemyKnockback.new()
		knockback.player = player
		player.add_child(knockback)
		await get_tree().physics_frame
		knockback.impulse(null, Vector2.UP, 100.0, 0.2)
		for _step in ceili(0.3 * Engine.physics_ticks_per_second):
			await get_tree().physics_frame
		check(absf(knockback.total_distance - 10.0) < 0.1, "an enemy overlap adds no distance to an explicit knockback impulse")
		knockback.free()
		grub.free()
	player.set_mobile_move_direction(Vector2.ZERO)
	player.set_physics_process(false)
	player.global_position = origin
	await frames(2)


func _test_player_contact_bounce() -> void:
	var origin := player.global_position
	var grub := manager.spawn_enemy("enemy_mutated_grub", origin + Vector2(0, 5))
	check(grub != null, "contact enemy spawned with overlapping feet")
	if grub == null:
		return
	grub.set_physics_process(false)
	player.set_physics_process(true)
	await get_tree().physics_frame
	var starting_hp := player.current_hp
	player._invincibility_timer = 0.0
	grub._process_contact_damage()
	check(player.current_hp < starting_hp and grub.has_contact_damaged, "body contact deals player damage")
	check(grub._knockback_velocity.y < 0.0, "contact kicks the enemy away from the player's feet")
	var enemy_y := grub.global_position.y
	grub.set_physics_process(true)
	for _step in ceili(0.12 * Engine.physics_ticks_per_second):
		await get_tree().physics_frame
	check(grub.global_position.y < enemy_y - 10.0, "the enemy visibly moves back after hitting the player")
	check(player.global_position.is_equal_approx(origin), "the damaging body contact leaves the player stationary")
	player._invincibility_timer = 100000.0
	player.set_physics_process(false)
	grub.free()
	await frames(2)


func _test_crowd_budget() -> void:
	check(BattleDifficulty.ENEMY_LIMIT == 36, "the ordinary crowd limit is thirty-six")
	for id in BattleDifficulty.IDS:
		check(int(BattleDifficulty.get_profile(id).enemy_limit) == BattleDifficulty.ENEMY_LIMIT,
			"every difficulty shares the same crowd cap: " + id)
	# The economy keeps its historical basis, so a smaller crowd does not move the
	# "remaining enemies" thresholds underneath existing balance data.
	check(BattleDifficulty.CROWD_PRESSURE_BASIS == 72,
		"goblin trade pressure keeps the crowd basis it was tuned against")
	var pressure: Dictionary = manager.goblin_trades.finish_combat(BattleDifficulty.CROWD_PRESSURE_BASIS)
	var rules: Dictionary = manager.goblin_trades.config
	var expected := maxi(int(rules.pressure.enemy_minimum),
		ceili(BattleDifficulty.CROWD_PRESSURE_BASIS * float(rules.pressure.enemy_ratio)))
	check(int(pressure.get("enemy_threshold", -1)) == expected,
		"trade pressure threshold follows the fixed basis (%d)" % expected)
	for enemy in EnemyRegistry.get_registered_enemies().duplicate():
		enemy.free()
	await frames(2)
	var origin := player.global_position
	var spawned := 0
	for index in BattleDifficulty.ENEMY_LIMIT:
		var grub := manager.spawn_enemy("enemy_mutated_grub",
			origin + Vector2(240 + (index % 8) * 46, -170 + (index / 8) * 46))
		if grub != null:
			spawned += 1
	check(spawned == BattleDifficulty.ENEMY_LIMIT, "thirty-six ordinary bodies spawn for the budget check")
	check(manager.ordinary_enemy_count() == BattleDifficulty.ENEMY_LIMIT, "ordinary count reaches the limit")
	check(manager.ordinary_spawn_room() == 0, "a full crowd leaves no ordinary slot")
	var boss := manager.spawn_enemy("enemy_elite_rusher", origin + Vector2(-260, 0))
	var wolf := manager.spawn_enemy("enemy_underworld_wolf", origin + Vector2(-300, 70))
	check(boss != null and boss.is_miniboss(), "the elite rusher reports as a miniboss")
	check(wolf != null and wolf.is_miniboss(), "the underworld wolf reports as a miniboss")
	check(manager.ordinary_enemy_count() == BattleDifficulty.ENEMY_LIMIT,
		"minibosses stay outside the ordinary count")
	check(manager.ordinary_spawn_room() == 0, "a miniboss neither frees nor spends an ordinary slot")
	check(manager.get_living_enemy_count() == BattleDifficulty.ENEMY_LIMIT + 2,
		"the screen holds the full ordinary crowd plus the two minibosses")
	manager.spawn_timers_ms.fill(0.0)
	manager._process_spawn_timers(0.1)
	check(manager.ordinary_enemy_count() <= BattleDifficulty.ENEMY_LIMIT,
		"real spawn timers cannot pass the ordinary limit")
	check(manager.pending_spawn_count() > 0, "a refused batch stays owed instead of lost")
	var victim: EnemyController = null
	for enemy in EnemyRegistry.get_registered_enemies():
		if enemy is EnemyController and enemy.is_alive() and not enemy.is_miniboss():
			victim = enemy
			break
	if victim != null:
		victim.free()
		await frames(2)
	check(manager.ordinary_spawn_room() == 1, "clearing one ordinary body frees exactly one slot")


func _test_day_batch() -> void:
	for enemy in EnemyRegistry.get_registered_enemies().duplicate():
		enemy.free()
	manager.clear_pending_spawns()
	manager._difficulty.spawn_count = 1.0
	manager._difficulty.count_growth = 0.0
	manager._wave_erosion_pressure = {"spawn_count_multiplier": 1.0}
	manager._enemy_spawn_remainder_units = 0
	manager.current_wave = {"duration_seconds": 60, "spawn_groups": [
		{"enemy_id": "enemy_mutated_grub", "count_per_spawn": 27, "spawn_interval_ms": 1200},
	]}
	manager.wave_time_left = 59.0
	manager.spawn_timers_ms = [0.0]
	var origin := player.global_position
	manager._process_spawn_timers(0.0, Time.get_ticks_usec())
	check(manager.get_living_enemy_count() == 1, "expired wall-clock budget yields after one scheduled spawn")
	var first := EnemyRegistry.get_registered_enemies()[0] as EnemyController
	var bearing := (first.global_position - origin).angle()
	var max_per_update := 0
	for _update in 8:
		var before := manager.get_living_enemy_count()
		manager._process_spawn_timers(0.0)
		max_per_update = maxi(max_per_update, manager.get_living_enemy_count() - before)
	check(manager.get_living_enemy_count() == 27, "all scheduled enemies spawn without waiting for the next timer")
	check(max_per_update == WaveManager.DAY_SPAWNS_PER_FRAME, "a large batch respects the per-update spawn ceiling")
	var annulus_preserved := true
	var overlapping_bodies := false
	var in_sector := 0
	var spawned := EnemyRegistry.get_registered_enemies()
	for index in spawned.size():
		var enemy := spawned[index] as EnemyController
		var offset: Vector2 = enemy.global_position - origin
		annulus_preserved = annulus_preserved and offset.length() >= WaveManager.SPAWN_MIN_DISTANCE - 0.001
		annulus_preserved = annulus_preserved and offset.length() <= WaveManager.SPAWN_MAX_DISTANCE + 0.001
		if absf(angle_difference(bearing, offset.angle())) <= WaveManager.SPAWN_CLUSTER_HALF_ANGLE + 0.001:
			in_sector += 1
		for other in range(index):
			if _bodies_overlap(enemy, spawned[other] as EnemyController): overlapping_bodies = true
	check(annulus_preserved and in_sector > 1 and in_sector < spawned.size(), "a crowded batch keeps the spawn radius and uses its sector while it has room")
	check(not overlapping_bodies, "scheduled enemies never spawn inside each other, including within the same update")
	manager.spawn_timers_ms[0] = 0.0
	manager._process_spawn_timers(0.0)
	manager._process_spawn_timers(0.0)
	check(manager.get_living_enemy_count() == 36 and manager.pending_spawn_count() == 18,
		"scheduled bodies reserve ordinary slots and overflow becomes owed")
