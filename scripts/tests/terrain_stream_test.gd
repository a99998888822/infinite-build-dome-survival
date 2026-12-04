extends "res://scripts/tests/cavern_sunlight_test.gd"
## Original planner oracle plus lifecycle checks on the production backdrop.
func _run() -> void:
	if not output.is_empty(): DirAccess.make_dir_recursive_absolute(output)
	CampProgression.begin_transient_session()
	CombatSettings.combat_guide_seen = true
	game = load("res://scenes/core/game_root.tscn").instantiate() as GameRoot
	get_tree().root.add_child(game)
	get_tree().current_scene = game
	await frames(12)
	flow = game.get_main_flow_coordinator()
	flow.enter_battle_selection("character_void_hunter", ["weapon_void_blade"])
	await frames()
	flow.confirm_character_selection()
	await frames(16)
	battle = (game.get_node("SceneDirector") as GameSceneDirector).battle_root as BattleRoot
	player = battle.player
	ground = get_tree().get_first_node_in_group("battle_cavern") as CavernSunlightBackdrop
	battle.wave_manager.set_process(false)
	battle.wave_manager.clear_battle_entities()
	player.set_physics_process(false)
	await wait_for_stream()
	var seed_value := ground._obstacle_seed_value()
	# The camera view in world space, so the expected set is exactly the cluster field's
	# trees inside the picture.
	var world_view: Rect2 = player.get_viewport().get_canvas_transform().affine_inverse() * player.get_viewport().get_visible_rect()
	var screen_plan := ground._obstacles_in(world_view, seed_value)
	var on_screen := 0
	var correct_props := true
	for nodes: Array in ground.cells.values():
		for node: Node in nodes:
			if not node is Sprite2D: continue
			var entry: Dictionary = node.get_meta("scenery")
			if entry.kind != "prop": continue
			var sprite := node as Sprite2D
			correct_props = correct_props and sprite.scale == Vector2(2, 2)
			correct_props = correct_props and sprite.texture_filter == CanvasItem.TEXTURE_FILTER_NEAREST
			if not world_view.has_point(entry.point): continue
			on_screen += 1
			correct_props = correct_props and entry in screen_plan
	check(correct_props and on_screen == screen_plan.size(),
		"screen draws exactly the cluster field's obstacles at exact 2x")
	check(on_screen > 0, "screen carries cluster trees (" + str(on_screen) + ")")
	var correct_shadows := true
	var on_screen_shadows := 0
	for pair: Dictionary in ground._cast_shadows:
		var source: Sprite2D = pair.sprite
		var shadow: Sprite2D = pair.shadow
		var material := shadow.material as ShaderMaterial
		var texture_foot := source.texture.get_size() * 0.5 - source.offset
		if world_view.has_point(source.global_position):
			on_screen_shadows += 1
		correct_shadows = correct_shadows and shadow.is_visible_in_tree() and shadow.texture == source.texture
		correct_shadows = correct_shadows and shadow.to_global(texture_foot).is_equal_approx(source.global_position)
		correct_shadows = correct_shadows and material.get_shader_parameter("object_root") == source.global_position
		correct_shadows = correct_shadows and is_equal_approx(float(material.get_shader_parameter("opacity_multiplier")), 2.0)
		correct_shadows = correct_shadows and float(material.get_shader_parameter("min_opacity")) > 0.07
	check(correct_shadows and on_screen_shadows == on_screen, "all obstacle shadows stay anchored and keep 2x opacity in dark areas")
	var oracle_script := load("res://scripts/tests/fixtures/terrain_original_plan.gd") as GDScript
	var oracle := oracle_script.new() as CavernSunlightBackdrop
	oracle.config = ground.config
	oracle.battle_obstacle_catalog_path = ground.battle_obstacle_catalog_path
	oracle.surface_context = ground.surface_context
	oracle.sample_offset = ground.sample_offset
	# Obstacles come from their own per-wave seed, so the oracle must replay that too.
	oracle.obstacle_seed = ground.obstacle_seed
	var saved_seed := ground.population_seed
	var saved_clearance := ground.shelter_clearance
	for layout_seed in [1, 20102026, 998877]:
		ground.population_seed = layout_seed
		oracle.population_seed = layout_seed
		for clearance in [Rect2(), Rect2(-200,-100,1100,700)]:
			ground.shelter_clearance = clearance
			oracle.shelter_clearance = clearance
			for y in range(-3,4):
				for x in range(-3,4):
					var key := Vector2i(x,y)
					seed(112233)
					var expected_rng := randi()
					seed(112233)
					var result := ground._plan_cell(key)
					var unchanged_rng := randi() == expected_rng
					check(result == oracle.original_plan(key) and unchanged_rng,
						"original placements and gameplay RNG seed=%d cell=%s shelter=%s" % [layout_seed,key,clearance.has_area()])
	oracle.free()
	ground.population_seed = saved_seed
	ground.shelter_clearance = saved_clearance
	verify_receivers()
	# Start a far-away stream, then cancel before it has completed.
	ground.set_process(false)
	player.global_position = Vector2(9000,9000)
	player._sync_camera()
	player.camera_2d.force_update_scroll()
	ground._update_area()
	check(not ground._pending_cells.is_empty(), "large move leaves resumable work")
	check(BattleTerrainObstacle.active.size() > 0, "far cells stream their own obstacles")
	var far_solids := true
	for key: Vector2i in ground.cells:
		var expected := 0
		for entry: Dictionary in ground._solid_plan(key).entries:
			if entry.kind == "prop": expected += 1
		var actual := 0
		for node: Node in ground.cells[key]:
			for child in node.get_children():
				if child is BattleTerrainObstacle: actual += 1
		far_solids = far_solids and actual == expected
	check(far_solids, "far streamed cells match their planned obstacles")
	var old_keys := ground._cell_jobs.keys()
	player.global_position = Vector2.ZERO
	player._sync_camera()
	player.camera_2d.force_update_scroll()
	ground._update_area()
	var all_solids := true
	for key: Vector2i in ground._pending_cells:
		var expected := 0
		for entry: Dictionary in ground._solid_plan(key).entries:
			if ground._allows_solid(entry) and entry.kind=="prop": expected += 1
		var actual := 0
		for node: Node in ground.cells[key]:
			for child in node.get_children():
				if child is BattleTerrainObstacle and child.collision_layer == BattleTerrainObstacle.SCENERY_MASK: actual += 1
		all_solids = all_solids and actual==expected
	check(all_solids, "all pending cells have their solid collisions immediately")
	var shelter := Rect2(-800, -150, 1600, 500)
	var outside_points := {}
	for obstacle in BattleTerrainObstacle.active:
		if not shelter.has_point(obstacle.global_position):
			outside_points[obstacle.global_position] = true
	ground.reserve_shelter(shelter)
	var clear := true
	for nodes: Array in ground.cells.values():
		for node: Node in nodes:
			var entry: Dictionary = node.get_meta("scenery")
			if entry.kind in ["prop","rubble"]:
				clear = clear and not ground.shelter_clearance.has_point(entry.point)
	var remaining_points := {}
	for obstacle in BattleTerrainObstacle.active:
		remaining_points[obstacle.global_position] = true
	check(clear and remaining_points == outside_points and BattleTerrainObstacle.active.size() == outside_points.size(),
		"shelter reservation removes only the solids inside its bounds")
	ground.set_process(true)
	# Every wave rerolls the obstacle field, so a battle never keeps the same groves.
	var signature_before := solid_signature(ground)
	var seed_before := ground._obstacle_seed_value()
	battle.wave_manager.wave_started.emit("reroll_probe", 10)
	await wait_for_stream()
	check(ground._obstacle_seed_value() != seed_before, "a new wave reseeds the obstacle field")
	check(solid_signature(ground) != signature_before, "a new wave rebuilds different obstacles")
	await move_to(Vector2(-9000,-9000))
	var cancelled := true
	for key: Vector2i in old_keys: cancelled = cancelled and not ground.cells.has(key) and not ground._cell_jobs.has(key)
	check(cancelled, "moving away cancels unfinished cells without reviving them")
	verify_receivers()
	ground.reserve_shelter(saved_clearance)
	await move_to(Vector2.ZERO)
	var signature := ground.layout_signature()
	await move_to(Vector2(9000,9000))
	await move_to(Vector2.ZERO)
	check(signature==ground.layout_signature(), "revisiting restores completed geometry and batch order")
	check(ground._cell_jobs.is_empty() and ground._retiring_nodes.is_empty(), "job and retirement queues drain")
	verify_receivers()
	await capture("terrain_complete")
	flow.enter_start_page()
	await frames(15)
	check(BattleTerrainObstacle.active.is_empty(), "exit releases every streamed collider")
	AudioManager.stop_bgm()
	AudioManager.stop_combat_sfx()
	print("TERRAIN_STREAM_TEST_COMPLETE checks=", checks, " failures=", failures)
	get_tree().quit(0 if failures.is_empty() else 1)
