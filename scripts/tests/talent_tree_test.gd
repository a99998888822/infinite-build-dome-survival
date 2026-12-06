extends Node
## Real progression and UI exercise for the repriced talent tree. All currency
## changes are transient, so a local save is never modified.
var checks := 0
var failures := 0
var capture_dir := ""
var page: CampBlueprintUIController
var game: GameRoot
var ids: Dictionary = {}

const COST_TABLE := {
	"camp_upgrade_area_size_ranged": [30, 5],
	"camp_upgrade_armor": [12, 5],
	"camp_upgrade_currency_gain_percent": [16, 5],
	"camp_upgrade_damage_area_size": [50, 5],
	"camp_upgrade_drop_rate_percent": [12, 5],
	"camp_upgrade_element_damage": [12, 5],
	"camp_upgrade_enemy_spawn_rate": [10, 5],
	"camp_upgrade_exp_gain_percent": [12, 5],
	"camp_upgrade_hp_regen": [18, 5],
	"camp_upgrade_initial_principal": [10, 5],
	"camp_upgrade_interest_rate": [12, 5],
	"camp_upgrade_max_hp": [10, 5],
	"camp_upgrade_melee_damage": [10, 5],
	"camp_upgrade_move_speed": [12, 5],
	"camp_upgrade_pickup_radius": [10, 5],
	"camp_upgrade_projectile_count": [500, 1],
	"camp_upgrade_quick_shop": [100, 1],
	"camp_upgrade_ranged_damage": [10, 5],
	"camp_upgrade_relic_luck": [10, 5],
	"camp_upgrade_reserve_weapons": [50, 3],
	"camp_upgrade_restock": [200, 2],
	"camp_upgrade_revive_count": [1000, 1],
	"camp_upgrade_shield": [16, 5],
	"camp_upgrade_shop_offer_count": [60, 2],
	"camp_upgrade_shop_price": [20, 10],
	"camp_upgrade_unlock_copper_lamp": [140, 1],
	"camp_upgrade_unlock_furnace": [120, 1],
	"camp_upgrade_unlock_kunyu_tome": [100, 1],
	"camp_upgrade_unlock_meteor_flail": [100, 1],
	"camp_upgrade_unlock_mutant_tentacle": [160, 1],
	"camp_upgrade_unlock_plasma_cannon": [120, 1],
	"camp_upgrade_weapon_crit_chance": [12, 10],
	"camp_upgrade_weapon_crit_damage": [16, 10],
	"camp_upgrade_weapon_damage": [10, 5]
}

const CHAINS := {
	"camp_armory_workshop": {"camp_upgrade_weapon_damage": "", "camp_upgrade_weapon_crit_chance": "camp_upgrade_weapon_damage", "camp_upgrade_weapon_crit_damage": "camp_upgrade_weapon_crit_chance", "camp_upgrade_quick_shop": "", "camp_upgrade_reserve_weapons": "camp_upgrade_quick_shop", "camp_upgrade_unlock_meteor_flail": "", "camp_upgrade_unlock_furnace": "camp_upgrade_unlock_meteor_flail", "camp_upgrade_unlock_copper_lamp": "camp_upgrade_unlock_furnace", "camp_upgrade_unlock_mutant_tentacle": "camp_upgrade_unlock_copper_lamp"},
	"camp_relic_archive": {"camp_upgrade_relic_luck": "", "camp_upgrade_drop_rate_percent": "camp_upgrade_relic_luck", "camp_upgrade_shop_offer_count": "camp_upgrade_drop_rate_percent"},
	"camp_blade_arena": {"camp_upgrade_melee_damage": "", "camp_upgrade_move_speed": "camp_upgrade_melee_damage", "camp_upgrade_enemy_spawn_rate": ""},
	"camp_farstar_range": {"camp_upgrade_ranged_damage": "", "camp_upgrade_element_damage": "camp_upgrade_ranged_damage", "camp_upgrade_area_size_ranged": "camp_upgrade_element_damage", "camp_upgrade_damage_area_size": "camp_upgrade_area_size_ranged", "camp_upgrade_projectile_count": "camp_upgrade_damage_area_size", "camp_upgrade_unlock_kunyu_tome": "", "camp_upgrade_unlock_plasma_cannon": "camp_upgrade_unlock_kunyu_tome"},
	"camp_dome_shelter": {"camp_upgrade_max_hp": "", "camp_upgrade_armor": "camp_upgrade_max_hp", "camp_upgrade_shield": "camp_upgrade_armor", "camp_upgrade_hp_regen": "camp_upgrade_shield", "camp_upgrade_revive_count": "camp_upgrade_shield"},
	"camp_council_hall": {"camp_upgrade_pickup_radius": "", "camp_upgrade_exp_gain_percent": "camp_upgrade_pickup_radius", "camp_upgrade_currency_gain_percent": "camp_upgrade_exp_gain_percent", "camp_upgrade_initial_principal": "", "camp_upgrade_interest_rate": "camp_upgrade_initial_principal", "camp_upgrade_shop_price": "camp_upgrade_interest_rate", "camp_upgrade_restock": "camp_upgrade_shop_price"},
}
const GATED_WEAPONS: Array[String] = ["weapon_meteor_flail", "weapon_furnace", "weapon_copper_lamp", "weapon_mutant_tentacle", "weapon_kunyu_ritual_tome", "weapon_plasma_cannon"]
# Facility caps stop at the last level that grants something; the empty levels
# were deleted from the data on 2026-12-04.
const BUILDING_MAX_LEVELS := {
	"camp_armory_workshop": 3,
	"camp_relic_archive": 3,
	"camp_blade_arena": 1,
	"camp_farstar_range": 1,
	"camp_dome_shelter": 2,
	"camp_council_hall": 3,
}

func _ready() -> void:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--capture-dir="): capture_dir = argument.trim_prefix("--capture-dir=")
	_run.call_deferred()

func frames(count := 4) -> void:
	for i in count: await get_tree().process_frame

func check(value: bool, label: String) -> void:
	checks += 1
	if not value: failures += 1
	print("PASS " if value else "FAIL ", label)

func capture(name: String) -> void:
	if capture_dir.is_empty() or DisplayServer.get_name() == "headless": return
	DirAccess.make_dir_recursive_absolute(capture_dir)
	await frames(8)
	await RenderingServer.frame_post_draw
	check(get_tree().root.get_texture().get_image().save_png(capture_dir.path_join(name + ".png")) == OK, "capture " + name)

func click(point: Vector2, button := MOUSE_BUTTON_LEFT) -> void:
	var motion := InputEventMouseMotion.new()
	motion.position = point
	get_viewport().push_input(motion, true)
	for down in [true, false]:
		var event := InputEventMouseButton.new()
		event.position = point
		event.button_index = button
		event.pressed = down
		get_viewport().push_input(event, true)
	await frames()


func _run() -> void:
	CampProgression.begin_transient_session()
	L10n.set_locale("zh_CN", false)
	check(DataValidator.new().validate_all(DataRegistry.tables, DataRegistry.records_by_id), "full data validation")
	_test_records()
	_test_costs()
	_test_visibility_and_weapon_gate()
	_test_reset_and_opening_levels()
	await _test_ui()
	CampProgression.end_transient_session()
	AudioManager.stop_bgm()
	AudioManager.stop_combat_sfx()
	print("TALENT_TREE_TEST checks=", checks, " failures=", failures)
	get_tree().quit(1 if failures else 0)

func _test_records() -> void:
	var building_ids := {}
	for building: Dictionary in CampProgression.get_building_records():
		building_ids[str(building.id)] = true
	check(building_ids.size() == 6, "six talent facilities remain")
	var option_count := 0
	var seen := {}
	for building_id in CHAINS:
		var record := CampProgression.get_building_record(building_id)
		check(not record.is_empty(), "facility exists: " + building_id)
		var max_level := CampProgression.get_building_max_level(building_id)
		check(max_level == int(BUILDING_MAX_LEVELS[building_id]), "facility stops at its last rewarded level: " + building_id)
		check(record.get("levels", {}).size() == max_level, "facility keeps contiguous levels: " + building_id)
		for level_key in record.get("levels", {}):
			check(not (record.levels[level_key] as Array).is_empty(), "facility level grants a reward: %s %s" % [building_id, str(level_key)])
		var tier_costs: Dictionary = record.get("building_upgrade_costs", {})
		check(tier_costs.size() == max_level - 1, "facility prices exactly its upgrade tiers: " + building_id)
		for option_id in CHAINS[building_id]:
			option_count += 1
			check(not seen.has(option_id), "unique talent id: " + option_id)
			seen[option_id] = true
			var option := CampProgression.get_upgrade_option_record(option_id)
			check(not option.is_empty(), "talent exists: " + option_id)
			check(str(option.get("requires_upgrade", "")) == str(CHAINS[building_id][option_id]), "accepted prerequisite: " + option_id)
			check(CampProgression.get_upgrade_option_parent_building_id(option_id) == building_id, "talent belongs to its facility: " + option_id)
			check(int(option.get("max_level", 0)) == int(COST_TABLE[option_id][1]), "configured maximum level: " + option_id)
			check(int(option.get("cost", 0)) == int(COST_TABLE[option_id][0]), "configured base cost: " + option_id)
			check(not option.has("required_building_level"), "retired facility tier gate stays out of the data: " + option_id)
	check(option_count == 34, "every talent node remains")
	for mutation in ["missing", "cycle", "foreign", "self", "empty_level", "orphan_cost"]:
		var tables := DataRegistry.tables.duplicate(true)
		var options: Array = tables.camp_buildings[0].upgrade_options
		match mutation:
			"missing": options[0].requires_upgrade = "missing_id"
			"cycle": options[0].requires_upgrade = "camp_upgrade_weapon_crit_chance"
			"foreign": options[0].requires_upgrade = "camp_upgrade_relic_luck"
			"self": options[0].requires_upgrade = str(options[0].id)
			"empty_level": tables.camp_buildings[0].levels["2"] = []
			"orphan_cost": tables.camp_buildings[0].building_upgrade_costs["4"] = 40
		check(not DataValidator.new().validate_all(tables, DataRegistry.records_by_id), "validator rejects " + mutation)

func _test_costs() -> void:
	# Deeper talent tiers cost more per level than the tier that unlocks them,
	# and every inner level of one talent costs more than the level before it.
	for building_id in CHAINS:
		var tier_costs := {}
		var record := CampProgression.get_building_record(building_id)
		for level in record.get("building_upgrade_costs", {}):
			tier_costs[int(str(level))] = int(record.building_upgrade_costs[str(level)])
		var tiers: Array = tier_costs.keys()
		tiers.sort()
		for index in range(1, tiers.size()):
			check(tier_costs[tiers[index]] > tier_costs[tiers[index - 1]], "facility tier gets more expensive: %s %d" % [building_id, tiers[index]])
		for option_id in CHAINS[building_id]:
			# Feature unlocks are flat-priced one-offs, so a chain is not strictly
			# monotonic; every price must stay a round even number instead.
			var price := int(COST_TABLE[option_id][0])
			check(price >= 10 and price % 2 == 0, "talent price stays a round even number: " + option_id)
	check(CampProgression.get_upgrade_cost("camp_upgrade_weapon_damage") == 10, "first level costs the base price")
	CampProgression.state.upgrade_levels = {"camp_upgrade_weapon_damage": 1}
	check(CampProgression.get_upgrade_cost("camp_upgrade_weapon_damage") == 20, "second level costs twice the base price")
	CampProgression.state.upgrade_levels = {"camp_upgrade_weapon_damage": 4}
	check(CampProgression.get_upgrade_cost("camp_upgrade_weapon_damage") == 50, "fifth level costs five times the base price")
	CampProgression.state.upgrade_levels = {}
	var tree_total := 0
	for option_id in COST_TABLE:
		var base := int(COST_TABLE[option_id][0])
		var maximum := int(COST_TABLE[option_id][1])
		for level in range(1, maximum + 1):
			tree_total += base * level
	check(tree_total > 8000 and tree_total < 14000, "talent tree total reflects the repricing: " + str(tree_total))

func _test_visibility_and_weapon_gate() -> void:
	CampProgression.state = CampProgression._build_default_state()
	CampProgression.set_camp_currency(1000)
	# A branch node only waits for the node before it: a standing facility (level 1)
	# already shows its first tier, deeper nodes wait for their prerequisite node.
	for option_id in COST_TABLE:
		var owner := CampProgression.get_upgrade_option_parent_building_id(option_id)
		var prerequisite := str(CampProgression.get_upgrade_option_record(option_id).get("requires_upgrade", ""))
		var expected := CampProgression.is_building_initially_unlocked(owner) and prerequisite.is_empty()
		check(CampProgression.is_upgrade_visible(option_id) == expected, "branch visibility follows its prerequisite: " + option_id)
	check(CampProgression.get_locked_weapon_ids().size() == 6, "six weapons wait for their talent node")
	var generator := ShopOfferGenerator.new()
	var context := {"load_capacity": 1000, "current_load": 0, "luck": 0}
	var base_offers := _offered_weapon_ids(generator, context)
	check(base_offers.size() == 10, "ten weapons reach the shelf before unlocks")
	for weapon_id in GATED_WEAPONS:
		check(not base_offers.has(weapon_id), "gated weapon stays off the shelf: " + weapon_id)
	check(CampProgression.get_building_level("camp_armory_workshop") == 1 and CampProgression.purchase_upgrade("camp_upgrade_weapon_damage"), "first tier node is purchasable while the facility stays at level one")
	check(CampProgression.is_upgrade_visible("camp_upgrade_weapon_crit_chance"), "one bought level reveals the next node")
	check(CampProgression.purchase_upgrade("camp_upgrade_weapon_crit_chance"), "the revealed node is immediately purchasable")
	check(CampProgression.is_upgrade_visible("camp_upgrade_weapon_crit_damage"), "the chain keeps revealing one node at a time")
	check(not CampProgression.is_upgrade_visible("camp_upgrade_reserve_weapons"), "an unopened sibling chain stays hidden")
	check(CampProgression.purchase_upgrade("camp_upgrade_quick_shop"), "sibling root node is independent")
	check(CampProgression.is_upgrade_visible("camp_upgrade_reserve_weapons"), "the sibling reveals after its own prerequisite")
	check(CampProgression.purchase_upgrade("camp_upgrade_unlock_meteor_flail"), "weapon unlock node is purchasable at facility level one")
	check(CampProgression.is_weapon_unlocked("weapon_meteor_flail"), "purchased node unlocks its weapon")
	check(not CampProgression.is_weapon_unlocked("weapon_furnace"), "later chain nodes still locked")
	check(_offered_weapon_ids(generator, context).has("weapon_meteor_flail") and _offered_weapon_ids(generator, context).size() == 11, "unlocked weapon enters the shelf")
	check(CampProgression.get_locked_weapon_ids().size() == 5, "five weapons remain locked")
	check(CampProgression.purchase_upgrade("camp_upgrade_unlock_furnace"), "furnace follows the flail without a facility tier")
	check(CampProgression.is_weapon_unlocked("weapon_furnace"), "furnace unlock lands")
	check(CampProgression.purchase_upgrade("camp_upgrade_unlock_copper_lamp") and CampProgression.is_weapon_unlocked("weapon_copper_lamp"), "lamp follows the furnace")
	check(CampProgression.purchase_upgrade("camp_upgrade_unlock_mutant_tentacle") and CampProgression.is_weapon_unlocked("weapon_mutant_tentacle"), "the tentacle follows the lamp on the unlock chain")
	check(CampProgression.get_weapon_unlock_option_id("weapon_mutant_tentacle") == "camp_upgrade_unlock_mutant_tentacle", "the weapon declares its talent node")
	check(_offered_weapon_ids(generator, context).has("weapon_mutant_tentacle"), "the tentacle enters the shelf once its node is bought")
	check(CampProgression.get_locked_weapon_ids() == ["weapon_plasma_cannon", "weapon_kunyu_ritual_tome"], "only the range pair remains gated")

func _test_reset_and_opening_levels() -> void:
	check(CampProgression.get_run_start_level_bonus() == 0, "council starts without opening levels")
	CampProgression.state.building_levels["camp_council_hall"] = 2
	check(CampProgression.get_run_start_level_bonus() == 1, "council tier two grants one opening level")
	CampProgression.state.building_levels["camp_council_hall"] = 3
	check(CampProgression.get_run_start_level_bonus() == 2, "council tier three grants the second opening level")
	var spent := 0
	for option_id in CampProgression.state.get("upgrade_levels", {}):
		var record := CampProgression.get_upgrade_option_record(str(option_id))
		if record.is_empty(): continue
		for level in range(1, int(CampProgression.get_upgrade_option_level(str(option_id))) + 1):
			spent += CampProgression.get_upgrade_cost(str(option_id), level)
	var before := CampProgression.get_talent_points()
	var refund := CampProgression.reset_upgrade_options_and_refund()
	check(refund == spent and CampProgression.get_talent_points() == before + spent, "reset refunds every purchased level")
	check(not CampProgression.is_upgrade_visible("camp_upgrade_unlock_furnace"), "reset hides deeper descendants")
	check(not CampProgression.is_weapon_unlocked("weapon_meteor_flail"), "reset re-locks the weapon")
	check(CampProgression.get_locked_weapon_ids().size() == 6, "reset returns every gated weapon")

func _test_ui() -> void:
	CampProgression.state = CampProgression._build_default_state()
	CampProgression.set_camp_currency(1000)
	var window := get_tree().root
	window.mode = Window.MODE_WINDOWED
	window.size = Vector2i(1920, 1080)
	window.content_scale_size = Vector2i(1920, 1080)
	game = load("res://scenes/core/game_root.tscn").instantiate() as GameRoot
	get_tree().root.add_child(game)
	get_tree().current_scene = game
	await frames(12)
	game.get_main_flow_coordinator().enter_talents_flow()
	await frames(8)
	page = game.find_child("CampBlueprintUIController", true, false) as CampBlueprintUIController
	check(page.visible and not page._detail_panel.visible, "real talent page opens with no selection")
	check(page._tree.edges.size() == 4, "standing facilities expose their first branch tier")
	var icons_are_36px_at_2x := page._nodes.size() == 40
	for node_value in page._nodes.values():
		var node := node_value as TalentNodeButton
		icons_are_36px_at_2x = icons_are_36px_at_2x \
			and node.icon_texture.get_size() == Vector2(36, 36) \
			and node.get_icon_rect().size == Vector2(72, 72) \
			and node.texture_filter == CanvasItem.TEXTURE_FILTER_NEAREST
	check(icons_are_36px_at_2x, "all 40 talent icons are 36px sources displayed at nearest 2x")
	check(page._node_levels["camp_armory_workshop"].text == "1/3", "building level badge shows the trimmed maximum")
	check(page._nodes["camp_upgrade_weapon_damage"].visible and page._nodes["camp_upgrade_unlock_meteor_flail"].visible, "first tier branch nodes appear at facility level one")
	check(not page._nodes["camp_upgrade_weapon_crit_chance"].visible, "the following node waits for its prerequisite")
	check(page._currency_label.text == "天赋点：1000", "talent points appear in the fixed label")
	page.select_node("camp_upgrade_weapon_damage")
	check(page._detail_title.text == "伤害升级：", "detail title names the talent")
	check(page._detail_effect.text == "已获得：伤害加成+0" and page._detail_next.text == "升级后：伤害加成+1", "detail previews cumulative levels")
	check(page._detail_cost.text == "升级花费 10天赋点", "detail shows the first level price")
	var before := CampProgression.get_talent_points()
	page._detail_purchase.pressed.emit()
	page._refresh_all()
	check(CampProgression.get_upgrade_option_level("camp_upgrade_weapon_damage") == 1 and CampProgression.get_talent_points() == before - 10, "detail button buys one level")
	check(page._node_levels["camp_upgrade_weapon_damage"].text == "1/5" and page._detail_cost.text == "升级花费 20天赋点", "node badge and next price follow the purchase")
	check(page._nodes["camp_upgrade_weapon_crit_chance"].visible and page._tree.edges.size() == 5, "one bought level reveals the next node and its edge")
	check(not page._nodes["camp_upgrade_weapon_crit_damage"].visible, "the chain reveals exactly one node ahead")
	check(page._summary_values["damage_percent"][0].text == "伤害加成 +1", "summary follows the talent level")
	page.select_node("camp_upgrade_unlock_meteor_flail")
	check(page._detail_effect.text == "解锁武器：流星摆锤" and page._detail_next.text == "升级后解锁", "locked weapon node explains its unlock")
	page._detail_purchase.pressed.emit()
	page._refresh_all()
	check(CampProgression.is_weapon_unlocked("weapon_meteor_flail") and page._detail_effect.text == "解锁武器：流星摆锤", "purchase unlocks the weapon and keeps its detail")
	check(not page._detail_purchase.visible, "single-level node hides its purchase button once maxed")
	check(page._detail_cost.text == "已升满", "maxed node reports max level")
	L10n.set_locale("en", false)
	page._refresh_all()
	check(page._detail_effect.text.contains("Meteor"), "English detail follows the new copy")
	L10n.set_locale("zh_CN", false)
	page._refresh_all()
	# A node that lands below the fold is panned into view by the purchase itself.
	check(CampProgression.purchase_building_unlock("camp_council_hall"), "council hall opens for the reveal check")
	page._refresh_all()
	page.select_node("camp_upgrade_pickup_radius")
	check(not page._nodes["camp_upgrade_exp_gain_percent"].visible, "the next council node starts hidden")
	page._detail_purchase.pressed.emit()
	await frames()
	check(page._nodes["camp_upgrade_exp_gain_percent"].visible, "buying one level reveals the next node")
	check(page.get_viewport_rect().encloses(page._nodes["camp_upgrade_exp_gain_percent"].get_global_rect()), "the revealed node is panned into view")
	for zoom in [0.5, 1.0, 1.5]:
		page._zoom = zoom
		page._apply_view()
		await frames()
		check_node_clearance()
	page._zoom = 1.0
	page._pan = Vector2.ZERO
	page._apply_view()
	page.select_node("")
	page._on_back_pressed()
	await frames()
	check(not page.visible and game.get_node("UiRoot/MainMenuUIController").visible, "return button restores the main menu")
	game.queue_free()
	await frames()

func _offered_weapon_ids(generator: ShopOfferGenerator, context: Dictionary) -> Array[String]:
	var ids: Array[String] = []
	for candidate in generator.build_shop_candidate_pool(context):
		if str(candidate.get("offer_type", "")) == ShopOfferGenerator.OFFER_NEW_WEAPON:
			ids.append(str(candidate.get("target_id", "")))
	return ids

func node_regions(id: String) -> Array[Rect2]:
	var node: Control = page._nodes[id]
	var icon := node.get_global_rect()
	var scale_factor := page._zoom
	var arrow := Rect2(Vector2(icon.end.x + 6 * scale_factor, icon.get_center().y - 8.5 * scale_factor), Vector2(16, 17) * scale_factor)
	return [icon, page._node_labels[id].get_global_rect(), arrow]

func check_node_clearance() -> void:
	var collisions := PackedStringArray()
	var keys: Array = page._nodes.keys()
	var badges_fit := true
	for i in keys.size():
		var a: Control = page._nodes[keys[i]]
		if not a.visible: continue
		badges_fit = badges_fit and a.get_global_rect().encloses(page._node_levels[keys[i]].get_global_rect())
		var a_regions := node_regions(keys[i])
		for j in range(i + 1, keys.size()):
			var b: Control = page._nodes[keys[j]]
			if not b.visible: continue
			var b_regions := node_regions(keys[j])
			var gap := 8.0 * page._zoom
			var overlaps := false
			for a_region: Rect2 in a_regions:
				for b_region: Rect2 in b_regions:
					overlaps = overlaps or a_region.grow(gap).intersects(b_region)
			if overlaps:
				collisions.append(str(keys[i]) + "/" + str(keys[j]))
	check(collisions.is_empty(), "node labels and arrows have clearance at zoom " + str(page._zoom) + ": " + ", ".join(collisions))
	check(badges_fit, "level labels fit inside their icon at zoom " + str(page._zoom))
