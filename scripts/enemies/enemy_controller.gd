extends CharacterBody2D
class_name EnemyController

signal died(enemy: EnemyController, drop_table_id: String, global_position: Vector2)
signal contact_damaged(player: PlayerController, damage: int)
signal damage_received(source_id: String, damage: int)

const DEFAULT_ENEMY_ID: String = "enemy_mutated_grub"
const DEFAULT_KNOCKBACK_SPEED: float = 450.0
const DEFAULT_KNOCKBACK_SECONDS: float = 0.18
const CONTACT_MARGIN: float = 1.0
const CHASE_ACCELERATION: float = 900.0
const DAMAGE_NUMBER_FONT: Font = preload("res://assets/font/VT323-Regular.ttf")
const DAMAGE_NUMBER_FONT_SIZE: int = 18
const DAMAGE_NUMBER_CRITICAL_FONT_SIZE: int = 26
const DAMAGE_NUMBER_CRITICAL_SHAKE_SECONDS: float = 0.30
const DAMAGE_NUMBER_SIZE: Vector2 = Vector2(76.0, 34.0)
const DAMAGE_NUMBER_OFFSET: Vector2 = Vector2(0.0, -36.0)
const DAMAGE_NUMBER_RISE: float = 42.0
const DAMAGE_NUMBER_ANIMATION_SECONDS: float = 0.62
const MAX_DAMAGE_NUMBERS := 160
const DAMAGE_NUMBER_POOL_META := &"_idle_damage_numbers"
const DAMAGE_NUMBER_ANIMATOR = preload("res://scripts/effects/damage_number_animator.gd")
const DAMAGE_NUMBER_LAYER = preload("res://scripts/effects/damage_number_layer.gd")
## While true, DamageNumberLayer draws the pool and the labels draw nothing.
const BATCHED_NUMBERS_FLAG := "damage_numbers_batched"
static var active_damage_numbers := 0
static var _damage_number_themes: Dictionary = {}
## Micro-optimisation: the wet-duration setter is skipped when the value would not
## change. Control resistance, elite super-armor counting, slow updates,
## reactions and damage settlement all still run, so observable state is identical.
static var skip_unchanged_wet_writes: bool = false
const MAX_MOVE_SPEED_MULTIPLIER: float = 1.3
const DEATH_FADE_SECONDS: float = 0.2
const LIGHTNING_STUN_MAX_SECONDS: float = 3.0
const LIGHTNING_STATUS_VISUAL_SCRIPT: Script = preload("res://scripts/effects/lightning_status_visual.gd")
const ENEMY_STATUS_VISUAL_SCRIPT: Script = preload("res://scripts/effects/enemy_status_visual.gd")
const SUPER_ARMOR_VISUAL = preload("res://scripts/effects/enemy_super_armor_visual.gd")
const HIT_VISUAL = preload("res://scripts/effects/enemy_hit_visual.gd")
const HIT_VISUAL_QUEUE = preload("res://scripts/effects/enemy_hit_visual_queue.gd")
const GROUND_SHADOW = preload("res://scripts/effects/enemy_ground_shadow.gd")
const SUPER_ARMOR_SECONDS := 2.0
const SUPER_ARMOR_COOLDOWN_SECONDS := 5.0
const SUPER_ARMOR_CONTROL_WINDOW := 2.0
const SUPER_ARMOR_CONTROL_INTERVAL := 0.3
const SUPER_ARMOR_CONTROL_COUNT := 3
## Fraction of the wet slow applied by a `persistent_wet` source, which carries no
## slow parameter of its own.
const DEFAULT_PERSISTENT_WET_SLOW := 0.8
## Enemies share one physics layer, so their authored capsules push each other
## apart instead of stacking. The physics body is also the hit body, so weapons
## still read the authored capsule.
const ENEMY_BODY_LAYER := 2

@export var enemy_id: String = DEFAULT_ENEMY_ID
@export var auto_initialize_on_ready: bool = true
## A/B switch for the crowd-spacing pass; passing --no-enemy-collision keeps the
## authored body but lets bodies overlap.
@export var enemy_body_collision: bool = not ("--no-enemy-collision" in OS.get_cmdline_user_args())
@export var knockback_speed: float = DEFAULT_KNOCKBACK_SPEED
@export var knockback_seconds: float = DEFAULT_KNOCKBACK_SECONDS
@export var idle_texture: Texture2D
@export var move_texture: Texture2D
@export_range(1, 64, 1) var move_frame_count: int = 3
@export var move_frame_duration: float = 0.14

var enemy_data: Dictionary = {}
var modifier_stack: ModifierStack = ModifierStack.new()
var current_hp: int = 0
var alive: bool = true
var final_hit_resolver: Callable
var has_contact_damaged: bool = false
var target_player: PlayerController = null
var challenge_target: Node2D = null
var body_scale_multiplier := 1.0
var use_cached_crowd_chase := false
var use_crowd_separation := false
var _crowd_chase_direction := Vector2.ZERO
var _crowd_chase_destination := Vector2.INF
var _crowd_chase_due := -1
var night_speed_player_ratio := 0.0
var night_speed_player_gap := 0.0
var night_speed_base := 0.0
var night_base_damage: Dictionary = {}

var _knockback_timer: float = 0.0
var _knockback_velocity: Vector2 = Vector2.ZERO
var _knockback_deceleration: float = 0.0
var _status_visual: Node
var status_visual_revision := 0:
	set(value):
		status_visual_revision = value
		if is_instance_valid(_status_visual): _status_visual.request_sync()
var _burning_remaining: float = 0.0:
	set(value):
		if (_burning_remaining > 0.0) != (value > 0.0): status_visual_revision += 1
		_burning_remaining = value
var _burn_tick_timer: float = 0.0
var _burn_damage_per_tick: float = 0.0
var _burn_damage_remainder: float = 0.0
var _burn_source_id: String = ""
var _burn_sources: Dictionary = {}
var _holy_flame: bool = false:
	set(value):
		if _holy_flame != value: status_visual_revision += 1
		_holy_flame = value
var _dark_flame: bool = false:
	set(value):
		if _dark_flame != value: status_visual_revision += 1
		_dark_flame = value
var _stunned_remaining: float = 0.0
var _slowed_remaining: float = 0.0:
	set(value):
		if (_slowed_remaining > 0.0) != (value > 0.0): status_visual_revision += 1
		_slowed_remaining = value
var _slow_multiplier: float = 1.0
var _wet_remaining: float = 0.0:
	set(value):
		if (_wet_remaining > 0.0) != (value > 0.0): status_visual_revision += 1
		_wet_remaining = value
var _wet_slow_multiplier: float = 1.0
## Wet that keeps slowing but is not consumed by freezing, so thaw re-wets the
## target instead of leaving it dry. Refreshed by sources with the
## `persistent_wet` trait.
var _persistent_wet_remaining: float = 0.0:
	set(value):
		if (_persistent_wet_remaining > 0.0) != (value > 0.0): status_visual_revision += 1
		_persistent_wet_remaining = value
var _frozen_remaining: float = 0.0:
	set(value):
		if (_frozen_remaining > 0.0) != (value > 0.0): status_visual_revision += 1
		_frozen_remaining = value
var _thaw_reaction_data: Dictionary = {}
var _light_freeze_reacted: bool = false
var _light_remaining: float = 0.0:
	set(value):
		if (_light_remaining > 0.0) != (value > 0.0): status_visual_revision += 1
		_light_remaining = value
var _blinded_remaining: float = 0.0:
	set(value):
		if (_blinded_remaining > 0.0) != (value > 0.0): status_visual_revision += 1
		_blinded_remaining = value
var _blind_retrigger_remaining := 0.0
var _base_sprite_modulate: Color = Color.WHITE
var _base_sprite_modulate_captured: bool = false
var _cavern_scenery: Node2D = null
var _lightning_visual: Node2D = null
var _super_armor_visual: Node2D = null
var _hit_visual: Node = null
var _hit_visual_pending := false
var _super_armor_remaining := 0.0
var _super_armor_cooldown := 0.0
var _super_armor_clock := 0.0
var _super_armor_control_times: Array[float] = []
var _is_move_animation_active: bool = false
var _move_animation_frame: int = 0
var _move_animation_timer: float = 0.0
var _contact_probe := CircleShape2D.new()
var _contact_body: CollisionShape2D
var _contact_player_body: CollisionShape2D
var _bunker_route := EvacuationBunker.Route.new()
var _terrain_route := BattleTerrainObstacle.Route.new()


@onready var sprite: Sprite2D = get_node_or_null("Sprite2D")
var _spatial_tracking := false


func _spatial_tracking_marker() -> void:
	pass


func _notification(what: int) -> void:
	if _spatial_tracking and what in [NOTIFICATION_LOCAL_TRANSFORM_CHANGED, NOTIFICATION_PARENTED]:
		EnemyRegistry.invalidate_spatial()


func _ready() -> void:
	add_to_group("enemies")
	set_collision_mask_value(EvacuationBunker.ENEMY_BARRIER_LAYER, true)
	set_collision_mask_value(BattleTerrainObstacle.TERRAIN_LAYER, true)
	if enemy_body_collision:
		set_collision_mask_value(ENEMY_BODY_LAYER, true)
	# Streamed scenery (rocks, trees) has its own layer; enemies are solid against it too,
	# otherwise they walk visibly through obstacles. The terrain route below keeps them
	# from getting pinned on one.
	set_collision_mask_value(BattleTerrainObstacle.SCENERY_LAYER, true)
	_cavern_scenery = get_tree().get_first_node_in_group("battle_cavern") as Node2D
	EnemyRegistry.register_enemy(self)
	_spatial_tracking = true
	set_notify_local_transform(true)
	if idle_texture == null and sprite != null:
		idle_texture = sprite.texture
	_set_movement_visual(false, 0.0)
	_capture_base_sprite_modulate()
	_status_visual = ENEMY_STATUS_VISUAL_SCRIPT.new()
	_status_visual.name = "EnemyStatusVisual"
	add_child(_status_visual)
	if auto_initialize_on_ready:
		initialize(enemy_id)
	var ground_shadow := GROUND_SHADOW.new()
	ground_shadow.name = "GroundShadow"
	add_child(ground_shadow)
	ground_shadow.configure(self)


func _exit_tree() -> void:
	_hit_visual_pending = false
	_spatial_tracking = false
	if is_instance_valid(EnemyRegistry):
		EnemyRegistry.unregister_enemy(self)


func apply_body_scale(multiplier: float) -> void:
	# Scale the body and art together. Skill telegraphs keep their authored ranges.
	var ratio := multiplier / body_scale_multiplier
	body_scale_multiplier = multiplier
	var body := get_node_or_null("CollisionShape2D") as CollisionShape2D
	if body != null:
		body.scale *= ratio
		body.position *= ratio
	if sprite != null:
		sprite.scale *= ratio
		sprite.position *= ratio


func _physics_process(delta: float) -> void:
	var profiled := FrameProfiler.begin()
	_physics_process_body(delta)
	FrameProfiler.finish(&"enemy_tick", profiled)


func _physics_process_body(delta: float) -> void:
	if not alive:
		_set_movement_visual(false, delta)
		return
	if bool(GameGlobal.get_runtime_flag("battle_runtime_paused", false)):
		velocity = Vector2.ZERO
		_set_movement_visual(false, delta)
		return
	_tick_super_armor(delta)
	_process_burning(delta)
	if not alive:
		return
	_stunned_remaining = maxf(_stunned_remaining - delta, 0.0)
	_slowed_remaining = maxf(_slowed_remaining - delta, 0.0)
	_wet_remaining = maxf(_wet_remaining - delta, 0.0)
	_persistent_wet_remaining = maxf(_persistent_wet_remaining - delta, 0.0)
	_process_freeze(delta)
	_light_remaining = maxf(_light_remaining - delta, 0.0)
	_blinded_remaining = maxf(_blinded_remaining - delta, 0.0)
	_blind_retrigger_remaining = maxf(_blind_retrigger_remaining - delta, 0.0)
	if _wet_remaining <= 0.0 and _persistent_wet_remaining <= 0.0:
		_wet_slow_multiplier = 1.0
	if _slowed_remaining <= 0.0:
		_slow_multiplier = 1.0
	if _stunned_remaining > 0.0 or _frozen_remaining > 0.0 or _blinded_remaining > 0.0:
		_on_control_interrupted()
		velocity = Vector2.ZERO
		_set_movement_visual(false, delta)
		return
	# Darkness is not a moving wall. Attack entry points check visibility;
	# an active skill keeps its own timing and movement rules.
	if (not _has_challenge_target() or is_movement_locked()) and _process_special_behavior(delta):
		return
	if _knockback_timer > 0.0:
		_knockback_timer = maxf(_knockback_timer - delta, 0.0)
		velocity = velocity.move_toward(Vector2.ZERO, _knockback_deceleration * delta)
		_knockback_velocity = velocity
		_move_with_profiled_slide()
		_set_movement_visual(true, delta)
		return
	_process_chase()
	_process_contact_damage()


func _process_special_behavior(_delta: float) -> bool:
	return false

func is_in_visible_combat_area() -> bool:
	if not is_instance_valid(_cavern_scenery): return true
	var direction: Vector2 = _cavern_scenery.get_darkness_entry_direction(global_position)
	return direction.is_zero_approx()


func is_movement_locked() -> bool:
	return false


func _on_control_interrupted() -> void:
	pass


func initialize(target_enemy_id: String, player: PlayerController = null, runtime_modifiers: Array = []) -> bool:
	var data: Dictionary = DataRegistry.get_record("enemies", target_enemy_id)
	if data.is_empty():
		push_error("[EnemyController] missing enemy config: %s" % target_enemy_id)
		return false
	enemy_id = target_enemy_id
	enemy_data = data
	night_speed_player_ratio = 0.0
	night_speed_player_gap = 0.0
	night_speed_base = 0.0
	night_base_damage.clear()
	_hit_visual_pending = false
	if is_instance_valid(_hit_visual): _hit_visual.reset()
	_reset_super_armor()
	modifier_stack.cache_enabled = true
	modifier_stack.set_base_stats(data.get("base_stats", {}))
	if MobileProfile.is_mobile():
		modifier_stack.set_base_stat("move_speed", float(data.get("base_stats", {}).get("move_speed", 0.0)) + 15.0)
	_apply_runtime_modifiers(runtime_modifiers)
	current_hp = int(get_stat("max_hp"))
	target_player = player
	alive = true
	_knockback_timer = 0.0
	_knockback_velocity = Vector2.ZERO
	_knockback_deceleration = 0.0
	has_contact_damaged = false
	_burning_remaining = 0.0
	_burn_tick_timer = 0.0
	_burn_damage_per_tick = 0.0
	_burn_damage_remainder = 0.0
	_burn_source_id = ""
	_burn_sources.clear()
	_holy_flame = false
	_dark_flame = false
	_stunned_remaining = 0.0
	_slowed_remaining = 0.0
	_slow_multiplier = 1.0
	_wet_remaining = 0.0
	_persistent_wet_remaining = 0.0
	_wet_slow_multiplier = 1.0
	_frozen_remaining = 0.0
	_thaw_reaction_data.clear()
	_light_freeze_reacted = false
	_light_remaining = 0.0
	_blinded_remaining = 0.0
	_blind_retrigger_remaining = 0.0
	return true


func set_target_player(player: PlayerController) -> void:
	target_player = player


func add_runtime_modifier(modifier_data: Dictionary) -> bool:
	var modifier: Modifier = modifier_stack.add_modifier_from_dictionary(modifier_data)
	return modifier != null


func add_runtime_modifiers(modifier_data_list: Array) -> void:
	for modifier_data in modifier_data_list:
		if modifier_data is Dictionary:
			add_runtime_modifier(modifier_data)


func _apply_runtime_modifiers(modifier_data_list: Array) -> void:
	add_runtime_modifiers(modifier_data_list)


func get_stat(stat_id: String, fallback_base_value: float = 0.0) -> float:
	var value := modifier_stack.get_stat(stat_id, fallback_base_value)
	if night_base_damage.has(stat_id):
		var bonus := maxf(0.0, 1.0 + modifier_stack.get_stat("damage_percent") / 100.0)
		if bonus > 0.0:
			return minf(value, night_damage_limit(float(night_base_damage[stat_id]) * bonus) / bonus)
	return limit_night_speed(value) if stat_id == "move_speed" else value


func night_damage_limit(original_raw: float) -> float:
	if not is_instance_valid(target_player): return original_raw
	var mitigation := maxf(0.000001, target_player.get_stat("damage_taken_percent", 100.0) / 100.0)
	# Integer raw damage must still round to no more than floor(max HP / 3).
	var health_limit := floorf(target_player.get_stat("max_hp") / 3.0)
	var raw_limit := floorf((health_limit + 0.499999) / mitigation)
	return maxf(roundf(original_raw), raw_limit)


func player_attack_damage(stat: String, attack_multiplier := 1.0) -> int:
	var bonus := (1.0 + get_stat("damage_percent") / 100.0) * attack_multiplier
	var raw := roundi(modifier_stack.get_stat(stat) * bonus)
	if night_base_damage.has(stat):
		raw = mini(raw, int(night_damage_limit(float(night_base_damage[stat]) * bonus)))
	return raw


func limit_night_speed(speed: float) -> float:
	if night_speed_player_ratio > 0.0 and is_instance_valid(target_player):
		var cap := maxf(0.0,target_player.get_stat("move_speed")*night_speed_player_ratio-night_speed_player_gap)
		return minf(speed,maxf(night_speed_base,cap))
	return speed


func get_chase_speed() -> float:
	var speed := get_stat("move_speed")
	if night_speed_player_ratio > 0.0: return speed
	var base_speed := float(modifier_stack.base_stats.get("move_speed",speed))
	return minf(speed,base_speed*MAX_MOVE_SPEED_MULTIPLIER)


func apply_burning(duration: float, damage_per_tick: float, source_id: String = "", holy_flame: bool = false, dark_flame: bool = false) -> void:
	if not alive:
		return
	if _burning_remaining <= 0.0:
		clear_burning()
	_burning_remaining = maxf(_burning_remaining, duration)
	# One contribution per weapon for the lifetime of this burn. Reapplication
	# refreshes the shared duration without replacing or adding its damage.
	if not _burn_sources.has(source_id):
		_burn_sources[source_id] = {"damage": maxf(damage_per_tick, 0.0), "remainder": 0.0}
		_burn_damage_per_tick += maxf(damage_per_tick, 0.0)
	_burn_source_id = source_id if _burn_sources.size() == 1 else ""
	if dark_flame:
		_dark_flame = true
		_holy_flame = false
	elif holy_flame or _light_remaining > 0.0:
		_holy_flame = true
		_dark_flame = false
	_burn_tick_timer = minf(_burn_tick_timer, 0.5) if _burn_tick_timer > 0.0 else 0.5


func apply_slow(duration: float, multiplier: float) -> void:
	if not alive or duration <= 0.0 or multiplier >= 1.0 or not can_receive_control():
		return
	var susceptibility := get_control_multiplier()
	_slowed_remaining = maxf(_slowed_remaining, duration * susceptibility)
	_slow_multiplier = minf(_slow_multiplier, lerpf(1.0, clampf(multiplier, 0.05, 1.0), susceptibility))


func apply_wet(duration: float = 5.0, slow_multiplier: float = 0.8) -> void:
	if not alive or duration <= 0.0:
		return
	# Wet still participates in elemental damage reactions; only its slow is control.
	# Control accounting runs before the write so the elite window is never skipped.
	var allow_slow := can_receive_control(slow_multiplier < 1.0)
	var susceptibility := get_control_multiplier()
	_write_wet_remaining(maxf(_wet_remaining, duration * susceptibility), false)
	if allow_slow:
		_wet_slow_multiplier = minf(_wet_slow_multiplier, lerpf(1.0, clampf(slow_multiplier, 0.05, 1.0), susceptibility))


## Wet from a `persistent_wet` source: it slows like ordinary wet, but freezing
## does not consume it, so thaw re-applies it instead of leaving the target dry.
func apply_persistent_wet(duration: float = 5.0) -> void:
	if not alive or duration <= 0.0:
		return
	var allow_slow := can_receive_control(true)
	var susceptibility := get_control_multiplier()
	_write_wet_remaining(maxf(_persistent_wet_remaining, duration * susceptibility), true)
	if allow_slow:
		_wet_slow_multiplier = minf(_wet_slow_multiplier, lerpf(1.0, DEFAULT_PERSISTENT_WET_SLOW, susceptibility))


func has_persistent_wet() -> bool:
	return _persistent_wet_remaining > 0.0


## Water contacts take the short wet-refresh path unless a reaction is waiting:
## burning means steam, and a slowed-but-not-frozen body freezes on contact.
func needs_water_reaction() -> bool:
	return has_status("burning") or (has_status("slowed") and not has_status("frozen"))


## Freeze consumes ordinary wet and reports it; persistent wet survives instead.
func consume_wet() -> bool:
	if not alive or has_persistent_wet():
		return false
	var had_wet := _wet_remaining > 0.0
	_wet_remaining = 0.0
	_wet_slow_multiplier = 1.0
	return had_wet


func _write_wet_remaining(value: float, persistent: bool) -> void:
	# Only the redundant setter call is skipped; nothing else in apply_wet is.
	if skip_unchanged_wet_writes:
		if persistent:
			if is_equal_approx(_persistent_wet_remaining, value): return
		elif is_equal_approx(_wet_remaining, value):
			return
	if persistent:
		_persistent_wet_remaining = value
	else:
		_wet_remaining = value


func clear_wet() -> void:
	_wet_remaining = 0.0
	_persistent_wet_remaining = 0.0
	_wet_slow_multiplier = 1.0


func apply_freeze(duration: float = 1.0, thaw_reaction_data: Dictionary = {}) -> void:
	if not alive or duration <= 0.0 or not can_receive_control():
		return
	if _frozen_remaining <= 0.0:
		_light_freeze_reacted = false
	_frozen_remaining = maxf(_frozen_remaining, minf(duration, 3.0) * get_control_multiplier())
	_slowed_remaining = 0.0
	_slow_multiplier = 1.0
	_thaw_reaction_data = thaw_reaction_data.duplicate()


func _process_freeze(delta: float) -> void:
	if _frozen_remaining <= 0.0:
		return
	_frozen_remaining = maxf(_frozen_remaining - delta, 0.0)
	if _frozen_remaining > 0.0:
		return
	_light_freeze_reacted = false
	if not _thaw_reaction_data.is_empty():
		var data := _thaw_reaction_data.duplicate()
		_thaw_reaction_data.clear()
		data["parent"] = get_parent()
		data["hit_position"] = global_position
		var resolver: Script = load("res://scripts/effects/element_reaction_resolver.gd")
		resolver.apply_element(self, "water", data)
		resolver.emit_feedback(get_parent(), "thaw", global_position)


func claim_light_reflection() -> bool:
	if not has_status("frozen") or not has_status("light") or _light_freeze_reacted:
		return false
	_light_freeze_reacted = true
	return true


func apply_light(duration: float = 5.0) -> void:
	if not alive:
		return
	_light_remaining = maxf(_light_remaining, minf(duration, 10.0))
	if _burning_remaining > 0.0:
		_holy_flame = true
		_dark_flame = false


func clear_light() -> void:
	_light_remaining = 0.0
	_holy_flame = false


func apply_blind(duration: float = 2.0, retrigger_interval: float = 0.0) -> void:
	if not alive or duration <= 0.0:
		return
	if (retrigger_interval <= 0.0 or _blind_retrigger_remaining <= 0.0) and can_receive_control():
		_blinded_remaining = maxf(_blinded_remaining, minf(duration, 5.0) * get_control_multiplier())
		_blind_retrigger_remaining = maxf(_blind_retrigger_remaining, retrigger_interval)
	if _burning_remaining > 0.0:
		_burning_remaining = maxf(_burning_remaining, 10.0)
		_dark_flame = true
		_holy_flame = false


func clear_blind() -> void:
	_blinded_remaining = 0.0


func get_status_visual_mask() -> int:
	# Bit order matches EnemyStatusVisual.DRAW_STATUSES; bit 7 is normal fire.
	var mask := int(_wet_remaining > 0.0 or _persistent_wet_remaining > 0.0) | (int(_light_remaining > 0.0) << 1)
	mask |= int(_blinded_remaining > 0.0) << 2
	mask |= int(_frozen_remaining > 0.0) << 3
	mask |= int(_slowed_remaining > 0.0) << 4
	if _burning_remaining > 0.0:
		mask |= int(_holy_flame) << 5
		mask |= int(_dark_flame) << 6
		mask |= int(not _holy_flame and not _dark_flame) << 7
	return mask


func has_status(status_id: String) -> bool:
	if status_id == "slowed":
		return _slowed_remaining > 0.0
	if status_id == "wet":
		return _wet_remaining > 0.0 or _persistent_wet_remaining > 0.0
	if status_id == "frozen":
		return _frozen_remaining > 0.0
	if status_id == "light":
		return _light_remaining > 0.0
	if status_id == "dark" or status_id == "blinded":
		return _blinded_remaining > 0.0
	if status_id == "burning":
		return _burning_remaining > 0.0
	if status_id == "holy_flame":
		return _burning_remaining > 0.0 and _holy_flame
	if status_id == "dark_flame":
		return _burning_remaining > 0.0 and _dark_flame
	if status_id == "stunned" or status_id == "paralyzed":
		return _stunned_remaining > 0.0
	return false


func clear_burning() -> void:
	_burning_remaining = 0.0
	_burn_tick_timer = 0.0
	_burn_damage_per_tick = 0.0
	_burn_damage_remainder = 0.0
	_burn_source_id = ""
	_burn_sources.clear()
	_holy_flame = false
	_dark_flame = false


func get_control_multiplier() -> float:
	return 1.0


func is_control_immune() -> bool:
	return alive and _super_armor_remaining > 0.0


func can_receive_control(count_for_super_armor: bool = true) -> bool:
	if not alive or is_control_immune():
		return false
	if not count_for_super_armor or str(enemy_data.get("enemy_type", "")) != "elite":
		return true
	if _super_armor_cooldown > 0.0 or not is_inside_tree() or sprite == null or not sprite.visible:
		return true
	if bool(GameGlobal.get_runtime_flag("battle_runtime_paused", false)):
		return true
	# Coalesce multi-element hits and per-frame pulls into spaced control events.
	while not _super_armor_control_times.is_empty() and _super_armor_clock - _super_armor_control_times[0] > SUPER_ARMOR_CONTROL_WINDOW:
		_super_armor_control_times.pop_front()
	if not _super_armor_control_times.is_empty() and _super_armor_clock - _super_armor_control_times.back() < SUPER_ARMOR_CONTROL_INTERVAL - 0.000001:
		return true
	_super_armor_control_times.append(_super_armor_clock)
	if _super_armor_control_times.size() < SUPER_ARMOR_CONTROL_COUNT:
		return true
	_start_super_armor()
	return false


func _start_super_armor() -> void:
	_super_armor_remaining = SUPER_ARMOR_SECONDS
	_super_armor_cooldown = SUPER_ARMOR_SECONDS + SUPER_ARMOR_COOLDOWN_SECONDS
	_super_armor_control_times.clear()
	_stunned_remaining = 0.0
	_slowed_remaining = 0.0
	_slow_multiplier = 1.0
	_wet_slow_multiplier = 1.0
	_frozen_remaining = 0.0
	_thaw_reaction_data.clear()
	_light_freeze_reacted = false
	_blinded_remaining = 0.0
	if _knockback_timer > 0.0:
		velocity = Vector2.ZERO
	_knockback_timer = 0.0
	_knockback_velocity = Vector2.ZERO
	_knockback_deceleration = 0.0
	if is_instance_valid(_lightning_visual):
		_lightning_visual.hide()
	if sprite != null:
		sprite.rotation = 0.0
		sprite.modulate = _base_sprite_modulate
	show_control_resistance()


func _tick_super_armor(delta: float) -> void:
	if bool(GameGlobal.get_runtime_flag("battle_runtime_paused", false)):
		return
	_super_armor_clock += delta
	_super_armor_remaining = maxf(0.0, _super_armor_remaining - delta)
	_super_armor_cooldown = maxf(0.0, _super_armor_cooldown - delta)
	if is_instance_valid(_super_armor_visual):
		_super_armor_visual.update_clock()


func _reset_super_armor() -> void:
	_super_armor_remaining = 0.0
	_super_armor_cooldown = 0.0
	_super_armor_clock = 0.0
	_super_armor_control_times.clear()
	if is_instance_valid(_super_armor_visual):
		_super_armor_visual.call("clear")


func show_control_resistance() -> void:
	# Only the gameplay state may show this cue; resisted hits cannot refresh it.
	if not is_control_immune() or not is_inside_tree() or sprite == null or not sprite.visible:
		return
	if not is_instance_valid(_super_armor_visual):
		_super_armor_visual = SUPER_ARMOR_VISUAL.new()
		_super_armor_visual.name = "SuperArmorVisual"
		add_child(_super_armor_visual)
	_super_armor_visual.call("pulse")


func can_be_pushed_by_wind() -> bool:
	return true


func apply_knockback(hit_direction: Vector2, speed: float, duration: float) -> void:
	if not alive or is_movement_locked() or duration <= 0.0 or speed <= 0.0 or not can_receive_control():
		return
	var safe_direction := hit_direction.normalized() if not hit_direction.is_zero_approx() else Vector2.RIGHT
	_knockback_velocity = safe_direction * maxf(speed, 1.0) * get_control_multiplier()
	velocity = _knockback_velocity
	var safe_duration := maxf(duration, 0.05) * get_control_multiplier()
	_knockback_deceleration = _knockback_velocity.length() / safe_duration
	_knockback_timer = maxf(_knockback_timer, safe_duration)


func apply_lightning_visual(duration: float = 0.65) -> void:
	if not alive:
		return
	if is_instance_valid(_lightning_visual):
		if not _lightning_visual.visible: _lightning_visual.show()
		_lightning_visual.refresh(duration)
		return
	_lightning_visual = LIGHTNING_STATUS_VISUAL_SCRIPT.attach(self, duration, LIGHTNING_STATUS_VISUAL_SCRIPT)


func apply_lightning_stun(duration: float = 0.65) -> void:
	if not alive or duration <= 0.0 or not can_receive_control():
		return
	var resisted_duration := minf(duration, LIGHTNING_STUN_MAX_SECONDS) * get_control_multiplier()
	_stunned_remaining = maxf(_stunned_remaining, resisted_duration)
	apply_lightning_visual(resisted_duration)


func _process_burning(delta: float) -> void:
	if _burning_remaining <= 0.0:
		return
	var active_delta := minf(delta, _burning_remaining)
	_burning_remaining = maxf(_burning_remaining - delta, 0.0)
	_burn_tick_timer -= active_delta
	while _burn_tick_timer <= 0.0 and alive and not _burn_sources.is_empty():
		_burn_tick_timer += 0.5
		for source_id: String in _burn_sources.keys():
			if not alive or not _burn_sources.has(source_id):
				break
			var contribution: Dictionary = _burn_sources[source_id]
			contribution.remainder += float(contribution.damage)
			var damage := int(floor(float(contribution.remainder)))
			contribution.remainder -= damage
			if _holy_flame:
				damage *= 2
			if damage > 0:
				# Report each contribution to its own weapon, including holy fire.
				take_damage(damage, source_id, false, Vector2.ZERO, [], not _holy_flame)
	if _burning_remaining <= 0.0:
		clear_burning()


func take_damage_with_feedback(raw_damage: int, source_id: String, is_critical: bool, hit_direction: Vector2, _kind: StringName) -> int:
	# Legacy categories all use the same general hit response.
	# Keep dispatching through subclass mitigation and phase overrides.
	return take_damage(raw_damage, source_id, is_critical, hit_direction)


func take_attack_damage(raw_damage: int, event: DamageEvent, is_critical: bool = false,
		hit_direction: Vector2 = Vector2.ZERO, damage_components: Array[int] = [], allow_light_bonus: bool = true) -> int:
	var at := global_position
	# Virtual dispatch preserves elite phase immunity and subclass mitigation.
	var dealt := take_damage(raw_damage, event.source_weapon_id, is_critical, hit_direction, damage_components, allow_light_bonus)
	if dealt > 0 and is_inside_tree():
		CombatHitFeedback.record_damage(self, DamageEvent.feedback_attack_id(event.attack_context), at)
	return dealt


func take_damage(
	raw_damage: int,
	source_id: String = "",
	is_critical: bool = false,
	hit_direction: Vector2 = Vector2.ZERO,
	damage_components: Array[int] = [],
	allow_light_bonus: bool = true
) -> int:
	if not alive or raw_damage <= 0:
		return 0
	var profiled := FrameProfiler.begin()
	preload("res://scripts/battle/combat_diagnostics.gd").count(&"damage_calls")
	var light_multiplier := 1.0
	var light_amplified := false
	if allow_light_bonus and _light_remaining > 0.0:
		light_multiplier = 1.3
		light_amplified = true
		# Consume one exposure without removing the separate holy burning state.
		_light_remaining = 0.0
		# Reflection belongs to the freeze lifecycle, not each light exposure.
	var pre_light_damage := raw_damage
	var final_damage := maxi(1, int(roundi(float(pre_light_damage) * light_multiplier)))
	if final_hit_resolver.is_valid() and final_hit_resolver.call(self, final_damage):
		final_damage = maxi(final_damage, current_hp)
	var hp_before := current_hp
	current_hp = maxi(current_hp - final_damage, 0)
	_show_hit_visual()
	# One notification after damage settlement, shared by direct hits, effects and burn
	# ticks. Overkill is clipped so run statistics count removed hit points only.
	damage_received.emit(source_id, mini(final_damage, hp_before))
	if damage_components.is_empty():
		_spawn_damage_number(final_damage, is_critical, 0, 1, light_amplified, pre_light_damage)
	else:
		var display_components := _split_damage_for_display(final_damage, damage_components)
		for index in range(display_components.size()):
			_spawn_damage_number(display_components[index], is_critical, index, display_components.size(), light_amplified, roundi(display_components[index] / light_multiplier))
	_consume_legacy_hit_random_sample()
	if current_hp <= 0:
		_die(source_id)
	FrameProfiler.finish(&"enemy_damage", profiled)
	return final_damage


func _split_damage_for_display(final_damage: int, damage_components: Array[int]) -> Array[int]:
	var positive_components: Array[int] = []
	var raw_total := 0
	for component_damage in damage_components:
		var safe_component := maxi(int(component_damage), 0)
		if safe_component <= 0:
			continue
		positive_components.append(safe_component)
		raw_total += safe_component
	if positive_components.is_empty() or raw_total <= 0:
		var fallback_components: Array[int] = [final_damage]
		return fallback_components

	var display_components: Array[int] = []
	var allocated := 0
	for index in range(positive_components.size()):
		var display_damage: int
		if index == positive_components.size() - 1:
			display_damage = final_damage - allocated
		else:
			display_damage = int(floor(float(final_damage * positive_components[index]) / float(raw_total)))
		if display_damage > 0:
			display_components.append(display_damage)
		allocated += display_damage
	if display_components.is_empty():
		display_components.append(final_damage)
	return display_components


func _consume_legacy_hit_random_sample() -> void:
	# The removed sprite shake consumed one random sample on every visible hit.
	# Preserve that sequence so later damage rolls and drops do not change.
	if sprite != null:
		randf_range(-0.08, 0.08)


func _show_hit_visual() -> void:
	# Damage and its signals still resolve per hit. Repeated contacts in this
	# idle batch need only one final pose update. Keep the cheap material guard
	# so an external replacement before another hit still has the old ordering.
	if _hit_visual_pending and _hit_visual.is_processing():
		if not _hit_visual.flash_white or sprite.material == _hit_visual.white_material: return
	if sprite == null or not is_inside_tree(): return
	if not is_instance_valid(_hit_visual):
		_hit_visual = HIT_VISUAL.new()
		_hit_visual.name = "EnemyHitVisual"
		add_child(_hit_visual)
	var enemy_type := str(enemy_data.get("enemy_type", "normal"))
	_hit_visual.pulse(enemy_type != "elite" and enemy_type != "boss")
	_hit_visual_pending = true
	HIT_VISUAL_QUEUE.enqueue(self)


func _cancel_pending_hit_visual() -> void:
	_hit_visual_pending = false


func _flush_hit_visual() -> void:
	if not _hit_visual_pending: return
	_hit_visual_pending = false
	# First contact was immediate. Refit shake to the final animation pose;
	# do not restart its clock or overwrite a later material assignment.
	if is_instance_valid(_hit_visual) and _hit_visual.is_processing():
		_hit_visual._sync()
	if is_instance_valid(_super_armor_visual) and _super_armor_visual.visible:
		_super_armor_visual.request_sync()


func _capture_base_sprite_modulate() -> void:
	if sprite == null or _base_sprite_modulate_captured:
		return
	_base_sprite_modulate = sprite.modulate
	_base_sprite_modulate_captured = true


func fade_out_and_free() -> void:
	if not is_inside_tree():
		return
	if has_meta("final_execution"):
		set_physics_process(false)
		return # The final-hit presentation owns this corpse until its real-time end.
	_reset_super_armor()
	if sprite == null:
		queue_free()
		return
	set_physics_process(false)
	var tween := create_tween()
	tween.set_parallel(true)
	tween.tween_property(sprite, "modulate:a", 0.0, DEATH_FADE_SECONDS)
	tween.tween_property(sprite, "scale", sprite.scale * 0.82, DEATH_FADE_SECONDS)
	tween.set_parallel(false)
	tween.tween_callback(queue_free)


## Display admission only. The pool stays at MAX_DAMAGE_NUMBERS so a tier change
## never reallocates labels; a pressed frame budget just shows fewer at once.
static func _damage_number_limit(is_critical: bool) -> int:
	match PerformanceBudget.tier():
		PerformanceBudget.TIER_REDUCED:
			return 96 if is_critical else 72
		PerformanceBudget.TIER_MINIMAL:
			return 48 if is_critical else 36
		_:
			return MAX_DAMAGE_NUMBERS if is_critical else MAX_DAMAGE_NUMBERS - 32


func _spawn_damage_number(
	final_damage: int,
	is_critical: bool = false,
	display_index: int = 0,
	display_count: int = 1,
	light_amplified: bool = false,
	light_base_damage: int = 0
) -> void:
	# This is a display budget only. Damage, reactions and accounting have already
	# resolved. Reserve 32 slots for critical hits during dense area attacks; a
	# pressed frame budget lowers both numbers without touching the pool or damage.
	if active_damage_numbers >= _damage_number_limit(is_critical):
		return
	var damage_number_parent := get_parent()
	if damage_number_parent == null or not damage_number_parent.is_inside_tree():
		return
	var damage_number := _acquire_damage_number(damage_number_parent, str(final_damage), _get_damage_number_theme(final_damage, is_critical))
	damage_number.scale = Vector2(0.84, 0.84) if not is_critical else Vector2(0.92, 0.92)
	damage_number.modulate.a = 0.0
	damage_number.reset_size()
	damage_number.size = DAMAGE_NUMBER_SIZE
	if bool(GameGlobal.get_runtime_flag(BATCHED_NUMBERS_FLAG, false)):
		# Hand the glyphs to the shared layer and keep this label submission-free.
		_copy_number_style(damage_number, damage_number.theme)
		damage_number.display_text = damage_number.text
		damage_number.text = ""
		DAMAGE_NUMBER_LAYER.for_parent(damage_number_parent)
	else:
		damage_number.display_text = ""

	active_damage_numbers += 1
	damage_number.show()
	var spread_offset := Vector2(randf_range(-14.0, 14.0), randf_range(-4.0, 4.0))
	if display_count > 1:
		var centered_index := float(display_index) - float(display_count - 1) * 0.5
		spread_offset.x = centered_index * 30.0
	damage_number.global_position = global_position + DAMAGE_NUMBER_OFFSET + spread_offset - DAMAGE_NUMBER_SIZE * 0.5

	DAMAGE_NUMBER_ANIMATOR.for_parent(damage_number_parent).animate(damage_number, is_critical)


static func _animate_critical_damage_number(elapsed: float, label: Label, origin: Vector2) -> void:
	var shake_strength := maxf(1.0 - elapsed / DAMAGE_NUMBER_CRITICAL_SHAKE_SECONDS, 0.0)
	var shake := Vector2(sin(elapsed * TAU * 14.0) * 5.0, sin(elapsed * TAU * 19.0) * 2.0) * shake_strength
	label.global_position = origin + Vector2(0.0, -DAMAGE_NUMBER_RISE * elapsed / DAMAGE_NUMBER_ANIMATION_SECONDS) + shake.round()


static func _acquire_damage_number(parent: Node, display_text: String, style: Theme) -> CombatDamageNumber:
	var idle: Array = parent.get_meta(DAMAGE_NUMBER_POOL_META, [])
	while not idle.is_empty():
		var candidate: Variant = idle.pop_back()
		if not is_instance_valid(candidate) or candidate.is_queued_for_deletion():
			continue
		var label := candidate as CombatDamageNumber
		label.text = display_text
		label.theme = style
		# Reused numbers occupy the same painter position as newly added nodes.
		parent.move_child(label, -1)
		return label
	var label := CombatDamageNumber.new()
	# Set text and font before entering the tree, avoiding a default-font layout
	# immediately followed by a second font/theme propagation for every hit.
	label.theme = style
	label.text = display_text
	label.name = "DamageNumber"
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.z_index = 100
	label.pivot_offset = DAMAGE_NUMBER_SIZE * 0.5
	parent.add_child(label)
	return label


## Copies what DamageNumberLayer needs so a frame never queries 160 themes.
static func _copy_number_style(label: CombatDamageNumber, style: Theme) -> void:
	label.font = style.get_font("font", "Label")
	label.font_size = style.get_font_size("font_size", "Label")
	label.color = style.get_color("font_color", "Label")
	label.outline_color = style.get_color("font_outline_color", "Label")
	label.outline_size = style.get_constant("outline_size", "Label")


static func prepare_damage_number_pool(parent: Node) -> void:
	if parent == null or parent.has_meta(DAMAGE_NUMBER_POOL_META):
		return
	DAMAGE_NUMBER_ANIMATOR.for_parent(parent)
	# Battle setup owns the first allocation, before attacks can land. No budget
	# slots are consumed; the encounter owns and frees these dormant labels.
	var idle: Array = []
	for index in MAX_DAMAGE_NUMBERS:
		var label := _acquire_damage_number(parent, "0", _get_damage_number_theme(1, index < 32))
		label.hide()
		idle.append(label)
	parent.set_meta(DAMAGE_NUMBER_POOL_META, idle)


static func _recycle_damage_number(label: Variant) -> void:
	if not is_instance_valid(label) or label.is_queued_for_deletion():
		return
	if not label.active: return
	label.release()
	label.hide()
	var parent: Node = label.get_parent()
	if parent == null or parent.is_queued_for_deletion():
		label.queue_free()
		return
	if not parent.has_meta(DAMAGE_NUMBER_POOL_META):
		parent.set_meta(DAMAGE_NUMBER_POOL_META, [])
	var idle: Array = parent.get_meta(DAMAGE_NUMBER_POOL_META)
	# The combat parent owns the pool and frees it when the encounter exits.
	if idle.size() < MAX_DAMAGE_NUMBERS:
		idle.append(label)
	else:
		label.queue_free()


static func release_damage_number() -> void:
	active_damage_numbers = maxi(0, active_damage_numbers - 1)


static func _get_damage_number_theme(final_damage: int, is_critical: bool) -> Theme:
	# Four magnitude colors and two font/outline sizes: at most eight themes.
	var key := Vector2i(int(is_critical), clampi(ceili(str(absi(final_damage)).length() / 2.0), 1, 4))
	if _damage_number_themes.has(key): return _damage_number_themes[key]
	var style := Theme.new()
	style.set_font("font", "Label", DAMAGE_NUMBER_FONT)
	style.set_font_size("font_size", "Label", DAMAGE_NUMBER_CRITICAL_FONT_SIZE if is_critical else DAMAGE_NUMBER_FONT_SIZE)
	style.set_color("font_color", "Label", _get_damage_number_color(final_damage))
	# Outline alone carries contrast. A Label draws its shadow as a separate
	# pass, so the old shadow set doubled this label's draw calls: up to 160 live
	# numbers cost 298 draws/frame in the seven-weapon census, half of it shadow.
	# The review sheet is artifacts/reviews/dn_theme_{before,after}.png.
	style.set_color("font_outline_color", "Label", Color(0.01, 0.01, 0.015, 0.98))
	style.set_constant("outline_size", "Label", 4 if is_critical else 3)
	_damage_number_themes[key] = style
	return style


static func _get_damage_number_color(final_damage: int) -> Color:
	var digit_count := str(absi(final_damage)).length()
	if digit_count <= 2:
		return Color.WHITE
	if digit_count <= 4:
		return Color(1.0, 0.78, 0.28, 1.0)
	if digit_count <= 6:
		return Color(1.0, 0.57, 0.12, 1.0)
	return Color(0.95, 0.20, 0.20, 1.0)


func is_alive() -> bool:
	return alive


## Minibosses arrive on top of the ordinary crowd budget, never inside it.
func is_miniboss() -> bool:
	return str(enemy_data.get("enemy_type", "")) == "elite"


func get_drop_table_id() -> String:
	return str(enemy_data.get("drop_table_id", ""))


func _chase_direction(destination: Vector2) -> Vector2:
	var profiled := FrameProfiler.begin()
	var direction := _terrain_route.direction(self, _bunker_route.waypoint(self, destination))
	FrameProfiler.finish(&"enemy_route", profiled)
	return direction


func _move_with_profiled_slide() -> void:
	var profiled := FrameProfiler.begin()
	move_and_slide()
	FrameProfiler.finish(&"enemy_move", profiled)


func _get_crowd_chase_direction(destination: Vector2) -> Vector2:
	var frame := Engine.get_physics_frames()
	var step := maxi(1, roundi(float(Engine.physics_ticks_per_second) / 20.0))
	if frame >= _crowd_chase_due or _crowd_chase_destination.distance_squared_to(destination) > 64.0 * 64.0:
		_crowd_chase_direction = _chase_direction(destination)
		_crowd_chase_destination = destination
		# Stagger refreshes by instance rather than refreshing every body together.
		var phase := posmod(get_instance_id(), step)
		_crowd_chase_due = frame + 1 + posmod(phase - frame - 1, step)
	return _crowd_chase_direction


func _process_chase() -> void:
	if target_player == null or not target_player.alive:
		velocity = Vector2.ZERO
		_move_with_profiled_slide()
		_set_movement_visual(false, get_physics_process_delta_time())
		return
	var destination := challenge_target.global_position if _has_challenge_target() else target_player.global_position
	var direction := _get_crowd_chase_direction(destination) if use_cached_crowd_chase else _chase_direction(destination)
	var move_speed := get_chase_speed()
	if _slowed_remaining > 0.0:
		move_speed *= _slow_multiplier
	if _wet_remaining > 0.0 or _persistent_wet_remaining > 0.0:
		move_speed *= _wet_slow_multiplier
	var target_velocity := direction * move_speed
	if use_crowd_separation:
		var separation_started := FrameProfiler.begin()
		var separation := EnemyRegistry.crowd_separation(self)
		target_velocity = (target_velocity + separation * move_speed).limit_length(move_speed)
		FrameProfiler.finish(&"enemy_crowd_separation", separation_started)
	velocity = velocity.move_toward(target_velocity, CHASE_ACCELERATION * get_physics_process_delta_time())
	# A player speed debuff must also cap momentum left over from the last frame.
	if night_speed_player_ratio > 0.0: velocity = velocity.limit_length(limit_night_speed(velocity.length()))
	if sprite != null and not is_zero_approx(direction.x):
		sprite.flip_h = direction.x < 0.0
	_move_with_profiled_slide()
	_set_movement_visual(true, get_physics_process_delta_time())


func _set_movement_visual(is_moving: bool, delta: float) -> void:
	if sprite == null:
		return
	var can_animate_movement := is_moving and move_texture != null and move_frame_count > 0 and move_texture.get_width() >= move_frame_count
	if not can_animate_movement:
		if _is_move_animation_active or sprite.texture != idle_texture:
			sprite.texture = idle_texture
			sprite.hframes = 1
			sprite.frame = 0
			_is_move_animation_active = false
			_move_animation_frame = 0
			_move_animation_timer = 0.0
		return

	if not _is_move_animation_active:
		sprite.texture = move_texture
		sprite.hframes = move_frame_count
		sprite.frame = 0
		_is_move_animation_active = true
		_move_animation_frame = 0
		_move_animation_timer = 0.0

	_move_animation_timer += delta
	var frame_duration := maxf(move_frame_duration, 0.01)
	while _move_animation_timer >= frame_duration:
		_move_animation_timer -= frame_duration
		_move_animation_frame = (_move_animation_frame + 1) % sprite.hframes
		if sprite.frame != _move_animation_frame: sprite.frame = _move_animation_frame


func _process_contact_damage() -> void:
	if _has_challenge_target():
		if global_position.distance_to(challenge_target.global_position) <= 42:
			var damage := roundi(get_stat("melee_damage") * (1.0 + get_stat("damage_percent") / 100.0))
			challenge_target.take_enemy_damage(damage)
		return
	if target_player == null or not target_player.alive:
		return
	if not _is_touching_player():
		return
	var damage := player_attack_damage("melee_damage")
	if damage <= 0:
		return
	var dealt_damage := target_player.take_damage(damage, enemy_id)
	if dealt_damage > 0:
		has_contact_damaged = true
		contact_damaged.emit(target_player, dealt_damage)
		_apply_contact_knockback()


func _has_challenge_target() -> bool:
	return is_instance_valid(challenge_target) and not challenge_target.is_queued_for_deletion() and challenge_target.alive


func _is_touching_player() -> bool:
	if not is_instance_valid(_contact_body) or _contact_body.get_parent() != self:
		_contact_body = get_node_or_null("CollisionShape2D") as CollisionShape2D
	if not is_instance_valid(_contact_player_body) or _contact_player_body.get_parent() != target_player:
		_contact_player_body = target_player.get_node_or_null("CollisionShape2D") as CollisionShape2D
	var body := _contact_body
	var player_body := _contact_player_body
	if body == null or player_body == null or body.disabled or player_body.disabled or body.shape == null or player_body.shape == null:
		return false
	# Conservative transformed bounds reject distant pairs; overlapping bounds
	# still use the original exact shape query, including offsets, scale and margin.
	var body_bounds: Rect2
	if body.shape is CircleShape2D:
		body_bounds = body.global_transform * body.shape.get_rect().grow(CONTACT_MARGIN)
	else:
		body_bounds = (body.global_transform * body.shape.get_rect()).grow(CONTACT_MARGIN)
	var player_bounds: Rect2 = player_body.global_transform * player_body.shape.get_rect()
	if not body_bounds.grow(0.001).intersects(player_bounds, true):
		return false
	if body.shape is CircleShape2D:
		# Include move_and_slide's tiny safe gap, rather than a fixed root radius.
		_contact_probe.radius = (body.shape as CircleShape2D).radius + CONTACT_MARGIN
		return _contact_probe.collide(body.global_transform, player_body.shape, player_body.global_transform)
	var motion := body.global_position.direction_to(player_body.global_position) * CONTACT_MARGIN
	return body.shape.collide_with_motion(body.global_transform, motion, player_body.shape, player_body.global_transform, Vector2.ZERO)


func _apply_contact_knockback() -> void:
	if target_player == null or is_movement_locked() or not can_receive_control(false):
		return
	# The sprites' origins can be on the opposite side of their touching bodies.
	var enemy_center := _contact_body.global_position if is_instance_valid(_contact_body) else global_position
	var player_center := _contact_player_body.global_position if is_instance_valid(_contact_player_body) else target_player.global_position
	var direction := player_center.direction_to(enemy_center)
	if direction.is_zero_approx():
		direction = Vector2.RIGHT
	_knockback_velocity = direction.normalized() * knockback_speed * get_control_multiplier()
	velocity = _knockback_velocity
	var safe_duration := maxf(knockback_seconds, 0.05) * get_control_multiplier()
	_knockback_deceleration = _knockback_velocity.length() / safe_duration
	_knockback_timer = safe_duration


func _die(source_id: String = "") -> void:
	alive = false
	velocity = Vector2.ZERO
	died.emit(self, get_drop_table_id(), global_position)
	fade_out_and_free()
