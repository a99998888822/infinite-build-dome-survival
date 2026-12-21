extends WeaponInstance
class_name ProgramWoodenBow

const ARROW = preload("res://scripts/weapons/program_wooden_arrow.gd")

var plan: RefCounted


func is_program_weapon() -> bool:
	return true


func initialize(target_weapon_id: String, player: PlayerController, variant: Dictionary = {}) -> bool:
	if not super.initialize(target_weapon_id, player, variant):
		return false
	_rebuild_attachment_effects()
	return true


func get_program_capabilities() -> Array[String]:
	var result: Array[String] = []
	var raw: Variant = weapon_data.get("program_capabilities", [])
	if raw is Array:
		for capability in raw:
			result.append(str(capability))
	return result


func _rebuild_attachment_effects() -> void:
	plan = ArrowSpellProgram.compile(get_attached_item_instances(), get_program_capabilities())


func get_attachment_incompatibility(item: Dictionary, replacing_index: int = -1) -> String:
	if item.is_empty():
		return ""
	if not bool(item.get("program_card", false)):
		return "该法术未接入程序化法术系统"
	var cards := get_attached_item_instances()
	if replacing_index >= 0 and replacing_index < cards.size():
		cards[replacing_index] = item
	else:
		cards.append(item)
	return str(ArrowSpellProgram.compile(cards, get_program_capabilities()).issue)


func move_attachment_instance(item_instance_id: String, target_index: int) -> bool:
	var cards := get_attached_item_instances()
	if target_index < 0 or target_index >= cards.size():
		return false
	var source_index := -1
	for index in cards.size():
		if str(cards[index].get("item_instance_id", "")) == item_instance_id:
			source_index = index
			break
	if source_index < 0:
		return false
	var card: Dictionary = cards.pop_at(source_index)
	cards.insert(target_index, card)
	if not str(ArrowSpellProgram.compile(cards, get_program_capabilities()).issue).is_empty():
		return false
	return super.move_attachment_instance(item_instance_id, target_index)


func roll_cast_damage(cast_random: RandomNumberGenerator) -> Dictionary:
	var base_damage := get_stat("ranged_damage") * (1.0 + get_stat("damage_percent") / 100.0)
	var critical := cast_random.randf() * 100.0 < get_stat("crit_chance")
	if plan != null and plan.has_basic_crit():
		critical = true
	var damage := base_damage * (get_stat("crit_damage") / 100.0 if critical else 1.0)
	var event := DamageEvent.create({
		"source_player": owner_player,
		"source_weapon_id": weapon_id,
		"damage_kind": DAMAGE_KIND_RANGED,
		"original_damage": maxi(1, roundi(base_damage)),
		"is_critical": critical,
		"damage": maxi(1, roundi(damage)),
	})
	return {"event": event, "base_damage": base_damage, "critical": critical}


func fire_at(parent: Node2D, point: Vector2, cast_random: RandomNumberGenerator) -> Node2D:
	var origin := get_attack_origin()
	var direction := origin.direction_to(point)
	if direction.is_zero_approx():
		direction = Vector2.RIGHT if owner_player.facing_right else Vector2.LEFT
	var half_spread := deg_to_rad(maxf(get_spread_angle(), 0.0) * 0.5)
	if half_spread > 0.0:
		direction = direction.rotated(cast_random.randf_range(-half_spread, half_spread))
	var roll := roll_cast_damage(cast_random)
	var arrow := ARROW.new()
	parent.add_child(arrow)
	arrow.launch(origin, direction, get_attack_range(), get_projectile_speed(), roll.event,
		roll.base_damage, plan, cast_random, get_base_attack_range())
	return arrow


func build_full_stats_text() -> String:
	var bonus := owner_player.get_stat("ranged_damage") if owner_player != null else 0.0
	var bonus_text := ("+" if bonus >= 0.0 else "") + str(roundi(bonus))
	var stats := ("%s\n类型：远程\n伤害：%.0f%s\n冷却：%.2fs\n暴击率：%.0f%%\n暴击伤害：%.0f%%"
		+ "\n投射物数量：%d\n攻击距离：%.0f\n散射角度：%.0f°\n投射物飞行速度：%.0f"
		+ "\n后坐力：0\n负载：%d\n附魔槽：%d/%d\n描述：%s") % [
		L10n.source(str(weapon_data.get("display_name", weapon_id))),
		get_weapon_stat("ranged_damage"), bonus_text, get_active_cooldown_seconds(),
		get_stat("crit_chance"), get_stat("crit_damage"), int(get_stat("projectile_count")),
		get_attack_range(), get_spread_angle(), get_projectile_speed(),
		get_load_cost(), _attached_item_instances.size(), get_attachment_slot_count(),
		L10n.source(str(weapon_data.get("description", "")))]
	return stats + "\n" + _build_attachment_icons_text()
