extends RefCounted
class_name GoblinSpecialTrades
## Quotes are read-only. Accepted transactions are run by GoblinTradeSystem once.


static func weapon_quote(weapon: WeaponInstance, player: PlayerController, multiplier: float) -> Dictionary:
	if weapon == null or player == null: return {}
	var service := InventoryTradeService.new()
	var humanity := player.get_stat("humanity")
	var quote := service.quote_weapon(weapon, humanity)
	var attached := weapon.get_attached_item_instances().duplicate(true)
	var items: Array[Dictionary] = []
	for item in attached:
		var owned := player.item_inventory.find_item(str(item.get("item_instance_id", "")))
		if owned.is_empty() or str(owned.get("equipped_weapon_id", "")) != weapon.weapon_id: return {}
		items.append(owned)
	var value := int(quote.cost_basis.total_cost)
	for item in items: value += service.item_cost(item)
	var amount := floori(float(value) * multiplier * float(HumanityEconomy.get_multipliers(humanity).sale))
	return {"weapon_id": weapon.weapon_id, "instance_id": weapon.instance_id, "amount": amount, "total_cost": value,
		"weapon_name": str(quote.display_name), "items": items,
		"fingerprint": [weapon.instance_id, weapon.level, weapon.battle_title.duplicate(true),
			weapon.trade_base_basis, weapon.trade_upgrade_basis.duplicate(true), weapon.trade_upgrade_sources.duplicate(true), attached, items, humanity]}


static func best_weapon_quotes(loadout: WeaponLoadout, player: PlayerController, damage: Dictionary, multiplier: float) -> Array[Dictionary]:
	var quotes: Array[Dictionary] = []
	if loadout == null or loadout.get_weapon_instances().size() < 2: return quotes
	var highest := 0
	for weapon in loadout.get_weapon_instances():
		var dealt := int(damage.get(weapon.weapon_id, 0))
		if dealt <= 0 or dealt < highest: continue
		if dealt > highest:
			highest = dealt
			quotes.clear()
		var quote := weapon_quote(weapon, player, multiplier)
		if int(quote.get("amount", 0)) > 0: quotes.append(quote)
	return quotes


static func accept_weapon(offer: Dictionary, player: PlayerController, finance: BattleFinanceSystem, loadout: WeaponLoadout) -> bool:
	if loadout == null or loadout.get_weapon_instances().size() < 2: return false
	var weapon := loadout.get_weapon_instance(str(offer.weapon_id))
	var current := weapon_quote(weapon, player, float(offer.price_multiplier))
	if current.is_empty() or current.fingerprint != offer.fingerprint or int(current.amount) != int(offer.amount): return false
	# All ownership checks happen before anything is removed or any signals fire.
	for item: Dictionary in current.items:
		if player.item_inventory.find_item(str(item.item_instance_id)) != item: return false
	var index := loadout.weapon_instances.find(weapon)
	loadout.take_weapon_for_trade(weapon.weapon_id)
	var removed := player.item_inventory.take_weapon_bundle_for_trade(weapon.weapon_id)
	if not finance.grant_trade_gold(int(offer.amount)):
		for item in removed: player.item_inventory.restore_traded_item(item)
		loadout.restore_traded_weapon(weapon, index)
		return false
	loadout.finish_weapon_removal(weapon)
	player.item_inventory.items_changed.emit()
	return true
