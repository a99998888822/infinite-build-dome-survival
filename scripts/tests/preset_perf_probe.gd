extends Node
## Measures every recording-studio preset through the production session path.
##
## The studio builds a real GameRoot, applies relics/weapons/stats, then starts a
## wave. This probe drives `RecordingSession` directly (no UI, no mouse input), so
## each preset is measured with the same desktop configuration a recording run
## gets: 60 Hz physics, 1920x1080 window, real renderer.
##
##   python scripts/tools/run_godot_background.py --godot <exe> --log <log> \
##     --timeout 900 -- --path . --scene res://scenes/tests/preset_perf_probe.tscn
##
## Options after `--`: `--seconds=8`, `--preset=<name>`, `--output=<path>`.
## Reads both the three built-in presets and `user://recording_studio/presets.json`.

const USER_PRESET_PATH := "user://recording_studio/presets.json"
const DIAGNOSTICS_SCRIPT = preload("res://scripts/battle/combat_diagnostics.gd")
const WARMUP_SECONDS := 3.0
const MEASURE_SECONDS := 8.0
const DEFAULT_OUTPUT := "res://artifacts/reports/preset_perf/result.json"

var _simulated := 0.0
var diagnostics_on := false
var autocast_on := false


func _physics_process(delta: float) -> void:
	_simulated += delta


func _ready() -> void:
	_begin.call_deferred()


func _begin() -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	await _run()


func _run() -> void:
	if DisplayServer.get_name() == "headless":
		print("PRESET_PERF needs a renderer; run it through run_godot_background.py")
		get_tree().quit(2)
		return
	var seconds := MEASURE_SECONDS
	var only := ""
	var only_index := -1
	var hide := ""
	var output := DEFAULT_OUTPUT
	var capture_path := ""
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--seconds="):
			seconds = float(arg.trim_prefix("--seconds="))
		elif arg.begins_with("--preset="):
			only = arg.trim_prefix("--preset=")
		elif arg.begins_with("--index="):
			only_index = int(arg.trim_prefix("--index="))
		elif arg.begins_with("--hide="):
			# Presentation-only ablation: spells, enemies or both (comma list).
			hide = arg.trim_prefix("--hide=")
		elif arg.begins_with("--capture="):
			capture_path = arg.trim_prefix("--capture=")
		elif arg == "--diag":
			# Adds instrumentation cost; use it to attribute time, not to rate FPS.
			diagnostics_on = true
			DIAGNOSTICS_SCRIPT.enabled = true
		elif arg == "--autocast":
			# Every equipped weapon casts on its own, so a weapon case measures the
			# weapon instead of the player's input.
			autocast_on = true
		elif arg.begins_with("--output="):
			output = arg.trim_prefix("--output=")
	var presets := _collect_presets()
	var rows: Array = []
	var index := 0
	for name: String in presets:
		var this_index := index
		index += 1
		if only_index >= 0 and this_index != only_index:
			continue
		if not only.is_empty() and name != only:
			continue
		if str(presets[name].get("entry", "combat")) == "bank":
			# Bank-entry presets open the finance screen, not a fight.
			print("PRESET_PERF %s SKIPPED bank entry" % name)
			continue
		var row: Dictionary = await _measure(name, presets[name], seconds, hide, capture_path)
		rows.append(row)
		if row.has("error"):
			print("PRESET_PERF %s ERROR %s" % [name, row["error"]])
		else:
			print("PRESET_PERF %s fps=%.1f p50=%.1f p99=%.1f max=%.1f draws=%.0f enemies=%.1f effects=%.1f nodes=%.0f slow33=%.2f/s slip=%.2fx" % [
				name, row.fps, row.wall_ms.p50, row.wall_ms.p99, row.wall_ms.max,
				row.draw_calls.mean, row.population.mean, row.effect_children.mean,
				row.nodes.mean, row.over_33_per_second, row.simulation_slip])
	var report := {"engine": RenderingServer.get_video_adapter_name(),
		"renderer": str(ProjectSettings.get_setting("rendering/renderer/rendering_method")),
		"window": [get_window().size.x, get_window().size.y],
		"physics_hz": Engine.physics_ticks_per_second,
		"max_physics_steps": Engine.max_physics_steps_per_frame,
		"warmup_seconds": WARMUP_SECONDS, "measure_seconds": seconds,
		"presets": rows}
	DirAccess.make_dir_recursive_absolute(output.get_base_dir())
	FileAccess.open(output, FileAccess.WRITE).store_string(JSON.stringify(report, "  "))
	print("PRESET_PERF wrote ", output, " gpu=", report.engine, " window=", report.window)
	get_tree().quit(0)


## Built-in presets first (they are the documented baselines), then the user file.
func _collect_presets() -> Dictionary:
	var result: Dictionary = {}
	var builtin: Dictionary = RecordingSession.presets()
	for name: String in builtin:
		result[name] = builtin[name]
	if FileAccess.file_exists(USER_PRESET_PATH):
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(USER_PRESET_PATH))
		if parsed is Dictionary:
			for name in parsed:
				if parsed[name] is Dictionary:
					result[str(name)] = parsed[name]
	return result


func _measure(name: String, data: Dictionary, seconds: float, hide: String = "", capture_path: String = "") -> Dictionary:
	if diagnostics_on:
		DIAGNOSTICS_SCRIPT.reset()
	if FrameProfiler.enabled:
		FrameProfiler.reset()
	var session := RecordingSession.new()
	add_child(session)
	var error: String = await session.prepare(data)
	if not error.is_empty():
		await _free_session(session)
		return {"preset": name, "error": error, "config": _config_summary(data)}
	for _frame in 4:
		await get_tree().process_frame
	if autocast_on and is_instance_valid(session.battle):
		for weapon in session.battle.loadout.weapon_instances:
			CombatSettings.set_weapon_auto_cast(weapon.weapon_id, true, false)
	if not session.begin():
		await _free_session(session)
		return {"preset": name, "error": "session.begin() refused", "config": _config_summary(data)}
	Engine.max_fps = 0
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	var manager: WaveManager = session.battle.wave_manager
	var effect_parent := CombatEffectWorld._get_visual_parent(session.battle)
	var hide_spells := "spells" in hide
	var hide_enemies := "enemies" in hide
	if hide_spells and is_instance_valid(effect_parent):
		effect_parent.visible = false
	# Let loading, first-time shader compilation and the opening spawn settle.
	var settle := Time.get_ticks_usec()
	while float(Time.get_ticks_usec() - settle) / 1000000.0 < WARMUP_SECONDS:
		await get_tree().process_frame
		if hide_enemies:
			_hide_enemies()
	if not capture_path.is_empty():
		await RenderingServer.frame_post_draw
		var image := get_viewport().get_texture().get_image()
		if image != null:
			DirAccess.make_dir_recursive_absolute(capture_path.get_base_dir())
			image.save_png(capture_path)
			print("PRESET_PERF captured ", capture_path)
	var wall: Array[float] = []
	var draws: Array[float] = []
	var nodes: Array[float] = []
	var population: Array[float] = []
	var effects: Array[float] = []
	var tiers: Dictionary = {}
	var slow_33 := 0
	var slow_50 := 0
	var slow_100 := 0
	var simulated_before := _simulated
	# Reset after warmup: scene loading and first-use stalls live before this point
	# and would otherwise inflate the per-phase totals with multi-second outliers.
	if diagnostics_on:
		DIAGNOSTICS_SCRIPT.reset()
	if FrameProfiler.enabled:
		FrameProfiler.reset()
	var started := Time.get_ticks_usec()
	var previous := started
	var slow_frames: Array = []
	# Per-second buckets: the FPS-vs-time curve a person actually reads.
	var curve_frames: Dictionary = {}
	var curve_meta: Dictionary = {}
	var curve_start := started
	while float(Time.get_ticks_usec() - started) / 1000000.0 < seconds:
		await get_tree().process_frame
		if hide_enemies:
			_hide_enemies()
		var now := Time.get_ticks_usec()
		var frame_ms := float(now - previous) / 1000.0
		previous = now
		var bucket := int(float(now - curve_start) / 1000000.0)
		if not curve_frames.has(bucket):
			curve_frames[bucket] = []
			curve_meta[bucket] = {"enemies": 0, "effects": 0, "draws": 0, "tiers": {}}
		var living := manager.get_living_enemy_count()
		var effect_count := effect_parent.get_child_count() if is_instance_valid(effect_parent) else 0
		var frame_draws := Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)
		if frame_ms <= 250.0:
			(curve_frames[bucket] as Array).append(frame_ms)
			var meta: Dictionary = curve_meta[bucket]
			meta["enemies"] = living
			meta["effects"] = effect_count
			meta["draws"] = int(frame_draws)
			var tier_map: Dictionary = meta["tiers"]
			var tier_key := str(PerformanceBudget.tier())
			tier_map[tier_key] = int(tier_map.get(tier_key, 0)) + 1
		if frame_ms > 250.0:
			continue
		wall.append(frame_ms)
		if frame_ms > 33.33 and slow_frames.size() < 200:
			# Timestamped so the report can show whether spikes cluster (cold start,
			# a spawn batch) or arrive spread out (I/O and draw waits).
			slow_frames.append({"t": float(now - started) / 1000000.0, "ms": frame_ms,
				"enemies": living, "effects": effect_count, "draws": int(frame_draws),
				"tier": int(PerformanceBudget.tier())})
		if frame_ms > 33.33:
			slow_33 += 1
		if frame_ms > 50.0:
			slow_50 += 1
		if frame_ms > 100.0:
			slow_100 += 1
		draws.append(frame_draws)
		nodes.append(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))
		population.append(float(living))
		effects.append(float(effect_count))
		var key := str(PerformanceBudget.tier())
		tiers[key] = int(tiers.get(key, 0)) + 1
	var real_seconds := float(Time.get_ticks_usec() - started) / 1000000.0
	var simulated_after := _simulated
	var stats := _stats(wall)
	var curve: Array = []
	var curve_keys: Array = curve_frames.keys()
	curve_keys.sort()
	for index in curve_keys:
		var frames: Array = curve_frames[index]
		if frames.is_empty():
			continue
		var bucket_stats := _stats(frames)
		var meta: Dictionary = curve_meta[index]
		curve.append({"t": index, "frames": frames.size(), "fps": 1000.0 / bucket_stats.mean,
			"p50": bucket_stats.p50, "max": bucket_stats.max,
			"enemies": int(meta["enemies"]), "effects": int(meta["effects"]),
			"draws": int(meta["draws"]), "tiers": meta["tiers"]})
	var row := {"preset": name, "hide": hide, "config": _config_summary(data),
		"fps": 1000.0 / stats.mean, "wall_ms": stats,
		"draw_calls": _stats(draws), "nodes": _stats(nodes),
		"population": _stats(population), "effect_children": _stats(effects),
		"over_33_per_second": float(slow_33) / real_seconds,
		"over_50_per_second": float(slow_50) / real_seconds,
		"over_100_per_second": float(slow_100) / real_seconds,
		"budget_frames": tiers,
		"curve": curve,
		"slow_frames": slow_frames,
		"simulation_slip": (simulated_after - simulated_before) / maxf(0.001, real_seconds),
		"state": session.flow.current_state if is_instance_valid(session.flow) else "",
		"player_hp": int(session.flow.get_bound_player().current_hp) if is_instance_valid(session.flow) and is_instance_valid(session.flow.get_bound_player()) else -1,
		"weapon_damage": manager.weapon_damage_this_wave.duplicate(true)}
	if diagnostics_on:
		row["diagnostics"] = _diagnostic_totals()
	if FrameProfiler.enabled:
		row["phases"] = FrameProfiler.report()
		print("PRESET_PERF %s phases %s" % [name, FrameProfiler.summary()])
	if not curve.is_empty():
		var parts: PackedStringArray = []
		for point: Dictionary in curve:
			parts.append("%ds:%.0f" % [point.t, point.fps])
		print("PRESET_PERF %s curve %s" % [name, " ".join(parts)])
	if not slow_frames.is_empty():
		# Also printed so the summary survives even if the report file is replaced.
		print("PRESET_PERF %s slow_frames=%d first=%.2fs last=%.2fs worst=%.1fms" % [
			name, slow_frames.size(), float(slow_frames[0]["t"]), float(slow_frames[-1]["t"]),
			maxf(float(slow_frames[0]["ms"]), float(slow_frames[-1]["ms"]))])
	await _free_session(session)
	await get_tree().process_frame
	await get_tree().process_frame
	return row


func _free_session(session: RecordingSession) -> void:
	if is_instance_valid(session):
		await session.dispose()
		session.queue_free()


## Largest instrumentation buckets for the measured window. Milliseconds, sorted.
func _diagnostic_totals() -> Dictionary:
	var elapsed: Array = []
	for key in DIAGNOSTICS_SCRIPT.elapsed_usec:
		elapsed.append([str(key), float(DIAGNOSTICS_SCRIPT.elapsed_usec[key]) / 1000.0])
	elapsed.sort_custom(func(a, b): return float(a[1]) > float(b[1]))
	var counters: Array = []
	for key in DIAGNOSTICS_SCRIPT.counters:
		counters.append([str(key), int(DIAGNOSTICS_SCRIPT.counters[key])])
	counters.sort_custom(func(a, b): return int(a[1]) > int(b[1]))
	return {"elapsed_ms_top": elapsed.slice(0, 12), "counters_top": counters.slice(0, 12)}


func _hide_enemies() -> void:
	for enemy in EnemyRegistry.get_registered_enemies():
		if is_instance_valid(enemy):
			enemy.visible = false


func _config_summary(data: Dictionary) -> Dictionary:
	var weapons: Array = []
	var weapon_rows: Array = data.get("weapons", [])
	for row: Dictionary in weapon_rows:
		var attachments: Array = row.get("attachments", [])
		weapons.append("%s L%d [%s]" % [row.get("id", ""), int(row.get("level", 0)),
			", ".join(attachments.map(func(item_id): return str(item_id)))])
	var relics: Array = []
	var relic_rows: Array = data.get("relics", [])
	for row: Dictionary in relic_rows:
		relics.append("%s x%d" % [row.get("id", ""), int(row.get("count", 1))])
	return {"wave": int(data.get("wave", 0)), "difficulty": str(data.get("difficulty", "")),
		"level": int(data.get("level", 0)), "erosion_delta": int(data.get("erosion_delta", 0)),
		"player_stats": data.get("player_stats", {}),
		"weapons": weapons, "relics": relics}


func _stats(values: Array) -> Dictionary:
	if values.is_empty():
		return {"mean": 0.0, "p50": 0.0, "p90": 0.0, "p99": 0.0, "max": 0.0}
	var sorted := values.duplicate()
	sorted.sort()
	var total := 0.0
	for value in values:
		total += value
	var n := sorted.size()
	return {"mean": total / float(n), "p50": sorted[mini(n - 1, int(n * 0.5))],
		"p90": sorted[mini(n - 1, int(n * 0.9))], "p99": sorted[mini(n - 1, int(n * 0.99))],
		"max": sorted[n - 1], "samples": n}
