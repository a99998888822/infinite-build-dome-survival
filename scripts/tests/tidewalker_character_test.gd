extends Node2D

const REACTIONS = preload("res://scripts/effects/element_reaction_resolver.gd")
const BOW := "weapon_void_blade"
const CHARACTER := "character_tidewalker"
const TRAIT := "frost_apprentice"
var checks := 0
var failures := 0
var hit_count := 0


func _ready() -> void:
	_run.call_deferred()


func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("FAIL " + label)


func _run() -> void:
	CampProgression.begin_transient_session()
	GameGlobal.set_runtime_flag("battle_runtime_paused", false)
	var player := preload("res://scenes/player/player_root.tscn").instantiate() as PlayerController
	add_child(player)
	player.set_physics_process(false)
	check(player.initialize_from_character(CHARACTER), "Frost Apprentice initializes")
	check(player.has_character_trait(TRAIT), "Frost Apprentice carries its frost trait")
	check(player.get_stat("max_hp") == 12 and player.get_stat("move_speed") == 135 and player.get_stat("load_capacity") == 100, "Frost Apprentice combat stats")
	var loadout := WeaponLoadout.new()
	add_child(loadout)
	loadout.set_physics_process(false)
	check(loadout.initialize(player), "starting loadout initializes")
	var bow := loadout.get_weapon_instance(BOW)
	if bow != null:
		check(loadout.get_owned_weapons().size() == 1 and bow.get_attachment_slot_count() == 2, "only the starting bow with two slots is granted")
		var attachments := bow.get_attached_item_instances()
		check(attachments.map(func(item: Dictionary): return item.base_item_id) == ["scroll_bounce", "scroll_water"], "Bounce precedes Water in the equipped slots")
		check(loadout.get_total_load_cost() == 28 and int(DataRegistry.get_record("weapons", BOW).attachment_slots) == 1, "enchanted bow pays load without changing the catalog bow")
		_check_appended_frost(bow, player)
		await _test_elements(bow, player)
	else:
		check(false, "starting bow exists")
	_test_animations(player)
	await get_tree().create_timer(0.65).timeout
	AudioManager.stop_combat_sfx()
	CampProgression.end_transient_session()
	print("FROST_APPRENTICE checks=", checks, " failures=", failures)
	get_tree().quit(0 if failures == 0 else 1)


## Every weapon appends one extra Frost enchantment without spending a slot.
func _check_appended_frost(bow: WeaponInstance, player: PlayerController) -> void:
	var sequence := bow.get_enchantment_sequence()
	check(sequence.map(func(entry: Dictionary): return entry.effect_id) == ["bounce", "water", "ice"], "the trait appends one Frost proc after the configured enchantments")
	check(bow.get_attached_item_instances().size() == 2 and bow.get_effect_instances("ice").is_empty(), "the appended Frost is not an attachment")
	var other := WeaponInstance.new()
	check(other.initialize("weapon_plasma_cannon", player), "a second weapon initializes for the trait check")
	check(other.get_effect_instances("ice").is_empty() and other.get_enchantment_sequence().any(func(entry: Dictionary): return entry.effect_id == "ice"), "every acquired weapon appends its own Frost proc")
	var bystander := preload("res://scenes/player/player_root.tscn").instantiate() as PlayerController
	bystander.auto_initialize_on_ready = false
	bystander.character_data = {"traits": []}
	var plain := WeaponInstance.new()
	check(plain.initialize("weapon_plasma_cannon", bystander) and not plain.get_enchantment_sequence().any(func(entry: Dictionary): return entry.effect_id == "ice"), "weapons held by another character stay unchanged")
	bystander.free()


func _test_elements(bow: WeaponInstance, player: PlayerController) -> void:
	var enemy := preload("res://scenes/enemy/mutated_grub.tscn").instantiate() as EnemyController
	enemy.position = Vector2(180, 40)
	add_child(enemy)
	enemy.set_physics_process(false)
	enemy.current_hp = 10000
	enemy.damage_received.connect(func(_source: String, _amount: int): hit_count += 1)
	await get_tree().physics_frame
	await get_tree().physics_frame
	var event := DamageEvent.create({
		"damage": 20, "original_damage": 20, "control_power": 0,
		"source_weapon_id": BOW, "source_player": player,
	})
	# Wet keeps reacting and stays visible, but never slows.
	_clear_status(enemy)
	REACTIONS.apply_element(enemy, "water", {"damage_event": event, "wet_duration": 5.0, "wet_slow_multiplier": 0.8})
	check(enemy.has_status("wet") and enemy.get_status_visual_mask() & 1 == 1, "Wet still applies and draws its surface")
	check(enemy._wet_slow_multiplier == 1.0 and enemy._slowed_remaining == 0.0, "Frost Apprentice Wet applies no movement slow")
	var wet_remaining := enemy._wet_remaining
	check(is_equal_approx(wet_remaining, 5.0), "Wet keeps its full duration")
	var electric := REACTIONS.apply_element(enemy, "electric", {"damage_event": event})
	check(electric.extra_trigger and electric.wet_consumed and not enemy.has_status("wet"), "Wet is still consumed by conduction")
	# Frost no longer slows, and a wet target still freezes.
	_clear_status(enemy)
	REACTIONS.apply_element(enemy, "ice", {"damage_event": event, "slow_duration": 3.0, "slow_multiplier": 0.6})
	check(not enemy.has_status("slowed") and enemy._slow_multiplier == 1.0, "Frost Apprentice Frost applies no movement slow")
	_clear_status(enemy)
	REACTIONS.apply_element(enemy, "water", {"damage_event": event, "wet_duration": 5.0, "wet_slow_multiplier": 0.8})
	var ice := REACTIONS.apply_element(enemy, "ice", {"damage_event": event, "freeze_duration": 1.0})
	check(enemy.has_status("frozen") and ice.wet_consumed, "Frost on Wet still freezes and consumes the Wet")
	enemy._process_freeze(2.0)
	check(enemy.has_status("wet") and enemy._wet_slow_multiplier == 1.0, "Thaw re-applies Wet without a slow")
	# Thaw fires a reaction cue; release its queued voice before the next check.
	AudioManager.stop_combat_sfx()
	await get_tree().process_frame
	AudioManager.stop_combat_sfx()
	# The same requests from a source without the trait keep the normal slow.
	var plain_event := DamageEvent.create({"damage": 20, "original_damage": 20, "control_power": 0, "source_weapon_id": BOW})
	_clear_status(enemy)
	REACTIONS.apply_element(enemy, "water", {"damage_event": plain_event, "wet_duration": 5.0, "wet_slow_multiplier": 0.8})
	check(is_equal_approx(enemy._wet_slow_multiplier, 0.8), "ordinary Wet still slows")
	_clear_status(enemy)
	REACTIONS.apply_element(enemy, "ice", {"damage_event": plain_event, "slow_duration": 3.0, "slow_multiplier": 0.6})
	check(enemy.has_status("slowed") and is_equal_approx(enemy._slow_multiplier, 0.6), "ordinary Frost still slows")
	# Each bow impact appends one Frost field, including the Bounce replay.
	_clear_status(enemy)
	var fields_before := _ice_field_count()
	CombatEffectWorld.trigger_weapon_impact(self, bow, bow.calculate_damage_events()[0], enemy.global_position, Vector2.RIGHT, enemy)
	await get_tree().create_timer(0.25).timeout
	check(_ice_field_count() == fields_before + 2, "the bow impact and its Bounce replay each append one Frost field")
	check(hit_count > 0, "Frost impacts still deal damage")
	enemy.queue_free()


func _ice_field_count() -> int:
	return get_tree().get_nodes_in_group("ice_fields").size()


func _clear_status(enemy: EnemyController) -> void:
	enemy.clear_wet()
	enemy._slowed_remaining = 0.0
	enemy._slow_multiplier = 1.0
	enemy._wet_slow_multiplier = 1.0
	enemy._frozen_remaining = 0.0
	enemy._thaw_reaction_data.clear()


func _test_animations(player: PlayerController) -> void:
	var animator := player.action_animator
	check(animator.locomotion_only and animator.current_clip == "idle" and player.sprite.hframes == 4 and player.sprite.scale == Vector2(1.5, 1.5), "Frost Apprentice starts in 1.5x idle with locomotion-only playback")
	animator.tick(0.39, false)
	check(animator.current_frame == 0, "idle holds the first frame for 400ms")
	animator.tick(0.01, false)
	check(animator.current_frame == 1, "idle advances after 400ms")
	animator.tick(1.2, false)
	check(animator.current_frame == 0, "idle loops after 1600ms")
	animator.tick(0.0, true)
	animator.tick(0.19, true)
	check(animator.current_clip == "move" and animator.current_frame == 0, "movement holds the first frame for 200ms")
	player.play_weapon_action(BOW)
	animator.tick(0.01, true)
	check(animator.current_frame == 1, "movement advances after 200ms even while attacking")
	animator.tick(0.6, true)
	check(animator.current_frame == 0, "movement loops after 800ms")
	animator.tick(0.0, false)
	animator.tick(0.39, false)
	player.play_weapon_action("weapon_kunyu_ritual_tome", null, 0.7)
	animator.tick(0.01, false)
	check(animator.current_clip == "idle" and animator.current_frame == 1, "a stationary sustained attack does not reset idle")
	player.play_mobility_action("weapon_dash_blade", Vector2.LEFT)
	animator.tick(0.25, false, true)
	check(animator.current_clip == "idle" and animator.current_frame == 1, "stationary mobility takeoff does not change the visible clip")
	animator.tick(0.01, true, true)
	check(animator.current_clip == "move" and animator.current_frame == 0, "actual mobility displacement starts movement")
