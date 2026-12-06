extends RefCounted
class_name CombatEffectWorld
const TARGETS = preload("res://scripts/battle/combat_target_query.gd")
const DIAGNOSTICS = preload("res://scripts/battle/combat_diagnostics.gd")

const FIRE_SEED_SCRIPT = preload("res://scripts/effects/fire_seed.gd")
const EXPLOSION_EFFECT_SCRIPT = preload("res://scripts/effects/explosion_effect.gd")
const LIGHTNING_EFFECT_SCRIPT = preload("res://scripts/effects/lightning_particle_effect.gd")
const ELECTRIC_SPARK_EFFECT_SCRIPT = preload("res://scripts/effects/electric_spark_effect.gd")
const ICE_FIELD_EFFECT_SCRIPT = preload("res://scripts/effects/ice_field_effect.gd")
const WATER_WAVE_EFFECT_SCRIPT = preload("res://scripts/effects/water_wave_effect.gd")
const LIGHT_SWORD_EFFECT_SCRIPT = preload("res://scripts/effects/light_sword_effect.gd")
const BLACK_HOLE_EFFECT_SCRIPT = preload("res://scripts/effects/black_hole_effect.gd")
const WIND_BLADE_EFFECT_SCRIPT = preload("res://scripts/effects/wind_blade_effect.gd")
const TORNADO_EFFECT_SCRIPT = preload("res://scripts/effects/tornado_effect.gd")
const ELEMENT_REACTION_RESOLVER_SCRIPT = preload("res://scripts/effects/element_reaction_resolver.gd")
const EFFECT_PARAMETER_RESOLVER_SCRIPT = preload("res://scripts/effects/effect_parameter_resolver.gd")
const PARTICLE_WORLD_SCRIPT = preload("res://scripts/effects/particle_world.gd")
const FIRE_PATCH_SCRIPT = preload("res://scripts/effects/fire_patch.gd")


static func trigger_weapon_impact(
	parent: Node, weapon: WeaponInstance, damage_event: DamageEvent,
	hit_position: Vector2, direction: Vector2 = Vector2.RIGHT,
	body: Node = null, _legacy_skip_lightning: bool = false, ground: bool = false,
	only_effect_id: String = "", skip_effect_id: String = ""
) -> bool:
	if parent == null or weapon == null or damage_event == null:
		return false
	var profiled := FrameProfiler.begin()
	var impact_started := DIAGNOSTICS.begin_impact()
	var diagnostic_start := DIAGNOSTICS.begin()
	DIAGNOSTICS.count(&"weapon_impacts")
	if DIAGNOSTICS.enabled:
		DIAGNOSTICS.count(StringName("source." + weapon.source_instance_id + "." + weapon.weapon_id))
	var audio_start := DIAGNOSTICS.begin()
	var audio_phase := DIAGNOSTICS.begin_impact_phase()
	AudioManager.begin_combat_audio()
	DIAGNOSTICS.finish_impact_phase("audio", audio_phase)
	DIAGNOSTICS.finish(&"chain_audio", audio_start)
	var parent_start := DIAGNOSTICS.begin()
	var parent_phase := DIAGNOSTICS.begin_impact_phase()
	var visual_parent := _get_visual_parent(parent)
	DIAGNOSTICS.finish_impact_phase("visual_parent", parent_phase)
	DIAGNOSTICS.finish(&"chain_parent", parent_start)
	var allow_bounce := not weapon.is_bounce_attack and not bool(damage_event.attack_context.get("bounce_used", false))
	var sequence_start := DIAGNOSTICS.begin()
	var sequence_phase := DIAGNOSTICS.begin_impact_phase()
	var sequence := weapon.get_enchantment_sequence()
	DIAGNOSTICS.finish_impact_phase("sequence", sequence_phase)
	DIAGNOSTICS.finish(&"chain_sequence", sequence_start)
	var defer_split := damage_event.split_child and EffectScheduler.stagger_split and not weapon.has_effect("bounce")
	var proc_limit := EffectScheduler.split_proc_limit if damage_event.split_child else 3
	var queued_effects: Array[Dictionary] = []
	var admitted_proc := false
	var loop_start := DIAGNOSTICS.begin()
	for index in range(damage_event.enchantment_start, sequence.size()):
		var entry := sequence[index]
		var item_id := str(entry.item_instance_id)
		var effect_id := str(entry.effect_id)
		# Filtering must never bypass the split boundary or its continuation.
		if effect_id != "split":
			if not only_effect_id.is_empty() and effect_id != only_effect_id:
				continue
			if effect_id == skip_effect_id:
				continue
		# Structural split boundaries are always visited; they do not spawn spell contacts.
		if effect_id != "split":
			var key := item_id if not item_id.is_empty() else effect_id
			var used := int(damage_event.proc_budget.get(key, 0))
			if used >= proc_limit:
				DIAGNOSTICS.count(&"proc_rejected")
				continue
			if effect_id == "water" and damage_event.split_child and EffectScheduler.projectile_split_water_limit:
				var chain_key := DamageEvent.PROJECTILE_SPLIT_WATER_USED
				if damage_event.proc_budget.has(chain_key):
					if damage_event.proc_budget[chain_key]:
						DIAGNOSTICS.count(&"proc_rejected")
						DIAGNOSTICS.count(&"projectile_split_water_rejected")
						continue
					damage_event.proc_budget[chain_key] = true
					DIAGNOSTICS.count(&"projectile_split_water_admitted")
			damage_event.proc_budget[key] = used + 1
			admitted_proc = true
			DIAGNOSTICS.count(&"proc_admitted")
		if DIAGNOSTICS.enabled:
			DIAGNOSTICS.count(StringName("enchantment." + effect_id))
		# Native weapon runtimes create one generation of branches. Only
		# their contacts continue the suffix after their own split slot.
		if effect_id == "split":
			if not damage_event.split_child:
				break
			continue
		if defer_split:
			queued_effects.append(entry)
		else:
			_dispatch_effect(visual_parent, weapon, damage_event, hit_position, direction, body, ground, item_id,
				effect_id, allow_bounce, EffectScheduler.stagger_water and index == sequence.size() - 1)
	if not queued_effects.is_empty():
		var body_id := body.get_instance_id() if is_instance_valid(body) else 0
		EffectScheduler.enqueue_combat(_run_split_effects.bind(weapon, damage_event.duplicate_event(), hit_position,
			direction, body_id, ground, queued_effects, AudioManager.current_combat_audio()), visual_parent)
	DIAGNOSTICS.finish(&"chain_loop", loop_start)
	var audio_end_start := DIAGNOSTICS.begin()
	audio_phase = DIAGNOSTICS.begin_impact_phase()
	AudioManager.end_combat_audio()
	DIAGNOSTICS.finish_impact_phase("audio", audio_phase)
	DIAGNOSTICS.finish(&"chain_audio", audio_end_start)
	DIAGNOSTICS.finish(&"weapon_impacts", diagnostic_start)
	DIAGNOSTICS.finish_impact(impact_started, weapon.weapon_id)
	FrameProfiler.finish(&"weapon_impact", profiled)
	return admitted_proc


static func _run_split_effects(parent: Node, weapon: WeaponInstance, event: DamageEvent, point: Vector2,
		direction: Vector2, body_id: int, ground: bool, effects: Array[Dictionary], impact: RefCounted) -> bool:
	var body := instance_from_id(body_id) as Node if body_id != 0 else null
	if is_instance_valid(body) and (body.is_queued_for_deletion() or not body.is_inside_tree()): body = null
	var spike_source := body
	if body is EnemyController and not body.is_alive(): body = null
	var started := DIAGNOSTICS.begin_impact()
	AudioManager.begin_combat_audio(impact)
	for index in effects.size():
		var entry := effects[index]
		var contact_body := spike_source if entry.effect_id == "ice_spike" else body
		_dispatch_effect(parent, weapon, event, point, direction, contact_body, ground, entry.item_instance_id, entry.effect_id,
			false, EffectScheduler.stagger_water and index == effects.size() - 1, true)
	AudioManager.end_combat_audio()
	DIAGNOSTICS.finish_impact(started, weapon.weapon_id)
	return true


static func _dispatch_effect(parent: Node, weapon: WeaponInstance, event: DamageEvent, point: Vector2,
		direction: Vector2, body: Node, ground: bool, item_id: String, effect_id: String, allow_bounce: bool,
		defer_water: bool, continuation: bool = false) -> void:
	var profiled := FrameProfiler.begin()
	var effect_started := DIAGNOSTICS.begin_impact_effect(effect_id)
	match effect_id:
		"bounce":
			if allow_bounce:
				event.attack_context["bounce_used"] = true
				var replay := load("res://scripts/weapons/bounce_attack.gd").new() as Node2D
				parent.add_child(replay)
				weapon.attack_context["proc_inherited"] = event.proc_budget
				replay.initialize(weapon, point, direction, body)
				weapon.attack_context.erase("proc_inherited")
		"water": WATER_WAVE_EFFECT_SCRIPT.spawn(parent, point, weapon, event, item_id, defer_water, continuation)
		"tornado": TORNADO_EFFECT_SCRIPT.spawn(parent, point, direction, weapon, event, item_id)
		"light_sword": LIGHT_SWORD_EFFECT_SCRIPT.spawn(parent, point, weapon, event, item_id)
		"black_hole": BLACK_HOLE_EFFECT_SCRIPT.spawn(parent, point, weapon, event, item_id)
		"fire":
			var result := _apply_element(body, "fire", parent, event, point)
			if not bool(result.get("neutralized", false)):
				FIRE_SEED_SCRIPT.spawn(parent, point, weapon, event, direction, item_id)
		"explosion": EXPLOSION_EFFECT_SCRIPT.spawn(parent, point, weapon, event, item_id)
		"electric_spark": ELECTRIC_SPARK_EFFECT_SCRIPT.spawn(parent, point, weapon, event, item_id)
		"ice":
			var ice_spawn_phase := DIAGNOSTICS.begin_impact_phase()
			ICE_FIELD_EFFECT_SCRIPT.spawn(parent, point, weapon, event, item_id)
			DIAGNOSTICS.finish_impact_phase("ice_spawn.split" if event.split_child else "ice_spawn.direct", ice_spawn_phase)
		"ice_spike":
			if body is EnemyController:
				IceSpikeEffect.spawn(parent, body, point, weapon, event, item_id)
		"lightning":
			var target := body as EnemyController
			if ground: target = _ground_chain_target(weapon, point, item_id)
			if target != null:
				LIGHTNING_EFFECT_SCRIPT.spawn(parent, point, target, weapon, event, direction, item_id)
		"wind":
			if ground:
				_spawn_ground_wind(parent, weapon, event, point, direction, item_id)
			elif body is EnemyController:
				_apply_wind(parent, body, weapon, event, point, direction, item_id)
	DIAGNOSTICS.finish_impact_effect(effect_id, effect_started)
	FrameProfiler.finish(&"enchantment_dispatch", profiled)


static func trigger_ground_weapon_impact(parent: Node, weapon: WeaponInstance, event: DamageEvent, point: Vector2, direction: Vector2, only_effect_id: String = "", skip_effect_id: String = "") -> void:
	trigger_weapon_impact(parent, weapon, event, point, direction, null, false, true, only_effect_id, skip_effect_id)


static func _ground_chain_target(weapon: WeaponInstance, point: Vector2, item_id: String) -> EnemyController:
	var context := EFFECT_PARAMETER_RESOLVER_SCRIPT.build_weapon_context(weapon, "lightning", {"jump_radius": 170.0}, item_id)
	var radius := maxf(32, context.get_resolved_parameter("jump_radius", 170) * context.get_resolved_parameter("attack_range_multiplier", 1))
	var nearest: EnemyController
	var distance := radius * radius + 0.001
	var registry := EnemyRegistry.get_registered_enemies()
	# The old nearest comparison permits a squared-distance tolerance of 0.001.
	for index in TARGETS.radius_candidates(point, sqrt(radius * radius + 0.001)).indices:
		var enemy := registry[index] as EnemyController
		if not is_instance_valid(enemy) or not enemy.is_alive():
			continue
		var next := point.distance_squared_to(enemy.global_position)
		if next < distance:
			nearest = enemy
			distance = next
	return nearest


static func _spawn_ground_wind(parent: Node, weapon: WeaponInstance, event: DamageEvent, point: Vector2, direction: Vector2, item_id: String) -> void:
	var context := EFFECT_PARAMETER_RESOLVER_SCRIPT.build_weapon_context(weapon, "wind", {
		"blade_speed": 480.0, "blade_lifetime": 0.46, "field_search_radius": 18.0, "field_radius_multiplier": 1.35,
	}, item_id)
	WIND_BLADE_EFFECT_SCRIPT.spawn(parent, point, direction, context.get_resolved_parameter("blade_speed", 480), context.get_resolved_parameter("blade_lifetime", 0.46), weapon, event, 0, _ground_wind_contact.bind(parent, weapon, event, direction, item_id), item_id)
	_expand_wind_fields(parent, point, context.get_resolved_parameter("field_search_radius", 18), context.get_resolved_parameter("field_radius_multiplier", 1.35))


static func _ground_wind_contact(enemy: EnemyController, parent: Node, weapon: WeaponInstance, event: DamageEvent, direction: Vector2, attachment_item_id: String) -> void:
	_apply_wind(parent, enemy, weapon, event, enemy.global_position, direction, attachment_item_id, false)


static func _get_visual_parent(parent: Node) -> Node:
	var render_world := PARTICLE_WORLD_SCRIPT.find_render_world(parent)
	return render_world if render_world != null else parent


static func _apply_element(enemy: Node, element_id: String, parent: Node, damage_event: DamageEvent, hit_position: Vector2) -> Dictionary:
	if enemy == null or not (enemy is EnemyController):
		return {}
	return ELEMENT_REACTION_RESOLVER_SCRIPT.apply_element(enemy, element_id, {
		"parent": parent,
		"hit_position": hit_position,
		"source_id": damage_event.source_weapon_id,
		"damage": damage_event.damage,
		"original_damage": damage_event.get_elemental_base_damage(),
		"element_damage_bonus": damage_event.element_damage_bonus,
		"source_player": damage_event.source_player,
		"damage_event": damage_event,
	})


static func _apply_wind(parent: Node, enemy: EnemyController, weapon: WeaponInstance, damage_event: DamageEvent, hit_position: Vector2, direction: Vector2, attachment_item_id: String, emit_blade: bool = true) -> void:
	var context := EFFECT_PARAMETER_RESOLVER_SCRIPT.build_weapon_context(weapon, "wind", {
		"damage_multiplier": 0.7,
		"knockback_speed": 450.0,
		"knockback_duration": 0.3,
		"blade_speed": 480.0,
		"blade_lifetime": 0.46,
		"field_search_radius": 18.0,
		"field_radius_multiplier": 1.35,
		"wet_propagation_radius": 92.0,
		"wet_propagation_limit": 4.0,
		"wet_duration": 3.0,
		"wet_slow_multiplier": 0.8,
	}, attachment_item_id)
	var away_direction := direction.normalized() if not direction.is_zero_approx() else Vector2.RIGHT
	if damage_event.source_player != null and is_instance_valid(damage_event.source_player):
		away_direction = damage_event.source_player.global_position.direction_to(enemy.global_position)
	if away_direction.is_zero_approx():
		away_direction = Vector2.RIGHT
	if emit_blade:
		WIND_BLADE_EFFECT_SCRIPT.spawn(parent, hit_position, away_direction, context.get_resolved_parameter("blade_speed", 480.0), context.get_resolved_parameter("blade_lifetime", 0.46), weapon, damage_event, enemy.get_instance_id(), Callable(), attachment_item_id)
	if enemy.can_be_pushed_by_wind():
		enemy.apply_knockback(away_direction, context.get_resolved_parameter("knockback_speed", 900.0), context.get_resolved_parameter("knockback_duration", 0.34), context.get_resolved_parameter("control_power", 0.0))
	else:
		enemy.show_control_resistance()
	var wind_damage := damage_event.get_elemental_damage(context.get_resolved_parameter("damage_multiplier", 0.7))
	enemy.take_attack_damage(wind_damage, damage_event, false, away_direction if enemy.can_be_pushed_by_wind() else Vector2.ZERO)
	var search_radius := maxf(context.get_resolved_parameter("field_search_radius", 18.0), 0.0)
	var field_multiplier := maxf(context.get_resolved_parameter("field_radius_multiplier", 1.35), 1.0)
	_expand_wind_fields(parent, enemy.global_position, search_radius, field_multiplier)
	if enemy.has_status("wet"):
		var propagation_radius := maxf(context.get_resolved_parameter("wet_propagation_radius", 92.0), 0.0)
		var propagation_limit := clampi(int(roundi(context.get_resolved_parameter("wet_propagation_limit", 4.0))), 0, 16)
		if propagation_limit == 0:
			return
		var propagated := 0
		# Each reaction callback may move later targets. Keep this scan live;
		# a prefiltered radius snapshot could miss a target moved into range.
		DIAGNOSTICS.count(&"wind_live_scans")
		for node in EnemyRegistry.get_registered_enemies():
			var other := node as EnemyController
			if other == null or other == enemy or not other.is_alive() or enemy.global_position.distance_to(other.global_position) > propagation_radius:
				continue
			ELEMENT_REACTION_RESOLVER_SCRIPT.apply_element(other, "water", {
				"parent": parent, "hit_position": other.global_position,
				"source_id": damage_event.source_weapon_id,
				"original_damage": damage_event.get_elemental_base_damage(),
				"damage_event": damage_event,
				"wet_duration": maxf(context.get_resolved_parameter("wet_duration", 3.0), 0.1),
				"wet_slow_multiplier": clampf(context.get_resolved_parameter("wet_slow_multiplier", 0.8), 0.05, 1.0),
			})
			ELEMENT_REACTION_RESOLVER_SCRIPT.emit_feedback(parent, "wet_spread", enemy.global_position, {"target": other.global_position})
			propagated += 1
			if propagated >= propagation_limit:
				break


static func _expand_wind_fields(parent: Node, point: Vector2, radius: float, multiplier: float) -> void:
	FIRE_PATCH_SCRIPT.expand_nearby_fields(point, radius, multiplier)
	for node in parent.get_tree().get_nodes_in_group("ice_fields"):
		var field := node as IceFieldEffect
		if is_instance_valid(field) and field.global_position.distance_to(point) <= radius + field._radius:
			field.expand_from_wind(multiplier)
