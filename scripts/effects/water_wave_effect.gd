extends Node2D
class_name WaterWaveEffect
const TARGETS = preload("res://scripts/battle/combat_target_query.gd")
const DIAGNOSTICS = preload("res://scripts/battle/combat_diagnostics.gd")
const HIT_AUDIT = preload("res://scripts/battle/enchantment_hit_audit.gd")

const EFFECT_PARAMETER_RESOLVER_SCRIPT = preload("res://scripts/effects/effect_parameter_resolver.gd")
const ELEMENT_REACTION_RESOLVER_SCRIPT = preload("res://scripts/effects/element_reaction_resolver.gd")
const PIXEL = preload("res://scripts/effects/pixel_effect_draw.gd")
const BAKED = preload("res://scripts/effects/selected_spell_visual.gd")
const FOOTPRINT = preload("res://scripts/effects/spell_footprint.gd")
const VISUAL_BUDGET = preload("res://scripts/effects/effect_visual_budget.gd")
const DEFAULT_RADIUS: float = 33.0
const DEFAULT_DURATION: float = 0.85
const DEFAULT_DAMAGE_MULTIPLIER: float = 0.45
const CONTACTS_PER_BATCH := 4
static var use_capsule_core := OS.get_cmdline_user_args().has("--water-capsule-core")
# Preserve the reviewed terminal water spread; collision now uses that spread.
const TERMINAL_RADIUS_SCALE := 0.7 * 0.68 * 1.65

var _weapon: WeaponInstance = null
var _damage_event: DamageEvent = null
var _context: RefCounted = null
var _radius: float = DEFAULT_RADIUS
var _duration: float = DEFAULT_DURATION
var _elapsed: float = 0.0
var _damage_applied: bool = false
var _visual_detail: int = 2
var _phase := 0.0
var _visual_frame := -1


static func spawn(
	parent: Node,
	hit_position: Vector2,
	weapon: WeaponInstance,
	damage_event: DamageEvent,
	attachment_item_id: String = "",
	defer_contacts: bool = false,
	continuation: bool = false
) -> void:
	if parent == null or weapon == null or damage_event == null:
		return
	var construction := DIAGNOSTICS.begin_spawn()
	var effect := WaterWaveEffect.new()
	DIAGNOSTICS.finish_spawn(&"spawn_construct", construction)
	var attachment := DIAGNOSTICS.begin_spawn()
	parent.add_child(effect)
	DIAGNOSTICS.finish_spawn(&"spawn_attach", attachment)
	effect.global_position = hit_position
	effect._visual_detail = PIXEL.register(effect, "water")
	effect._weapon = weapon
	effect._damage_event = damage_event
	effect._context = EFFECT_PARAMETER_RESOLVER_SCRIPT.build_cached_weapon_context(weapon, "water", {
		"radius": DEFAULT_RADIUS,
		"duration": DEFAULT_DURATION,
		"damage_multiplier": DEFAULT_DAMAGE_MULTIPLIER,
		"wet_duration": 5.0,
		"wet_slow_multiplier": 0.8,
	}, attachment_item_id)
	effect._radius = maxf(
		effect._context.get_resolved_parameter("radius", DEFAULT_RADIUS)
			* effect._context.get_resolved_parameter("damage_area_size_multiplier", 1.0),
		32.0,
	) * TERMINAL_RADIUS_SCALE
	effect._duration = maxf(effect._context.get_resolved_parameter("duration", DEFAULT_DURATION), 0.12)
	# Preserve one RNG sample per wave so combat random sequences stay stable.
	effect._phase = randf_range(0.0, TAU)
	effect._apply_wave(defer_contacts, continuation)
	# Several full/reduced waves already cover this local patch in the current
	# 100ms window. Discard only playback; queued contacts belong to the parent.
	if VISUAL_BUDGET.claim_visual(parent, "water_wave", hit_position) == VISUAL_BUDGET.Tier.SUPPRESSED:
		effect.queue_free()


func _ready() -> void:
	CombatRenderWorld.set_effect_layer(self, -7)
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	queue_redraw()


func _process(delta: float) -> void:
	var profiled := FrameProfiler.begin()
	_process_body(delta)
	FrameProfiler.finish(&"fx_water", profiled)


func _process_body(delta: float) -> void:
	if bool(GameGlobal.get_runtime_flag("battle_runtime_paused", false)):
		return
	_elapsed += delta
	var frame := _get_visual_frame()
	if frame != _visual_frame:
		_visual_frame = frame
		queue_redraw()
	if _elapsed >= _duration:
		queue_free()


func _apply_wave(defer_contacts: bool = false, continuation: bool = false) -> void:
	if _damage_applied or _context == null or _damage_event == null:
		return
	_damage_applied = true
	var audio_phase := DIAGNOSTICS.begin_impact_phase()
	var impact := AudioManager.begin_combat_audio()
	AudioManager.play_enchantment_sfx("water")
	DIAGNOSTICS.finish_impact_phase("audio", audio_phase)
	var axes := get_terminal_footprint_axes()
	var origin := global_position
	var footprint_transform := Transform2D(0.0, origin)
	var shape := FOOTPRINT.shape(axes)
	var padded_bounds := (footprint_transform * shape.get_rect()).grow(0.001)
	var query := PhysicsShapeQueryParameters2D.new()
	# Cheap broad phase; the shared exact test below retains the ellipse edge.
	var bounds := RectangleShape2D.new()
	bounds.size = axes * 2.0
	query.shape = bounds
	query.transform = footprint_transform
	query.collision_mask = 2
	query.collide_with_bodies = true
	var results := TARGETS.intersect_shape(get_world_2d(), query, maxi(64, EnemyRegistry.get_registered_enemies().size()), &"water")
	var damage := _damage_event.get_elemental_damage(_context.get_resolved_parameter("damage_multiplier", DEFAULT_DAMAGE_MULTIPLIER))
	var wet_duration: float = _context.get_resolved_parameter("wet_duration", 5.0)
	var wet_slow_multiplier: float = _context.get_resolved_parameter("wet_slow_multiplier", 0.8)
	var handled: Dictionary = {}
	var targets := PackedInt64Array()
	var directions := PackedVector2Array()
	var profile := DIAGNOSTICS.enabled
	for result in results:
		var enemy := result.get("collider") as EnemyController
		var id: int = result.collider_id
		if enemy == null or handled.has(id):
			continue
		var footprint_phase := DIAGNOSTICS.begin_impact_phase() if profile else 0
		var overlaps := FOOTPRINT.ATTACK.ground_ellipse_overlaps(shape, footprint_transform, axes, padded_bounds, enemy, use_capsule_core)
		if footprint_phase > 0:
			DIAGNOSTICS.finish_impact_phase("water_footprint", footprint_phase)
		if not overlaps: continue
		handled[id] = true
		if defer_contacts:
			targets.append(id)
			directions.append(origin.direction_to(enemy.global_position))
		else:
			if HIT_AUDIT.enabled and enemy.is_alive(): HIT_AUDIT.record(_damage_event, id, HIT_AUDIT.WATER)
			var contact_phase := DIAGNOSTICS.begin_impact_phase() if profile else 0
			ELEMENT_REACTION_RESOLVER_SCRIPT.apply_water_contact(enemy, get_parent(), _damage_event, wet_duration, wet_slow_multiplier, true)
			if contact_phase > 0:
				DIAGNOSTICS.finish_impact_phase("water_contact", contact_phase)
			enemy.take_attack_damage(damage, _damage_event, false, global_position.direction_to(enemy.global_position))
	if not targets.is_empty():
		EffectScheduler.enqueue_combat(_settle_contacts.bind(targets, directions, [0], _damage_event.duplicate_event(),
			damage, wet_duration, wet_slow_multiplier, impact), get_parent(), continuation)
	audio_phase = DIAGNOSTICS.begin_impact_phase()
	AudioManager.end_combat_audio()
	DIAGNOSTICS.finish_impact_phase("audio", audio_phase)


static func _settle_contacts(parent: Node, targets: PackedInt64Array, directions: PackedVector2Array,
		cursor: Array, event: DamageEvent, damage: int, wet_duration: float, wet_slow: float, impact: RefCounted) -> bool:
	var start := int(cursor[0])
	var end := mini(start + CONTACTS_PER_BATCH, targets.size())
	AudioManager.begin_combat_audio(impact)
	for index in range(start, end):
		var enemy := instance_from_id(targets[index]) as EnemyController
		if not is_instance_valid(enemy) or enemy.is_queued_for_deletion() or not enemy.is_alive(): continue
		if HIT_AUDIT.enabled: HIT_AUDIT.record(event, targets[index], HIT_AUDIT.WATER)
		ELEMENT_REACTION_RESOLVER_SCRIPT.apply_water_contact(enemy, parent, event, wet_duration, wet_slow, true)
		enemy.take_attack_damage(damage, event, false, directions[index])
	AudioManager.end_combat_audio()
	cursor[0] = end
	return end == targets.size()


func _get_visual_frame() -> int:
	return int(_elapsed * DEFAULT_DURATION / maxf(_duration,0.001) * 18.0)


func _draw() -> void:
	BAKED.draw(self,"water_r02",_elapsed*DEFAULT_DURATION/maxf(_duration,0.001),Vector2.ONE*(_radius/75.3984))

func get_terminal_footprint_axes() -> Vector2:
	return FOOTPRINT.axes(_radius)
