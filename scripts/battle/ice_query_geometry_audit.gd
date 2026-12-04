extends RefCounted

static var enabled := false
static var tick_offset := 0
static var steps: Dictionary[int, Dictionary] = {}
static var _scope := Vector2i(-1, -1)
static var _centers_by_space: Dictionary[int, Dictionary] = {}


static func reset() -> void:
	steps.clear()
	_centers_by_space.clear()
	_scope = Vector2i(-1, -1)


static func record_scan(rect_usec: int, classify_usec: int, candidate_count: int) -> Dictionary:
	var tick := Engine.get_physics_frames() - tick_offset
	var row: Dictionary = steps.get_or_add(tick, {
		"scans": 0, "rect_candidates": 0, "rect_usec": 0, "classify_usec": 0, "resolve_usec": 0,
		"edge_queries": 0, "edge_usec": 0, "fallback_queries": 0, "fallback_usec": 0,
		"compared_scans": 0, "geometry_reads": 0, "geometry_reuses": 0,
		"interior_mismatches": 0, "membership_mismatches": 0, "order_only_mismatches": 0,
	})
	row.scans += 1
	row.rect_candidates += candidate_count
	row.rect_usec += rect_usec
	row.classify_usec += classify_usec
	return row


static func project_interior(space: PhysicsDirectSpaceState2D, candidates: Array[Dictionary],
		origin: Vector2, axes: Vector2, row: Dictionary) -> Dictionary:
	var scope := Vector2i(Engine.get_physics_frames(), Engine.get_process_frames())
	if scope != _scope:
		_scope = scope
		_centers_by_space.clear()
	var centers: Dictionary = _centers_by_space.get_or_add(space.get_instance_id(), {})
	var interior: Dictionary = {}
	var reuses := 0
	for candidate in candidates:
		var body: RID = candidate.rid
		var center: Variant
		if centers.has(body):
			reuses += 1
			center = centers[body]
		else:
			center = _read_eligible_center(body)
			centers[body] = center
		if center is Vector2 and ((Vector2(center) - origin) / axes).length_squared() < AttackFootprint.ELLIPSE_SAFE_INTERIOR_SQUARED:
			interior[body] = true
	row.compared_scans += 1
	row.geometry_reads += candidates.size() - reuses
	row.geometry_reuses += reuses
	return interior


static func _read_eligible_center(body: RID) -> Variant:
	if PhysicsServer2D.body_get_shape_count(body) != 1:
		return null
	var shape := PhysicsServer2D.body_get_shape(body, 0)
	var kind := PhysicsServer2D.shape_get_type(shape)
	if kind != PhysicsServer2D.SHAPE_CIRCLE and kind != PhysicsServer2D.SHAPE_CAPSULE and kind != PhysicsServer2D.SHAPE_RECTANGLE:
		return null
	var pose: Transform2D = PhysicsServer2D.body_get_state(body, PhysicsServer2D.BODY_STATE_TRANSFORM)
	return pose * PhysicsServer2D.body_get_shape_transform(body, 0).origin
