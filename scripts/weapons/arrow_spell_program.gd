extends RefCounted
class_name ArrowSpellProgram

const ANCHORS = preload("res://scripts/effects/enemy_visual_anchors.gd")
const LIGHTNING = preload("res://scripts/effects/lightning_particle_effect.gd")
const DEFAULT_LIGHTNING_DAMAGE := 0.40
const MIN_LIGHTNING_DAMAGE := 0.30
const MAX_LIGHTNING_DAMAGE := 0.50

var issue := ""
var _lightning_multiplier := 0.0
var _critical := false
var _echo := false
var _basic_critical := false


func has_lightning() -> bool:
	return _lightning_multiplier > 0.0


func has_basic_crit() -> bool:
	return _basic_critical


static func card_id(card: Dictionary) -> String:
	return str(card.get("base_item_id", card.get("id", "")))


static func compile(cards: Array, capabilities: Array[String] = ["projectile"]) -> RefCounted:
	var plan = new()
	var pending_critical := false
	for card in cards:
		if not (card is Dictionary):
			plan.issue = "法术牌数据无效"
			return plan
		var id := card_id(card)
		var required: Variant = card.get("required_capabilities", [])
		if required is Array:
			for capability in required:
				if not capabilities.has(str(capability)):
					plan.issue = "武器缺少该法术所需的能力：%s" % str(capability)
					return plan
		match id:
			"spell_crit":
				if pending_critical:
					plan.issue = "蓄势不能连续放置，每张蓄势只修饰它后面的一个法术"
					return plan
				pending_critical = true
			"chain_lightning":
				if plan._lightning_multiplier > 0.0:
					plan.issue = "当前版本每种主动法术只能装配一张"
					return plan
				plan._lightning_multiplier = _card_lightning_multiplier(card)
				plan._critical = pending_critical
				pending_critical = false
			"terminal_echo":
				if plan._echo:
					plan.issue = "终局回响只能装配一张"
					return plan
				plan._echo = true
			_:
				plan.issue = "此卡尚未接入法术程序"
				return plan
	# 列表尾部悬空的修饰落到默认的基础攻击（规格 §4.1 规则 5）。
	if pending_critical:
		plan._basic_critical = true
	if plan._echo and plan._lightning_multiplier <= 0.0:
		plan.issue = "终局回响需要法术列表中至少有一个主动法术"
		return plan
	return plan


static func _card_lightning_multiplier(card: Dictionary) -> float:
	var rolled: Variant = card.get("rolled_parameters", {})
	var value := DEFAULT_LIGHTNING_DAMAGE
	if rolled is Dictionary and rolled.has("lightning_damage"):
		value = float(rolled["lightning_damage"])
	return clampf(value, MIN_LIGHTNING_DAMAGE, MAX_LIGHTNING_DAMAGE)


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
