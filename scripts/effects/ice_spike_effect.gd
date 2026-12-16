extends Node2D
class_name IceSpikeEffect

const TARGETS = preload("res://scripts/battle/combat_target_query.gd")
const REACTIONS = preload("res://scripts/effects/element_reaction_resolver.gd")
const ANCHORS = preload("res://scripts/effects/enemy_visual_anchors.gd")
const PARAMETERS = preload("res://scripts/effects/effect_parameter_resolver.gd")
const FLIGHT = preload("res://assets/effects/ice_spike/flight.png")
const IMPACT = preload("res://assets/effects/ice_spike/impact.png")
const FRAME_COUNT := 6
const FLIGHT_CELL := Vector2(120, 40)
const IMPACT_CELL := Vector2(96, 69)
const FLIGHT_PIVOT := Vector2(113, 16)
const IMPACT_PIVOT := Vector2(39, 35)
const IMPACT_FRAME_ENDS := [0.05, 0.12, 0.205, 0.35, 0.54, 0.72]
const ART_SCALE := 0.7

var _target: EnemyController
var _event: DamageEvent
var _direction := Vector2.RIGHT
var _speed: float
var _distance_left: float
var _damage: int
var _age := 0.0
var _impact := false
var _program := false


static func spawn(parent: Node, source: EnemyController, point: Vector2, weapon: WeaponInstance,
		event: DamageEvent, item_id: String) -> void:
	var context := PARAMETERS.build_weapon_context(weapon, "ice_spike", {}, item_id)
	var radius: float = context.get_resolved_parameter("jump_radius", 170.0)
	var target := _nearest_target(source, point, radius)
	if target == null:
		return
	_spawn_flight(parent, source, target, event, event.get_elemental_damage(context.get_resolved_parameter("damage_multiplier", 0.8)),
		radius, context.get_resolved_parameter("projectile_speed", 650.0), false)


static func spawn_program(parent: Node, source: EnemyController, target: EnemyController,
		event: DamageEvent, damage: int, radius: float) -> void:
	_spawn_flight(parent, source, target, event, damage, radius, 650.0, true)


static func _spawn_flight(parent: Node, source: EnemyController, target: EnemyController,
		event: DamageEvent, damage: int, radius: float, speed: float, program: bool) -> void:
	var spike := IceSpikeEffect.new()
	spike._program = program
	spike._target = target
	spike._event = event.duplicate_event()
	spike._speed = speed
	spike._distance_left = radius
	spike._damage = damage
	spike.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	CombatRenderWorld.set_world_layer(spike, CombatRenderWorld.ATTACK_Z)
	parent.add_child(spike)
	spike.global_position = _aim_point(source)
	spike._direction = spike.global_position.direction_to(_aim_point(target))


static func _nearest_target(source: EnemyController, point: Vector2, radius: float) -> EnemyController:
	var registry := EnemyRegistry.get_registered_enemies()
	var best: EnemyController
	var best_distance := INF
	var origin := _aim_point(source)
	for index in TARGETS.radius_candidates(point, radius).indices:
		var candidate := registry[index] as EnemyController
		if not is_instance_valid(candidate) or candidate == source or not candidate.is_alive():
			continue
		var distance := point.distance_squared_to(candidate.global_position)
		if distance < best_distance and DirectedWeaponRuntime.clear_path(source, origin, _aim_point(candidate)):
			best = candidate
			best_distance = distance
	return best


static func _aim_point(enemy: EnemyController) -> Vector2:
	return enemy.to_global(ANCHORS.body_bounds(enemy).get_center())


func _physics_process(delta: float) -> void:
	if bool(GameGlobal.get_runtime_flag("battle_runtime_paused", false)):
		return
	_age += delta
	if _impact:
		if _age >= IMPACT_FRAME_ENDS[-1]:
			queue_free()
		queue_redraw()
		return
	if not is_instance_valid(_target) or not _target.is_alive():
		queue_free()
		return
	var destination := _aim_point(_target)
	var travel := minf(_speed * delta, _distance_left)
	var distance := global_position.distance_to(destination)
	if distance > 0.001:
		_direction = global_position.direction_to(destination)
	var next := global_position.move_toward(destination, travel)
	if next != global_position and not DirectedWeaponRuntime.clear_path(self, global_position, next):
		queue_free()
		return
	global_position = next
	_distance_left -= travel
	if distance <= travel:
		_land()
	elif _distance_left <= 0.0:
		queue_free()
	queue_redraw()


func _land() -> void:
	_impact = true
	_age = 0.0
	_event.hit_position = global_position
	var foot := _target.to_global(ANCHORS.foot(_target))
	if _program:
		_event.damage = _damage
		_event.original_damage = _damage
		_event.is_critical = false
	else:
		REACTIONS.apply_element(_target, "ice", {
			"parent": get_parent(),
			"hit_position": global_position,
			"source_id": _event.source_weapon_id,
			"original_damage": _event.get_elemental_base_damage(),
			"damage_event": _event,
		})
	_target.take_attack_damage(_damage, _event, false, _direction)
	# The source art has its contact flash above the frost at foot height.
	global_position.y = foot.y - 14.0 * ART_SCALE


func _draw() -> void:
	if _impact:
		var frame := 0
		while frame < FRAME_COUNT - 1 and _age >= IMPACT_FRAME_ENDS[frame]:
			frame += 1
		# Late frames are ground frost and stay horizontal for every cast direction.
		draw_set_transform(Vector2.ZERO, 0.0, Vector2(-1.0 if _direction.x < 0.0 else 1.0, 1.0))
		draw_texture_rect_region(IMPACT, Rect2(-IMPACT_PIVOT * ART_SCALE, IMPACT_CELL * ART_SCALE),
			Rect2(Vector2(frame * IMPACT_CELL.x, 0), IMPACT_CELL))
		return
	var frame := int(_age * 18.0) % FRAME_COUNT
	draw_set_transform(Vector2.ZERO, _direction.angle())
	draw_texture_rect_region(FLIGHT, Rect2(-FLIGHT_PIVOT * ART_SCALE, FLIGHT_CELL * ART_SCALE),
		Rect2(Vector2(frame * FLIGHT_CELL.x, 0), FLIGHT_CELL))
