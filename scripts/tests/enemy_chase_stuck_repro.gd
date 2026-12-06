extends Node
## Reproduction harness for: "a chasing enemy never reaches the player because a
## terrain obstacle pins it".
##
## It boots the production battle scene, freezes wave spawning and the player,
## then walks one real EnemyController around production prop geometry.
## Geometry comes from `CavernPopulationBackdrop._placement` / `_make_solid`, so
## footprints, collision layers and the terrain registry are the shipped ones.
##
## Exit code 1 means the bug reproduced (at least one enemy never reached the
## player). Exit code 0 means every enemy reached it.
## Usage: --headless --path . --scene res://scenes/tests/enemy_chase_stuck_repro.tscn

const ID := "enemy_mutated_grub"
const ROCK := 0
const PROP_SCALE := 2.0
const TRIAL_TICKS := 720
const LONG_TICKS := 1800
const STALL_WINDOW := 150
const STALL_MIN_TICKS := 240
const STALL_DISTANCE := 5.0
const REACH_DISTANCE := 48.0
## Far from the bunker and the opening clearing so no authored prop is nearby.
const ARENA := Vector2(2400.0, 1500.0)
const CLEAR_RADIUS := 1700.0

var game: GameRoot
var battle: BattleRoot
var ground: CavernPopulationBackdrop
var report: Array[Dictionary] = []
var props: Array[Node] = []
var packed_cluster: Array[Dictionary] = []
var last_end := Vector2.ZERO


func _ready() -> void:
	WindowSettings._startup_applied = true
	_run.call_deferred()
	get_tree().create_timer(600.0).timeout.connect(func() -> void: get_tree().quit(99))


func frames(count: int) -> void:
	for i in count: await get_tree().process_frame


func _run() -> void:
	CampProgression.begin_transient_session()
	get_window().size = Vector2i(1280, 720)
	get_tree().node_added.connect(func(node: Node) -> void:
		if node is CavernPopulationBackdrop: node.population_seed = 7)
	game = load("res://scenes/core/game_root.tscn").instantiate() as GameRoot
	get_window().add_child(game)
	get_tree().current_scene = game
	await frames(16)
	var flow := game.get_main_flow_coordinator()
	flow.enter_battle_selection("character_void_hunter", [])
	if not flow.confirm_character_selection():
		print("REPRO_ABORT boot: battle did not open")
		get_tree().quit(2)
		return
	await frames(40)
	battle = (game.get_node("SceneDirector") as GameSceneDirector).battle_root as BattleRoot
	ground = get_tree().get_first_node_in_group("battle_cavern") as CavernPopulationBackdrop
	if battle == null or ground == null:
		print("REPRO_ABORT boot: missing battle or cavern")
		get_tree().quit(2)
		return
	battle.set_process(false)
	battle.wave_manager.set_process(false)
	battle.active_controller.enabled = false
	GameGlobal.set_runtime_flag("battle_runtime_paused", false)
	_clear_enemies()
	# Stationary, unkillable player: the trials measure pathing only.
	battle.player.set_physics_process(false)
	battle.player.global_position = ARENA
	battle.player._invincibility_timer = 3600.0
	battle.player._sync_camera()
	battle.player.camera_2d.reset_smoothing()
	battle.player.camera_2d.force_update_scroll()
	# Stream the real field around the arena, then freeze streaming so the
	# trials own every collider within reach.
	ground._obstacle_rng.seed = 20261202
	ground.reroll_obstacles()
	for attempt in 60:
		ground._update_area()
		await frames(1)
		if ground._pending_cells.is_empty() and ground._cell_jobs.is_empty(): break
	ground.set_process(false)
	await frames(3)
	var cleared := await _clear_terrain()
	print("REPRO_SETUP arena=%s cleared_streamed_props=%d population_seed=%d obstacle_seed=%d" % [
		_fmt(ARENA), cleared, ground.population_seed, ground.obstacle_seed])
	await _trial_sets()
	_summarize()
	game.queue_free()
	await frames(3)
	CampProgression.end_transient_session()
	var stuck := 0
	var missed := 0
	for row in report:
		if bool(row.get("stuck", false)): stuck += 1
		if not row.has("probe") and not bool(row.get("reached", false)): missed += 1
	print("%s stuck=%d missed=%d trials=%d" % [_tag(), stuck, missed, report.size()])
	get_tree().quit(1 if missed > 0 else 0)


## Overridable: the trial sets this harness runs.
func _trial_sets() -> void:
	await _run_single_controls()
	await _run_production_clusters()
	await _run_angle_sweep()
	await _run_long_confirmation()


func _tag() -> String:
	return "ENEMY_CHASE_STUCK_REPRO"


# --- arena helpers -----------------------------------------------------------

## Retires the streamed props inside the arena so each trial starts on open
## ground. The sprite owns the footprint body, so freeing it unregisters both.
func _clear_terrain() -> int:
	var cleared := 0
	for obstacle in BattleTerrainObstacle.active.duplicate():
		if not is_instance_valid(obstacle) or obstacle.is_queued_for_deletion(): continue
		if obstacle.global_position.distance_to(ARENA) > CLEAR_RADIUS: continue
		obstacle.get_parent().queue_free()
		cleared += 1
	await frames(3)
	return cleared


func _build_props(offsets: Array, factor := PROP_SCALE, index := ROCK) -> void:
	for offset: Vector2 in offsets:
		var nodes: Array[Node] = []
		ground._make_solid(ground._placement("prop", index, ARENA + offset, factor, false), nodes)
		for node in nodes: props.append(node)
	await frames(1)


func _build_entries(entries: Array[Dictionary]) -> void:
	var center := _entries_center(entries)
	for entry in entries:
		var nodes: Array[Node] = []
		ground._make_solid(ground._placement("prop", int(entry.index),
			ARENA + (Vector2(entry.point) - center), PROP_SCALE, bool(entry.flip)), nodes)
		for node in nodes: props.append(node)
	await frames(1)


func _entries_center(entries: Array[Dictionary]) -> Vector2:
	var center := Vector2.ZERO
	for entry in entries: center += Vector2(entry.point)
	return center / maxf(float(entries.size()), 1.0)


func _clear_props() -> void:
	for node in props:
		if is_instance_valid(node): node.free()
	props.clear()
	await frames(2)


func _clear_enemies() -> void:
	for enemy in EnemyRegistry.get_registered_enemies().duplicate():
		if is_instance_valid(enemy): enemy.free()


# --- one trial ---------------------------------------------------------------

func _trial(label: String, enemy_at: Vector2, player_at: Vector2, ticks_limit := TRIAL_TICKS,
		early_exit := true, contact_required := false) -> void:
	var goal := ARENA + player_at
	battle.player.global_position = goal
	battle.player._invincibility_timer = 3600.0
	_clear_enemies()
	await frames(2)
	var enemy := battle.wave_manager.spawn_enemy(ID, ARENA + enemy_at)
	if enemy == null:
		report.append({"trial": label, "error": "spawn_failed"})
		print("TRIAL ", JSON.stringify(report.back()))
		return
	var start_distance := enemy.global_position.distance_to(goal)
	var positions := PackedVector2Array([enemy.global_position])
	var velocities := PackedVector2Array([Vector2.ZERO])
	var escape_frames := PackedByteArray([0])
	var hits: Dictionary = {}
	var ticks := 0
	var reached := false
	for tick in ticks_limit:
		await get_tree().physics_frame
		ticks += 1
		if not is_instance_valid(enemy) or not enemy.alive: break
		var here := enemy.global_position
		positions.append(here)
		velocities.append(enemy.velocity)
		# Mirror Route's own escape test without touching its cached state.
		var escape := BattleTerrainObstacle.outside_point(enemy._terrain_route.bounds, here)
		escape_frames.append(0 if here.is_equal_approx(escape) else 1)
		for index in enemy.get_slide_collision_count():
			var collision := enemy.get_slide_collision(index)
			var collider := collision.get_collider() if collision != null else null
			if collider is BattleTerrainObstacle:
				var rect := (collider as BattleTerrainObstacle).global_transform * (collider as BattleTerrainObstacle).footprint
				var key := _fmt(rect.get_center() - ARENA)
				hits[key] = int(hits.get(key, 0)) + 1
		reached = enemy._is_touching_player() if contact_required else here.distance_to(goal) <= REACH_DISTANCE
		if reached: break
		if not early_exit or positions.size() <= STALL_MIN_TICKS: continue
		if here.distance_to(positions[positions.size() - STALL_WINDOW]) < STALL_DISTANCE: break
	var last := positions[-1]
	var min_distance := INF
	for index in positions.size():
		min_distance = minf(min_distance, positions[index].distance_to(goal))
	var tail_start := maxi(0, positions.size() - STALL_WINDOW)
	var tail_net := last.distance_to(positions[tail_start])
	# The pin is positional, not a decision: judge it on the last 2.5 s only.
	var stalled := (not reached) and tail_net < STALL_DISTANCE and positions.size() > STALL_WINDOW
	var tail_path := 0.0
	var reversals := 0
	var tail_escape := 0
	var cells: Dictionary = {}
	var previous_step := Vector2.ZERO
	for index in range(tail_start + 1, positions.size()):
		var step := positions[index] - positions[index - 1]
		tail_path += step.length()
		if previous_step != Vector2.ZERO and step.dot(previous_step) < 0.0: reversals += 1
		previous_step = step
		tail_escape += escape_frames[index]
		cells[Vector2i(positions[index].round())] = true
	# Last 12 physics frames: position, commanded speed and whether Route took
	# its "get out of the inflated footprint" branch on that frame.
	var flicker: Array = []
	for index in range(maxi(0, positions.size() - 12), positions.size()):
		flicker.append("%d,%d v=%d,%d esc=%d" % [roundi(positions[index].x - ARENA.x),
			roundi(positions[index].y - ARENA.y), roundi(velocities[index].x), roundi(velocities[index].y),
			escape_frames[index]])
	var record := {
		"trial": label,
		"enemy_at": _fmt(enemy_at),
		"player_at": _fmt(player_at),
		"start_distance": snappedf(start_distance, 0.1),
		"end_distance": snappedf(last.distance_to(goal), 0.1),
		"min_distance": snappedf(min_distance, 0.1),
		"tail_net": snappedf(tail_net, 0.1),
		"tail_path": snappedf(tail_path, 0.1),
		"ticks": ticks,
		"stalled": stalled,
		"reached": reached,
		"timeout": (not reached) and (not stalled),
		"stuck": (not reached) and stalled,
		"end_at": _fmt(last - ARENA),
		"speed": snappedf(enemy.velocity.length(), 0.1),
		"reversals": reversals,
		"escape_frames": tail_escape,
		"unique_cells": cells.size(),
		"route_has_obstacle": enemy._terrain_route.obstacle != null,
		"route_points": enemy._terrain_route.points.size(),
		"route_bounds": _rect(enemy._terrain_route.bounds),
		"inside_route_bounds": enemy._terrain_route.bounds.has_point(last),
		"blocker": _nearest_obstacle(last),
		"hit_counts": hits,
		"field": _nearby_footprints(last, 520.0),
		"flicker": flicker,
		"trace": _trace(positions, goal),
	}
	report.append(record)
	print("TRIAL ", JSON.stringify(record))
	last_end = last - ARENA
	_clear_enemies()


## Same steering, no collisions: shows whether the loop lives in Route itself.
func _steer_probe(label: String, from_at: Vector2, player_at: Vector2) -> void:
	battle.player.global_position = ARENA + player_at
	var goal := battle.player.global_position
	_clear_enemies()
	var enemy := battle.wave_manager.spawn_enemy(ID, ARENA + from_at)
	if enemy == null: return
	enemy.set_physics_process(false)
	var positions := PackedVector2Array([enemy.global_position])
	var min_distance := INF
	var reversals := 0
	var previous := Vector2.ZERO
	for step in 900:
		var direction := enemy._chase_direction(goal)
		enemy.global_position += direction * (60.0 / 60.0)
		if previous != Vector2.ZERO and direction.dot(previous) < 0.0: reversals += 1
		previous = direction
		positions.append(enemy.global_position)
		min_distance = minf(min_distance, enemy.global_position.distance_to(goal))
		if enemy.global_position.distance_to(goal) <= REACH_DISTANCE: break
	var record := {
		"probe": label,
		"from": _fmt(from_at),
		"player_at": _fmt(player_at),
		"end_distance": snappedf(enemy.global_position.distance_to(goal), 0.1),
		"min_distance": snappedf(min_distance, 0.1),
		"steps": positions.size() - 1,
		"steer_reversals": reversals,
		"reached": enemy.global_position.distance_to(goal) <= REACH_DISTANCE,
		"end_at": _fmt(enemy.global_position - ARENA),
		"trace": _trace(positions, goal),
	}
	report.append(record)
	print("STEER_PROBE ", JSON.stringify(record))
	_clear_enemies()


func _nearest_obstacle(point: Vector2) -> Dictionary:
	var best := INF
	var found := {}
	for obstacle in BattleTerrainObstacle.active:
		if not is_instance_valid(obstacle): continue
		var rect := obstacle.global_transform * obstacle.footprint
		var gap := point.distance_to(point.clamp(rect.position, rect.end))
		if gap < best:
			best = gap
			found = {"gap": snappedf(gap, 0.1), "at": _fmt(rect.get_center() - ARENA), "size": _fmt(rect.size)}
	return found


## Footprints near the end point, so a trace can be drawn against the real field.
func _nearby_footprints(point: Vector2, radius: float) -> Array:
	var result: Array = []
	for obstacle in BattleTerrainObstacle.active:
		if not is_instance_valid(obstacle): continue
		var rect := obstacle.global_transform * obstacle.footprint
		if rect.get_center().distance_to(point) > radius: continue
		result.append("%s@%s" % [_fmt(rect.get_center() - ARENA), _fmt(rect.size)])
	return result


func _trace(positions: PackedVector2Array, goal: Vector2) -> Array:
	var result: Array = []
	for index in range(0, positions.size(), 60):
		result.append("%d:%d,%d@%d" % [index / 60, roundi(positions[index].x - ARENA.x),
			roundi(positions[index].y - ARENA.y), roundi(positions[index].distance_to(goal))])
	return result


# --- trial sets --------------------------------------------------------------

func _run_single_controls() -> void:
	# Control: one rock, straight approach. This must reach.
	await _build_props([Vector2.ZERO])
	await _trial("single_rock", Vector2(-220, 0), Vector2(200, 0))
	await _clear_props()
	# Two rocks side by side, same row.
	await _build_props([Vector2(-48, 0), Vector2(48, 0)])
	await _trial("row2", Vector2(-240, 0), Vector2(200, 0))
	await _clear_props()
	# Two rocks plus one staggered behind. The shipped cluster rows sit 26-32 px
	# apart, so the detour lane itself is obstructed.
	await _build_props([Vector2(-48, 0), Vector2(48, 0), Vector2(0, 30)])
	await _trial("row2_staggered", Vector2(-240, -10), Vector2(200, 0))
	if bool(report.back().get("stuck", false)):
		_steer_probe("row2_staggered_steer", last_end, Vector2(200, 0))
	await _clear_props()
	# Five rocks in the shipped 2-row cluster shape.
	await _build_props([Vector2(-96, 0), Vector2(0, 0), Vector2(96, 0),
		Vector2(-48, 30), Vector2(48, 30)])
	await _trial("five_2_rows", Vector2(-340, 0), Vector2(240, 0))
	await _clear_props()


func _run_production_clusters() -> void:
	var seed_value := ground._obstacle_seed_value()
	var picked: Array[Dictionary] = []
	for block_y in range(-1, 3):
		for block_x in range(-1, 3):
			var entries := ground._cluster_entries(Vector2i(block_x, block_y), seed_value)
			if entries.size() >= 3: picked.append({"key": Vector2i(block_x, block_y), "entries": entries})
			if picked.size() >= 4: break
		if picked.size() >= 4: break
	for sample in picked:
		var entries: Array[Dictionary] = sample.entries
		await _build_entries(entries)
		var center := _entries_center(entries)
		var left := INF
		var right := -INF
		for entry in entries:
			var x := Vector2(entry.point).x - center.x
			left = minf(left, x)
			right = maxf(right, x)
		if packed_cluster.is_empty():
			packed_cluster = entries.duplicate()
		var label := "cluster_%s_n%d" % [str(sample.key), entries.size()]
		await _trial(label, Vector2(left - 220.0, 0), Vector2(right + 200.0, 0), LONG_TICKS)
		if bool(report.back().get("stuck", false)):
			_steer_probe(label + "_steer", last_end, Vector2(right + 200.0, 0))
		await _clear_props()


## Same cluster, different approach lanes: how often the pin happens.
func _run_angle_sweep() -> void:
	if packed_cluster.is_empty(): return
	await _build_entries(packed_cluster)
	var center := _entries_center(packed_cluster)
	var left := INF
	var right := -INF
	for entry in packed_cluster:
		var x := Vector2(entry.point).x - center.x
		left = minf(left, x)
		right = maxf(right, x)
	for lane in [-140.0, -70.0, -35.0, 0.0, 35.0, 70.0, 140.0]:
		await _trial("sweep_lane%d" % roundi(lane),
			Vector2(left - 220.0, lane), Vector2(right + 200.0, 0.0), LONG_TICKS)
	await _clear_props()


## One 30 s run of a jamming cluster: proves the pin is permanent, not a pause.
func _run_long_confirmation() -> void:
	if packed_cluster.is_empty(): return
	await _build_entries(packed_cluster)
	var center := _entries_center(packed_cluster)
	var left := INF
	var right := -INF
	for entry in packed_cluster:
		var x := Vector2(entry.point).x - center.x
		left = minf(left, x)
		right = maxf(right, x)
	await _trial("cluster_n%d_long30s" % packed_cluster.size(),
		Vector2(left - 220.0, 0), Vector2(right + 200.0, 0), LONG_TICKS, false)
	await _clear_props()


func _summarize() -> void:
	print("REPRO_TABLE trial | start->end | min | net/path | rev | esc | stuck")
	for row in report:
		if row.has("error"):
			print("  %s ERROR" % row.trial)
			continue
		if row.has("probe"):
			print("  %-24s STEER-ONLY %5.0f steps -> end=%5.0f min=%5.0f reversals=%d reached=%s" % [
				row.probe, row.steps, row.end_distance, row.min_distance,
				row.steer_reversals, str(row.reached)])
			continue
		print("  %-24s %5.0f->%5.0f min=%5.0f net=%5.1f path=%6.1f rev=%3d esc=%3d stuck=%s" % [
			row.trial, row.start_distance, row.end_distance, row.min_distance,
			row.tail_net, row.tail_path, row.reversals, row.escape_frames, str(row.stuck)])


# --- formatting --------------------------------------------------------------

func _fmt(point: Vector2) -> String:
	return "%d,%d" % [roundi(point.x), roundi(point.y)]


func _rect(rect: Rect2) -> String:
	return "%d,%d %dx%d" % [roundi(rect.position.x - ARENA.x), roundi(rect.position.y - ARENA.y),
		roundi(rect.size.x), roundi(rect.size.y)]
