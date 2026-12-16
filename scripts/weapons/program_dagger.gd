extends WeaponInstance
class_name ProgramDagger

const ID := "weapon_camp_dagger"
const RANGES := {
	"damage": [15, 25, "虚弱", "888888", "强力", "f47171"],
	"cooldown": [1700, 2500, "迅捷", "93d35d", "迟钝", "888888"],
	"critical": [0, 20, "顽钝", "888888", "致命", "ffa8a8"],
	"distance": [150, 250, "短手", "888888", "长手", "fff0a5"],
	"swing": [200, 400, "轻巧", "a9ed9d", "迟缓", "888888"],
	"load": [15, 20, "轻便", "a3d7ff", "沉重", "888888"],
	"slots": [2, 6, "沉闷", "888888", "灵性", "67baff"],
}

var attributes: Dictionary


func initialize(target_weapon_id: String, player: PlayerController, variant: Dictionary = {}) -> bool:
	if not super.initialize(target_weapon_id, player, variant):
		return false
	attributes = variant.get("program_attributes", {}).duplicate()
	if attributes.is_empty():
		return false
	weapon_data["max_level"] = 1
	weapon_data.erase("level_upgrades")
	weapon_data["attack_range"] = attributes.distance
	weapon_data["player_damage_coefficient"] = 0.8
	active_cooldown_ms = int(attributes.cooldown)
	runtime_stats["melee_damage"] = attributes.damage
	runtime_stats["crit_chance"] = attributes.critical
	var phases := ["dagger_windup_ms", "dagger_sweep_ms", "dagger_recover_ms"]
	var defaults := [60.0, 100.0, 80.0]
	var total := 0.0
	for index in phases.size():
		total += float(weapon_data.get(phases[index], defaults[index]))
	for index in phases.size():
		var phase: String = phases[index]
		weapon_data[phase] = float(weapon_data.get(phase, defaults[index])) * float(attributes.swing) / maxf(total, 1.0)
	return true


func get_attachment_incompatibility(item: Dictionary, _replacing_index := -1) -> String:
	return "" if item.is_empty() else "营地短刀尚未接入法术程序"


func name_text(colored := false) -> String:
	var parts: Array[String] = []
	for prefix in ProgramBow.derive_prefixes(attributes, RANGES):
		parts.append("[color=#%s]%s[/color]" % [prefix.color, prefix.name] if colored else str(prefix.name))
	parts.append(L10n.source(str(weapon_data.display_name)))
	return " ".join(parts)


func build_full_stats_text() -> String:
	return "%s\n伤害 %.1f · 冷却 %.2f 秒\n暴击率 %.0f%% · 伤害范围 %.0f\n挥舞 %.3f 秒 · 负载 %d · 附魔槽 %d" % [
		name_text(true), get_base_attack_damage(), get_active_cooldown_seconds(), get_stat("crit_chance"),
		get_attack_range(), float(attributes.swing) / 1000.0, get_load_cost(), get_attachment_slot_count(),
	]
