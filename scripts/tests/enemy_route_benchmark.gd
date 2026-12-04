extends "res://scripts/tests/enemy_chase_stuck_repro.gd"
## Cost benchmark for the chase route, against the real streamed obstacle field.
##
## Reuses the reproduction harness (production battle, real prop geometry) but
## keeps the field instead of clearing it, then times:
##   scan_all_obstacles   the per-query scan every implementation must pay,
##   scan_prefiltered     the same scan behind the segment-AABB prefilter,
##   route_sparse_*       shipped Route, ordinary chase (the plan is cached),
##   route_dense_*        shipped Route, but every body chases across the whole
##                        field, so each plan gathers the corridor maximum.
## Frame projections use the shipped crowd cap (BattleDifficulty.ENEMY_LIMIT=36)
## and the 120-body stress fixture.
## Usage: --headless --path . --scene res://scenes/tests/enemy_route_benchmark.tscn

const ITERATIONS := 120
const SAMPLE_POINTS := 144
const BODIES := 120
const PREFILTER_REACH := 260.0

var bodies: Array[CharacterBody2D] = []
var rows: Array[Dictionary] = []
var body_bounds := Rect2()


func _tag() -> String:
	return "ENEMY_ROUTE_BENCH"


# Keep the production field: this benchmark measures routing against it.
func _clear_terrain() -> int:
	await frames(1)
	return 0


func _trial_sets() -> void:
	await _benchmark()


func _summarize() -> void:
	print("BENCH_TABLE case | usec/query | 36 enemies | 120 enemies")
	for row in rows:
		print("  %-26s %8.2f us  %7.3f ms  %7.3f ms" % [
			row.name, row.usec, row.usec * 36.0 / 1000.0, row.usec * 120.0 / 1000.0])


func _benchmark() -> void:
	print("BENCH_SETUP active_obstacles=%d arena=%s" % [BattleTerrainObstacle.active.size(), _fmt(ARENA)])
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261202
	var starts: Array[Vector2] = []
	for index in SAMPLE_POINTS:
		starts.append(ARENA + Vector2(rng.randf_range(-900.0, 900.0), rng.randf_range(-650.0, 650.0)))
	_build_bodies(starts)
	body_bounds = BattleTerrainObstacle._body_bounds(bodies[0])
	_scan_case(false)
	_scan_case(true)
	_route_case(false, false)
	_route_case(false, true)
	_route_case(true, false)
	_route_case(true, true)
	for body in bodies: body.free()


func _build_bodies(starts: Array[Vector2]) -> void:
	for index in BODIES:
		var body := CharacterBody2D.new()
		var shape := CollisionShape2D.new()
		shape.name = "CollisionShape2D"
		var capsule := CapsuleShape2D.new()
		capsule.radius = 13.2
		capsule.height = 60.0
		shape.shape = capsule
		shape.rotation = PI * 0.5
		body.add_child(shape)
		ground.roots.add_child(body)
		body.global_position = starts[index % starts.size()]
		bodies.append(body)
	print("BENCH_BODIES %d" % bodies.size())


func _append(label: String, iterations: int, usec: int) -> void:
	rows.append({"name": label, "usec": snappedf(float(usec) / float(bodies.size() * iterations), 0.01)})


func _scan_case(prefilter: bool) -> void:
	var begin := Time.get_ticks_usec()
	var blocking := 0
	for pass_index in ITERATIONS:
		for index in bodies.size():
			var start := bodies[index].global_position
			var destination := _target(index, pass_index, false, false)
			var reach := Rect2(start, Vector2.ZERO).expand(destination).grow(PREFILTER_REACH)
			for candidate in BattleTerrainObstacle.active:
				if not is_instance_valid(candidate): continue
				if candidate.is_queued_for_deletion(): continue
				if prefilter and not reach.has_point(candidate.global_position): continue
				var area := candidate._routing_bounds_for(body_bounds)
				if BattleTerrainObstacle.crosses(area, start, destination): blocking += 1
	_append("scan_%s" % ("prefiltered" if prefilter else "all_obstacles"), ITERATIONS,
		Time.get_ticks_usec() - begin)
	if not prefilter:
		print("BENCH_SCAN blocking rects per query: %.2f of %d active" % [
			float(blocking) / float(bodies.size() * ITERATIONS), BattleTerrainObstacle.active.size()])


func _route_case(dense: bool, jumping: bool) -> void:
	var routes: Array = []
	for index in bodies.size(): routes.append(BattleTerrainObstacle.Route.new())
	for pass_index in 2:
		for index in bodies.size():
			routes[index].direction(bodies[index], _target(index, pass_index, dense, jumping))
	var begin := Time.get_ticks_usec()
	for pass_index in ITERATIONS:
		for index in bodies.size():
			routes[index].direction(bodies[index], _target(index, pass_index, dense, jumping))
	_append("route_%s_%s" % ["dense" if dense else "sparse", "jump" if jumping else "walk"], ITERATIONS,
		Time.get_ticks_usec() - begin)


## Ordinary chase targets move 1-2 px per frame. `jumping` moves them far enough
## to defeat the distance guard every query; `dense` aims each body at the far
## side of the field, so the corridor gathers its maximum number of keep-outs.
func _target(index: int, pass_index: int, dense: bool, jumping: bool) -> Vector2:
	var angle := float(index) * 2.399963
	if dense:
		var from := Vector2.from_angle(angle) * (140.0 + float(index % 9) * 40.0)
		if jumping: return ARENA - from + Vector2.from_angle(angle + pass_index * 0.37) * 40.0
		return ARENA - from + Vector2(sin(float(pass_index) * 0.11) * 2.0, cos(float(pass_index) * 0.11) * 2.0)
	if jumping:
		return ARENA + Vector2.from_angle(angle + float(pass_index) * 0.37) * (520.0 + float(pass_index % 7) * 60.0)
	var spot := Vector2.from_angle(angle) * (120.0 + float(index % 11) * 37.0)
	return ARENA + spot + Vector2(sin(float(pass_index) * 0.11) * 2.0, cos(float(pass_index) * 0.11) * 2.0)
