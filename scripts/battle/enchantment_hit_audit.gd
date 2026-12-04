extends RefCounted

const CONTEXT_KEY := &"enchantment_hit_audit"
const ICE := 1
const WATER := 2
const LIGHTNING := 4
const ELECTRIC_SPARK := 8
const EFFECT_NAMES := {ICE: "ice", WATER: "water", LIGHTNING: "lightning", ELECTRIC_SPARK: "electric_spark"}

static var enabled := false
static var _session := 0
static var _next_cast := 0
static var _totals: Array[int] = [0, 0, 0]
static var _by_effect: Dictionary = {}
static var _by_weapon: Dictionary = {}
static var _ice_steps: Dictionary = {}
static var _unscoped := 0


static func start() -> void:
	_session += 1
	_next_cast = 0
	clear_counts()
	enabled = true


static func clear_counts() -> void:
	_totals.assign([0, 0, 0])
	_by_effect.clear()
	_by_weapon.clear()
	_ice_steps.clear()
	_unscoped = 0


static func record(event: DamageEvent, target_id: int, effect: int) -> void:
	var context := event.attack_context
	if not context.has("bounce_used"):
		_unscoped += 1
		return
	var cast: Dictionary = context.get(CONTEXT_KEY, {})
	if cast.get("session", 0) != _session:
		_next_cast += 1
		cast = {"session": _session, "id": _next_cast, "targets": {}}
		context[CONTEXT_KEY] = cast
	var targets: Dictionary = cast.targets
	var previous := int(targets.get(target_id, 0))
	var same_kind := int((previous & effect) != 0)
	var any_kind := int(previous != 0)
	targets[target_id] = previous | effect
	_increment(_totals, same_kind, any_kind)
	_increment(_by_effect.get_or_add(EFFECT_NAMES[effect], [0, 0, 0]), same_kind, any_kind)
	_increment(_by_weapon.get_or_add(event.source_weapon_id, [0, 0, 0]), same_kind, any_kind)
	if effect == ICE:
		var step: Array = _ice_steps.get_or_add(Engine.get_physics_frames(), [[0, 0, 0], {}])
		_increment(step[0], same_kind, any_kind)
		_increment(step[1].get_or_add(cast.id, [0, 0, 0]), same_kind, any_kind)


static func snapshot() -> Dictionary:
	var steps: Array[Dictionary] = []
	for tick in _ice_steps:
		var step: Array = _ice_steps[tick]
		var largest_cast: Array = []
		for tally: Array in step[1].values():
			if largest_cast.is_empty() or tally[0] > largest_cast[0]:
				largest_cast = tally
		steps.append({"engine_tick": tick, "hits": step[0], "casts": step[1].size(), "largest_cast": largest_cast})
	steps.sort_custom(func(left: Dictionary, right: Dictionary) -> bool: return left.hits[0] > right.hits[0])
	return {"columns": ["contacts", "repeat_same_kind", "repeat_any_kind"], "totals": _totals.duplicate(),
		"by_effect": _by_effect.duplicate(true), "by_weapon": _by_weapon.duplicate(true),
		"unscoped_contacts": _unscoped, "peak_ice_steps": steps.slice(0, 8)}


static func _increment(tally: Array, same_kind: int, any_kind: int) -> void:
	tally[0] += 1
	tally[1] += same_kind
	tally[2] += any_kind
