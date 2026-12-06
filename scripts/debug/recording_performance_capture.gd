extends RefCounted
## One JSON line per interval between SceneTree.process_frame signals.

const DIRECTORY := "user://recording_studio/performance"
const FLUSH_FRAMES := 120
const FLUSH_USEC := 2_000_000

var path := ""
var error := OK
var _file: FileAccess
var _tree: SceneTree
var _battle: BattleRoot
var _flow: MainFlowCoordinator
var _terrain: CavernPopulationBackdrop
var _rows: Array[Dictionary] = []
var _write_status: Array[int] = [OK]
var _write_task := -1
var _started := 0
var _previous := 0
var _last_write := 0
var _physics_frame := 0
var _recorder_us := 0
var _frames := 0
var _combat_frames := 0
var _over_33 := 0
var _over_50 := 0
var _max_combat_ms := 0.0


func start(tree: SceneTree, battle: BattleRoot, flow: MainFlowCoordinator, config: Dictionary) -> bool:
	error = DirAccess.make_dir_recursive_absolute(DIRECTORY)
	if error != OK: return false
	var stamp := Time.get_datetime_string_from_system().replace(":", "-")
	path = DIRECTORY.path_join("%s-%d-%d.jsonl" % [stamp, OS.get_process_id(), Time.get_ticks_usec()])
	_file = FileAccess.open(path, FileAccess.WRITE)
	if _file == null:
		error = FileAccess.get_open_error()
		return false
	var graphical := DisplayServer.get_name() != "headless"
	_rows.append({
		"type": "session", "schema": 1, "started_local": stamp, "config": config,
		"engine_version": Engine.get_version_info().string, "display_server": DisplayServer.get_name(),
		"gpu": RenderingServer.get_video_adapter_name() if graphical else "",
		"cpu": OS.get_processor_name(), "rendering_method": RenderingServer.get_current_rendering_method(),
		"window_px": [tree.root.size.x, tree.root.size.y],
		"vsync_mode": DisplayServer.window_get_vsync_mode() if graphical else -1,
		"max_fps": Engine.max_fps, "physics_hz": Engine.physics_ticks_per_second,
		"max_physics_steps": Engine.max_physics_steps_per_frame,
	})
	_write_batch(_file, _rows, _write_status)
	error = _write_status[0]
	_rows.clear()
	if error != OK:
		_file = null
		return false
	_tree = tree
	_battle = battle
	_flow = flow
	_terrain = tree.get_first_node_in_group("battle_cavern") as CavernPopulationBackdrop
	_started = Time.get_ticks_usec()
	_previous = _started
	_last_write = _started
	_physics_frame = Engine.get_physics_frames()
	FrameProfiler.start_frame_capture()
	_tree.process_frame.connect(_record_frame)
	return true


func finish(reason: String) -> void:
	if _tree == null: return
	_tree.process_frame.disconnect(_record_frame)
	FrameProfiler.stop_frame_capture()
	_tree = null
	if _file == null: return
	_collect_write()
	_rows.append({
		"type": "end", "reason": reason, "frames": _frames, "active_combat_frames": _combat_frames,
		"combat_over_33ms": _over_33, "combat_over_50ms": _over_50, "combat_max_ms": _max_combat_ms,
	})
	if error == OK:
		_write_batch(_file, _rows, _write_status)
		error = _write_status[0]
	_rows.clear()
	_file = null


func _record_frame() -> void:
	var now := Time.get_ticks_usec()
	var row := FrameProfiler.take_frame()
	var wall_ms := float(now - _previous) / 1000.0
	var physics_frame := Engine.get_physics_frames()
	var paused := bool(GameGlobal.get_runtime_flag("battle_runtime_paused", false))
	var state := _flow.current_state if is_instance_valid(_flow) else ""
	var focused := _tree.root.has_focus()
	_frames += 1
	row.merge({
		"type": "frame", "index": _frames, "elapsed_ms": float(now - _started) / 1000.0,
		"wall_ms": wall_ms, "physics_steps": physics_frame - _physics_frame,
		"engine_process_ms": Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0,
		"engine_physics_ms": Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0,
		"engine_fps": Engine.get_frames_per_second(),
		"draw_calls": int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)),
		"nodes": int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)),
		"state": state, "paused": paused, "focused": focused, "quality_tier": PerformanceBudget.tier(),
		"recorder_us_previous": _recorder_us,
	})
	_previous = now
	_physics_frame = physics_frame
	_sample_battle(row)
	if state == MainFlowCoordinator.STATE_WAVE_COMBAT and not paused:
		_combat_frames += 1
		_over_33 += int(wall_ms > 1000.0 / 30.0)
		_over_50 += int(wall_ms > 50.0)
		_max_combat_ms = maxf(_max_combat_ms, wall_ms)
	_rows.append(row)
	if state == MainFlowCoordinator.STATE_BATTLE_RESULT:
		finish("battle_result")
		return
	if _write_task >= 0 and WorkerThreadPool.is_task_completed(_write_task):
		_collect_write()
		if error != OK:
			push_warning("[RecordingStudio] performance capture write failed: " + error_string(error))
			finish("write_failed")
			return
	if _write_task < 0 and (_rows.size() >= FLUSH_FRAMES or now - _last_write >= FLUSH_USEC):
		# The worker only receives plain data and owns the file until it completes.
		_write_task = WorkerThreadPool.add_task(_write_batch.bind(_file, _rows, _write_status))
		_rows = []
		_last_write = now
	_recorder_us = Time.get_ticks_usec() - now


func _sample_battle(row: Dictionary) -> void:
	if not is_instance_valid(_battle) or not is_instance_valid(_battle.player): return
	var player := _battle.player
	var manager := _battle.wave_manager
	var night := manager.evacuation as NightEvacuation
	var night_active := is_instance_valid(night) and night.is_active()
	var viewport := player.get_viewport()
	var view := viewport.get_visible_rect()
	var canvas := viewport.get_canvas_transform()
	var alive := 0
	var in_view := 0
	var in_lit_view := 0
	for node in EnemyRegistry.get_registered_enemies():
		var enemy := node as EnemyController
		if not is_instance_valid(enemy) or enemy.is_queued_for_deletion() or not enemy.is_alive(): continue
		if not manager.enemy_root.is_ancestor_of(enemy): continue
		alive += 1
		var sprite := enemy.sprite
		if not is_instance_valid(sprite) or not sprite.is_visible_in_tree(): continue
		if not view.intersects(canvas * sprite.global_transform * sprite.get_rect()): continue
		in_view += 1
		in_lit_view += int(enemy.is_in_visible_combat_area())
	var particles := 0
	for source in _tree.get_nodes_in_group("combat_particle_counters"):
		if not source.is_queued_for_deletion(): particles += source.get_active_particle_count()
	row.merge({
		"wave": manager.current_wave_index + 1, "wave_left_s": manager.wave_time_left,
		"night_s": night.elapsed if night_active else null, "night_lockdown": night_active and night.is_locked_down(),
		"pending_spawns": manager.pending_spawn_count(), "enemies_alive": alive,
		"enemies_in_view": in_view, "enemies_in_lit_view": in_lit_view, "particles": particles,
		"player_xy": [player.global_position.x, player.global_position.y], "player_hp": player.current_hp,
	})
	if is_instance_valid(_terrain):
		row["terrain_stream_us"] = _terrain.last_stream_usec
		row["terrain_stream_steps"] = _terrain.last_stream_steps
		row["terrain_pending_cells"] = _terrain._pending_cells.size()
		row["enemy_occlusions"] = _terrain.enemy_shadow_active_count


func _collect_write() -> void:
	if _write_task < 0: return
	var wait_error := WorkerThreadPool.wait_for_task_completion(_write_task)
	_write_task = -1
	error = _write_status[0] if wait_error == OK else wait_error


static func _write_batch(file: FileAccess, rows: Array[Dictionary], status: Array[int]) -> void:
	var lines := PackedStringArray()
	lines.resize(rows.size())
	for index in rows.size():
		lines[index] = JSON.stringify(rows[index], "", false)
	if file.store_string("\n".join(lines) + "\n"):
		file.flush()
		status[0] = file.get_error()
	else:
		var write_error := file.get_error()
		status[0] = ERR_FILE_CANT_WRITE if write_error == OK else write_error
