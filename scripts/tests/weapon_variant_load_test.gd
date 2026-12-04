extends "res://scripts/tests/active_attack_revision_test.gd"


func _run() -> void:
	CampProgression.begin_transient_session()
	await fixture("weapon_void_blade", [])
	var loadout := WeaponLoadout.new()
	host.add_child(loadout)
	check(loadout.initialize(player), "empty loadout initializes")
	var inventory := player.item_inventory
	for id in ["scroll_might", "scroll_wisdom", "scroll_precision", "scroll_lethality", "scroll_haste", "scroll_pierce"]:
		check(ItemInventory.get_load_cost({"base_item_id": id}) == 2, id + " has approved load")
	var generator := ShopOfferGenerator.new()
	var context := {"load_capacity": 100, "unlocked_weapon_ids": ["weapon_void_blade"]}
	seed(67)
	var offer: Dictionary = {}
	for attempt in 300:
		for candidate in generator.build_shop_candidate_pool(context):
			if candidate.offer_type == ShopOfferGenerator.OFFER_NEW_WEAPON and candidate.weapon_variant.attachment_slots == 2 and candidate.weapon_variant.initial_attachment_id == "scroll_split":
				offer = candidate
				break
		if not offer.is_empty():
			break
	check(not offer.is_empty(), "two-slot bow can roll with split")
	if not offer.is_empty():
		var variant: Dictionary = offer.weapon_variant
		var bow_id := str(offer.target_id)
		check(inventory.get_item_count() == 0 and offer.load_cost == variant.base_load_cost + 6, "preview includes preinstalled split without creating an item")
		var summary := ShopOfferGenerator.get_weapon_variant_summary(offer)
		check(summary.contains(str(offer.load_cost)) and summary.contains("1/2") and summary.contains(L10n.record_text(DataRegistry.get_record("augmentations", "scroll_split"), "display_name")), "offer summary shows exact load, occupied slots and enchantment")
		check(loadout.can_add_weapon(bow_id, variant) and loadout.try_buy_weapon(bow_id, variant), "purchase preserves offer")
		var bow := loadout.get_weapon_instance(bow_id)
		if bow != null:
			check(loadout.get_total_load_cost() == int(offer.load_cost) and bow.get_attachment_slot_count() == 2, "actual load and slots match preview")
			check(bow.has_effect("split") and inventory.get_equipped_items_for_weapon(bow_id).size() == 1, "first slot is a real equipped split instance")
			check(int(DataRegistry.get_record("weapons", bow_id).attachment_slots) == 1, "variant does not mutate base weapon")
			check(bow.make_cast_copy().get_load_cost() == int(offer.load_cost), "cast copy retains instance load")
			player.modifier_stack.set_base_stat("load_capacity", int(offer.load_cost) + 2)
			var split := inventory.add_item_from_base("scroll_split")
			var might := inventory.add_item_from_base("scroll_might")
			check(not loadout.attach_item_to_weapon(bow_id, str(split.item_instance_id)), "attachment cannot exceed remaining load")
			check(loadout.attach_item_to_weapon(bow_id, str(might.item_instance_id)), "a fitting attachment consumes remaining load")
			GameGlobal.set_runtime_flag("main_flow_state", MainFlowCoordinator.STATE_FINANCE_POPUP)
			check(not loadout.request_manual_attachment_replacement(bow_id, str(split.item_instance_id), 1), "replacement uses the net load delta")
			check(not loadout.detach_item_from_weapon(bow_id, str(might.item_instance_id)).is_empty() and loadout.get_total_load_cost() == int(offer.load_cost), "detaching restores load")
			var reserve_variant := {"base_load_cost": 20, "attachment_slots": 2, "initial_attachment_id": "scroll_split"}
			check(not loadout.can_add_weapon("weapon_plasma_cannon", reserve_variant), "over-budget variant cannot be purchased without reserve space")
			loadout.reserve_capacity = 1
			check(loadout.try_buy_weapon("weapon_plasma_cannon", reserve_variant) and loadout.reserve_weapons.size() == 1, "purchase may go to reserve")
			check(not loadout.can_equip_reserve("weapon_plasma_cannon") and loadout.get_total_load_cost() == int(offer.load_cost), "reserve is inactive and retains its full activation cost")
			GameGlobal.set_runtime_flag("main_flow_state", "")
	CampProgression.end_transient_session()
	print("WEAPON_VARIANT_LOAD checks=", checks, " failures=", failures)
	get_tree().quit(1 if failures else 0)
