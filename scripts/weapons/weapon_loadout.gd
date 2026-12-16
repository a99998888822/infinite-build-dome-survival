extends Node
class_name WeaponLoadout

signal weapon_equipped(weapon_id: String)
signal weapon_upgraded(weapon_id: String, level: int)
signal equip_failed(weapon_id: String, reason: String)
signal weapon_attachment_changed(weapon_id: String, item_instance_id: String)
signal loadout_changed
signal weapon_fired(weapon_id: String, count: int)

const PROJECTILE_VISUAL_SCALE: float = 1.0
const PROJECTILE_INSTANCE_SCRIPT: Script = preload("res://scripts/weapons/projectile_instance.gd")
const HIT_PARTICLE_BURST_SCRIPT = preload("res://scripts/effects/hit_particle_burst.gd")
const PARTICLE_WORLD_SCRIPT = preload("res://scripts/effects/particle_world.gd")
const ATTACHABLE_ITEM_CATEGORIES: Array[String] = ["enchantment_scroll", "wizard_scroll"]

var owner_player: PlayerController = null
var weapon_instances: Array[WeaponInstance] = []
var reserve_weapons: Array[WeaponInstance] = []
var reserve_capacity := 0
var targeting_service: TargetingService = null
var _projectile_sequence: int = 0
var _weapon_textures: Dictionary = {}
var _ritual_domains: Dictionary = {}
var _directed_runtimes: Dictionary = {}
var active_combat_enabled := false
var active_casting := ActiveWeaponCasting.new()
var program_bow_enabled := false
var program_bow_attributes: Dictionary = {}
var program_dagger_attributes: Dictionary = {}
var program_casting := ProgramWeaponCasting.new()

func set_active_combat_enabled(enabled: bool) -> void:
	active_combat_enabled = enabled
	active_casting.loadout = self
	for weapon in weapon_instances:
		weapon.use_active_range_rules = enabled

func cast_weapon(weapon: WeaponInstance, point: Vector2) -> bool:
	return active_combat_enabled and active_casting.cast(weapon, point)


func _ready() -> void:
	add_to_group("weapon_loadout")
	weapon_fired.connect(_play_legacy_player_action)
	targeting_service = get_node_or_null("TargetingService") as TargetingService
	if targeting_service == null:
		targeting_service = TargetingService.new()
		targeting_service.name = "TargetingService"
		add_child(targeting_service)


func initialize(player: PlayerController, _bank: BattleFinanceSystem = null) -> bool:
	active_casting.loadout = self
	for previous in get_owned_weapons():
		_clear_weapon_runtime(previous)
	active_casting.states.clear()
	owner_player = player
	weapon_instances.clear()
	reserve_weapons.clear()
	reserve_capacity = CampProgression.get_upgrade_option_level("camp_upgrade_reserve_weapons")
	_weapon_textures.clear()
	if owner_player == null:
		push_error("[WeaponLoadout] missing owner player.")
		return false
	if program_bow_enabled:
		owner_player.item_inventory.clear()

	var start_slots: Dictionary = owner_player.character_data.get("start_weapon_slots", {})
	for weapon_id in owner_player.get_start_weapon_ids():
		var variant := {"attachment_slots": int(start_slots[weapon_id])} if start_slots.has(weapon_id) else {}
		if not _equip_weapon_internal(weapon_id, "equip", variant):
			# A phone can never steer these, and callers may hand us an override
			# list that still contains one. Skip instead of failing the run.
			if not MobileProfile.weapon_available(weapon_id):
				continue
			return false
	sanitize_for_platform()
	if program_bow_enabled:
		for card in ProgramBow.CARDS:
			owner_player.item_inventory.add_item_from_definition(card, "program_battle")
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


func _play_legacy_player_action(weapon_id: String, _count: int) -> void:
	if active_combat_enabled or not is_instance_valid(owner_player):
		return
	var weapon := get_weapon_instance(weapon_id)
	if weapon == null:
		return
	if weapon.is_copper_lamp():
		owner_player.play_weapon_action(weapon_id, _directed_runtimes.get(weapon.instance_id))
	elif weapon.is_ritual_tome():
		owner_player.play_weapon_action(weapon_id, null, 0.75)
	else:
		owner_player.play_weapon_action(weapon_id)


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
	return state == MainFlowCoordinator.STATE_FINANCE_POPUP or (state == MainFlowCoordinator.STATE_QUICK_ENCHANTMENT \
		and (program_bow_enabled or CampProgression.get_upgrade_option_level("camp_upgrade_quick_shop") > 0))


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
	# Reorder the same instances: attachments, cast policy and cooldown stay put.
	# Insert at the destination and retain the relative order of the other weapons.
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
	if program_bow_enabled and weapon_id not in [ProgramBow.ID, ProgramDagger.ID]:
		return false
	var cost := int(variant.get("base_load_cost", _get_weapon_load_cost(weapon_id)))
	if program_bow_enabled and weapon_id == ProgramBow.ID and not variant.has("base_load_cost"):
		cost = int(program_bow_attributes.get("load", ProgramBow.STANDARD.load))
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
	var tracing := active_casting.loadout_trace != null
	var started := Time.get_ticks_usec() if tracing else 0
	active_casting.tick(delta)
	if tracing:
		active_casting.finish_loadout_phase("states", started)
	if active_combat_enabled:
		if str(GameGlobal.get_runtime_flag("main_flow_state", "")) == MainFlowCoordinator.STATE_WAVE_COMBAT:
			if program_bow_enabled:
				program_casting.tick(self, delta)
				active_casting.auto_attack()
				return
			started = Time.get_ticks_usec() if tracing else 0
			active_casting.auto_attack()
			if tracing:
				active_casting.finish_loadout_phase("auto_attack", started)
				started = Time.get_ticks_usec()
			active_casting.mobility_planner.tick(active_casting, delta)
			if tracing:
				active_casting.finish_loadout_phase("mobility", started)
		return
	for weapon in weapon_instances:
		if weapon.is_furnace():
			active_casting.cast(weapon, owner_player.global_position, true)
			continue
		if weapon.is_ritual_tome():
			_ensure_ritual_domain(weapon)
		if weapon.is_copper_lamp() or weapon.is_mutant_tentacle():
			_ensure_directed_runtime(weapon)
		weapon.tick(delta)
		if weapon.is_copper_lamp():
			continue
		if weapon.can_attack():
			_try_attack_with_weapon(weapon)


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
	if program_bow_enabled:
		if weapon_id not in [ProgramBow.ID, ProgramDagger.ID]:
			_fail(weapon_id, "weapon_not_migrated")
			return false
		variant = {
			"program_attributes": program_bow_attributes,
			"base_load_cost": int(program_bow_attributes.get("load", ProgramBow.STANDARD.load)),
		}
		if weapon_id == ProgramDagger.ID:
			if program_dagger_attributes.is_empty():
				var random := RandomNumberGenerator.new()
				random.randomize()
				program_dagger_attributes = ProgramBow.roll(random, ProgramDagger.RANGES)
			variant = {"program_attributes": program_dagger_attributes,
				"base_load_cost": program_dagger_attributes.load, "attachment_slots": program_dagger_attributes.slots}
	if not MobileProfile.weapon_available(weapon_id):
		_fail(weapon_id, "platform_unavailable")
		return false
	if not can_add_weapon(weapon_id, variant):
		var reason := "load_capacity_exceeded_on_purchase" if action == "purchase" else "load_capacity_exceeded"
		_fail(weapon_id, reason)
		return false

	var weapon: WeaponInstance
	if program_bow_enabled:
		weapon = ProgramBow.new() if weapon_id == ProgramBow.ID else ProgramDagger.new()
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
	_load_weapon_texture(weapon, "projectile_texture")
	weapon_equipped.emit(weapon_id)
	_notify_loadout_changed()
	return true


func _try_attack_with_weapon(weapon: WeaponInstance) -> bool:
	if weapon == null:
		return false
	var previous_context := weapon.attack_context
	weapon.begin_attack()
	var fired := _perform_weapon_attack(weapon)
	if not fired:
		weapon.attack_context = previous_context
	return fired


func _perform_weapon_attack(weapon: WeaponInstance) -> bool:
	if weapon == null or owner_player == null or targeting_service == null:
		return false
	if not owner_player.alive or bool(GameGlobal.get_runtime_flag("battle_runtime_paused", false)):
		return false
	if weapon.is_furnace(): return false
	if weapon.is_saber():
		var target := DirectedWeaponRuntime.nearest(weapon, weapon.get_attack_range())
		return target != null and active_casting.cast(weapon, weapon.get_auto_target_position(target), true)
	if weapon.is_copper_lamp():
		_ensure_directed_runtime(weapon)
		return false
	if weapon.is_mutant_tentacle():
		var target := DirectedWeaponRuntime.nearest(weapon, weapon.get_attack_range())
		if target == null:
			return false
		var tentacle := _ensure_directed_runtime(weapon) as MutantTentacle
		if not tentacle.try_attack(owner_player.global_position.direction_to(weapon.get_auto_target_position(target))):
			return false
		weapon.volley_index += 1
		weapon.reset_attack_timer()
		weapon_fired.emit(weapon.weapon_id, maxi(1, int(weapon.get_stat("projectile_count"))))
		return true
	if weapon.is_earth_hammer():
		for active in get_tree().get_nodes_in_group("earth_hammers"):
			if active.weapon == weapon and active.is_attacking():
				return false
		var target := DirectedWeaponRuntime.nearest(weapon, weapon.get_attack_range())
		var direction := Vector2.RIGHT if owner_player.facing_right else Vector2.LEFT
		if target != null:
			direction = owner_player.global_position.direction_to(weapon.get_auto_target_position(target))
		var hammer := EarthHammer.new()
		_get_visual_root().add_child(hammer)
		hammer.initialize(weapon, direction)
		weapon.volley_index += 1
		weapon.reset_attack_timer()
		weapon_fired.emit(weapon.weapon_id, weapon.get_projectile_angles().size())
		return true
	if weapon.is_camp_dagger():
		for active in get_tree().get_nodes_in_group("camp_daggers"):
			if active.weapon == weapon and active.is_attacking():
				return false
		var target := CampDagger.find_target(weapon)
		if target == null or not target.is_alive():
			return false
		var dagger := CampDagger.new()
		_get_visual_root().add_child(dagger)
		dagger.initialize(weapon, owner_player.global_position.direction_to(weapon.get_auto_target_position(target)))
		weapon.volley_index += 1
		weapon.reset_attack_timer()
		weapon_fired.emit(weapon.weapon_id, maxi(1, int(weapon.get_stat("projectile_count"))))
		return true
	if weapon.is_nightwatch_spear():
		for active in get_tree().get_nodes_in_group("nightwatch_spears"):
			if active.weapon == weapon and active.is_attacking():
				return false
		var target := targeting_service.find_nearest_enemy_in_radius(owner_player.global_position, weapon.get_attack_range()) as EnemyController
		if target == null or not target.is_alive():
			return false
		var spear := NightwatchSpear.new()
		_get_visual_root().add_child(spear)
		spear.initialize(weapon, owner_player.global_position.direction_to(weapon.get_auto_target_position(target)))
		weapon.volley_index += 1
		weapon.reset_attack_timer()
		weapon_fired.emit(weapon.weapon_id, maxi(1, int(weapon.get_stat("projectile_count"))))
		return true
	if weapon.is_meteor_flail():
		# Only one attack sequence per instance, including split follow-throughs.
		for active in get_tree().get_nodes_in_group("meteor_flails"):
			if active.weapon == weapon and active.is_swinging():
				return false
		var target := DirectedWeaponRuntime.nearest(weapon, weapon.get_attack_range())
		if target == null or not target.is_alive():
			return false
		var flail := MeteorFlail.new()
		_get_visual_root().add_child(flail)
		flail.initialize(weapon, owner_player.global_position.direction_to(target.global_position))
		weapon.volley_index += 1
		weapon.reset_attack_timer()
		weapon_fired.emit(weapon.weapon_id, maxi(1, int(weapon.get_stat("projectile_count"))))
		return true
	if weapon.is_ritual_tome():
		var domain := _ensure_ritual_domain(weapon)
		if domain.try_attack():
			weapon.reset_attack_timer()
			weapon_fired.emit(weapon.weapon_id, maxi(1, int(weapon.get_stat("projectile_count"))))
			return true
		return false
	if weapon.is_coin_purse():
		return _fire_coins(weapon)
	if weapon.is_grenade():
		return _fire_grenades(weapon)
	var attacked := false
	var damage_events := weapon.calculate_damage_events(false)
	for damage_event in damage_events:
		if damage_event.damage_kind == WeaponInstance.DAMAGE_KIND_RANGED:
			attacked = _apply_ranged_damage(weapon, damage_event) or attacked
	if attacked:
		weapon.reset_attack_timer()
		weapon.volley_index += 1
		weapon_fired.emit(weapon.weapon_id, maxi(1, int(weapon.get_stat("projectile_count"))))
	return attacked


func _ensure_directed_runtime(weapon: WeaponInstance) -> DirectedWeaponRuntime:
	var cached: Variant = _directed_runtimes.get(weapon.instance_id)
	if is_instance_valid(cached) and not cached.cancelled:
		return cached as DirectedWeaponRuntime
	var effect: DirectedWeaponRuntime = CopperLamp.new() if weapon.is_copper_lamp() else MutantTentacle.new()
	_get_visual_root().add_child(effect)
	effect.initialize(weapon)
	if effect is CopperLamp:
		effect.spray_started.connect(func():
			if effect.externally_driven:
				return
			weapon.volley_index += 1
			weapon_fired.emit(weapon.weapon_id, maxi(1, int(weapon.get_stat("projectile_count")))))
	_directed_runtimes[weapon.instance_id] = effect
	return effect


func _ensure_ritual_domain(weapon: WeaponInstance) -> RitualDomain:
	var cached: Variant = _ritual_domains.get(weapon.instance_id)
	if is_instance_valid(cached) and not cached.cancelled:
		return cached as RitualDomain
	var domain := RitualDomain.new()
	_get_visual_root().add_child(domain)
	domain.initialize(weapon)
	_ritual_domains[weapon.instance_id] = domain
	return domain


func _clear_weapon_runtime(weapon: WeaponInstance) -> void:
	if active_combat_enabled:
		active_casting.interrupt(weapon)
	_ritual_domains.erase(weapon.instance_id)
	_directed_runtimes.erase(weapon.instance_id)
	if not is_inside_tree():
		return
	for effect in get_tree().get_nodes_in_group("weapon_runtime_effects"):
		if effect.weapon == weapon or effect.weapon.source_instance_id == weapon.instance_id:
			effect.cancel()


func _fire_coins(weapon: WeaponInstance, aim: Vector2 = Vector2.ZERO) -> bool:
	if aim.is_zero_approx():
		var target := DirectedWeaponRuntime.nearest(weapon, weapon.get_attack_range())
		if target == null:
			return false
		aim = weapon.get_attack_origin().direction_to(weapon.get_auto_target_position(target))
	var shared_hits: Dictionary = {}
	var origin := weapon.get_attack_origin()
	var angles := weapon.get_projectile_angles()
	for angle in angles:
		var direction := aim.normalized().rotated(deg_to_rad(angle))
		var coin := CoinProjectile.new()
		_get_visual_root().add_child(coin)
		coin.initialize(weapon, weapon.calculate_damage_events()[0], origin, direction, shared_hits)
	weapon.volley_index += 1
	weapon.reset_attack_timer()
	weapon_fired.emit(weapon.weapon_id, angles.size())
	return true


func _fire_grenades(weapon: WeaponInstance) -> bool:
	var count := maxi(1, int(weapon.get_stat("projectile_count")))
	var targets := targeting_service.find_cluster_targets(owner_player.global_position, weapon.get_attack_range(), weapon.get_grenade_blast_radius(), count)
	if targets.is_empty():
		return false
	for target in targets:
		var grenade := GrenadeProjectile.new()
		_get_visual_root().add_child(grenade)
		# Each grenade rolls independently, then shares that roll across its victims.
		grenade.initialize(weapon, weapon.calculate_damage_events()[0], owner_player.global_position, target)
	weapon.reset_attack_timer()
	AudioManager.play_sfx_path(str(weapon.weapon_data.get("launch_sfx", "")), 100, "grenade_launch")
	weapon.volley_index += 1
	weapon_fired.emit(weapon.weapon_id, targets.size())
	return true


func _apply_ranged_damage(weapon: WeaponInstance, damage_event: DamageEvent) -> bool:
	var attack_range := weapon.get_attack_range()
	var enemy := targeting_service.find_nearest_enemy_in_radius(owner_player.global_position, attack_range) as EnemyController
	if enemy == null or not enemy.is_alive():
		return false
	if weapon.get_projectile_speed() <= 0.0:
		return false
	return _spawn_projectiles(weapon, damage_event, weapon.get_auto_target_position(enemy), attack_range)


func _spawn_projectiles(weapon: WeaponInstance, damage_event: DamageEvent, target_position: Vector2, attack_range: float) -> bool:
	var base_direction := owner_player.global_position.direction_to(target_position)
	if base_direction.is_zero_approx():
		base_direction = Vector2.RIGHT if owner_player.facing_right else Vector2.LEFT
	var spawned := false
	var started := Time.get_ticks_usec() if active_casting.loadout_trace != null else 0
	var angles := weapon.get_projectile_angles()
	if started > 0:
		active_casting.finish_loadout_phase("projectile_angles", started, weapon.weapon_id)
	for angle_degrees in angles:
		var direction := base_direction.rotated(deg_to_rad(angle_degrees))
		spawned = _spawn_projectile(weapon, damage_event, direction, attack_range) or spawned
	return spawned


func _spawn_projectile(weapon: WeaponInstance, damage_event: DamageEvent, direction: Vector2, attack_range: float) -> bool:
	if owner_player == null:
		return false
	return _spawn_projectile_from(
		weapon,
		damage_event,
		direction,
		attack_range,
		owner_player.global_position,
		{},
		0
	)


func _spawn_projectile_from(
	weapon: WeaponInstance,
	damage_event: DamageEvent,
	direction: Vector2,
	attack_range: float,
	start_position: Vector2,
	ignored_target_ids: Dictionary = {},
	split_depth: int = 0,
	program_plan: ProgramPlan = null
) -> bool:
	if owner_player == null:
		return false
	if program_plan != null and split_depth > 0:
		var source := get_weapon_instance(weapon.weapon_id)
		if not owner_player.alive or source == null or source.instance_id != weapon.source_instance_id or not weapon_instances.has(source):
			return false
		if str(GameGlobal.get_runtime_flag("main_flow_state", "")) != MainFlowCoordinator.STATE_WAVE_COMBAT:
			return false
	var tracing := active_casting.loadout_trace != null and split_depth == 0
	var started := Time.get_ticks_usec() if tracing else 0
	var texture := _load_weapon_texture(weapon, "projectile_texture")
	if tracing:
		active_casting.finish_loadout_phase("projectile_texture", started, weapon.weapon_id)
		started = Time.get_ticks_usec()
	var projectile := PROJECTILE_INSTANCE_SCRIPT.new() as ProjectileInstance
	if projectile == null:
		return false
	_projectile_sequence += 1
	var projectile_id := "%s_%d" % [weapon.weapon_id, _projectile_sequence]
	projectile.name = "Projectile_%s" % projectile_id
	projectile.top_level = true
	if tracing:
		active_casting.finish_loadout_phase("projectile_construct", started, weapon.weapon_id)
		started = Time.get_ticks_usec()
	var visual_root := _get_visual_root()
	if tracing:
		active_casting.finish_loadout_phase("projectile_root", started, weapon.weapon_id)
		started = Time.get_ticks_usec()
	visual_root.add_child(projectile)
	projectile.program_plan = program_plan
	if program_plan != null:
		projectile.add_to_group("program_projectiles")
	if tracing:
		active_casting.finish_loadout_phase("projectile_attach", started, weapon.weapon_id)
		started = Time.get_ticks_usec()
	var initialized := projectile.initialize(
		weapon,
		damage_event.duplicate_event(),
		projectile_id,
		start_position,
		direction,
		attack_range,
		texture,
		PROJECTILE_VISUAL_SCALE,
		Callable(self, "_spawn_projectile_from"),
		ignored_target_ids,
		split_depth,
		active_casting.finish_loadout_phase if tracing else Callable()
	)
	if tracing:
		active_casting.finish_loadout_phase("projectile_initialize", started, weapon.weapon_id)
	if not initialized:
		projectile.queue_free()
	return initialized




func _spawn_hit_sparks(hit_position: Vector2, burst_direction: Vector2 = Vector2.ZERO) -> void:
	HIT_PARTICLE_BURST_SCRIPT.spawn(_get_visual_root(), hit_position, burst_direction)


func _load_weapon_texture(weapon: WeaponInstance, field_name: String) -> Texture2D:
	if weapon == null:
		return null
	var texture_path := str(weapon.weapon_data.get(field_name, ""))
	if _weapon_textures.has(texture_path):
		return _weapon_textures[texture_path]
	if texture_path.is_empty() or not ResourceLoader.exists(texture_path):
		return null
	var resource := load(texture_path)
	_weapon_textures[texture_path] = resource as Texture2D
	return resource as Texture2D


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
