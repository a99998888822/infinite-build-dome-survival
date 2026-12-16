extends RefCounted

var failures := 0


func profile_crowd(game: GameRoot) -> void:
	seed(216)
	var battle := (game.get_node("SceneDirector") as GameSceneDirector).battle_root as BattleRoot
	var manager := battle.wave_manager
	# BattleRoot's process drives the loadout. The wave and actors keep processing.
	battle.set_process(false)
	var started := Time.get_ticks_msec()
	while manager.get_living_enemy_count() < 100 and Time.get_ticks_msec() - started < 30000:
		await game.get_tree().process_frame
	if manager.get_living_enemy_count() != 100:
		push_error("Crowd profile could not reach 100 live enemies.")
		game.get_tree().quit(1)
		return
	FrameProfiler.reset()
	var physics_start := Engine.get_physics_frames()
	var previous := Time.get_ticks_usec()
	started = previous
	var frame_times: Array[float] = []
	while previous - started < 5_000_000:
		await game.get_tree().process_frame
		var now := Time.get_ticks_usec()
		frame_times.append(float(now - previous) / 1000.0)
		previous = now
	frame_times.sort()
	var seconds := float(previous - started) / 1_000_000.0
	var report := {
		"mode": manager.crowd_mode,
		"occlusion_grid": not OS.get_cmdline_user_args().has("--occlusion-original"),
		"enemies": manager.get_living_enemy_count(),
		"frames": frame_times.size(),
		"fps": frame_times.size() / seconds,
		"p95_ms": frame_times[ceili(frame_times.size() * 0.95) - 1],
		"physics_steps_per_second": (Engine.get_physics_frames() - physics_start) / seconds,
		"phase_totals": FrameProfiler.summary(),
	}
	print("PROGRAM_CROWD " + JSON.stringify(report))
	game.get_tree().quit(0)


func run_stress(game: GameRoot) -> void:
	var battle := (game.get_node("SceneDirector") as GameSceneDirector).battle_root as BattleRoot
	var player := battle.player
	var bow := battle.loadout.get_weapon_instance(ProgramBow.ID) as ProgramBow
	check(player.current_hp == 1000 and player.get_stat("max_hp") == 1000, "stress health is 1000")
	check(player.get_stat("projectile_count") == 3 and player.get_stat("ranged_damage") == 10, "stress player attack stats")
	check(bow.get_attachment_slot_count() == 6 and bow.preview_damage() == 22, "stress bow slots and base damage")
	var volleys: Array[int] = []
	battle.loadout.weapon_fired.connect(func(_id: String, count: int): volleys.append(count))
	var peak := 0
	for _frame in 900:
		await game.get_tree().physics_frame
		peak = maxi(peak, battle.wave_manager.get_living_enemy_count())
		if peak >= 100 and not volleys.is_empty():
			break
	check(peak == 100, "stress wave reaches 100 living enemies, got %d" % peak)
	var fast_grubs := 0
	for enemy in EnemyRegistry.get_registered_enemies():
		if enemy is EnemyController and enemy.is_alive() and enemy.use_cached_crowd_chase:
			fast_grubs += 1
			check(enemy.use_crowd_separation == (battle.wave_manager.crowd_mode == 2), "crowd mode matches the requested path")
			if enemy.use_crowd_separation:
				check(not enemy.get_collision_mask_value(EnemyController.ENEMY_BODY_LAYER), "fast grub uses grid separation")
	if battle.wave_manager.crowd_mode > 0:
		check(fast_grubs > 0, "stress wave uses the fast chase on grubs")
	check(battle.wave_manager.spawn_enemy("enemy_mutated_grub") == null, "full wave refuses another spawn")
	check(not volleys.is_empty() and volleys.count(3) == volleys.size(), "stress volleys fire three arrows")
	print("PROGRAM_STRESS peak=%d volleys=%d failures=%d" % [peak, volleys.size(), failures])
	game.get_tree().quit(1 if failures > 0 else 0)


func run_playtest(game: GameRoot) -> void:
	var battle := (game.get_node("SceneDirector") as GameSceneDirector).battle_root as BattleRoot
	var manager := battle.wave_manager
	var loadout := battle.loadout
	var bow := loadout.get_weapon_instance(ProgramBow.ID) as ProgramBow
	var dagger := loadout.get_weapon_instance(ProgramDagger.ID) as ProgramDagger
	check(bow != null and dagger != null and loadout.get_weapon_instances().size() == 2,
		"playtest starts with both weapons")
	if bow != null:
		check(not battle.program_bow_attributes.is_empty(), "playtest rolls the bow")
		verify_equipped_bow(bow, battle.program_bow_attributes)
	if dagger != null:
		for field in ProgramDagger.RANGES:
			var bounds: Array = ProgramDagger.RANGES[field]
			var value := int(dagger.attributes.get(field, -1))
			check(value >= int(bounds[0]) and value <= int(bounds[1]), "rolled dagger " + field)
		check(dagger.get_load_cost() == int(dagger.attributes.load)
			and dagger.get_attachment_slot_count() == int(dagger.attributes.slots),
			"dagger uses its rolled load and slots")
	check(manager.stress_enemy_limit == 36, "playtest caps total living enemies at 36")
	check(battle.player.current_hp == 180 and battle.player.get_stat("armor") == 200
		and battle.player.get_stat("hp_regen") == 2, "playtest starts with the survival stats")
	check(bow.get_stat("projectile_count") == 1 and bow.get_attachment_slot_count() >= 2, "playtest supports a single-arrow program")
	var peak := 0
	for _frame in 720:
		await game.get_tree().physics_frame
		peak = maxi(peak, manager.get_living_enemy_count())
		if peak == 36:
			break
	check(peak == 36, "production spawns reach the playtest cap, got %d" % peak)
	check(manager.spawn_enemy("enemy_mutated_grub") == null, "spawn admission rejects the 37th enemy")
	var ordinary := 0
	var bare_crit := roundi(bow.preview_damage() * bow.get_stat("crit_damage") / 100.0)
	for node in EnemyRegistry.get_registered_enemies():
		var enemy := node as EnemyController
		if enemy == null or not enemy.is_alive() or enemy.enemy_data.get("enemy_type") != "normal":
			continue
		ordinary += 1
		check(enemy.get_stat("max_hp") > bare_crit, "an unmodified critical arrow cannot one-shot a full-health ordinary enemy")
	check(ordinary > 0, "ordinary enemies are present")
	var flow := game.get_main_flow_coordinator()
	check(flow.request_quick_enchantment(), "playtest can open the workbench during combat")
	var cards := {}
	for item in battle.player.item_inventory.get_available_items():
		cards[item.base_item_id] = item
	var recipe := [ProgramPlan.SPLIT, ProgramPlan.ICE, ProgramPlan.LIGHTNING]
	for id in recipe.slice(0, bow.get_attachment_slot_count()):
		if cards.has(id):
			check(bool(flow.submit_enchantment_operation("attach", bow.weapon_id, cards[id].item_instance_id).success), "playtest can attach %s" % id)
		else:
			check(false, "playtest has card %s" % id)
	check(bow.plan.child != null and bow.plan.fanout == (9 if bow.get_attachment_slot_count() >= 3 else 5), "playtest supports the complete split suffix")
	flow.close_quick_enchantment()
	flow.enter_start_page()
	for _frame in 4:
		await game.get_tree().process_frame
	print("PROGRAM_PLAYTEST peak=%d ordinary=%d failures=%d" % [peak, ordinary, failures])
	game.get_tree().quit(1 if failures > 0 else 0)


func run(game: GameRoot) -> void:
	var battle := (game.get_node("SceneDirector") as GameSceneDirector).battle_root as BattleRoot
	var loadout := battle.loadout
	var manager := battle.wave_manager
	var bow := loadout.get_weapon_instance(ProgramBow.ID) as ProgramBow
	check(bow != null, "program bow equipped")
	if bow != null:
		verify_equipped_bow(bow, battle.program_bow_attributes)
	check(game.get_main_flow_coordinator().can_open_quick_enchantment(), "production workbench is reachable")
	check(manager.running and battle.hud != null and battle.player != null, "production wave and HUD started")
	var elapsed := 0.0
	while EnemyRegistry.get_registered_enemies().is_empty() and elapsed < 6.0:
		await game.get_tree().physics_frame
		elapsed += 1.0 / Engine.physics_ticks_per_second
	check(not EnemyRegistry.get_registered_enemies().is_empty(), "production wave spawns enemies")
	check(not BattleTerrainObstacle.active.is_empty(), "production obstacles exist")
	await capture(game, "battle")
	battle.set_process(false)
	manager.set_process(false)
	for arrow in game.get_tree().get_nodes_in_group("program_projectiles"):
		arrow.queue_free()
	for node in EnemyRegistry.get_registered_enemies():
		node.queue_free()
	await game.get_tree().process_frame
	if bow != null:
		loadout.active_casting.state_for(bow).remaining = 0.0
		check(not loadout.program_casting.try_fire(loadout, bow), "no target means no shot")
	var enemy := manager.spawn_enemy("enemy_mutated_grub", battle.player.global_position + Vector2(120, 0))
	if enemy == null or bow == null:
		check(false, "deterministic target and bow")
	elif battle.program_bow_attributes.is_empty():
		await verify_hits(game, loadout, bow, enemy)
		await verify_spells(game, battle, bow, enemy)
	else:
		verify_random_shot(game, loadout, bow, enemy)
		check(game.get_main_flow_coordinator().request_quick_enchantment(), "open workbench for the rolled bow")
		await capture(game, "workbench")
		game.get_main_flow_coordinator().close_quick_enchantment()
	verify_compiler_and_rolls()
	game.get_main_flow_coordinator().enter_start_page()
	for _frame in 4:
		await game.get_tree().process_frame
	print("PROGRAM_BATTLE failures=%d" % failures)
	game.get_tree().quit(1 if failures > 0 else 0)


func verify_equipped_bow(bow: ProgramBow, rolled: Dictionary) -> void:
	var expected := ProgramBow.STANDARD if rolled.is_empty() else rolled
	check(bow.attributes == expected, "equipped instance keeps its generated attributes")
	check(bow.get_attachment_slot_count() == int(expected.slots), "equipped slots match the generated total")
	check(bow.get_load_cost() == int(expected.load), "equipped load matches the bow")
	check(is_equal_approx(bow.get_base_attack_range(), float(expected.distance)), "attack distance uses the generated value")
	check(is_equal_approx(bow.get_projectile_speed(), float(expected.speed)), "projectile speed uses the generated value")
	check(is_equal_approx(bow.get_spread_angle(), float(expected.spread)), "spread uses the generated value")
	check(bow.active_cooldown_ms == int(expected.cooldown), "base cooldown uses the generated value")
	check(bow.get_weapon_stat("ranged_damage") == float(expected.damage), "base damage uses the generated value")
	check(bow.get_weapon_stat("crit_chance") == float(expected.critical), "critical chance uses the generated value")
	check(bow.prefixes == ProgramBow.derive_prefixes(rolled) if not rolled.is_empty() else bow.get_attachment_slot_count() == 3, "prefixes and standard slots match the selected mode")


func verify_random_shot(game: GameRoot, loadout: WeaponLoadout, bow: ProgramBow, enemy: EnemyController) -> void:
	enemy.set_physics_process(false)
	var state := loadout.active_casting.state_for(bow)
	state.remaining = 0.0
	loadout.program_casting.tick(loadout, 0.0)
	var arrows := game.get_tree().get_nodes_in_group("program_projectiles")
	check(arrows.size() == 1, "automatic casting spawns one rolled arrow, got %d" % arrows.size())
	if arrows.size() == 1:
		var arrow := arrows[0] as ProjectileInstance
		check(is_equal_approx(arrow.speed, bow.get_projectile_speed()), "rolled arrow uses the configured flight speed")
		check(is_equal_approx(arrow.remaining_distance, bow.get_attack_range()), "rolled arrow uses the configured flight distance")
	check(is_equal_approx(float(state.remaining), bow.get_active_cooldown_seconds()), "rolled cooldown is set on firing")


func verify_hits(game: GameRoot, loadout: WeaponLoadout, bow: ProgramBow, enemy: EnemyController) -> void:
	enemy.set_physics_process(false)
	enemy.current_hp = 1000
	enemy.modifier_stack.set_base_stat("damage_taken_percent", 100.0)
	bow.runtime_stats["crit_chance"] = 0
	bow.weapon_data["spread_angle"] = 0
	var impact: Array[int] = []
	var sources: Array[String] = []
	enemy.damage_received.connect(func(source: String, damage: int):
		sources.append(source)
		impact.append(damage))
	var state := loadout.active_casting.state_for(bow)
	check(loadout.program_casting.try_fire(loadout, bow), "empty program fires")
	await wait_for_arrow(game)
	check(impact == [12], "empty program deals 12: %s" % str(impact))
	check(sources == [ProgramBow.ID], "base hit retains the source weapon")


func verify_spells(game: GameRoot, battle: BattleRoot, bow: ProgramBow, first: EnemyController) -> void:
	var loadout := battle.loadout
	for item in bow.get_attached_item_instances():
		loadout.detach_item_from_weapon(bow.weapon_id, item.item_instance_id)
	var cards := {}
	for card in loadout.owner_player.item_inventory.get_available_items():
		cards[card.base_item_id] = card
	var second := battle.wave_manager.spawn_enemy("enemy_mutated_grub", first.global_position + Vector2(45, 0))
	check(second != null, "second spell target exists")
	if second == null:
		return
	second.set_physics_process(false)
	second.current_hp = 1000
	second.modifier_stack.set_base_stat("damage_taken_percent", 100.0)
	await verify_random_targets(game, battle, first, second)
	var first_hp := first.current_hp
	var second_hp := second.current_hp
	var volley: Dictionary = cards[ProgramPlan.VOLLEY]
	check(loadout.attach_item_to_weapon(bow.weapon_id, volley.item_instance_id), "equip volley")
	bow.weapon_data["spread_angle"] = 12
	var arrow := fire_arrow(game, loadout, bow)
	if arrow == null:
		return
	check(arrow.speed == 900.0, "volley modifies actual flight speed")
	var aim := bow.get_attack_origin().direction_to(bow.get_auto_target_position(first))
	check(absf(rad_to_deg(aim.angle_to(arrow.direction))) <= (12.0 - bow.plan.spread_reduction) * 0.5 + 0.01,
		"volley modifies actual spread around the aim direction")
	arrow.cancel()
	await wait_for_arrow(game)
	loadout.detach_item_from_weapon(bow.weapon_id, volley.item_instance_id)
	var lightning: Dictionary = cards[ProgramPlan.LIGHTNING]
	check(loadout.attach_item_to_weapon(bow.weapon_id, lightning.item_instance_id), "equip chain lightning")
	bow.weapon_data["spread_angle"] = 0
	arrow = fire_arrow(game, loadout, bow)
	if arrow == null:
		return
	var lightning_damage := arrow.damage_event.get_elemental_damage(float(lightning.rolled_parameters.chain_damage))
	check(arrow._wood_arrow_visual.element == "electric" and arrow.damage_event.tags.has("electric"),
		"first lightning card sets the arrow palette and element tag")
	arrow._on_body_entered(first)
	check(first_hp - first.current_hp == 12 + lightning_damage and second_hp - second.current_hp == lightning_damage,
		"chain lightning immediately hits both targets")
	await wait_for_arrow(game)
	loadout.detach_item_from_weapon(bow.weapon_id, lightning.item_instance_id)
	var split: Dictionary = cards[ProgramPlan.SPLIT]
	var ice: Dictionary = cards[ProgramPlan.ICE]
	for card in [split, ice, lightning]:
		check(loadout.attach_item_to_weapon(bow.weapon_id, card.item_instance_id), "equip split suffix")
	arrow = fire_arrow(game, loadout, bow)
	if arrow == null:
		return
	check(arrow._wood_arrow_visual.element == "ice" and arrow.damage_event.tags.has("ice"),
		"first ice card in a split suffix sets the parent palette")
	await capture_element_arrow(game, arrow, "ice-arrow")
	check(bow.move_attachment_instance(lightning.item_instance_id, 1), "move lightning ahead of ice")
	check(bow.plan.main_element == "electric" and arrow._wood_arrow_visual.element == "ice",
		"reordering updates the next cast and keeps the in-flight arrow color")
	first_hp = first.current_hp
	second_hp = second.current_hp
	var parent_direction := arrow.direction
	var parent_radius := arrow._hit_shape.radius
	check(bow.plan.hit_steps.is_empty() and bow.plan.child.hit_steps.size() == 2 and bow.plan.fanout == 9,
		"ice and lightning are both in the compiled suffix")
	battle.player.global_position = first.global_position - Vector2(120, 0)
	arrow.global_position = first.global_position
	arrow._on_body_entered(first)
	check(first_hp - first.current_hp == 12 and second_hp == second.current_hp, "parent triggers neither suffix spell")
	await game.get_tree().process_frame
	var children := game.get_tree().get_nodes_in_group("program_projectiles")
	check(children.size() == 2, "split creates two deferred arrows")
	if children.size() != 2:
		return
	var child := children[0] as ProjectileInstance
	check(child._wood_arrow_visual.element == "ice", "split child inherits the parent cast palette")
	check(child.damage_event.damage == 6 and is_equal_approx(child._hit_shape.radius, parent_radius * 0.5),
		"split halves child damage and collision shape")
	check(child.remaining_distance <= bow.get_attack_range() * 0.5
		and is_equal_approx(absf(rad_to_deg(parent_direction.angle_to(child.direction))), 18.0),
		"split uses half range and a fixed launch angle")
	check(child.hit_targets.has(first.get_instance_id()), "child ignores the parent hit target")
	(children[1] as ProjectileInstance).cancel()
	first_hp = first.current_hp
	second_hp = second.current_hp
	var chain := child.damage_event.get_elemental_damage(float(lightning.rolled_parameters.chain_damage))
	var frost_multiplier := float(ice.rolled_parameters.frost_damage)
	check(frost_multiplier >= 0.6 and frost_multiplier <= 0.8, "ice rolls its frost damage")
	var frost := child.damage_event.get_elemental_damage(frost_multiplier)
	child._on_body_entered(second)
	check(second_hp - second.current_hp == 6 + chain and first_hp - first.current_hp == chain,
		"child runs the immediate lightning suffix")
	for _frame in 30:
		await game.get_tree().physics_frame
		if first_hp - first.current_hp >= chain + frost:
			break
	check(first_hp - first.current_hp == chain + frost, "ice spike flies to the other target and settles frost damage")
	arrow = fire_arrow(game, loadout, bow)
	if arrow != null:
		check(arrow._wood_arrow_visual.element == "electric", "next cast uses the new first element")
		await capture_element_arrow(game, arrow, "electric-arrow")
		arrow.cancel()


func capture_element_arrow(game: GameRoot, arrow: ProjectileInstance, name: String) -> void:
	var args := OS.get_cmdline_user_args()
	if DisplayServer.get_name() == "headless" or not args.has("--background-capture"):
		return
	var visual := arrow._wood_arrow_visual
	if visual._atlas == null:
		check(false, "element arrow uses a remapped atlas")
		return
	check(visual._atlas != preload("res://assets/effects/approved_weapons/arrow.png"),
		"element palette replaces the source texture")
	arrow.set_physics_process(false)
	var original := arrow.global_position
	arrow.global_position -= Vector2(0, 100)
	visual.advance(0.1)
	visual.sample_trail(arrow.global_position - Vector2(42, 0), arrow.global_position)
	check(visual._trail.size() == 3, "element arrow samples a bounded three-particle trail")
	await capture(game, name)
	arrow.global_position = original
	visual._trail.clear()
	arrow.set_physics_process(true)


func verify_random_targets(game: GameRoot, battle: BattleRoot, source: EnemyController, near: EnemyController) -> void:
	var far := battle.wave_manager.spawn_enemy("enemy_mutated_grub", source.global_position + Vector2(85, 0))
	check(far != null, "farther random candidate exists")
	if far == null:
		return
	far.set_physics_process(false)
	var random := RandomNumberGenerator.new()
	random.seed = 21
	var seen := {}
	for _roll in 32:
		var target := ProgramPlan._random_target(source, random)
		if target != null:
			seen[target.get_instance_id()] = true
	check(seen.size() == 2 and seen.has(near.get_instance_id()) and seen.has(far.get_instance_id()),
		"seeded random targeting selects both the nearer and farther candidate")
	far.queue_free()
	await game.get_tree().process_frame


func fire_arrow(game: GameRoot, loadout: WeaponLoadout, bow: ProgramBow) -> ProjectileInstance:
	loadout.active_casting.state_for(bow).remaining = 0.0
	var fired := loadout.program_casting.try_fire(loadout, bow)
	check(fired, "program fires with an eligible target")
	var arrows := game.get_tree().get_nodes_in_group("program_projectiles")
	return arrows.back() as ProjectileInstance if fired and not arrows.is_empty() else null


func wait_for_arrow(game: GameRoot) -> void:
	for _frame in 60:
		await game.get_tree().physics_frame
		if game.get_tree().get_node_count_in_group("program_projectiles") == 0:
			break


func capture(game: GameRoot, name: String) -> void:
	var args := OS.get_cmdline_user_args()
	if DisplayServer.get_name() == "headless" or not args.has("--background-capture"):
		return
	for arg in args:
		if arg.begins_with("--capture-dir="):
			await game.get_tree().process_frame
			await RenderingServer.frame_post_draw
			var path := arg.trim_prefix("--capture-dir=").path_join(name + ".png")
			check(game.get_tree().root.get_texture().get_image().save_png(path) == OK, "saved " + name)
			return


func verify_compiler_and_rolls() -> void:
	var cards: Array[Dictionary] = []
	for _index in 12:
		cards.append({"base_item_id": ProgramPlan.ICE})
	check(not ProgramPlan.compile(cards, 3, ProgramBow.CAPABILITIES).issue.is_empty(), "slot overflow rejected")
	check(not ProgramPlan.compile(cards, 12, ProgramBow.CAPABILITIES).issue.is_empty(), "fanout 13 rejected")
	var no_capabilities: Array[String] = []
	check(not ProgramPlan.compile([cards[0]], 3, no_capabilities).issue.is_empty(), "missing capability rejected")
	var split_first: Array[Dictionary] = [
		{"base_item_id": ProgramPlan.SPLIT}, {"base_item_id": ProgramPlan.ICE},
		{"base_item_id": ProgramPlan.VOLLEY},
	]
	var plan := ProgramPlan.compile(split_first, 3, ProgramBow.CAPABILITIES)
	check(plan.speed_bonus == 0 and plan.child.speed_bonus == 100.0, "volley in the suffix modifies only children")
	check(plan.fanout == 5 and plan.projectile_slots == 5, "descendant ice flights count against both budgets")
	split_first.append({"base_item_id": ProgramPlan.SPLIT})
	split_first.append({"base_item_id": ProgramPlan.LIGHTNING})
	check(not ProgramPlan.compile(split_first, 6, ProgramBow.CAPABILITIES).issue.is_empty(),
		"nested split exceeding fanout is rejected")
	var random := RandomNumberGenerator.new()
	random.seed = 21
	var rolled := ProgramBow.roll(random)
	random.seed = 21
	check(rolled == ProgramBow.roll(random), "seeded roll reproduces all attributes")
	var extreme := ProgramBow.STANDARD.duplicate()
	for field in ProgramBow.RANGES:
		extreme[field] = ProgramBow.RANGES[field][0]
	check(ProgramBow.derive_prefixes(extreme).size() == 8, "all eight matching prefixes are retained")


func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		push_error("PROGRAM_BATTLE: " + label)
