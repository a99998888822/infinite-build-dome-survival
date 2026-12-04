extends Node2D
class_name CoinProjectile

signal target_hit(target_id: int, damage: int, child: bool)

const COIN = preload("res://assets/sprites/weapons/rentier_coin_spin.png")
const EFFECTS = preload("res://scripts/effects/combat_effect_world.gd")
const HIT = preload("res://scripts/weapons/ritual_coin_hit.gd")

var weapon: WeaponInstance
var damage_event: DamageEvent
var direction := Vector2.RIGHT
var speed := 380.0
var remaining_distance := 280.0
var distance_travelled := 0.0
var age := 0.0
var remaining_hits := 1
var split_generation := 0
var has_split := false
var cancelled := false
# Every coin and descendant of a volley shares this ledger, by reference.
var volley_hits: Dictionary = {}
var _sweep_shape := CircleShape2D.new()


func initialize(source: WeaponInstance, event: DamageEvent, origin: Vector2, heading: Vector2,
		shared_hits: Dictionary, generation: int = 0) -> void:
	weapon = source
	damage_event = event
	if generation > 0 and damage_event.split_child: damage_event.mark_projectile_split()
	global_position = origin
	direction = heading.normalized()
	speed = maxf(1.0, weapon.get_projectile_speed())
	remaining_distance = weapon.get_attack_range()
	remaining_hits = weapon.get_pierce_hit_limit()
	volley_hits = shared_hits
	split_generation = generation
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	CombatRenderWorld.set_world_layer(self, CombatRenderWorld.ATTACK_Z)
	add_to_group("coin_projectiles")
	add_to_group("weapon_runtime_effects")


func _physics_process(delta: float) -> void:
	var profiled := FrameProfiler.begin()
	_physics_process_body(delta)
	FrameProfiler.finish(&"proj_coin", profiled)


func _physics_process_body(delta: float) -> void:
	if cancelled or bool(GameGlobal.get_runtime_flag("battle_runtime_paused", false)):
		return
	if not is_instance_valid(weapon.owner_player) or not weapon.owner_player.alive:
		cancel()
		return
	age += delta
	var start := global_position
	var step := minf(speed * delta, remaining_distance)
	var end := start + direction * step
	var radius := get_contact_radius()
	ProjectileGuard.intercept_segment(self, weapon, start, end, radius)
	_sweep_shape.radius = radius
	# Sweep terrain first, so a large frame cannot shoot through a wall or a target.
	var terrain: Dictionary = {}
	if step > 0.0:
		var query := PhysicsShapeQueryParameters2D.new()
		query.shape = _sweep_shape
		query.transform = Transform2D(0.0, start)
		query.collision_mask = 4
		var space := get_world_2d().direct_space_state
		if not space.intersect_shape(query, 1).is_empty():
			end = start
			terrain = {"position": end}
		else:
			query.motion = end - start
			var fractions := space.cast_motion(query)
			if fractions[0] < 1.0:
				end = start + query.motion * fractions[0]
				terrain = {"position": end}
	var contacts: Array[Dictionary] = []
	var length := start.distance_to(end)
	for enemy in _collision_candidates(start, end, radius):
		if not is_instance_valid(enemy) or not enemy.is_alive() or volley_hits.has(enemy.get_instance_id()):
			continue
		var entry := _body_contact_distance(enemy, start, length, radius)
		if is_inf(entry):
			continue
		contacts.append({"enemy": enemy, "distance": entry})
	contacts.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.distance < b.distance)
	for contact in contacts:
		var enemy: EnemyController = contact.enemy
		if not is_instance_valid(enemy) or not enemy.is_alive() or volley_hits.has(enemy.get_instance_id()):
			continue
		global_position = start + direction * float(contact.distance)
		_hit_enemy(enemy)
		if cancelled:
			return
	global_position = end
	distance_travelled += length
	remaining_distance -= length
	if not terrain.is_empty():
		_spawn_hit_visual(end)
		cancel()
	elif remaining_distance <= 0.001:
		cancel()
	queue_redraw()


func _collision_candidates(_start: Vector2, _end: Vector2, _radius: float) -> Array:
	return EnemyRegistry.get_registered_enemies()


func get_contact_radius() -> float:
	return maxf(1.0, weapon.get_hit_radius() * (0.75 if split_generation > 0 else 1.0))


func _body_contact_distance(enemy: EnemyController, start: Vector2, length: float, radius: float) -> float:
	var body := enemy.get_node_or_null("CollisionShape2D") as CollisionShape2D
	if body == null or body.disabled or body.shape == null:
		return INF
	var transform := body.global_transform
	var scale_x := transform.x.length()
	var scale_y := transform.y.length()
	if body.shape is CircleShape2D and is_equal_approx(scale_x, scale_y):
		# Minkowski sum: the coin touches the body's surface, not its root point.
		var combined_radius := radius + (body.shape as CircleShape2D).radius * scale_x
		var relative := body.global_position - start
		var along := relative.dot(direction)
		var lateral_squared := maxf(0.0, relative.length_squared() - along * along)
		if lateral_squared > combined_radius * combined_radius:
			return INF
		var half_chord := sqrt(maxf(0.0, combined_radius * combined_radius - lateral_squared))
		var entry := maxf(0.0, along - half_chord)
		return entry if along + half_chord >= 0.0 and entry <= length else INF
	# Retain actual shape geometry if a later enemy uses a capsule or rectangle.
	var coin_transform := Transform2D(0.0, start)
	if _sweep_shape.collide(coin_transform, body.shape, transform):
		return 0.0
	if not _sweep_shape.collide_with_motion(coin_transform, direction * length, body.shape, transform, Vector2.ZERO):
		return INF
	var low := 0.0
	var high := length
	for iteration in 12:
		var midpoint := (low + high) * 0.5
		if _sweep_shape.collide_with_motion(coin_transform, direction * midpoint, body.shape, transform, Vector2.ZERO):
			high = midpoint
		else:
			low = midpoint
	return high


func _hit_enemy(enemy: EnemyController) -> void:
	var target_id := enemy.get_instance_id()
	volley_hits[target_id] = true
	var where := enemy.global_position
	var event := damage_event.duplicate_event()
	event.hit_position = where
	EFFECTS.trigger_weapon_impact(get_parent(), weapon, event, where, direction, enemy)
	# Create branches after the prefix, before a lethal native hit removes its origin.
	if split_generation == 0 and not has_split:
		has_split = true
		_spawn_children(where)
	enemy.take_attack_damage(event.damage, event, event.is_critical, direction)
	_spawn_hit_visual(where)
	weapon.play_projectile_hit_sfx(str(get_instance_id()))
	target_hit.emit(target_id, event.damage, split_generation > 0)
	remaining_hits -= 1
	if remaining_hits <= 0:
		cancel()


func _spawn_children(origin: Vector2) -> void:
	var reserved := volley_hits.duplicate()
	for profile in weapon.get_split_profiles():
		var count := int(profile.child_count)
		for index in count:
			var nearest: EnemyController
			var nearest_distance := weapon.get_attack_range() * weapon.get_attack_range()
			for candidate in EnemyRegistry.get_registered_enemies():
				if not candidate.is_alive() or reserved.has(candidate.get_instance_id()):
					continue
				var distance := _target_distance_squared(candidate.global_position - origin)
				if distance < nearest_distance:
					nearest = candidate
					nearest_distance = distance
			var heading := _split_heading(deg_to_rad(lerpf(-float(profile.spread_angle) * 0.5, float(profile.spread_angle) * 0.5, float(index) / maxf(count - 1, 1))))
			if nearest != null:
				heading = origin.direction_to(weapon.get_auto_target_position(nearest))
				reserved[nearest.get_instance_id()] = true
			var event := damage_event.continue_after_split(profile)
			var multiplier := float(profile.damage_multiplier)
			event.damage = maxi(1, roundi(event.damage * multiplier))
			event.original_damage = maxi(1, roundi(event.original_damage * multiplier))
			event.element_damage_bonus = maxi(0, roundi(event.element_damage_bonus * multiplier))
			var child := _create_child()
			get_parent().add_child(child)
			child.initialize(weapon, event, origin, heading, volley_hits, split_generation + 1)


func _create_child() -> CoinProjectile:
	return CoinProjectile.new()


func _target_distance_squared(offset: Vector2) -> float:
	return offset.length_squared()


func _split_heading(radians: float) -> Vector2:
	return direction.rotated(radians)


func _spawn_hit_visual(point: Vector2) -> void:
	HIT.spawn(get_parent(), weapon, point, false)


func cancel() -> void:
	cancelled = true
	hide()
	set_physics_process(false)
	queue_free()


func _draw() -> void:
	preload("res://scripts/effects/aligned_atlas.gd").begin(self)
	if cancelled:
		return
	for index in 3:
		if distance_travelled < 10 + index * 5:
			continue
		var point := -direction * (10 + index * 5)
		draw_rect(Rect2(point.round(), Vector2(2,2)), Color(0.81, 0.64, 0.31, 0.48 - index * 0.12))
	var frame := int(age * 18.0) % 8
	var side := 12.0 if split_generation > 0 else 16.0
	side *= weapon.get_projectile_visual_scale()
	preload("res://scripts/effects/aligned_atlas.gd").draw(self,COIN,Rect2(Vector2.ONE*(-side*0.5),Vector2.ONE*side),Rect2(frame*16,0,16,16),Color.WHITE,Transform2D.IDENTITY,1.0)
