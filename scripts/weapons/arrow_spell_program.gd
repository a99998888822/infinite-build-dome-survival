extends RefCounted

const ANCHORS = preload("res://scripts/effects/enemy_visual_anchors.gd")
const LIGHTNING = preload("res://scripts/effects/lightning_particle_effect.gd")

var _lightning_multiplier := 0.0
var _critical := false
var _echo := false


func has_lightning() -> bool:
	return _lightning_multiplier > 0.0


static func compile(cards: Array[StringName], lightning_multiplier: float) -> RefCounted:
	var plan = new()
	var pending_critical := false
	for card in cards:
		match card:
			&"spell_crit":
				if pending_critical or plan._lightning_multiplier > 0.0:
					return null
				pending_critical = true
			&"chain_lightning":
				if plan._lightning_multiplier > 0.0:
					return null
				plan._lightning_multiplier = clampf(lightning_multiplier, 0.30, 0.50)
				plan._critical = pending_critical
				pending_critical = false
			&"terminal_echo":
				if plan._lightning_multiplier <= 0.0 or plan._echo:
					return null
				plan._echo = true
			_:
				return null
	return null if pending_critical else plan


func on_hit(parent: Node, source: DamageEvent, target: EnemyController, radius: float,
		base_damage: float, random: RandomNumberGenerator) -> void:
	if not has_lightning():
		return
	var next := _strike(parent, source, target, radius, base_damage, random)
	if _echo:
		_strike(parent, source, next, radius, base_damage, random)


func on_expire(parent: Node, source: DamageEvent, point: Vector2, radius: float,
		base_damage: float, random: RandomNumberGenerator) -> void:
	if not _echo:
		return
	var origin: EnemyController
	var nearest := INF
	for enemy in _targets(point, radius):
		var distance := point.distance_squared_to(enemy.global_position)
		if distance < nearest:
			origin = enemy
			nearest = distance
	if origin != null:
		_strike(parent, source, origin, radius, base_damage, random)


func _strike(parent: Node, source: DamageEvent, origin: EnemyController, radius: float,
		base_damage: float, random: RandomNumberGenerator) -> EnemyController:
	var candidates := _targets(origin.global_position, radius, origin)
	if candidates.is_empty():
		return origin
	var linked := candidates[random.randi_range(0, candidates.size() - 1)]
	var start := origin.to_global(ANCHORS.body_bounds(origin).get_center())
	var finish := linked.to_global(ANCHORS.body_bounds(linked).get_center())
	LIGHTNING.show_program_link.call_deferred(parent, start, finish)
	var damage := maxi(1, roundi(base_damage * _lightning_multiplier * (2.0 if _critical else 1.0)))
	for enemy: EnemyController in [origin, linked]:
		if not enemy.is_alive():
			continue
		var event := source.duplicate_event()
		event.damage = damage
		event.original_damage = damage
		event.damage_kind = WeaponInstance.DAMAGE_KIND_ELEMENT
		event.is_critical = _critical
		event.tags.assign(["electric"])
		event.hit_position = enemy.global_position
		enemy.take_attack_damage(damage, event, _critical, start.direction_to(finish))
	return linked


func _targets(point: Vector2, radius: float, excluded: EnemyController = null) -> Array[EnemyController]:
	var result: Array[EnemyController] = []
	var registry := EnemyRegistry.get_registered_enemies()
	for index in EnemyRegistry.candidates_in_radius(point, radius):
		var target := registry[index] as EnemyController
		if is_instance_valid(target) and target != excluded and target.is_alive() \
				and point.distance_squared_to(target.global_position) <= radius * radius:
			result.append(target)
	return result
