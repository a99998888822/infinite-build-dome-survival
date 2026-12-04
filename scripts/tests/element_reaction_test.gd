extends "res://scripts/tests/pixel_combat_effect_test.gd"

const R = preload("res://scripts/effects/element_reaction_resolver.gd")
const PARAMS = preload("res://scripts/effects/effect_parameter_resolver.gd")
const CUE = preload("res://scripts/effects/element_reaction_visual.gd")
const FOOTPRINT = preload("res://scripts/effects/spell_footprint.gd")


func element(enemy: EnemyController, id: String) -> Dictionary:
	return R.apply_element(enemy, id, {"parent": host, "hit_position": enemy.global_position,
		"original_damage": 100, "source_id": "reaction_test", "damage_event": event,
		"detonate_burning": 1.0})


func equip(ids: Array) -> void:
	weapon._attached_item_instances.clear()
	for id in ids:
		var item: Dictionary = DataRegistry.get_record("augmentations", id).duplicate(true)
		item["item_instance_id"] = "test_" + str(id)
		weapon._attached_item_instances.append(item)
	weapon._rebuild_attachment_effects()


func count_reflections() -> int:
	var count := 0
	for child in host.get_children():
		if child is LightReflectionEffect: count += 1
	return count


func body_bounds(enemy: EnemyController) -> Rect2:
	var body := enemy.get_node("CollisionShape2D") as CollisionShape2D
	return body.transform * body.shape.get_rect()


func _run() -> void:
	await _test_projected_frost_coverage()
	await _test_ice_geometry_audit()
	await _test_ice_rounded_edge()
	await setup([Vector2.ZERO])
	for ids in [["scroll_water", "scroll_black_hole"], ["scroll_black_hole", "scroll_water"]]:
		equip(ids)
		var water := PARAMS.build_weapon_context(weapon, "water")
		var hole := PARAMS.build_weapon_context(weapon, "black_hole")
		check(water.get_resolved_parameter("radius", 0) == 96 and is_equal_approx(water.get_resolved_parameter("duration", 0), 0.85), "water parameters isolated in " + str(ids))
		check(hole.get_resolved_parameter("radius", 0) == 90 and is_equal_approx(hole.get_resolved_parameter("duration", 0), 0.85), "black hole parameters isolated in " + str(ids))
	weapon._attached_item_instances[0]["rolled_parameters"] = {"radius": 99.0}
	var water := PARAMS.build_weapon_context(weapon, "water")
	check(water.get_resolved_parameter("radius", 0) == 96, "foreign rolled parameter does not leak")
	weapon.effect_modifiers.append({"effect_id": "*", "channel": "duration", "operation": "multiply", "value": 2.0})
	water = PARAMS.build_weapon_context(weapon, "water")
	check(is_equal_approx(water.get_resolved_parameter("duration", 0), 1.70), "explicit global modifier still works")

	for pair in [["water", "fire"], ["fire", "water"]]:
		await setup([Vector2.ZERO])
		element(enemies[0], pair[0])
		element(enemies[0], pair[1])
		check(enemies[0].current_hp == 9850 and not enemies[0].has_status("wet") and not enemies[0].has_status("burning"), "steam both orders " + str(pair))
	for pair in [["water", "ice"], ["ice", "water"]]:
		await setup([Vector2.ZERO])
		element(enemies[0], pair[0])
		element(enemies[0], pair[1])
		check(enemies[0].has_status("frozen") and not enemies[0].has_status("wet"), "freeze both orders " + str(pair))
		enemies[0]._process_freeze(1.1)
		check(enemies[0].has_status("wet") and not enemies[0].has_status("frozen") and not enemies[0].has_status("slowed"), "thaw restores wet without immediate refreeze")
	for pair in [["dark", "fire"], ["fire", "dark"]]:
		await setup([Vector2.ZERO])
		element(enemies[0], pair[0])
		element(enemies[0], pair[1])
		check(enemies[0].has_status("dark_flame") and enemies[0]._burning_remaining == 10.0, "dark flame both orders " + str(pair))
		element(enemies[0], "water")
		check(enemies[0].has_status("dark_flame") and enemies[0].current_hp == 9850, "water steams but preserves dark flame")
	for pair in [["light", "fire"], ["fire", "light"]]:
		await setup([Vector2.ZERO])
		element(enemies[0], pair[0])
		element(enemies[0], pair[1])
		enemies[0]._process_burning(0.5)
		check(enemies[0].current_hp == 9980 and enemies[0].has_status("light"), "holy tick is 2x and preserves light " + str(pair))
		enemies[0].take_damage(10)
		check(enemies[0].current_hp == 9967 and not enemies[0].has_status("light") and enemies[0].has_status("holy_flame"), "first holy direct hit gets 30 percent exposure without clearing holy burn")
		enemies[0].take_damage(10)
		check(enemies[0].current_hp == 9957, "holy cannot sustain global exposure on later direct hits")
	for pair in [["dark", "light"], ["light", "dark"]]:
		await setup([Vector2.ZERO])
		element(enemies[0], pair[0])
		element(enemies[0], pair[1])
		check(not enemies[0].has_status("light") and not enemies[0].has_status("dark"), "opposite light/dark cancel " + str(pair))
		check(not get_tree().get_nodes_in_group("element_reaction_cues").any(func(cue): return cue.kind == "cancel"), "cancellation removes markers without adding a cue")

	await setup([Vector2.ZERO])
	enemies[0].apply_light()
	var dealt := enemies[0].take_damage(35)
	var labels: Array[String] = []
	for child in host.get_children():
		if child is Label and str(child.name).begins_with("DamageNumber"): labels.append(child.text)
	check(dealt == 46 and enemies[0].current_hp == 9954, "light exposure keeps rounded final damage 46")
	check(labels.has("46") and not labels.any(func(label): return label.contains("x")), "damage label displays final number without a formula")

	await setup([Vector2.ZERO])
	equip(["scroll_water", "scroll_ice"])
	CombatEffectWorld.trigger_weapon_impact(host, weapon, event, Vector2.ZERO, Vector2.RIGHT, enemies[0])
	check(enemies[0].has_status("frozen"), "same impact water and ice freeze synchronously")
	await setup([Vector2.ZERO, Vector2.ZERO])
	# Keep the full body outside the initial field, inside the expanded field.
	enemies[1].position.x = IceFieldEffect.DEFAULT_RADIUS - body_bounds(enemies[1]).position.x + 4.0
	await frames()
	IceFieldEffect.spawn(host, Vector2.ZERO, weapon, event)
	var ice: IceFieldEffect
	for child in host.get_children():
		if child is IceFieldEffect: ice = child
	ice.set_process(false)
	var prior := enemies[0].current_hp
	check(enemies[1].current_hp == 10000, "outer ice target initially outside")
	ice.expand_from_wind(1.35)
	check(enemies[1].current_hp == 9975 and enemies[1].has_status("slowed"), "wind ice expansion affects new coverage")
	check(enemies[0].current_hp == prior, "wind ice does not double hit old coverage")
	ice.expand_from_wind(1.35)
	check(enemies[1].current_hp == 9975, "repeated wind cannot rehit previous ice victim")
	ice._radius = 180
	ice.expand_from_wind(1.35)
	check(ice._radius >= 180, "wind cannot shrink a large ice field")
	await setup([Vector2.ZERO, Vector2(160, 0)])
	IceFieldEffect.spawn(host, Vector2.ZERO, weapon, event)
	enemies[1].position = Vector2(35, 0)
	await frames()
	for child in host.get_children():
		if child is IceFieldEffect: child._process(0.13)
	check(enemies[1].has_status("slowed"), "entering a live ice field applies its first contact")

	await setup([Vector2.ZERO, Vector2(55, 0)])
	element(enemies[0], "water")
	element(enemies[1], "fire")
	CombatEffectWorld._apply_wind(host, enemies[0], weapon, event, Vector2.ZERO, Vector2.RIGHT, "")
	check(not enemies[1].has_status("burning") and not enemies[1].has_status("wet") and enemies[1].current_hp == 9850, "wind water propagation triggers steam")
	await setup([Vector2.ZERO, Vector2(55, 0)])
	weapon._attached_item_instances = [{"effect_ids": ["wind"], "effect_parameters": {"wet_propagation_limit": 0}}]
	element(enemies[0], "water")
	CombatEffectWorld._apply_wind(host, enemies[0], weapon, event, Vector2.ZERO, Vector2.RIGHT, "")
	check(not enemies[1].has_status("wet"), "zero wet propagation limit spreads to nobody")
	await setup([Vector2.ZERO, Vector2(55, 0)])
	weapon._attached_item_instances = [{"effect_ids": ["wind"], "effect_parameters": {"damage_multiplier": 0.4}}]
	CombatEffectWorld._apply_wind(host, enemies[0], weapon, event, Vector2.ZERO, Vector2.RIGHT, "")
	check(enemies[0].current_hp == 9960, "wind initial contact uses configured coefficient")
	for child in host.get_children():
		if child is WindBladeEffect:
			child.set_process(false)
			weapon._attached_item_instances[0].effect_parameters.damage_multiplier = 0.9
			child._process(0.1)
	check(enemies[1].current_hp == 9960, "wind path preserves the same launched coefficient after attachment changes")

	for ground in [false, true]:
		await setup([Vector2.ZERO])
		element(enemies[0], "water")
		if ground: LightningParticleEffect.spawn_ground_strike(host, Vector2.ZERO, weapon, event)
		else: LightningParticleEffect.spawn(host, Vector2.ZERO, enemies[0], weapon, event, Vector2.RIGHT)
		await frames()
		check(enemies[0].current_hp == (9880 if ground else 9890) and not enemies[0].has_status("wet"), "wet electric is same-target extra hit ground=" + str(ground))
	await setup([Vector2.ZERO])
	element(enemies[0], "fire")
	LightningParticleEffect.spawn(host, Vector2.ZERO, enemies[0], weapon, event, Vector2.RIGHT)
	await frames()
	# The chain schedules the detonation for a subsequent scheduler turn.
	# Two physics ticks do not guarantee that both idle callbacks have run.
	for attempt in 6:
		if enemies[0].current_hp <= 9765: break
		await get_tree().process_frame
	check(enemies[0].current_hp == 9765 and not enemies[0].has_status("burning"), "electric fire detonates for 55 plus 180")
	await setup([Vector2.ZERO, Vector2(50, 0), Vector2(80, 0)])
	element(enemies[0], "fire")
	enemies[0].current_hp = 1
	LightningParticleEffect.spawn_ground_strike(host, Vector2.ZERO, weapon, event)
	await frames()
	# The spark schedules a separate explosion; physics frames alone need not
	# include both scheduler turns. Wait for contact within a bounded window.
	for attempt in 6:
		if enemies[2].current_hp < 10000: break
		await get_tree().process_frame
	check(enemies[0].current_hp == 0 and enemies[2].current_hp == 9820, "lethal electric spark still detonates burning into nearby targets")
	check(enemies[1].current_hp == 9760, "spark body contact and nearby explosion each apply once")
	await setup([Vector2.ZERO, Vector2.ZERO])
	enemies[1].position.x = 30.0 - body_bounds(enemies[1]).position.x + 4.0
	await frames()
	var fire_context := PARAMS.build_weapon_context(weapon, "fire", {"original_damage": 100.0, "burn_duration": 3.0})
	var patch := FirePatch.spawn(host, Vector2.ZERO, fire_context)
	patch.set_physics_process(false)
	await frames()
	patch._apply_tick_damage()
	check(not enemies[1].has_status("burning"), "fire target starts beyond field")
	patch.expand_from_wind(1.35)
	await frames()
	patch._apply_tick_damage()
	check(enemies[1].has_status("burning"), "wind fire expansion affects newly covered target")
	patch.expand_from_wind(2.0)
	var expanded_radius := patch._radius
	patch._absorb_seed(Vector2.ZERO, fire_context, 1.0)
	check(patch._radius >= expanded_radius, "new fire seed does not shrink wind-expanded fire field")

	await setup([Vector2.ZERO, Vector2(30, 0), Vector2(60, 0), Vector2(90, 0), Vector2(120, 0)])
	equip(["scroll_lightning"])
	LightningParticleEffect.spawn(host, Vector2.ZERO, enemies[0], weapon, event, Vector2.RIGHT)
	await get_tree().create_timer(0.65).timeout
	var damaged := 0
	var correct_damage := true
	for enemy in enemies:
		if enemy.current_hp < 10000:
			damaged += 1
			correct_damage = correct_damage and enemy.current_hp == 9945
	check(damaged == 2 and correct_damage, "base chain still hits two targets for unchanged damage")

	await setup([Vector2.ZERO, Vector2(35, 0)])
	LightningParticleEffect.spawn(host, Vector2.ZERO, enemies[0], weapon, event, Vector2.RIGHT)
	await frames()
	GameGlobal.set_runtime_flag("battle_runtime_paused", true)
	var visual := enemies[0]._lightning_visual
	var remaining: float = visual.get("_remaining")
	var ui_state := {"called": false}
	EffectScheduler.schedule(0.02, func(): ui_state.called = true, self, true)
	await get_tree().create_timer(0.25).timeout
	check(enemies[1].current_hp == 10000, "paused chain does not hit second victim")
	check(is_equal_approx(remaining, visual.get("_remaining")), "paused stun cue retains lifetime")
	check(ui_state.called, "UI opt-in scheduler continues during battle pause")
	GameGlobal.set_runtime_flag("battle_runtime_paused", false)
	await get_tree().create_timer(0.25).timeout
	check(enemies[1].current_hp == 9945, "chain resumes exactly once")

	for order in [["light", "water", "ice"], ["water", "ice", "light"], ["ice", "light", "water"]]:
		await setup([Vector2.ZERO])
		for id in order: element(enemies[0], id)
		check(count_reflections() == 1, "reflection all contact orders " + str(order))
		element(enemies[0], "ice")
		check(count_reflections() == 1, "refreshing frozen state does not duplicate reflection")
	await setup([Vector2.ZERO])
	equip(["scroll_light_sword"])
	CombatEffectWorld.trigger_weapon_impact(host, weapon, event, Vector2.ZERO, Vector2.RIGHT, enemies[0])
	check(not enemies[0].has_status("light"), "sword does not apply light before landing")
	for child in host.get_children():
		if child is LightSwordEffect:
			child.set_process(false)
			child._process(0.73)
	check(enemies[0].has_status("light"), "sword landing leaves light for the next attack")

	var positions: Array = []
	for index in range(100): positions.append(Vector2(index % 10 * 3, index / 10 * 3))
	await setup(positions)
	IceFieldEffect.spawn(host, Vector2.ZERO, weapon, event)
	check(enemies.all(func(enemy): return enemy.has_status("slowed")), "dense ice query covers more than 64 enemies")
	var hp := enemies[0].current_hp
	for index in range(120): CUE.spawn(host, "cancel", Vector2(index * 10, 0))
	element(enemies[0], "water")
	check(enemies[0].has_status("frozen") and enemies[0].current_hp == hp, "visual saturation does not skip reaction logic")
	check(get_tree().get_nodes_in_group("element_reaction_cues").size() <= CUE.MAX_CUES, "reaction cue budget is bounded")
	host.queue_free()
	await frames()
	AudioManager.stop_combat_sfx()
	await get_tree().create_timer(0.25).timeout
	print("REACTION_TEST checks=", checks, " failures=", failures)
	get_tree().quit(1 if failures > 0 else 0)


func _test_ice_geometry_audit() -> void:
	await setup([])
	var ice := IceFieldEffect.new()
	host.add_child(ice)
	ice.set_process(false)
	ice._ground_shape = FOOTPRINT.shape(Vector2(50.0, 35.0))
	ice._query.shape = ice._ground_shape
	ice._query.transform = Transform2D(0.0, Vector2(300.0, 400.0))
	var circle := CircleShape2D.new()
	circle.radius = 1.0
	var shifted: StaticBody2D
	for index in 16:
		var body := StaticBody2D.new()
		body.collision_layer = 2
		body.collision_mask = 0
		body.position = ice._query.transform.origin + Vector2(index, 0.0)
		var shape_node := CollisionShape2D.new()
		shape_node.shape = circle
		body.add_child(shape_node)
		host.add_child(body)
		if index == 0:
			shifted = body
	await frames()
	var audit := IceFieldEffect.GEOMETRY_AUDIT
	audit.reset()
	audit.enabled = true
	var space := ice.get_world_2d().direct_space_state
	var first := ice._query_dense(space, 64)
	var repeat := ice._query_dense(space, 64)
	var audit_tick := Engine.get_physics_frames() - audit.tick_offset
	var row: Dictionary = audit.steps[audit_tick]
	check(first.size() == 16 and first == repeat and row.geometry_reuses == 16 and row.interior_mismatches == 0,
		"ice audit reuses unchanged geometry without changing query order")
	PhysicsServer2D.body_set_shape_transform(shifted.get_rid(), 0, Transform2D(0.0, Vector2(48.0, 33.0)))
	var moved := ice._query_dense(space, 64)
	check(moved.size() == 15 and row.interior_mismatches == 1 and row.membership_mismatches == 1,
		"ice audit reports stale same-step geometry and returns the live hits")
	while Engine.get_physics_frames() - audit.tick_offset == audit_tick:
		await get_tree().physics_frame
	var refreshed := ice._query_dense(space, 64)
	var refreshed_row: Dictionary = audit.steps[Engine.get_physics_frames() - audit.tick_offset]
	check(ice._target_set(refreshed) == ice._target_set(moved) and refreshed_row.geometry_reuses == 0 and refreshed_row.interior_mismatches == 0,
		"ice audit drops cached geometry on the next physics step")
	audit.enabled = false
	audit.reset()


func _test_ice_rounded_edge() -> void:
	await setup([])
	var ice := IceFieldEffect.new()
	host.add_child(ice)
	ice.set_process(false)
	var axes := Vector2(50.0, 35.0)
	ice._ground_shape = FOOTPRINT.shape(axes)
	ice._query.shape = ice._ground_shape
	ice._query.transform = Transform2D(0.0, Vector2(300.0, 400.0))
	var circle := CircleShape2D.new()
	circle.radius = 7.0
	var capsule := CapsuleShape2D.new()
	capsule.radius = 11.0
	capsule.height = 40.0
	var cases := [
		[circle, Vector2(54.0, 0.0), 0.0, IceFieldEffect.EdgeContact.HIT],
		[circle, Vector2(47.0, 33.0), 0.0, IceFieldEffect.EdgeContact.MISS],
		[circle, Vector2(0.0, 41.0), 0.0, IceFieldEffect.EdgeContact.UNKNOWN],
		[circle, Vector2(57.0, 0.0), 0.0, IceFieldEffect.EdgeContact.UNKNOWN],
		[capsule, Vector2(0.0, 49.0), 0.25, IceFieldEffect.EdgeContact.HIT],
		[capsule, Vector2(49.0, 34.0), PI / 4.0, IceFieldEffect.EdgeContact.MISS],
		[capsule, Vector2(48.0, 34.0), PI / 2.0, IceFieldEffect.EdgeContact.UNKNOWN],
	]
	var bodies: Array[StaticBody2D] = []
	for entry: Array in cases:
		bodies.append(_ice_test_body(ice._query.transform.origin + entry[1] - Vector2(3.0, -4.0), entry[0], entry[2]))
	for index in 16:
		_ice_test_body(ice._query.transform.origin + Vector2(index, 0.0), circle, 0.0)
	var multi := _ice_test_body(ice._query.transform.origin + Vector2(53.0, 16.0), circle, 0.0)
	var extra := CollisionShape2D.new()
	extra.shape = circle
	extra.position = Vector2(-11.0, -5.0)
	multi.add_child(extra)
	await frames()
	var space := ice.get_world_2d().direct_space_state
	var native := space.intersect_shape(ice._query, 64)
	var native_targets := ice._target_set(native)
	for index in cases.size():
		var body := bodies[index].get_rid()
		var server_shape := PhysicsServer2D.body_get_shape(body, 0)
		var kind := PhysicsServer2D.shape_get_type(server_shape)
		var body_pose: Transform2D = PhysicsServer2D.body_get_state(body, PhysicsServer2D.BODY_STATE_TRANSFORM)
		var pose := body_pose * PhysicsServer2D.body_get_shape_transform(body, 0)
		var center := (pose.origin - ice._query.transform.origin) / axes
		var decision := ice._classify_rounded_edge(kind, server_shape, pose, center, axes)
		var native_hit := native_targets.has([body, 0])
		check(decision == cases[index][3] and (decision == IceFieldEffect.EdgeContact.UNKNOWN or (decision == IceFieldEffect.EdgeContact.HIT) == native_hit),
			"rounded ice edge agrees with native or defers case " + str(index))
	var stretched := Transform2D(Vector2(2.0, 0.0), Vector2(0.0, 1.0), Vector2.ZERO)
	check(ice._classify_rounded_edge(PhysicsServer2D.SHAPE_CIRCLE, circle.get_rid(), stretched, Vector2.RIGHT, axes) == IceFieldEffect.EdgeContact.UNKNOWN,
		"rounded ice edge defers non-uniform transforms")
	var previous := IceFieldEffect.edge_fast_path
	IceFieldEffect.edge_fast_path = true
	check(ice._query_dense(space, 64) == native, "rounded ice edge preserves native order including multi-shape bodies")
	IceFieldEffect.edge_fast_path = previous


func _ice_test_body(position: Vector2, shape: Shape2D, angle: float) -> StaticBody2D:
	var body := StaticBody2D.new()
	body.collision_layer = 2
	body.collision_mask = 0
	body.position = position
	var child := CollisionShape2D.new()
	child.shape = shape
	child.position = Vector2(3.0, -4.0)
	child.rotation = angle
	body.add_child(child)
	host.add_child(body)
	return body


func _test_projected_frost_coverage() -> void:
	await setup([Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO])
	equip(["scroll_ice"])
	var bounds := body_bounds(enemies[0])
	var body_half_size := bounds.size * 0.5
	var body_offset := bounds.get_center()
	var positions := [Vector2(51.2 + body_half_size.x - 1.0, 0), Vector2(51.2 + body_half_size.x + 1.0, 0),
		Vector2(0, FOOTPRINT.axes(51.2).y + body_half_size.y - 1.0), Vector2(0, FOOTPRINT.axes(51.2).y + body_half_size.y + 1.0), Vector2(0, 60)]
	for index in positions.size(): enemies[index].position = positions[index] - body_offset
	await frames()
	IceFieldEffect.spawn(host, Vector2.ZERO, weapon, event)
	var field: IceFieldEffect
	for child in host.get_children():
		if child is IceFieldEffect: field = child
	field.set_process(false)
	check(is_equal_approx(field._radius, 64.0 * 0.8), "ice base radius is eighty percent of the previous radius")
	check(enemies[0].current_hp == 9975 and enemies[2].current_hp == 9975, "ice covers enemy bodies touching the horizontal and projected vertical edges")
	check(enemies[1].current_hp == 10000 and enemies[3].current_hp == 10000 and enemies[4].current_hp == 10000,
		"ice rejects bodies outside either ellipse axis and the removed circular area")
	field.expand_from_wind(1.35)
	check(enemies[1].current_hp == 9975 and enemies[3].current_hp == 9975, "wind expands both ellipse axes and reaches newly covered bodies")
	check(enemies[0].current_hp == 9975 and enemies[2].current_hp == 9975, "projected expansion does not repeat damage")
	var outside_expanded_edge := Vector2(0, FOOTPRINT.axes(51.2 * 1.5).y + body_half_size.y + 2.0)
	await setup([Vector2(75, 0) - body_offset, outside_expanded_edge - body_offset])
	equip(["scroll_ice"])
	weapon.runtime_stats.damage_area_size = 100.0
	IceFieldEffect.spawn(host, Vector2.ZERO, weapon, event)
	check(enemies[0].has_status("slowed") and not enemies[1].has_status("slowed"), "damage-area bonuses enlarge the projected footprint without restoring circular hits")
