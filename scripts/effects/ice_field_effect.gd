extends Node2D
class_name IceFieldEffect
const TARGETS = preload("res://scripts/battle/combat_target_query.gd")
const DIAGNOSTICS = preload("res://scripts/battle/combat_diagnostics.gd")
const GEOMETRY_AUDIT = preload("res://scripts/battle/ice_query_geometry_audit.gd")
const HIT_AUDIT = preload("res://scripts/battle/enchantment_hit_audit.gd")
const BAKED = preload("res://scripts/effects/baked_pixel_frames.gd")

const PARTICLE_WORLD_SCRIPT = preload("res://scripts/effects/particle_world.gd")
const EFFECT_PARAMETER_RESOLVER_SCRIPT = preload("res://scripts/effects/effect_parameter_resolver.gd")
const ELEMENT_REACTION_RESOLVER_SCRIPT = preload("res://scripts/effects/element_reaction_resolver.gd")
const PIXEL = preload("res://scripts/effects/pixel_effect_draw.gd")
const FOOTPRINT = preload("res://scripts/effects/spell_footprint.gd")
const DEFAULT_RADIUS := 51.2
const DENSE_QUERY_MIN_ENEMIES := 96
const DENSE_QUERY_MIN_CANDIDATES := 16
const CAST_HITS_KEY := &"ice_cast_hit_targets"
enum FirstScan { NATIVE, DENSE, VERIFY }
enum EdgeContact { UNKNOWN, HIT, MISS }
static var first_scan := FirstScan.DENSE
static var deduplicate_cast_hits := OS.get_cmdline_user_args().has("--dedupe-ice-cast-hits")
static var edge_fast_path := OS.get_cmdline_user_args().has("--ice-edge-fast-path")

var _weapon: WeaponInstance = null
var _damage_event: DamageEvent = null
var _context: RefCounted = null
var _elapsed: float = 0.0
var _radius: float = DEFAULT_RADIUS
var _lifetime: float = 1.8
var _maximum_radius: float = DEFAULT_RADIUS * 2.0
var _hit_targets: Dictionary = {}
var _cast_hit_targets: Variant = null
var _scan_timer: float = 0.0
var _ground_shape: ConvexPolygonShape2D
var _shape_radius := -1.0
## Frost keeps its full crystal detail: the field is never tiered down to the
## branch-free `ice_d0` atlas, which read as six bare lines.
var _visual_detail := 2
var _visual_frame := -1
var _query := PhysicsShapeQueryParameters2D.new()
var _excluded_bodies: Array[RID] = []

static func spawn(parent: Node, hit_position: Vector2, weapon: WeaponInstance, damage_event: DamageEvent, attachment_item_id: String = "") -> void:
	if parent == null or weapon == null or damage_event == null:
		return
	var construction := DIAGNOSTICS.begin_spawn()
	var effect := IceFieldEffect.new()
	DIAGNOSTICS.finish_spawn(&"spawn_construct", construction)
	var attachment := DIAGNOSTICS.begin_spawn()
	parent.add_child(effect)
	DIAGNOSTICS.finish_spawn(&"spawn_attach", attachment)
	effect.global_position = hit_position
	PIXEL.register(effect, "ice")
	# No admission downgrade here: dense frost still draws the full snowflake.
	effect._visual_detail = 2
	effect._weapon = weapon
	effect._damage_event = damage_event
	if deduplicate_cast_hits and damage_event.attack_context.has("bounce_used"):
		effect._cast_hit_targets = damage_event.attack_context.get_or_add(CAST_HITS_KEY, {})
	effect._context = EFFECT_PARAMETER_RESOLVER_SCRIPT.build_weapon_context(weapon, "ice", {
		"damage": maxf(damage_event.get_elemental_base_damage() * 0.25, 1.0),
		"radius": DEFAULT_RADIUS,
		"duration": 3.0,
		"slow_multiplier": 0.6,
	}, attachment_item_id)
	effect._radius = maxf(effect._context.get_resolved_parameter("radius", DEFAULT_RADIUS) * effect._context.get_resolved_parameter("damage_area_size_multiplier", 1.0), 12.8)
	effect._lifetime = maxf(effect._context.get_resolved_parameter("duration", 3.0), 0.2)
	effect._maximum_radius = effect._radius * 2.0
	var audio_phase := DIAGNOSTICS.begin_impact_phase()
	AudioManager.begin_combat_audio()
	AudioManager.play_enchantment_sfx("ice")
	DIAGNOSTICS.finish_impact_phase("audio", audio_phase)
	var particle_phase := DIAGNOSTICS.begin_impact_phase()
	PARTICLE_WORLD_SCRIPT.emit_profile(parent, "ice_burst", hit_position, Vector2.ZERO, 0.6, Color(0.62, 0.80, 0.93, 0.55), {"count_multiplier": 0.3, "size_multiplier": 0.52})
	DIAGNOSTICS.finish_impact_phase("ice_particles", particle_phase)
	effect._damage_enemies(true)
	audio_phase = DIAGNOSTICS.begin_impact_phase()
	AudioManager.end_combat_audio()
	DIAGNOSTICS.finish_impact_phase("audio", audio_phase)


func _ready() -> void:
	CombatRenderWorld.set_effect_layer(self, -6)
	_query.collision_mask = 2
	_query.collide_with_bodies = true
	if not is_in_group("ice_fields"):
		add_to_group("ice_fields")


func expand_from_wind(radius_multiplier: float = 1.35) -> void:
	if _elapsed >= _lifetime or is_queued_for_deletion():
		return
	var previous := _radius
	_radius = maxf(_radius, minf(_maximum_radius, _radius * maxf(radius_multiplier, 1.0)))
	if _radius > previous:
		ELEMENT_REACTION_RESOLVER_SCRIPT.emit_feedback(get_parent(), "ice_expand", global_position, {"from_radius": previous, "radius": _radius})
		_damage_enemies()
	queue_redraw()

func _process(delta: float) -> void:
	var profiled := FrameProfiler.begin()
	_process_body(delta)
	FrameProfiler.finish(&"fx_ice", profiled)


func _process_body(delta: float) -> void:
	if bool(GameGlobal.get_runtime_flag("battle_runtime_paused", false)):
		return
	_elapsed += delta
	_scan_timer -= delta
	if _scan_timer <= 0.0 and _elapsed < _lifetime:
		_scan_timer = 0.12
		_damage_enemies()
	# Crystal growth/fade needs 12 visual updates per second, independent of damage scans.
	var visual_frame := int(_elapsed * 12.0)
	if visual_frame != _visual_frame:
		_visual_frame = visual_frame
		queue_redraw()
	if _elapsed >= _lifetime:
		queue_free()

func _damage_enemies(initial := false) -> void:
	var audio_phase := DIAGNOSTICS.begin_impact_phase()
	AudioManager.begin_combat_audio()
	DIAGNOSTICS.finish_impact_phase("audio", audio_phase)
	# Keep the projected gameplay footprint independently of the frost-only art.
	# A cached convex outline avoids unsupported non-uniform circle scaling.
	if not is_equal_approx(_shape_radius, _radius):
		var shape_phase := DIAGNOSTICS.begin_impact_phase()
		_ground_shape = FOOTPRINT.shape(get_terminal_footprint_axes())
		_query.shape = _ground_shape
		_shape_radius = _radius
		DIAGNOSTICS.finish_impact_phase("ice_shape_setup", shape_phase)
	_query.transform = Transform2D(0.0, global_position)
	var results := _query_targets(initial)
	var previous_excluded_count := _excluded_bodies.size()
	var damage := maxi(1, int(roundi(_context.get_resolved_parameter("damage", 1.0))))
	var slow_duration: float = _context.get_resolved_parameter("duration", 3.0)
	var slow_multiplier: float = _context.get_resolved_parameter("slow_multiplier", 0.6)
	var freeze_duration: float = _context.get_resolved_parameter("freeze_duration", 1.0)
	var breakdown := DIAGNOSTICS.impact_breakdown_active()
	var profile := DIAGNOSTICS.enabled
	for result in results:
		var enemy := result.get("collider") as EnemyController
		if enemy == null or not enemy.is_alive():
			continue
		var target_id := enemy.get_instance_id()
		if _hit_targets.has(target_id):
			continue
		_hit_targets[target_id] = true
		# This field never hits the same body twice. Exclude it before the next
		# narrow-phase query, while retaining scans for newcomers and wind growth.
		_excluded_bodies.append(enemy.get_rid())
		if _cast_hit_targets != null:
			if _cast_hit_targets.has(target_id):
				if profile: DIAGNOSTICS.count(&"ice_cast_duplicates_skipped")
				continue
			_cast_hit_targets[target_id] = true
		if profile: DIAGNOSTICS.count(&"ice_contacts_settled")
		if HIT_AUDIT.enabled: HIT_AUDIT.record(_damage_event, target_id, HIT_AUDIT.ICE)
		var reaction_phase := DIAGNOSTICS.begin_impact_phase()
		var contact_phase := DIAGNOSTICS.begin_impact_phase() if breakdown else 0
		var reaction_data := {
			"parent": get_parent(),
			"hit_position": enemy.global_position,
			"source_id": _damage_event.source_weapon_id,
			"slow_duration": slow_duration,
			"slow_multiplier": slow_multiplier,
			"freeze_duration": freeze_duration,
			"original_damage": _damage_event.get_elemental_base_damage(),
			"damage_event": _damage_event,
		}
		if breakdown:
			DIAGNOSTICS.finish_impact_breakdown("contact_data", contact_phase)
		ELEMENT_REACTION_RESOLVER_SCRIPT.apply_element(enemy, "ice", reaction_data)
		DIAGNOSTICS.finish_impact_phase("ice_reaction", reaction_phase)
		enemy.take_attack_damage(damage, _damage_event, false, global_position.direction_to(enemy.global_position))
	if _excluded_bodies.size() != previous_excluded_count:
		var exclude_phase := DIAGNOSTICS.begin_impact_phase() if breakdown else 0
		_query.exclude = _excluded_bodies
		if breakdown:
			DIAGNOSTICS.finish_impact_breakdown("query_exclude", exclude_phase)
	audio_phase = DIAGNOSTICS.begin_impact_phase()
	AudioManager.end_combat_audio()
	DIAGNOSTICS.finish_impact_phase("audio", audio_phase)

func _query_targets(initial: bool) -> Array[Dictionary]:
	var world := get_world_2d()
	var limit := maxi(64, EnemyRegistry.get_registered_enemies().size())
	if not initial or first_scan == FirstScan.NATIVE or limit < DENSE_QUERY_MIN_ENEMIES or not Engine.is_in_physics_frame():
		return TARGETS.intersect_shape(world, _query, limit, &"ice")
	var started := DIAGNOSTICS.begin()
	var phase := DIAGNOSTICS.begin_impact_phase()
	var results := _query_dense(world.direct_space_state, limit)
	DIAGNOSTICS.finish_impact_phase("shape_query.ice", phase)
	DIAGNOSTICS.finish(&"shape_queries", started)
	DIAGNOSTICS.count(&"shape_queries")
	DIAGNOSTICS.count(&"shape_candidates", results.size())
	DIAGNOSTICS.count(&"ice")
	DIAGNOSTICS.count(&"ice_dense_queries")
	if first_scan == FirstScan.VERIFY:
		var native := world.direct_space_state.intersect_shape(_query, limit)
		if native != results:
			DIAGNOSTICS.count(&"ice_dense_mismatches")
			if _target_set(native) != _target_set(results):
				DIAGNOSTICS.count(&"ice_dense_membership_mismatches")
		return native
	return results

func _query_dense(space: PhysicsDirectSpaceState2D, limit: int) -> Array[Dictionary]:
	var audit := GEOMETRY_AUDIT.enabled
	var classify_edge := edge_fast_path and not audit
	var rect_started := Time.get_ticks_usec() if audit else 0
	var axes := _ground_shape.get_rect().size * 0.5
	var bounds := RectangleShape2D.new()
	bounds.size = axes * 2.0
	var bounds_query := PhysicsShapeQueryParameters2D.new()
	bounds_query.shape = bounds
	bounds_query.collision_mask = _query.collision_mask
	bounds_query.transform = _query.transform
	var candidates := space.intersect_shape(bounds_query, limit + 1)
	var rect_finished := Time.get_ticks_usec() if audit else 0
	if candidates.size() < DENSE_QUERY_MIN_CANDIDATES or candidates.size() > limit:
		var fallback_row: Variant = GEOMETRY_AUDIT.record_scan(rect_finished - rect_started, 0, candidates.size()) if audit else null
		var fallback_started := Time.get_ticks_usec() if audit else 0
		var fallback := _query_dense_fallback(space, limit, true, fallback_row)
		if audit:
			fallback_row.resolve_usec += Time.get_ticks_usec() - fallback_started
		return fallback
	var interior: Dictionary = {}
	var excludes: Array[RID] = []
	var edge_hits := 0
	var edge_misses := 0
	for candidate in candidates:
		var body: RID = candidate.rid
		if PhysicsServer2D.body_get_shape_count(body) != 1:
			continue
		var body_shape := PhysicsServer2D.body_get_shape(body, 0)
		var kind := PhysicsServer2D.shape_get_type(body_shape)
		if kind != PhysicsServer2D.SHAPE_CIRCLE and kind != PhysicsServer2D.SHAPE_CAPSULE and kind != PhysicsServer2D.SHAPE_RECTANGLE:
			continue
		var body_transform: Transform2D = PhysicsServer2D.body_get_state(body, PhysicsServer2D.BODY_STATE_TRANSFORM)
		var shape_transform := PhysicsServer2D.body_get_shape_transform(body, 0)
		var center := (body_transform * shape_transform.origin - _query.transform.origin) / axes
		if center.length_squared() < AttackFootprint.ELLIPSE_SAFE_INTERIOR_SQUARED:
			interior[body] = true
			excludes.append(body)
		elif classify_edge and kind != PhysicsServer2D.SHAPE_RECTANGLE:
			var contact := _classify_rounded_edge(kind, body_shape, body_transform * shape_transform, center, axes)
			if contact == EdgeContact.HIT:
				interior[body] = true
				excludes.append(body)
				edge_hits += 1
			elif contact == EdgeContact.MISS:
				excludes.append(body)
				edge_misses += 1
	if classify_edge and DIAGNOSTICS.enabled and not interior.is_empty():
		DIAGNOSTICS.count(&"ice_edge_fast_hits", edge_hits)
		DIAGNOSTICS.count(&"ice_edge_fast_misses", edge_misses)
		DIAGNOSTICS.count(&"ice_edge_fast_unresolved", candidates.size() - excludes.size())
		if excludes.size() == candidates.size() and edge_hits + edge_misses > 0:
			DIAGNOSTICS.count(&"ice_edge_fast_skipped_queries")
	var row: Variant = GEOMETRY_AUDIT.record_scan(rect_finished - rect_started, Time.get_ticks_usec() - rect_finished, candidates.size()) if audit else null
	var resolve_started := Time.get_ticks_usec() if audit else 0
	var results := _resolve_dense_query(space, limit, candidates, interior, excludes, true, row)
	if audit:
		row.resolve_usec += Time.get_ticks_usec() - resolve_started
		var projected := GEOMETRY_AUDIT.project_interior(space, candidates, _query.transform.origin, axes, row)
		if projected != interior:
			row.interior_mismatches += 1
			var projected_excludes: Array[RID] = []
			projected_excludes.assign(projected.keys())
			var shadow := _resolve_dense_query(space, limit, candidates, projected, projected_excludes, false)
			if _target_set(shadow) != _target_set(results):
				row.membership_mismatches += 1
			elif shadow != results:
				row.order_only_mismatches += 1
	return results

static func _classify_rounded_edge(kind: PhysicsServer2D.ShapeType, shape: RID, pose: Transform2D,
		center: Vector2, axes: Vector2) -> EdgeContact:
	var data: Variant = PhysicsServer2D.shape_get_data(shape)
	var radius: float
	var half_segment := 0.0
	if kind == PhysicsServer2D.SHAPE_CIRCLE and data is float:
		radius = data
	elif kind == PhysicsServer2D.SHAPE_CAPSULE and data is Vector2:
		radius = data.y
		if not data.is_finite() or data.x < 2.0 * radius:
			return EdgeContact.UNKNOWN
		half_segment = data.x * 0.5 - radius
	else:
		return EdgeContact.UNKNOWN
	if not is_finite(radius) or radius <= 0.0 or not center.is_finite():
		return EdgeContact.UNKNOWN
	var xx := pose.x.length_squared()
	var yy := pose.y.length_squared()
	var skew := absf(pose.x.dot(pose.y))
	var min_scale_sq := minf(xx, yy) - skew
	var max_scale_sq := maxf(xx, yy) + skew
	if min_scale_sq <= 0.0 or not is_finite(max_scale_sq) or max_scale_sq > min_scale_sq * 1.001:
		return EdgeContact.UNKNOWN
	var nearest := center
	if half_segment > 0.0:
		var segment := pose.y * half_segment / axes
		var segment_sq := segment.length_squared()
		if segment_sq > 0.0:
			nearest -= segment * clampf(center.dot(segment) / segment_sq, -1.0, 1.0)
	var inner_radius := radius * sqrt(min_scale_sq) / maxf(axes.x, axes.y)
	var outer_radius := radius * sqrt(max_scale_sq) / minf(axes.x, axes.y)
	var distance_sq := nearest.length_squared()
	if distance_sq < (0.989 + inner_radius) * (0.989 + inner_radius):
		return EdgeContact.HIT
	if distance_sq > (1.002 + outer_radius) * (1.002 + outer_radius):
		return EdgeContact.MISS
	return EdgeContact.UNKNOWN

func _resolve_dense_query(space: PhysicsDirectSpaceState2D, limit: int, candidates: Array[Dictionary],
		interior: Dictionary, excludes: Array[RID], record: bool, audit_row: Variant = null) -> Array[Dictionary]:
	if interior.is_empty():
		return _query_dense_fallback(space, limit, record, audit_row)
	var edge: Dictionary = {}
	if excludes.size() < candidates.size():
		_query.exclude = excludes
		var edge_started := Time.get_ticks_usec() if audit_row != null else 0
		var edge_hits := space.intersect_shape(_query, limit)
		if edge_started > 0:
			audit_row.edge_usec += Time.get_ticks_usec() - edge_started
			audit_row.edge_queries += 1
		edge = _target_set(edge_hits)
		_query.exclude = _excluded_bodies
	var results: Array[Dictionary] = []
	for candidate in candidates:
		if interior.has(candidate.rid) or edge.has([candidate.rid, candidate.shape]):
			results.append(candidate)
	if results.size() != interior.size() + edge.size():
		return _query_dense_fallback(space, limit, record, audit_row)
	if record:
		DIAGNOSTICS.count(&"ice_dense_interior", interior.size())
	return results

func _query_dense_fallback(space: PhysicsDirectSpaceState2D, limit: int, record: bool,
		audit_row: Variant) -> Array[Dictionary]:
	if record:
		DIAGNOSTICS.count(&"ice_dense_fallbacks")
	var fallback_started := Time.get_ticks_usec() if audit_row != null else 0
	var result := space.intersect_shape(_query, limit)
	if fallback_started > 0:
		audit_row.fallback_usec += Time.get_ticks_usec() - fallback_started
		audit_row.fallback_queries += 1
	return result

static func _target_set(results: Array[Dictionary]) -> Dictionary:
	var targets: Dictionary = {}
	for result in results:
		targets[[result.rid, result.shape]] = true
	return targets

func get_terminal_footprint_axes() -> Vector2:
	return FOOTPRINT.axes(_radius)

func _draw() -> void:
	# Transparent crystal patterns provide the only ground visual, without a disk.
	BAKED.ALIGNED.begin(self)
	var fade := 1.0 - smoothstep(0.64, 1.0, clampf(_elapsed / _lifetime, 0.0, 1.0))
	BAKED.draw_aligned(self,"ice_d%d" % _visual_detail,mini(36,int(_elapsed*60.0)),Vector2.ONE*(_radius/DEFAULT_RADIUS),Color(1,1,1,fade),Transform2D.IDENTITY,1.0)
