extends RefCounted
## Preserve physics membership and ordering; center queries use the spatial index.
const DIAGNOSTICS = preload("res://scripts/battle/combat_diagnostics.gd")
const MAX_QUERIES := 256
static var cache_enabled := true
static var _frame := -1
static var _physics_frame := -1
static var _revision := -1
static var _spatial_revision := -1
static var _queries: Dictionary = {}
static var audit_ice_queries := false
static var _ice_audit_frame := Vector3i(-1, -1, -1)
static var _ice_audit_keys: Dictionary = {}

static func radius_candidates(origin: Vector2, radius: float) -> Dictionary:
	var started := DIAGNOSTICS.begin()
	var phase := DIAGNOSTICS.begin_impact_phase()
	DIAGNOSTICS.count(&"radius_queries")
	var spatial := EnemyRegistry.sync_spatial_revision()
	var frame := Engine.get_process_frames()
	var physics_frame := Engine.get_physics_frames()
	if frame != _frame or physics_frame != _physics_frame or _revision != EnemyRegistry.revision or spatial != _spatial_revision:
		_queries.clear()
		_frame = frame
		_physics_frame = physics_frame
		_revision = EnemyRegistry.revision
		_spatial_revision = spatial
	var key := [origin, radius]
	if cache_enabled and _queries.has(key):
		DIAGNOSTICS.count(&"radius_cache_hits")
		DIAGNOSTICS.finish_impact_phase("radius_query", phase)
		DIAGNOSTICS.finish(&"radius_queries", started)
		return _queries[key]
	var indices := PackedInt32Array()
	var distances := PackedFloat64Array()
	var registry := EnemyRegistry.get_registered_enemies()
	var radius_squared := radius * radius
	var candidates := EnemyRegistry.candidates_in_radius(origin, radius)
	DIAGNOSTICS.count(&"radius_candidates", candidates.size())
	for index in candidates:
		var enemy := registry[index] as EnemyController
		if not is_instance_valid(enemy): continue
		var distance := origin.distance_squared_to(enemy.global_position)
		if distance > radius_squared: continue
		indices.append(index)
		distances.append(distance)
	_spatial_revision = EnemyRegistry.spatial_revision
	var result := {"indices": indices, "distances": distances}
	if cache_enabled and _queries.size() < MAX_QUERIES: _queries[key] = result
	DIAGNOSTICS.finish_impact_phase("radius_query", phase)
	DIAGNOSTICS.finish(&"radius_queries", started)
	return result

## Engine physics may have unflushed transforms, offset shapes or disabled bodies.
## Keep each query fresh rather than reusing stale physics hits.
static func intersect_shape(world: World2D, query: PhysicsShapeQueryParameters2D, limit: int, kind: StringName) -> Array[Dictionary]:
	var started := DIAGNOSTICS.begin()
	var phase := DIAGNOSTICS.begin_impact_phase()
	var results := world.direct_space_state.intersect_shape(query, limit)
	if phase > 0:
		DIAGNOSTICS.finish_impact_phase("shape_query." + str(kind), phase)
	if DIAGNOSTICS.enabled:
		if audit_ice_queries and kind == &"ice":
			_audit_ice_query(world, query, limit)
		DIAGNOSTICS.count(&"shape_queries")
		DIAGNOSTICS.count(kind)
		DIAGNOSTICS.count(&"shape_candidates", results.size())
		DIAGNOSTICS.finish(&"shape_queries", started)
	return results


static func _audit_ice_query(world: World2D, query: PhysicsShapeQueryParameters2D, limit: int) -> void:
	var frame := Vector3i(Engine.get_physics_frames(), Engine.get_process_frames(), int(Engine.is_in_physics_frame()))
	if frame != _ice_audit_frame:
		_ice_audit_frame = frame
		_ice_audit_keys.clear()
	var key := [world.space, query.shape_rid, query.transform, query.exclude, limit]
	DIAGNOSTICS.count(&"ice_audit_queries")
	if _ice_audit_keys.has(key):
		DIAGNOSTICS.count(&"ice_audit_duplicates")
	else:
		_ice_audit_keys[key] = true
