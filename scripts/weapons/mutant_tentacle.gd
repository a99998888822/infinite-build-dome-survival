extends DirectedWeaponRuntime
class_name MutantTentacle

const BODY := preload("res://assets/sprites/weapons/mutant_tentacle/mutant_tentacle.png")
const FRAME_ENDS := [0.30, 0.46, 0.60, 0.64, 0.68, 0.72, 0.76, 0.80, 0.84, 0.87, 0.90, 0.93, 0.96, 1.04, 1.12, 1.24, 1.32, 1.40, 1.50]
## Sweep smear left by the curling limb, in the tentacle's own flesh ramp.
const TRAIL_COLORS := [Color("4D3354"), Color("724266"), Color("94587C")]
const TRAIL_ALPHA := [0.62, 0.48, 0.36]
const TRAIL_WIDTH_DEGREES := 34.0
const SWEEP_MARGIN_DEGREES := 6.0
const SWEEP_RECOVER := 0.05
const BRANCH_LIFE := 0.18
const BRANCH_REACH_SCALE := 0.65
const BRANCH_ARC_SCALE := 0.8
var attacking := false
var directions: Array[Vector2] = []
## `hit_time` is now the coil before the scrape starts; `motion_duration` is the
## whole swing (coil + scrape + recovery).
var motion_duration := 0.42
var hit_time := 0.14
var sweep_duration := 0.23
var split_used := false
var branches: Array[Dictionary] = []
var sweeps: Array[Dictionary] = []
var sweep_reverse := false


func initialize(source: WeaponInstance) -> void:
	bind_weapon(source, "mutant_tentacles")
	hide()


func try_attack(direction: Vector2) -> bool:
	if attacking:
		return false
	heading = direction.normalized() if not direction.is_zero_approx() else Vector2.RIGHT
	attacking = true
	age = 0
	split_used = false
	branches.clear()
	sweeps.clear()
	directions.clear()
	motion_duration = float(weapon.weapon_data.tentacle_motion_ms) / 1000.0
	hit_time = float(weapon.weapon_data.tentacle_hit_ms) / 1000.0
	if weapon.use_active_range_rules:
		motion_duration *= 1.5
		hit_time *= 1.5
	sweep_duration = maxf(0.05, motion_duration - hit_time - SWEEP_RECOVER)
	sweep_reverse = bool(weapon.weapon_data.get("tentacle_sweep_reverse", false))
	for angle in weapon.get_projectile_angles():
		var aim := heading.rotated(deg_to_rad(angle))
		directions.append(aim)
		sweeps.append(_make_sweep(aim, fan_arc(), weapon.get_attack_range(), 1.0, false, hit_time, sweep_duration, 0, {}))
	show()
	queue_redraw()
	return true


func fan_arc() -> float:
	return weapon.get_tentacle_arc_degrees()


func _make_sweep(direction: Vector2, arc: float, reach: float, power: float, child: bool, start: float,
		duration: float, continuation: int, inherited_budget: Dictionary) -> Dictionary:
	var event := weapon.calculate_damage_events()[0]
	if child: event.proc_budget = inherited_budget
	event.split_child = child
	event.enchantment_start = continuation
	event.damage = maxi(1, roundi(event.damage * power))
	event.elemental_damage_scale *= power
	var half := deg_to_rad(arc) * 0.5
	return {"direction": direction, "arc": arc, "reach": reach, "child": child, "event": event,
		"hits": {}, "start": start, "duration": maxf(0.02, duration),
		"travel": -1.0 if sweep_reverse else 1.0, "angle": half if sweep_reverse else -half}


func _physics_process(delta: float) -> void:
	var profiled := FrameProfiler.begin()
	_physics_process_body(delta)
	FrameProfiler.finish(&"proj_tentacle", profiled)


func _physics_process_body(delta: float) -> void:
	if not ready_to_tick():
		return
	global_position = weapon.get_attack_origin()
	if attacking:
		age += delta / maxf(speed_scale(), 0.001)
		for sweep in sweeps:
			_advance_sweep(sweep, age)
		if age >= motion_duration:
			attacking = false
	for branch in branches:
		branch.age += delta
		_advance_sweep(branch, float(branch.age))
	branches = branches.filter(func(branch): return float(branch.age) < BRANCH_LIFE)
	visible = attacking or not branches.is_empty()
	queue_redraw()


func _advance_sweep(sweep: Dictionary, clock: float) -> void:
	var progress := clampf((clock - float(sweep.start)) / float(sweep.duration), 0.0, 1.0)
	var half := deg_to_rad(float(sweep.arc)) * 0.5
	var eased := progress * progress * (3.0 - 2.0 * progress)
	var target := lerpf(-half, half, eased) * float(sweep.travel)
	var from := float(sweep.angle)
	if absf(target - from) < 0.0001:
		return
	# Contact follows the limb: query only the slice swept since the last tick.
	var middle := (from + target) * 0.5
	_sweep_contact(sweep, (sweep.direction as Vector2).rotated(middle), rad_to_deg(absf(target - from)) + SWEEP_MARGIN_DEGREES)
	sweep.angle = target


func _sweep_contact(sweep: Dictionary, direction: Vector2, degrees: float) -> void:
	var contacts := fan_contacts(global_position, direction, float(sweep.reach), degrees, sweep.hits)
	if contacts.is_empty():
		return
	var child := bool(sweep.child)
	var event: DamageEvent = sweep.event
	AudioManager.begin_combat_audio()
	weapon.reset_hit_sfx_state()
	for enemy in contacts:
		sweep.hits[enemy.get_instance_id()] = true
		deal_hit(enemy, event, direction, child)
		if not child and not split_used:
			split_used = true
			_spawn_split(event)
	AudioManager.end_combat_audio()


func _spawn_split(event: DamageEvent) -> void:
	for profile in weapon.get_split_profiles():
		for i in int(profile.child_count):
			var angle := lerpf(-float(profile.spread_angle), float(profile.spread_angle), float(i + 1) / float(int(profile.child_count) + 1))
			var side := heading.rotated(deg_to_rad(angle))
			var branch := _make_sweep(side, fan_arc() * BRANCH_ARC_SCALE, weapon.get_attack_range() * BRANCH_REACH_SCALE,
				float(profile.damage_multiplier), true, 0.0, BRANCH_LIFE, int(profile.enchantment_start), event.proc_budget)
			branch.age = 0.0
			branches.append(branch)


func pose_index() -> int:
	if not attacking:
		return 0
	var t: float
	if age < hit_time:
		# Coil: the authored unroll runs up to the last airborne pose.
		t = age / maxf(hit_time, 0.001) * 0.88
	elif age < hit_time + sweep_duration:
		# Scrape: the whip stays extended while it travels the fan.
		t = lerpf(0.90, 1.02, (age - hit_time) / maxf(sweep_duration, 0.001))
	else:
		t = 1.04 + clampf((age - hit_time - sweep_duration) / SWEEP_RECOVER, 0.0, 1.0) * (1.48 - 1.04)
	for i in FRAME_ENDS.size():
		if t < float(FRAME_ENDS[i]) - 0.00001:
			return i
	return 0


func _draw() -> void:
	if cancelled:
		return
	for sweep in sweeps:
		if attacking:
			_draw_sweep(sweep, pose_index(), 1.0)
	for branch in branches:
		_draw_sweep(branch, 13, 1.0 - float(branch.age) / BRANCH_LIFE)


func _draw_sweep(sweep: Dictionary, frame: int, fade: float) -> void:
	var direction: Vector2 = sweep.direction
	var reach := float(sweep.reach)
	var half := deg_to_rad(float(sweep.arc)) * 0.5
	var travel := float(sweep.travel)
	var current := float(sweep.angle)
	var pose := AttackFootprint.ground_transform(direction)
	# Stepped smear behind the limb; it never fills the whole fan.
	for index in TRAIL_COLORS.size():
		var width: float = deg_to_rad(TRAIL_WIDTH_DEGREES) * float([1.0, 0.6, 0.28][index])
		var radius: float = reach * float([1.0, 0.96, 0.92][index])
		var color: Color = TRAIL_COLORS[index]
		color.a = fade * float(TRAIL_ALPHA[index])
		var from := clampf(current - width * travel, -half, half)
		var to := clampf(current, -half, half)
		if absf(to - from) > 0.0005:
			draw_colored_polygon(_sector(pose, radius, from, to), color)
	# A few spores peel off the leading edge.
	var ember: Color = TRAIL_COLORS[2]
	ember.a = fade * 0.9
	for i in 3:
		var along := 0.45 + 0.22 * float(i)
		var offset := deg_to_rad(3.0 + 4.0 * float(i)) * travel
		var point := AttackFootprint.project(AttackFootprint.ground_direction(direction.rotated(current - offset)) * reach * along)
		draw_rect(Rect2(point.round(), Vector2(2, 2)), ember)
	var limb := direction.rotated(current)
	var dimensions := Vector2(reach / 140.0, weapon.get_hit_radius() / 20.0)
	# One faint afterimage just behind the limb sells the curl through the arc.
	var echo := direction.rotated(clampf(current - deg_to_rad(12.0) * travel, -half, half))
	if absf(echo.angle() - limb.angle()) > 0.0005:
		draw_atlas(BODY, 128, frame, Vector2(14, 103), echo * 20 + Vector2(0, 5), echo.angle(), dimensions, fade * 0.38)
	draw_atlas(BODY, 128, frame, Vector2(14, 103), limb * 20 + Vector2(0, 5), limb.angle(), dimensions, fade)


func _sector(pose: Transform2D, radius: float, a0: float, a1: float) -> PackedVector2Array:
	var points := PackedVector2Array([Vector2.ZERO])
	var steps := maxi(4, int(absf(a1 - a0) / deg_to_rad(5.0)))
	for i in steps + 1:
		var angle := lerpf(a0, a1, float(i) / float(steps))
		# Stepped, deterministic rim instead of a smooth arc.
		var jag := 1.0 + 0.05 * sin(float(i) * 2.3 + a0 * 7.0)
		points.append(pose * (Vector2.from_angle(angle) * radius * jag))
	return points
