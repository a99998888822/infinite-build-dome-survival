extends RefCounted
class_name AttackFootprint
## Shared ground-plane projection and swept body-contact geometry.

const ELLIPSE_RATIO := 145.0 / 220.0
const ELLIPSE_SAFE_INTERIOR_SQUARED := 0.98
static var _contacts: Dictionary = {}
static var reuse_sweep_geometry := OS.get_cmdline_user_args().has("--reuse-sweep-geometry")


static func _forget_contacts() -> void:
	_contacts.clear()


static func _track_shape(shape: Shape2D) -> void:
	if not shape.changed.is_connected(_forget_contacts):
		shape.changed.connect(_forget_contacts)


static func project(point: Vector2) -> Vector2:
	return point * Vector2(1.0, ELLIPSE_RATIO)


static func unproject(point: Vector2) -> Vector2:
	return point / Vector2(1.0, ELLIPSE_RATIO)


static func ground_direction(screen_direction: Vector2) -> Vector2:
	return unproject(screen_direction).normalized() if not screen_direction.is_zero_approx() else Vector2.RIGHT


static func ground_transform(screen_direction: Vector2, origin := Vector2.ZERO) -> Transform2D:
	var forward := ground_direction(screen_direction)
	# Rotate in the ground plane, then project. Screen Y stays the minor axis.
	return Transform2D(project(forward), project(Vector2(-forward.y, forward.x)), origin)


static func spread_direction(screen_direction: Vector2, radians: float) -> Vector2:
	return project(ground_direction(screen_direction).rotated(radians)).normalized()


static func projected_disk(radius: float) -> ConvexPolygonShape2D:
	return ellipse_shape(Vector2(radius, radius * ELLIPSE_RATIO))


static func ellipse_shape(axes: Vector2) -> ConvexPolygonShape2D:
	var shape := ConvexPolygonShape2D.new()
	var points := PackedVector2Array()
	for i in 96:
		points.append(Vector2.from_angle(TAU * i / 96.0) * axes)
	shape.points = points
	return shape


static func body_overlaps(shape: Shape2D, transform: Transform2D, enemy: EnemyController, motion := Vector2.ZERO, ellipse_axes := Vector2.ZERO) -> bool:
	if not is_instance_valid(enemy) or not enemy.is_inside_tree() or not enemy.is_alive():
		return false
	var body := enemy.get_node_or_null("CollisionShape2D") as CollisionShape2D
	if body == null or body.disabled or body.shape == null or (enemy.collision_layer & 2) == 0:
		return false
	var body_shape := body.shape
	var body_transform := body.global_transform
	if ellipse_axes.x > 0.0 and ellipse_axes.y > 0.0 and transform.x == Vector2.RIGHT and transform.y == Vector2.DOWN and motion == Vector2.ZERO:
		if body_shape is CircleShape2D or body_shape is CapsuleShape2D or body_shape is RectangleShape2D:
			var center := (body_transform.origin - transform.origin) / ellipse_axes
			if center.length_squared() < ELLIPSE_SAFE_INTERIOR_SQUARED:
				return true
	# Reject disjoint world bounds before the expensive convex shape test.
	var attack_bounds := transform * shape.get_rect()
	if not motion.is_zero_approx():
		attack_bounds = attack_bounds.merge(Rect2(attack_bounds.position + motion, attack_bounds.size))
	return _body_overlaps_edge(shape, transform, attack_bounds.grow(0.001), body_shape, body_transform, motion)


static func _body_overlaps_edge(shape: Shape2D, transform: Transform2D, padded_bounds: Rect2, body_shape: Shape2D, body_transform: Transform2D, motion: Vector2) -> bool:
	if not padded_bounds.intersects(body_transform * body_shape.get_rect(), true):
		return false
	if not motion.is_zero_approx():
		return shape.collide_with_motion(transform, motion, body_shape, body_transform, Vector2.ZERO)
	return _shapes_overlap_at_rest(shape, transform, body_shape, body_transform)


static func _shapes_overlap_at_rest(shape: Shape2D, transform: Transform2D, body_shape: Shape2D, body_transform: Transform2D) -> bool:
	# Cache geometry only. Repeated area procs still resolve live health,
	# status, damage callbacks and RNG for every original hit.
	_track_shape(shape)
	_track_shape(body_shape)
	# Collision is invariant under a common translation. Dense waves repeatedly
	# test identical collider shapes at the same offset from different impacts.
	# Retain both bases (including scale/skew); only remove the shared origin.
	var local_attack := transform
	var local_body := body_transform
	local_body.origin -= local_attack.origin
	local_attack.origin = Vector2.ZERO
	var key := [shape.get_instance_id(), local_attack, body_shape.get_instance_id(), local_body]
	if _contacts.has(key): return _contacts[key]
	var result := shape.collide(transform, body_shape, body_transform)
	if _contacts.size() >= 4096: _contacts.clear()
	_contacts[key] = result
	return result


static func body_entry_fraction(shape: Shape2D, transform: Transform2D, motion: Vector2, enemy: EnemyController) -> float:
	if reuse_sweep_geometry:
		return _body_entry_fraction_prepared(shape, transform, motion, enemy)
	if body_overlaps(shape, transform, enemy): return 0.0
	if not body_overlaps(shape, transform, enemy, motion): return INF
	var low := 0.0
	var high := 1.0
	for i in 14:
		var middle := (low + high) * 0.5
		if body_overlaps(shape, transform, enemy, motion * middle): high = middle
		else: low = middle
	return high


static func _body_entry_fraction_prepared(shape: Shape2D, transform: Transform2D, motion: Vector2, enemy: EnemyController) -> float:
	if not is_instance_valid(enemy) or not enemy.is_inside_tree() or not enemy.is_alive():
		return INF
	var body := enemy.get_node_or_null("CollisionShape2D") as CollisionShape2D
	if body == null or body.disabled or body.shape == null or (enemy.collision_layer & 2) == 0:
		return INF
	var body_shape := body.shape
	var body_transform := body.global_transform
	var body_bounds := body_transform * body_shape.get_rect()
	var attack_bounds := transform * shape.get_rect()
	if attack_bounds.grow(0.001).intersects(body_bounds, true) and _shapes_overlap_at_rest(shape, transform, body_shape, body_transform):
		return 0.0
	if motion.is_zero_approx() or not _prepared_sweep_hits(shape, transform, attack_bounds, motion, body_shape, body_transform, body_bounds):
		return INF
	var low := 0.0
	var high := 1.0
	for iteration in 14:
		var middle := (low + high) * 0.5
		if _prepared_sweep_hits(shape, transform, attack_bounds, motion * middle, body_shape, body_transform, body_bounds):
			high = middle
		else:
			low = middle
	return high


static func _prepared_sweep_hits(shape: Shape2D, transform: Transform2D, bounds: Rect2, motion: Vector2, body_shape: Shape2D, body_transform: Transform2D, body_bounds: Rect2) -> bool:
	if motion.is_zero_approx():
		return bounds.grow(0.001).intersects(body_bounds, true) and _shapes_overlap_at_rest(shape, transform, body_shape, body_transform)
	var swept_bounds := bounds.merge(Rect2(bounds.position + motion, bounds.size)).grow(0.001)
	return swept_bounds.intersects(body_bounds, true) and shape.collide_with_motion(transform, motion, body_shape, body_transform, Vector2.ZERO)
