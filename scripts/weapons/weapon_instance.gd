extends RefCounted
class_name WeaponInstance
signal feedback_mark(sequence: int)
signal cooldown_ready_changed(ready: bool)

const DAMAGE_KIND_RANGED: String = "ranged"
const DAMAGE_KIND_MELEE: String = "melee"
const DAMAGE_KIND_ELEMENT: String = "element"
const RARITY_COLORS: Dictionary = {
	"common": Color(0.43, 0.72, 0.48, 1.0),
	"uncommon": Color(0.34, 0.82, 0.78, 1.0),
	"rare": Color(0.34, 0.55, 0.95, 1.0),
	"epic": Color(0.72, 0.42, 0.94, 1.0),
	"mythic": Color(1.0, 0.54, 0.25, 1.0),
	"legendary": Color(1.0, 0.82, 0.28, 1.0),
}
const MIN_ATTACK_INTERVAL_SECONDS: float = 0.05
const ATTACHMENT_ICON_SIZE := 32
const ATTACHMENT_ICON_GAP := " "
const EMPTY_ATTACHMENT_ICON := "res://assets/ui/finance/empty_enchantment_slot.svg"
const DAMAGE_SOURCE_COLORS := {
	"melee_damage": "#EE7777",
	"ranged_damage": "#7FD88F",
	"element_damage": "#78B7FF",
}
const ATTACHMENT_BONUS_KEYS := ["all_damage_percent", "element_damage_percent", "projectile_count", "damage_area_size", "crit_chance", "crit_damage", "attack_speed"]

var weapon_id: String = ""
static var _next_instance_id: int = 1
var instance_id: String = ""
var trade_base_basis: int = -1
var trade_upgrade_basis: Dictionary = {}
var trade_upgrade_sources: Dictionary = {}
# Reserved for earned, instance-bound titles; combat title scoring is a later feature.
var battle_title: Dictionary = {}
var weapon_data: Dictionary = {}
var use_active_range_rules := false
var owner_player: PlayerController = null
var level: int = 1
var runtime_stats: Dictionary = {}
var _attached_item_instances: Array[Dictionary] = []
var _attachment_bonuses: Dictionary = {}
var attack_interval_ms: int = 0
var active_cooldown_ms: int = -1
## Level-up reach bonus; kept per instance so one upgrade never edits shared data.
var bonus_attack_range := 0.0


func initialize(target_weapon_id: String, player: PlayerController, variant: Dictionary = {}) -> bool:
	var data := DataRegistry.get_record("weapons", target_weapon_id)
	if data.is_empty():
		push_error("[WeaponInstance] missing weapon config: %s" % target_weapon_id)
		return false
	weapon_id = target_weapon_id
	instance_id = "weapon_%d" % _next_instance_id
	_next_instance_id += 1
	trade_base_basis = -1
	trade_upgrade_basis.clear()
	trade_upgrade_sources.clear()
	battle_title.clear()
	weapon_data = data
	if not variant.is_empty():
		weapon_data = data.duplicate()
		weapon_data["load_cost"] = int(variant.get("base_load_cost", data.get("load_cost", 0)))
		weapon_data["attachment_slots"] = int(variant.get("attachment_slots", data.get("attachment_slots", 1)))
	owner_player = player
	level = 1
	runtime_stats = data.get("base_stats", {}).duplicate(true)
	_attached_item_instances.clear()
	_attachment_bonuses.clear()
	attack_interval_ms = int(data.get("attack_interval_ms", 1000))
	active_cooldown_ms = int(data.get("active_cooldown_ms", attack_interval_ms))
	return true


func is_program_weapon() -> bool:
	return false


func get_attack_origin() -> Vector2:
	return owner_player.global_position


func get_auto_target_position(enemy: EnemyController) -> Vector2:
	var body := enemy.get_node_or_null("CollisionShape2D") as CollisionShape2D
	return body.global_position if body != null and body.shape != null else enemy.global_position


func get_active_cooldown_seconds() -> float:
	var base := float(active_cooldown_ms if active_cooldown_ms >= 0 else weapon_data.get("active_cooldown_ms", attack_interval_ms)) / 1000.0
	return maxf(0.15, base * get_actual_attack_interval_seconds() / maxf(float(weapon_data.get("attack_interval_ms", attack_interval_ms)) / 1000.0, 0.001))


func upgrade(paid_cost: int = -1, payment_source: String = "free") -> bool:
	var max_level := int(weapon_data.get("max_level", 1))
	if level >= max_level:
		return false
	level += 1
	_apply_level_upgrades(level)
	var entry: Dictionary = weapon_data.get("level_upgrades", {}).get(str(level), {})
	trade_upgrade_basis[level] = WeaponUpgradeRules.gold_cost(entry) if paid_cost < 0 else paid_cost
	trade_upgrade_sources[level] = payment_source
	return true


func get_stat(stat_id: String) -> float:
	var default_value := StatDefinitions.get_default_value(stat_id)
	var weapon_value := float(runtime_stats.get(stat_id, default_value))
	var player_value := owner_player.get_stat(stat_id) if owner_player != null else default_value
	return StatDefinitions.clamp_stat_value(stat_id, weapon_value + player_value - default_value + get_attachment_bonus(stat_id))


func get_attachment_bonus(key: String) -> float:
	return float(_attachment_bonuses.get(key, 0.0))


func get_attachment_damage_multiplier(elemental: bool = false) -> float:
	var multiplier := 1.0 + get_attachment_bonus("all_damage_percent") / 100.0
	if elemental:
		multiplier *= 1.0 + get_attachment_bonus("element_damage_percent") / 100.0
	return multiplier


func get_weapon_stat(stat_id: String) -> float:
	return float(runtime_stats.get(stat_id, StatDefinitions.get_default_value(stat_id)))


func get_attachment_slot_count() -> int:
	return get_attachment_slots_for_level(weapon_data, level)


static func get_attachment_slots_for_level(data: Dictionary, target_level: int) -> int:
	var slots := int(data.get("attachment_slots", 1))
	var upgrades: Dictionary = data.get("level_upgrades", {})
	for unlocked_level in range(2, mini(target_level, int(data.get("max_level", 1))) + 1):
		var entry: Dictionary = upgrades.get(str(unlocked_level), {})
		for effect in entry.get("effects", []):
			if str(effect.get("field", "")) == "attachment_slots":
				slots += int(effect.get("value", 0))
	return maxi(0, slots)


func has_attachment_slot() -> bool:
	return get_attachment_slot_count() > 0


func has_available_attachment_slot() -> bool:
	return _attached_item_instances.size() < get_attachment_slot_count()


func get_attached_item_instance() -> Dictionary:
	return _attached_item_instances[0].duplicate(true) if not _attached_item_instances.is_empty() else {}


func get_attached_item_instances() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for item in _attached_item_instances:
		result.append(item.duplicate(true))
	return result


func attach_item_instance(item_instance: Dictionary) -> bool:
	if not has_available_attachment_slot() or item_instance.is_empty() or not get_attachment_incompatibility(item_instance).is_empty():
		return false
	var item_instance_id := str(item_instance.get("item_instance_id", ""))
	if item_instance_id.is_empty():
		return false
	for attached_item in _attached_item_instances:
		if str(attached_item.get("item_instance_id", "")) == item_instance_id:
			return false
	_attached_item_instances.append(item_instance.duplicate(true))
	_rebuild_attachment_effects()
	return true


func replace_attachment_instance(target_index: int, item_instance: Dictionary) -> Dictionary:
	if target_index < 0 or target_index >= _attached_item_instances.size() or item_instance.is_empty():
		return {}
	var item_id := str(item_instance.get("item_instance_id", ""))
	if item_id.is_empty() or not get_attachment_incompatibility(item_instance, target_index).is_empty():
		return {}
	for attached in _attached_item_instances:
		if str(attached.get("item_instance_id", "")) == item_id:
			return {}
	var replaced := _attached_item_instances[target_index].duplicate(true)
	_attached_item_instances[target_index] = item_instance.duplicate(true)
	_rebuild_attachment_effects()
	return replaced


func get_attachment_incompatibility(item: Dictionary, _replacing_index: int = -1) -> String:
	if bool(item.get("program_card", false)):
		return "该法术只能装配到程序化武器"
	return "该法术未接入程序化法术系统"


func detach_item_instance(item_instance_id: String = "") -> Dictionary:
	if _attached_item_instances.is_empty():
		return {}
	var target_index := _attached_item_instances.size() - 1
	if not item_instance_id.is_empty():
		for index in range(_attached_item_instances.size()):
			if str(_attached_item_instances[index].get("item_instance_id", "")) == item_instance_id:
				target_index = index
				break
		if str(_attached_item_instances[target_index].get("item_instance_id", "")) != item_instance_id:
			return {}
	var detached := _attached_item_instances[target_index].duplicate(true)
	_attached_item_instances.remove_at(target_index)
	_rebuild_attachment_effects()
	return detached


func move_attachment_instance(item_instance_id: String, target_index: int) -> bool:
	if target_index < 0 or target_index >= _attached_item_instances.size():
		return false
	for index in _attached_item_instances.size():
		if str(_attached_item_instances[index].get("item_instance_id", "")) == item_instance_id:
			if index != target_index:
				var item := _attached_item_instances[index]
				_attached_item_instances.remove_at(index)
				_attached_item_instances.insert(target_index, item)
				_rebuild_attachment_effects()
			return true
	return false


func add_augmentation(augmentation_id: String) -> bool:
	if not has_attachment_slot():
		return false
	var augmentation := DataRegistry.get_record("augmentations", augmentation_id)
	if augmentation.is_empty():
		return false
	var legacy_item := {
		"item_instance_id": "legacy_%s" % augmentation_id,
		"base_item_id": augmentation_id,
		"display_name": str(augmentation.get("display_name", augmentation_id)),
		"program_card": bool(augmentation.get("program_card", false)),
	}
	return attach_item_instance(legacy_item)


func _rebuild_attachment_effects() -> void:
	_attachment_bonuses.clear()
	for item_instance in _attached_item_instances:
		var bonuses: Dictionary = item_instance.get("weapon_bonuses", {})
		for key in bonuses:
			if key in ATTACHMENT_BONUS_KEYS:
				_attachment_bonuses[key] = get_attachment_bonus(key) + float(bonuses[key])


func get_next_upgrade_rarity() -> String:
	var next_level := level + 1
	var upgrade_entry: Dictionary = weapon_data.get("level_upgrades", {}).get(str(next_level), {})
	return str(upgrade_entry.get("rarity", ""))


func get_load_cost() -> int:
	var total := int(weapon_data.get("load_cost", 0))
	for item in _attached_item_instances:
		total += ItemInventory.get_load_cost(item)
	return total


func get_hit_radius() -> float:
	return float(weapon_data.get("hit_radius", 0))


func get_base_attack_range() -> float:
	var base_range := float(weapon_data.get("attack_range", weapon_data.get("hit_radius", 0)))
	return base_range + bonus_attack_range


func get_attack_range() -> float:
	return StatDefinitions.calculate_attack_radius(get_base_attack_range(), get_stat("area_size"))


func get_combat_tags() -> Array[String]:
	var result: Array[String] = []
	for tag in weapon_data.get("combat_tags", []):
		result.append(str(tag))
	return result


func has_combat_tag(tag: String) -> bool:
	return tag in weapon_data.get("combat_tags", [])


func get_projectile_speed() -> float:
	return float(weapon_data.get("projectile_speed", 0))


func is_mobility_weapon() -> bool:
	return bool(weapon_data.get("mobility_weapon", false))


func is_return_ready() -> bool:
	return false


func get_combat_icon_path() -> String:
	return str(weapon_data.get("icon", ""))


func get_damage_stat_id() -> String:
	match get_attack_kind():
		DAMAGE_KIND_MELEE: return "melee_damage"
		DAMAGE_KIND_ELEMENT: return "element_damage"
	return "ranged_damage"


func get_base_attack_damage() -> float:
	return get_stat(get_damage_stat_id())


func get_spread_angle() -> float:
	return float(weapon_data.get("spread_angle", 0))


func get_actual_attack_interval_seconds() -> float:
	var base_interval := maxf(float(attack_interval_ms) / 1000.0, MIN_ATTACK_INTERVAL_SECONDS)
	return maxf(StatDefinitions.calculate_attack_interval(base_interval, get_stat("attack_speed")), MIN_ATTACK_INTERVAL_SECONDS)


func _apply_level_upgrades(target_level: int) -> void:
	var upgrades: Dictionary = weapon_data.get("level_upgrades", {})
	var upgrade_entry: Dictionary = upgrades.get(str(target_level), {})
	var upgrade_list: Array = upgrade_entry.get("effects", [])
	for upgrade in upgrade_list:
		if not (upgrade is Dictionary):
			continue
		var value := int(upgrade.get("value", 0))
		if upgrade.has("stat"):
			var stat_id := str(upgrade["stat"])
			runtime_stats[stat_id] = StatDefinitions.clamp_stat_value(stat_id, get_weapon_stat(stat_id) + value)
		elif str(upgrade.get("field", "")) == "attack_interval_ms":
			attack_interval_ms = maxi(1, attack_interval_ms + value)
		elif str(upgrade.get("field", "")) == "active_cooldown_ms":
			active_cooldown_ms = maxi(150, active_cooldown_ms + value)
		elif str(upgrade.get("field", "")) == "attack_range":
			bonus_attack_range += float(value)


func get_attack_kind() -> String:
	return str(weapon_data.get("attack_kind", DAMAGE_KIND_RANGED))


func get_visual_rarity() -> String:
	var base_rarity := str(weapon_data.get("rarity", "common"))
	var level_entry: Dictionary = weapon_data.get("level_upgrades", {}).get(str(level), {})
	var level_rarity := str(level_entry.get("rarity", ""))
	return level_rarity if not level_rarity.is_empty() else base_rarity


func get_rarity_color() -> Color:
	return RARITY_COLORS.get(get_visual_rarity(), RARITY_COLORS["common"])


func build_full_stats_text() -> String:
	var lines: Array[String] = []
	var display_name := L10n.source(str(weapon_data.get("display_name", weapon_id)))
	var max_level := int(weapon_data.get("max_level", 1))
	lines.append("%s  Lv.%d/%d" % [display_name, level, max_level])
	lines.append(L10n.text("ui.weapon.stats.damage") + _format_damage_source(get_damage_stat_id()))
	var interval := get_active_cooldown_seconds()
	lines.append(L10n.text("ui.weapon.stats.cooldown") % interval)
	lines.append(L10n.text("ui.weapon.stats.critical") % [int(get_stat("crit_chance")), int(get_stat("crit_damage"))])
	lines.append(L10n.text("ui.weapon.stats.load") % get_load_cost())
	if has_attachment_slot():
		lines.append(_build_attachment_icons_text())
	return "\n".join(lines)


func _build_attachment_icons_text() -> String:
	var icons: Array[String] = []
	var attachments := get_attached_item_instances()
	for slot_index in get_attachment_slot_count():
		var icon_path := EMPTY_ATTACHMENT_ICON
		if slot_index < attachments.size():
			var attachment := attachments[slot_index]
			var base := DataRegistry.get_record("augmentations", str(attachment.get("base_item_id", "")))
			icon_path = str(attachment.get("icon", ""))
			if icon_path.is_empty():
				icon_path = str(base.get("icon", ""))
		if not icon_path.is_empty() and ResourceLoader.exists(icon_path):
			icons.append("[img=%dx%d]%s[/img]" % [ATTACHMENT_ICON_SIZE, ATTACHMENT_ICON_SIZE, icon_path])
		else:
			icons.append("[color=#A9A184]?[/color]")
	return L10n.text("ui.weapon.stats.enchantments") + ATTACHMENT_ICON_GAP + ATTACHMENT_ICON_GAP.join(icons)


func _format_damage_source(stat_id: String) -> String:
	var fixed_damage := get_weapon_stat(stat_id)
	var player_bonus := get_base_attack_damage() - fixed_damage
	var text := "（[color=#FFFFFF]%s[/color]%s" % [_format_damage_number(fixed_damage), _format_damage_bonus(player_bonus, stat_id)]
	return text + "）"


func _format_damage_bonus(value: float, source: String) -> String:
	var sign_text := "+" if value >= 0.0 else "-"
	return "[color=%s]%s%s[/color]" % [DAMAGE_SOURCE_COLORS.get(source, "#FFFFFF"), sign_text, _format_damage_number(absf(value))]


func _format_damage_number(value: float) -> String:
	return String.num(value, 2).trim_suffix(".0")
