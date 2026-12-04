extends DirectedWeaponRuntime
class_name CopperLamp

const FLAME_VISUAL := preload("res://scripts/effects/copper_lamp_flame.gd")
const LOOP_AUDIO := preload("res://scripts/audio/gameplay_loop.gd")
var spray_audio: AudioStreamPlayer
signal spray_started
var heat := 0.0
var cooling := 0.0
var cooling_duration := 2.6
var firing := false
var target: EnemyController
var tick_left := 0.0
var proc_left := 0.0
var beams: Array[Dictionary] = []
var _beam_queries: Array[WeaponContactQuery] = []
var externally_driven := false
var burst_active := false
var burst_duration := 1.8
var flame_visuals: Array[Node2D] = []
## Explicit direction is reserved for effect reviews and bounce replays.
var manual_control := false
var manual_direction := Vector2.RIGHT


func initialize(source: WeaponInstance, trace: Callable = Callable()) -> void:
	var started := Time.get_ticks_usec() if trace.is_valid() else 0
	bind_weapon(source, "copper_lamps")
	spray_audio = LOOP_AUDIO.new()
	add_child(spray_audio)
	if started > 0:
		trace.call("lamp_audio_attach", started, source.weapon_id)
		started = Time.get_ticks_usec()
	var stream := load(str(weapon.weapon_data.spray_loop_sfx)) as AudioStreamWAV
	if started > 0:
		trace.call("lamp_audio_load", started, source.weapon_id)
		started = Time.get_ticks_usec()
	spray_audio.configure(stream, -16.0, "CombatSFX")
	if started > 0:
		trace.call("lamp_audio_configure", started, source.weapon_id)


func cancel() -> void:
	if is_instance_valid(spray_audio):
		spray_audio.stop()
	super.cancel()


func _physics_process(delta: float) -> void:
	var profiled := FrameProfiler.begin()
	_physics_process_body(delta)
	FrameProfiler.finish(&"proj_lamp", profiled)


func _physics_process_body(delta: float) -> void:
	if not ready_to_tick():
		if is_instance_valid(spray_audio):
			spray_audio.set_active(false)
		return
	age += delta
	global_position = weapon.get_attack_origin()
	if manual_control and not manual_direction.is_zero_approx():
		heading = manual_direction.normalized()
	proc_left = maxf(0, proc_left - delta)
	var was_firing := firing
	firing = false
	beams.clear()
	if cooling > 0:
		cooling = maxf(0, cooling - delta)
		heat = cooling / cooling_duration
		target = null
	else:
		target = null if manual_control else nearest(weapon, weapon.get_attack_range())
		if not burst_active and not externally_driven and weapon.attack_timer <= 0 and is_instance_valid(target):
			burst_active = true
		if burst_active:
			firing = true
			if not was_firing:
				# Snapshot duration once; extra projectiles add time, not overlapping cones.
				burst_duration = weapon.get_lamp_spray_seconds()
				if is_instance_valid(target):
					heading = global_position.direction_to(target.global_position)
				tick_left = 0
				if not externally_driven:
					weapon.begin_attack()
				spray_started.emit()
			elif is_instance_valid(target):
				var relative := target.global_position - global_position
				if not relative.is_zero_approx():
					var turn := deg_to_rad(float(weapon.weapon_data.get("lamp_turn_degrees_per_second", 180))) * delta
					heading = Vector2.from_angle(rotate_toward(heading.angle(), relative.angle(), turn))
			# A started burst burns for its full duration, even with no target.
			_build_beams()
			# Build shield geometry only when this cast actually has a shield.
			# Damage still performs its original cone test on every settlement.
			if weapon.has_effect("guard"):
				for beam_index in beams.size():
					var query := _beam_query(beam_index)
					ProjectileGuard.intercept(self, weapon, query.shape, Transform2D(0, global_position))
			var available := maxf(0, (1.0 - heat) * burst_duration)
			var firing_delta := minf(delta, available)
			heat = minf(1, heat + firing_delta / burst_duration)
			tick_left -= firing_delta
			var interval := maxf(0.025, float(weapon.weapon_data.lamp_tick_ms) / 1000.0 * speed_scale())
			while tick_left <= 0:
				_tick_damage()
				tick_left += interval
			if heat >= 0.99999:
				cooling_duration = weapon.get_actual_attack_interval_seconds()
				cooling = cooling_duration
				firing = false
				burst_active = false
		else:
			heat = maxf(0, heat - delta / weapon.get_actual_attack_interval_seconds())
			tick_left = 0
	_sync_flame_visuals()
	spray_audio.set_active(firing)
	queue_redraw()


func _build_beams() -> void:
	beams.append({"direction": heading, "reach": weapon.get_attack_range(), "power": 1.0, "child": false})
	# Side jets share the same uninterrupted burst; no recursive splitting.
	for profile in weapon.get_split_profiles():
		for i in int(profile.child_count):
			var fraction := float(i + 1) / float(int(profile.child_count) + 1)
			var angle := lerpf(-float(profile.spread_angle), float(profile.spread_angle), fraction)
			beams.append({"direction": AttackFootprint.spread_direction(heading, deg_to_rad(angle)), "reach": weapon.get_attack_range() * 0.65, "power": profile.damage_multiplier, "child": true, "enchantment_start": profile.enchantment_start})


func _ordered_damage_targets() -> Array[Node]:
	var registered := EnemyRegistry.get_registered_enemies()
	var count := registered.size()
	var indices: Array[int] = []
	indices.resize(count)
	var distances := PackedFloat64Array()
	distances.resize(count)
	var origin := global_position
	for i in count:
		indices[i] = i
		distances[i] = origin.distance_squared_to((registered[i] as Node2D).global_position)
	# Same input length and comparison as the original sort, including ties.
	# Snapshot only this settlement's distances; hits may move/kill targets later.
	indices.sort_custom(func(a: int, b: int): return distances[a] < distances[b])
	var ordered: Array[Node] = []
	ordered.resize(count)
	for i in count:
		ordered[i] = registered[indices[i]]
	return ordered


func _tick_damage() -> void:
	var diagnostic_start := preload("res://scripts/battle/combat_diagnostics.gd").begin()
	var can_proc := proc_left <= 0
	var enemies := _ordered_damage_targets()
	AudioManager.begin_combat_audio()
	weapon.reset_hit_sfx_state()
	for beam_index in beams.size():
		var beam := beams[beam_index]
		var proc_used := false
		var event := weapon.calculate_damage_events()[0]
		event.split_child = bool(beam.child)
		event.enchantment_start = int(beam.get("enchantment_start", 0))
		event.damage = maxi(1, roundi(event.damage * float(beam.power)))
		event.elemental_damage_scale *= float(beam.power)
		var direction: Vector2 = beam.direction
		var query := _beam_query(beam_index)
		query.place(Transform2D(0, global_position))
		for node in enemies:
			var enemy := node as EnemyController
			if not is_instance_valid(enemy) or not enemy.is_alive():
				continue
			if not query.overlaps(enemy):
				continue
			if not clear_path(self, global_position, enemy.global_position):
				continue
			if can_proc and not proc_used:
				var proc := event.duplicate_event()
				proc.elemental_damage_scale *= float(weapon.weapon_data.lamp_proc_percent) / 100.0
				EFFECTS.trigger_weapon_impact(get_parent(), weapon, proc, enemy.global_position, direction, enemy)
				proc_used = true
				proc_left = float(weapon.weapon_data.lamp_proc_ms) / 1000.0
			deal_hit(enemy, event, direction, bool(beam.child), false)
	AudioManager.end_combat_audio()
	preload("res://scripts/battle/combat_diagnostics.gd").finish(&"lamp_damage", diagnostic_start)


func _beam_query(index: int) -> WeaponContactQuery:
	while _beam_queries.size() <= index:
		_beam_queries.append(WeaponContactQuery.new())
	var beam := beams[index]
	var query := _beam_queries[index]
	query.configure_lamp(beam.direction, float(beam.reach), weapon.get_lamp_cone_degrees())
	return query


func _draw() -> void:
	if cancelled:
		return
	if heat > 0 and not externally_driven:
		draw_rect(Rect2(-18, 32, 36, 4), Color("172022"))
		draw_rect(Rect2(-17, 33, 34 * heat, 2), Color("9c6545") if cooling > 0 else Color("e89c4f"))


func _sync_flame_visuals() -> void:
	var diagnostic_start := preload("res://scripts/battle/combat_diagnostics.gd").begin()
	var needed := beams.size() if firing else 0
	while flame_visuals.size() < needed:
		var visual := FLAME_VISUAL.new()
		add_child(visual)
		flame_visuals.append(visual)
	for i in flame_visuals.size():
		flame_visuals[i].visible = i < needed
		if i < needed:
			var beam := beams[i]
			flame_visuals[i].configure(beam.direction, float(beam.reach), weapon.get_lamp_cone_degrees(), age, bool(beam.child))
	preload("res://scripts/battle/combat_diagnostics.gd").finish(&"lamp_visual_sync", diagnostic_start)
