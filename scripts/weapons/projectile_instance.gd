extends Area2D
class_name ProjectileInstance

signal plasma_target_hit(target: EnemyController, damage: int)

const DEFAULT_HIT_RADIUS: float = 6.0
const ENEMY_COLLISION_LAYER: int = 2
const TERRAIN_COLLISION_LAYER: int = 4
const TRAIL_INTERVAL_SECONDS: float = 0.035
const ENABLE_ENEMY_HIT_GREEN_PARTICLES: bool = false
const PLASMA_ENCHANTMENT_DAMAGE_SCALE: float = 0.2
## How many times one ball may run the enchantment suffix per touched target.
## Plasma is defined by short, repeated hits, so all five ticks cast the suffix
## again -- the original behaviour. The cap stays a constant because it is the one
## knob that removes most of the enchantment fan-out if a fight must be cheaper.
const PLASMA_ENCHANT_CASTS_PER_TARGET: int = 5
const PARTICLE_WORLD_SCRIPT = preload("res://scripts/effects/particle_world.gd")
const HIT_PARTICLE_BURST_SCRIPT = preload("res://scripts/effects/hit_particle_burst.gd")
const DESTRUCTIBLE_TEST_AREA_SCRIPT = preload("res://scripts/terrain/destructible_test_area.gd")
const EFFECT_PARAMETER_RESOLVER_SCRIPT = preload("res://scripts/effects/effect_parameter_resolver.gd")
const COMBAT_EFFECT_WORLD_SCRIPT = preload("res://scripts/effects/combat_effect_world.gd")
const PLASMA_VISUAL_SCRIPT = preload("res://scripts/effects/plasma_ball_visual.gd")
const DIAGNOSTICS = preload("res://scripts/battle/combat_diagnostics.gd")
const ELEMENT_PALETTES = preload("res://scripts/effects/weapon_element_palettes.gd")

static var skip_empty_plasma_impacts := OS.get_cmdline_user_args().has("--skip-empty-plasma-impacts")

var projectile_id: String = ""
var weapon: WeaponInstance = null
var damage_event: DamageEvent = null
var program_plan: ProgramPlan
var direction: Vector2 = Vector2.RIGHT
var speed: float = 0.0
var remaining_distance: float = 0.0
var remaining_target_hits: int = 1
var _spawn_projectile_callback: Callable = Callable()
var _split_depth: int = 0
var _has_split: bool = false
var hit_targets: Dictionary = {}
var active: bool = false
var cancelled: bool:
	get: return not active
var _trail_emitter: Node2D = null
var _plasma_tick_timer: float = 0.0
var _plasma_tick_count: int = 0
var _plasma_contact_hold_left: float = 0.0
var _plasma_enchant_casts: Dictionary = {}
var _plasma_visual: Node2D = null
var _wood_arrow_visual: Node2D = null
var _sorted_visual: Node2D = null
var _hit_shape: CircleShape2D = null
var _deferred_contacts: Dictionary = {}
var _flight_query := PhysicsShapeQueryParameters2D.new()
var _flight_broad := RectangleShape2D.new()
var _plasma_query := PhysicsShapeQueryParameters2D.new()


func initialize(
	source_weapon: WeaponInstance,
	source_damage_event: DamageEvent,
	source_projectile_id: String,
	start_position: Vector2,
	flight_direction: Vector2,
	max_distance: float,
	texture: Texture2D,
	visual_scale: float,
	spawn_projectile_callback: Callable = Callable(),
	ignored_target_ids: Dictionary = {},
	split_depth: int = 0,
	trace: Callable = Callable()
) -> bool:
	if source_weapon == null or source_damage_event == null:
		return false
	var started := Time.get_ticks_usec() if trace.is_valid() else 0
	CombatRenderWorld.set_world_layer(self, CombatRenderWorld.ATTACK_Z)
	weapon = source_weapon
	damage_event = source_damage_event.duplicate_event()
	if program_plan == null:
		if split_depth == 0 and not source_weapon.is_bounce_attack: damage_event.proc_budget = {}
		if split_depth > 0 and damage_event.split_child: damage_event.mark_projectile_split()
	projectile_id = source_projectile_id.strip_edges()
	global_position = start_position
	direction = flight_direction.normalized() if not flight_direction.is_zero_approx() else Vector2.RIGHT
	speed = maxf(weapon.get_projectile_speed(), 1.0)
	var program_size := 1.0
	if program_plan != null:
		speed += program_plan.speed_bonus
		program_size = pow(ProgramPlan.SPLIT_SCALE, split_depth)
	remaining_distance = maxf(max_distance, 1.0)
	remaining_target_hits = _get_target_hit_limit()
	hit_targets = ignored_target_ids.duplicate()
	_spawn_projectile_callback = spawn_projectile_callback
	_split_depth = maxi(split_depth, 0)
	_has_split = false
	active = true
	add_to_group("weapon_runtime_effects")
	_plasma_tick_timer = 0.0
	_plasma_tick_count = 0
	_plasma_contact_hold_left = 0.0
	_plasma_enchant_casts.clear()

	collision_layer = 0
	collision_mask = ENEMY_COLLISION_LAYER | TERRAIN_COLLISION_LAYER
	# Split projectiles can be initialized from body_entered while physics queries
	# are flushing; defer all Area2D state changes until that flush is complete.
	set_deferred("monitoring", true)
	set_deferred("monitorable", false)

	var shape := CircleShape2D.new()
	shape.radius = weapon.get_hit_radius() if _is_plasma_projectile() else maxf(weapon.get_hit_radius(), DEFAULT_HIT_RADIUS)
	shape.radius *= program_size
	_hit_shape = shape
	var collision_shape := CollisionShape2D.new()
	collision_shape.shape = shape
	collision_shape.disabled = true
	add_child(collision_shape)
	collision_shape.set_deferred("disabled", false)
	if started > 0:
		trace.call("projectile_collision_setup", started, weapon.weapon_id)
		started = Time.get_ticks_usec()

	if _is_plasma_projectile():
		_sorted_visual = preload("res://scripts/effects/combat_sorted_visual.gd").attach(self, trace, weapon.weapon_id)
		var visual_started := Time.get_ticks_usec() if started > 0 else 0
		_plasma_visual = PLASMA_VISUAL_SCRIPT.new()
		_sorted_visual.add_child(_plasma_visual)
		if visual_started > 0:
			trace.call("plasma_visual_attach", visual_started, weapon.weapon_id)
			visual_started = Time.get_ticks_usec()
		_plasma_visual.initialize(weapon, projectile_id, trace)
		if visual_started > 0:
			trace.call("plasma_visual_initialize", visual_started, weapon.weapon_id)
	elif weapon.weapon_id == "weapon_void_blade":
		_wood_arrow_visual = preload("res://scripts/effects/wood_arrow_visual.gd").new()
		var element := program_plan.main_element if program_plan != null else ELEMENT_PALETTES.first_element(weapon.get_attached_item_instances())
		if not element.is_empty():
			_wood_arrow_visual.set_element(element)
			if program_plan != null and not damage_event.tags.has(element):
				damage_event.tags.append(element)
		_wood_arrow_visual.rotation = direction.angle()
		_wood_arrow_visual.scale = Vector2.ONE * visual_scale * weapon.get_projectile_visual_scale() * program_size
		add_child(_wood_arrow_visual)
		_wood_arrow_visual.advance(0.0)
	elif texture != null:
		var sprite := Sprite2D.new()
		sprite.texture = texture
		sprite.centered = true
		sprite.scale = Vector2.ONE * visual_scale * weapon.get_projectile_visual_scale()
		sprite.rotation = direction.angle()
		add_child(sprite)
	if started > 0:
		trace.call("projectile_visual", started, weapon.weapon_id)
		started = Time.get_ticks_usec()

	if _split_depth == 0 and not _is_plasma_projectile() and _wood_arrow_visual == null:
		var trail_context := EFFECT_PARAMETER_RESOLVER_SCRIPT.build_weapon_context(weapon, "projectile_trail")
		_trail_emitter = PARTICLE_WORLD_SCRIPT.create_emitter(self, "projectile_trail", trail_context, {
			"motion_type": "attached",
			"particle_rate": 1.0 / TRAIL_INTERVAL_SECONDS,
			"direction": -direction,
		})

	body_entered.connect(_on_body_entered)
	if started > 0:
		trace.call("projectile_finalize", started, weapon.weapon_id)
	return true


func _physics_process(delta: float) -> void:
	var profiled := FrameProfiler.begin()
	_physics_process_body(delta)
	FrameProfiler.finish(&"proj_projectile", profiled)


func _physics_process_body(delta: float) -> void:
	if not active:
		return
	if is_instance_valid(weapon.owner_player) and not weapon.owner_player.alive:
		cancel()
		return
	if bool(GameGlobal.get_runtime_flag("battle_runtime_paused", false)):
		return
	if _wood_arrow_visual != null:
		_wood_arrow_visual.rotation = direction.angle()
		_wood_arrow_visual.advance(delta)
	var pending := _deferred_contacts.keys()
	_deferred_contacts.clear()
	for id in pending:
		var body := instance_from_id(id) as Node
		if is_instance_valid(body):
			_on_body_entered(body)
	if not active:
		return
	if _is_plasma_projectile():
		if _plasma_visual != null:
			_sorted_visual.sync()
			_plasma_visual.advance(delta)
		_process_plasma_contact(delta)
		if not active:
			return
	var step := minf(speed * delta, maxf(remaining_distance, 0.0))
	# Sweeping also advances the body and resolves ordered contacts. Never gate
	# it on visual quality: at 30 Hz, skipping every other tick makes flight 15 Hz.
	var flight_start := global_position
	_sweep_flight(step)
	if not active: return
	if _wood_arrow_visual != null:
		_wood_arrow_visual.sample_trail(flight_start, global_position)
	if remaining_distance <= 0.0:
		_destroy()


func _sweep_flight(step: float) -> void:
	var start := global_position
	ProjectileGuard.intercept_segment(self, weapon, start, start + direction * step, _hit_shape.radius)
	var space := get_world_2d().direct_space_state
	var query := _flight_query
	query.shape = _hit_shape
	query.transform = Transform2D(0, start)
	query.motion = Vector2.ZERO
	query.collision_mask = TERRAIN_COLLISION_LAYER
	var terrain := space.intersect_shape(query, 1)
	var wall_distance := step
	var wall: Object = terrain[0].collider if not terrain.is_empty() else null
	if wall != null:
		wall_distance = 0.0
	else:
		query.motion = direction * step
		var fractions := space.cast_motion(query)
		if fractions[0] < 1.0:
			wall_distance = step * fractions[0]
			var rest := space.get_rest_info(query)
			if not rest.is_empty(): wall = instance_from_id(int(rest.collider_id))
	var broad := _flight_broad
	broad.size = Vector2(wall_distance + _hit_shape.radius * 2, _hit_shape.radius * 2)
	query.shape = broad
	query.transform = Transform2D(direction.angle(), start + direction * wall_distance * 0.5)
	query.motion = Vector2.ZERO
	query.collision_mask = ENEMY_COLLISION_LAYER
	var contacts: Array[Dictionary] = []
	for result in space.intersect_shape(query, maxi(32, EnemyRegistry.get_registered_enemies().size())):
		var enemy := result.collider as EnemyController
		if enemy == null or (not _is_plasma_projectile() and hit_targets.has(enemy.get_instance_id())): continue
		var fraction := AttackFootprint.body_entry_fraction(_hit_shape, Transform2D(0, start), direction * wall_distance, enemy)
		if not is_inf(fraction): contacts.append({"enemy": enemy, "distance": fraction * wall_distance})
	contacts.sort_custom(func(a: Dictionary, b: Dictionary): return a.distance < b.distance)
	for contact in contacts:
		var enemy: EnemyController = contact.enemy
		if not is_instance_valid(enemy) or not enemy.is_alive(): continue
		if _is_plasma_projectile():
			if float(contact.distance) <= 0.001: continue # Already ticked at this frame's start.
			# Stop at first surface contact so a long step cannot leap over a body.
			var travel := minf(wall_distance, float(contact.distance) + 0.05)
			global_position = start + direction * travel
			remaining_distance -= travel
			_process_plasma_contact(0.0)
			return
		global_position = start + direction * float(contact.distance)
		_on_body_entered(enemy)
		if not active: return
	global_position = start + direction * wall_distance
	remaining_distance -= wall_distance
	if wall != null or wall_distance < step:
		if is_instance_valid(wall): _on_body_entered(wall)
		if active: _destroy()

func _on_body_entered(body: Node) -> void:
	if not active:
		return
	if bool(GameGlobal.get_runtime_flag("battle_runtime_paused", false)):
		_deferred_contacts[body.get_instance_id()] = true
		return
	if _is_plasma_projectile() and body is EnemyController:
		return
	if body.get_script() == DESTRUCTIBLE_TEST_AREA_SCRIPT:
		damage_event.hit_position = global_position
		if bool(body.call("destroy_point", global_position)):
			_spawn_terrain_sparks(global_position, direction)
		if program_plan == null:
			COMBAT_EFFECT_WORLD_SCRIPT.trigger_weapon_impact(get_parent(), weapon, damage_event, global_position, direction, body)
		_destroy()
		return
	var enemy := body as EnemyController
	if enemy == null or not enemy.is_alive():
		if body is PhysicsBody2D and (body.collision_layer & TERRAIN_COLLISION_LAYER) != 0:
			_spawn_terrain_sparks(global_position, direction)
			_destroy()
		return
	var target_key := enemy.get_instance_id()
	if hit_targets.has(target_key):
		return
	hit_targets[target_key] = true
	var enemy_hit_position := enemy.global_position
	damage_event.hit_position = enemy_hit_position
	var split_root := weapon != null and weapon.has_effect("split") and _split_depth == 0 and not _has_split
	if split_root:
		_has_split = true
	AudioManager.begin_combat_audio()
	if program_plan != null:
		program_plan.resolve_hit(self, enemy)
	else:
		COMBAT_EFFECT_WORLD_SCRIPT.trigger_weapon_impact(get_parent(), weapon, damage_event, enemy_hit_position, direction, enemy, split_root)
		if split_root:
			_spawn_split_projectiles(enemy_hit_position)
		enemy.take_attack_damage(damage_event.damage, damage_event, damage_event.is_critical, direction)
	if weapon != null:
		if ENABLE_ENEMY_HIT_GREEN_PARTICLES and weapon.register_hit_feedback_frame(true):
			_spawn_hit_sparks(enemy_hit_position, direction)
		weapon.play_projectile_hit_sfx(projectile_id)
	AudioManager.end_combat_audio()
	remaining_target_hits -= 1
	if remaining_target_hits <= 0:
		_destroy()


func spawn_program_children(child_plan: ProgramPlan) -> void:
	if not _spawn_projectile_callback.is_valid():
		return
	var child_distance := weapon.get_attack_range() * pow(ProgramPlan.SPLIT_SCALE, _split_depth + 1)
	var half_angle := deg_to_rad(maxf(0.0, ProgramPlan.SPLIT_HALF_ANGLE - child_plan.spread_reduction * 0.5))
	for side in [-1.0, 1.0]:
		var child_direction := direction.rotated(side * half_angle)
		var child_event := damage_event.duplicate_event()
		child_event.damage = maxi(1, roundi(damage_event.damage * ProgramPlan.SPLIT_SCALE))
		child_event.original_damage = maxi(1, roundi(damage_event.original_damage * ProgramPlan.SPLIT_SCALE))
		child_event.element_damage_bonus = roundi(damage_event.element_damage_bonus * ProgramPlan.SPLIT_SCALE)
		child_event.split_child = true
		_spawn_projectile_callback.call_deferred(weapon, child_event, child_direction, child_distance,
			global_position, hit_targets.duplicate(), _split_depth + 1, child_plan)


func _is_plasma_projectile() -> bool:
	return weapon != null and str(weapon.weapon_data.get("projectile_behavior", "")) == "plasma"


func _should_cast_enchantment(enemy: EnemyController) -> bool:
	var id := enemy.get_instance_id()
	var casts := int(_plasma_enchant_casts.get(id, 0))
	if casts >= PLASMA_ENCHANT_CASTS_PER_TARGET:
		return false
	_plasma_enchant_casts[id] = casts + 1
	return true


func _process_plasma_contact(delta: float) -> void:
	var flight_speed := maxf(weapon.get_projectile_speed(), 1.0)
	var contact_speed := clampf(float(weapon.weapon_data.get("plasma_contact_speed", 20.0)), 1.0, flight_speed)
	_plasma_tick_timer -= delta
	_plasma_contact_hold_left = maxf(_plasma_contact_hold_left - delta, 0.0)
	# Query only when the answer can change anything: a damage tick is due, or the
	# contact hold ran out. While both are pending the ball is still holding on a
	# surface, so the per-frame shape query is redundant. Damage timing is driven
	# by the same tick timer as before, so payout stays identical.
	if _plasma_tick_timer > 0.0 and _plasma_contact_hold_left > 0.0:
		speed = contact_speed
		return
	var query_started := Time.get_ticks_usec() if DIAGNOSTICS.plasma_contact_profile_enabled else 0
	var enemies := _query_plasma_enemies()
	if query_started > 0:
		DIAGNOSTICS.record_plasma_query(Time.get_ticks_usec() - query_started)
	if enemies.is_empty():
		# Keep the impact readable even when the first tick kills its target.
		# Only movement lingers; damage still requires actual surface contact.
		var recovery_delta := maxf(delta - _plasma_contact_hold_left, 0.0)
		var recovery_seconds := maxf(float(weapon.weapon_data.get("plasma_speed_recovery_ms", 120.0)) / 1000.0, 0.001)
		speed = move_toward(minf(speed, flight_speed), flight_speed, (flight_speed - contact_speed) / recovery_seconds * recovery_delta)
		_plasma_tick_timer = 0.0
		_plasma_contact_hold_left = 0.0
		return
	speed = contact_speed
	_plasma_contact_hold_left = maxf(float(weapon.weapon_data.get("plasma_contact_hold_ms", 160.0)) / 1000.0, 0.0)
	if _plasma_tick_timer <= 0.0:
		_process_plasma_tick(enemies)


func _query_plasma_enemies() -> Array[EnemyController]:
	var enemies: Array[EnemyController] = []
	if _hit_shape == null:
		_hit_shape = CircleShape2D.new()
	# Reassigning an unchanged Shape2D radius invalidates the engine's active
	# physics shape on every contact scan. Retain exact live changes only.
	var radius := weapon.get_hit_radius()
	if _hit_shape.radius != radius:
		_hit_shape.radius = radius
	var query := _plasma_query
	query.shape = _hit_shape
	query.transform = Transform2D(0.0, global_position)
	query.collision_mask = ENEMY_COLLISION_LAYER
	query.collide_with_bodies = true
	var results := get_world_2d().direct_space_state.intersect_shape(query, maxi(32, EnemyRegistry.get_registered_enemies().size()))
	var found_ids: Dictionary = {}
	for result in results:
		var enemy := result.get("collider") as EnemyController
		if enemy == null or not enemy.is_alive() or found_ids.has(enemy.get_instance_id()):
			continue
		found_ids[enemy.get_instance_id()] = true
		enemies.append(enemy)
	return enemies


func _process_plasma_tick(enemies: Array[EnemyController]) -> void:
	if _plasma_tick_count >= 5:
		_destroy()
		return
	var contacted := false
	var empty_impacts := 0
	var skipped_impacts := 0
	var batch_started := Time.get_ticks_usec() if DIAGNOSTICS.plasma_contact_profile_enabled else 0
	var copy_usec := 0
	var direct_usec := 0
	var hits := 0
	AudioManager.begin_combat_audio()
	for enemy in enemies:
		if enemy == null or not enemy.is_alive():
			continue
		var phase_started := Time.get_ticks_usec() if batch_started > 0 else 0
		var tick_event := damage_event.duplicate_event()
		tick_event.hit_position = enemy.global_position
		if batch_started > 0:
			copy_usec += Time.get_ticks_usec() - phase_started
		# Each plasma ball can cast its enchantments up to five times per target,
		# as set by PLASMA_ENCHANT_CASTS_PER_TARGET. Split children track their own
		# per-target counts, and each cast uses the shared 20% damage scale below.
		if _should_cast_enchantment(enemy):
			if skip_empty_plasma_impacts and empty_impacts > 0:
				skipped_impacts += 1
			else:
				var effect_event := tick_event.duplicate_event()
				effect_event.damage = maxi(1, int(roundi(float(effect_event.damage) * PLASMA_ENCHANTMENT_DAMAGE_SCALE)))
				# Elemental effects and reactions use original damage plus the elemental
				# bonus, not damage. Keep their shared scale through delayed event copies.
				effect_event.elemental_damage_scale *= PLASMA_ENCHANTMENT_DAMAGE_SCALE
				if not COMBAT_EFFECT_WORLD_SCRIPT.trigger_weapon_impact(get_parent(), weapon, effect_event, enemy.global_position, direction, enemy):
					empty_impacts += 1
		if _split_depth == 0 and not _has_split and weapon.has_effect("split"):
			_has_split = true
			_spawn_split_projectiles(enemy.global_position)
		if batch_started > 0:
			phase_started = Time.get_ticks_usec()
		enemy.take_attack_damage(tick_event.damage, tick_event, tick_event.is_critical, direction)
		plasma_target_hit.emit(enemy, tick_event.damage)
		if batch_started > 0:
			direct_usec += Time.get_ticks_usec() - phase_started
			hits += 1
		contacted = true
	if DIAGNOSTICS.enabled and empty_impacts + skipped_impacts > 0:
		DIAGNOSTICS.count(&"plasma_empty_impacts", empty_impacts + skipped_impacts)
		if skipped_impacts > 0:
			DIAGNOSTICS.count(&"plasma_empty_impacts_skipped", skipped_impacts)
	if contacted:
		# One cue for the contact batch, never one per victim in the area.
		AudioManager.play_weapon_hit_sfx(weapon.weapon_id)
	AudioManager.end_combat_audio()
	_plasma_tick_count += 1
	_plasma_tick_timer = maxf(float(weapon.weapon_data.get("plasma_tick_interval", 0.1)), 0.01)
	if _plasma_tick_count >= 5:
		_destroy()
	if batch_started > 0:
		DIAGNOSTICS.record_plasma_batch(Time.get_ticks_usec() - batch_started, copy_usec, direct_usec, hits)


func _get_target_hit_limit() -> int:
	if weapon == null or not weapon.has_effect("pierce"):
		return 1
	var extra_hits := 0
	for pierce_instance in weapon.get_effect_instances("pierce"):
		var item_instance_id := str(pierce_instance.get("item_instance_id", ""))
		var context := EFFECT_PARAMETER_RESOLVER_SCRIPT.build_weapon_context(weapon, "pierce", {
			"extra_target_hits": 0.0,
		}, item_instance_id)
		extra_hits += clampi(int(roundi(context.get_resolved_parameter("extra_target_hits", 0.0))), 0, 32)
	return maxi(1, 1 + mini(extra_hits, 32))


func _spawn_split_projectiles(hit_position: Vector2) -> void:
	if not _spawn_projectile_callback.is_valid() or weapon == null:
		return
	for split_instance in weapon.get_effect_instances("split"):
		_spawn_split_projectiles_for_item(hit_position, str(split_instance.get("item_instance_id", "")))


func _spawn_split_projectiles_for_item(hit_position: Vector2, attachment_item_id: String) -> void:
	var context := EFFECT_PARAMETER_RESOLVER_SCRIPT.build_weapon_context(weapon, "split", {
		"child_count": 2.0,
		"spread_angle": 36.0,
		"damage_multiplier": 0.45,
	}, attachment_item_id)
	var child_count := clampi(int(roundi(context.get_resolved_parameter("child_count", 2.0))), 1, 8)
	var spread_angle := maxf(context.get_resolved_parameter("spread_angle", 36.0), 0.0)
	var child_damage_multiplier := maxf(context.get_resolved_parameter("damage_multiplier", 0.45), 0.0)
	var inherited_targets := hit_targets.duplicate()
	var reserved_targets := inherited_targets.duplicate()
	var child_directions: Array[Vector2] = []
	var child_targets: Array[EnemyController] = []
	for child_index in range(child_count):
		var target := _find_split_target(hit_position, reserved_targets)
		var child_direction := direction
		if target != null:
			child_direction = hit_position.direction_to(weapon.get_auto_target_position(target))
			reserved_targets[target.get_instance_id()] = true
		elif child_count > 1:
			var normalized_index := float(child_index) / float(child_count - 1)
			child_direction = direction.rotated(deg_to_rad(lerpf(-spread_angle * 0.5, spread_angle * 0.5, normalized_index)))
		child_directions.append(child_direction)
		child_targets.append(target)

	for child_index in range(child_count):
		var child_ignored_targets := inherited_targets.duplicate()
		var assigned_target: EnemyController = child_targets[child_index]
		for reserved_target_id in reserved_targets.keys():
			if assigned_target == null or int(reserved_target_id) != assigned_target.get_instance_id():
				child_ignored_targets[reserved_target_id] = true
		var launch_position := hit_position + child_directions[child_index] * maxf(weapon.get_hit_radius(), DEFAULT_HIT_RADIUS)
		var child_damage_event := damage_event.duplicate_event()
		child_damage_event.enchantment_start = weapon.get_split_continuation(attachment_item_id)
		child_damage_event.split_child = true
		child_damage_event.damage = maxi(1, int(roundi(float(child_damage_event.damage) * child_damage_multiplier)))
		child_damage_event.elemental_damage_scale *= child_damage_multiplier
		# body_entered can run while Godot is flushing physics queries. Defer the
		# whole child creation so Area2D and CollisionShape2D state changes happen
		# after the physics query completes.
		_spawn_projectile_callback.call_deferred(
			weapon,
			child_damage_event,
			child_directions[child_index],
			maxf(weapon.get_attack_range(), remaining_distance),
			launch_position,
			child_ignored_targets,
			_split_depth + 1
		)


func _find_split_target(origin: Vector2, excluded_targets: Dictionary) -> EnemyController:
	var nearest: EnemyController = null
	var nearest_distance := INF
	for node in EnemyRegistry.get_registered_enemies():
		var enemy := node as EnemyController
		if enemy == null or not enemy.is_alive() or excluded_targets.has(enemy.get_instance_id()):
			continue
		var distance := origin.distance_squared_to(enemy.global_position)
		if distance < nearest_distance:
			nearest_distance = distance
			nearest = enemy
	return nearest


func _spawn_hit_sparks(hit_position: Vector2, burst_direction: Vector2 = Vector2.ZERO) -> void:
	HIT_PARTICLE_BURST_SCRIPT.spawn(get_parent(), hit_position, burst_direction)


func _spawn_terrain_sparks(hit_position: Vector2, burst_direction: Vector2 = Vector2.ZERO) -> void:
	PARTICLE_WORLD_SCRIPT.emit_profile(get_parent(), "impact_terrain", hit_position, burst_direction)


func cancel() -> void:
	_destroy()


func _destroy() -> void:
	if not active:
		return
	active = false
	_deferred_contacts.clear()
	hide()
	queue_free()
