extends RefCounted
class_name BattleFinanceSystem

signal activity_recorded(entry: Dictionary)

const TRIGGER_WAVE_START: String = "wave_start"
const TRIGGER_ON_ACQUIRE: String = "on_acquire"
const TRIGGER_WAVE_END: String = "wave_end"
const TRIGGER_DERIVED: String = "derived"
const TRIGGER_ENEMY_KILL: String = "enemy_kill"
const TRIGGER_DYNAMIC: String = "dynamic"
const TRIGGER_ON_REVIVE: String = "on_revive"
const TRIGGER_SHIELD_BREAK: String = "shield_break"
const TRIGGER_LETHAL_DAMAGE: String = "lethal_damage"
const EFFECT_TIP_TRAY_DROP: String = "tip_tray_drop"
const EFFECT_ADD_STAT: String = "add_stat"
const EFFECT_GRANT_SHIELD: String = "grant_shield"
const EFFECT_HEAL: String = "heal"
const EFFECT_CONDITIONAL_STAT: String = "conditional_stat"
const EFFECT_DERIVED_STAT_FROM_PLAYER_STAT: String = "derived_stat_from_player_stat"
const EFFECT_BLOCK_STAT_INCREASE: String = "block_stat_increase"

const EFFECT_GRANT_GOLD := "grant_gold"
const EFFECT_GRANT_GOLD_FROM_WALLET := "grant_gold_from_wallet"

var player: PlayerController
var current_wave_number := 0
var _started_wave_number := 0
var _gold_getter: Callable
var _gold_delta_applier: Callable
var _rng := RandomNumberGenerator.new()
var _runtime_effect_cache: Dictionary = {}
var _runtime_effect_owner_id := 0
var _runtime_effect_revision := -1


func initialize(target_player: PlayerController, gold_getter: Callable, gold_delta_applier: Callable) -> void:
	player = target_player
	_gold_getter = gold_getter
	_gold_delta_applier = gold_delta_applier
	current_wave_number = 0
	_started_wave_number = 0
	_runtime_effect_cache.clear()
	_rng.randomize()


func prepare_wave(wave_number: int) -> Dictionary:
	current_wave_number = maxi(current_wave_number, wave_number)
	return build_finance_popup_payload("preparation")


func begin_wave(wave_number: int) -> Dictionary:
	prepare_wave(wave_number)
	if wave_number <= _started_wave_number:
		return build_finance_popup_payload("wave_start")
	_started_wave_number = wave_number
	var wallet := get_current_gold()
	var reward := 0
	for effect in _collect_runtime_effects(TRIGGER_WAVE_START):
		var count := int(effect.relic_count)
		match str(effect.effect):
			EFFECT_GRANT_GOLD:
				reward += int(effect.value) * count
			EFFECT_GRANT_GOLD_FROM_WALLET:
				reward += mini(int(effect.amount), floori(wallet * float(effect.value_percent) / 100.0)) * count
	if reward > 0 and _apply_gold_delta(reward, "wave_start_relic"):
		_record_activity("relic_gold", L10n.message("log.economy.wave_start_relic_gold", [reward]))
	return build_finance_popup_payload("wave_start")


func build_finance_popup_payload(source: String = "wave_start") -> Dictionary:
	return {"source": source, "wave_number": current_wave_number, "gold": get_current_gold()}


func get_state_snapshot() -> Dictionary:
	return build_finance_popup_payload()


func _record_activity(kind: String, message: Variant) -> void:
	activity_recorded.emit({"wave": maxi(1, current_wave_number), "kind": kind, "text": L10n.render_message(message), "message": message, "details": {}})


func apply_loan_gold_delta(amount: int) -> bool:
	return _apply_gold_delta(amount,"goblin_loan")


func record_loan_activity(text: Variant) -> void:
	_record_activity("loan",text)


func spend_gold(amount: int, reason: String) -> bool:
	return amount > 0 and _apply_gold_delta(-amount, reason)


func get_current_gold() -> int:
	if _gold_getter.is_valid():
		return maxi(0, int(_gold_getter.call()))
	return 0


func grant_trade_gold(amount: int) -> bool:
	return amount > 0 and _apply_gold_delta(amount, "goblin_trade")


func record_trade_activity(text: Variant) -> void:
	_record_activity("goblin_trade", text)


func record_specialization_activity(text: Variant) -> void:
	_record_activity("specialization", text)


func roll_enemy_kill_bonus_drops() -> int:
	var total_amount := 0
	for effect in _collect_runtime_effects(TRIGGER_ENEMY_KILL):
		if str(effect.get("effect", "")) != EFFECT_TIP_TRAY_DROP:
			continue
		var chance_percent := float(effect.get("chance_percent", 10)) / 100.0
		var amount := int(effect.get("amount", 1))
		if _rng.randf() < chance_percent:
			total_amount += amount * int(effect.get("relic_count", 1))
	return total_amount


func _apply_gold_delta(delta: int, reason: String) -> bool:
	if not _gold_delta_applier.is_valid():
		return false
	return bool(_gold_delta_applier.call(delta, reason))


func _get_relic_runtime_effects(relic_id: String, trigger: String = "") -> Array[Dictionary]:
	var relic_data := DataRegistry.get_record("relics", relic_id)
	if relic_data.is_empty():
		return []
	var result: Array[Dictionary] = []
	var effects: Variant = relic_data.get("runtime_effects", [])
	if not (effects is Array):
		return result
	for effect in effects:
		if not (effect is Dictionary):
			continue
		var effect_data: Dictionary = effect
		if not trigger.is_empty() and str(effect_data.get("trigger", "")) != trigger:
			continue
		result.append(effect_data.duplicate(true))
	return result


func _collect_runtime_effects(trigger: String) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if player == null:
		return result
	# Only cache effect definitions and counts, never wallet balances or RNG results.
	var owner_id := player.get_instance_id()
	var revision := player.relic_system.effects_revision
	if owner_id != _runtime_effect_owner_id or revision != _runtime_effect_revision:
		_runtime_effect_cache.clear()
		_runtime_effect_owner_id = owner_id
		_runtime_effect_revision = revision
	if _runtime_effect_cache.has(trigger):
		var cached: Array[Dictionary] = _runtime_effect_cache[trigger]
		return cached.duplicate(true)
	for relic_id in player.get_relic_ids():
		var relic_count := player.get_relic_count(relic_id)
		if relic_count <= 0:
			continue
		for effect in _get_relic_runtime_effects(relic_id, trigger):
			var entry := effect.duplicate(true)
			entry["relic_id"] = relic_id
			entry["relic_count"] = relic_count
			result.append(entry)
	_runtime_effect_cache[trigger] = result
	return result.duplicate(true)
