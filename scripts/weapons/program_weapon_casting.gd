extends RefCounted
class_name ProgramWeaponCasting

const MAX_PROJECTILES := 24

var _random := RandomNumberGenerator.new()
var _live_reservations: Array[WeakRef] = []


func _init() -> void:
	_random.randomize()


func tick(loadout: WeaponLoadout, delta: float) -> void:
	for weapon in loadout.weapon_instances:
		var bow := weapon as ProgramBow
		if bow == null:
			continue
		var state := loadout.active_casting.state_for(bow)
		state.remaining = maxf(0.0, float(state.remaining) - delta)
		if float(state.remaining) > 0.0:
			continue
		if state.feedback_pending:
			state.feedback_pending = false
			bow.cooldown_ready_changed.emit(true)
		try_fire(loadout, bow)


func try_fire(loadout: WeaponLoadout, bow: ProgramBow) -> bool:
	if not is_instance_valid(loadout.owner_player) or not loadout.owner_player.alive:
		return false
	if bool(GameGlobal.get_runtime_flag("battle_runtime_paused", false)) or not loadout.weapon_instances.has(bow):
		return false
	var state := loadout.active_casting.state_for(bow)
	if float(state.remaining) > 0.0 or not bow.plan.issue.is_empty():
		return false
	var projectile_count := maxi(1, int(bow.get_stat("projectile_count")))
	var plan := bow.plan
	if projectile_count * plan.fanout > ProgramPlan.MAX_FANOUT:
		return false
	var reserved := 0
	for index in range(_live_reservations.size() - 1, -1, -1):
		var active := _live_reservations[index].get_ref() as RefCounted
		if active == null:
			_live_reservations.remove_at(index)
		else:
			reserved += int(active.get_meta("slots"))
	var slots := projectile_count * plan.projectile_slots
	if reserved + slots > MAX_PROJECTILES:
		return false
	var target := DirectedWeaponRuntime.nearest(bow, bow.get_attack_range())
	if target == null:
		return false
	var carrier_weapon := bow.make_cast_copy()
	# The shared attack context keeps this reservation alive through deferred
	# child spawns and guided ice flights, even after the parent arrows retire.
	var reservation := RefCounted.new()
	reservation.set_meta("slots", slots)
	carrier_weapon.attack_context["program_reservation"] = reservation
	var origin := carrier_weapon.get_attack_origin()
	var aim := origin.direction_to(carrier_weapon.get_auto_target_position(target))
	if aim.is_zero_approx():
		aim = loadout.owner_player.last_move_direction
	var cast_random := RandomNumberGenerator.new()
	cast_random.seed = _random.randi()
	carrier_weapon.attack_context["program_random"] = cast_random
	var half_spread := deg_to_rad(maxf(0.0, carrier_weapon.get_spread_angle() - plan.spread_reduction) / 2.0)
	var fired := 0
	for _index in projectile_count:
		var direction := aim.rotated(cast_random.randf_range(-half_spread, half_spread))
		var critical := cast_random.randf() * 100.0 < carrier_weapon.get_stat("crit_chance")
		var event := carrier_weapon._build_damage_event(WeaponInstance.DAMAGE_KIND_RANGED, critical, false)
		var multiplier := carrier_weapon.get_stat("crit_damage") / 100.0 if critical else 1.0
		event.damage = maxi(1, roundi(bow.preview_damage() * multiplier))
		event.original_damage = event.damage
		if loadout._spawn_projectile_from(carrier_weapon, event, direction, carrier_weapon.get_attack_range(),
				origin, {}, 0, plan):
			fired += 1
	if fired == 0:
		return false
	_live_reservations.append(weakref(reservation))
	state.total = bow.get_active_cooldown_seconds()
	state.remaining = state.total
	state.feedback_pending = true
	bow.cooldown_ready_changed.emit(false)
	loadout.weapon_fired.emit(bow.weapon_id, fired)
	loadout.owner_player.play_weapon_action(bow.weapon_id, null, 0.0, aim)
	return true
