extends Node

var checks := 0
var failures := 0
var capture_dir := ""


func _ready() -> void:
	L10n.set_locale("zh_CN", false)
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--capture-dir="): capture_dir = arg.trim_prefix("--capture-dir=")
	_run.call_deferred()


func frames(count: int = 5) -> void:
	for index in count: await get_tree().process_frame


func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok: failures += 1
	print("PASS " if ok else "FAIL ", label)


func capture(name: String) -> void:
	if capture_dir.is_empty() or DisplayServer.get_name() == "headless": return
	DirAccess.make_dir_recursive_absolute(capture_dir)
	await frames()
	await RenderingServer.frame_post_draw
	check(get_tree().root.get_texture().get_image().save_png(capture_dir.path_join(name + ".png")) == OK, "capture " + name)


func find_button(root: Node, text: String) -> Button:
	for child in root.get_children():
		if child is Button and child.tr(child.text) == text: return child
		var nested := find_button(child, text)
		if nested != null: return nested
	return null


func check_talents() -> void:
	var stats: Dictionary = {}
	var count := 0
	for building in CampProgression.get_building_records():
		for option in building.get("upgrade_options", []):
			count += 1
			var stat_id := str(option.get("stat", ""))
			if stat_id.is_empty():
				continue
			# Two facilities may sell the same attribute; the id is the identity.
			if stats.has(stat_id):
				stats[stat_id].append(option.id)
			else:
				stats[stat_id] = [option.id]
	check(count == 34, "every talent node remains")
	check(stats.size() == 25, "unique purchasable attributes remain")
	check(stats.luck == ["camp_upgrade_relic_luck"] and stats.drop_rate_percent == ["camp_upgrade_drop_rate_percent"], "retain designated luck and drop-rate paths")
	check(stats.shop_offer_count_bonus == ["camp_upgrade_shop_offer_count"], "only the archive sells shop expansion")
	var old := {"currencies": {"camp_currency": 1234}, "upgrade_levels": {"camp_upgrade_relic_luck": 3}}
	for retired in CampProgression.RETIRED_UPGRADE_OPTIONS: old.upgrade_levels[retired] = 2
	var migrated := CampProgression._sanitize_state(old)
	# 12,600 refunded camp coins join the stored 1,234, then the retired balance
	# converts once at one percent into the new Talent Point field.
	check(int(migrated.currencies.talent_points) == 138 and not migrated.currencies.has("camp_currency"), "refunded and stored camp coins convert at one percent: 13834 -> 138")
	check(migrated.upgrade_levels == {"camp_upgrade_relic_luck": 3}, "retired levels removed and surviving talent level preserved")
	check(CampProgression._sanitize_state(migrated) == migrated, "reloading migrated save cannot refund twice")
	check(old.currencies.camp_currency == 1234 and old.upgrade_levels.size() == CampProgression.RETIRED_UPGRADE_OPTIONS.size() + 1, "migration does not mutate source save or backup")
	for level in [0, 1, 2]:
		var previous := {"currencies": {"camp_currency": 100}, "upgrade_levels": {"camp_upgrade_on_kill_heal": level}}
		var refunded := CampProgression._sanitize_state(previous)
		check(int(refunded.currencies.talent_points) == [1, 6, 16][level] and refunded.upgrade_levels.is_empty(), "removed survival talent refunds exactly the purchased levels: " + str(level))
	for retired in CampProgression.RETIRED_UPGRADE_OPTIONS:
		check(CampProgression.get_upgrade_option_record(retired).is_empty() and not CampProgression.can_purchase_upgrade(retired), "retired route cannot be repurchased: " + str(retired))
	var validator := DataValidator.new()
	check(validator.validate_all(DataRegistry.tables, DataRegistry.records_by_id), "current configuration passes full validation")
	var duplicate_tables := DataRegistry.tables.duplicate(true)
	var duplicate: Dictionary = duplicate_tables.camp_buildings[0].upgrade_options[0].duplicate(true)
	duplicate_tables.camp_buildings[-1].upgrade_options.append(duplicate)
	check(not validator.validate_all(duplicate_tables, DataRegistry.records_by_id)
		and validator.errors.any(func(message): return message.contains("Duplicate talent upgrade id")), "validator rejects duplicate talent ids across buildings")


func _run() -> void:
	CampProgression.begin_transient_session()
	check_talents()
	var window := get_tree().root
	window.mode = Window.MODE_WINDOWED
	window.size = Vector2i(1152, 768)
	window.content_scale_size = Vector2i(1152, 768)
	var game := load("res://scenes/core/game_root.tscn").instantiate() as GameRoot
	get_tree().root.add_child(game)
	get_tree().current_scene = game
	game.get_node("UiRoot/MainMenuUIController").hide()
	await frames(2)
	var flow := game.get_main_flow_coordinator()
	flow.enter_battle_selection("character_void_hunter", ["weapon_void_blade"])
	await frames()
	check(flow.confirm_character_selection(), "start real game for bank regression")
	await frames(8)
	var manager := flow._bound_wave_manager
	manager.set_process(false)
	manager.clear_enemies()
	manager.apply_gold_delta(5000, "test")
	var player := flow.get_bound_player()
	for relic_id in ["relic_steel_vault", "relic_quant_trading", "relic_hostile_takeover", "relic_merger_reorg"]:
		player.add_relic(relic_id)
	flow.finish_current_wave()
	await frames(12)
	var popup := game.find_child("FinancePopup", true, false) as FinancePopup
	check(popup != null and popup.visible, "actual finance panel opens")
	for count in range(1, 4):
		check(player.add_relic("relic_flyer_ad"), "acquire flyer copy " + str(count))
		var free_payload := flow._build_shop_payload("free", 1)
		check(free_payload.offers.size() == 3, "uncommon flyers cannot expand shared reward choices")
		check(flow.request_shop_refresh().success, "refresh real paid shelf after flyer acquisition")
		await frames()
		check(popup.shop_grid.offers.size() == 3, "uncommon flyers cannot expand the paid shelf")
	check(not player.add_relic("relic_flyer_ad"), "flyer still rejects a fourth copy")
	check(player.add_relic("relic_perpetual_annuity_scroll"), "acquire the interest-only annuity scroll")
	check(flow._build_shop_payload("free", 1).offers.size() == 3, "annuity does not expand reward choices")
	check(flow.request_shop_refresh().success, "refresh shelf with the interest-only annuity")
	await frames()
	check(popup.shop_grid.offers.size() == 3, "annuity leaves the actual paid shelf at three")
	player.relic_system.remove_relic("relic_perpetual_annuity_scroll")
	check(player.add_relic("relic_goblin_trade_charter"), "acquire mythic shop-expansion charter")
	check(flow._build_shop_payload("free", 1).offers.size() == 4, "charter adds one shared reward choice")
	check(popup.shop_grid.offers.size() == 3, "acquisition does not replace previously generated shelf")
	check(flow.request_shop_refresh().success, "refresh paid shelf after acquiring charter")
	await frames()
	check(popup.shop_grid.offers.size() == 4, "charter expands the actual paid shelf to four")
	check(player.add_relic("relic_goblin_trade_charter"), "charter accepts a second copy")
	check(player.add_relic("relic_void_market_key"), "acquire legendary shop-expansion key")
	check(flow._build_shop_payload("free", 1).offers.size() == 6, "two charters and a key stack to six shared reward choices")
	check(flow.request_shop_refresh().success, "refresh paid shelf with both expansion relics")
	await frames()
	check(popup.shop_grid.offers.size() == 6, "two charters and a key expand the actual paid shelf to six")
	check(player.add_relic("relic_void_market_key"), "key accepts a second copy")
	check(flow._build_shop_payload("free", 1).offers.size() == 7, "two copies of each expansion relic provide seven shared reward choices")
	check(flow.request_shop_refresh().success, "refresh shelf with two copies of each expansion relic")
	await frames()
	check(popup.shop_grid.offers.size() == 7, "stacked expansion relics provide seven actual paid offers")
	player.relic_system.remove_relic("relic_goblin_trade_charter")
	player.relic_system.remove_relic("relic_goblin_trade_charter")
	check(flow._build_shop_payload("free", 1).offers.size() == 5, "two keys retain two extra choices after removing both charters")
	player.relic_system.remove_relic("relic_void_market_key")
	player.relic_system.remove_relic("relic_void_market_key")
	for count in 3: player.relic_system.remove_relic("relic_flyer_ad")
	check(flow.request_shop_refresh().success, "refresh shelf after removing the expansion relic")
	await frames()
	check(popup.shop_grid.offers.size() == 3, "removing both expansion relics restores the baseline paid shelf")
	var hud := game.find_child("HUD", true, false) as BattleHud
	hud._refresh_stats_drawer()
	check(hud._stat_value_labels.has("health_pack_heal_plus"), "health pickup bonus has a real attribute drawer row")
	check(hud._stat_value_labels.keys().all(func(id): return StatDefinitions.has_stat(str(id))), "drawer contains only current attributes")
	popup.amount_input.text = ""
	popup._choose_bank_action("deposit")
	await frames()
	check(popup.portrait.is_visible_in_tree(), "banker is visible before entering amount")
	var portrait_rect := popup.portrait.get_global_rect()
	await capture("bank_before_all")
	for label in ["1/4", "1/2", "全部"]:
		var quick := find_button(popup, label)
		check(quick != null, "quick amount button exists: " + label)
		quick.pressed.emit()
		await frames(10)
		check(popup._bank_preview.is_visible_in_tree() and popup.portrait.is_visible_in_tree(), "preview and banker coexist after " + label)
		check(popup.portrait.get_global_rect() == portrait_rect, "amount preview does not move or clip banker after " + label)
	check(popup.amount_input.text.to_int() == manager.get_current_gold(), "all button selects complete available balance")
	check(popup.portrait.get_global_rect().end.y <= popup._bank.get_global_rect().position.y, "portrait occupies pinned header outside form scrolling")
	await capture("bank_after_all")
	popup._bank.ensure_control_visible(popup.bank_confirm)
	await frames()
	check(popup.portrait.get_global_rect() == portrait_rect and popup.portrait.is_visible_in_tree(), "scrolling to confirmation keeps banker visible")
	var deposit := popup.amount_input.text.to_int()
	popup.bank_confirm.pressed.emit()
	await frames(10)
	check(manager.finance_system.manual_operation_used and manager.get_current_gold() == 0, "all deposit still completes normally")
	check(popup.portrait.is_visible_in_tree() and popup.portrait.expression in [3, 4], "successful deposit keeps visible banker reaction")
	check(int(manager.finance_system.last_manual_operation.get("amount", 0)) == deposit, "deposit amount is unchanged by layout")
	await capture("bank_after_deposit")
	# Compact layouts reserve a banker column across tabs and keep forms scrollable.
	window.size = Vector2i(660, 720)
	window.content_scale_size = Vector2i(660, 720)
	await frames(10)
	popup.set_safe_rect(Rect2(8, 70, 644, 630))
	popup._select_tab("bank")
	await frames()
	check(popup.portrait.is_visible_in_tree(), "tall compact bank shows portrait")
	popup._select_tab("shop")
	check(popup.portrait.is_visible_in_tree() and not popup._bank_header.get_global_rect().intersects(popup._shop.get_global_rect()), "compact shop keeps banker beside merchandise")
	popup.set_safe_rect(Rect2(8, 70, 644, 280))
	popup._select_tab("bank")
	await frames()
	check(popup.portrait.is_visible_in_tree() and popup._bank.visible and not popup._bank_header.get_global_rect().intersects(popup._bank.get_global_rect()), "short bank keeps portrait and scrollable form accessible")
	window.size = Vector2i(640, 360)
	window.content_scale_size = Vector2i(640, 360)
	await frames(10)
	for tab in ["bank", "shop", "enchant"]:
		popup._select_tab(tab)
		await frames()
		check(popup.portrait.is_visible_in_tree() and popup.main_panel.get_global_rect().encloses(popup.portrait.get_global_rect()), "small window retains banker in " + tab)
		await capture("bank_small_window_" + tab)

	flow.request_battle_utility("settings")
	flow.return_to_main_menu_from_settings()
	flow.confirm_battle_result()
	await frames()
	check(not popup.visible, "finance closes before returning to talents")
	window.size = Vector2i(1152, 768)
	window.content_scale_size = Vector2i(1152, 768)
	for building in CampProgression.get_building_records():
		CampProgression.state.building_levels[building.id] = CampProgression.get_building_max_level(building.id)
	CampProgression.state_changed.emit()
	flow.enter_talents_flow()
	await frames(15)
	var talents := game.find_child("CampBlueprintUIController", true, false) as CampBlueprintUIController
	talents.show_talents_page()
	talents._refresh_all()
	await frames()
	check(talents._summary_values.size() == 25, "actual talent summary includes all twenty-five attributes")
	await capture("talents_deduplicated")
	CampProgression.end_transient_session()
	game.queue_free()
	await frames()
	AudioManager.stop_combat_sfx()
	AudioManager.stop_bgm()
	AudioManager._bgm_player.stream = null
	await get_tree().create_timer(0.1).timeout
	print("FINANCE_TALENT_TEST checks=", checks, " failures=", failures)
	get_tree().quit(1 if failures else 0)
