extends "res://scripts/tests/weapon_contact_regression_test.gd"
## Flight must advance on every tick, including low-quality mobile configurations.

func _run() -> void:
	CampProgression.begin_transient_session()
	PerformanceBudget.set_process(false)
	for tier in [0, 1, 2]:
		PerformanceBudget._tier = tier
		for hz in [30, 60]:
			for id in [BOW, PLASMA, SPEAR, COIN]:
				await prepare(id, [])
				var projectile: Node2D
				if id == SPEAR:
					projectile = NightwatchSpearShard.new()
					host.add_child(projectile)
					projectile.initialize(weapon.make_cast_copy(), weapon.calculate_damage_events()[0], "cadence_shard", Vector2.ZERO, Vector2.RIGHT, 1000.0, null, 1.0, Callable(), {}, 1)
					projectile.set_physics_process(false)
				else:
					projectile = start_cast()
				projectile.remaining_distance = 1000.0
				for tick_index in 4:
					var before: Vector2 = projectile.global_position
					var distance_before: float = projectile.remaining_distance
					var step: float = projectile.speed / float(hz)
					projectile._physics_process(1.0 / float(hz))
					var context := "%s tier=%d hz=%d tick=%d" % [id, tier, hz, tick_index]
					check(projectile.global_position.is_equal_approx(before + Vector2.RIGHT * step), "continuous flight " + context)
					check(is_equal_approx(projectile.remaining_distance, distance_before - step), "range paid every tick " + context)
				var paused_at: Vector2 = projectile.global_position
				GameGlobal.set_runtime_flag("battle_runtime_paused", true)
				projectile._physics_process(1.0)
				check(projectile.global_position == paused_at, "pause holds flight " + id)
				GameGlobal.set_runtime_flag("battle_runtime_paused", false)
				projectile.remaining_distance = 0.5
				projectile._physics_process(1.0 / float(hz))
				check(projectile.cancelled, "short final step expires immediately " + id)
	PerformanceBudget._tier = PerformanceBudget.TIER_MINIMAL
	for id in [BOW, PLASMA, COIN]:
		await prepare(id, [Vector2(80, 0)])
		var projectile := start_cast()
		await frames()
		projectile._physics_process(160.0 / float(projectile.speed))
		await frames()
		check(enemies[0].current_hp < 10000, "long-step contact at minimal quality " + id)
	# The inherited lifecycle suite includes hand cannon, unavailable on mobile.
	# Exercise it in the desktop pass; mobile above covers all shared flight paths.
	if not MobileProfile.is_mobile():
		await _projectile_lifecycle()
	host.queue_free()
	await frames()
	CampProgression.end_transient_session()
	print("PROJECTILE_MOTION_CADENCE checks=%d failures=%d" % [checks, failures])
	get_tree().quit(1 if failures else 0)
