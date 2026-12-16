extends Node

var _registered_enemies: Array[Node] = []
var revision: int = 0
var spatial_revision: int = 0
var _built_revision := -1
var _cells: Dictionary = {}
var _parents: Dictionary = {}
var _untracked := false
var _order_revision := -1
var _registry_order: Dictionary = {}
const CELL_SIZE := 128.0
const CROWD_CELL_SIZE := 48.0
const CROWD_RADIUS := 38.0
const CROWD_NEIGHBOR_LIMIT := 8
var _crowd_frame := -1
var _crowd_cells: Dictionary = {}


func crowd_separation(enemy: Node2D) -> Vector2:
	var frame := Engine.get_physics_frames()
	if _crowd_frame != frame:
		_crowd_frame = frame
		_crowd_cells.clear()
		for member in _registered_enemies:
			if not member is EnemyController or not member.is_alive():
				continue
			var position: Vector2 = member.global_position
			var key := Vector2i((position / CROWD_CELL_SIZE).floor())
			# Store positions for a consistent snapshot throughout this step.
			if not _crowd_cells.has(key):
				_crowd_cells[key] = []
			_crowd_cells[key].append([member.get_instance_id(), position])
	var origin := enemy.global_position
	var key := Vector2i((origin / CROWD_CELL_SIZE).floor())
	var separation := Vector2.ZERO
	var neighbors := 0
	var id := enemy.get_instance_id()
	for y in range(key.y - 1, key.y + 2):
		for x in range(key.x - 1, key.x + 2):
			for entry in _crowd_cells.get(Vector2i(x, y), []):
				if entry[0] == id:
					continue
				var offset: Vector2 = origin - entry[1]
				var distance_sq := offset.length_squared()
				if distance_sq >= CROWD_RADIUS * CROWD_RADIUS:
					continue
				if distance_sq < 0.001:
					offset = Vector2.RIGHT if id > int(entry[0]) else Vector2.LEFT
					distance_sq = 1.0
				var distance := sqrt(distance_sq)
				separation += offset * ((1.0 - distance / CROWD_RADIUS) / distance)
				neighbors += 1
				if neighbors >= CROWD_NEIGHBOR_LIMIT:
					return separation.limit_length()
	return separation.limit_length()


func invalidate_spatial() -> void:
	spatial_revision += 1


func sync_spatial_revision() -> int:
	# Local enemy transforms notify synchronously. Ancestor transforms may not;
	# compare the few shared parents explicitly before using the spatial index.
	for parent in _parents:
		if not is_instance_valid(parent) or parent.get_global_transform() != _parents[parent]:
			invalidate_spatial()
			break
	if _untracked: invalidate_spatial()
	return spatial_revision


func candidates_in_radius(origin: Vector2, radius: float, sort_by_registry := true) -> PackedInt32Array:
	sync_spatial_revision()
	if _built_revision != spatial_revision:
		_cells.clear()
		_parents.clear()
		_untracked = false
		for index in _registered_enemies.size():
			var enemy := _registered_enemies[index] as Node2D
			if not is_instance_valid(enemy): continue
			var ancestor := enemy.get_parent()
			while ancestor != null and not ancestor is CanvasItem and not ancestor is CanvasLayer and not ancestor is Viewport:
				ancestor = ancestor.get_parent()
			var parent := ancestor as CanvasItem
			if parent != null: _parents[parent] = parent.get_global_transform()
			if not enemy.has_method("_spatial_tracking_marker"): _untracked = true
			var cell := Vector2i(floori(enemy.global_position.x / CELL_SIZE), floori(enemy.global_position.y / CELL_SIZE))
			if not _cells.has(cell): _cells[cell] = PackedInt32Array()
			_cells[cell].append(index)
		_built_revision = spatial_revision
	var extent := Vector2.ONE * (maxf(radius, 0.0) + 0.01)
	var low := Vector2i(((origin - extent) / CELL_SIZE).floor())
	var high := Vector2i(((origin + extent) / CELL_SIZE).floor())
	var result := PackedInt32Array()
	if (high.x - low.x + 1) * (high.y - low.y + 1) > maxi(_cells.size() * 2, 64):
		for index in _registered_enemies.size(): result.append(index)
		return result
	for y in range(low.y, high.y + 1):
		for x in range(low.x, high.x + 1):
			if _cells.has(Vector2i(x, y)): result.append_array(_cells[Vector2i(x, y)])
	# Exact tests stay in the callers. Sorting preserves registry order, ties and RNG.
	if sort_by_registry:
		result.sort()
	return result


func register_enemy(enemy: Node) -> void:
	if enemy == null or _registered_enemies.has(enemy):
		return
	_registered_enemies.append(enemy)
	revision += 1
	invalidate_spatial()


func unregister_enemy(enemy: Node) -> void:
	if enemy == null:
		return
	_registered_enemies.erase(enemy)
	revision += 1
	invalidate_spatial()


func get_registered_enemies() -> Array[Node]:
	# Return the live backing array so hot-path queries do not allocate.
	return _registered_enemies


## Read-only ordering snapshot. Membership edits replace the map, so an ongoing
## contact sort retains the same ordering even if a later hit changes membership.
func get_registry_order() -> Dictionary:
	if _order_revision != revision:
		var order: Dictionary = {}
		for index in _registered_enemies.size():
			order[_registered_enemies[index].get_instance_id()] = index
		_registry_order = order
		_order_revision = revision
	return _registry_order
