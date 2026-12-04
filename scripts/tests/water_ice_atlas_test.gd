extends "res://scripts/tests/pixel_combat_effect_test.gd"

const CUE = preload("res://scripts/effects/element_reaction_visual.gd")
const HIT_AUDIT = preload("res://scripts/battle/enchantment_hit_audit.gd")


func _run() -> void:
	# Test the actual body edge, including the sprite's offset collision shape.
	await setup([Vector2.ZERO, Vector2.ZERO], {"radius": 96.0})
	for index in enemies.size():
		var shape := enemies[index].get_node("CollisionShape2D") as CollisionShape2D
		var radius: float = shape.shape.height * 0.5 if shape.shape is CapsuleShape2D else shape.shape.radius
		enemies[index].position = Vector2(75.3984 + radius + (-2.0 if index == 0 else 2.0), 0) - shape.position
	await frames()
	var wave := spawn_effect("water_wave") as WaterWaveEffect
	check(is_equal_approx(wave._radius, 75.3984), "water collision reaches the reviewed terminal visual radius")
	check(enemies[0].current_hp == 9955 and enemies[0].has_status("wet"), "inside reduced body edge receives immediate water damage and wet")
	check(enemies[1].current_hp == 10000 and not enemies[1].has_status("wet"), "outside reduced body edge receives no water hit")
	check(wave.texture_filter == CanvasItem.TEXTURE_FILTER_NEAREST, "water uses nearest sampling")
	wave._elapsed = wave._duration * 0.5
	check(wave._get_visual_frame() == 7, "water block flow advances at 18 visual frames per second")
	GameGlobal.set_runtime_flag("battle_runtime_paused", true)
	wave._process(1.0)
	check(is_equal_approx(wave._elapsed, wave._duration * 0.5), "water block animation pauses")
	GameGlobal.set_runtime_flag("battle_runtime_paused", false)
	wave._process(wave._duration)
	check(wave.is_queued_for_deletion(), "water block effect expires on the original clock")

	await setup([Vector2(80, 0), Vector2(190, 0)], {"radius": 96.0})
	weapon.runtime_stats.damage_area_size = 100.0
	wave = spawn_effect("water_wave") as WaterWaveEffect
	check(is_equal_approx(wave._radius, 113.0976), "area bonus scales the terminal water footprint")
	check(enemies[0].current_hp == 9955 and enemies[1].current_hp == 10000, "area bonus preserves physical coverage")
	check(CUE.SHARD_ATLASES.size() == 4, "both shard kinds and detail tiers are preloaded")
	for index in CUE.SHARD_ATLASES.size():
		check(CUE.SHARD_ATLASES[index].get_size() == Vector2(896, 560 if index < 2 else 672), "shard atlas is imported at its reviewed resolution")

	for kind in ["freeze", "thaw"]:
		await setup([])
		CUE.spawn(host, kind, Vector2.ZERO)
		var cue = host.get_child(0)
		cue.set_process(false)
		var lifetime := 0.62 if kind == "freeze" else 0.72
		check(is_equal_approx(cue.duration, lifetime), kind + " retains its duration")
		check(cue.texture_filter == CanvasItem.TEXTURE_FILTER_NEAREST, kind + " uses nearest sampling")
		if kind == "freeze": check(not cue.z_as_relative and cue.z_index > 0, "freeze shards render over the enemy even under a different simulation parent")
		CUE.spawn(host, kind, Vector2.ZERO)
		check(host.get_child_count() == 1, kind + " retains simultaneous cue merging")
		GameGlobal.set_runtime_flag("battle_runtime_paused", true)
		cue._process(1.0)
		check(cue.elapsed == 0.0, kind + " PNG animation pauses")
		GameGlobal.set_runtime_flag("battle_runtime_paused", false)
		cue._process(0.1)
		check(cue._get_atlas_frame() == 6, kind + " advances at 60 animation frames per second")
		cue._process(lifetime - 0.11)
		check(not cue.is_queued_for_deletion(), kind + " remains until its lifetime ends")
		cue._process(0.02)
		check(cue.is_queued_for_deletion(), kind + " expires without an extra animation tail")

	await _check_queued_water()
	await _check_queued_split()
	await _check_projectile_split_water_limit()
	await _check_enchantment_hit_audit()
	await _check_ice_cast_deduplication()
	host.queue_free()
	await frames()
	AudioManager.stop_combat_sfx()
	await get_tree().create_timer(0.25).timeout
	print("WATER_ICE_ATLAS_TEST checks=", checks, " failures=", failures)
	get_tree().quit(1 if failures > 0 else 0)


func _check_queued_water() -> void:
	await setup([Vector2.ZERO, Vector2(180, 0), Vector2(34, 0)], {"radius": 132.0})
	WaterWaveEffect.spawn(host, Vector2.ZERO, weapon, event, "", true)
	check(enemies[0].current_hp == 10000 and not enemies[0].has_status("wet"), "queued water does not settle inside spawn")
	enemies[0].position.x = 180
	enemies[1].position = Vector2.ZERO
	enemies[2].alive = false
	event.original_damage = 200
	await frames()
	check(enemies[0].current_hp == 9955 and enemies[0].has_status("wet"), "queued water keeps original hit and damage snapshot")
	check(enemies[1].current_hp == 10000 and enemies[2].current_hp == 10000, "queued water excludes newcomers and skips dead targets")


func _check_queued_split() -> void:
	await setup([Vector2.ZERO])
	weapon._attached_item_instances = [
		{"effect_ids": ["split"], "item_instance_id": "test_split"},
		{"effect_ids": ["water"], "item_instance_id": "test_water"},
		{"effect_ids": ["ice"], "item_instance_id": "test_ice"},
	]
	EffectScheduler.stagger_split = true
	EffectScheduler.stagger_water = true
	var branch := event.continue_after_split({"enchantment_start": 1})
	for contact in 4:
		CombatEffectWorld.trigger_weapon_impact(host, weapon, branch, Vector2.ZERO, Vector2.RIGHT, enemies[0])
	check(enemies[0].current_hp == 10000 and branch.proc_budget.values() == [3, 3],
		"queued split reserves the original per-slot proc budget at impact")
	for frame in 12:
		if EffectScheduler.combat_queue_stats().pending == 0: break
		await get_tree().process_frame
	check(enemies[0].has_status("frozen") and EffectScheduler.combat_queue_stats().pending == 0,
		"queued split resolves water before ice in the same suffix")
	EffectScheduler.stagger_split = false
	EffectScheduler.stagger_water = false
	EffectScheduler.split_proc_limit = 1
	var limited := event.continue_after_split({"enchantment_start": 1})
	limited.proc_budget = {}
	for contact in 4:
		CombatEffectWorld.trigger_weapon_impact(host, weapon, limited, Vector2.ZERO, Vector2.RIGHT, enemies[0])
	check(limited.proc_budget.values() == [1, 1], "optional split limit admits one use per suffix slot")
	var direct := event.duplicate_event()
	direct.enchantment_start = 1
	direct.proc_budget = {}
	for contact in 4:
		CombatEffectWorld.trigger_weapon_impact(host, weapon, direct, Vector2.ZERO, Vector2.RIGHT, enemies[0])
	check(direct.proc_budget.values() == [3, 3], "optional split limit leaves direct per-slot budget intact")
	EffectScheduler.split_proc_limit = 3


func _check_projectile_split_water_limit() -> void:
	await setup([Vector2.ZERO])
	weapon._attached_item_instances = [
		{"effect_ids": ["water"], "item_instance_id": "prefix_water"},
		{"effect_ids": ["split"], "item_instance_id": "test_split"},
		{"effect_ids": ["water"], "item_instance_id": "first_water"},
		{"effect_ids": ["water"], "item_instance_id": "second_water"},
		{"effect_ids": ["ice"], "item_instance_id": "test_ice"},
	]
	var original_limit := EffectScheduler.projectile_split_water_limit
	EffectScheduler.projectile_split_water_limit = true
	CombatEffectWorld.trigger_weapon_impact(host, weapon, event, Vector2.ZERO)
	check(enemies[0].current_hp == 9955, "root water before the split boundary deals immediate damage")
	var first := event.continue_after_split({"enchantment_start": 2})
	first.mark_projectile_split()
	CombatEffectWorld.trigger_ground_weapon_impact(host, weapon, first, Vector2.ZERO, Vector2.RIGHT, "water")
	check(enemies[0].current_hp == 9910, "first projectile fragment triggers only one wave across two water slots")
	var sibling := event.continue_after_split({"enchantment_start": 3})
	sibling.mark_projectile_split()
	CombatEffectWorld.trigger_ground_weapon_impact(host, weapon, sibling, Vector2.ZERO, Vector2.RIGHT, "water")
	check(enemies[0].current_hp == 9910 and not event.proc_budget.has("second_water"), "sibling shares the spent cap even with a different water slot")
	for contact in 4:
		CombatEffectWorld.trigger_ground_weapon_impact(host, weapon, sibling, Vector2.ZERO, Vector2.RIGHT, "ice")
	check(event.proc_budget.get("test_ice") == 3, "projectile split keeps the existing non-water proc limit")
	CombatEffectWorld.trigger_weapon_impact(host, weapon, event, Vector2.ZERO)
	check(event.proc_budget.get("prefix_water") == 2, "spent split cap does not restrict the root water budget")
	var independent := DamageEvent.create({"damage": 100, "original_damage": 100}).continue_after_split({"enchantment_start": 3})
	independent.mark_projectile_split()
	CombatEffectWorld.trigger_ground_weapon_impact(host, weapon, independent, Vector2.ZERO, Vector2.RIGHT, "water")
	check(independent.proc_budget.get("second_water") == 1, "another original projectile gets its own water allowance")
	var non_projectile := DamageEvent.new().continue_after_split({"enchantment_start": 2})
	CombatEffectWorld.trigger_ground_weapon_impact(host, weapon, non_projectile, Vector2.ZERO, Vector2.RIGHT, "water")
	check(non_projectile.proc_budget.get("first_water") == 1 and non_projectile.proc_budget.get("second_water") == 1,
		"non-projectile split still admits both slots")
	EffectScheduler.projectile_split_water_limit = false
	CombatEffectWorld.trigger_ground_weapon_impact(host, weapon, sibling, Vector2.ZERO, Vector2.RIGHT, "water")
	check(event.proc_budget.get("second_water") == 1, "legacy comparison restores the separate water slot budget")
	EffectScheduler.projectile_split_water_limit = original_limit


func _check_enchantment_hit_audit() -> void:
	await setup([Vector2.ZERO])
	var original_setting := IceFieldEffect.deduplicate_cast_hits
	IceFieldEffect.deduplicate_cast_hits = false
	HIT_AUDIT.start()
	event.attack_context = {"bounce_used": false}
	WaterWaveEffect.spawn(host, Vector2.ZERO, weapon, event)
	IceFieldEffect.spawn(host, Vector2.ZERO, weapon, event.duplicate_event())
	var after_first_ice := enemies[0].current_hp
	IceFieldEffect.spawn(host, Vector2.ZERO, weapon, event.continue_after_split({}))
	var tally := HIT_AUDIT.snapshot()
	check(tally.totals == [3, 1, 2] and tally.by_effect.ice == [2, 1, 2], "audit distinguishes same-element and cross-element repeats across effects")
	check(enemies[0].current_hp < after_first_ice and enemies[0].has_status("frozen"), "audit neither blocks repeated damage nor changes freezing")
	HIT_AUDIT.clear_counts()
	IceFieldEffect.spawn(host, Vector2.ZERO, weapon, event.duplicate_event())
	var new_cast := event.duplicate_event()
	new_cast.attack_context = {"bounce_used": false}
	IceFieldEffect.spawn(host, Vector2.ZERO, weapon, new_cast)
	check(HIT_AUDIT.snapshot().totals == [2, 1, 1], "audit keeps warm-up history but separates a new cast")
	HIT_AUDIT.enabled = false
	IceFieldEffect.deduplicate_cast_hits = original_setting


func _check_ice_cast_deduplication() -> void:
	await setup([Vector2.ZERO, Vector2(240, 0)])
	var original_setting := IceFieldEffect.deduplicate_cast_hits
	IceFieldEffect.deduplicate_cast_hits = true
	event.attack_context = {"bounce_used": false}
	IceFieldEffect.spawn(host, Vector2.ZERO, weapon, event)
	check(enemies[0].current_hp < 10000 and enemies[0].has_status("slowed"), "first ice field still deals damage and slows")
	enemies[0].apply_wet()
	var after_first_ice := enemies[0].current_hp
	IceFieldEffect.spawn(host, Vector2.ZERO, weapon, event.continue_after_split({}))
	var ice_fields := host.get_children().filter(func(child): return child is IceFieldEffect and not child.is_queued_for_deletion())
	check(ice_fields.size() == 2, "overlapping sibling field still spawns")
	if ice_fields.size() != 2:
		IceFieldEffect.deduplicate_cast_hits = original_setting
		return
	var sibling_field := ice_fields.back() as IceFieldEffect
	check(enemies[0].current_hp == after_first_ice and enemies[0].has_status("wet") and not enemies[0].has_status("frozen"),
		"repeat ice skips both damage and reaction")
	check(enemies[1].current_hp == 10000, "outside target not claimed by the cast")
	enemies[1].position = Vector2.ZERO
	await frames()
	sibling_field._damage_enemies()
	check(enemies[1].current_hp < 10000 and enemies[1].has_status("slowed"), "persistent sibling field can hit a new target")
	var new_cast := event.duplicate_event()
	new_cast.attack_context = {"bounce_used": false}
	IceFieldEffect.spawn(host, Vector2.ZERO, weapon, new_cast)
	check(enemies[0].current_hp < after_first_ice and enemies[0].has_status("frozen"), "new cast can damage and freeze a previously hit target")
	var before_water := enemies[0].current_hp
	WaterWaveEffect.spawn(host, Vector2.ZERO, weapon, event)
	check(enemies[0].current_hp < before_water, "same-cast water can still deal damage after ice")
	new_cast.attack_context = {}
	var after_new_cast := enemies[0].current_hp
	IceFieldEffect.spawn(host, Vector2.ZERO, weapon, new_cast)
	var after_first_unscoped := enemies[0].current_hp
	IceFieldEffect.spawn(host, Vector2.ZERO, weapon, new_cast)
	check(after_first_unscoped < after_new_cast and enemies[0].current_hp < after_first_unscoped, "unscoped ice fields retain their separate damage")
	IceFieldEffect.deduplicate_cast_hits = original_setting
