extends WeaponInstance
class_name ProgramBow

const ID := "weapon_void_blade"
const CAPABILITIES: Array[String] = ["projectile"]
const STANDARD := {
	"damage": 12, "cooldown": 2500, "critical": 5, "distance": 480,
	"spread": 12, "speed": 800, "load": 20, "slots": 3,
}
const RANGES := {
	"damage": [10, 20, "虚弱", "888888", "强力", "f47171"],
	"cooldown": [2300, 3000, "迅捷", "93d35d", "迟钝", "888888"],
	"critical": [0, 20, "顽钝", "888888", "致命", "ffa8a8"],
	"distance": [400, 600, "近视", "888888", "鹰眼", "fff0a5"],
	"spread": [5, 20, "集中", "ffdf48", "", ""],
	"speed": [600, 1000, "缓慢", "888888", "急速", "a9ed9d"],
	"load": [18, 30, "轻便", "a3d7ff", "沉重", "888888"],
	"slots": [2, 6, "沉闷", "888888", "灵性", "67baff"],
}
const CARDS := [
	{"id": ProgramPlan.LIGHTNING, "category": "enchantment_scroll", "enchantment_type": "element",
		"display_name": "闪电链", "description": "命中后与附近另一名敌人连成电弧，各受 30%～50% 雷伤。",
		"icon": "res://assets/ui/icons/augmentations/scroll_lightning.png", "load_cost": 3,
		"program_roll": {"chain_damage": [0.30, 0.50, 0.01]}},
	{"id": ProgramPlan.ICE, "category": "enchantment_scroll", "enchantment_type": "element",
		"display_name": "冰刺", "description": "命中后刺向附近另一名敌人，抵达时造成 60%～80% 霜伤。",
		"icon": "res://assets/effects/ice_spike/icon.png", "load_cost": 3,
		"program_roll": {"frost_damage": [0.60, 0.80, 0.01]}},
	{"id": ProgramPlan.VOLLEY, "category": "enchantment_scroll", "enchantment_type": "buff",
		"display_name": "齐射", "description": "弹速 +100，散射缩小 5°～10°。",
		"icon": "res://assets/ui/icons/augmentations/scroll_haste.png", "load_cost": 2,
		"program_roll": {"spread_reduction": [5.0, 10.0, 1.0]}},
	{"id": ProgramPlan.SPLIT, "category": "enchantment_scroll", "enchantment_type": "spell",
		"display_name": "分裂", "description": "首次命中分出两支子箭。伤害、大小、射程减半，执行分裂后的整段程序。",
		"icon": "res://assets/ui/icons/augmentations/scroll_split.png", "load_cost": 5},
]

var attributes: Dictionary
var prefixes: Array[Dictionary] = []
var plan: ProgramPlan


static func roll(random: RandomNumberGenerator, ranges: Dictionary = RANGES) -> Dictionary:
	var result := {}
	for field in ranges:
		var bounds: Array = ranges[field]
		result[field] = random.randi_range(bounds[0], bounds[1])
	return result


static func derive_prefixes(values: Dictionary, ranges: Dictionary = RANGES) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for field in ranges:
		var bounds: Array = ranges[field]
		var fraction := inverse_lerp(float(bounds[0]), float(bounds[1]), float(values[field]))
		if fraction <= 0.25 and not str(bounds[2]).is_empty():
			result.append({"name": bounds[2], "color": bounds[3]})
		elif fraction >= 0.75 and not str(bounds[4]).is_empty():
			result.append({"name": bounds[4], "color": bounds[5]})
	if result.is_empty():
		result.append({"name": "标准", "color": "ffffff"})
	return result


func initialize(target_weapon_id: String, player: PlayerController, variant: Dictionary = {}) -> bool:
	if not super.initialize(target_weapon_id, player):
		return false
	var rolled: Dictionary = variant.get("program_attributes", {})
	attributes = STANDARD.duplicate() if rolled.is_empty() else rolled.duplicate()
	if rolled.is_empty():
		prefixes.assign([{"name": "标准", "color": "ffffff"}])
	else:
		prefixes = derive_prefixes(attributes)
	weapon_data["max_level"] = 1
	weapon_data.erase("level_upgrades")
	weapon_data["load_cost"] = attributes.load
	weapon_data["attachment_slots"] = attributes.slots
	weapon_data["attack_range"] = attributes.distance
	weapon_data["projectile_speed"] = attributes.speed
	weapon_data["spread_angle"] = attributes.spread
	active_cooldown_ms = int(attributes.cooldown)
	runtime_stats["ranged_damage"] = attributes.damage
	runtime_stats["crit_chance"] = attributes.critical
	_rebuild_attachment_effects()
	return true


func get_attachment_incompatibility(item: Dictionary, replacing_index: int = -1) -> String:
	if item.is_empty():
		return ""
	var cards := get_attached_item_instances()
	if replacing_index >= 0 and replacing_index < cards.size():
		cards[replacing_index] = item
	else:
		cards.append(item)
	return _program_issue(cards)


func move_attachment_instance(item_instance_id: String, target_index: int) -> bool:
	var cards := get_attached_item_instances()
	if target_index < 0 or target_index >= cards.size():
		return false
	for index in cards.size():
		if str(cards[index].item_instance_id) != item_instance_id:
			continue
		var card := cards.pop_at(index) as Dictionary
		cards.insert(target_index, card)
		return _program_issue(cards).is_empty() and super.move_attachment_instance(item_instance_id, target_index)
	return false


func _program_issue(cards: Array[Dictionary]) -> String:
	var candidate := ProgramPlan.compile(cards, get_attachment_slot_count(), CAPABILITIES)
	if candidate.issue.is_empty() and candidate.fanout * maxi(1, int(get_stat("projectile_count"))) > ProgramPlan.MAX_FANOUT:
		return "当前箭数使程序超过单次施法的派生上限"
	return candidate.issue


func _rebuild_attachment_effects() -> void:
	plan = ProgramPlan.compile(get_attached_item_instances(), get_attachment_slot_count(), CAPABILITIES)


func name_text(colored: bool = false) -> String:
	var parts: Array[String] = []
	for prefix in prefixes:
		parts.append("[color=#%s]%s[/color]" % [prefix.color, prefix.name] if colored else str(prefix.name))
	parts.append(L10n.source(str(weapon_data.display_name)))
	return " ".join(parts)


func preview_damage() -> float:
	return get_base_attack_damage() * (1.0 + get_stat("damage_percent") / 100.0)


func build_full_stats_text() -> String:
	var lines: Array[String] = [
		name_text(true),
		"伤害 %.1f · 冷却 %.2f 秒" % [preview_damage(), get_active_cooldown_seconds()],
		"暴击率 %.0f%% · 暴击伤害 %.0f%%" % [get_stat("crit_chance"), get_stat("crit_damage")],
		"攻击距离 %.0f · 散射 %.0f° · 弹速 %.0f" % [get_attack_range(), get_spread_angle(), get_projectile_speed()],
		"负载 %d · 附魔槽 %d/%d" % [get_load_cost(), get_attached_item_instances().size(), get_attachment_slot_count()],
	]
	match plan.main_element:
		"ice": lines.append("主元素：冰")
		"electric": lines.append("主元素：雷")
	return "\n".join(lines)
