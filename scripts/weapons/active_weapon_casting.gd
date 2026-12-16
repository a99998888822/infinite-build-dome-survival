extends RefCounted
class_name ActiveWeaponCasting
## Execution and cooldown belong to the weapon instance, never its slot number.
var loadout: Node
var states: Dictionary = {}
var mobility_planner := AutoMobilityPlanner.new()
var manual_aiming := false
var loadout_trace: Variant = null
var loadout_slow_phases: Dictionary = {}

func finish_loadout_phase(phase: String, started: int, weapon_id: String = "") -> void:
	var elapsed := Time.get_ticks_usec() - started
	var key := phase if weapon_id.is_empty() else phase + "/" + weapon_id
	loadout_trace[key] = int(loadout_trace.get(key, 0)) + elapsed
	if elapsed >= 8000:
		var previous: Array = loadout_slow_phases.get(key, [0, 0])
		if elapsed > int(previous[1]):
			loadout_slow_phases[key] = [started, elapsed]

func state_for(weapon: WeaponInstance) -> Dictionary:
	if not states.has(weapon.instance_id):
		states[weapon.instance_id] = {"executing": false, "remaining": 0.0, "total": 0.0, "tail": 0.0, "body": null, "feedback_pending": false}
	return states[weapon.instance_id]

func can_cast(weapon: WeaponInstance) -> bool:
	if weapon.has_effect("orbit") and loadout.is_inside_tree():
		for flight in loadout.get_tree().get_nodes_in_group("pattern_flights"):
			if flight.cancelled or flight.weapon.source_instance_id != weapon.instance_id or not flight.plan.orbit: continue
			if flight.weapon.get_enchantment_sequence() == weapon.get_enchantment_sequence() and flight.plan.initial_count == maxi(1, int(weapon.get_stat("projectile_count"))) and is_equal_approx(flight.period, weapon.get_active_cooldown_seconds()) and is_equal_approx(flight.reach, weapon.get_attack_range()):
				return false
	if weapon.is_mobility_weapon() and is_instance_valid(weapon.owner_player) and weapon.owner_player.is_mobility_moving():
		return false
	if weapon.is_return_ready(): return true
	var state := state_for(weapon)
	return not state.executing and float(state.remaining) <= 0.0

func auto_attack() -> void:
	var profiled := FrameProfiler.begin()
	_auto_attack_body()
	FrameProfiler.finish(&"weapon_auto_attack", profiled)


func _auto_attack_body() -> void:
	# Use the same snapshots, animation and cooldown as a manual cast.
	for weapon: WeaponInstance in loadout.weapon_instances:
		if weapon is ProgramBow:
			continue
		if weapon.is_furnace():
			var furnace_started := Time.get_ticks_usec() if loadout_trace != null else 0
			cast(weapon, loadout.owner_player.global_position, true)
			if furnace_started > 0:
				finish_loadout_phase("auto_cast", furnace_started, weapon.weapon_id)
			continue
		var started := Time.get_ticks_usec() if loadout_trace != null else 0
		var eligible := not weapon.is_mobility_weapon() and CombatSettings.is_weapon_automatic(weapon) and can_cast(weapon)
		if started > 0:
			finish_loadout_phase("auto_check", started, weapon.weapon_id)
		if not eligible:
			continue
		started = Time.get_ticks_usec() if loadout_trace != null else 0
		var target := _auto_target(weapon)
		if started > 0:
			finish_loadout_phase("auto_target", started, weapon.weapon_id)
		if target != null:
			started = Time.get_ticks_usec() if loadout_trace != null else 0
			cast(weapon, weapon.get_auto_target_position(target), true)
			if started > 0:
				finish_loadout_phase("auto_cast", started, weapon.weapon_id)

func _auto_target(weapon: WeaponInstance) -> EnemyController:
	if weapon.is_copper_lamp():
		# Acquisition and continuous tracking use the same range and line of sight.
		return DirectedWeaponRuntime.nearest(weapon, weapon.get_attack_range())
	var origin := weapon.get_attack_origin()
	var query := weapon.targeting_query
	query.configure_targeting(weapon)
	query.place(Transform2D(0, origin))
	var nearest: EnemyController
	var nearest_distance := INF
	for node in EnemyRegistry.get_registered_enemies():
		var enemy := node as EnemyController
		if not is_instance_valid(enemy) or not enemy.is_inside_tree() or not enemy.is_alive():
			continue
		if enemy is EliteRusher and enemy.skill_state == "spawn":
			continue
		var offset := enemy.global_position - origin
		var distance := offset.length_squared()
		if distance >= nearest_distance:
			continue
		if not query.overlaps(enemy):
			continue
		nearest = enemy
		nearest_distance = distance
	return nearest

func tick(delta: float) -> void:
	var profiled := FrameProfiler.begin()
	_tick_body(delta)
	FrameProfiler.finish(&"weapon_tick", profiled)


func _tick_body(delta: float) -> void:
	if bool(GameGlobal.get_runtime_flag("battle_runtime_paused", false)):
		return
	for weapon: WeaponInstance in loadout.get_owned_weapons():
		if weapon is ProgramBow:
			continue
		var started := Time.get_ticks_usec() if loadout_trace != null else 0
		var state := state_for(weapon)
		# The tome's first cast starts one clock shared by return availability and HUD.
		# Returning/interrupting never restarts that clock.
		if weapon.cooldown_starts_on_cast():
			state.remaining = maxf(0.0, float(state.remaining) - delta)
			if weapon.is_star_tome() and float(state.remaining) <= 0.0 and weapon.mobility_runtime != null:
				var runtime: Variant = weapon.mobility_runtime.get_ref()
				if is_instance_valid(runtime) and not runtime.cancelled: runtime.expire_return()
		if state.executing:
			state.tail = maxf(0.0, float(state.tail) - delta)
			var body: Variant = state.body.get_ref() if state.body is WeakRef else null
			var playing := false
			if is_instance_valid(body) and not body.cancelled:
				if body is CopperLamp:
					playing = body.burst_active
				elif body is MutantTentacle:
					playing = body.attacking
				elif body is MeteorFlail:
					playing = body.is_swinging()
				elif body.has_method("is_attacking"):
					playing = body.is_attacking()
			if not playing and float(state.tail) <= 0:
				_finish(weapon)
		elif not weapon.cooldown_starts_on_cast():
			state.remaining = maxf(0, float(state.remaining) - delta)
		if bool(state.get("feedback_pending", false)) and not state.executing and float(state.remaining) <= 0.0:
			state.feedback_pending = false
			weapon.cooldown_ready_changed.emit(true)
		if started > 0:
			finish_loadout_phase("weapon_state", started, weapon.weapon_id)

func _finish(weapon: WeaponInstance) -> void:
	var state := state_for(weapon)
	if not state.executing:
		return
	state.executing = false
	if not weapon.cooldown_starts_on_cast():
		state.total = weapon.get_active_cooldown_seconds()
		state.remaining = state.total
	var body: Variant = state.body.get_ref() if state.body is WeakRef else null
	if is_instance_valid(body) and (body is CopperLamp or body is MutantTentacle):
		body.cancel()
	state.body = null

func interrupt(weapon: WeaponInstance) -> void:
	if weapon.mobility_runtime != null:
		var runtime: Variant = weapon.mobility_runtime.get_ref()
		if is_instance_valid(runtime): runtime.cancel()
	_finish(weapon)

func cast(source: WeaponInstance, point: Vector2, automatic: bool = false) -> bool:
	if source is ProgramBow:
		return loadout.program_casting.try_fire(loadout, source)
	var started := Time.get_ticks_usec() if loadout_trace != null and automatic else 0
	if source.is_furnace() and not automatic: return false
	if not can_cast(source) or not loadout.weapon_instances.has(source):
		return false
	if not is_instance_valid(loadout.owner_player) or not loadout.owner_player.alive or bool(GameGlobal.get_runtime_flag("battle_runtime_paused", false)):
		return false
	if not automatic: mobility_planner.manual_priority()
	if source.is_return_ready():
		if automatic: return false
		return source.mobility_runtime.get_ref().request_return()
	if source.is_copper_lamp():
		var target_started := Time.get_ticks_usec() if started > 0 else 0
		var target := _auto_target(source)
		if target_started > 0:
			finish_loadout_phase("lamp_cast_target", target_started, source.weapon_id)
		if target == null:
			return false
	var snapshot_started := Time.get_ticks_usec() if started > 0 else 0
	var weapon := source.make_cast_copy()
	if snapshot_started > 0:
		finish_loadout_phase("cast_snapshot", snapshot_started, source.weapon_id)
	var origin: Vector2 = loadout.owner_player.global_position
	var offset := point - origin
	var aim: Vector2 = offset.normalized() if offset.length_squared() > 0.01 else loadout.owner_player.last_move_direction
	var root: Node = loadout._get_visual_root()
	var body: Node2D
	weapon.begin_attack()
	var pattern := AttackPatternPlan.build(weapon)
	var shaped := weapon.has_effect("radial") or weapon.has_effect("orbit") or weapon.has_effect("giant") or weapon.has_effect("satellite")
	if started > 0:
		finish_loadout_phase("cast_prepare", started, source.weapon_id)
		started = Time.get_ticks_usec()
	if shaped and not weapon.is_mobility_weapon() and not weapon.is_saber():
		if pattern.orbit:
			for previous in loadout.get_tree().get_nodes_in_group("pattern_flights"):
				if previous.weapon.source_instance_id == source.instance_id and previous.plan.orbit: previous.cancel()
		if pattern.orbit or pattern.satellite or weapon.weapon_id in AttackPatternPlan.FLIGHT:
			var flight := PatternFlightRuntime.new()
			root.add_child(flight)
			flight.initialize(weapon, source, pattern, origin, aim, offset)
			body = flight
		else:
			var volley := PatternNativeVolley.new()
			root.add_child(volley)
			volley.initialize(weapon, pattern, aim)
			body = volley
	elif weapon.is_furnace():
		var furnace := FurnaceRuntime.new()
		root.add_child(furnace)
		furnace.initialize(weapon)
		body = furnace
	elif weapon.is_saber():
		var saber := SaberRuntime.new()
		root.add_child(saber)
		if not saber.initialize(weapon, source, point):
			saber.queue_free()
			return false
		body = saber
	elif weapon.is_mobility_weapon():
		var mobility := MobilityWeaponRuntime.new()
		root.add_child(mobility)
		mobility.initialize(weapon, source, point, automatic)
		body = mobility
	elif weapon.is_copper_lamp():
		var lamp_started := Time.get_ticks_usec() if started > 0 else 0
		var lamp := CopperLamp.new()
		root.add_child(lamp)
		if lamp_started > 0:
			finish_loadout_phase("lamp_attach", lamp_started, source.weapon_id)
		lamp.initialize(weapon, finish_loadout_phase if started > 0 else Callable())
		lamp.externally_driven = true
		lamp.burst_active = true
		# The lamp tracks an enemy even on manual casts; use the real spray aim.
		lamp_started = Time.get_ticks_usec() if started > 0 else 0
		var target := _auto_target(source)
		if lamp_started > 0:
			finish_loadout_phase("lamp_aim_target", lamp_started, source.weapon_id)
		if target != null:
			aim = origin.direction_to(target.global_position)
		lamp.heading = aim
		body = lamp
	elif weapon.is_mutant_tentacle():
		var tentacle := MutantTentacle.new()
		root.add_child(tentacle)
		tentacle.initialize(weapon)
		tentacle.try_attack(aim)
		body = tentacle
	elif weapon.is_earth_hammer():
		var hammer := EarthHammer.new()
		root.add_child(hammer)
		hammer.initialize(weapon, aim)
		body = hammer
	elif weapon.is_camp_dagger():
		var dagger := CampDagger.new()
		root.add_child(dagger)
		dagger.initialize(weapon, aim)
		dagger.configure_continuous_combo()
		body = dagger
	elif weapon.is_nightwatch_spear():
		var spear := NightwatchSpear.new()
		root.add_child(spear)
		spear.initialize(weapon, aim)
		body = spear
	elif weapon.is_meteor_flail():
		var flail := MeteorFlail.new()
		root.add_child(flail)
		flail.initialize(weapon, aim)
		body = flail
	elif weapon.is_ritual_tome():
		var domain := RitualDomain.new()
		root.add_child(domain)
		domain.initialize(weapon, true)
		body = domain
	elif weapon.is_grenade():
		for landing in AttackFootprint.grenade_landings(weapon, offset):
			var grenade := GrenadeProjectile.new()
			root.add_child(grenade)
			grenade.initialize(weapon, weapon.calculate_damage_events()[0], origin, origin + landing)
			grenade.elliptical_blast = true
			grenade.blast_radius = AttackFootprint.grenade_blast_axes(weapon).x
		AudioManager.play_sfx_path(str(weapon.weapon_data.get("launch_sfx", "")), 100, "grenade_launch")
	elif weapon.is_coin_purse():
		loadout._fire_coins(weapon, aim)
	else:
		var damage_started := Time.get_ticks_usec() if started > 0 else 0
		var event: DamageEvent = weapon.calculate_damage_events()[0]
		if damage_started > 0:
			finish_loadout_phase("projectile_damage_roll", damage_started, source.weapon_id)
		if not loadout._spawn_projectiles(weapon, event, origin + aim * weapon.get_attack_range(), weapon.get_attack_range()):
			return false
	if started > 0:
		finish_loadout_phase("cast_runtime", started, source.weapon_id)
		started = Time.get_ticks_usec()
	if not weapon.is_coin_purse():
		loadout.weapon_fired.emit(weapon.weapon_id, pattern.units.size() if pattern.changed else maxi(1, int(weapon.get_stat("projectile_count"))))
	source.volley_index += 1
	source.attack_context = weapon.attack_context
	source.attack_timer = 0
	var state := state_for(source)
	state.executing = true
	if source.cooldown_starts_on_cast():
		state.total = weapon.get_active_cooldown_seconds()
		state.remaining = state.total
	state.body = weakref(body) if body != null else null
	state.tail = float(weapon.weapon_data.get("active_recovery_ms", 180)) / 1000.0 if body == null else 0.0
	state.feedback_pending = true
	source.cooldown_ready_changed.emit(false)
	loadout.owner_player.play_weapon_action(source.weapon_id, body, 0.0, aim)
	if started > 0:
		finish_loadout_phase("cast_feedback", started, source.weapon_id)
	return true
