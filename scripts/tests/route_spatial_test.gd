extends Node2D
## Chase routing invariants against live terrain footprints.
##
## This file used to compare the live `Route` against a frozen copy of the older
## implementation, field by field. Routing is now a multi-rectangle plan with a
## cache, so parity with the old code is no longer the goal. What must hold:
##
##   1. a query always produces motion (the old code could return Vector2.ZERO),
##   2. following the plan with no collisions at all actually arrives, which is
##      the case that pinned enemies in front of a wall (see
##      docs/main/enemy_chase_obstacle_pin_20261202.md),
##   3. a parked body and target keep one direction instead of alternating,
##   4. streamed props leaving the registry invalidate the cache without
##      freezing the body,
##   5. the query stays cheap (--benchmark / --report=<json>).

const ROCK_SIZE := Vector2(64, 32)
const STEP_LIMIT := 2000
var checks := 0
var failures := 0
var host: Node2D
var body: CharacterBody2D
var shape: CollisionShape2D
var rocks: Array[BattleTerrainObstacle] = []


func _ready() -> void:
	run.call_deferred()


func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("FAIL " + message)


func make_rock(at: Vector2, size: Vector2, parent: Node = null) -> BattleTerrainObstacle:
	var obstacle := BattleTerrainObstacle.new()
	var polygon := CollisionPolygon2D.new()
	var half := size * 0.5
	polygon.polygon = PackedVector2Array([Vector2(-half.x, -half.y), Vector2(half.x, -half.y),
		Vector2(half.x, half.y), Vector2(-half.x, half.y)])
	obstacle.add_child(polygon)
	obstacle.position = at
	(parent if parent != null else host).add_child(obstacle)
	return obstacle


func build(offsets: Array) -> void:
	clear_rocks()
	for offset: Vector2 in offsets: rocks.append(make_rock(offset, ROCK_SIZE))


func clear_rocks() -> void:
	for obstacle in rocks:
		if is_instance_valid(obstacle): obstacle.free()
	rocks.clear()


func run() -> void:
	seed(20261202)
	host = Node2D.new()
	add_child(host)
	body = CharacterBody2D.new()
	shape = CollisionShape2D.new()
	shape.name = "CollisionShape2D"
	var capsule := CapsuleShape2D.new()
	capsule.radius = 13.2
	capsule.height = 60.0
	shape.shape = capsule
	shape.rotation = PI * 0.5
	body.add_child(shape)
	host.add_child(body)
	body.global_position = Vector2(0, 400)
	# 1) Nothing streamed: a straight line, cached as such.
	var route := BattleTerrainObstacle.Route.new()
	check(route.direction(body, Vector2.ZERO).is_equal_approx(Vector2.UP), "empty field heads straight at the target")
	check(route.points.is_empty(), "empty field caches the clear verdict")
	# 2) The geometries that pinned enemies before the fix.
	arrival_case("single rock", [Vector2.ZERO], Vector2(0, -260), Vector2(0, 180))
	arrival_case("two rocks", [Vector2(-48, 0), Vector2(48, 0)], Vector2(-240, 0), Vector2(200, 0))
	arrival_case("staggered pair", [Vector2(-48, 0), Vector2(48, 0), Vector2(0, 30)], Vector2(-240, -10), Vector2(200, 0))
	arrival_case("three-wide wall", [Vector2(-60, 0), Vector2(0, 0), Vector2(60, 0)], Vector2(0, -320), Vector2(0, 160))
	arrival_case("six-wide wall", [Vector2(-180, 0), Vector2(-120, 0), Vector2(-60, 0),
		Vector2(0, 0), Vector2(60, 0), Vector2(120, 0), Vector2(180, 0)], Vector2(0, -320), Vector2(0, 160))
	# 3) A parked body and target must not alternate between two targets.
	stability_case("parked in front of a wall", [Vector2(-60, 0), Vector2(0, 0), Vector2(60, 0)],
		Vector2(0, -320), Vector2(0, 160))
	stability_case("parked beside a rock", [Vector2.ZERO], Vector2(-80, -60), Vector2(400, -60))
	# 4) Streaming invalidates the cache and never freezes the body.
	build([Vector2(0, 0)])
	body.global_position = Vector2(0, -220)
	var before_revision := BattleTerrainObstacle.revision
	var planned := route.direction(body, Vector2(0, 220))
	check(planned.length() > 0.5, "a blocked field still returns motion")
	var retired: BattleTerrainObstacle = rocks.pop_back()
	retired.free()
	check(BattleTerrainObstacle.revision > before_revision, "registry revision tracks a retired prop")
	check(route.direction(body, Vector2(0, 220)).is_equal_approx(Vector2.DOWN), "retiring the blocker resumes a straight line")
	# 5) Mutating bodies and props must not produce an empty plan.
	mutation_checks(route)
	clear_rocks()
	body.global_position = Vector2(0, 0)
	check(route.direction(body, Vector2(500, 0)).is_equal_approx(Vector2.RIGHT), "unloaded terrain resumes a straight line")
	check(route.points.is_empty(), "unloaded terrain clears the cached plan")
	check(BattleTerrainObstacle.active.is_empty(), "registry cleanup")
	if "--benchmark" in OS.get_cmdline_user_args(): benchmark()
	host.free()
	print("ROUTE_INVARIANTS checks=", checks, " failures=", failures)
	get_tree().quit(0 if failures == 0 else 1)


## Follows the plan with no physics at all: the route alone has to arrive.
func arrival_case(label: String, offsets: Array, from: Vector2, to: Vector2) -> void:
	build(offsets)
	body.global_position = from
	var route := BattleTerrainObstacle.Route.new()
	var point := from
	var arrived := false
	var empty_directions := 0
	for step in STEP_LIMIT:
		body.global_position = point
		var direction := route.direction(body, to)

		if direction.length() < 0.5:
			empty_directions += 1
			break
		point += direction
		if point.distance_to(to) <= 24.0:
			arrived = true
			break

	check(empty_directions == 0, label + " never returns an empty direction")
	check(arrived, label + " is walked around and reached without collisions")


## A body that does not move must not make the plan flip between two sides: the
## old implementation reversed 21 times in 2.5 s while standing still.
func stability_case(label: String, offsets: Array, at: Vector2, to: Vector2) -> void:
	build(offsets)
	body.global_position = at
	var route := BattleTerrainObstacle.Route.new()
	var previous := route.direction(body, to)
	var reversals := 0
	for step in 240:
		var direction := route.direction(body, to)
		if direction.dot(previous) < 0.0: reversals += 1
		previous = direction
	check(reversals == 0, label + " holds one direction while parked, reversals=" + str(reversals))


## Body scale, shape and prop transforms change under the route every frame in a
## real wave. None of it may collapse the plan.
func mutation_checks(route: BattleTerrainObstacle.Route) -> void:
	build([Vector2.ZERO, Vector2(120, 40), Vector2(-120, -40)])
	var empty_directions := 0
	for step in 360:
		if step % 60 == 0:
			match (step / 60) % 3:
				0: shape.shape = CircleShape2D.new()
				1: shape.shape = CapsuleShape2D.new()
				2: shape.shape = RectangleShape2D.new()
		shape.position = Vector2(step % 5, -3)
		shape.scale = Vector2(0.75 + (step % 3) * 0.5, 1.5)
		shape.rotation = step * 0.02
		body.rotation = step * 0.01
		body.scale = Vector2(-1.2, 0.8) if step % 4 == 0 else Vector2.ONE
		body.global_position = Vector2.from_angle(step * 0.03) * (80 if step % 7 == 0 else 450)
		rocks[step % rocks.size()].rotation += 0.04
		rocks[step % rocks.size()].scale = Vector2(-0.8, 1.2) if step % 2 == 0 else Vector2.ONE
		if step == 210: shape.shape = null
		var destination := Vector2.from_angle(step * 0.04 + PI) * 520
		if route.direction(body, destination).length() < 0.5: empty_directions += 1
	check(empty_directions == 0, "mutating bodies and props still plan a direction")


## Throughput only. Each repetition prices one query for 48/72/96 separate routes.
func benchmark() -> void:
	clear_rocks()
	for at in [Vector2(-350, -100), Vector2(60, 0), Vector2(280, 160)]:
		rocks.append(make_rock(at, Vector2(65, 28)))
	var positions: Array[Vector2] = []
	for index in 96: positions.append(Vector2.from_angle(index * 2.399963) * (180 + (index % 16) * 28))
	var rows: Array = []
	for count in [48, 72, 96]:
		var routes: Array = []
		for index in count: routes.append(BattleTerrainObstacle.Route.new())
		for index in count:
			body.global_position = positions[index]
			routes[index].direction(body, Vector2.ZERO)
		var begin := Time.get_ticks_usec()
		for step in 180:
			var destination := Vector2.from_angle((step / 60.0) * PI * 0.5) * 180
			for index in count:
				body.global_position = positions[(index + step) % count]
				routes[index].direction(body, destination)
		rows.append({"count": count, "queries": count * 180, "usec": Time.get_ticks_usec() - begin})
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--report="):
			FileAccess.open(arg.trim_prefix("--report="), FileAccess.WRITE).store_string(JSON.stringify(rows, "\t"))
	clear_rocks()
