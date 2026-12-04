extends "res://scripts/tests/pixel_combat_effect_test.gd"

const DIAGNOSTICS = preload("res://scripts/battle/combat_diagnostics.gd")
const BUILD := {
	"weapon_void_blade": ["scroll_split", "scroll_pierce", "scroll_water", "scroll_lightning"],
	"weapon_plasma_cannon": ["scroll_multishot", "scroll_split", "scroll_electric_spark", "scroll_water"],
	"weapon_rentier_purse": ["scroll_multishot", "scroll_split", "scroll_explosion", "scroll_ice"],
	"weapon_copper_lamp": ["scroll_split", "scroll_water", "scroll_lightning", "scroll_fire"],
}

var player: PlayerController
var loadout: WeaponLoadout
var cast_count: Dictionary = {}
var running := false
var ticks := 0
var physics_started := 0


func _physics_process(delta: float) -> void:
	if running:
		ticks += 1
		loadout.tick(delta)


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var graphical := DisplayServer.get_name() != "headless"
	if not MobileProfile.is_mobile() or (graphical and not "--background-capture" in args):
		push_error("Use --mobile-ui; graphical runs require the private desktop helper")
		get_tree().quit(2)
		return
	if graphical:
		get_window().unfocusable = true
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
		get_window().size = Vector2i(2400, 1080)
	Engine.max_fps = 0
	var enchanted := not "--plain" in args
	var stationary := "--stationary" in args
	var count := 72
	var random_seed := 741
	for arg in args:
		if arg.begins_with("--enemies="): count = int(arg.trim_prefix("--enemies="))
		if arg.begins_with("--seed="): random_seed = int(arg.trim_prefix("--seed="))
	CampProgression.begin_transient_session()
	var building_count := 0
	var upgrade_count := 0
	for record in CampProgression.get_building_records():
		var id := str(record.id)
		if CampProgression.is_building_release_locked(id): continue
		CampProgression.state.building_levels[id] = CampProgression.get_building_max_level(id)
		building_count += 1
		for option in record.get("upgrade_options", []):
			CampProgression.state.upgrade_levels[str(option.id)] = int(option.max_level)
			upgrade_count += 1
	seed(random_seed)
	var positions: Array = []
	for index in count:
		@warning_ignore("integer_division")
		positions.append(Vector2(79 + index % 9 * 34, (index / 9 - 3.5) * 27))
	await setup(positions)
	host.add_to_group("combat_render_world")
	player = preload("res://scenes/player/player_root.tscn").instantiate() as PlayerController
	player.auto_initialize_on_ready = false
	host.add_child(player)
	check(player.initialize_from_character("character_void_hunter", CampProgression.get_outgame_modifiers()), "initialize max camp player")
	player.start_weapon_ids.clear()
	player.item_inventory.clear()
	player._invincibility_timer = 100000.0
	if graphical:
		for camera in player.find_children("*", "Camera2D", true, false):
			camera.enabled = false
		var camera := Camera2D.new()
		host.add_child(camera)
		camera.make_current()
	check(int(player.get_stat("load_capacity")) == 110, "max camp load capacity")
	for index in 4:
		check(player.add_relic("relic_expanded_backpack_strap"), "add backpack relic")
	for index in 3:
		check(player.add_relic("relic_void_storage_casket"), "add casket relic")
	loadout = WeaponLoadout.new()
	host.add_child(loadout)
	loadout.initialize(player)
	loadout.set_active_combat_enabled(true)
	var configuration: Dictionary = {}
	for id in BUILD:
		var data := DataRegistry.get_record("weapons", id)
		var slots := int(data.attachment_slots) + 1
		check(loadout.try_buy_weapon(id, {"base_load_cost": int(data.load_cost) + 5, "attachment_slots": slots}), "buy two-slot variant " + id)
		for level in range(2, 6):
			check(loadout.upgrade_weapon(id), "upgrade " + id + " to " + str(level))
		var instance := loadout.get_weapon_instance(id)
		if instance == null: continue
		check(instance.get_attachment_slot_count() == 4, "four sockets " + id)
		if enchanted:
			for item_id in BUILD[id]:
				var item := player.item_inventory.add_item_from_base(item_id, "mobile_chain_stress")
				check(loadout.attach_item_to_weapon(id, str(item.item_instance_id)), "attach " + id + " " + item_id)
		check(instance.get_attached_item_instances().size() == (4 if enchanted else 0), "socket contents " + id)
		configuration[id] = {"load": instance.get_load_cost(), "projectiles": instance.get_stat("projectile_count")}
	check(loadout.weapon_instances.size() == 4, "four active weapons")
	check(loadout.get_load_capacity() == 180 and loadout.get_total_load_cost() == (176 if enchanted else 109), "exact shared load")
	if failures > 0:
		get_tree().quit(1)
		return
	for enemy in enemies:
		enemy.current_hp = 100000000
		enemy.set_target_player(player)
		enemy.set_physics_process(not stationary)
	GameGlobal.set_runtime_flag("main_flow_state", MainFlowCoordinator.STATE_WAVE_COMBAT)
	loadout.weapon_fired.connect(func(id: String, _bodies: int): cast_count[id] = int(cast_count.get(id, 0)) + 1)
	get_tree().physics_frame.connect(func(): physics_started = Time.get_ticks_usec())
	await frames()
	running = true
	while ticks < 120: await get_tree().process_frame
	cast_count.clear()
	DIAGNOSTICS.enabled = "--diagnostics" in args
	DIAGNOSTICS.reset()
	var physics: Array[float] = []
	var wall: Array[float] = []
	var peak_projectiles := 0
	var peak_effects := 0
	var peak_reaction_cues := 0
	var peak_draws := 0
	var last_tick := ticks
	var previous_frame := Time.get_ticks_usec()
	while physics.size() < 600:
		await get_tree().process_frame
		var now := Time.get_ticks_usec()
		wall.append((now - previous_frame) / 1000.0)
		previous_frame = now
		if ticks == last_tick: continue
		last_tick = ticks
		physics.append((now - physics_started) / 1000.0)
		var bodies := 0
		for runtime in get_tree().get_nodes_in_group("weapon_runtime_effects"):
			if runtime is ProjectileInstance or runtime is CoinProjectile: bodies += 1
		peak_projectiles = maxi(peak_projectiles, bodies)
		peak_effects = maxi(peak_effects, host.get_child_count() - count - (3 if graphical else 2))
		peak_reaction_cues = maxi(peak_reaction_cues, get_tree().get_node_count_in_group("element_reaction_cues"))
		peak_draws = maxi(peak_draws, int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)))
	running = false
	var damaged := 0
	for enemy in enemies:
		if enemy.current_hp < 100000000: damaged += 1
	check(damaged > 0 and cast_count.size() == BUILD.size(), "four weapons fired, enemies took damage")
	print("MOBILE_CHAIN_STRESS ", JSON.stringify({
		"enchanted": enchanted, "stationary": stationary, "seed": random_seed, "graphical": graphical,
		"physics_hz": Engine.physics_ticks_per_second, "buildings": building_count, "upgrades": upgrade_count,
		"camp_attack_speed": player.get_stat("attack_speed"), "player_projectile_stat": player.get_stat("projectile_count"),
		"camp_area": player.get_stat("area_size"), "camp_damage_area": player.get_stat("damage_area_size"),
		"load": loadout.get_total_load_cost(), "capacity": loadout.get_load_capacity(), "weapons": configuration,
		"enemies": count, "enemies_damaged": damaged, "casts": cast_count,
		"physics_to_process_ms": _timings(physics), "frame_interval_ms": _timings(wall), "final_visual_tier": PerformanceBudget.tier(),
		"peak_projectiles": peak_projectiles, "peak_direct_live_nodes": peak_effects,
		"peak_reaction_cues": peak_reaction_cues, "peak_draws": peak_draws,
		"adapter": RenderingServer.get_video_adapter_name(), "viewport": str(get_viewport_rect().size),
		"diagnostics_enabled": DIAGNOSTICS.enabled, "diagnostics": DIAGNOSTICS.snapshot(), "failures": failures,
	}))
	DIAGNOSTICS.enabled = false
	host.queue_free()
	await frames()
	AudioManager.stop_combat_sfx()
	AudioManager.stop_bgm()
	for voice in AudioManager.get_children():
		if voice is AudioStreamPlayer:
			voice.stop()
			voice.stream = null
	await get_tree().create_timer(0.5).timeout
	CampProgression.end_transient_session()
	get_tree().quit(0 if failures == 0 else 1)


func _timings(values: Array[float]) -> Dictionary:
	values.sort()
	var over_budget := 0
	for value in values:
		if value > 1000.0 / 30.0: over_budget += 1
	return {
		"samples": values.size(), "mean": snappedf(float(values.reduce(func(sum, value): return sum + value, 0.0)) / values.size(), 0.001),
		"p95": snappedf(values[ceili(values.size() * 0.95) - 1], 0.001),
		"p99": snappedf(values[ceili(values.size() * 0.99) - 1], 0.001),
		"max": snappedf(values.back(), 0.001), "over_33ms": over_budget,
	}
