extends Node2D

const VISUAL = preload("res://scripts/effects/wood_arrow_visual.gd")
const HIT_RADIUS := 17.0
const TERRAIN_MASK := 4
const ENEMY_MASK := 2

var active := true
var random: RandomNumberGenerator
var damage_event: DamageEvent
var _plan: RefCounted
var _base_damage: float
var _direction: Vector2
var _range: float
var _link_radius: float
var _remaining: float
var _speed: float
var _visual: Node2D
var _query := PhysicsShapeQueryParameters2D.new()
var _body := CircleShape2D.new()
var _broad := RectangleShape2D.new()


func launch(origin: Vector2, direction: Vector2, distance: float, speed: float,
		event: DamageEvent, base_damage: float, plan: RefCounted, cast_random: RandomNumberGenerator,
		link_radius: float = 0.0) -> void:
	global_position = origin
	_direction = direction
	_range = distance
	_link_radius = link_radius if link_radius > 0.0 else distance
	_remaining = distance
	_speed = speed
	damage_event = event
	_base_damage = base_damage
	_plan = plan
	random = cast_random
	_body.radius = HIT_RADIUS
	CombatRenderWorld.set_world_layer(self, CombatRenderWorld.ATTACK_Z)
	_visual = VISUAL.new()
	if _plan != null and _plan.has_lightning():
		_visual.set_element("electric")
	_visual.rotation = direction.angle()
	add_child(_visual)
	_visual.advance(0.0)


func _physics_process(delta: float) -> void:
	if not active or bool(GameGlobal.get_runtime_flag("battle_runtime_paused", false)):
		return
	if not is_instance_valid(damage_event.source_player) or not damage_event.source_player.is_alive():
		cancel()
		return
	var start := global_position
	var step := minf(_speed * delta, _remaining)
	var space := get_world_2d().direct_space_state
	_query.shape = _body
	_query.transform = Transform2D(0.0, start)
	_query.motion = Vector2.ZERO
	_query.collision_mask = TERRAIN_MASK
	if not space.intersect_shape(_query, 1).is_empty():
		cancel()
		return
	_query.motion = _direction * step
	var safe_fraction := space.cast_motion(_query)[0]
	var travel := step * safe_fraction
	var motion := _direction * travel
	_broad.size = Vector2(travel + HIT_RADIUS * 2.0, HIT_RADIUS * 2.0)
	_query.shape = _broad
	_query.transform = Transform2D(_direction.angle(), start + motion * 0.5)
	_query.motion = Vector2.ZERO
	_query.collision_mask = ENEMY_MASK
	var target: EnemyController
	var first := INF
	for contact in space.intersect_shape(_query, maxi(32, EnemyRegistry.get_registered_enemies().size())):
		var candidate := contact.collider as EnemyController
		if candidate == null or not candidate.is_alive():
			continue
		var fraction := AttackFootprint.body_entry_fraction(_body, Transform2D(0.0, start), motion, candidate)
		if fraction < first:
			target = candidate
			first = fraction
	if target != null:
		damage_event.hit_position = start + motion * first
		target.take_attack_damage(damage_event.damage, damage_event, damage_event.is_critical, _direction)
		if _plan != null:
			_plan.on_hit(get_parent(), damage_event, target, _link_radius, _base_damage, random)
		cancel()
		return
	if safe_fraction < 1.0:
		cancel()
		return
	global_position += motion
	_visual.sample_trail(start, global_position)
	_visual.advance(delta)
	_remaining -= step
	if _remaining <= 0.0:
		if _plan != null:
			_plan.on_expire(get_parent(), damage_event, global_position, _link_radius, _base_damage, random)
		cancel()


func cancel() -> void:
	active = false
	hide()
	queue_free()
