extends "res://scripts/tests/pixel_combat_effect_test.gd"

class PhysicsBoundary extends Node:
	var sample: Callable

	func _physics_process(_delta: float) -> void:
		sample.call()

const DIAGNOSTICS = preload("res://scripts/battle/combat_diagnostics.gd")
const HIT_AUDIT = preload("res://scripts/battle/enchantment_hit_audit.gd")
const RENDER_WARMUP = preload("res://scripts/effects/weapon_render_warmup.gd")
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
var _spawn_active := false
var _spawn_render := false
var _spawn_frames: Array[Dictionary] = []
var _spawn_frame_started := 0
var _spawn_physics_started := 0
var _spawn_physics_steps := 0
var _spawn_physics_usec := 0
var _spawn_process_started := 0
var _spawn_render_started := 0
var _spawn_nodes_entered := 0
var _spawn_canvas_entered := 0
var _spawn_canvas_first_draw := 0
var _spawn_totals := Vector4i.ZERO
var _frame_gap_profile := false
var _physics_tail_profile := false
var _slow_frame_trace := false
var _slow_frame_rows: Array[Dictionary] = []
var _slow_watch_ticks := PackedInt32Array()
var _slow_physics_signals: Array[int] = []
var _slow_process_usec := 0
var _slow_process_count := 0
var _slow_pre_draw_usec := 0
var _draw_intervals: Array[float] = []
var _last_draw_usec := 0
var _first_draw_tick := 0
var _last_draw_tick := 0
var _gap_previous_capture_end := 0
var _gap_process_frames := 0
var _gap_skipped_frames := 0
var _physics_profile := false
var _loadout_profile := false
var _lamp_test_resource := ""
var _chain_profile := false
var _chain_breakdown := false
var _step_chain_detail: Dictionary = {}
var _step_samples: Array[Dictionary] = []
var _frame_steps: Array[Dictionary] = []
var _step_start := 0
var _step_first_callback := 0
var _step_last_callback := 0
var _step_deferred := 0
var _step_tail_timer := 0
var _step_start_diagnostics := Vector3i.ZERO
var _step_end_diagnostics := Vector3i.ZERO
var _previous_step_diagnostics := Vector3i.ZERO
var _tail_casts: Dictionary = {}
var _step_loadout_usec := 0
var _step_loadout_started := 0
var _step_loadout_trace: Dictionary = {}
var _step_loadout_slow_phases: Dictionary = {}

## --probe: sample the live render tree every N frames. Pure measurement; it
## never changes gameplay, so a run with and without it stays comparable.
const PROBE_EVERY := 6
## Extra world units added around the camera rectangle when judging off-screen.
const PROBE_MARGIN := 64.0
var probe := false
var probe_ring := false
## --hide=<csv>: rendering-only ablation. Sets `visible = false` on the named
## layer every few frames (effects respawn constantly); gameplay keeps running.
var hidden_layers: Array[String] = []
var _hide_frame := -1
var _probe_frames := 0
var _probe_camera: Camera2D
var _probe_items: Array[CanvasItem] = []
var _probe_last_pos := {}
var _probe_totals := {"samples": 0, "items": 0, "visible": 0, "offscreen": 0, "processing": 0, "moving": 0, "draws": 0.0, "draws_max": 0.0, "scan_ms": 0.0, "view": [0.0, 0.0]}
## Visible item count per script for the last sample: where the per-frame cost sits.
var _probe_histogram := {}
## Visible item count per ownership subtree (spell / reaction / fire / enemy / other).
var _probe_owners := {}
## --spike: per-tick cost plus the per-tick delta of every diagnostics bucket, so
## the worst 1% of ticks can be compared against the average tick. Cumulative
## totals cannot tell you what a stutter frame is made of; this can.
var spike := false
const SPIKE_KEYS := [
	"damage_calls", "weapon_impacts", "radius_queries", "shape_queries",
	"proc_admitted", "proc_rejected", "scheduled_callbacks",
	"usec.weapon_impacts", "usec.scheduler", "usec.lamp_damage", "usec.directed_nearest",
	"usec.shape_queries", "usec.radius_queries", "usec.lamp_visual_sync",
	"usec.grid_shape_queries", "usec.ellipse_queries",
	"usec.take_damage", "usec.damage_number", "usec.hit_visual",
	"usec.chain_audio", "usec.chain_parent", "usec.chain_sequence", "usec.chain_loop",
	"nodes", "projectiles", "cues",
]
var _tick_samples: Array = []
var _tick_previous := {}


func _physics_process(delta: float) -> void:
	if running:
		ticks += 1
		if not _lamp_test_resource.is_empty() and ticks == 228:
			print("LAMP_TEST_IO_WINDOW ", Time.get_ticks_usec())
		if _physics_profile and _loadout_profile:
			_step_loadout_trace = {}
			_step_loadout_slow_phases = {}
			loadout.active_casting.loadout_trace = _step_loadout_trace
			loadout.active_casting.loadout_slow_phases = _step_loadout_slow_phases
		var loadout_started := Time.get_ticks_usec() if _physics_profile else 0
		loadout.tick(delta)
		if loadout_started > 0:
			_step_loadout_usec = Time.get_ticks_usec() - loadout_started
			if _loadout_profile:
				_step_loadout_started = loadout_started
				loadout.active_casting.loadout_trace = null


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var graphical := DisplayServer.get_name() != "headless"
	if "--validate-dense-ice" in args:
		IceFieldEffect.first_scan = IceFieldEffect.FirstScan.VERIFY
	elif "--dense-ice" in args:
		IceFieldEffect.first_scan = IceFieldEffect.FirstScan.DENSE
	else:
		IceFieldEffect.first_scan = IceFieldEffect.FirstScan.NATIVE
	_chain_breakdown = "--chain-breakdown" in args
	_chain_profile = "--chain-profile" in args or _chain_breakdown
	_frame_gap_profile = "--frame-gap-profile" in args
	_physics_tail_profile = "--physics-tail-profile" in args
	_loadout_profile = "--loadout-profile" in args
	var profile_steps := "--physics-profile" in args or _chain_profile or _frame_gap_profile or _loadout_profile or _physics_tail_profile
	var profile_spawns := "--spawn-profile" in args or profile_steps
	var skip_render := graphical and profile_spawns and "--spawn-skip-render" in args
	var record_draw_samples := "--draw-frame-samples" in args
	var measure_draw := graphical and not skip_render and ("--measure-draw" in args or "--slow-frame-trace" in args or record_draw_samples)
	_slow_frame_trace = measure_draw and "--slow-frame-trace" in args
	if not MobileProfile.is_mobile() or (graphical and not "--background-capture" in args):
		push_error("Use --mobile-ui; graphical runs require the private desktop helper")
		get_tree().quit(2)
		return
	if graphical:
		get_window().unfocusable = true
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
		get_window().size = Vector2i(2400, 1080)
	if not _frame_gap_profile:
		Engine.max_fps = 0
	var enchanted := not "--plain" in args
	var stationary := "--stationary" in args
	var count := 72
	var random_seed := 741
	var lamp_delay_ticks := 0
	for arg in args:
		if arg.begins_with("--enemies="): count = int(arg.trim_prefix("--enemies="))
		if arg.begins_with("--seed="): random_seed = int(arg.trim_prefix("--seed="))
		if (_slow_frame_trace or _physics_tail_profile) and arg.begins_with("--slow-frame-watch="):
			for token in arg.trim_prefix("--slow-frame-watch=").split(",", false):
				if token.is_valid_int() and int(token) > 0:
					_slow_watch_ticks.append(int(token))
		if arg.begins_with("--lamp-delay-ticks="):
			lamp_delay_ticks = clampi(int(arg.trim_prefix("--lamp-delay-ticks=")), 0, 119)
		if arg.begins_with("--lamp-test-resource="):
			_lamp_test_resource = arg.trim_prefix("--lamp-test-resource=").simplify_path()
	var warm_test_file := "--warm-lamp-test-file" in args
	if not _lamp_test_resource.is_empty() and (not _lamp_test_resource.begins_with("res://.godot/perf_cold_io/") or not _lamp_test_resource.get_extension() in ["res", "wav"]):
		push_error("Lamp I/O test requires a local .godot/perf_cold_io .res or .wav fixture")
		get_tree().quit(2)
		return
	probe = "--probe" in args
	probe_ring = "--ring" in args
	for arg in args:
		if arg.begins_with("--hide="):
			hidden_layers.clear()
			for layer in arg.trim_prefix("--hide=").split(","):
				hidden_layers.append(str(layer).strip_edges())
	if "--label-numbers" in args:
		# A/B hook: keep the one-Label-per-number path the layer replaced.
		GameGlobal.set_runtime_flag(EnemyController.BATCHED_NUMBERS_FLAG, false)
	elif "--batched-numbers" in args:
		GameGlobal.set_runtime_flag(EnemyController.BATCHED_NUMBERS_FLAG, true)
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
		if probe_ring:
			# The production spawn annulus (WaveManager SPAWN_MIN/MAX_DISTANCE),
			# so the probe measures the real battlefield spread instead of a grid
			# crammed under the camera.
			var angle := TAU * float(index) / float(maxi(1, count))
			positions.append(Vector2.RIGHT.rotated(angle) * (400.0 + float(index % 5) * 25.0))
			continue
		@warning_ignore("integer_division")
		positions.append(Vector2(79 + index % 9 * 34, (index / 9 - 3.5) * 27))
	await setup(positions)
	host.add_to_group("combat_render_world")
	var actor_sort_root := "--actor-sort-root" in args
	if actor_sort_root:
		host.add_to_group("combat_actor_sort_root")
	var warm_plasma := "--warm-plasma" in args
	if warm_plasma:
		var sample := Node2D.new()
		host.add_child(sample)
		RENDER_WARMUP.prepare(sample, "plasma")
		if graphical:
			await RenderingServer.frame_post_draw
		sample.free()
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
		_probe_camera = camera
	else:
		_probe_camera = player.camera_2d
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
	var warm_loop_sfx := "--warm-loop-sfx" in args
	if warm_loop_sfx:
		AudioManager.prepare_weapon_loop_sfx()
	var lamp_casts: Array[Dictionary] = []
	loadout.weapon_fired.connect(func(id: String, _bodies: int):
		cast_count[id] = int(cast_count.get(id, 0)) + 1
		if _physics_tail_profile:
			var cast_ticks: Array = _tail_casts.get_or_add(id, [])
			cast_ticks.append(ticks)
		if _loadout_profile and id == "weapon_copper_lamp":
			lamp_casts.append({"tick": ticks, "signal_usec": Time.get_ticks_usec()}))
	get_tree().physics_frame.connect(_on_stress_physics_frame)
	await frames()
	if lamp_delay_ticks > 0:
		var lamp := loadout.get_weapon_instance("weapon_copper_lamp")
		var cooldown := loadout.active_casting.state_for(lamp)
		cooldown.remaining = float(lamp_delay_ticks) / Engine.physics_ticks_per_second
	var audit_enchantment_hits := "--audit-enchantment-hits" in args
	if audit_enchantment_hits: HIT_AUDIT.start()
	running = true
	while ticks < 120: await get_tree().process_frame
	if not _lamp_test_resource.is_empty():
		if warm_test_file:
			var test_files := [_lamp_test_resource]
			if _lamp_test_resource.ends_with(".wav"):
				test_files.append(_lamp_test_resource + ".import")
				test_files.append(_lamp_test_resource.get_basename() + ".res")
			for test_file: String in test_files:
				if FileAccess.get_file_as_bytes(test_file).is_empty():
					push_error("Failed to warm the lamp test file: " + test_file)
					get_tree().quit(2)
					return
		loadout.get_weapon_instance("weapon_copper_lamp").weapon_data["spray_loop_sfx"] = _lamp_test_resource
	cast_count.clear()
	var audit_ice := "--audit-ice-queries" in args
	var verify_dense_ice := IceFieldEffect.first_scan == IceFieldEffect.FirstScan.VERIFY
	preload("res://scripts/battle/combat_target_query.gd").audit_ice_queries = audit_ice
	DIAGNOSTICS.wet_refresh_audit_enabled = "--audit-wet-refresh" in args
	DIAGNOSTICS.enabled = "--diagnostics" in args or "--spike" in args or profile_spawns or audit_ice or verify_dense_ice or DIAGNOSTICS.wet_refresh_audit_enabled
	DIAGNOSTICS.damage_aggregate_timing_enabled = not (_chain_breakdown and "--omit-damage-aggregate-timers" in args)
	DIAGNOSTICS.reset()
	DIAGNOSTICS.plasma_contact_profile_enabled = "--plasma-contact-profile" in args
	DIAGNOSTICS.plasma_contact_tick_offset = Engine.get_physics_frames() - ticks
	IceFieldEffect.GEOMETRY_AUDIT.reset()
	IceFieldEffect.GEOMETRY_AUDIT.enabled = "--audit-ice-geometry" in args
	IceFieldEffect.GEOMETRY_AUDIT.tick_offset = Engine.get_physics_frames() - ticks
	if audit_enchantment_hits: HIT_AUDIT.clear_counts()
	var trace_clock := _frame_gap_profile or _physics_tail_profile or _slow_frame_trace
	var gap_start_anchor := _frame_clock_anchor() if trace_clock else []
	if profile_spawns:
		_start_spawn_profile(graphical and not skip_render)
		if profile_steps:
			_start_physics_profile()
		if skip_render:
			RenderingServer.render_loop_enabled = false
	spike = "--spike" in args
	_tick_samples.clear()
	_tick_previous = _tick_snapshot()
	var physics: Array[float] = []
	var wall: Array[float] = []
	var peak_projectiles := 0
	var peak_effects := 0
	var peak_reaction_cues := 0
	var peak_draws := 0
	var sample_start_tick := ticks
	var last_tick := ticks
	var previous_frame := Time.get_ticks_usec()
	if measure_draw:
		if _slow_frame_trace:
			RenderingServer.frame_pre_draw.connect(_sample_slow_pre_draw)
		RenderingServer.frame_post_draw.connect(_sample_draw_interval)
	while (ticks - sample_start_tick if profile_spawns or measure_draw else physics.size()) < 600:
		await get_tree().process_frame
		var now := Time.get_ticks_usec()
		if _slow_frame_trace:
			_slow_process_usec = now
			_slow_process_count += 1
		if _spawn_active:
			if _frame_gap_profile:
				_gap_process_frames += 1
			_spawn_process_started = now
			if _physics_profile:
				_finish_profiled_step(now, true)
			if _spawn_physics_started > 0:
				_spawn_physics_usec = now - _spawn_physics_started
			if not _spawn_render:
				_record_spawn_frame(now)
		wall.append((now - previous_frame) / 1000.0)
		previous_frame = now
		if probe:
			_sample_probe()
		if not hidden_layers.is_empty():
			_apply_render_ablation()
		if ticks == last_tick: continue
		last_tick = ticks
		physics.append((now - physics_started) / 1000.0)
		if spike:
			_record_tick(physics.back())
		var bodies := 0
		for runtime in get_tree().get_nodes_in_group("weapon_runtime_effects"):
			if runtime is ProjectileInstance or runtime is CoinProjectile: bodies += 1
		peak_projectiles = maxi(peak_projectiles, bodies)
		peak_effects = maxi(peak_effects, host.get_child_count() - count - (3 if graphical else 2))
		peak_reaction_cues = maxi(peak_reaction_cues, get_tree().get_node_count_in_group("element_reaction_cues"))
		peak_draws = maxi(peak_draws, int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)))
	if measure_draw:
		await RenderingServer.frame_post_draw
		RenderingServer.frame_post_draw.disconnect(_sample_draw_interval)
		if _slow_frame_trace:
			RenderingServer.frame_pre_draw.disconnect(_sample_slow_pre_draw)
			check(_slow_frame_rows.size() == _draw_intervals.size(), "slow frame trace recorded every draw interval")
			check(_slow_frame_rows.all(_slow_frame_balances), "slow frame trace boundaries fit their draw interval")
		check(not _draw_intervals.is_empty(), "draw interval count is nonzero")
		if record_draw_samples:
			print("DRAW_FRAME_SAMPLES_MS ", JSON.stringify(_draw_intervals))
	running = false
	if profile_spawns:
		if _spawn_render and not measure_draw:
			await RenderingServer.frame_post_draw
		_stop_spawn_profile()
		if skip_render:
			RenderingServer.render_loop_enabled = true
		if profile_steps:
			check(_step_samples.size() == ticks - sample_start_tick and _step_samples.all(func(row): return row.callbacks_ms != null), "physics profile bracketed every simulated step")
		if _chain_profile:
			check(_step_samples.all(_chain_detail_balances), "chain profile totals do not double-count nested scopes")
		if _chain_breakdown:
			check(_step_samples.all(_chain_breakdown_balances), "chain breakdown stays inside its owning effect")
			if enchanted:
				for key in ["ice.contact_data", "water.contact_refresh", "water.damage_dispatch", "water.damage_finish", "water.damage_health", "water.damage_number"]:
					check(_step_samples.any(func(row): return row.chain.phase.has(key)), "chain breakdown recorded " + key)
		check(not _spawn_frames.is_empty() and _spawn_totals.z > 0, "spawn profile recorded timed spawns")
		if _spawn_render:
			check(_spawn_frames.any(func(row): return row.render_ms != null and int(row.canvas_first_draw) > 0), "spawn profile recorded render and first draw")
	if _frame_gap_profile:
		var complete := _spawn_frames.filter(func(row): return row.has("frame_gap"))
		check(complete.size() > 1 and complete.any(func(row): return int(row.physics_steps) > 0), "frame gap profile captured complete frames with physics")
		check(complete.all(_frame_gap_balances), "frame gap boundaries account for wall time without overlap")
	if _loadout_profile:
		check(not _step_samples.is_empty() and _step_samples.all(_loadout_trace_balances), "loadout top-level phases fit inside their tick")
	if _physics_tail_profile:
		check(not _step_samples.is_empty() and _step_samples.all(_physics_tail_balances), "tail markers split every physical step without overlap")
	var gap_end_anchor := _frame_clock_anchor() if trace_clock else []
	var damaged := 0
	if verify_dense_ice:
		check(int(DIAGNOSTICS.counters.get(&"ice_dense_interior", 0)) > 0 and int(DIAGNOSTICS.counters.get(&"ice_dense_mismatches", 0)) == 0, "dense ice preserves native membership and order")
	if IceFieldEffect.GEOMETRY_AUDIT.enabled:
		check(IceFieldEffect.GEOMETRY_AUDIT.steps.values().any(func(row): return row.geometry_reuses > 0), "ice geometry audit exercises reuse")
	var record_state := "--enemy-fingerprint" in args
	var enemy_fingerprint: Array = []
	for enemy in enemies:
		if enemy.current_hp < 100000000: damaged += 1
		if record_state:
			var statuses: Array[String] = []
			for status in ["wet", "frozen", "slowed", "burning", "stunned", "holy_flame", "dark_flame"]:
				if enemy.has_status(status): statuses.append(status)
			enemy_fingerprint.append([enemy.current_hp, statuses, enemy._wet_remaining, enemy._persistent_wet_remaining,
				enemy._wet_slow_multiplier, enemy.status_visual_revision])
	check(damaged > 0 and cast_count.size() == BUILD.size(), "four weapons fired, enemies took damage")
	print("MOBILE_CHAIN_STRESS ", JSON.stringify({
		"enchanted": enchanted, "stationary": stationary, "seed": random_seed, "graphical": graphical,
		"physics_hz": Engine.physics_ticks_per_second, "buildings": building_count, "upgrades": upgrade_count,
		"physics_step_cap": Engine.max_physics_steps_per_frame,
		"ice_first_scan": IceFieldEffect.FirstScan.keys()[IceFieldEffect.first_scan],
		"ice_edge_fast_path": IceFieldEffect.edge_fast_path,
		"ground_query_fast_path": LightningParticleEffect.ground_query_fast_path,
		"visual_region_cache": preload("res://scripts/effects/thunder_fire_visual_budget.gd").cache_point_regions,
		"dedupe_ice_cast_hits": IceFieldEffect.deduplicate_cast_hits,
		"skip_empty_plasma_impacts": ProjectileInstance.skip_empty_plasma_impacts,
		"reuse_sweep_geometry": AttackFootprint.reuse_sweep_geometry,
		"merge_ground_hit_bursts": LightningParticleEffect.merge_ground_hit_bursts,
		"plasma_contact_steps": DIAGNOSTICS.plasma_contact_steps,
		"ice_geometry_steps": IceFieldEffect.GEOMETRY_AUDIT.steps,
		"camp_attack_speed": player.get_stat("attack_speed"), "player_projectile_stat": player.get_stat("projectile_count"),
		"camp_area": player.get_stat("area_size"), "camp_damage_area": player.get_stat("damage_area_size"),
		"load": loadout.get_total_load_cost(), "capacity": loadout.get_load_capacity(), "weapons": configuration,
		"enemies": count, "enemies_damaged": damaged, "casts": cast_count,
		"enemy_fingerprint": enemy_fingerprint,
		"physics_to_process_ms": _timings(physics), "frame_interval_ms": _timings(wall), "final_visual_tier": PerformanceBudget.tier(),
		"wall_total_ms": snappedf(float(wall.reduce(func(sum, value): return sum + value, 0.0)), 0.1),
		"ticks_measured": physics.size(), "fixed_delta": Engine.get_process_frames() > 0 and Engine.max_fps == 0,
		"sim_ticks_elapsed": ticks - sample_start_tick,
		"peak_projectiles": peak_projectiles, "peak_direct_live_nodes": peak_effects,
		"peak_reaction_cues": peak_reaction_cues, "peak_draws": peak_draws,
		"adapter": RenderingServer.get_video_adapter_name(), "viewport": str(get_viewport_rect().size),
		"diagnostics_enabled": DIAGNOSTICS.enabled, "diagnostics": DIAGNOSTICS.snapshot(), "failures": failures,
		"damage_aggregate_timing": DIAGNOSTICS.damage_aggregate_timing_enabled,
		"wet_refresh_audit": DIAGNOSTICS.wet_refresh_audit_enabled,
		"skip_unchanged_wet_writes": EnemyController.skip_unchanged_wet_writes,
		"probe": _probe_summary(),
		"spike": _spike_profile(),
		"spawn_profile": _spawn_profile_summary(skip_render),
		"physics_profile": _physics_profile_summary(),
		"warm_loop_sfx": warm_loop_sfx,
		"lamp_delay_ticks": lamp_delay_ticks, "lamp_casts": lamp_casts,
		"lamp_test_resource": _lamp_test_resource, "warm_lamp_test_file": warm_test_file,
		"actor_sort_root": actor_sort_root, "warm_plasma": warm_plasma,
		"frame_gap_profile": _frame_gap_summary(gap_start_anchor, gap_end_anchor),
		"physics_tail_profile": _physics_tail_summary(gap_start_anchor, gap_end_anchor),
		"slow_frame_trace": _slow_frame_summary(gap_start_anchor, gap_end_anchor),
		"draw_intervals": _draw_interval_summary(),
		"combat_queue": EffectScheduler.combat_queue_stats(),
		"enchantment_hit_audit": HIT_AUDIT.snapshot() if audit_enchantment_hits else {},
	}))
	HIT_AUDIT.enabled = false
	DIAGNOSTICS.enabled = false
	DIAGNOSTICS.wet_refresh_audit_enabled = false
	DIAGNOSTICS.damage_aggregate_timing_enabled = true
	DIAGNOSTICS.plasma_contact_profile_enabled = false
	IceFieldEffect.GEOMETRY_AUDIT.enabled = false
	preload("res://scripts/battle/combat_target_query.gd").audit_ice_queries = false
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


func _on_stress_physics_frame() -> void:
	physics_started = Time.get_ticks_usec()
	if _slow_frame_trace:
		_slow_physics_signals.append(physics_started)
	if _spawn_active:
		if _physics_profile:
			_finish_profiled_step(physics_started, false)
			if _physics_tail_profile and not _step_samples.is_empty() and _step_samples.back().last_in_frame:
				var between := _physics_diagnostics() - _previous_step_diagnostics
				var impact_detail := DIAGNOSTICS.take_impact_detail()
				if between.z > 0:
					_step_samples.back()["between_frames_impacts"] = between.z
					_step_samples.back()["between_frames_impact_ms"] = between.x / 1000.0
					_step_samples.back()["between_frames_impact_detail"] = impact_detail
			_step_start = physics_started
		if _spawn_physics_steps == 0:
			_spawn_physics_started = physics_started
		_spawn_physics_steps += 1


func _start_spawn_profile(sample_render: bool) -> void:
	DIAGNOSTICS.spawn_profile_enabled = true
	_spawn_active = true
	_spawn_render = sample_render
	_spawn_frame_started = Time.get_ticks_usec()
	get_tree().node_added.connect(_on_spawn_node_entered)
	if _spawn_render:
		RenderingServer.frame_pre_draw.connect(_on_spawn_pre_draw)
		RenderingServer.frame_post_draw.connect(_on_spawn_post_draw)


func _stop_spawn_profile() -> void:
	_spawn_active = false
	_physics_profile = false
	DIAGNOSTICS.physics_profile_enabled = false
	DIAGNOSTICS.impact_breakdown_enabled = false
	DIAGNOSTICS.spawn_profile_enabled = false
	get_tree().node_added.disconnect(_on_spawn_node_entered)
	if _spawn_render:
		RenderingServer.frame_pre_draw.disconnect(_on_spawn_pre_draw)
		RenderingServer.frame_post_draw.disconnect(_on_spawn_post_draw)


func _start_physics_profile() -> void:
	_physics_profile = true
	DIAGNOSTICS.physics_profile_enabled = true
	DIAGNOSTICS.impact_breakdown_enabled = _chain_breakdown
	_add_physics_boundary(-100000, _on_first_physics_callback)
	_add_physics_boundary(100000, _on_last_physics_callback)


func _add_physics_boundary(priority: int, sample: Callable) -> void:
	var boundary := PhysicsBoundary.new()
	boundary.process_physics_priority = priority
	boundary.sample = sample
	add_child(boundary)


func _on_first_physics_callback() -> void:
	if _step_start > 0:
		_step_first_callback = Time.get_ticks_usec()
		_step_start_diagnostics = _physics_diagnostics()
		if _chain_profile:
			DIAGNOSTICS.start_impact_detail()


func _on_last_physics_callback() -> void:
	if _step_start > 0:
		_step_last_callback = Time.get_ticks_usec()
		if _physics_tail_profile:
			_sample_step_deferred.call_deferred()
			get_tree().create_timer(0.0, true, true).timeout.connect(_sample_step_tail_timer)
		_step_end_diagnostics = _physics_diagnostics()
		if _chain_profile:
			_step_chain_detail = DIAGNOSTICS.take_impact_detail()
		if _physics_tail_profile:
			DIAGNOSTICS.start_impact_detail()


func _sample_step_deferred() -> void:
	_step_deferred = Time.get_ticks_usec()


func _sample_step_tail_timer() -> void:
	_step_tail_timer = Time.get_ticks_usec()


func _physics_diagnostics() -> Vector3i:
	return Vector3i(
		int(DIAGNOSTICS.elapsed_usec.get(&"root_weapon_impacts", 0)),
		int(DIAGNOSTICS.elapsed_usec.get(&"lamp_damage", 0)),
		int(DIAGNOSTICS.counters.get(&"weapon_impacts", 0)),
	)


func _finish_profiled_step(now: int, last_in_frame: bool) -> void:
	if _step_start == 0:
		return
	var bracketed := _step_first_callback >= _step_start and _step_last_callback >= _step_first_callback
	var step_diagnostics := _step_end_diagnostics - _step_start_diagnostics
	var row := {
		"tick": ticks, "last_in_frame": last_in_frame, "window_ms": (now - _step_start) / 1000.0,
		"before_callbacks_ms": (_step_first_callback - _step_start) / 1000.0 if bracketed else null,
		"callbacks_ms": (_step_last_callback - _step_first_callback) / 1000.0 if bracketed else null,
		"after_callbacks_ms": (now - _step_last_callback) / 1000.0 if bracketed else null,
		"loadout_ms": _step_loadout_usec / 1000.0, "impact_root_ms": step_diagnostics.x / 1000.0,
		"lamp_damage_ms": step_diagnostics.y / 1000.0, "impacts": step_diagnostics.z,
	}
	if _physics_tail_profile:
		row["tail_usec"] = [_step_last_callback, _step_deferred, _step_tail_timer, now]
		var tail_detail := DIAGNOSTICS.take_impact_detail()
		if not tail_detail.weapon.is_empty():
			row["tail_impact_detail"] = tail_detail
		_previous_step_diagnostics = _physics_diagnostics()
		if last_in_frame:
			DIAGNOSTICS.start_impact_detail()
	if _loadout_profile:
		row["loadout_trace_usec"] = _step_loadout_trace
		row["loadout_started_usec"] = _step_loadout_started
		if not _step_loadout_slow_phases.is_empty():
			row["loadout_slow_phases"] = _step_loadout_slow_phases
	if _chain_profile:
		row["chain"] = _step_chain_detail
		row["chain_usec"] = step_diagnostics.x
	_step_samples.append(row)
	_frame_steps.append(row)
	_step_start = 0
	_step_first_callback = 0
	_step_last_callback = 0
	_step_deferred = 0
	_step_tail_timer = 0
	_step_loadout_usec = 0
	_step_loadout_started = 0
	_step_loadout_trace = {}
	_step_loadout_slow_phases = {}


func _loadout_trace_balances(row: Dictionary) -> bool:
	var trace: Dictionary = row.loadout_trace_usec
	var total := int(trace.get("states", 0)) + int(trace.get("auto_attack", 0)) + int(trace.get("mobility", 0))
	var wall_usec := roundi(float(row.loadout_ms) * 1000.0)
	if not trace.has("auto_attack") or total > wall_usec:
		return false
	var started := int(row.loadout_started_usec)
	for key in row.get("loadout_slow_phases", {}):
		var phase: Array = row.loadout_slow_phases[key]
		if int(phase[0]) < started or int(phase[0]) + int(phase[1]) > started + wall_usec or int(phase[1]) > int(trace[key]):
			return false
	return true


func _physics_tail_balances(row: Dictionary) -> bool:
	var marks: Array = row.tail_usec
	return int(marks[0]) > 0 and marks[0] <= marks[1] and marks[1] <= marks[2] and marks[2] <= marks[3]


func _physics_tail_summary(start_anchor: Array, end_anchor: Array) -> Dictionary:
	if not _physics_tail_profile:
		return {"enabled": false}
	var ordered := _step_samples.duplicate()
	ordered.sort_custom(func(left, right): return float(left.after_callbacks_ms) > float(right.after_callbacks_ms))
	var segments := {"callback_to_deferred_ms": [], "deferred_to_timer_ms": [], "timer_to_next_signal_ms": []}
	var columns := segments.keys()
	for row in ordered:
		var marks: Array = row.tail_usec
		for index in columns.size():
			segments[columns[index]].append((int(marks[index + 1]) - int(marks[index])) / 1000.0)
	for column in columns:
		var values: Array[float] = []
		values.assign(segments[column])
		segments[column] = _timings(values)
	var between_frames := _step_samples.filter(func(row): return row.has("between_frames_impacts"))
	between_frames.sort_custom(func(left, right): return float(left.between_frames_impact_ms) > float(right.between_frames_impact_ms))
	return {"enabled": true, "clock_anchors_usec": [start_anchor, end_anchor], "segments": segments,
		"tail_usec_columns": ["last_callback", "deferred_marker", "physics_timer", "next_signal"],
		"worst_tails": ordered.slice(0, 16), "worst_between_frames": between_frames.slice(0, 16), "cast_ticks": _tail_casts,
		"watched_steps": _step_samples.filter(func(row): return _slow_watch_ticks.has(int(row.tick)))}


func _chain_detail_balances(row: Dictionary) -> bool:
	for group in ["weapon", "effect", "phase"]:
		var total := 0
		for sample in row.chain[group].values():
			total += int(sample[0])
		if total > int(row.chain_usec) or (group == "weapon" and total != int(row.chain_usec)):
			return false
	return true


func _chain_breakdown_balances(row: Dictionary) -> bool:
	for effect_id in ["water", "ice"]:
		var total := 0
		for phase in row.chain.phase:
			if str(phase).begins_with(effect_id + "."):
				total += int(row.chain.phase[phase][0])
		if total > int(row.chain.effect.get(effect_id, [0])[0]):
			return false
	return true


func _on_spawn_node_entered(node: Node) -> void:
	if not host.is_ancestor_of(node):
		return
	_spawn_nodes_entered += 1
	if node is CanvasItem:
		_spawn_canvas_entered += 1
		if _spawn_render:
			var draw_signal := Signal(node, &"draw")
			if not draw_signal.is_connected(_on_spawn_first_draw):
				draw_signal.connect(_on_spawn_first_draw, CONNECT_ONE_SHOT)


func _on_spawn_first_draw() -> void:
	if _spawn_active:
		_spawn_canvas_first_draw += 1


func _on_spawn_pre_draw() -> void:
	_spawn_render_started = Time.get_ticks_usec()


func _on_spawn_post_draw() -> void:
	_record_spawn_frame(Time.get_ticks_usec())


func _record_spawn_frame(now: int) -> void:
	var totals := Vector4i(
		int(DIAGNOSTICS.elapsed_usec.get(&"spawn_construct", 0)),
		int(DIAGNOSTICS.elapsed_usec.get(&"spawn_attach", 0)),
		int(DIAGNOSTICS.counters.get(&"spawn_attach", 0)),
		int(DIAGNOSTICS.elapsed_usec.get(&"spawn_atlas_setup", 0)),
	)
	var delta := totals - _spawn_totals
	_spawn_frames.append({
		"wall_ms": (now - _spawn_frame_started) / 1000.0,
		"physics_ms": _spawn_physics_usec / 1000.0,
		"physics_steps": _spawn_physics_steps,
		"render_ms": (now - _spawn_render_started) / 1000.0 if _spawn_render_started > 0 else null,
		"process_to_predraw_ms": (_spawn_render_started - _spawn_process_started) / 1000.0 if _spawn_render_started > 0 and _spawn_process_started > 0 else null,
		"construct_ms": delta.x / 1000.0, "attach_ms": delta.y / 1000.0, "timed_spawns": delta.z,
		"atlas_setup_ms": delta.w / 1000.0,
		"nodes_entered": _spawn_nodes_entered, "canvas_entered": _spawn_canvas_entered,
		"canvas_first_draw": _spawn_canvas_first_draw if _spawn_render else null,
	})
	if _physics_profile and not _frame_steps.is_empty():
		_spawn_frames.back()["steps"] = _frame_steps.duplicate()
		_frame_steps.clear()
	if _frame_gap_profile:
		_capture_frame_gap(now, _spawn_frames.back())
	_spawn_frame_started = now
	_spawn_totals = totals
	_spawn_physics_started = 0
	_spawn_physics_steps = 0
	_spawn_physics_usec = 0
	_spawn_process_started = 0
	_spawn_render_started = 0
	_spawn_nodes_entered = 0
	_spawn_canvas_entered = 0
	_spawn_canvas_first_draw = 0
	if _frame_gap_profile:
		_gap_previous_capture_end = Time.get_ticks_usec()


func _capture_frame_gap(now: int, row: Dictionary) -> void:
	var first_signal := _spawn_physics_started if _spawn_physics_started > 0 else _spawn_process_started
	if _gap_previous_capture_end >= _spawn_frame_started and _gap_process_frames == 1 and first_signal >= _gap_previous_capture_end:
		row["frame_gap"] = {
			"gap_start_usec": _gap_previous_capture_end,
			"gap_end_usec": first_signal,
			"post_draw_to_first_signal_ms": (first_signal - _spawn_frame_started) / 1000.0,
			"previous_capture_ms": (_gap_previous_capture_end - _spawn_frame_started) / 1000.0,
			"gap_ms": (first_signal - _gap_previous_capture_end) / 1000.0,
			"physics_ms": (_spawn_process_started - first_signal) / 1000.0,
			"process_to_draw_ms": (_spawn_render_started - _spawn_process_started) / 1000.0 if _spawn_render else 0.0,
			"draw_ms": (now - _spawn_render_started) / 1000.0 if _spawn_render else 0.0,
			"first_signal": "physics_frame" if _spawn_physics_started > 0 else "process_frame",
		}
	else:
		_gap_skipped_frames += 1
	_gap_process_frames = 0


func _frame_gap_balances(row: Dictionary) -> bool:
	var gap: Dictionary = row.frame_gap
	var total := 0.0
	for key in ["previous_capture_ms", "gap_ms", "physics_ms", "process_to_draw_ms", "draw_ms"]:
		if float(gap[key]) < 0.0:
			return false
		total += float(gap[key])
	return absf(total - float(row.wall_ms)) < 0.002 and absf(float(gap.physics_ms) - float(row.physics_ms)) < 0.002


func _frame_clock_anchor() -> Array:
	var best: Array = []
	for _attempt in range(5):
		var before := Time.get_ticks_usec()
		var unix := roundi(Time.get_unix_time_from_system() * 1000000.0)
		var after := Time.get_ticks_usec()
		if best.is_empty() or after - before < int(best[2]):
			best = [(before + after) >> 1, unix, after - before]
	return best


func _frame_gap_summary(start_anchor: Array, end_anchor: Array) -> Dictionary:
	if not _frame_gap_profile:
		return {"enabled": false}
	var rows := _spawn_frames.filter(func(row): return row.has("frame_gap"))
	var gaps: Array[float] = []
	var physics_gaps: Array[float] = []
	var process_only_gaps: Array[float] = []
	for row in rows:
		var gap := float(row.frame_gap.gap_ms)
		gaps.append(gap)
		if int(row.physics_steps) > 0:
			physics_gaps.append(gap)
		else:
			process_only_gaps.append(gap)
	rows.sort_custom(func(left, right): return float(left.frame_gap.gap_ms) > float(right.frame_gap.gap_ms))
	return {
		"enabled": true, "fps_cap": Engine.max_fps, "render_sampled": _spawn_render,
		"skipped_frames": _gap_skipped_frames, "samples": rows.size(),
		"clock_anchors_usec": [start_anchor, end_anchor],
		"gap_ms": _timings(gaps) if not gaps.is_empty() else {},
		"physics_gap_ms": _timings(physics_gaps) if not physics_gaps.is_empty() else {},
		"process_only_gap_ms": _timings(process_only_gaps) if not process_only_gaps.is_empty() else {},
		"worst_gaps": rows.slice(0, 12),
	}


func _spawn_profile_summary(skipped_render: bool) -> Dictionary:
	if _spawn_frames.is_empty():
		return {"enabled": false}
	var ordered := _spawn_frames.duplicate()
	ordered.sort_custom(func(left, right): return float(left.wall_ms) > float(right.wall_ms))
	var physics_frames := ordered.filter(func(row): return int(row.physics_steps) > 0)
	var with_first_draw := ordered.filter(func(row): return row.canvas_first_draw != null and int(row.canvas_first_draw) > 0)
	var without_first_draw := ordered.filter(func(row): return row.canvas_first_draw == 0)
	return {
		"enabled": true, "render_sampled": _spawn_render, "render_skipped": skipped_render,
		"frames": _spawn_group_summary(ordered), "physics_frames": _spawn_group_summary(physics_frames),
		"with_first_draw": _spawn_group_summary(with_first_draw), "without_first_draw": _spawn_group_summary(without_first_draw),
		"worst_frames": ordered.slice(0, 8),
	}


func _spawn_group_summary(records: Array) -> Dictionary:
	if records.is_empty():
		return {"samples": 0}
	var summary := {"samples": records.size()}
	for key in ["wall_ms", "physics_ms", "process_to_predraw_ms", "render_ms", "construct_ms", "attach_ms", "atlas_setup_ms", "timed_spawns", "nodes_entered", "canvas_entered", "canvas_first_draw"]:
		var values: Array[float] = []
		for row in records:
			if row[key] != null:
				values.append(float(row[key]))
		if not values.is_empty():
			summary[key] = _timings(values, key.ends_with("_ms"))
	return summary


func _physics_profile_summary() -> Dictionary:
	if _step_samples.is_empty():
		return {"enabled": false}
	var ordered := _step_samples.duplicate()
	ordered.sort_custom(func(left, right): return float(left.window_ms) > float(right.window_ms))
	var summary := {"enabled": true, "samples": ordered.size(), "worst_steps": ordered.slice(0, 8), "frame_counts_by_steps": {}}
	for key in ["window_ms", "before_callbacks_ms", "callbacks_ms", "after_callbacks_ms", "loadout_ms", "impact_root_ms", "lamp_damage_ms"]:
		var values: Array[float] = []
		for row in ordered:
			if row[key] != null:
				values.append(float(row[key]))
		if not values.is_empty():
			summary[key] = _timings(values)
	for frame in _spawn_frames:
		var count := int(frame.physics_steps)
		var counts: Dictionary = summary.frame_counts_by_steps
		counts[count] = int(counts.get(count, 0)) + 1
	if _chain_profile:
		summary["chain_steps"] = _step_samples.filter(func(row): return int(row.chain_usec) > 0)
		summary["chain_breakdown"] = _chain_breakdown
	if _loadout_profile:
		ordered.sort_custom(func(left, right): return float(left.loadout_ms) > float(right.loadout_ms))
		summary["worst_loadout_steps"] = ordered.slice(0, 8)
		summary["loadout_tick_242"] = _step_samples.filter(func(row): return int(row.tick) == 242)
		var cast_steps: Array[Dictionary] = []
		for row in _step_samples:
			var trace: Dictionary = row.loadout_trace_usec
			for phase: String in trace:
				if phase.begins_with("cast_runtime/"):
					cast_steps.append({"tick": row.tick, "loadout_ms": row.loadout_ms, "loadout_trace_usec": trace})
					break
		summary["loadout_cast_steps"] = cast_steps
	return summary


func _sample_slow_pre_draw() -> void:
	_slow_pre_draw_usec = Time.get_ticks_usec()


func _sample_draw_interval() -> void:
	var now := Time.get_ticks_usec()
	if _last_draw_usec > 0:
		_draw_intervals.append((now - _last_draw_usec) / 1000.0)
		if _slow_frame_trace:
			_record_slow_frame(now)
	else:
		_first_draw_tick = ticks
	_last_draw_usec = now
	_last_draw_tick = ticks
	if _slow_frame_trace:
		_slow_physics_signals = []
		_slow_process_usec = 0
		_slow_process_count = 0
		_slow_pre_draw_usec = 0


func _record_slow_frame(now: int) -> void:
	var first_signal: int = _slow_physics_signals[0] if not _slow_physics_signals.is_empty() else _slow_process_usec
	_slow_frame_rows.append({
		"first_tick": _last_draw_tick + 1 if not _slow_physics_signals.is_empty() else null,
		"last_tick": ticks, "process_signals": _slow_process_count,
		"bounds_usec": [_last_draw_usec, first_signal, _slow_process_usec, _slow_pre_draw_usec, now],
		"physics_signals_usec": _slow_physics_signals, "frame_ms": (now - _last_draw_usec) / 1000.0,
	})


func _slow_frame_balances(row: Dictionary) -> bool:
	var bounds: Array = row.bounds_usec
	if bounds[0] <= 0 or bounds[3] < bounds[0] or bounds[4] < bounds[3] or row.process_signals < 1:
		return false
	if row.process_signals > 1:
		return true
	var previous: int = bounds[0]
	for stamp: int in row.physics_signals_usec:
		if stamp < previous or stamp > bounds[2]:
			return false
		previous = stamp
	return bounds[0] <= bounds[1] and bounds[1] <= bounds[2] and bounds[2] <= bounds[3]


func _slow_frame_summary(start_anchor: Array, end_anchor: Array) -> Dictionary:
	if not _slow_frame_trace:
		return {"enabled": false}
	_slow_frame_rows.sort_custom(func(left, right): return float(left.frame_ms) > float(right.frame_ms))
	return {"enabled": true, "samples": _slow_frame_rows.size(), "clock_anchors_usec": [start_anchor, end_anchor],
		"bounds_columns": ["previous_post_draw", "first_signal", "process_frame", "pre_draw", "post_draw"],
		"multi_process_intervals": _slow_frame_rows.filter(func(row): return int(row.process_signals) > 1).size(),
		"worst": _slow_frame_rows.slice(0, 20), "watched": _slow_frame_rows.filter(_slow_frame_watched)}


func _slow_frame_watched(row: Dictionary) -> bool:
	if row.first_tick == null:
		return false
	for tick in _slow_watch_ticks:
		if tick >= int(row.first_tick) and tick <= int(row.last_tick):
			return true
	return false


func _draw_interval_summary() -> Dictionary:
	if _draw_intervals.is_empty():
		return {}
	var elapsed := float(_draw_intervals.reduce(func(sum, value): return sum + value, 0.0)) / 1000.0
	var sim_ticks := _last_draw_tick - _first_draw_tick
	var summary := _timings(_draw_intervals)
	summary["over_50ms"] = _draw_intervals.filter(func(value): return value > 50.0).size()
	summary["over_100ms"] = _draw_intervals.filter(func(value): return value > 100.0).size()
	summary["wall_seconds"] = snappedf(elapsed, 0.001)
	summary["fps"] = snappedf(_draw_intervals.size() / elapsed, 0.01)
	summary["sim_ticks"] = sim_ticks
	summary["sim_rate"] = snappedf(sim_ticks / (elapsed * Engine.physics_ticks_per_second), 0.001)
	return summary


func _timings(values: Array[float], report_budget := true) -> Dictionary:
	values.sort()
	var summary := {
		"samples": values.size(), "mean": snappedf(float(values.reduce(func(sum, value): return sum + value, 0.0)) / values.size(), 0.001),
		"p95": snappedf(values[ceili(values.size() * 0.95) - 1], 0.001),
		"p99": snappedf(values[ceili(values.size() * 0.99) - 1], 0.001), "max": snappedf(values.back(), 0.001),
	}
	if report_budget:
		var over_budget := 0
		for value in values:
			if value > 1000.0 / 30.0: over_budget += 1
		summary["over_33ms"] = over_budget
	return summary


# --- --probe: render-tree census of the live battle -------------------------
# Answers three questions the degradation plan depends on, from the real tree
# rather than from an estimate: how much of the battle is off screen, how much of
# it moves every frame, and how many draw calls it submits. It never changes
# gameplay.


func _sample_probe() -> void:
	_probe_frames += 1
	if _probe_frames % PROBE_EVERY != 0:
		return
	var started := Time.get_ticks_usec()
	_collect_probe_items()
	var view := _probe_view_rect().grow(PROBE_MARGIN)
	var visible_count := 0.0
	var offscreen := 0.0
	var processing := 0.0
	var moving := 0.0
	var next_positions := {}
	for item in _probe_items:
		if not is_instance_valid(item):
			continue
		var position: Vector2 = item.global_position
		var key := item.get_instance_id()
		next_positions[key] = position
		if not item.is_visible_in_tree():
			continue
		visible_count += 1.0
		if _probe_last_pos.has(key) and _probe_last_pos[key] != position:
			moving += 1.0
		if item.is_processing() or item.is_physics_processing():
			processing += 1.0
		if not view.has_point(position):
			offscreen += 1.0
	_probe_last_pos = next_positions
	var histogram := {}
	var owners := {}
	for item in _probe_items:
		if not is_instance_valid(item) or not item.is_visible_in_tree():
			continue
		var bucket := _probe_item_key(item)
		histogram[bucket] = int(histogram.get(bucket, 0)) + 1
		var owner := _probe_root_kind(item)
		owners[owner] = int(owners.get(owner, 0)) + 1
	_probe_histogram = histogram
	_probe_owners = owners
	_probe_add("samples", 1.0)
	_probe_add("items", float(_probe_items.size()))
	_probe_add("visible", visible_count)
	_probe_add("offscreen", offscreen)
	_probe_add("processing", processing)
	_probe_add("moving", moving)
	var draws := float(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
	_probe_add("draws", draws)
	_probe_totals["draws_max"] = maxf(float(_probe_totals["draws_max"]), draws)
	_probe_add("scan_ms", float(Time.get_ticks_usec() - started) / 1000.0)
	_probe_totals["view"] = [view.size.x, view.size.y]


func _probe_add(key: String, value: float) -> void:
	_probe_totals[key] = float(_probe_totals[key]) + value


## Rendering-only ablation: hides the named layers without touching gameplay, so a
## frame-time delta can be attributed to what was drawn. Re-applied every few
## frames because impacts keep spawning new nodes.
func _apply_render_ablation() -> void:
	var frame := Engine.get_process_frames()
	if frame - _hide_frame < 15:
		return
	_hide_frame = frame
	if hidden_layers.has("enemies_visual"):
		for enemy in EnemyRegistry.get_registered_enemies():
			for child in enemy.get_children():
				if child is CanvasItem:
					(child as CanvasItem).visible = false
	if hidden_layers.has("enemies_aux"):
		# Everything except the animated body sprite: the mergeable candidate set.
		for enemy in EnemyRegistry.get_registered_enemies():
			for child in enemy.get_children():
				if child is CanvasItem and not (child is Sprite2D and child.name == "Sprite2D"):
					(child as CanvasItem).visible = false
	if hidden_layers.has("body_art"):
		for enemy in EnemyRegistry.get_registered_enemies():
			for child in enemy.get_children():
				if child is Sprite2D and child.name == "Sprite2D":
					(child as CanvasItem).visible = false
	if hidden_layers.has("spell_vfx"):
		for runtime in get_tree().get_nodes_in_group("weapon_runtime_effects"):
			if runtime is CanvasItem:
				(runtime as CanvasItem).visible = false
	if hidden_layers.has("reaction"):
		for group in ["element_reaction_cues", "element_reaction_texts", "pixel_combat_effects", "pixel_fire_visuals"]:
			for node in get_tree().get_nodes_in_group(group):
				if node is CanvasItem:
					(node as CanvasItem).visible = false
	if hidden_layers.has("numbers"):
		for child in host.get_children():
			if child is CombatDamageNumber:
				(child as CanvasItem).visible = false


## Buckets a visible CanvasItem by its script, so the histogram names the source
## of the per-item cost instead of just counting it.
func _probe_item_key(item: CanvasItem) -> String:
	var script := item.get_script() as Script
	if script != null and not script.resource_path.is_empty():
		return script.resource_path.get_file().get_basename()
	return item.get_class()


## Which ownership subtree a visible item belongs to. Effects and enemies are
## registered as groups on their roots, so walking up once tells the two apart --
## that split decides whether cutting spell instances can pay at all.
const PROBE_ROOTS := [
	["weapon_runtime_effects", "spell"],
	["element_reaction_cues", "reaction"],
	["pixel_fire_visuals", "fire"],
	["enemies", "enemy"],
]


func _probe_root_kind(item: CanvasItem) -> String:
	var node: Node = item
	while node != null and node != host:
		for entry in PROBE_ROOTS:
			if node.is_in_group(str(entry[0])):
				return str(entry[1])
		node = node.get_parent()
	return "other"


# --- --spike: what a stutter tick is made of ---------------------------------


func _tick_snapshot() -> Dictionary:
	var snapshot := DIAGNOSTICS.snapshot()
	var flat := {}
	for key in snapshot.get("counters", {}):
		flat[str(key)] = float(snapshot["counters"][key])
	for key in snapshot.get("elapsed_usec", {}):
		flat["usec." + str(key)] = float(snapshot["elapsed_usec"][key])
	return flat


func _record_tick(milliseconds: float) -> void:
	var now := _tick_snapshot()
	var delta := {"ms": milliseconds}
	for key in now:
		delta[key] = float(now[key]) - float(_tick_previous.get(key, 0.0))
	delta["nodes"] = float(host.get_child_count())
	delta["projectiles"] = float(get_tree().get_node_count_in_group("weapon_runtime_effects"))
	delta["cues"] = float(get_tree().get_node_count_in_group("element_reaction_cues"))
	_tick_previous = now
	_tick_samples.append(delta)


func _spike_profile() -> Dictionary:
	if _tick_samples.is_empty():
		return {"enabled": false}
	var ordered := _tick_samples.duplicate()
	ordered.sort_custom(func(a, b): return float(a["ms"]) < float(b["ms"]))
	var total := ordered.size()
	var worst_count := maxi(1, int(round(float(total) * 0.01)))
	var rows: Array = []
	for key in SPIKE_KEYS:
		var average := _tick_mean(ordered, 0, total, str(key))
		var worst := _tick_mean(ordered, total - worst_count, total, str(key))
		if average <= 0.0 and worst <= 0.0:
			continue
		rows.append("%s: %.2f / %.2f (x%.2f)" % [key, average, worst, worst / maxf(average, 0.0001)])
	return {
		"enabled": true, "ticks": total, "worst_ticks": worst_count,
		"mean_ms": snappedf(_tick_mean(ordered, 0, total, "ms"), 0.01),
		"median_ms": snappedf(float(ordered[total / 2]["ms"]), 0.01),
		"p95_ms": snappedf(float(ordered[maxi(0, ceili(float(total) * 0.95) - 1)]["ms"]), 0.01),
		"max_ms": snappedf(float(ordered[-1]["ms"]), 0.01),
		"worst_mean_ms": snappedf(_tick_mean(ordered, total - worst_count, total, "ms"), 0.01),
		"mean_vs_worst": rows,
	}


func _tick_mean(records: Array, from: int, to: int, key: String) -> float:
	var sum := 0.0
	for index in range(maxi(0, from), mini(to, records.size())):
		sum += float((records[index] as Dictionary).get(key, 0.0))
	var span := maxi(1, mini(to, records.size()) - maxi(0, from))
	return sum / float(span)


func _collect_probe_items() -> void:
	_probe_items.clear()
	if not is_instance_valid(host):
		return
	var stack: Array[Node] = [host]
	while not stack.is_empty():
		var node: Node = stack.pop_back()
		if node is CanvasItem:
			_probe_items.append(node as CanvasItem)
		for child in node.get_children():
			stack.append(child)


func _probe_view_rect() -> Rect2:
	var size := get_viewport().get_visible_rect().size
	if size.x <= 0.0 or size.y <= 0.0:
		size = Vector2(1920, 1080)
	if _probe_camera != null and is_instance_valid(_probe_camera) and _probe_camera.is_inside_tree():
		var zoom := _probe_camera.zoom
		var world := Vector2(size.x / maxf(zoom.x, 0.01), size.y / maxf(zoom.y, 0.01))
		return Rect2(_probe_camera.get_screen_center_position() - world * 0.5, world)
	var center := player.global_position if is_instance_valid(player) else Vector2.ZERO
	return Rect2(center - size * 0.5, size)


func _probe_summary() -> Dictionary:
	var samples := maxf(1.0, float(_probe_totals["samples"]))
	var visible_count := maxf(1.0, float(_probe_totals["visible"]))
	return {
		"enabled": probe, "ring": probe_ring, "samples": int(samples),
		"items_mean": snappedf(float(_probe_totals["items"]) / samples, 0.1),
		"visible_mean": snappedf(float(_probe_totals["visible"]) / samples, 0.1),
		"offscreen_mean": snappedf(float(_probe_totals["offscreen"]) / samples, 0.1),
		"offscreen_share": snappedf(float(_probe_totals["offscreen"]) / visible_count, 0.001),
		"processing_share": snappedf(float(_probe_totals["processing"]) / visible_count, 0.001),
		"moving_share": snappedf(float(_probe_totals["moving"]) / visible_count, 0.001),
		"draws_mean": snappedf(float(_probe_totals["draws"]) / samples, 0.1),
		"draws_max": snappedf(float(_probe_totals["draws_max"]), 0.1),
		"scan_ms_mean": snappedf(float(_probe_totals["scan_ms"]) / samples, 0.01),
		"view": _probe_totals["view"],
		"items_by_script": _probe_top_items(),
		"items_by_owner": _probe_owner_split(),
	}


func _probe_owner_split() -> Dictionary:
	var total := 0.0
	for key in _probe_owners:
		total += float(_probe_owners[key])
	var split := {}
	for key in _probe_owners:
		split[str(key)] = int(_probe_owners[key])
	split["total"] = int(total)
	return split


## Top of the last histogram, largest first.
func _probe_top_items() -> Array:
	var pairs: Array = []
	for key in _probe_histogram:
		pairs.append([str(key), int(_probe_histogram[key])])
	pairs.sort_custom(func(a, b): return a[1] > b[1])
	var top: Array = []
	for index in mini(12, pairs.size()):
		top.append("%s=%d" % [pairs[index][0], pairs[index][1]])
	return top
