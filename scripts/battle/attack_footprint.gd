extends RefCounted
class_name AttackFootprint
## Shared dimensions for active targeting and weapon contact checks.

const ELLIPSE_RATIO := 145.0 / 220.0
const FLAIL_ARC := 130.0
## The tentacle fan is wider than the flail arc and must stay convex: a sector
## whose half angle is 89 degrees still holds the origin as a single vertex.
const TENTACLE_ARC_LIMIT := 178.0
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


static func saber_outline(length: float, radius: float) -> PackedVector2Array:
	var points := PackedVector2Array()
	for side in [1.0, -1.0]:
		for i in 25:
			if side < 0 and (i == 0 or i == 24): continue
			var x := lerpf(-1.0, 1.0, float(i if side > 0 else 24 - i) / 24.0)
			points.append(Vector2(x * length * 0.5, side * radius * pow(maxf(1.0 - x * x, 0.0), 1.4)))
	return points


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
	# Reject disjoint world bounds before the expensive convex shape test. Ground
	# spells use 96 vertices and can run this once per enemy for every impact.
	# Transform both rectangles so offset/scaled/rotated colliders stay covered.
	var attack_bounds := transform * shape.get_rect()
	if not motion.is_zero_approx():
		attack_bounds = attack_bounds.merge(Rect2(attack_bounds.position + motion, attack_bounds.size))
	return _body_overlaps_edge(shape, transform, attack_bounds.grow(0.001), body_shape, body_transform, motion)


static func ground_ellipse_overlaps(shape: Shape2D, transform: Transform2D, axes: Vector2, padded_bounds: Rect2, enemy: EnemyController, use_capsule_core: bool = true) -> bool:
	if not is_instance_valid(enemy) or not enemy.is_inside_tree() or not enemy.is_alive() or (enemy.collision_layer & 2) == 0:
		return false
	var body := enemy.get_node_or_null(^"CollisionShape2D") as CollisionShape2D
	if body == null or body.disabled:
		return false
	var body_shape := body.shape
	if body_shape == null:
		return false
	var center := Vector2.ZERO
	if body_shape is CircleShape2D or body_shape is CapsuleShape2D or body_shape is RectangleShape2D:
		center = (body.global_position - transform.origin) / axes
		if center.length_squared() < ELLIPSE_SAFE_INTERIOR_SQUARED:
			return true
	var body_transform := body.global_transform
	if use_capsule_core and body_shape is CapsuleShape2D:
		var capsule := body_shape as CapsuleShape2D
		var half_core := body_transform.y * (capsule.height * 0.5 - capsule.radius) / axes
		var length_squared := half_core.length_squared()
		if length_squared > 0.0:
			var nearest := center - half_core * clampf(center.dot(half_core) / length_squared, -1.0, 1.0)
			if nearest.length_squared() < ELLIPSE_SAFE_INTERIOR_SQUARED:
				return true
	return _body_overlaps_edge(shape, transform, padded_bounds, body_shape, body_transform, Vector2.ZERO)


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


static func lamp_shape(direction: Vector2, reach: float, degrees: float) -> ConvexPolygonShape2D:
	var shape := ConvexPolygonShape2D.new()
	var pose := ground_transform(direction)
	var muzzle := Vector2(16, 0)
	var points := PackedVector2Array([pose * muzzle])
	var half_angle := deg_to_rad(degrees) * 0.5
	for i in 49:
		var ray := Vector2.from_angle(lerpf(-half_angle, half_angle, i / 48.0))
		var along := muzzle.dot(ray)
		var distance := -along + sqrt(maxf(0, along * along + reach * reach - muzzle.length_squared()))
		points.append(pose * (muzzle + ray * maxf(0.01, distance)))
	shape.points = points
	return shape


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
	var body := enemy.get_node_or_null(^"CollisionShape2D") as CollisionShape2D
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


static func targeting_shape(source: WeaponInstance) -> Shape2D:
	return shape_for_targeting_dimensions(targeting_dimensions(source))


static func targeting_dimensions(source: WeaponInstance) -> Vector3:
	var reach := source.get_attack_range()
	var axes := Vector2.ZERO
	if source.is_ritual_tome(): axes = source.get_domain_axes()
	elif source.is_grenade(): axes = grenade_range_axes(source)
	elif source.is_copper_lamp() or source.is_camp_dagger(): axes = Vector2(reach, reach * ELLIPSE_RATIO)
	elif source.is_meteor_flail(): axes = Vector2(1.0, ELLIPSE_RATIO) * (reach + source.get_hit_radius())
	else:
		if source.has_combat_tag(L10n.text("stat.category.projectiles")):
			reach += source.get_hit_radius()
		return Vector3(reach, reach, 1.0)
	return Vector3(axes.x, axes.y, 0.0)


static func shape_for_targeting_dimensions(dimensions: Vector3) -> Shape2D:
	if dimensions.z == 0.0:
		return ellipse_shape(Vector2(dimensions.x, dimensions.y))
	var circle := CircleShape2D.new()
	circle.radius = dimensions.x
	return circle


static func player_clearance(source: WeaponInstance) -> float:
	var clearance := 28.0
	if is_instance_valid(source.owner_player):
		var collider := source.owner_player.get_node_or_null("CollisionShape2D") as CollisionShape2D
		if collider != null and collider.shape != null:
			var rect := collider.shape.get_rect()
			clearance = 0.0
			for corner in [rect.position, rect.end, Vector2(rect.end.x, rect.position.y), Vector2(rect.position.x, rect.end.y)]:
				clearance = maxf(clearance, (collider.global_transform * corner - source.owner_player.global_position).length())
	return clearance + 6.0


static func grenade_range_axes(source: WeaponInstance) -> Vector2:
	return Vector2(1, ELLIPSE_RATIO) * source.get_attack_range()


static func grenade_blast_axes(source: WeaponInstance) -> Vector2:
	return Vector2(1, ELLIPSE_RATIO) * minf(source.get_grenade_blast_radius(), source.get_attack_range())


static func grenade_landings(source: WeaponInstance, pointer: Vector2) -> Array[Vector2]:
	var result: Array[Vector2] = []
	var axes := grenade_range_axes(source).max(Vector2.ONE)
	var inner := grenade_blast_axes(source)
	var center_axes := (axes - inner).max(Vector2.ZERO)
	var count := maxi(1, int(source.get_stat("projectile_count")))
	var aim := pointer.normalized() if not pointer.is_zero_approx() else Vector2.RIGHT
	var center := Vector2.ZERO
	if center_axes.x > 0 and center_axes.y > 0:
		# Clamp the aim before spreading so distant cursors cannot collapse a volley.
		center = (pointer / center_axes).limit_length(1.0) * center_axes
	for i in count:
		var spread := (i - (count - 1) * 0.5) * minf(30, inner.x * 0.65)
		var point := center + aim.orthogonal() * spread
		if center_axes.x <= 0 or center_axes.y <= 0:
			result.append(Vector2.ZERO)
		else:
			result.append((point / center_axes).limit_length(1.0) * center_axes)
	return result


static func in_lamp_cone(offset: Vector2, direction: Vector2, reach: float, degrees: float) -> bool:
	var ground := unproject(offset)
	var forward := ground_direction(direction)
	var relative := ground - forward * 16.0
	return ground.length_squared() <= reach * reach and relative.dot(forward) >= 0.0 and absf(forward.angle_to(relative)) <= deg_to_rad(degrees) * 0.5


static func in_flail_fan(offset: Vector2, direction: Vector2, reach: float) -> bool:
	var ground := unproject(offset)
	return ground.length_squared() <= reach * reach + 0.0001 and absf(ground_direction(direction).angle_to(ground)) <= deg_to_rad(FLAIL_ARC) * 0.5 + 0.00001


static func fan_shape(direction: Vector2, reach: float, degrees: float) -> ConvexPolygonShape2D:
	# A ground-plane sector from the caster: the origin vertex plus the arc, so
	# the whole fan intersects every body it visibly covers.
	var shape := ConvexPolygonShape2D.new()
	var pose := ground_transform(direction)
	var half_angle := deg_to_rad(clampf(degrees, 1.0, TENTACLE_ARC_LIMIT)) * 0.5
	var radius := maxf(reach, 0.01)
	var points := PackedVector2Array([Vector2.ZERO])
	for i in 49:
		points.append(pose * (Vector2.from_angle(lerpf(-half_angle, half_angle, i / 48.0)) * radius))
	shape.points = points
	return shape


static func in_fan(offset: Vector2, direction: Vector2, reach: float, degrees: float) -> bool:
	var ground := unproject(offset)
	return ground.length_squared() <= reach * reach + 0.0001 and absf(ground_direction(direction).angle_to(ground)) <= deg_to_rad(clampf(degrees, 1.0, TENTACLE_ARC_LIMIT)) * 0.5 + 0.00001
