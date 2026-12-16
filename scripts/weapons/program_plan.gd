extends RefCounted
class_name ProgramPlan

const LIGHTNING := "program_chain_lightning"
const ICE := "program_ice_spike"
const VOLLEY := "program_volley"
const SPLIT := "program_split"
const MAX_FANOUT := 12
const MAX_DEPTH := 3
const SPLIT_COUNT := 2
const SPLIT_SCALE := 0.5
const SPLIT_HALF_ANGLE := 18.0
const JUMP_RADIUS := 170.0
const PALETTES = preload("res://scripts/effects/weapon_element_palettes.gd")
const LIGHTNING_EFFECT = preload("res://scripts/effects/lightning_particle_effect.gd")
const ICE_EFFECT = preload("res://scripts/effects/ice_spike_effect.gd")
const ANCHORS = preload("res://scripts/effects/enemy_visual_anchors.gd")

var issue := ""
var hit_steps: Array[Dictionary] = []
var scope: Array[String] = []
var speed_bonus := 0.0
var spread_reduction := 0.0
var child: ProgramPlan
var fanout := 1
var projectile_slots := 1
var main_element := ""


static func compile(cards: Array[Dictionary], slots: int, capabilities: Array[String]) -> ProgramPlan:
	var plan := ProgramPlan.new()
	if cards.size() > slots:
		plan.issue = "程序超过附魔槽上限"
		return plan
	return _compile_segment(cards, capabilities, 0, PALETTES.first_element(cards))


static func _compile_segment(cards: Array[Dictionary], capabilities: Array[String], depth: int, element: String) -> ProgramPlan:
	var plan := ProgramPlan.new()
	plan.main_element = element
	var end := cards.size()
	for index in cards.size():
		if cards[index].get("base_item_id") != SPLIT:
			continue
		if depth >= MAX_DEPTH or not capabilities.has("projectile"):
			plan.issue = "分裂需要投射物能力，且派生深度最多为 3"
			return plan
		plan.child = _compile_segment(cards.slice(index + 1), capabilities, depth + 1, element)
		if not plan.child.issue.is_empty():
			plan.issue = plan.child.issue
			return plan
		plan.fanout += SPLIT_COUNT * plan.child.fanout
		plan.projectile_slots += SPLIT_COUNT * plan.child.projectile_slots
		plan.scope.append("分裂 → 子箭执行后续卡牌")
		end = index
		break
	for index in range(end):
		var card := cards[index]
		var id := str(card.get("base_item_id", ""))
		if id in [LIGHTNING, ICE, VOLLEY] and not capabilities.has("projectile"):
			plan.issue = "此牌需要投射物能力"
			return plan
		match id:
			LIGHTNING:
				var multiplier := float(card.get("rolled_parameters", {}).get("chain_damage", 0.4))
				plan.hit_steps.append({"id": id, "name": "闪电链", "value": multiplier})
				plan.fanout += 2
			ICE:
				var multiplier := float(card.get("rolled_parameters", {}).get("frost_damage", 0.8))
				plan.hit_steps.append({"id": id, "name": "冰刺", "value": multiplier})
				plan.fanout += 1
				plan.projectile_slots += 1
			VOLLEY:
				plan.speed_bonus += 100.0
				plan.spread_reduction += float(card.get("rolled_parameters", {}).get("spread_reduction", 5.0))
			_:
				plan.issue = "此卡尚未接入法术程序"
				return plan
	if plan.fanout > MAX_FANOUT:
		plan.issue = "程序超过单次施法的派生上限"
		return plan
	plan.hit_steps.make_read_only()
	plan.scope.make_read_only()
	return plan


func resolve_hit(projectile: ProjectileInstance, enemy: EnemyController) -> void:
	var event := projectile.damage_event
	var dealt := enemy.take_attack_damage(event.damage, event, event.is_critical, projectile.direction)
	if dealt <= 0:
		return
	for step in hit_steps:
		_execute_element(projectile.get_parent(), enemy, event, str(step.id), float(step.value))
	if child != null:
		projectile.spawn_program_children(child)


static func _execute_element(parent: Node, origin: EnemyController, event: DamageEvent, id: String, multiplier: float) -> void:
	var random := event.attack_context.get("program_random") as RandomNumberGenerator
	var target := _random_target(origin, random)
	if target == null:
		return
	var damage := event.get_elemental_damage(multiplier)
	var elemental := event.duplicate_event()
	elemental.damage_kind = WeaponInstance.DAMAGE_KIND_ELEMENT
	elemental.tags.append("electric" if id == LIGHTNING else "ice")
	if id == ICE:
		ICE_EFFECT.spawn_program(parent, origin, target, elemental, damage, JUMP_RADIUS)
		return
	var from := _body_center(origin)
	var to := _body_center(target)
	LIGHTNING_EFFECT.spawn_link_visual(parent, from, to)
	var direction := from.direction_to(to)
	if origin.is_alive():
		_deal_damage(origin, elemental, damage, direction)
	_deal_damage(target, elemental, damage, direction)


static func _deal_damage(enemy: EnemyController, source: DamageEvent, damage: int, direction: Vector2) -> void:
	var event := source.duplicate_event()
	event.damage = damage
	event.original_damage = damage
	event.is_critical = false
	event.hit_position = enemy.global_position
	enemy.take_attack_damage(damage, event, false, direction)


static func _random_target(source: EnemyController, random: RandomNumberGenerator) -> EnemyController:
	var origin := source.global_position
	var registry := EnemyRegistry.get_registered_enemies()
	var candidates := EnemyRegistry.candidates_in_radius(origin, JUMP_RADIUS, false)
	var center := _body_center(source)
	# Draw without replacement. The first eligible draw is uniform among
	# reachable targets, with no raycast against the remaining candidates.
	while not candidates.is_empty():
		var last := candidates.size() - 1
		var pick := random.randi_range(0, last) if random != null else randi_range(0, last)
		var candidate := registry[candidates[pick]] as EnemyController
		candidates[pick] = candidates[last]
		candidates.resize(last)
		if not is_instance_valid(candidate) or candidate == source or not candidate.is_alive():
			continue
		if origin.distance_squared_to(candidate.global_position) <= JUMP_RADIUS * JUMP_RADIUS \
				and DirectedWeaponRuntime.clear_path(source, center, _body_center(candidate)):
			return candidate
	return null


static func _body_center(enemy: EnemyController) -> Vector2:
	return enemy.to_global(ANCHORS.body_bounds(enemy).get_center())
