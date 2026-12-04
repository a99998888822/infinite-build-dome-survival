extends RefCounted
class_name ElementReactionResolver

const REACTION_VISUAL = preload("res://scripts/effects/element_reaction_visual.gd")
const REACTION_TEXT = preload("res://scripts/effects/element_reaction_text.gd")
const REFLECTION = preload("res://scripts/effects/light_reflection_effect.gd")
const DIAGNOSTICS = preload("res://scripts/battle/combat_diagnostics.gd")

const ELEMENT_WATER: String = "water"
const ELEMENT_FIRE: String = "fire"
const ELEMENT_ICE: String = "ice"
const ELEMENT_ELECTRIC: String = "electric"
const ELEMENT_LIGHT: String = "light"
const ELEMENT_DARK: String = "dark"

const DEFAULT_WET_DURATION: float = 5.0
const DEFAULT_WET_SLOW_MULTIPLIER: float = 0.8
const DEFAULT_BURN_DURATION: float = 3.0
const DEFAULT_BURN_TICK_DAMAGE_PERCENT: float = 0.10
const DEFAULT_FREEZE_DURATION: float = 1.0
const DEFAULT_ICE_SLOW_DURATION: float = 3.0
const DEFAULT_ICE_SLOW_MULTIPLIER: float = 0.6
const DEFAULT_STUN_DURATION: float = 0.5
const DEFAULT_LIGHT_DURATION: float = 5.0
const DEFAULT_DARK_DURATION: float = 2.0
const DEFAULT_STEAM_DAMAGE_MULTIPLIER: float = 1.5
const DARK_FLAME_DURATION: float = 10.0
## Character traits that rewrite this player's water and frost behaviour.
const TRAIT_PERSISTENT_WET: String = "persistent_wet"
const TRAIT_FROST_APPRENTICE: String = "frost_apprentice"

enum ElectricContact { NONE = 0, BURNING_DETONATED = 1, EXTRA_TRIGGER = 2 }


## Most water contacts only refresh wet. Avoid constructing generic input and
## result dictionaries for every victim; complex reactions keep the generic API.
static func apply_water_contact(enemy: EnemyController, parent: Node, event: DamageEvent,
		wet_duration: float, wet_slow_multiplier: float, in_audio_scope: bool = false) -> void:
	if DIAGNOSTICS.enabled: DIAGNOSTICS.count(&"contacts.water")
	if not is_instance_valid(enemy) or not enemy.is_alive(): return
	var breakdown := DIAGNOSTICS.enabled and DIAGNOSTICS.impact_breakdown_active()
	var contact_phase := DIAGNOSTICS.begin_impact_phase() if breakdown else 0
	if enemy.needs_water_reaction():
		apply_element(enemy, "water", {
			"parent": parent, "hit_position": enemy.global_position,
			"source_id": event.source_weapon_id, "damage": event.damage,
			"original_damage": event.get_elemental_base_damage(),
			"wet_duration": wet_duration, "wet_slow_multiplier": wet_slow_multiplier,
			"damage_event": event})
		if breakdown:
			DIAGNOSTICS.finish_impact_breakdown("contact_reaction", contact_phase)
		return
	if not in_audio_scope: AudioManager.begin_combat_audio()
	var hit_position := enemy.global_position
	if DIAGNOSTICS.wet_refresh_audit_enabled:
		_audit_wet_refresh(enemy, wet_duration, wet_slow_multiplier, event)
	else:
		_apply_wet(enemy, wet_duration, wet_slow_multiplier, event.control_power, event)
	if enemy.has_status("burning"):
		if enemy.has_status("holy_flame"): emit_feedback(parent, "holy", hit_position)
		if enemy.has_status("dark_flame"): emit_feedback(parent, "dark_flame", hit_position)
	if enemy.claim_light_reflection():
		var direction := Vector2.RIGHT
		if is_instance_valid(event.source_player):
			direction = event.source_player.global_position.direction_to(enemy.global_position)
		REFLECTION.spawn(parent, hit_position, direction, event, REFLECTION.DEFAULT_RADIUS * event.damage_area_scale)
	if not in_audio_scope: AudioManager.end_combat_audio()
	if breakdown:
		DIAGNOSTICS.finish_impact_breakdown("contact_refresh", contact_phase)


## Native lightning contacts supply no damage_event to the reaction resolver.
## They need only these two outcomes, without a generic input/result dictionary.
## Keep each live state check and audio scope: callbacks can change the enemy.
static func apply_electric_contact(enemy: EnemyController, parent: Node, hit_position: Vector2,
		stun_duration: float, control_power: float, detonate_burning: float) -> int:
	preload("res://scripts/battle/combat_diagnostics.gd").count(&"contacts.electric")
	if not is_instance_valid(enemy) or not enemy.is_alive(): return ElectricContact.NONE
	AudioManager.begin_combat_audio()
	var was_holy := enemy.has_status("holy_flame")
	var was_dark_flame := enemy.has_status("dark_flame")
	var result := _apply_electric_statuses(enemy, parent, hit_position, stun_duration, control_power, detonate_burning)
	if not was_holy and enemy.has_status("holy_flame"):
		emit_feedback(parent, "holy", hit_position)
	if not was_dark_flame and enemy.has_status("dark_flame"):
		emit_feedback(parent, "dark_flame", hit_position)
	AudioManager.end_combat_audio()
	return result


static func _apply_electric_statuses(enemy: Node, parent: Node, hit_position: Vector2,
		stun_duration: float, control_power: float, detonate_burning: float, reaction_data: Variant = null) -> int:
	enemy.apply_lightning_stun(maxf(stun_duration, 0.1), control_power)
	# The generic API reads its mutable payload after the stun callback, and
	# only if burning is present. Native contacts pass an already captured value.
	if enemy.has_status("burning") and (float(reaction_data.get("detonate_burning", 0.0)) if reaction_data != null else detonate_burning) > 0.0:
		enemy.clear_burning()
		return ElectricContact.BURNING_DETONATED
	if enemy.has_status("wet"):
		enemy.consume_wet()
		# A single local cue replaces both the wet outline and stun orbit.
		if is_instance_valid(enemy._lightning_visual): enemy._lightning_visual.hide()
		emit_feedback(parent, "conduct", hit_position, {"follow": weakref(enemy)})
		return ElectricContact.EXTRA_TRIGGER
	return ElectricContact.NONE


static func apply_element(enemy: Node, element_id: String, reaction_data: Dictionary = {}) -> Dictionary:
	if preload("res://scripts/battle/combat_diagnostics.gd").enabled:
		preload("res://scripts/battle/combat_diagnostics.gd").count(StringName("element_attempts." + element_id))
	var result := {
		"element_id": element_id,
		"extra_trigger": false,
		"neutralized": false,
		"wet_consumed": false,
		"steam_damage": 0,
		"light_freeze": false,
		"burning_detonated": false,
		"reaction_id": "",
	}
	if enemy == null or not is_instance_valid(enemy) or not enemy.has_method("is_alive") or not enemy.is_alive():
		return result
	AudioManager.begin_combat_audio()

	var parent: Node = reaction_data.get("parent", enemy.get_parent())
	var hit_position: Vector2 = reaction_data.get("hit_position", enemy.global_position)
	var source_id := str(reaction_data.get("source_id", "element_%s" % element_id))
	var control_power := _get_control_power(reaction_data)
	var was_holy: bool = enemy.has_status("holy_flame")
	var was_dark_flame: bool = enemy.has_status("dark_flame")
	match element_id:
		ELEMENT_WATER:
			if enemy.has_status("burning"):
				var steam_damage := _get_steam_damage(reaction_data)
				_emit_steam(parent, hit_position)
				var original_damage := maxi(int(roundi(float(reaction_data.get("original_damage", reaction_data.get("damage", 0.0))))), 1)
				var damage_components: Array[int] = [original_damage, maxi(steam_damage - original_damage, 0)]
				_deal_reaction_damage(enemy, reaction_data,
					steam_damage,
					source_id,
					false,
					hit_position.direction_to(enemy.global_position),
					damage_components,
				)
				result["steam_damage"] = steam_damage
				if not enemy.has_status("dark_flame"):
					enemy.clear_burning()
					result["neutralized"] = true
			elif enemy.has_status("slowed") and not enemy.has_status("frozen"):
				result["wet_consumed"] = _freeze(enemy, reaction_data, parent, hit_position)
			else:
				_apply_wet(enemy,
					float(reaction_data.get("wet_duration", DEFAULT_WET_DURATION)),
					float(reaction_data.get("wet_slow_multiplier", DEFAULT_WET_SLOW_MULTIPLIER)),
					control_power,
					reaction_data.get("damage_event"),
				)
		ELEMENT_FIRE:
			if enemy.has_status("wet"):
				var steam_damage := _get_steam_damage(reaction_data)
				result["wet_consumed"] = enemy.consume_wet()
				_emit_steam(parent, hit_position)
				var original_damage := maxi(int(roundi(float(reaction_data.get("original_damage", reaction_data.get("damage", 0.0))))), 1)
				var damage_components: Array[int] = [original_damage, maxi(steam_damage - original_damage, 0)]
				_deal_reaction_damage(enemy, reaction_data,
					steam_damage,
					source_id,
					false,
					hit_position.direction_to(enemy.global_position),
					damage_components,
				)
				result["steam_damage"] = steam_damage
				if enemy.has_status("dark"):
					enemy.apply_burning(
						DARK_FLAME_DURATION,
						maxf(float(reaction_data.get("burn_tick_damage", original_damage * DEFAULT_BURN_TICK_DAMAGE_PERCENT)), 0.0),
						source_id,
						false,
						true,
					)
				else:
					result["neutralized"] = true
			else:
				var original_damage := maxf(float(reaction_data.get("original_damage", reaction_data.get("damage", 0.0))), 0.0)
				var tick_damage := float(reaction_data.get("burn_tick_damage", original_damage * DEFAULT_BURN_TICK_DAMAGE_PERCENT))
				var is_dark_flame: bool = enemy.has_status("dark")
				enemy.apply_burning(
					DARK_FLAME_DURATION if is_dark_flame else maxf(float(reaction_data.get("burn_duration", DEFAULT_BURN_DURATION)), 0.1),
					maxf(tick_damage, 0.0),
					source_id,
					enemy.has_status("light"),
					is_dark_flame,
				)
		ELEMENT_ICE:
			if enemy.has_status("wet"):
				result["wet_consumed"] = _freeze(enemy, reaction_data, parent, hit_position)
			elif not enemy.has_status("frozen") and not _source_has_trait(reaction_data.get("damage_event") as DamageEvent, TRAIT_FROST_APPRENTICE):
				var breakdown := DIAGNOSTICS.impact_breakdown_active()
				var slow_phase := DIAGNOSTICS.begin_impact_phase() if breakdown else 0
				enemy.apply_slow(
					maxf(float(reaction_data.get("slow_duration", DEFAULT_ICE_SLOW_DURATION)), 0.1),
					clampf(float(reaction_data.get("slow_multiplier", DEFAULT_ICE_SLOW_MULTIPLIER)), 0.05, 1.0),
					control_power,
				)
				if breakdown:
					DIAGNOSTICS.finish_impact_breakdown("ice_slow", slow_phase)
		ELEMENT_ELECTRIC:
			var flags := _apply_electric_statuses(enemy, parent, hit_position,
				float(reaction_data.get("stun_duration", DEFAULT_STUN_DURATION)), control_power,
				0.0, reaction_data)
			if flags & ElectricContact.BURNING_DETONATED:
				result["burning_detonated"] = true
				result["reaction_id"] = "thunder_fire_blast"
			if flags & ElectricContact.EXTRA_TRIGGER:
				result["extra_trigger"] = true
				result["wet_consumed"] = not enemy.has_persistent_wet()
		ELEMENT_LIGHT:
			if enemy.has_status("dark"):
				enemy.clear_blind()
				result["neutralized"] = true
				emit_feedback(parent, "cancel", hit_position)
			else:
				enemy.apply_light(maxf(float(reaction_data.get("light_duration", DEFAULT_LIGHT_DURATION)), 0.1))
		ELEMENT_DARK:
			if enemy.has_status("light"):
				enemy.clear_light()
				result["neutralized"] = true
				emit_feedback(parent, "cancel", hit_position)
			else:
				var blind_duration := maxf(float(reaction_data.get("dark_duration", DEFAULT_DARK_DURATION)), 0.1)
				var blind_interval := maxf(float(reaction_data.get("blind_retrigger_interval", 0.0)), 0.0)
				if blind_interval > 0.0:
					enemy.apply_blind(blind_duration, control_power, blind_interval)
				else:
					enemy.apply_blind(blind_duration, control_power)
	if not was_holy and enemy.has_status("holy_flame"):
		emit_feedback(parent, "holy", hit_position)
	if not was_dark_flame and enemy.has_status("dark_flame"):
		emit_feedback(parent, "dark_flame", hit_position)
	var damage_event: DamageEvent = reaction_data.get("damage_event")
	if damage_event != null and enemy.claim_light_reflection():
		result["light_freeze"] = true
		var direction := Vector2.RIGHT
		if is_instance_valid(damage_event.source_player):
			direction = damage_event.source_player.global_position.direction_to(enemy.global_position)
		REFLECTION.spawn(parent, hit_position, direction, damage_event, REFLECTION.DEFAULT_RADIUS * damage_event.damage_area_scale)
	AudioManager.end_combat_audio()
	return result


static func _deal_reaction_damage(enemy: Node, data: Dictionary, damage: int, source_id: String,
		critical: bool, direction: Vector2, components: Array[int]) -> int:
	var event := data.get("damage_event") as DamageEvent
	if event != null and enemy.has_method("take_attack_damage"):
		var reaction_event := event.duplicate_event()
		reaction_event.source_weapon_id = source_id
		return enemy.take_attack_damage(damage, reaction_event, critical, direction, components)
	return enemy.take_damage(damage, source_id, critical, direction, components)


static func _emit_steam(parent: Node, hit_position: Vector2) -> void:
	if parent == null or not is_instance_valid(parent):
		return
	emit_feedback(parent, "steam", hit_position)


static func _get_steam_damage(reaction_data: Dictionary) -> int:
	var original_damage := maxf(float(reaction_data.get("original_damage", reaction_data.get("damage", 0.0))), 0.0)
	return maxi(1, int(roundi(original_damage * float(reaction_data.get("steam_damage_multiplier", DEFAULT_STEAM_DAMAGE_MULTIPLIER)))))


static func _emit_ice_crystal(parent: Node, hit_position: Vector2) -> void:
	emit_feedback(parent, "freeze", hit_position)


static func _audit_wet_refresh(enemy: EnemyController, duration: float, slow: float, event: DamageEvent) -> void:
	var old_duration := enemy._wet_remaining
	var old_persistent := enemy._persistent_wet_remaining
	var old_slow := enemy._wet_slow_multiplier
	_apply_wet(enemy, duration, slow, event.control_power, event)
	var duration_changed := old_duration != enemy._wet_remaining or old_persistent != enemy._persistent_wet_remaining
	var slow_changed := old_slow != enemy._wet_slow_multiplier
	if duration_changed and slow_changed:
		DIAGNOSTICS.count(&"water.refresh.both_changed")
	elif duration_changed:
		DIAGNOSTICS.count(&"water.refresh.duration_only")
	elif slow_changed:
		DIAGNOSTICS.count(&"water.refresh.slow_only")
	else:
		DIAGNOSTICS.count(&"water.refresh.unchanged")


static func _apply_wet(enemy: EnemyController, duration: float, slow: float, control_power: float, event: DamageEvent) -> void:
	if _source_has_trait(event, TRAIT_PERSISTENT_WET):
		enemy.apply_persistent_wet(maxf(duration, 0.1), control_power)
	elif _source_has_trait(event, TRAIT_FROST_APPRENTICE):
		# Wet still reacts, spreads and draws its surface; only its slow is gone.
		# Passing a neutral multiplier keeps the write elision and control rules.
		enemy.apply_wet(maxf(duration, 0.1), 1.0, control_power)
	else:
		enemy.apply_wet(maxf(duration, 0.1), clampf(slow, 0.05, 1.0), control_power)


static func _source_has_trait(event: DamageEvent, trait_id: String) -> bool:
	return event != null and is_instance_valid(event.source_player) and event.source_player.has_character_trait(trait_id)


static func _freeze(enemy: Node, data: Dictionary, parent: Node, hit_position: Vector2) -> bool:
	var breakdown := DIAGNOSTICS.impact_breakdown_active()
	var freeze_phase := DIAGNOSTICS.begin_impact_phase() if breakdown else 0
	var consumed: bool = enemy.consume_wet()
	var thaw_data := data.duplicate()
	thaw_data["wet_duration"] = DEFAULT_WET_DURATION
	if not consumed:
		thaw_data["preserve_wet_on_thaw"] = true
	enemy.apply_freeze(maxf(float(data.get("freeze_duration", DEFAULT_FREEZE_DURATION)), 0.1), thaw_data, _get_control_power(data))
	if breakdown:
		DIAGNOSTICS.finish_impact_breakdown("freeze_status", freeze_phase)
	if enemy.has_status("frozen"):
		var cue_phase := DIAGNOSTICS.begin_impact_phase() if breakdown else 0
		_emit_ice_crystal(parent, hit_position)
		if breakdown:
			DIAGNOSTICS.finish_impact_breakdown("freeze_cue", cue_phase)
	return consumed


static func _get_control_power(data: Dictionary) -> float:
	if data.has("control_power"):
		return float(data.control_power)
	var event: DamageEvent = data.get("damage_event")
	return event.control_power if event != null else -1.0


static func emit_feedback(parent: Node, kind: String, hit_position: Vector2, options: Dictionary = {}) -> void:
	if not is_instance_valid(parent) or not parent.is_inside_tree():
		return
	AudioManager.play_reaction_sfx(kind)
	if kind == "conduct": REACTION_TEXT.spawn(parent, kind, hit_position)
	REACTION_VISUAL.spawn(parent, kind, hit_position, options)
