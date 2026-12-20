extends CharacterBody2D
class_name PlayerController

signal hp_changed(current_hp: int, max_hp: int, current_shield: int)
signal health_damage_taken(previous_hp: int, remaining_hp: int, maximum_hp: int)
signal damage_taken(amount: int, source_id: String)
signal died
signal revived(remaining_revives: int)
signal lethal_damage
signal shield_broken
signal start_weapons_changed(weapon_ids: Array[String])
signal relics_changed(relic_ids: Array[String])
signal relic_added(relic_id: String)
signal stats_changed
signal blink_completed

const DEFAULT_CHARACTER_ID: String = "character_void_hunter"
const DEFAULT_INVINCIBILITY_SECONDS: float = 0.5
const REVIVE_HEALTH_PERCENT: float = 0.5
const REVIVE_INVINCIBILITY_SECONDS: float = 1.0
const REVIVE_BLINK_STEP_SECONDS: float = 0.1
const BLINK_CAMERA_DRAG_SECONDS: float = 0.36
const CAMERA_SUBJECT_Y: float = 0.57
const REVIVE_WINGS_SCRIPT = preload("res://scripts/effects/revive_angel_wings.gd")
const PLAYER_VISUAL_SCALE: float = 1.0
# Defaults share the approved beginner sheets with the action animator.
const PLAYER_IDLE_TEXTURE: Texture2D = preload("res://assets/sprites/player/actions/novice_48/idle.png")
const PLAYER_WALK_TEXTURE: Texture2D = preload("res://assets/sprites/player/actions/novice_48/move.png")
const ITEM_INVENTORY_SCRIPT = preload("res://scripts/items/item_inventory.gd")
const WALK_AUDIO = preload("res://assets/audio/sfx/player/player_walk.wav")
const LOOP_AUDIO = preload("res://scripts/audio/gameplay_loop.gd")
var walk_audio: AudioStreamPlayer

@export var character_id: String = DEFAULT_CHARACTER_ID
@export var auto_initialize_on_ready: bool = true
@export var invincibility_seconds: float = DEFAULT_INVINCIBILITY_SECONDS
@export var walk_animation_fps: float = 8.0
@export var walk_frame_count: int = 4

var character_data: Dictionary = {}
var modifier_stack: ModifierStack = ModifierStack.new()
var relic_system: RelicBondSystem = RelicBondSystem.new()
var item_inventory: ItemInventory = ITEM_INVENTORY_SCRIPT.new()
var current_hp: int = 0
var current_shield: int = 0
var current_shield_capacity: int = 0
var remaining_revives: int = 0
var alive: bool = true
var facing_right: bool = true
var active_controls := false
var keyboard_movement := false
var last_move_direction := Vector2.RIGHT
var move_destination := Vector2.ZERO
var has_move_destination := false
var health_damage_filter: Callable
var evacuation_safety_check: Callable
var evacuation_sheltered := false
var _health_damage_remainder := 0.0
var _mobility_owner: WeakRef
var _mobility_start := Vector2.ZERO
var _mobility_target := Vector2.ZERO
var _mobility_elapsed := 0.0
var _mobility_duration := 0.0
var _blink_camera_origin := Vector2.ZERO
var _blink_camera_remaining := 0.0
var start_weapon_ids: Array[String] = []

var _invincibility_timer: float = 0.0
var _revive_blink_active := false
var _damage_blink_duration := DEFAULT_INVINCIBILITY_SECONDS
var _control_immunity_timer := 0.0
var _protection_effect: Node2D
var _revive_wings: Node2D
var _configured_revive_count: int = 0
var _walk_animation_time: float = 0.0
var _held_move_keys: Dictionary = {}
var _mobile_move_direction := Vector2.ZERO
var _hp_regen_remainder: float = 0.0
var _shield_regen_remainder: float = 0.0
var _relic_runtime_sequence: int = 0
var _refreshing_relic_dynamic_effects: bool = false
var _modifier_update_depth: int = 0
var _modifiers_before_update: Dictionary = {}
var _resolving_death: bool = false
var _stationary_seconds: float = 0.0
var _stationary_thresholds: Array[float] = []
var _stationary_position := Vector2.ZERO
var _starting_relics_granted: int = 0
var _idle_texture: Texture2D = PLAYER_IDLE_TEXTURE
var _idle_frame_count := 4
var _walk_texture: Texture2D = PLAYER_WALK_TEXTURE
var _enemy_overlap_query := PhysicsShapeQueryParameters2D.new()
var action_animator := PlayerActionAnimator.new()

@onready var _body_shape := get_node_or_null("CollisionShape2D") as CollisionShape2D
@onready var visual_anchor: Node2D = get_node_or_null("VisualAnchor")
@onready var sprite: Sprite2D = get_node_or_null("VisualAnchor/Sprite2D")
@onready var pickup_area: Area2D = get_node_or_null("PickupArea")
@onready var pickup_shape: CollisionShape2D = get_node_or_null("PickupArea/CollisionShape2D")
@onready var camera_2d: Camera2D = get_node_or_null("Camera2D")


func _init() -> void:
	# Player and detached preview mutations use ModifierStack's invalidating API.
	modifier_stack.cache_enabled = true


func _ready() -> void:
	_clear_move_input()
	# Streamed scenery registers one walking footprint per prop; the player is solid
	# against it for normal movement, while dashes only require a clear landing.
	set_collision_mask_value(BattleTerrainObstacle.SCENERY_LAYER, true)
	_enemy_overlap_query.collision_mask = 1 << (EnemyController.ENEMY_BODY_LAYER - 1)
	_setup_visuals()
	if pickup_area != null:
		# Ground orbs sleep outside this area; it is the only thing that has to
		# wake them, so a large idle pile costs no per-frame script callbacks.
		if not pickup_area.area_entered.is_connected(_on_pickup_area_entered):
			pickup_area.area_entered.connect(_on_pickup_area_entered)
		if not pickup_area.area_exited.is_connected(_on_pickup_area_exited):
			pickup_area.area_exited.connect(_on_pickup_area_exited)
	walk_audio = LOOP_AUDIO.new()
	add_child(walk_audio)
	# The supplied footsteps are quiet (peak -29.6 dBFS); keep them audible.
	walk_audio.configure(WALK_AUDIO, 6.0, "SFX")
	if auto_initialize_on_ready:
		initialize_from_character(character_id)


func _on_pickup_area_entered(area: Area2D) -> void:
	if area is ExpOrb:
		(area as ExpOrb).wake_orb()


func _on_pickup_area_exited(area: Area2D) -> void:
	if area is ExpOrb:
		(area as ExpOrb).sleep_orb()


func _input(event: InputEvent) -> void:
	if not event is InputEventKey:
		return
	var key_event := event as InputEventKey
	if key_event.echo:
		return
	var is_pressed := key_event.pressed
	if active_controls and is_pressed:
		return # Active battle presses are accepted only after the UI has declined them.
	for key_code in [KEY_A, KEY_LEFT, KEY_D, KEY_RIGHT, KEY_W, KEY_UP, KEY_S, KEY_DOWN]:
		if key_event.keycode == key_code or key_event.physical_keycode == key_code:
			_held_move_keys[key_code] = is_pressed
			if is_pressed:
				reset_stationary_relic_state()


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		_clear_move_input()


func _physics_process(delta: float) -> void:
	if bool(GameGlobal.get_runtime_flag("battle_runtime_paused", false)):
		velocity = Vector2.ZERO
		walk_audio.set_active(false)
		if not action_animator.enabled:
			_apply_idle_visual()
		_sync_camera()
		return
	modifier_stack.tick(delta)
	_invincibility_timer = maxf(_invincibility_timer - delta, 0.0)
	_control_immunity_timer = maxf(_control_immunity_timer - delta, 0.0)
	_update_revive_blink()
	if _protection_effect != null:
		_protection_effect.advance(delta, _invincibility_timer)
	if _revive_wings != null:
		_revive_wings.advance(delta)
	_process_regeneration(delta)
	var previous_position := global_position
	var mobility_motion := is_mobility_moving()
	_process_movement(delta)
	walk_audio.set_active(alive and not mobility_motion and not _read_move_input().is_zero_approx() and global_position.distance_squared_to(previous_position) > 0.001)
	_tick_stationary_relic_state(delta)
	_sync_camera(delta)


func initialize_from_character(target_character_id: String, outgame_modifiers: Array = [], initial_weapon_ids: Array[String] = []) -> bool:
	evacuation_sheltered = false
	health_damage_filter = Callable()
	_health_damage_remainder = 0.0
	# 角色初始化只写入本局运行状态，不回写 characters.json。
	var data := DataRegistry.get_record("characters", target_character_id)
	if data.is_empty():
		push_error("[PlayerController] missing character config: %s" % target_character_id)
		return false

	character_id = target_character_id
	character_data = data
	# A new character/run must not inherit old relic, trade, or camp modifiers.
	relic_system.owner_player = null
	relic_system.clear()
	modifier_stack.clear()
	_starting_relics_granted = 0
	_configured_revive_count = 0
	remaining_revives = 0
	modifier_stack.set_base_stats(data.get("base_stats", {}))
	if MobileProfile.is_mobile():
		var mobile_speed_bonus := 30.0 if character_id == "character_void_hunter" else 15.0
		modifier_stack.set_base_stat("move_speed", float(data.get("base_stats", {}).get("move_speed", 0.0)) + mobile_speed_bonus)
	_apply_modifier_list(data.get("passive_modifiers", []))
	_apply_modifier_list(outgame_modifiers)

	start_weapon_ids = _resolve_start_weapons(data, initial_weapon_ids)
	item_inventory.clear()
	_initialize_starting_items(data)
	relic_system.initialize(self)
	relic_system.set_weapon_ids(start_weapon_ids)
	current_hp = int(get_stat("max_hp"))
	current_shield = 0
	current_shield_capacity = 0
	remaining_revives = int(get_stat("revive_count"))
	_configured_revive_count = remaining_revives
	alive = true
	_invincibility_timer = 0.0
	_control_immunity_timer = 0.0
	_clear_revive_blink()
	_clear_revive_wings()
	_hp_regen_remainder = 0.0
	_shield_regen_remainder = 0.0
	_relic_runtime_sequence = 0
	_refreshing_relic_dynamic_effects = false
	_resolving_death = false
	_blink_camera_remaining = 0.0
	reset_stationary_relic_state()
	_clear_move_input()
	_configure_character_visuals(data.get("combat_visuals", {}))
	_update_pickup_radius()

	hp_changed.emit(current_hp, int(get_stat("max_hp")), current_shield)
	start_weapons_changed.emit(start_weapon_ids.duplicate())
	relics_changed.emit(get_relic_ids())
	return true


func grant_starting_relics() -> bool:
	# Call only after the run's bank and relic_added listener are ready.
	# Track successful grants so repeated calls cannot award the same relic twice.
	var ids: Array = character_data.get("start_relics", [])
	while _starting_relics_granted < ids.size():
		if not add_relic(str(ids[_starting_relics_granted]), true):
			return false
		_starting_relics_granted += 1
	return true


func set_run_level(level: int) -> void:
	# Replace the total contribution, so refreshes never duplicate level growth.
	# Fill newly gained HP capacity once; repeated level syncs cannot heal.
	var previous_max_hp := int(get_stat("max_hp"))
	# Level health is an explicit character trait, not universal growth.
	var hp_per_level := maxi(0, int(character_data.get("max_hp_per_level", 0)))
	add_runtime_modifier({
		"id": "mod_player_level_max_hp",
		"source_type": "level",
		"source_id": "run_level",
		"target_scope": "player",
		"stat": "max_hp",
		"operation": Modifier.OPERATION_ADD_FLAT,
		"value": maxi(0, level - 1) * hp_per_level,
		"duration": Modifier.PERMANENT_DURATION,
		"stack_rule": Modifier.STACK_RULE_REPLACE_SAME_SOURCE,
	})
	heal(maxi(0, int(get_stat("max_hp")) - previous_max_hp))


func add_runtime_modifier(modifier_data: Dictionary) -> bool:
	var stat_id := str(modifier_data.get("stat", ""))
	var value := float(modifier_data.get("value", 0.0))
	if value > 0.0 and _is_stat_increase_blocked(stat_id) and not _is_existing_modifier_rebuild(modifier_data):
		return false
	var modifier := modifier_stack.add_modifier_from_dictionary(modifier_data)
	if modifier == null:
		return false
	_update_after_stat_change()
	return true


func add_runtime_modifiers(modifier_data_list: Array) -> void:
	for modifier_data in modifier_data_list:
		if modifier_data is Dictionary:
			add_runtime_modifier(modifier_data)


func restore_sanity_from_goblin_trade(amount: float) -> void:
	# This paid restoration alone bypasses the candle. It does not disable the
	# blocker for future healing, derived modifiers, or other relics.
	if amount <= 0: return
	var total := amount
	for modifier in modifier_stack.get_all_modifiers("humanity"):
		if modifier.source_type == "goblin_trade" and modifier.source_id == "sanity_buyback":
			total += modifier.value
	modifier_stack.add_modifier_from_dictionary({"id": "goblin_purchased_sanity", "source_type": "goblin_trade",
		"source_id": "sanity_buyback", "target_scope": "player", "stat": "humanity",
		"operation": Modifier.OPERATION_ADD_FLAT, "value": total,
		"duration": Modifier.PERMANENT_DURATION, "stack_rule": Modifier.STACK_RULE_REPLACE_SAME_SOURCE})
	_update_after_stat_change()


func remove_runtime_modifiers_by_source(source_type: String, source_id: String) -> void:
	modifier_stack.remove_by_source(source_type, source_id)
	_update_after_stat_change()


func remove_runtime_modifiers_by_source_type(source_type: String) -> void:
	modifier_stack.remove_by_source_type(source_type)
	_update_after_stat_change()


func clear_runtime_modifiers_by_scope(target_scope: String) -> void:
	modifier_stack.remove_by_target_scope(target_scope)
	_update_after_stat_change()


func get_stat(stat_id: String, fallback_base_value: float = 0.0) -> float:
	return modifier_stack.get_stat(stat_id, fallback_base_value)


func get_stat_with_extra_modifier(stat_id: String, modifier_data: Dictionary, fallback_base_value: float = 0.0) -> float:
	return modifier_stack.get_stat_with_extra_modifier(stat_id, modifier_data, fallback_base_value)


func get_shop_price_discount_layers() -> Array[float]:
	# 商店价格折扣逐层乘算：每个遗物/营地加成各占一层。
	var layers: Array[float] = []
	var modifiers := modifier_stack.get_all_modifiers("shop_price_percent")
	for modifier in modifiers:
		if modifier == null:
			continue
		if modifier.operation != Modifier.OPERATION_ADD_FLAT:
			# 出现非加算修饰时退回整体数值，避免静默丢失效果。
			var aggregate := get_stat("shop_price_percent")
			return [aggregate] if not is_zero_approx(aggregate) else []
	var base_value := modifier_stack.get_base_stat("shop_price_percent", 0.0)
	if not is_zero_approx(base_value):
		layers.append(base_value)
	for modifier in modifiers:
		if modifier != null and not is_zero_approx(modifier.value):
			layers.append(modifier.value)
	return layers


func get_effective_shop_discount() -> float:
	return (1.0 - StatDefinitions.calculate_shop_price_multiplier(get_shop_price_discount_layers())) * 100.0


func begin_modifier_update() -> void:
	if _modifier_update_depth == 0:
		_modifiers_before_update.clear()
		for modifier in modifier_stack.modifiers:
			_modifiers_before_update[modifier.id] = {"stat": modifier.stat, "operation": modifier.operation, "value": modifier.value}
	_modifier_update_depth += 1


func end_modifier_update() -> void:
	assert(_modifier_update_depth > 0)
	_modifier_update_depth -= 1
	if _modifier_update_depth == 0:
		_modifiers_before_update.clear()
		_update_after_stat_change()


func _is_existing_modifier_rebuild(data: Dictionary) -> bool:
	var previous: Dictionary = _modifiers_before_update.get(str(data.get("id", "")), {})
	return not previous.is_empty() and previous.get("stat") == data.get("stat") \
		and previous.get("operation") == data.get("operation") \
		and is_equal_approx(float(previous.get("value", 0.0)), float(data.get("value", 0.0)))


func create_stat_preview_copy() -> PlayerController:
	# Detached from the scene tree: no movement, pickups, or live UI signals.
	var preview := PlayerController.new()
	preview.auto_initialize_on_ready = false
	preview.character_id = character_id
	preview.character_data = character_data.duplicate(true)
	preview._starting_relics_granted = _starting_relics_granted
	preview.modifier_stack.base_stats = modifier_stack.base_stats.duplicate(true)
	preview.modifier_stack.modifiers = modifier_stack.get_all_modifiers()
	preview.current_hp = current_hp
	preview.current_shield = current_shield
	preview.current_shield_capacity = current_shield_capacity
	preview.remaining_revives = remaining_revives
	preview._configured_revive_count = _configured_revive_count
	preview._relic_runtime_sequence = _relic_runtime_sequence
	preview._stationary_seconds = _stationary_seconds
	preview._stationary_thresholds = _stationary_thresholds.duplicate()
	preview._stationary_position = _stationary_position
	preview.alive = alive
	preview.relic_system.owner_player = preview
	preview.relic_system.weapon_ids = relic_system.weapon_ids.duplicate()
	preview.relic_system.relic_instances = relic_system.relic_instances.duplicate(true)
	preview.relic_system.relic_ids_by_name = relic_system.relic_ids_by_name.duplicate(true)
	preview.relic_system.instance_sequence = relic_system.instance_sequence
	return preview


func get_item_inventory() -> ItemInventory:
	return item_inventory


func _initialize_starting_items(data: Dictionary) -> void:
	var raw_attachments: Variant = data.get("start_weapon_attachments", [])
	if not (raw_attachments is Array):
		return
	for attachment in raw_attachments:
		if not (attachment is Dictionary):
			continue
		var weapon_id := str(attachment.get("weapon_id", ""))
		var item_id := str(attachment.get("item_id", ""))
		if weapon_id.is_empty() or item_id.is_empty() or not start_weapon_ids.has(weapon_id):
			continue
		item_inventory.add_item_from_base(item_id, "starter", weapon_id)


func get_combat_frame_layouts() -> Array[Dictionary]:
	if action_animator.enabled:
		return action_animator.get_frame_layouts()
	var layouts: Array[Dictionary] = []
	if _idle_texture != null: layouts.append({"texture": _idle_texture, "grid": Vector2i(_idle_frame_count, 1)})
	if _walk_texture != null: layouts.append({"texture": _walk_texture, "grid": Vector2i(walk_frame_count, 1)})
	return layouts


func get_start_weapon_ids() -> Array[String]:
	return start_weapon_ids.duplicate()


func add_relic(relic_id: String, character_innate: bool = false) -> bool:
	if not relic_system.add_relic(relic_id, character_innate):
		return false
	_refresh_relic_dynamic_effects()
	_process_relic_runtime_trigger(BattleFinanceSystem.TRIGGER_ON_ACQUIRE)
	relic_added.emit(relic_id)
	relics_changed.emit(get_relic_ids())
	return true


func can_add_relic(relic_id: String) -> bool:
	return relic_system.can_add_relic(relic_id)


func get_relic_count(relic_id: String) -> int:
	return relic_system.get_relic_count(relic_id)


func get_relic_ids() -> Array[String]:
	return relic_system.get_relic_ids()


func get_relic_counts() -> Dictionary:
	return relic_system.get_relic_counts()


func get_active_relic_runtime_effects(trigger: String = "") -> Array[Dictionary]:
	return relic_system.get_active_relic_runtime_effects(trigger)


func _is_stat_increase_blocked(stat_id: String) -> bool:
	return not stat_id.is_empty() and relic_system.is_stat_increase_blocked(stat_id)


func sync_relic_weapon_ids(weapon_ids: Array[String]) -> void:
	relic_system.set_weapon_ids(weapon_ids)


func get_character_icon_path() -> String:
	return str(character_data.get("icon", ""))


func has_character_trait(trait_id: String) -> bool:
	for entry in character_data.get("traits", []):
		if entry is Dictionary and str(entry.get("effect_id", "")) == trait_id:
			return true
	return false


func take_damage(raw_damage: int, source_id: String = "") -> int:
	if evacuation_sheltered or (alive and evacuation_safety_check.is_valid() and bool(evacuation_safety_check.call())):
		return 0
	# 护盾优先承伤且不受护甲影响；只有穿透护盾的生命伤害经过护甲换算。
	if not alive or _resolving_death or raw_damage <= 0 or _invincibility_timer > 0.0:
		return 0

	var had_shield := current_shield > 0
	var previous_hp := current_hp
	var damage_maximum_hp := int(get_stat("max_hp"))
	var shield_damage := mini(current_shield, raw_damage)
	current_shield -= shield_damage
	var remaining_damage := raw_damage - shield_damage
	var health_damage := 0
	if remaining_damage > 0:
		var damage_taken_percent := get_stat("damage_taken_percent", 100.0)
		health_damage = maxi(1, int(roundi(float(remaining_damage) * damage_taken_percent / 100.0)))
		if health_damage_filter.is_valid():
			# Fractional protection accumulates instead of rounding every small hit.
			var exact_damage := float(health_damage_filter.call(health_damage)) + _health_damage_remainder
			health_damage = maxi(0, roundi(exact_damage))
			_health_damage_remainder = exact_damage - health_damage
	current_hp = maxi(current_hp - health_damage, 0)
	if health_damage > 0:
		health_damage_taken.emit(previous_hp, current_hp, damage_maximum_hp)
	_invincibility_timer = invincibility_seconds
	_damage_blink_duration = invincibility_seconds
	_revive_blink_active = true
	_update_revive_blink()
	_apply_damage_flash()
	_refresh_relic_dynamic_effects()
	hp_changed.emit(current_hp, int(get_stat("max_hp")), current_shield)
	if had_shield and current_shield <= 0:
		shield_broken.emit()
		_process_relic_runtime_trigger(BattleFinanceSystem.TRIGGER_SHIELD_BREAK)

	if current_hp <= 0:
		_die(source_id)
	if alive and shield_damage + health_damage > 0:
		damage_taken.emit(shield_damage + health_damage, source_id)
	return shield_damage + health_damage


func _apply_damage_flash() -> void:
	if sprite == null:
		return
	sprite.modulate = Color(1.0, 0.25, 0.25, 1.0)
	var tween := create_tween()
	tween.tween_property(sprite, "modulate", Color.WHITE, 0.16)


func grant_upgrade_protection() -> void:
	if not alive: return
	_invincibility_timer = maxf(_invincibility_timer, 1.0)
	_grant_control_immunity(1.0)
	_clear_revive_blink()
	_start_protection_effect("upgrade")


func is_control_immune() -> bool:
	return alive and _control_immunity_timer > 0.0


func _grant_control_immunity(seconds: float) -> void:
	_control_immunity_timer = maxf(_control_immunity_timer, seconds)
	var knockback := get_node_or_null("EnemyKnockback")
	if knockback != null:
		knockback.cancel()


func _update_revive_blink() -> void:
	if not _revive_blink_active:
		return
	if not alive or _invincibility_timer <= 0.0:
		_clear_revive_blink()
		return
	if sprite != null:
		var elapsed := _damage_blink_duration - _invincibility_timer
		var phase := int(floorf((elapsed + 0.00001) / REVIVE_BLINK_STEP_SECONDS))
		# Keep damage tint and animation independent from the revive alpha.
		sprite.self_modulate.a = 0.25 if phase % 2 == 0 else 1.0


func _clear_revive_blink() -> void:
	_revive_blink_active = false
	if sprite != null:
		sprite.self_modulate.a = 1.0


func _start_revive_wings() -> void:
	if _revive_wings == null:
		_revive_wings = REVIVE_WINGS_SCRIPT.new()
		_revive_wings.name = "ReviveAngelWings"
		visual_anchor.add_child(_revive_wings)
	_revive_wings.restart()


func _clear_revive_wings() -> void:
	if _revive_wings != null:
		_revive_wings.clear()
	if _protection_effect != null:
		_protection_effect.clear()


func _start_protection_effect(kind: String) -> void:
	if _protection_effect == null:
		_protection_effect = preload("res://scripts/effects/player_protection_effect.gd").new()
		visual_anchor.add_child(_protection_effect)
	_protection_effect.restart(kind, _invincibility_timer)


func heal(amount: int) -> int:
	# Ordinary healing cannot undo lethal damage while death is being resolved.
	# Revives restore HP through revive_from_lethal_damage instead.
	if not alive or current_hp <= 0 or amount <= 0:
		return 0
	var old_hp := current_hp
	current_hp = mini(current_hp + amount, int(get_stat("max_hp")))
	_refresh_relic_dynamic_effects()
	hp_changed.emit(current_hp, int(get_stat("max_hp")), current_shield)
	return current_hp - old_hp


func restore_full_health() -> int:
	if not alive:
		return 0
	var max_hp := int(get_stat("max_hp"))
	var old_hp := current_hp
	current_hp = max_hp
	_hp_regen_remainder = 0.0
	_refresh_relic_dynamic_effects()
	hp_changed.emit(current_hp, max_hp, current_shield)
	return current_hp - old_hp


func grant_shield(amount: int) -> int:
	if not alive or amount <= 0:
		return 0
	var old_shield := current_shield
	current_shield += amount
	# Refill damage first; only shield above the existing capacity grows it.
	current_shield_capacity = maxi(current_shield_capacity, current_shield)
	hp_changed.emit(current_hp, int(get_stat("max_hp")), current_shield)
	return current_shield - old_shield


func reset_wave_shield() -> void:
	# Read the complete current stat, including camp, relic and runtime modifiers.
	current_shield = maxi(0, roundi(get_stat("shield")))
	current_shield_capacity = current_shield
	_shield_regen_remainder = 0.0
	hp_changed.emit(current_hp, int(get_stat("max_hp")), current_shield)


func process_relic_runtime_trigger(trigger: String) -> void:
	if trigger in [BattleFinanceSystem.TRIGGER_WAVE_START, BattleFinanceSystem.TRIGGER_WAVE_END]:
		reset_stationary_relic_state()
	_process_relic_runtime_trigger(trigger)


func is_alive() -> bool:
	return alive


func get_remaining_revives() -> int:
	return remaining_revives


func _process_movement(delta: float) -> void:
	if not alive:
		_mobility_owner = null
		velocity = Vector2.ZERO
		_slide_past_overlapping_enemies()
		_apply_idle_visual()
		return

	if is_mobility_moving():
		_mobility_elapsed = minf(_mobility_elapsed + delta, _mobility_duration)
		var next := _mobility_start.lerp(_mobility_target, mobility_progress(_mobility_elapsed / _mobility_duration))
		var previous := global_position
		# Transit is unclipped; the landing was already clipped when the dash began.
		global_position = next
		velocity = (global_position - previous) / maxf(delta, 0.001)
		_update_walk_animation(velocity.normalized(), delta)
		if _mobility_elapsed >= _mobility_duration:
			# Never finish inside scenery if the field streamed in under the dash.
			if not _scenery_landing_clear(_mobility_body_query(), global_position):
				global_position = resolve_mobility_destination(global_position)
			_mobility_owner = null
			velocity = Vector2.ZERO
		return
	var direction := _read_move_input()
	if direction.is_zero_approx():
		velocity = Vector2.ZERO
		_slide_past_overlapping_enemies()
		_update_walk_animation(Vector2.ZERO, delta)
		return
	velocity = direction * get_stat("move_speed")
	if active_controls and not keyboard_movement and has_move_destination:
		velocity = direction * minf(get_stat("move_speed"), global_position.distance_to(move_destination) / maxf(delta, 0.001))
	last_move_direction = direction.normalized()
	_slide_past_overlapping_enemies()
	_update_walk_animation(direction, delta)


func _slide_past_overlapping_enemies() -> void:
	var ignored := _ignore_overlapping_enemy_bodies()
	move_and_slide()
	_restore_enemy_body_collisions(ignored)


func move_with_enemy_knockback(motion: Vector2) -> void:
	var ignored := _ignore_overlapping_enemy_bodies()
	move_and_collide(motion)
	_restore_enemy_body_collisions(ignored)


func _restore_enemy_body_collisions(ignored: Array[PhysicsBody2D]) -> void:
	for enemy in ignored:
		remove_collision_exception_with(enemy)


func _ignore_overlapping_enemy_bodies() -> Array[PhysicsBody2D]:
	# A charging enemy can cross the player between ticks. Only bodies already
	# overlapping can bypass this move, so new contacts still block movement.
	var ignored: Array[PhysicsBody2D] = []
	if not is_instance_valid(_body_shape) or _body_shape.disabled or _body_shape.shape == null:
		return ignored
	var enemy_count := EnemyRegistry.get_registered_enemies().size()
	if enemy_count == 0 or not get_collision_mask_value(EnemyController.ENEMY_BODY_LAYER):
		return ignored
	_enemy_overlap_query.shape = _body_shape.shape
	_enemy_overlap_query.transform = _body_shape.global_transform
	var overlaps := get_world_2d().direct_space_state.intersect_shape(_enemy_overlap_query, maxi(32, enemy_count))
	if overlaps.is_empty():
		return ignored
	var existing_exceptions := get_collision_exceptions()
	for overlap in overlaps:
		var enemy := overlap.collider as EnemyController
		if enemy == null or existing_exceptions.has(enemy) or ignored.has(enemy):
			continue
		add_collision_exception_with(enemy)
		ignored.append(enemy)
	return ignored


static func mobility_progress(ratio: float) -> float:
	# Integral of speed 10 -> 4 over 80%, then 4 -> 0; normalized to end at 1.
	var u := clampf(ratio, 0.0, 1.0)
	if u <= 0.8:
		return (10.0 * u - 3.75 * u * u) / 6.0
	var tail := u - 0.8
	return (5.6 + 4.0 * tail - 10.0 * tail * tail) / 6.0


func is_mobility_moving() -> bool:
	return _mobility_owner != null and is_instance_valid(_mobility_owner.get_ref())


func _mobility_body_query() -> PhysicsShapeQueryParameters2D:
	# Body-sized probe for mobility landings; scenery and hard terrain both count.
	var body := get_node_or_null("CollisionShape2D") as CollisionShape2D
	var query := PhysicsShapeQueryParameters2D.new()
	query.margin = 0.08
	if body == null or body.shape == null:
		return query
	query.shape = body.shape
	query.transform = body.global_transform
	query.collision_mask = BattleTerrainObstacle.SCENERY_MASK | BattleTerrainObstacle.TERRAIN_MASK
	return query


func _landing_transform(point: Vector2) -> Transform2D:
	var body := get_node_or_null("CollisionShape2D") as CollisionShape2D
	var offset := body.position if body != null else Vector2.ZERO
	return Transform2D(global_rotation, point + offset)


func _scenery_landing_clear(query: PhysicsShapeQueryParameters2D, point: Vector2) -> bool:
	if query.shape == null or not is_inside_tree():
		return false
	query.transform = _landing_transform(point)
	return get_world_2d().direct_space_state.intersect_shape(query, 1).is_empty()


func resolve_mobility_destination(point: Vector2) -> Vector2:
	# Only the landing has to be clear: a dash is allowed to cross the scenery it
	# flies over, so this clips backwards from the target instead of sweeping.
	var query := _mobility_body_query()
	if query.shape == null or not is_inside_tree():
		return global_position
	if _scenery_landing_clear(query, point):
		return point
	for step in 16:
		var fraction := 1.0 - float(step + 1) / 17.0
		var candidate := global_position.lerp(point, fraction)
		if _scenery_landing_clear(query, candidate):
			return candidate
	return global_position


func begin_mobility_motion(source: Node, target: Vector2, seconds: float) -> bool:
	if not alive or is_mobility_moving():
		return false
	reset_stationary_relic_state()
	_mobility_start = global_position
	_mobility_target = resolve_mobility_destination(target)
	_mobility_elapsed = 0.0
	_mobility_duration = maxf(seconds, 0.001)
	_mobility_owner = weakref(source)
	return true


func cancel_mobility_motion(source: Node) -> void:
	if _mobility_owner != null and _mobility_owner.get_ref() == source:
		# An interrupted dash may sit inside scenery; return to where it started.
		if not _scenery_landing_clear(_mobility_body_query(), global_position):
			global_position = _mobility_start
		_mobility_owner = null
		velocity = Vector2.ZERO


func blink_mobility_hold(source: Node, point: Vector2) -> bool:
	if _mobility_owner == null or _mobility_owner.get_ref() != source:
		return false
	_mobility_start = point
	_mobility_target = point
	blink_to(point)
	return true


func blink_to(point: Vector2) -> void:
	# Start from the current view, including an unfinished outbound camera drag.
	if camera_2d != null:
		_blink_camera_origin = camera_2d.global_position
		_blink_camera_remaining = BLINK_CAMERA_DRAG_SECONDS
	global_position = point
	reset_stationary_relic_state()
	# Keep the held movement order across the teleport; only the carried velocity
	# is dropped. Held keys and right-click intent continue on the next frame.
	velocity = Vector2.ZERO
	blink_completed.emit()


func movement_intent() -> Vector2:
	# Read the live command, never velocity (which may come from recoil/knockback).
	if MobileProfile.is_mobile(): return _mobile_move_direction
	if active_controls and not keyboard_movement and _mobile_move_direction.is_zero_approx():
		if has_move_destination and global_position.distance_squared_to(move_destination) > 4.0:
			return global_position.direction_to(move_destination)
		return Vector2.ZERO
	return _keyboard_move_direction()

func _read_move_input() -> Vector2:
	if MobileProfile.is_mobile(): return _mobile_move_direction
	if active_controls and not keyboard_movement and _mobile_move_direction.is_zero_approx():
		if has_move_destination:
			if global_position.distance_squared_to(move_destination) <= 4.0:
				has_move_destination = false
			else:
				return global_position.direction_to(move_destination)
		return Vector2.ZERO
	return _keyboard_move_direction()

func _keyboard_move_direction() -> Vector2:
	var direction := _mobile_move_direction
	if bool(_held_move_keys.get(KEY_A, false)) or bool(_held_move_keys.get(KEY_LEFT, false)):
		direction.x -= 1.0
	if bool(_held_move_keys.get(KEY_D, false)) or bool(_held_move_keys.get(KEY_RIGHT, false)):
		direction.x += 1.0
	if bool(_held_move_keys.get(KEY_W, false)) or bool(_held_move_keys.get(KEY_UP, false)):
		direction.y -= 1.0
	if bool(_held_move_keys.get(KEY_S, false)) or bool(_held_move_keys.get(KEY_DOWN, false)):
		direction.y += 1.0
	return direction.normalized() if direction.length_squared() > 1.0 else direction


func set_mobile_move_direction(direction: Vector2) -> void:
	_mobile_move_direction = direction.limit_length(1.0)
	if not _mobile_move_direction.is_zero_approx():
		reset_stationary_relic_state()


func reset_stationary_relic_state() -> void:
	var had_bonus := _has_stationary_relic_bonus()
	_stationary_seconds = 0.0
	_stationary_position = global_position
	if had_bonus:
		_update_after_stat_change()


func _has_stationary_relic_bonus() -> bool:
	for threshold in _stationary_thresholds:
		if _stationary_seconds >= threshold:
			return true
	return false


func _tick_stationary_relic_state(delta: float) -> void:
	# Cache thresholds when relics change; do not rebuild modifiers every frame.
	if not alive or not _read_move_input().is_zero_approx() or not global_position.is_equal_approx(_stationary_position):
		reset_stationary_relic_state()
		return
	if _stationary_thresholds.is_empty():
		return
	var previous := _stationary_seconds
	_stationary_seconds = minf(_stationary_seconds + maxf(delta, 0.0), _stationary_thresholds.back())
	for threshold in _stationary_thresholds:
		if previous < threshold and _stationary_seconds >= threshold:
			_update_after_stat_change()
			break


func _clear_move_input() -> void:
	_held_move_keys.clear()
	_mobile_move_direction = Vector2.ZERO
	has_move_destination = false
	velocity = Vector2.ZERO


func request_move(point: Vector2) -> void:
	move_destination = point
	has_move_destination = true
	reset_stationary_relic_state()


func accept_move_key(event: InputEventKey) -> bool:
	if MobileProfile.is_mobile() or not keyboard_movement:
		return false
	var code := event.physical_keycode if event.physical_keycode != 0 else event.keycode
	if code not in [KEY_A, KEY_D, KEY_W, KEY_S, KEY_LEFT, KEY_RIGHT, KEY_UP, KEY_DOWN]:
		return false
	_held_move_keys[code] = event.pressed
	return true


func _process_regeneration(delta: float) -> void:
	if not alive or delta <= 0.0:
		return
	var max_hp := int(get_stat("max_hp"))
	# 负回血只在战斗结算时按 0 处理：面板仍显示真实负值，但不会掉血。
	if current_hp < max_hp:
		_hp_regen_remainder += maxf(get_stat("hp_regen"), 0.0) * delta
		var hp_amount := floori(_hp_regen_remainder)
		if hp_amount > 0:
			_hp_regen_remainder -= float(hp_amount)
			heal(hp_amount)
	else:
		_hp_regen_remainder = 0.0

	var shield_regen := maxf(get_stat("shield_regen"), 0.0)
	if shield_regen <= 0.0:
		_shield_regen_remainder = 0.0
		return
	_shield_regen_remainder += shield_regen * delta
	var shield_amount := floori(_shield_regen_remainder)
	if shield_amount > 0:
		_shield_regen_remainder -= float(shield_amount)
		grant_shield(shield_amount)


func _set_facing(next_facing_right: bool) -> void:
	facing_right = next_facing_right
	if visual_anchor != null:
		visual_anchor.scale = Vector2(PLAYER_VISUAL_SCALE if facing_right else -PLAYER_VISUAL_SCALE, PLAYER_VISUAL_SCALE)
	elif sprite != null:
		sprite.flip_h = not facing_right


func _setup_visuals() -> void:
	if camera_2d != null:
		camera_2d.make_current()
	if visual_anchor != null:
		visual_anchor.scale = Vector2(PLAYER_VISUAL_SCALE if facing_right else -PLAYER_VISUAL_SCALE, PLAYER_VISUAL_SCALE)
	if sprite != null:
		sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		_apply_idle_visual()


func _configure_character_visuals(visuals: Dictionary) -> void:
	action_animator.configure(sprite, visuals)
	_configure_visual_body(visuals)
	_idle_texture = PLAYER_IDLE_TEXTURE
	_idle_frame_count = 4
	_walk_texture = PLAYER_WALK_TEXTURE
	var idle_path := str(visuals.get("idle", ""))
	var walk_path := str(visuals.get("walk", ""))
	if not idle_path.is_empty() and ResourceLoader.exists(idle_path):
		_idle_texture = load(idle_path) as Texture2D
		_idle_frame_count = maxi(1, int(visuals.get("idle_frames", 1)))
	if not walk_path.is_empty() and ResourceLoader.exists(walk_path):
		_walk_texture = load(walk_path) as Texture2D
	walk_frame_count = maxi(1, int(visuals.get("walk_frames", 4)))
	walk_animation_fps = maxf(0.0, float(visuals.get("walk_fps", 6.0)))
	_walk_animation_time = 0.0
	facing_right = true
	_setup_visuals()


func _configure_visual_body(visuals: Dictionary) -> void:
	# Absolute values keep character switching/reinitialization from compounding.
	# Pickup and weapon ranges remain gameplay stats, independent of body size.
	var factor := maxf(0.1, float(visuals.get("body_scale_percent", 100)) / 100.0)
	var body := get_node_or_null("CollisionShape2D") as CollisionShape2D
	if body != null:
		var circle := CircleShape2D.new()
		circle.radius = 12.0 * factor
		body.shape = circle
		body.position = Vector2(0, 15) * factor
	var marker := get_node_or_null("GroundMarker") as Node2D
	if marker != null:
		marker.scale = Vector2.ONE * 1.2 * factor
	var glow := get_node_or_null("VisibilityGlow") as Control
	if glow != null:
		glow.position = Vector2(-52, -56) * factor
		glow.size = Vector2(104, 112) * factor
	var anchor := get_node_or_null("WeaponAnchor") as Node2D
	if anchor != null:
		anchor.position = Vector2(3, -1.2) * factor


func _sync_camera(delta: float = 0.0) -> void:
	if camera_2d != null:
		if not camera_2d.is_current():
			return
		# The phone profile lifts the whole canvas, camera included, so the hero
		# grows together with the interface instead of shrinking beside it.
		# Viewport-relative composition also survives zoom, resizing and blink drag.
		var framing_y := get_viewport_rect().size.y * (0.5 - CAMERA_SUBJECT_Y)
		camera_2d.offset.y = roundf(framing_y) / camera_2d.zoom.y
		var target := global_position
		if _blink_camera_remaining > 0.0:
			_blink_camera_remaining = maxf(0.0, _blink_camera_remaining - delta)
			var ratio := _blink_camera_remaining / BLINK_CAMERA_DRAG_SECONDS
			# Ease out to the live player position, so new movement remains responsive.
			target = _blink_camera_origin.lerp(global_position, 1.0 - ratio * ratio * ratio)
		# Snap the view only; physics keeps its subpixel movement precision.
		camera_2d.global_position = target.round()


func _update_walk_animation(direction: Vector2, delta: float) -> void:
	if sprite == null:
		return
	if action_animator.enabled:
		action_animator.tick(delta, not direction.is_zero_approx())
		var visual_direction := direction
		if action_animator.action.begins_with("jump_") or (direction.is_zero_approx() and not action_animator.action.is_empty()):
			visual_direction = action_animator.facing_direction
		if not is_zero_approx(visual_direction.x):
			_set_facing(visual_direction.x > 0.0)
		return
	if not is_mobility_moving() and not is_zero_approx(direction.x):
		_set_facing(direction.x > 0.0)
	if direction.length_squared() <= 0.0:
		_walk_animation_time = 0.0
		_apply_idle_visual()
		return
	_apply_walk_visual()
	if walk_frame_count <= 1 or walk_animation_fps <= 0.0:
		sprite.frame = 0
		return

	_walk_animation_time += delta
	var frame_index := int(floorf(_walk_animation_time * walk_animation_fps)) % walk_frame_count
	sprite.frame = frame_index


func _apply_idle_visual() -> void:
	if sprite == null:
		return
	if action_animator.enabled:
		action_animator.reset()
		return
	sprite.texture = _idle_texture
	sprite.hframes = _idle_frame_count
	sprite.frame = 0


func _apply_walk_visual() -> void:
	if sprite != null:
		sprite.texture = _walk_texture
		sprite.hframes = maxi(walk_frame_count, 1)


func play_weapon_action(weapon_id: String, runtime: Node = null, sustain_seconds: float = 0.0, attack_direction: Vector2 = Vector2.ZERO) -> void:
	if not alive or not action_animator.enabled:
		return
	if is_mobility_moving() and _mobility_owner.get_ref().has_method("owns_jump_animation"):
		return
	if weapon_id == "weapon_furnace": return
	# Side-view art keeps its current side for a strictly vertical cast.
	var direction := attack_direction if not is_zero_approx(attack_direction.x) else (Vector2.RIGHT if facing_right else Vector2.LEFT)
	var move_direction := movement_intent()
	if weapon_id in ["weapon_kunyu_ritual_tome", "weapon_copper_lamp"]:
		action_animator.start_sustain(runtime, sustain_seconds, direction)
	elif weapon_id not in ["weapon_dash_blade", "weapon_hand_cannon", "weapon_star_tome", "weapon_saber"]:
		# The new strip depicts forward steps. Retreating casts retain the
		# planted punch until a dedicated backward-walking attack is available.
		var advancing := move_direction.dot(direction.normalized()) > 0.001
		action_animator.play("move_attack" if advancing else "attack", direction)
	else:
		return # Mobility has already selected its pose and facing from the motion.
	var visual_direction := direction if move_direction.is_zero_approx() else move_direction
	if not is_zero_approx(visual_direction.x):
		_set_facing(visual_direction.x > 0.0)


func play_mobility_action(weapon_id: String, displacement: Vector2, attack_direction: Vector2 = Vector2.ZERO) -> void:
	if not alive or not action_animator.enabled:
		return
	var backward := weapon_id == "weapon_hand_cannon"
	var direction := Vector2.RIGHT if facing_right else Vector2.LEFT
	var move_direction := movement_intent()
	if not move_direction.is_zero_approx():
		if not is_zero_approx(move_direction.x):
			direction = Vector2.RIGHT if move_direction.x > 0.0 else Vector2.LEFT
		if not is_zero_approx(displacement.x):
			backward = displacement.dot(direction) < -0.001
	elif weapon_id == "weapon_star_tome":
		backward = displacement.dot(direction) < -0.001
	else:
		# A dash faces its landing; recoil faces the shot, opposite its travel.
		var desired := attack_direction if backward else displacement
		if desired.is_zero_approx():
			desired = -displacement if backward else attack_direction
		if not is_zero_approx(desired.x):
			direction = desired
	_set_facing(direction.x > 0.0)
	action_animator.play("jump_backward" if backward else "jump_forward", direction)


func _resolve_start_weapons(data: Dictionary, override_weapon_ids: Array[String]) -> Array[String]:
	var resolved: Array[String] = []
	var raw_weapon_ids: Array = override_weapon_ids if not override_weapon_ids.is_empty() else data.get("start_weapons", [])
	for weapon_id in raw_weapon_ids:
		var text_id := str(weapon_id)
		# Phones cannot steer a mobility weapon, so it is never granted there.
		if not text_id.is_empty() and MobileProfile.weapon_available(text_id):
			resolved.append(text_id)
	return resolved


func _apply_modifier_list(modifier_data_list: Array) -> void:
	for modifier_data in modifier_data_list:
		if modifier_data is Dictionary:
			modifier_stack.add_modifier_from_dictionary(modifier_data)


func _update_after_stat_change() -> void:
	# Compare completed modifier sets. A rebuild must not grant spent revives
	# when an existing relic is temporarily removed and reapplied.
	if _modifier_update_depth > 0:
		return
	var configured_revives := int(get_stat("revive_count"))
	if configured_revives > _configured_revive_count:
		remaining_revives += configured_revives - _configured_revive_count
	_configured_revive_count = configured_revives
	remaining_revives = mini(remaining_revives, configured_revives)
	current_hp = mini(current_hp, int(get_stat("max_hp")))
	_update_pickup_radius()
	_refresh_relic_dynamic_effects()
	hp_changed.emit(current_hp, int(get_stat("max_hp")), current_shield)
	stats_changed.emit()


func _refresh_relic_dynamic_effects() -> void:
	if _refreshing_relic_dynamic_effects or _modifier_update_depth > 0:
		return
	_refreshing_relic_dynamic_effects = true
	var previous_values := modifier_stack.get_values_by_source_type("relic_dynamic")
	modifier_stack.remove_by_source_type("relic_dynamic")
	var ordered_effects := _get_ordered_dynamic_effects()
	_stationary_thresholds.clear()
	for effect in ordered_effects:
		if str(effect.get("condition", "")) == "stationary_seconds":
			var threshold := maxf(float(effect.get("threshold", 1.0)), 0.001)
			if not _stationary_thresholds.has(threshold):
				_stationary_thresholds.append(threshold)
	_stationary_thresholds.sort()
	if _stationary_thresholds.is_empty():
		_stationary_seconds = 0.0
	for effect in ordered_effects:
		var effect_type := str(effect.get("effect", ""))
		var target_stat := str(effect.get("stat", effect.get("target_stat", "")))
		if not StatDefinitions.has_stat(target_stat):
			continue
		var active := false
		if effect_type == BattleFinanceSystem.EFFECT_CONDITIONAL_STAT:
			active = _is_relic_condition_active(effect)
		elif effect_type == BattleFinanceSystem.EFFECT_DERIVED_STAT_FROM_PLAYER_STAT:
			active = true
		if not active:
			continue
		var value := float(effect.get("value", 0.0))
		if effect_type == BattleFinanceSystem.EFFECT_DERIVED_STAT_FROM_PLAYER_STAT:
			var source_stat := str(effect.get("source_stat", ""))
			if not StatDefinitions.has_stat(source_stat):
				continue
			var divisor := maxf(float(effect.get("divisor", 1.0)), 0.0001)
			var per_unit := float(effect.get("per_unit", 1.0))
			var source_value := get_stat(source_stat)
			if bool(effect.get("positive_source_only", false)):
				source_value = maxf(source_value, 0.0)
			value = floorf(source_value / divisor) * per_unit
		var instance_id := str(effect.get("relic_instance_id", "relic"))
		var effect_index := int(effect.get("relic_runtime_effect_index", 0))
		var modifier_id := "relic_dynamic_%s_%d" % [instance_id, effect_index]
		if _is_stat_increase_blocked(target_stat):
			value = minf(value, float(previous_values.get(modifier_id, 0.0)))
		if is_zero_approx(value):
			continue
		modifier_stack.add_modifier_from_dictionary({
			"id": modifier_id,
			"source_type": "relic_dynamic",
			"source_id": instance_id,
			"target_scope": "player",
			"stat": target_stat,
			"operation": Modifier.OPERATION_ADD_FLAT,
			"value": value,
			"duration": Modifier.PERMANENT_DURATION,
			"stack_rule": Modifier.STACK_RULE_UNIQUE,
		})
	_refreshing_relic_dynamic_effects = false


func _get_ordered_dynamic_effects() -> Array[Dictionary]:
	# Resolve all contributions to a source stat before any dependent stat.
	var groups := {}
	var dependencies := {}
	for effect in get_active_relic_runtime_effects(BattleFinanceSystem.TRIGGER_DYNAMIC):
		var kind := str(effect.get("effect", ""))
		if kind not in [BattleFinanceSystem.EFFECT_CONDITIONAL_STAT, BattleFinanceSystem.EFFECT_DERIVED_STAT_FROM_PLAYER_STAT]:
			continue
		var target := str(effect.get("stat", effect.get("target_stat", "")))
		if not groups.has(target):
			groups[target] = []
			dependencies[target] = []
		groups[target].append(effect)
		var source := str(effect.get("source_stat", ""))
		if str(effect.get("condition", "")) == "humanity_below":
			source = "humanity"
		elif str(effect.get("condition", "")) == "hp_percent_below":
			source = "max_hp"
		if not source.is_empty():
			dependencies[target].append(source)
	var ordered: Array[Dictionary] = []
	var pending: Array = groups.keys()
	pending.sort()
	while not pending.is_empty():
		var progressed := false
		for target in pending.duplicate():
			var ready := true
			for source in dependencies[target]:
				if pending.has(source):
					ready = false
			if not ready:
				continue
			for effect in groups[target]:
				ordered.append(effect)
			pending.erase(target)
			progressed = true
		if not progressed:
			push_warning("Cyclic relic stat dependencies: %s" % str(pending))
			break
	return ordered


func _is_relic_condition_active(effect: Dictionary) -> bool:
	var condition := str(effect.get("condition", ""))
	var threshold := float(effect.get("threshold", 0.0))
	match condition:
		"hp_percent_below":
			var max_hp := maxf(float(get_stat("max_hp")), 1.0)
			return float(current_hp) / max_hp * 100.0 < threshold
		"humanity_below":
			return get_stat("humanity") < threshold
		"stationary_seconds":
			return alive and _stationary_seconds >= threshold
	return false


func _process_relic_runtime_trigger(trigger: String) -> void:
	var effects := get_active_relic_runtime_effects(trigger)
	var values: Array[float] = []
	# Resolve conditional amounts before any effect changes the triggering stats.
	for effect in effects:
		var value := float(effect.get("value", 0.0))
		if str(effect.get("effect", "")) == BattleFinanceSystem.EFFECT_ADD_STAT and effect.has("condition"):
			if not _is_relic_condition_active(effect):
				value = float(effect.get("else_value", 0.0))
		values.append(value)
	for index in effects.size():
		var effect: Dictionary = effects[index]
		var effect_type := str(effect.get("effect", ""))
		match effect_type:
			BattleFinanceSystem.EFFECT_ADD_STAT:
				var target_stat := str(effect.get("stat", ""))
				if not StatDefinitions.has_stat(target_stat):
					continue
				_relic_runtime_sequence += 1
				add_runtime_modifier({
					"id": "relic_runtime_%d" % _relic_runtime_sequence,
					"source_type": "relic_runtime",
					"source_id": str(effect.get("relic_instance_id", "")),
					"target_scope": "player",
					"stat": target_stat,
					"operation": str(effect.get("operation", Modifier.OPERATION_ADD_FLAT)),
					"value": values[index],
					"duration": Modifier.PERMANENT_DURATION,
					"stack_rule": Modifier.STACK_RULE_STACK_ADD,
				})
			BattleFinanceSystem.EFFECT_GRANT_SHIELD:
				grant_shield(int(effect.get("value", 0)))
			BattleFinanceSystem.EFFECT_HEAL:
				heal(int(effect.get("value", 0)))


func _update_pickup_radius() -> void:
	if pickup_shape == null:
		return
	var circle := pickup_shape.shape as CircleShape2D
	if circle == null:
		circle = CircleShape2D.new()
		pickup_shape.shape = circle
	circle.radius = maxf(get_stat("pickup_radius"), 1.0)


func _die(source_id: String = "") -> void:
	if not alive or _resolving_death:
		return
	_resolving_death = true
	reset_stationary_relic_state()
	if _try_revive():
		_resolving_death = false
		return
	# Paid protection is a fallback after ordinary revive charges are exhausted.
	lethal_damage.emit()
	if current_hp <= 0:
		alive = false
		if is_instance_valid(walk_audio):
			walk_audio.stop()
		_clear_revive_blink()
		_clear_revive_wings()
		velocity = Vector2.ZERO
		died.emit()
		print("[PlayerController] player died, source=%s" % source_id)
	_resolving_death = false


func _try_revive() -> bool:
	if remaining_revives <= 0:
		return false
	remaining_revives -= 1
	return revive_from_lethal_damage(REVIVE_HEALTH_PERCENT * 100.0)


func revive_from_lethal_damage(health_percent: float) -> bool:
	if not alive or current_hp > 0 or health_percent <= 0.0:
		return false
	current_hp = maxi(1, ceili(get_stat("max_hp") * clampf(health_percent / 100.0, 0.0, 1.0)))
	current_shield = 0
	_invincibility_timer = REVIVE_INVINCIBILITY_SECONDS
	_grant_control_immunity(REVIVE_INVINCIBILITY_SECONDS)
	_clear_revive_blink()
	_start_protection_effect("revive")
	_start_revive_wings()
	_update_after_stat_change()
	revived.emit(remaining_revives)
	_process_relic_runtime_trigger(BattleFinanceSystem.TRIGGER_ON_REVIVE)
	print("[PlayerController] player revived, remaining=%d" % remaining_revives)
	return true
