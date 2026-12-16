extends RefCounted
class_name ShopOfferGenerator

const OFFER_NEW_WEAPON: String = "new_weapon"
const OFFER_RELIC: String = "relic"
const OFFER_WEAPON_UPGRADE: String = "weapon_upgrade"

const RARITIES: Array[String] = ["common", "uncommon", "rare", "epic", "mythic", "legendary"]
## 稀有度难度的统一倍数：幸运需求整体 ×1.5（解锁点与爬坡长度同步拉长）。
## 权重曲线按 `luck / LUCK_DIFFICULTY_SCALE` 取样，因此同一幸运值下高稀有度权重
## 更低，满档点从 530 推到 795；`get_rarity_luck_requirement()` 用同一倍数换算。
const LUCK_DIFFICULTY_SCALE: float = 1.5
## 满档（封顶）权重再乘 0.75：曲线走完后高稀有度只剩原来的四分之三，
## 差额全部回到普通。基值（0 幸运的 罕见 17 / 稀有 5）保持不变。
const LUCK_RARITY_CEILING_SCALE: float = 0.75
const RARITY_LUCK_REQUIREMENTS: Dictionary = {
	"common": 0,
	"uncommon": 0,
	"rare": 0,
	"epic": 40,
	"mythic": 150,
	"legendary": 350,
}
const WEAPON_UPGRADE_MISS_WEIGHT: int = 1
const WEAPON_UPGRADE_WEIGHT_CAP: int = 10
const WEAPON_UPGRADE_ROLL_CHANCE := 1.0 / 3.0
# Balance-only pressure for snowballing relics: the candidate weight of a relic
# shrinks as the player stacks copies. Configured per relic in data_config and
# deliberately absent from every player-facing string, tooltip and encyclopedia.
const DEFAULT_CANDIDATE_WEIGHT: int = 100
# Relics carrying this tag participate in stat-driven supply control. It is a
# balance-only switch: no player-facing string, tooltip or encyclopedia entry may
# mention it. Two independent rules are derived from each tagged relic's own
# effects, so one tag covers every stat the relic touches:
#   - soft limit: a relic that RAISES a listed stat loses candidate weight as the
#     live stat climbs past its reference (snowballing becomes harder to repeat).
#   - hard floor: a relic that LOWERS a listed stat is not offered once the
#     predicted value would fall below the configured floor.
const STAT_GATE_TAG: String = "stat_gate"
const SOFT_STAT_GATE_FLOOR_PERCENT: int = 10
const SOFT_STAT_GATE_RULES: Dictionary = {
	"projectile_count": {"reference": 1.0, "step": 1.0, "decay_percent": 30},
	"shop_offer_count_bonus": {"reference": 0.0, "step": 1.0, "decay_percent": 25},
	# 15 x 1.5 = 22.5, rounded down so the last visible step stays at 12%.
	"load_capacity": {"reference": 100.0, "step": 20.0, "decay_percent": 22},
	# 每秒护盾没有数值上限，改用供给软上限：0.5/s（一根虚空触手）之前全额刷新，
	# 之后每多 0.25/s 候选权重 -15%，2.0/s 触底 10%，避免无限叠加同一件遗物。
	"shield_regen": {"reference": 0.5, "step": 0.25, "decay_percent": 15},
}
const FLOOR_STAT_GATE_RULES: Dictionary = {
	"move_speed": 80.0,
	"pickup_radius": 100.0,
	"max_hp": 6.0,
}
const BASE_TYPE_WEIGHTS: Dictionary = {
	OFFER_NEW_WEAPON: 12,
	OFFER_RELIC: 60,
	OFFER_WEAPON_UPGRADE: 4,
}
# The index is the number of distinct weapons already owned, capped at four.
# Free level rewards arrive several times per wave; paid shelves stay more useful
# for deliberately buying a second weapon without quickly filling the loadout.
const PAID_NEW_WEAPON_WEIGHTS := [18, 12, 6, 3, 1]
const FREE_NEW_WEAPON_WEIGHTS := [12, 6, 3, 1, 1]
const HIGH_LOAD_NEW_WEAPON_THRESHOLD := 50
const HIGH_LOAD_NEW_WEAPON_MULTIPLIER := 2
const WEAPON_VARIANT_PROFILES := [Vector3i(-3, 0, 20), Vector3i(-1, 0, 10), Vector3i(0, 0, 35), Vector3i(2, 0, 10), Vector3i(5, 1, 22), Vector3i(10, 2, 3)]
const INITIAL_ENCHANTMENT_CHANCE := 0.20
const INITIAL_ENCHANTMENTS := ["scroll_guard", "scroll_might", "scroll_wisdom", "scroll_precision", "scroll_lethality", "scroll_haste", "scroll_pierce", "scroll_split"]


func build_shop_candidate_pool(context: Dictionary) -> Array[Dictionary]:
	var candidates: Array[Dictionary] = []
	var owned_weapon_ids := _to_string_set(context.get("owned_weapon_ids", []))
	var unlocked_weapon_ids := _to_string_set(context.get("unlocked_weapon_ids", []))
	var unlocked_relic_ids := _to_string_set(context.get("unlocked_relic_ids", []))
	var relic_counts: Dictionary = context.get("owned_relic_counts", {})
	var load_capacity := int(context.get("load_capacity", 0))
	var current_load := int(context.get("current_load", 0))
	var luck := maxi(0, int(context.get("luck", 0)))
	var owned_relic_rarity_counts: Dictionary = {}
	var total_relic_count := 0
	for owned_relic_id in relic_counts.keys():
		var owned_relic_data := DataRegistry.get_record("relics", str(owned_relic_id))
		if owned_relic_data.is_empty():
			continue
		var owned_relic_rarity := str(owned_relic_data.get("rarity", "common"))
		var owned_relic_amount := int(relic_counts.get(owned_relic_id, 0))
		total_relic_count += owned_relic_amount
		owned_relic_rarity_counts[owned_relic_rarity] = int(owned_relic_rarity_counts.get(owned_relic_rarity, 0)) + owned_relic_amount

	for weapon_data in DataRegistry.get_table("weapons"):
		if bool(weapon_data.get("release_locked", false)):
			continue
		var weapon_id := str(weapon_data.get("id", ""))
		if bool(context.get("program_bow_only", false)):
			continue
		if weapon_id.is_empty() or owned_weapon_ids.has(weapon_id):
			continue
		if not MobileProfile.weapon_available(weapon_id):
			continue
		# Talent-gated weapons stay out of every shop shelf and free reward until
		# the matching talent node is purchased.
		if not CampProgression.is_weapon_unlocked(weapon_id):
			continue
		if not unlocked_weapon_ids.is_empty() and not unlocked_weapon_ids.has(weapon_id):
			continue
		var available_load := -1
		if context.has("load_capacity") and int(context.get("reserve_slots_available", 0)) <= 0:
			available_load = maxi(0, load_capacity - current_load)
		var weapon_variant := _roll_weapon_variant(weapon_data, available_load)
		if weapon_variant.is_empty():
			continue
		var weapon_tags := _to_string_array(weapon_data.get("tags", []))
		candidates.append(_build_candidate_entry({
			"offer_id": "new_weapon:%s" % weapon_id,
			"offer_type": OFFER_NEW_WEAPON,
			"weight": int(weapon_data.get("shop_weight", 100)),
			"rarity": str(weapon_data.get("rarity", "common")),
			"target_id": weapon_id,
			"display_name": str(weapon_data.get("display_name", weapon_id)),
			"icon": str(weapon_data.get("icon", "")),
			"load_cost": int(weapon_variant.base_load_cost) + ItemInventory.get_load_cost({"base_item_id": weapon_variant.initial_attachment_id}),
			"weapon_variant": weapon_variant,
			"description": str(weapon_data.get("description", "")),
			"bond_id": str(weapon_data.get("bond_id", "")),
			"tags": weapon_tags,
		}))

	var gate_stats := _get_stat_gate_values(context)
	for relic_data in DataRegistry.get_table("relics"):
		var relic_id := str(relic_data.get("id", ""))
		if relic_id.is_empty():
			continue
		if not unlocked_relic_ids.is_empty() and not unlocked_relic_ids.has(relic_id):
			continue
		var max_stack := int(relic_data.get("max_stack", 0))
		var owned_count := int(relic_counts.get(relic_id, 0))
		if max_stack > 0 and owned_count >= max_stack:
			continue
		if is_stat_gate_blocked(relic_data, gate_stats):
			continue
		var relic_tags := _to_string_array(relic_data.get("tags", []))
		var relic_rarity := str(relic_data.get("rarity", "common"))
		candidates.append(_build_candidate_entry({
			"offer_id": "relic:%s" % relic_id,
			"offer_type": OFFER_RELIC,
			"rarity": relic_rarity,
			"total_relic_count": total_relic_count,
			"relic_rarity_count": int(owned_relic_rarity_counts.get(relic_rarity, 0)),
			"target_id": relic_id,
			"weight": get_relic_offer_weight(relic_data, owned_count, gate_stats),
			"display_name": str(relic_data.get("display_name", relic_id)),
			"description": str(relic_data.get("description", "")),
			"icon": str(relic_data.get("icon", "")),
			"bond_id": str(relic_data.get("bond_id", "")),
			"effects": (relic_data.get("effects", []) as Array).duplicate(true),
			"runtime_effects": (relic_data.get("runtime_effects", []) as Array).duplicate(true),
			"tags": relic_tags,
		}))

	for weapon_data in _get_equipped_weapon_data(context):
		if bool(context.get("program_bow_only", false)):
			break
		if bool(weapon_data.get("release_locked", false)):
			continue
		var weapon_id := str(weapon_data.get("id", ""))
		var current_level := int(_get_equipped_weapon_level(context, weapon_id))
		var max_level := int(weapon_data.get("max_level", 1))
		if weapon_id.is_empty() or current_level >= max_level:
			continue
		var upgrade_entry: Dictionary = weapon_data.get("level_upgrades", {}).get(str(current_level + 1), {})
		if upgrade_entry.is_empty():
			continue
		var upgrade_rarity := str(upgrade_entry.get("rarity", "common"))
		if luck < get_rarity_luck_requirement(upgrade_rarity):
			continue
		var upgrade_tags := _to_string_array(weapon_data.get("tags", []))
		candidates.append(_build_candidate_entry({
			"offer_id": "weapon_upgrade:%s:%d" % [weapon_id, current_level + 1],
			"offer_type": OFFER_WEAPON_UPGRADE,
			"rarity": upgrade_rarity,
			"target_id": weapon_id,
			"from_level": current_level,
			"to_level": current_level + 1,
			"display_name": "%s 升至%d级" % [str(weapon_data.get("display_name", weapon_id)), current_level + 1],
			"display_name_message": L10n.message("ui.shop.upgrade_to_level", [str(weapon_data.get("display_name", weapon_id)), current_level + 1]),
			"description": str(upgrade_entry.get("description", "")),
			"icon": str(weapon_data.get("icon", "")),
			"effects": (upgrade_entry.get("effects", []) as Array).duplicate(true),
			"bond_id": str(weapon_data.get("bond_id", "")),
			"tags": upgrade_tags,
		}))

	for candidate in candidates:
		ShopPricing.apply(candidate, context)
	return candidates


func _roll_weapon_variant(data: Dictionary, available_load: int) -> Dictionary:
	var base_load := int(data.get("load_cost", 0))
	var base_slots := int(data.get("attachment_slots", 1))
	var profiles: Array[Dictionary] = []
	for profile in WEAPON_VARIANT_PROFILES:
		var cost := maxi(1, base_load + profile.x)
		if available_load < 0 or cost <= available_load:
			profiles.append({"base_load_cost": cost, "attachment_slots": base_slots + profile.y, "weight": profile.z})
	var result := _pick_weighted_candidate(profiles)
	if result.is_empty():
		return result
	result.erase("weight")
	result["initial_attachment_id"] = ""
	if int(result.attachment_slots) <= 0 or randf() >= INITIAL_ENCHANTMENT_CHANCE:
		return result
	var eligible: Array[String] = []
	for id in INITIAL_ENCHANTMENTS:
		var item := DataRegistry.get_record("augmentations", id)
		if item.is_empty() or bool(item.get("release_locked", false)):
			continue
		if available_load >= 0 and int(result.base_load_cost) + ItemInventory.get_load_cost(item) > available_load:
			continue
		if item.get("effect_ids", []).any(func(effect): return effect in data.get("unsupported_effects", []) or not AttackPatternPlan.supports(str(data.id), str(effect))):
			continue
		eligible.append(id)
	if not eligible.is_empty():
		result.initial_attachment_id = eligible.pick_random()
	return result


static func get_weapon_variant_summary(offer: Dictionary) -> String:
	var variant: Dictionary = offer.get("weapon_variant", {})
	if variant.is_empty():
		return ""
	var initial_id := str(variant.get("initial_attachment_id", ""))
	var occupied := 0 if initial_id.is_empty() else 1
	var summary := L10n.text("ui.shop.weapon_variant") % [int(offer.get("load_cost", 0)), occupied, int(variant.attachment_slots)]
	if occupied > 0:
		summary += "\n" + L10n.text("ui.shop.weapon_initial_enchantment") % L10n.record_text(DataRegistry.get_record("augmentations", initial_id), "display_name")
	return summary


func get_rarity_luck_requirement(rarity: String) -> int:
	var base_requirement := maxi(0, int(RARITY_LUCK_REQUIREMENTS.get(rarity, 0)))
	return int(ceil(float(base_requirement) * LUCK_DIFFICULTY_SCALE))


func get_relic_offer_weight(relic_data: Dictionary, owned_count: int, stats: Dictionary = {}) -> int:
	# Exponential duplicate pressure: weight = base * (percent/100)^owned, clamped
	# by an absolute floor. Relics without offer_weight_decay_percent keep the flat
	# base weight, so this rule never touches an unconfigured relic.
	var weight := DEFAULT_CANDIDATE_WEIGHT
	var decay_percent := int(relic_data.get("offer_weight_decay_percent", 100))
	if owned_count > 0 and decay_percent < 100 and decay_percent > 0:
		var weight_floor := maxi(1, int(relic_data.get("offer_weight_floor", 1)))
		var decayed_weight := float(DEFAULT_CANDIDATE_WEIGHT) * pow(float(decay_percent) / 100.0, float(owned_count))
		weight = maxi(weight_floor, roundi(decayed_weight))
	var soft_percent := get_soft_stat_gate_percent(relic_data, stats)
	if soft_percent < 100:
		weight = maxi(1, roundi(float(weight) * float(soft_percent) / 100.0))
	return maxi(1, weight)


func is_stat_gate_blocked(relic_data: Dictionary, stats: Dictionary) -> bool:
	# Hard floor: never offer a relic whose own decrease would push a live stat
	# below its configured floor. The predicted value is used instead of the
	# current one so a single purchase can never end below the floor on its own.
	if stats.is_empty() or not _has_stat_gate_tag(relic_data):
		return false
	var deltas := _collect_stat_deltas(relic_data)
	for stat_id in deltas.keys():
		if not FLOOR_STAT_GATE_RULES.has(stat_id) or not stats.has(stat_id):
			continue
		var predicted := float(stats[stat_id]) + float(deltas[stat_id])
		if predicted < float(FLOOR_STAT_GATE_RULES[stat_id]):
			return true
	return false


func get_soft_stat_gate_percent(relic_data: Dictionary, stats: Dictionary) -> int:
	# Soft limit: only relics that RAISE a listed stat lose weight as it climbs.
	# Relics that lower it (the interest and load penalties) are excluded on
	# purpose, so they keep refreshing at their normal weight.
	if stats.is_empty() or not _has_stat_gate_tag(relic_data):
		return 100
	var result := 100
	var deltas := _collect_stat_deltas(relic_data)
	for stat_id in deltas.keys():
		if not SOFT_STAT_GATE_RULES.has(stat_id) or not stats.has(stat_id):
			continue
		if float(deltas[stat_id]) <= 0.0:
			continue
		result = mini(result, _resolve_soft_gate_percent(stat_id, float(stats[stat_id])))
	return result


func _has_stat_gate_tag(relic_data: Dictionary) -> bool:
	var tags: Variant = relic_data.get("tags", [])
	return tags is Array and (tags as Array).has(STAT_GATE_TAG)


func _collect_stat_deltas(relic_data: Dictionary) -> Dictionary:
	var deltas := {}
	var effects: Variant = relic_data.get("effects", [])
	if not (effects is Array):
		return deltas
	for effect in effects:
		if not (effect is Dictionary):
			continue
		var stat_id := str(effect.get("stat", "")).strip_edges()
		if stat_id.is_empty():
			continue
		deltas[stat_id] = float(deltas.get(stat_id, 0.0)) + float(effect.get("value", 0))
	return deltas


func _resolve_soft_gate_percent(stat_id: String, current_value: float) -> int:
	var rule: Dictionary = SOFT_STAT_GATE_RULES.get(stat_id, {})
	if rule.is_empty():
		return 100
	var reference := float(rule.get("reference", 0.0))
	if current_value <= reference:
		return 100
	var step := maxf(0.001, float(rule.get("step", 1.0)))
	var decay_percent := maxi(0, int(rule.get("decay_percent", 0)))
	var steps := maxi(0, floori((current_value - reference) / step))
	return maxi(SOFT_STAT_GATE_FLOOR_PERCENT, 100 - steps * decay_percent)


func _get_stat_gate_values(context: Dictionary) -> Dictionary:
	# Only live keys participate, so an incomplete context (tests, previews, older
	# call sites) silently keeps the previous offer behaviour.
	var values := {}
	for stat_id in SOFT_STAT_GATE_RULES.keys():
		if context.has(stat_id):
			values[stat_id] = float(context[stat_id])
	for stat_id in FLOOR_STAT_GATE_RULES.keys():
		if context.has(stat_id):
			values[stat_id] = float(context[stat_id])
	return values


func get_shop_rarity_weights(luck: int) -> Dictionary:
	# 幸运需求 ×1.5：曲线取样点后移，同样的幸运值给出更低的高稀有度权重。
	var safe_luck := float(maxi(0, luck)) / LUCK_DIFFICULTY_SCALE
	# 封顶值 ×0.75：0 幸运的基值不变，只有曲线走完后的满档权重下调。
	var uncommon_top := 15.0 * LUCK_RARITY_CEILING_SCALE
	var rare_top := 30.0 * LUCK_RARITY_CEILING_SCALE
	var epic_top := 25.0 * LUCK_RARITY_CEILING_SCALE
	var mythic_top := 15.0 * LUCK_RARITY_CEILING_SCALE
	var legendary_top := 5.0 * LUCK_RARITY_CEILING_SCALE
	var uncommon := 17.0 + (uncommon_top - 17.0) * _threshold_ramp(safe_luck, 0.0, 240.0, 1.0)
	var rare := 5.0 + (rare_top - 5.0) * _threshold_ramp(safe_luck, 0.0, 240.0, 0.8)
	var epic := epic_top * _threshold_ramp(safe_luck, 40.0, 260.0, 1.15)
	var mythic := mythic_top * _threshold_ramp(safe_luck, 150.0, 220.0, 1.4)
	var legendary := legendary_top * _threshold_ramp(safe_luck, 350.0, 180.0, 2.1)
	var uncommon_weight := roundi(uncommon * 100.0)
	var rare_weight := roundi(rare * 100.0)
	var epic_weight := roundi(epic * 100.0)
	var mythic_weight := roundi(mythic * 100.0)
	var legendary_weight := roundi(legendary * 100.0)
	var common_weight := maxi(0, 10000 - uncommon_weight - rare_weight - epic_weight - mythic_weight - legendary_weight)
	var rarity_weights := {
		"common": common_weight,
		"uncommon": uncommon_weight,
		"rare": rare_weight,
		"epic": epic_weight,
		"mythic": mythic_weight,
		"legendary": legendary_weight,
	}
	return rarity_weights


func get_shop_type_weights(context: Dictionary) -> Dictionary:
	var candidates: Array = context.get("candidate_pool", [])
	var weights: Dictionary = BASE_TYPE_WEIGHTS.duplicate()
	var type_counts := _count_offer_types(candidates)
	var owned_count := _to_string_set(context.get("owned_weapon_ids", [])).size()
	var new_weapon_weights := FREE_NEW_WEAPON_WEIGHTS if str(context.get("offer_mode", "shop")) == "free" else PAID_NEW_WEAPON_WEIGHTS
	weights[OFFER_NEW_WEAPON] = new_weapon_weights[mini(owned_count, new_weapon_weights.size() - 1)]
	for offer_type in weights.keys():
		if int(type_counts.get(offer_type, 0)) <= 0:
			weights[offer_type] = 0

	var load_capacity := int(context.get("load_capacity", 0))
	var current_load := int(context.get("current_load", 0))
	if int(type_counts.get(OFFER_NEW_WEAPON, 0)) > 0 and load_capacity > 0:
		var remaining_ratio := float(maxi(0, load_capacity - current_load)) / float(load_capacity)
		var multiplier := 0.15
		if remaining_ratio >= 0.50:
			multiplier = 1.0
		elif remaining_ratio >= 0.30:
			multiplier = 0.70
		elif remaining_ratio >= 0.15:
			multiplier = 0.45
		elif remaining_ratio > 0.0:
			multiplier = 0.25
		weights[OFFER_NEW_WEAPON] = maxi(1, int(ceil(float(weights[OFFER_NEW_WEAPON]) * multiplier)))
	# Double the original rounded weight after ownership and load penalties.
	# The pool still excludes duplicates, locked weapons and capacity overflow.
	if current_load >= HIGH_LOAD_NEW_WEAPON_THRESHOLD and int(type_counts.get(OFFER_NEW_WEAPON, 0)) > 0:
		weights[OFFER_NEW_WEAPON] = int(weights[OFFER_NEW_WEAPON]) * HIGH_LOAD_NEW_WEAPON_MULTIPLIER

	if int(type_counts.get(OFFER_WEAPON_UPGRADE, 0)) > 0:
		var miss_count := maxi(0, int(context.get("weapon_upgrade_miss_count", 0)))
		weights[OFFER_WEAPON_UPGRADE] = mini(WEAPON_UPGRADE_WEIGHT_CAP, int(BASE_TYPE_WEIGHTS[OFFER_WEAPON_UPGRADE]) + miss_count * WEAPON_UPGRADE_MISS_WEIGHT)

	return weights


func roll_shop_offers(rarity_weights: Dictionary, type_weights: Dictionary, candidate_pool: Array, offer_count: int, guarantee_new_weapon: bool = false) -> Array[Dictionary]:
	var remaining: Array[Dictionary] = []
	for candidate in _gate_weapon_upgrades(candidate_pool):
		if candidate is Dictionary:
			# Selection only reads candidates. Keep a private list, and copy the
			# chosen entries below so callers can edit offers without editing stock.
			remaining.append(candidate)
	var offers: Array[Dictionary] = []
	var upgrade_selected := false
	var new_weapon_selected := false

	for _slot in maxi(0, offer_count):
		if remaining.is_empty():
			break
		var available := _filter_available_candidates(remaining, upgrade_selected, new_weapon_selected)
		available = _filter_candidates_by_rarity_weights(available, rarity_weights)
		if available.is_empty():
			break
		var available_type_weights := _get_available_type_weights(type_weights, available)
		var offer_type := _roll_weighted_key(available_type_weights)
		if guarantee_new_weapon and not new_weapon_selected and not _filter_candidates_by_type(available, OFFER_NEW_WEAPON).is_empty():
			offer_type = OFFER_NEW_WEAPON
		var typed_candidates := _filter_candidates_by_type(available, offer_type)
		var candidate := _pick_candidate(typed_candidates, rarity_weights)
		if candidate.is_empty():
			break
		if candidate.get("offer_type", "") == OFFER_WEAPON_UPGRADE:
			upgrade_selected = true
		if candidate.get("offer_type", "") == OFFER_NEW_WEAPON:
			new_weapon_selected = true
		remaining.erase(candidate)
		offers.append(candidate.duplicate(true))
	return offers


func _pick_candidate(candidates: Array[Dictionary], rarity_weights: Dictionary) -> Dictionary:
	# Each new weapon has its own weight. Do not split a rarity's budget among
	# its weapons or apply the luck curve used by relics and weapon upgrades.
	if not candidates.is_empty() and str(candidates[0].get("offer_type", "")) == OFFER_NEW_WEAPON:
		return _pick_weighted_candidate(candidates)
	return _pick_candidate_by_rarity(candidates, rarity_weights)


func _pick_candidate_by_rarity(candidates: Array[Dictionary], rarity_weights: Dictionary) -> Dictionary:
	if candidates.is_empty():
		return {}
	var available_rarity_weights := {}
	for candidate in candidates:
		var rarity := str(candidate.get("rarity", "common"))
		if not available_rarity_weights.has(rarity):
			available_rarity_weights[rarity] = maxi(0, int(rarity_weights.get(rarity, 0)))
	var rarity := _roll_weighted_key(available_rarity_weights)
	if rarity.is_empty():
		return {}
	var rarity_candidates: Array[Dictionary] = []
	for candidate in candidates:
		if str(candidate.get("rarity", "common")) == rarity:
			rarity_candidates.append(candidate)
	return _pick_weighted_candidate(rarity_candidates)


func roll_paid_offers(rarity_weights: Dictionary, type_weights: Dictionary, candidates: Array, count: int, generation: int, previous_ids: Array = [], guaranteed_relic_rarity: String = "", guarantee_new_weapon: bool = false) -> Array[Dictionary]:
	# Paid shelves can exceed the number of distinct relics. Prefer distinct
	# products first, then refill stackable stock. Free reward rolls stay unchanged.
	var stock := _filter_candidates_by_rarity_weights(_gate_weapon_upgrades(candidates), rarity_weights)
	var available: Array[Dictionary] = []
	for candidate in stock:
		if not previous_ids.has(str(candidate.get("offer_id", ""))):
			available.append(candidate)
	var result: Array[Dictionary] = []
	var upgrade_selected := false
	var new_weapon_selected := false
	for slot in count:
		var guaranteed: Array[Dictionary] = []
		if slot == 0 and not guaranteed_relic_rarity.is_empty():
			for candidate in candidates:
				if str(candidate.get("offer_type", "")) == OFFER_RELIC and str(candidate.get("rarity", "")) == guaranteed_relic_rarity:
					guaranteed.append(candidate)
			if guaranteed.is_empty(): return []
		if available.is_empty():
			available = stock.duplicate()
		if available.is_empty() and guaranteed.is_empty():
			break
		var kind := _roll_weighted_key(_get_available_type_weights(type_weights, available))
		if guaranteed.is_empty() and guarantee_new_weapon and not new_weapon_selected and not _filter_candidates_by_type(available, OFFER_NEW_WEAPON).is_empty():
			kind = OFFER_NEW_WEAPON
		var chosen := _pick_candidate(_filter_candidates_by_type(available, kind), rarity_weights) if guaranteed.is_empty() else _pick_weighted_candidate(guaranteed)
		if chosen.is_empty():
			break
		available.erase(chosen)
		var entry := chosen.duplicate(true)
		entry["candidate_id"] = str(chosen.get("offer_id", ""))
		entry["offer_id"] = "shelf:%d:%d" % [generation, slot]
		entry["purchased"] = false
		result.append(entry)
		var remove_from_stock := str(chosen.get("offer_type", "")) != OFFER_RELIC
		if not remove_from_stock:
			var relic := DataRegistry.get_record("relics", str(chosen.get("target_id", "")))
			remove_from_stock = int(relic.get("max_stack", 0)) > 0
		if remove_from_stock:
			stock.erase(chosen)
		if str(chosen.get("offer_type", "")) == OFFER_WEAPON_UPGRADE:
			upgrade_selected = true
		if str(chosen.get("offer_type", "")) == OFFER_NEW_WEAPON:
			new_weapon_selected = true
		stock = _filter_available_candidates(stock, upgrade_selected, new_weapon_selected)
		available = _filter_available_candidates(available, upgrade_selected, new_weapon_selected)
	return result


func _gate_weapon_upgrades(candidates: Array) -> Array:
	# Gate once per refresh, not per card: large shelves and pity cannot undo
	# the reduction in the chance of seeing any upgrade on a page.
	if not candidates.any(func(candidate): return str(candidate.get("offer_type", "")) == OFFER_WEAPON_UPGRADE):
		return candidates
	if randf() < WEAPON_UPGRADE_ROLL_CHANCE:
		return candidates
	return candidates.filter(func(candidate): return str(candidate.get("offer_type", "")) != OFFER_WEAPON_UPGRADE)


func _pick_weighted_candidate(candidates: Array[Dictionary]) -> Dictionary:
	if candidates.is_empty():
		return {}
	var total_weight := 0
	for candidate in candidates:
		total_weight += maxi(1, int(candidate.get("weight", 100)))
	if total_weight <= 0:
		return candidates[0]
	var roll := randi_range(1, total_weight)
	var cumulative := 0
	for candidate in candidates:
		cumulative += maxi(1, int(candidate.get("weight", 100)))
		if roll <= cumulative:
			return candidate
	return candidates[0]


func _filter_available_candidates(candidates: Array[Dictionary], upgrade_selected: bool, new_weapon_selected: bool = false) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for candidate in candidates:
		if upgrade_selected and candidate.get("offer_type", "") == OFFER_WEAPON_UPGRADE:
			continue
		if new_weapon_selected and candidate.get("offer_type", "") == OFFER_NEW_WEAPON:
			continue
		result.append(candidate)
	return result


func _get_available_type_weights(type_weights: Dictionary, candidates: Array[Dictionary]) -> Dictionary:
	var result: Dictionary = {}
	var counts := _count_offer_types(candidates)
	for offer_type in type_weights.keys():
		if int(counts.get(offer_type, 0)) > 0:
			result[offer_type] = maxi(0, int(type_weights.get(offer_type, 0)))
	return result


func _filter_candidates_by_type(candidates: Array[Dictionary], offer_type: String) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for candidate in candidates:
		if str(candidate.get("offer_type", "")) == offer_type:
			result.append(candidate)
	return result


func _filter_candidates_by_rarity_weights(candidates: Array, rarity_weights: Dictionary) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for candidate in candidates:
		var rarity := str(candidate.get("rarity", "common"))
		if str(candidate.get("offer_type", "")) == OFFER_NEW_WEAPON or int(rarity_weights.get(rarity, 0)) > 0:
			result.append(candidate)
	return result


func _threshold_ramp(luck: float, start: float, duration: float, power: float) -> float:
	if luck <= start:
		return 0.0
	if duration <= 0.0 or luck >= start + duration:
		return 1.0
	return pow(clampf((luck - start) / duration, 0.0, 1.0), maxf(power, 0.01))


func _build_candidate_entry(candidate: Dictionary) -> Dictionary:
	candidate["weight"] = maxi(1, int(candidate.get("weight", 100)))
	candidate["shop_base_price"] = int(_calculate_shop_basis(candidate, []))
	# The complete context (wave, purchases, income, discounts and humanity)
	# prices each entry once at the end of build_shop_candidate_pool().
	return candidate


func _calculate_shop_cost(candidate: Dictionary, shop_price_discounts: Array[float]) -> int:
	return maxi(1, ceili(_calculate_shop_basis(candidate, shop_price_discounts)))


func _calculate_shop_basis(candidate: Dictionary, shop_price_discounts: Array[float]) -> float:
	var rarity_index := RARITIES.find(str(candidate.get("rarity", "common")))
	if rarity_index < 0:
		rarity_index = 0
	var base_cost := 15
	var offer_type := str(candidate.get("offer_type", ""))
	if offer_type == OFFER_WEAPON_UPGRADE:
		return float(WeaponUpgradeRules.gold_cost(candidate)) * StatDefinitions.calculate_shop_price_multiplier(shop_price_discounts)
	return float(base_cost + rarity_index * 5) * StatDefinitions.calculate_shop_price_multiplier(shop_price_discounts)


func _roll_weighted_key(weights: Dictionary) -> String:
	var total := 0
	for value in weights.values():
		total += maxi(0, int(value))
	if total <= 0:
		return ""
	var roll := randi_range(1, total)
	var cumulative := 0
	for key in weights.keys():
		cumulative += maxi(0, int(weights[key]))
		if roll <= cumulative:
			return str(key)
	return ""


func _count_offer_types(candidates: Array) -> Dictionary:
	var counts := {}
	for candidate in candidates:
		var offer_type := str(candidate.get("offer_type", ""))
		counts[offer_type] = int(counts.get(offer_type, 0)) + 1
	return counts


func _upgrade_key(candidate: Dictionary) -> String:
	return "%s:%s" % [str(candidate.get("target_id", "")), str(candidate.get("to_level", 0))]


func _to_string_set(values: Variant) -> Dictionary:
	var result := {}
	if values is Array:
		for value in values:
			var value_text := str(value).strip_edges()
			if not value_text.is_empty():
				result[value_text] = true
	return result


func _get_equipped_weapon_data(context: Dictionary) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var equipped: Variant = context.get("equipped_weapons", [])
	for item in equipped:
		if item is Dictionary:
			var weapon_id := str(item.get("weapon_id", item.get("id", "")))
			var weapon_data := DataRegistry.get_record("weapons", weapon_id)
			if not weapon_data.is_empty():
				result.append(weapon_data)
		elif item is String:
			var string_weapon_data := DataRegistry.get_record("weapons", str(item))
			if not string_weapon_data.is_empty():
				result.append(string_weapon_data)
	return result


func _get_equipped_weapon_level(context: Dictionary, weapon_id: String) -> int:
	var equipped: Variant = context.get("equipped_weapons", [])
	for item in equipped:
		if item is Dictionary and str(item.get("weapon_id", item.get("id", ""))) == weapon_id:
			return int(item.get("level", 1))
	return 1


func _to_string_array(values: Variant) -> Array[String]:
	var result: Array[String] = []
	if values is Array:
		for value in values:
			var value_text := str(value).strip_edges()
			if not value_text.is_empty() and not result.has(value_text):
				result.append(value_text)
	return result
