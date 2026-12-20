extends WeaponInstance

const ID := "weapon_void_blade"
const ATTACK_RANGE := 480.0
const DAMAGE := 12.0
const COOLDOWN := 2.50
const CRIT_CHANCE := 5.0
const CRIT_MULTIPLIER := 1.50
const SPREAD := 12.0
const SPEED := 800.0
const ARROW = preload("res://scripts/weapons/program_wooden_arrow.gd")

var plan: RefCounted
var crit_chance := CRIT_CHANCE


func set_program_cards(multiplier: float) -> void:
	_attached_item_instances.assign([
		{"item_instance_id": "spell_crit", "display_name": "蓄势", "load_cost": 2,
			"icon": "res://assets/ui/icons/augmentations/guaranteed_spell_crit-32.png",
			"description": "令下一个法术必定暴击，造成双倍法术伤害。"},
		{"item_instance_id": "chain_lightning", "display_name": "闪电链", "load_cost": 3,
			"icon": "res://assets/ui/icons/augmentations/scroll_electric_spark.png",
			"description": "链接另一敌人，对两端造成 %.0f%% 雷伤，随后从链接目标继续执行。" % (multiplier * 100.0)},
		{"item_instance_id": "terminal_echo", "display_name": "终局回响", "load_cost": 2,
			"icon": "res://assets/ui/icons/augmentations/terminal_echo-32.png",
			"description": "命中或飞到最大射程时，回调首个主动法术并保留其修饰。"},
	])


func build_full_stats_text() -> String:
	var bonus := owner_player.get_stat("ranged_damage")
	var bonus_text := ("+" if bonus >= 0.0 else "") + str(roundi(bonus))
	var stats := ("木质弓箭\n类型：远程\n伤害：%.0f%s\n冷却：%.2fs\n暴击率：%.0f%%\n暴击伤害：%.0f%%"
		+ "\n投射物数量：1\n攻击距离：%.0f\n散射角度：%.0f°\n投射物飞行速度：%.0f"
		+ "\n后坐力：0\n负载：%d\n附魔槽：%d/3\n描述：发射木箭，受100%%远程伤害加成。") % [
		DAMAGE, bonus_text, COOLDOWN, crit_chance, CRIT_MULTIPLIER * 100.0,
		ATTACK_RANGE, SPREAD, SPEED, get_load_cost(), _attached_item_instances.size()]
	return stats + "\n" + _build_attachment_icons_text()


func launch(parent: Node2D, player: PlayerController, point: Vector2, spread: bool) -> Node2D:
	var random := RandomNumberGenerator.new()
	random.seed = randi()
	var direction := player.global_position.direction_to(point)
	if direction.is_zero_approx():
		direction = Vector2.RIGHT if player.facing_right else Vector2.LEFT
	if spread:
		direction = direction.rotated(deg_to_rad(random.randf_range(-SPREAD * 0.5, SPREAD * 0.5)))
	var base_damage := (DAMAGE + player.get_stat("ranged_damage")) * (1.0 + player.get_stat("damage_percent") / 100.0)
	var critical := random.randf() * 100.0 < crit_chance
	var event := DamageEvent.create({
		"source_player": player, "source_weapon_id": ID, "damage_kind": "ranged",
		"original_damage": roundi(base_damage), "is_critical": critical,
		"damage": maxi(1, roundi(base_damage * (CRIT_MULTIPLIER if critical else 1.0))),
	})
	var arrow := ARROW.new()
	parent.add_child(arrow)
	arrow.launch(player.global_position, direction, ATTACK_RANGE, SPEED, event, base_damage, plan, random)
	player.play_weapon_action(ID, null, 0.0, direction)
	return arrow
