extends StaticBody2D
class_name BattleTerrainObstacle
## Streamed ground footprints, separate from combat walls and bunker barriers.
const TERRAIN_LAYER := 3
const TERRAIN_MASK := 1 << (TERRAIN_LAYER - 1)
const SCENERY_LAYER := 5
const SCENERY_MASK := 1 << (SCENERY_LAYER - 1)
static var active: Array[BattleTerrainObstacle] = []
## Bumped on every register/unregister, so a cached route can drop its plan when
## the streamed field changes underneath it (cell streaming, wave reroll).
static var revision := 0
var footprint := Rect2()

func _ready() -> void:
	var polygon := get_child(0) as CollisionPolygon2D
	if polygon != null and not polygon.polygon.is_empty():
		footprint = Rect2(polygon.polygon[0], Vector2.ZERO)
		for point in polygon.polygon: footprint = footprint.expand(point)
		footprint = polygon.transform * footprint
	active.append(self)
	revision += 1

func _exit_tree() -> void:
	active.erase(self)
	revision += 1

func routing_bounds(body: CharacterBody2D) -> Rect2:
	return _routing_bounds_for(_body_bounds(body))

static func _body_bounds(body: CharacterBody2D) -> Rect2:
	var shape := body.get_node_or_null("CollisionShape2D") as CollisionShape2D
	var body_bounds := Rect2(-16, -16, 32, 32)
	if shape != null and shape.shape != null:
		var basis := body.global_transform
		basis.origin = Vector2.ZERO
		body_bounds = (basis * shape.transform) * shape.shape.get_rect()
	return body_bounds

func _routing_bounds_for(body_bounds: Rect2) -> Rect2:
	var bounds := global_transform * footprint
	return Rect2(bounds.position - body_bounds.end, bounds.size + body_bounds.size).grow(8.0)

## Nearest point on the rectangle's outline, so a body caught inside a keep-out can
## step out instead of aiming at the centre it already occupies.
static func outside_point(bounds: Rect2, point: Vector2) -> Vector2:
	if not bounds.has_point(point): return point
	var candidates := PackedVector2Array([
		Vector2(bounds.position.x, point.y), Vector2(bounds.end.x, point.y),
		Vector2(point.x, bounds.position.y), Vector2(point.x, bounds.end.y)])
	var nearest := candidates[0]
	for candidate in candidates:
		if point.distance_squared_to(candidate) < point.distance_squared_to(nearest): nearest = candidate
	return nearest

## Local detour around the streamed footprints plus the evacuation barrier.
##
## The previous version followed the corners of the single nearest padded
## rectangle and, whenever the body sat on that rectangle's edge, alternated
## between "step out" and "follow the corner". Those two instructions cancel, so
## an enemy could hover in a 2 px box forever and never round a wall (see
## docs/main/enemy_chase_obstacle_pin_20261202.md). It also returned
## `Vector2.ZERO` when no corner route was found, which froze the body outright.
##
## This version plans over every keep-out near the straight line, walks a small
## visibility graph over their outline corners, and keeps that plan until the
## target moves, the registry changes or a waypoint stops being visible. The
## plan is one instruction, never two that cancel.
class Route:
	extends RefCounted
	## Keep-outs per plan. A wall of six or seven props fits; a whole grove is
	## cut down to the nearest ones, whose outline still bounds the detour.
	const MAX_RECTS := 10
	## Only keep-outs this close to the straight line can matter. Anything wider
	## costs corner nodes without changing the detour.
	const CORRIDOR := 120.0
	## Corner waypoints sit this far outside the keep-out, so following the plan
	## never re-enters the rectangle it is dodging.
	const CLEARANCE := 8.0
	## The target can stand close to a prop, so approach the edge more closely
	## than when rounding a corner.
	const EDGE_MARGIN := 2.0
	## Replan when the target moved this far; a chasing player past 170 px/s
	## crosses it about five times a second.
	const REFRESH_DISTANCE := 32.0
	## Backstop replan for a parked target, staggered per body, so 36 bodies plan
	## on different frames instead of stacking on one.
	const CADENCE := 12
	## Cheap prefilter: an obstacle whose base is beyond the segment's bounds by
	## more than this cannot reach it (largest footprint is 96x40 at 2x).
	const REACH := 260.0

	## Diagnostics: the keep-out the body must deal with first. Tests and the
	## chase reproduction scene read these.
	var obstacle: BattleTerrainObstacle
	var bounds := Rect2()
	var target := Vector2(INF, INF)
	var points := PackedVector2Array()

	var _rects: Array[Rect2] = []
	var _owners: Array[BattleTerrainObstacle] = []
	var _gaps: Array[float] = []
	var _grown: Array[Rect2] = []
	var _insets: Array[Rect2] = []
	var _nodes: Array[Vector2] = []
	var _best := PackedFloat32Array()
	var _previous := PackedInt32Array()
	var _done := PackedByteArray()
	var _escape := Vector2(INF, INF)
	var _escape_direction := Vector2.ZERO
	var _last_escape_position := Vector2.ZERO
	var _projected_finish := false
	var _clear := false
	var _revision := -1
	var _calls := 0
	var _phase := -1

	func direction(body: CharacterBody2D, destination: Vector2) -> Vector2:
		var start := body.global_position
		if _phase < 0: _phase = int(body.get_instance_id()) % CADENCE
		var tick := _calls
		_calls = (_calls + 1) % CADENCE
		if _escape.is_finite() and BattleTerrainObstacle.revision == _revision \
				and (_escape - start).dot(_escape_direction) > 0.5:
			if (tick + _phase) % CADENCE != 0:
				return start.direction_to(_escape)
			if (start - _last_escape_position).dot(_escape_direction) > 1.0:
				_last_escape_position = start
				return start.direction_to(_escape)
		if (_clear or not points.is_empty()) \
				and BattleTerrainObstacle.revision == _revision \
				and target.distance_squared_to(destination) < REFRESH_DISTANCE * REFRESH_DISTANCE \
				and (tick + _phase) % CADENCE != 0:
			return start.direction_to(destination) if _clear else _follow(start, destination)
		return _rebuild(body, start, destination)

	func _rebuild(body: CharacterBody2D, start: Vector2, destination: Vector2) -> Vector2:
		target = destination
		_revision = BattleTerrainObstacle.revision
		_rects.clear()
		_owners.clear()
		_gaps.clear()
		points.clear()
		_clear = false
		_escape = Vector2(INF, INF)
		_projected_finish = false
		obstacle = null
		bounds = Rect2()
		var body_bounds := BattleTerrainObstacle._body_bounds(body)
		var viewport := body.get_viewport()
		# One AABB test rejects most of the streamed field before the transform
		# multiply that builds a keep-out rectangle.
		var reach := Rect2(start, Vector2.ZERO).expand(destination).grow(REACH)
		var nearest := INF
		for candidate in BattleTerrainObstacle.active:
			if not is_instance_valid(candidate) or candidate.is_queued_for_deletion(): continue
			if candidate.get_viewport() != viewport or not reach.has_point(candidate.global_position): continue
			var area := candidate._routing_bounds_for(body_bounds)
			if area.has_point(start):
				var gap := start.distance_squared_to(area.get_center())
				if gap < nearest:
					nearest = gap
					bounds = area
					obstacle = candidate
				_keep(area, -1.0, candidate)
				continue
			# Keep every keep-out near the straight line, not only the ones the
			# line crosses: the detour walks beside its neighbours.
			var corridor := -1.0 if area.has_point(destination) else _segment_gap(area, start, destination)
			if corridor > CORRIDOR: continue
			_keep(area, corridor, candidate)
		# The barrier is one more keep-out, and it sorts first: enemies route
		# around it with the same plan instead of a second, independent router.
		var bunker := EvacuationBunker.current
		if is_instance_valid(bunker):
			var barrier := bunker.routing_bounds(body)
			if barrier.has_point(start):
				var barrier_gap := start.distance_squared_to(barrier.get_center())
				if barrier_gap < nearest:
					nearest = barrier_gap
					bounds = barrier
					obstacle = null
			_keep(barrier, -2.0, null)
		if nearest < INF:
			# Going through the nearest edge of a single rectangle can send the
			# body back into a neighbour. Commit to a clear exit from their union.
			_escape = _outside_rects(start, CLEARANCE, body)
			_escape_direction = start.direction_to(_escape)
			_last_escape_position = start
			return _escape_direction
		if _rects.is_empty():
			_clear = true
			return start.direction_to(destination)
		obstacle = _owners[0]
		bounds = _rects[0]
		var finish := destination
		for rect in _rects:
			if not rect.has_point(destination): continue
			# Aim for the edge next to the target instead of the nearest corner.
			finish = _outside_rects(destination, EDGE_MARGIN)
			break
		points = _plan(start, finish)
		_projected_finish = finish != destination and not points.is_empty() and points[-1] == finish
		return _follow(start, destination)

	## Find the nearest cardinal exit from overlapping rectangles. A ray extends
	## past each padded rectangle it ends inside, including neighbours of the
	## original one. Each extension moves strictly forward along the ray.
	func _outside_rects(point: Vector2, margin: float, body: CharacterBody2D = null) -> Vector2:
		var nearest := point
		var distance := INF
		var clear_exit := point
		var clear_distance := INF
		for axis in 2:
			for side in [-1.0, 1.0]:
				var exit := point
				for _sweep in _rects.size():
					var previous := exit
					for rect in _rects:
						var padded := rect.grow(margin)
						if not padded.has_point(exit): continue
						exit[axis] = (padded.position[axis] if side < 0.0 else padded.end[axis]) + side * 0.5
					if exit == previous: break
				var gap := absf(exit[axis] - point[axis])
				if gap < distance:
					distance = gap
					nearest = exit
				if body != null and gap < clear_distance and not body.test_move(body.global_transform, exit - point):
					clear_distance = gap
					clear_exit = exit
		if clear_distance < INF: return clear_exit
		return nearest

	## Fixed-size sorted insert: the nearest MAX_RECTS keep-outs, closest first.
	func _keep(area: Rect2, gap: float, candidate: BattleTerrainObstacle) -> void:
		if _rects.size() >= MAX_RECTS and gap >= _gaps[_rects.size() - 1]: return
		var at := _gaps.size()
		while at > 0 and _gaps[at - 1] > gap: at -= 1
		_gaps.insert(at, gap)
		_rects.insert(at, area)
		_owners.insert(at, candidate)
		if _rects.size() > MAX_RECTS:
			var last := _rects.size() - 1
			_gaps.remove_at(last)
			_rects.remove_at(last)
			_owners.remove_at(last)

	## Distance from the straight line to the keep-out (0 when it crosses).
	func _segment_gap(area: Rect2, start: Vector2, destination: Vector2) -> float:
		var motion := destination - start
		var length_squared := motion.length_squared()
		var t := 0.0
		if length_squared > 0.0001:
			t = clampf((area.get_center() - start).dot(motion) / length_squared, 0.0, 1.0)
		return maxf(0.0, area.get_center().distance_to(start + motion * t) - area.size.length() * 0.5)

	func _follow(start: Vector2, destination: Vector2) -> Vector2:
		# Skip a waypoint as soon as the one after it is directly reachable.
		while points.size() > 1 and not _blocked(start, points[1]):
			points.remove_at(0)
		if points.is_empty(): return start.direction_to(destination)
		if _projected_finish and points.size() == 1 and start.distance_squared_to(points[0]) <= EDGE_MARGIN * EDGE_MARGIN:
			return Vector2.ZERO
		return start.direction_to(points[0])

	## Dijkstra over outline corners only. Interior corners of a grove are
	## covered by a neighbour and dropped, so the node set stays small even when
	## the corridor holds ten keep-outs.
	func _plan(start: Vector2, finish: Vector2) -> PackedVector2Array:
		_grown.resize(_rects.size())
		_insets.resize(_rects.size())
		for index in _rects.size():
			_grown[index] = _rects[index].grow(CLEARANCE)
			_insets[index] = _rects[index].grow(-0.5)
		_nodes.clear()
		_nodes.append(start)
		_nodes.append(finish)
		for index in _rects.size():
			var grown: Rect2 = _grown[index]
			_add_corner(grown.position, index)
			_add_corner(Vector2(grown.end.x, grown.position.y), index)
			_add_corner(grown.end, index)
			_add_corner(Vector2(grown.position.x, grown.end.y), index)
		var count := _nodes.size()
		_best.resize(count)
		_best.fill(INF)
		_previous.resize(count)
		_previous.fill(-1)
		_done.resize(count)
		_done.fill(0)
		var route := PackedVector2Array()
		_best[0] = 0.0
		for step in count:
			var pick := -1
			var pick_cost := INF
			for index in count:
				if _done[index] == 0 and _best[index] < pick_cost:
					pick_cost = _best[index]
					pick = index
			if pick < 0 or pick == 1: break
			_done[pick] = 1
			for index in count:
				if _done[index] != 0 or index == pick: continue
				if _blocked(_nodes[pick], _nodes[index]): continue
				var cost := pick_cost + _nodes[pick].distance_squared_to(_nodes[index])
				if cost < _best[index]:
					_best[index] = cost
					_previous[index] = pick
		var walk := 1
		if _best[1] >= INF:
			# The destination is unreachable within this plan. Head for the
			# reachable corner nearest to it until the player or terrain changes.
			var settle := -1
			var settle_gap := INF
			for index in count:
				if _best[index] >= INF: continue
				var gap := _nodes[index].distance_squared_to(finish)
				if gap < settle_gap:
					settle_gap = gap
					settle = index
			if settle <= 0: return route
			walk = settle
		while walk > 0:
			route.append(_nodes[walk])
			walk = _previous[walk]
		route.reverse()
		return route

	## A corner is only worth a graph node when no other keep-out covers it.
	func _add_corner(corner: Vector2, owner: int) -> void:
		for index in _grown.size():
			if index == owner: continue
			if _grown[index].has_point(corner): return
		_nodes.append(corner)

	## Inlined slab test against the cached keep-outs: this runs thousands of
	## times per plan, so it avoids a helper call and a per-call `grow`.
	func _blocked(from: Vector2, to: Vector2) -> bool:
		var motion := to - from
		var parallel_x := absf(motion.x) < 0.0001
		var parallel_y := absf(motion.y) < 0.0001
		for index in _insets.size():
			var inside: Rect2 = _insets[index]
			var inside_end := inside.end
			var first := 0.0
			var last := 1.0
			if parallel_x:
				if from.x <= inside.position.x or from.x >= inside_end.x: continue
			else:
				var a := (inside.position.x - from.x) / motion.x
				var b := (inside_end.x - from.x) / motion.x
				first = maxf(first, minf(a, b))
				last = minf(last, maxf(a, b))
				if first >= last: continue
			if parallel_y:
				if from.y <= inside.position.y or from.y >= inside_end.y: continue
			else:
				var a := (inside.position.y - from.y) / motion.y
				var b := (inside_end.y - from.y) / motion.y
				first = maxf(first, minf(a, b))
				last = minf(last, maxf(a, b))
				if first >= last: continue
			return true
		return false
