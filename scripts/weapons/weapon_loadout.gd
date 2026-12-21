extends Node
class_name WeaponLoadout

signal weapon_equipped(weapon_id: String)
signal weapon_upgraded(weapon_id: String, level: int)
signal equip_failed(weapon_id: String, reason: String)
signal weapon_attachment_changed(weapon_id: String, item_instance_id: String)
signal loadout_changed
signal weapon_fired(weapon_id: String, count: int)

const PARTICLE_WORLD_SCRIPT = preload("res://scripts/effects/particle_world.gd")
const ATTACHABLE_ITEM_CATEGORIES: Array[String] = ["enchantment_scroll", "wizard_scroll"]
const PROGRAM_WEAPON_SCRIPT = preload("res://scripts/weapons/program_wooden_bow.gd")

var owner_player: PlayerController = null
var weapon_instances: Array[WeaponInstance] = []
var reserve_weapons: Array[WeaponInstance] = []
var reserve_capacity := 0
var active_combat_enabled := false
var program_casting := ProgramWeaponCasting.new()


func set_active_combat_enabled(enabled: bool) -> void:
	active_combat_enabled = enabled
	for weapon in weapon_instances:
		weapon.use_active_range_rules = enabled


func cast_weapon(weapon: WeaponInstance, _point: Vector2) -> bool:
	if not active_combat_enabled or weapon == null or not weapon.is_program_weapon():
		return false
	return program_casting.try_fire(self, weapon)


func get_weapon_cast_state(weapon: WeaponInstance) -> Dictionary:
	return program_casting.state_for(weapon)


func get_visual_root() -> Node:
	return _get_visual_root()


func _ready() -> void:
	add_to_group("weapon_loadout")


func initialize(player: PlayerController, _bank: BattleFinanceSystem = null) -> bool:
	for previous in get_owned_weapons():
		_clear_weapon_runtime(previous)
	program_casting.states.clear()
	owner_player = player
	weapon_instances.clear()
	reserve_weapons.clear()
	reserve_capacity = CampProgression.get_upgrade_option_level("camp_upgrade_reserve_weapons")
	if owner_player == null:
		push_error("[WeaponLoadout] missing owner player.")
		return false

	var start_slots: Dictionary = owner_player.character_data.get("start_weapon_slots", {})
	for weapon_id in owner_player.get_start_weapon_ids():
		var variant := {"attachment_slots": int(start_slots[weapon_id])} if start_slots.has(weapon_id) else {}
		if not _equip_weapon_internal(weapon_id, "equip", variant):
			if not MobileProfile.weapon_available(weapon_id):
				continue
			return false
	sanitize_for_platform()
	return true


func sanitize_for_platform() -> void:
	## Saves, replays and debug scripts can still carry a steering weapon that
	## the current platform cannot aim. Drop it before any runtime exists.
	if not MobileProfile.is_mobile():
		return
	var dropped := false
	for weapon: WeaponInstance in get_owned_weapons().duplicate():
		if MobileProfile.weapon_available(weapon.weapon_id):
			continue
		_clear_weapon_runtime(weapon)
		weapon_instances.erase(weapon)
		reserve_weapons.erase(weapon)
		dropped = true
		push_warning("[WeaponLoadout] dropped platform-unavailable weapon: %s" % weapon.weapon_id)
	if dropped:
		_notify_loadout_changed()


func equip_weapon(weapon_id: String) -> bool:
	return _equip_weapon_internal(weapon_id, "equip")


func try_buy_weapon(weapon_id: String, variant: Dictionary = {}) -> bool:
	return _equip_weapon_internal(weapon_id, "purchase", variant)


func remove_weapon(weapon_id: String) -> void:
	var removed := take_weapon_for_trade(weapon_id)
	if removed != null:
		finish_weapon_removal(removed)


func take_weapon_for_trade(weapon_id: String) -> WeaponInstance:
	var weapon := get_weapon_instance(weapon_id)
	if weapon != null:
		weapon_instances.erase(weapon)
		reserve_weapons.erase(weapon)
		_clear_weapon_runtime(weapon)
	return weapon


func restore_traded_weapon(weapon: WeaponInstance, index: int) -> void:
	if index < 0:
		reserve_weapons.append(weapon)
		return
	weapon_instances.insert(clampi(index, 0, weapon_instances.size()), weapon)


func finish_weapon_removal(weapon: WeaponInstance) -> void:
	if owner_player != null and owner_player.item_inventory != null:
		for item in weapon.get_attached_item_instances():
			owner_player.item_inventory.clear_equipped_weapon(str(item.get("item_instance_id", "")))
	_notify_loadout_changed()


func _notify_loadout_changed() -> void:
	if owner_player != null:
		var ids: Array[String] = []
		for weapon in weapon_instances:
			ids.append(weapon.weapon_id)
		owner_player.sync_relic_weapon_ids(ids)
	loadout_changed.emit()


func request_manual_attachment(weapon_id: String, item_instance_id: String) -> bool:
	if not can_edit_attachments():
		return false
	return attach_item_to_weapon(weapon_id, item_instance_id)


func request_manual_detachment(weapon_id: String, item_instance_id: String) -> Dictionary:
	if not can_edit_attachments():
		return {}
	return detach_item_from_weapon(weapon_id, item_instance_id)


func request_manual_attachment_move(weapon_id: String, item_instance_id: String, target_index: int) -> bool:
	if not can_edit_attachments():
		return false
	var weapon := get_weapon_instance(weapon_id)
	if weapon == null or not weapon.move_attachment_instance(item_instance_id, target_index):
		return false
	weapon_attachment_changed.emit(weapon_id, item_instance_id)
	return true


func request_manual_attachment_replacement(weapon_id: String, item_instance_id: String, target_index: int) -> bool:
	if not can_edit_attachments():
		return false
	if owner_player == null or owner_player.item_inventory == null:
		return false
	var weapon := get_weapon_instance(weapon_id)
	var inventory := owner_player.item_inventory
	var item := inventory.find_item(item_instance_id)
	if weapon == null or item.is_empty() or not str(item.get("equipped_weapon_id", "")).is_empty():
		return false
	if not ATTACHABLE_ITEM_CATEGORIES.has(str(item.get("category", ""))):
		return false
	if not can_afford_attachment(weapon, item, target_index):
		return false
	var replaced := weapon.replace_attachment_instance(target_index, item)
	if replaced.is_empty():
		return false
	if not inventory.replace_equipped_item(weapon_id, str(replaced.get("item_instance_id", "")), item_instance_id):
		weapon.replace_attachment_instance(target_index, replaced)
		return false
	weapon_attachment_changed.emit(weapon_id, item_instance_id)
	return true


func attach_item_to_weapon(weapon_id: String, item_instance_id: String) -> bool:
	if owner_player == null or owner_player.item_inventory == null:
		return false
	var weapon := get_weapon_instance(weapon_id)
	if weapon == null or not weapon.has_available_attachment_slot():
		return false
	var item := owner_player.item_inventory.find_item(item_instance_id)
	if item.is_empty():
		return false
	if not ATTACHABLE_ITEM_CATEGORIES.has(str(item.get("category", ""))):
		return false
	if not weapon.get_attachment_incompatibility(item).is_empty():
		return false
	if not can_afford_attachment(weapon, item):
		return false
	var equipped_weapon_id := str(item.get("equipped_weapon_id", ""))
	if equipped_weapon_id == weapon_id:
		return false
	var source_weapon: WeaponInstance = null
	var detached_source_item: Dictionary = {}
	if not equipped_weapon_id.is_empty() and equipped_weapon_id != weapon_id:
		source_weapon = get_weapon_instance(equipped_weapon_id)
		if source_weapon != null:
			detached_source_item = source_weapon.detach_item_instance(item_instance_id)
			if detached_source_item.is_empty():
				return false
			weapon_attachment_changed.emit(equipped_weapon_id, "")
		owner_player.item_inventory.clear_equipped_weapon(item_instance_id)
	if not weapon.attach_item_instance(item):
		if source_weapon != null and not detached_source_item.is_empty():
			source_weapon.attach_item_instance(detached_source_item)
			owner_player.item_inventory.set_equipped_weapon(item_instance_id, equipped_weapon_id)
		return false
	if not owner_player.item_inventory.set_equipped_weapon(item_instance_id, weapon_id):
		weapon.detach_item_instance(item_instance_id)
		if source_weapon != null and not detached_source_item.is_empty():
			source_weapon.attach_item_instance(detached_source_item)
			owner_player.item_inventory.set_equipped_weapon(item_instance_id, equipped_weapon_id)
		return false
	weapon_attachment_changed.emit(weapon_id, item_instance_id)
	return true


func detach_item_from_weapon(weapon_id: String, item_instance_id: String = "") -> Dictionary:
	if owner_player == null or owner_player.item_inventory == null:
		return {}
	var weapon := get_weapon_instance(weapon_id)
	if weapon == null:
		return {}
	var detached := weapon.detach_item_instance(item_instance_id)
	if detached.is_empty():
		return {}
	owner_player.item_inventory.clear_equipped_weapon(str(detached.get("item_instance_id", "")))
	weapon_attachment_changed.emit(weapon_id, "")
	return detached


func apply_augmentation(augmentation_id: String) -> bool:
	if weapon_instances.is_empty() or owner_player == null or owner_player.item_inventory == null:
		return false
	for item in owner_player.item_inventory.get_available_items():
		if str(item.get("base_item_id", "")) == augmentation_id:
			return attach_item_to_weapon(weapon_instances[0].weapon_id, str(item.get("item_instance_id", "")))
	return false


func upgrade_weapon(weapon_id: String, paid_cost: int = -1, payment_source: String = "free") -> bool:
	var weapon := get_weapon_instance(weapon_id)
	if weapon == null:
		return false
	var upgraded := weapon.upgrade(paid_cost, payment_source)
	if upgraded:
		weapon_upgraded.emit(weapon_id, weapon.level)
		_notify_loadout_changed()
	return upgraded


func get_weapon_instance(weapon_id: String) -> WeaponInstance:
	for weapon in get_owned_weapons():
		if weapon.weapon_id == weapon_id:
			return weapon
	return null


func has_weapon(weapon_id: String) -> bool:
	return get_weapon_instance(weapon_id) != null


func get_weapon_instances() -> Array[WeaponInstance]:
	var result: Array[WeaponInstance] = []
	for weapon in weapon_instances:
		result.append(weapon)
	return result


func get_owned_weapons() -> Array[WeaponInstance]:
	var result := get_weapon_instances()
	result.append_array(reserve_weapons)
	return result


func is_weapon_equipped(weapon_id: String) -> bool:
	return weapon_instances.has(get_weapon_instance(weapon_id))


func can_edit_attachments() -> bool:
	var state := str(GameGlobal.get_runtime_flag("main_flow_state", ""))
	return state == MainFlowCoordinator.STATE_FINANCE_POPUP or (state == MainFlowCoordinator.STATE_QUICK_ENCHANTMENT and CampProgression.get_upgrade_option_level("camp_upgrade_quick_shop") > 0)


func can_equip_reserve(weapon_id: String, replace_id: String = "") -> bool:
	var weapon := get_weapon_instance(weapon_id)
	if reserve_capacity <= 0 or weapon == null or not reserve_weapons.has(weapon): return false
	var total := get_total_load_cost() + weapon.get_load_cost()
	if not replace_id.is_empty():
		var replaced := get_weapon_instance(replace_id)
		if replaced == null or not weapon_instances.has(replaced): return false
		total -= replaced.get_load_cost()
	return total <= _get_load_capacity()


func auto_equip_available_reserves() -> void:
	if not is_instance_valid(owner_player) or not owner_player.alive: return
	for weapon in reserve_weapons.duplicate():
		if get_total_load_cost()+weapon.get_load_cost() > _get_load_capacity(): continue
		reserve_weapons.erase(weapon)
		weapon_instances.append(weapon)
		weapon_equipped.emit(weapon.weapon_id)
		_notify_loadout_changed()


func equip_reserve_weapon(weapon_id: String, replace_id: String = "") -> bool:
	if str(GameGlobal.get_runtime_flag("main_flow_state", "")) != MainFlowCoordinator.STATE_ESC_OVERLAY:
		return false
	if not is_instance_valid(owner_player) or not owner_player.alive or not can_equip_reserve(weapon_id, replace_id): return false
	var weapon := get_weapon_instance(weapon_id)
	var replaced := get_weapon_instance(replace_id)
	reserve_weapons.erase(weapon)
	if replaced != null:
		_clear_weapon_runtime(replaced)
		weapon_instances.erase(replaced)
		reserve_weapons.append(replaced)
	weapon_instances.append(weapon)
	weapon_equipped.emit(weapon_id)
	_notify_loadout_changed()
	return true


func move_weapon(weapon_id: String, direction: int) -> bool:
	if direction != -1 and direction != 1:
		return false
	var weapon := get_weapon_instance(weapon_id)
	var index := weapon_instances.find(weapon)
	if index < 0:
		return false
	return move_weapon_to_index(weapon_id, index + direction)


func move_weapon_to_index(weapon_id: String, destination: int) -> bool:
	var weapon := get_weapon_instance(weapon_id)
	var index := weapon_instances.find(weapon)
	if index < 0 or destination < 0 or destination >= weapon_instances.size() or destination == index:
		return false
	weapon_instances.remove_at(index)
	weapon_instances.insert(destination, weapon)
	loadout_changed.emit()
	return true


func get_total_load_cost() -> int:
	var total := 0
	for weapon in weapon_instances:
		total += weapon.get_load_cost()
	return total


func can_add_weapon(weapon_id: String, variant: Dictionary = {}) -> bool:
	var cost := int(variant.get("base_load_cost", _get_weapon_load_cost(weapon_id)))
	cost += ItemInventory.get_load_cost({"base_item_id": variant.get("initial_attachment_id", "")})
	if owner_player != null and owner_player.item_inventory != null:
		for item in owner_player.item_inventory.get_equipped_items_for_weapon(weapon_id):
			cost += ItemInventory.get_load_cost(item)
	return _can_add_load(cost) or reserve_weapons.size() < reserve_capacity


func can_afford_attachment(weapon: WeaponInstance, item: Dictionary, replacing_index: int = -1) -> bool:
	if not weapon_instances.has(weapon):
		return true
	var delta := ItemInventory.get_load_cost(item)
	var source := get_weapon_instance(str(item.get("equipped_weapon_id", "")))
	if weapon_instances.has(source):
		delta = 0
	if replacing_index >= 0:
		var attachments := weapon.get_attached_item_instances()
		if replacing_index < attachments.size():
			delta -= ItemInventory.get_load_cost(attachments[replacing_index])
	return delta <= 0 or _can_add_load(delta)


func _can_add_load(cost: int) -> bool:
	return get_total_load_cost() + cost <= _get_load_capacity()


func get_load_capacity() -> int:
	return _get_load_capacity()


func tick(delta: float) -> void:
	if not is_instance_valid(owner_player) or not owner_player.alive or bool(GameGlobal.get_runtime_flag("battle_runtime_paused", false)):
		return
	program_casting.tick(self, delta)


func _equip_weapon_internal(weapon_id: String, action: String, variant: Dictionary = {}) -> bool:
	if owner_player == null:
		_fail(weapon_id, "missing_owner_player")
		return false
	if not DataRegistry.has_record("weapons", weapon_id):
		_fail(weapon_id, "missing_weapon_config")
		return false
	if has_weapon(weapon_id):
		_fail(weapon_id, "weapon_already_owned")
		return false
	if not MobileProfile.weapon_available(weapon_id):
		_fail(weapon_id, "platform_unavailable")
		return false
	if not can_add_weapon(weapon_id, variant):
		var reason := "load_capacity_exceeded_on_purchase" if action == "purchase" else "load_capacity_exceeded"
		_fail(weapon_id, reason)
		return false

	var weapon: WeaponInstance
	if bool(DataRegistry.get_record("weapons", weapon_id).get("program_weapon", false)):
		weapon = PROGRAM_WEAPON_SCRIPT.new()
	else:
		weapon = WeaponInstance.new()
	if not weapon.initialize(weapon_id, owner_player, variant):
		_fail(weapon_id, "initialize_failed")
		return false
	var initial_id := str(variant.get("initial_attachment_id", ""))
	var inventory := owner_player.item_inventory
	var starting_items: Array[Dictionary] = []
	if inventory != null:
		starting_items = inventory.get_equipped_items_for_weapon(weapon_id)
	if not initial_id.is_empty():
		var initial_data := DataRegistry.get_record("augmentations", initial_id)
		if inventory == null or initial_data.is_empty() or not weapon.has_available_attachment_slot() or not weapon.get_attachment_incompatibility(initial_data).is_empty():
			_fail(weapon_id, "incompatible_enchantment")
			return false
		weapon.attach_item_instance(inventory.add_item_from_base(initial_id, "weapon_offer", weapon_id))
	weapon.use_active_range_rules = active_combat_enabled
	for starting_item in starting_items:
		if not weapon.attach_item_instance(starting_item):
			inventory.clear_equipped_weapon(str(starting_item.get("item_instance_id", "")))
	if get_total_load_cost() + weapon.get_load_cost() <= _get_load_capacity():
		weapon_instances.append(weapon)
	else:
		reserve_weapons.append(weapon)
	weapon_equipped.emit(weapon_id)
	_notify_loadout_changed()
	return true


func _clear_weapon_runtime(weapon: WeaponInstance) -> void:
	program_casting.states.erase(weapon.instance_id)


func _get_visual_root() -> Node:
	var render_world := PARTICLE_WORLD_SCRIPT.find_render_world(self)
	if render_world != null:
		return render_world
	var parent := get_parent()
	return parent if parent != null else self


func _get_weapon_load_cost(weapon_id: String) -> int:
	return int(DataRegistry.get_record("weapons", weapon_id).get("load_cost", 0))


func _get_load_capacity() -> int:
	if owner_player == null:
		return 0
	return int(owner_player.get_stat("load_capacity"))


func _fail(weapon_id: String, reason: String) -> void:
	push_warning("[WeaponLoadout] %s failed: %s" % [weapon_id, reason])
	equip_failed.emit(weapon_id, reason)
