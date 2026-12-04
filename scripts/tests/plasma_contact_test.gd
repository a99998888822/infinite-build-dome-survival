extends "res://scripts/tests/pixel_combat_effect_test.gd"

const DIAGNOSTICS = preload("res://scripts/battle/combat_diagnostics.gd")


func plasma_fixture(positions: Array) -> void:
	await setup(positions)
	weapon.weapon_id = "weapon_plasma_cannon"
	weapon.weapon_data = DataRegistry.get_record("weapons", weapon.weapon_id).duplicate(true)
	weapon.runtime_stats.crit_chance = 0.0
	event = DamageEvent.create({"damage":12, "original_damage":12, "source_weapon_id":weapon.weapon_id})


func shot() -> ProjectileInstance:
	var result := ProjectileInstance.new()
	host.add_child(result)
	result.initialize(weapon, event, "plasma_contact_test", Vector2.ZERO, Vector2.RIGHT, weapon.get_attack_range(), null, 1.0)
	result.set_physics_process(false)
	return result


func enemy_radius(index: int = 0) -> float:
	return enemies[index].get_node("CollisionShape2D").shape.radius


func _run() -> void:
	if "--only=sweep-geometry" in OS.get_cmdline_user_args():
		await check_sweep_geometry()
		await _finish()
		return
	if "--only=empty-impacts" in OS.get_cmdline_user_args():
		await check_empty_enchantment_impacts()
		await _finish()
		return
	await plasma_fixture([Vector2(80, 0), Vector2(30, 38), Vector2(-100, 0)])
	var ball := shot()
	await frames()
	check(weapon.get_hit_radius() == 12.0, "native plasma contact radius is twelve pixels")
	check(ball._hit_shape.radius == 12.0 and ball._plasma_visual.core_radius == 12.0,
		"native visible core and physical collider match")
	ball._process_plasma_contact(1.0)
	check(enemies.all(func(enemy): return enemy.current_hp == 10000) and ball._plasma_tick_count == 0,
		"old aura and ground discharge footprint deal no remote damage")
	check(ball.speed == 140.0, "distant enemies do not trigger contact slowdown")
	var boundary := 12.0 + enemy_radius()
	enemies[0].position = Vector2(boundary + 0.5, 0)
	await frames()
	ball._process_plasma_contact(0.0)
	check(enemies[0].current_hp == 10000, "half pixel outside visible contact stays unharmed")
	enemies[0].position = Vector2(boundary - 0.5, 0)
	await frames()
	ball._process_plasma_contact(0.0)
	check(enemies[0].current_hp == 9988 and ball._plasma_tick_count == 1 and ball.speed == 20.0,
		"visible edge contact starts one tick and slows the ball")
	ball._process_plasma_contact(0.04)
	check(enemies[0].current_hp == 9988, "no second tick before the contact interval")
	ball._process_plasma_contact(0.061)
	check(enemies[0].current_hp == 9976, "continued contact deals the next tick after 0.1 seconds")
	enemies[0].position = Vector2(80, 0)
	await frames()
	ball._process_plasma_contact(1.0)
	check(enemies[0].current_hp == 9976 and ball._plasma_tick_count == 2 and ball.speed == 140.0,
		"leaving contact stops ticks and restores flight speed")
	enemies[0].position = Vector2.ONE.normalized() * (boundary + 0.5)
	await frames()
	ball._process_plasma_contact(0.0)
	check(enemies[0].current_hp == 9976, "diagonal outside contact is not a bounding-box hit")
	enemies[0].position = Vector2.ONE.normalized() * (boundary - 0.5)
	await frames()
	ball._process_plasma_contact(0.0)
	check(enemies[0].current_hp == 9964 and ball._plasma_tick_count == 3, "diagonal recontact resumes the remaining ticks")
	ball._process_plasma_contact(0.101)
	ball._process_plasma_contact(0.101)
	check(enemies[0].current_hp == 9940 and not ball.active and ball._plasma_tick_count == 5,
		"five total contact ticks retain the original damage and lifetime limit")
	ball._process_plasma_tick([enemies[0]])
	check(enemies[0].current_hp == 9940, "expired ball cannot add a sixth tick")

	await plasma_fixture([Vector2(24, 0), Vector2(-24, 0), Vector2(80, 0)])
	ball = shot()
	await frames()
	ball._process_plasma_contact(0.0)
	check(enemies[0].current_hp == 9988 and enemies[1].current_hp == 9988 and enemies[2].current_hp == 10000,
		"a batch hits every touching enemy and excludes nearby noncontacts")

	await plasma_fixture([Vector2(100, 0)])
	ball = shot()
	await frames()
	weapon.runtime_stats.damage_area_size = 100.0
	ball._physics_process(0.0)
	check(weapon.get_hit_radius() == 18.0 and ball._hit_shape.radius == 18.0 and ball._plasma_visual.core_radius == 18.0,
		"live damage-area growth updates visible core and collision together")
	weapon.runtime_stats.area_size = 200.0
	ball._physics_process(0.0)
	check(ball._hit_shape.radius == 18.0 and ball._plasma_visual.core_radius == 18.0 and weapon.get_attack_range() == 480.0,
		"attack range expands travel without secretly expanding contact")
	enemies[0].position = Vector2(18.0 + enemy_radius() - 0.5, 0)
	await frames()
	ball._process_plasma_contact(0.0)
	check(enemies[0].current_hp == 9988, "expanded visible edge deals contact damage")
	weapon.runtime_stats.damage_area_size = -100.0
	ball._physics_process(0.0)
	check(is_equal_approx(ball._hit_shape.radius, 6.6) and is_equal_approx(ball._plasma_visual.core_radius, 6.6),
		"negative range bonus also has half efficiency and keeps visual/collider agreement")
	ball.free()
	enemies[0].position = Vector2(6.6 + enemy_radius() + 0.5, 0)
	await frames()
	ball = shot()
	ball._process_plasma_contact(0.0)
	check(enemies[0].current_hp == 9988, "minimum-radius edge still rejects noncontact")

	await plasma_fixture([Vector2(80, 0)])
	ball = shot()
	await frames()
	var first_gap := INF
	var contact_step := INF
	for step in 50:
		var before := ball.global_position
		ball._physics_process(1.0 / 60.0)
		if ball._plasma_tick_count > 0:
			first_gap = before.distance_to(enemies[0].global_position) - 12.0 - enemy_radius()
			contact_step = before.distance_to(ball.global_position)
			break
	check(is_finite(first_gap) and first_gap <= 0.0 and first_gap > -3.0,
		"real moving projectile starts damage only after the visible surfaces touch")
	check(is_equal_approx(contact_step, 20.0 / 60.0), "the first damage frame immediately moves at the reduced speed")
	var hp := enemies[0].current_hp
	var clock: float = ball._plasma_visual.elapsed
	var position_before := ball.position
	GameGlobal.set_runtime_flag("battle_runtime_paused", true)
	ball._physics_process(1.0)
	check(enemies[0].current_hp == hp and ball.position == position_before and ball._plasma_visual.elapsed == clock,
		"pause freezes contact damage, movement and visual clock")
	GameGlobal.set_runtime_flag("battle_runtime_paused", false)
	check(not weapon.build_full_stats_text().contains("命中半径") and weapon.get_hit_radius() == 12, "tooltip omits contact radius while the twelve-pixel hit shape stays unchanged")
	await check_contact_speed_recovery()
	await check_enchantment_damage()
	await check_empty_enchantment_impacts()
	await check_sweep_geometry()
	await _finish()


func _finish() -> void:
	host.queue_free()
	await frames()
	AudioManager.stop_combat_sfx()
	await get_tree().create_timer(0.1).timeout
	print("PLASMA_CONTACT_TEST checks=", checks, " failures=", failures)
	get_tree().quit(0 if failures == 0 else 1)


func check_sweep_geometry() -> void:
	await plasma_fixture([Vector2(40, 0), Vector2(54, 9), Vector2(62, -7), Vector2(75, 11)])
	var attack := CircleShape2D.new()
	attack.radius = 12.0
	var capsule := CapsuleShape2D.new()
	capsule.radius = 11.0
	capsule.height = 34.0
	var box := RectangleShape2D.new()
	box.size = Vector2(26.0, 10.0)
	var polygon := ConvexPolygonShape2D.new()
	polygon.points = PackedVector2Array([Vector2(-12, -8), Vector2(8, -12), Vector2(13, 9), Vector2(-5, 12)])
	var shapes: Array[Shape2D] = [CircleShape2D.new(), capsule, box, polygon]
	for index in enemies.size():
		var body := enemies[index].get_node(^"CollisionShape2D") as CollisionShape2D
		body.shape = shapes[index]
		body.position = Vector2(2.0, -1.5) * index
		body.rotation = 0.27 * index
		body.scale = Vector2(1.0 + 0.1 * index, 1.0 - 0.1 * index)
	var original_setting := AttackFootprint.reuse_sweep_geometry
	var rng := RandomNumberGenerator.new()
	rng.seed = 741
	var exact := true
	var coverage := Vector3i.ZERO
	for index in 1024:
		var enemy := enemies[index % enemies.size()]
		var origin := Vector2(rng.randf_range(-5.0, 90.0), rng.randf_range(-35.0, 35.0))
		var pose := Transform2D(0.0, origin)
		var motion := Vector2(rng.randf_range(-60.0, 90.0), rng.randf_range(-30.0, 30.0))
		if index % 8 == 0: motion = Vector2.ZERO
		if index % 11 == 0: motion = Vector2(0.000001, 0.0)
		AttackFootprint.reuse_sweep_geometry = false
		var baseline := AttackFootprint.body_entry_fraction(attack, pose, motion, enemy)
		AttackFootprint.reuse_sweep_geometry = true
		var prepared := AttackFootprint.body_entry_fraction(attack, pose, motion, enemy)
		exact = exact and baseline == prepared
		if baseline == 0.0: coverage.x += 1
		elif is_inf(baseline): coverage.y += 1
		else: coverage.z += 1
	check(exact and coverage.x > 0 and coverage.y > 0 and coverage.z > 0,
		"1024 mixed-shape sweeps match the legacy fractions exactly across resting hits, misses and moving hits")
	var enemy := enemies[0]
	var body := enemy.get_node(^"CollisionShape2D") as CollisionShape2D
	var pose := Transform2D.IDENTITY
	var motion := Vector2(140.0, 0.0)
	var before := AttackFootprint.body_entry_fraction(attack, pose, motion, enemy)
	enemy.position.x += 5.0
	var after := AttackFootprint.body_entry_fraction(attack, pose, motion, enemy)
	check(is_finite(before) and is_finite(after) and after > before, "the next sweep reads a transform changed in the same physics frame")
	body.disabled = true
	check(is_inf(AttackFootprint.body_entry_fraction(attack, pose, motion, enemy)), "sweep ignores disabled shape")
	body.disabled = false
	var layer := enemy.collision_layer
	enemy.collision_layer = 0
	check(is_inf(AttackFootprint.body_entry_fraction(attack, pose, motion, enemy)), "sweep respects enemy collision layer")
	enemy.collision_layer = layer
	body.shape = null
	check(is_inf(AttackFootprint.body_entry_fraction(attack, pose, motion, enemy)), "sweep ignores missing shape resource")
	body.shape = shapes[0]
	enemy.alive = false
	check(is_inf(AttackFootprint.body_entry_fraction(attack, pose, motion, enemy)), "sweep ignores dead targets")
	enemy.alive = true
	if "--benchmark-sweep-geometry" in OS.get_cmdline_user_args():
		benchmark_sweep_geometry(attack)
	AttackFootprint.reuse_sweep_geometry = original_setting


func benchmark_sweep_geometry(attack: CircleShape2D) -> void:
	var motion := Vector2(140.0, 0.0)
	var poses: Array[Transform2D] = []
	for index in 64:
		poses.append(Transform2D(0.0, Vector2(0.0, index * 0.7 - 20.0)))
	var results: Dictionary = {}
	var checksums: Array[float] = []
	for reuse in [false, true, true, false, true, false]:
		AttackFootprint.reuse_sweep_geometry = reuse
		var checksum := 0.0
		var started := Time.get_ticks_usec()
		for iteration in 32:
			for pose in poses:
				for enemy in enemies:
					var fraction := AttackFootprint.body_entry_fraction(attack, pose, motion, enemy)
					if is_finite(fraction): checksum += fraction
		var elapsed := (Time.get_ticks_usec() - started) / 1000.0
		var samples: Array = results.get("reuse" if reuse else "legacy", [])
		samples.append(elapsed)
		results["reuse" if reuse else "legacy"] = samples
		checksums.append(checksum)
	check(checksums[0] > 0.0 and checksums.all(func(value): return value == checksums[0]), "sweep benchmark returns the same sum of contact fractions")
	print("SWEEP_GEOMETRY_BENCHMARK ", JSON.stringify({"candidates_per_sample": 32 * poses.size() * enemies.size(), "ms": results}))


func check_contact_speed_recovery() -> void:
	await plasma_fixture([Vector2(24, 0), Vector2(800, 0)])
	var ball := shot()
	await frames()
	enemies[0].current_hp = 1
	ball._physics_process(1.0 / 60.0)
	check(not enemies[0].is_alive() and ball.speed == 20.0 and ball._plasma_tick_count == 1,
		"lethal contact immediately brakes the ball too")
	var before := ball.position
	for step in 9:
		ball._physics_process(1.0 / 60.0)
	check(is_equal_approx(ball.position.x - before.x, 3.0) and ball.speed == 20.0,
		"after a kill the ball visibly crawls for at least 150 milliseconds")
	var hold_before := ball._plasma_contact_hold_left
	GameGlobal.set_runtime_flag("battle_runtime_paused", true)
	ball._physics_process(1.0)
	check(ball._plasma_contact_hold_left == hold_before and ball.speed == 20.0,
		"pause freezes the contact slowdown hold")
	GameGlobal.set_runtime_flag("battle_runtime_paused", false)
	ball._physics_process(0.07)
	check(is_equal_approx(ball.speed, 80.0) and ball._plasma_tick_count == 1,
		"speed recovers gradually after the hold without extra noncontact damage")
	enemies[1].position = ball.position + Vector2(24, 0)
	await frames()
	ball._physics_process(0.01)
	check(ball.speed == 20.0 and ball._plasma_tick_count == 2,
		"recontact during recovery immediately reapplies the brake and resumes damage")
	enemies[1].position = Vector2(800, 0)
	await frames()
	ball._physics_process(0.16)
	ball._physics_process(0.12)
	check(is_equal_approx(ball.speed, 140.0) and ball._plasma_tick_count == 2,
		"leaving contact restores normal flight after the complete hold and recovery")
	ball.free()
	ball = shot()
	await frames()
	ball._physics_process(0.01)
	check(ball.speed == 140.0 and ball._plasma_contact_hold_left == 0.0,
		"a fresh projectile starts at full speed without inheriting a contact hold")


func check_enchantment_damage() -> void:
	# Use different direct/original damage and a player elemental bonus to catch
	# effects that accidentally bypass the plasma-specific scale.
	await plasma_fixture([Vector2.ZERO, Vector2(45, 0)])
	event = DamageEvent.create({"damage": 100, "original_damage": 80, "element_damage_bonus": 45,
		"source_weapon_id": weapon.weapon_id})
	weapon._attached_item_instances = [{"effect_ids": ["explosion"]}]
	var ball := shot()
	ball._process_plasma_contact(0.0)
	await frames()
	check(enemies[0].current_hp == 9900 and enemies[0]._knockback_timer > 0 and enemies[1].current_hp == 10000 and enemies[1]._knockback_timer > 0,
		"plasma keeps full direct damage; shockwave pushes contact target and neighbors inside 55.2 pixels without extra damage")
	for tick in 4:
		ball._process_plasma_contact(0.101)
		await frames()
	check(enemies[0].current_hp == 9500 and enemies[1].current_hp == 10000,
		"five shockwaves add zero damage even after the plasma ball expires")
	check(event.damage == 100 and event.get_elemental_base_damage() == 125.0,
		"plasma enchantment scaling does not mutate the source or later direct ticks")

	await plasma_fixture([Vector2.ZERO])
	event = DamageEvent.create({"damage": 100, "original_damage": 80, "element_damage_bonus": 45,
		"source_weapon_id": weapon.weapon_id})
	weapon._attached_item_instances = [{"effect_ids": ["lightning"]}]
	ball = shot()
	ball._process_plasma_contact(0.0)
	await frames()
	check(enemies[0].current_hp == 9886, "lightning also receives the scaled base rather than full original damage")

	var small := DamageEvent.create({"damage": 12, "original_damage": 12, "element_damage_bonus": 2,
		"elemental_damage_scale": 0.2})
	var delayed := small.duplicate_event()
	check(is_equal_approx(delayed.get_elemental_base_damage(), 2.8) and delayed.get_elemental_damage(0.55) == 2,
		"small elemental components combine before scaling and final rounding; event copies preserve the scale")
	var ordinary := DamageEvent.create({"damage": 12, "element_damage_bonus": 2})
	check(ordinary.get_elemental_base_damage() == 14.0 and ordinary.get_elemental_damage(0.55) == 8,
		"ordinary weapon elemental damage retains its original scale")


func check_empty_enchantment_impacts() -> void:
	var original_skip := ProjectileInstance.skip_empty_plasma_impacts
	var original_water_limit := EffectScheduler.projectile_split_water_limit
	var original_diagnostics := DIAGNOSTICS.enabled
	for skip in [false, true]:
		await plasma_fixture([Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO])
		ProjectileInstance.skip_empty_plasma_impacts = skip
		EffectScheduler.projectile_split_water_limit = true
		weapon._attached_item_instances = [
			{"effect_ids": ["fire"], "item_instance_id": "prefix"},
			{"effect_ids": ["split"], "item_instance_id": "split_slot"},
			{"effect_ids": ["electric_spark"], "item_instance_id": "spark"},
			{"effect_ids": ["water"], "item_instance_id": "water_slot"},
		]
		var ball := shot()
		ball.damage_event.split_child = true
		ball.damage_event.enchantment_start = 2
		ball.damage_event.mark_projectile_split()
		var budget := ball.damage_event.proc_budget
		budget[DamageEvent.PROJECTILE_SPLIT_WATER_USED] = true
		budget["spark"] = EffectScheduler.split_proc_limit - 1
		DIAGNOSTICS.reset()
		DIAGNOSTICS.enabled = true
		var hit_order: Array[int] = []
		ball.plasma_target_hit.connect(func(target, _damage): hit_order.append(target.get_instance_id()))
		ball._process_plasma_tick(enemies)
		check(budget["spark"] == EffectScheduler.split_proc_limit and not budget.has("prefix") and not budget.has("water_slot"),
			"plasma consumes the last live suffix slot without revisiting the prefix or reopening capped water")
		check(DIAGNOSTICS.counters.get(&"enchantment.electric_spark") == 1 and DIAGNOSTICS.counters.get(&"plasma_empty_impacts") == 3
			and DIAGNOSTICS.counters.get(&"plasma_empty_impacts_skipped", 0) == (2 if skip else 0),
			"only repeated empty impacts can bypass the dispatcher")
		check(enemies.all(func(enemy): return enemy.current_hp == 9988) and hit_order == enemies.map(func(enemy): return enemy.get_instance_id())
			and ball._plasma_enchant_casts.values() == [1, 1, 1, 1], "every target keeps its direct hit, signal order and per-target accounting")
		EffectScheduler.projectile_split_water_limit = false
		ball._process_plasma_tick(enemies)
		check(budget["water_slot"] == EffectScheduler.split_proc_limit and DIAGNOSTICS.counters.get(&"enchantment.water") == EffectScheduler.split_proc_limit,
			"the following tick rechecks the suffix and respects the legacy water limit")
		DIAGNOSTICS.enabled = false
	DIAGNOSTICS.reset()
	DIAGNOSTICS.enabled = original_diagnostics
	EffectScheduler.projectile_split_water_limit = original_water_limit
	ProjectileInstance.skip_empty_plasma_impacts = original_skip
