extends Node2D
class_name GrenadeProjectile
const BLOCK_VFX = preload("res://scripts/effects/weapon_block_vfx.gd")

signal detonated(hit_count: int)

const EFFECTS = preload("res://scripts/effects/combat_effect_world.gd")
const BLAST_LIFETIME := 0.52
const MAX_SPLIT_GRENADES_PER_ATTACK := 6

var weapon: WeaponInstance
var damage_event: DamageEvent
var start_position := Vector2.ZERO
var target_position := Vector2.ZERO
var elapsed := 0.0
var flight_seconds := 0.45
var arc_height := 56.0
var blast_radius := 64.0
var elliptical_blast := false
var exploded := false
var cancelled := false
var impact_batches := 0
var hit_target_ids: Array[int] = []
var split_generation := 0
# Shared read-only snapshot for siblings, avoiding one copy per child.
var excluded_target_ids: Dictionary = {}
var _ground_visual: Node2D


func initialize(source: WeaponInstance, event: DamageEvent, start: Vector2, target: Vector2) -> void:
	weapon = source
	damage_event = event.duplicate_event()
	if damage_event.split_child: damage_event.mark_projectile_split()
	start_position = start
	target_position = target
	flight_seconds = maxf(0.01, float(weapon.weapon_data.get("grenade_flight_seconds", 0.45)))
	arc_height = maxf(0.0, float(weapon.weapon_data.get("grenade_arc_height", 56)))
	blast_radius = weapon.get_grenade_blast_radius()
	global_position = start
	CombatRenderWorld.set_world_layer(self, CombatRenderWorld.ATTACK_Z)
	_ground_visual = Node2D.new()
	_ground_visual.name = "GrenadeGround"
	CombatRenderWorld.set_effect_layer(_ground_visual, -1)
	add_child(_ground_visual)
	_ground_visual.draw.connect(_draw_ground)
	add_to_group("grenade_projectiles")
	add_to_group("weapon_runtime_effects")
	queue_redraw()
	if is_instance_valid(_ground_visual): _ground_visual.queue_redraw()


func _physics_process(delta: float) -> void:
	var profiled := FrameProfiler.begin()
	_physics_process_body(delta)
	FrameProfiler.finish(&"proj_grenade", profiled)


func _physics_process_body(delta: float) -> void:
	if cancelled or bool(GameGlobal.get_runtime_flag("battle_runtime_paused", false)):
		return
	if is_instance_valid(weapon.owner_player) and not weapon.owner_player.alive:
		cancel()
		return
	elapsed += delta
	if not exploded:
		ProjectileGuard.intercept_segment(self, weapon, global_position, start_position.lerp(target_position, clampf(elapsed / flight_seconds, 0.0, 1.0)), weapon.get_hit_radius())
		global_position = start_position.lerp(target_position, clampf(elapsed / flight_seconds, 0.0, 1.0))
		if elapsed >= flight_seconds:
			_detonate()
	elif elapsed >= flight_seconds + BLAST_LIFETIME:
		queue_free()
	queue_redraw()
	if is_instance_valid(_ground_visual): _ground_visual.queue_redraw()


func cancel() -> void:
	cancelled = true
	hide()
	set_physics_process(false)
	queue_free()


func _collect_victims() -> Array[EnemyController]:
	var victims: Array[EnemyController] = []
	var axes := Vector2(blast_radius, blast_radius * (AttackFootprint.ELLIPSE_RATIO if elliptical_blast else 1.0)).max(Vector2.ONE)
	var footprint := AttackFootprint.ellipse_shape(axes)
	for node in EnemyRegistry.get_registered_enemies():
		var enemy := node as EnemyController
		if enemy == null or not enemy.is_alive() or not enemy.is_inside_tree():
			continue
		if excluded_target_ids.has(enemy.get_instance_id()):
			continue
		if not AttackFootprint.body_overlaps(footprint, Transform2D(0, target_position), enemy):
			continue
		victims.append(enemy)
	return victims


func _detonate() -> void:
	if exploded or cancelled:
		return
	exploded = true
	CombatRenderWorld.set_world_layer(self, CombatRenderWorld.IMPACT_Z)
	global_position = target_position
	damage_event.hit_position = target_position
	# Snapshot all contacts before damage or reactions can remove a target.
	var victims := _collect_victims()
	var contacts: Array[DamageEvent] = []
	for enemy in victims:
		hit_target_ids.append(enemy.get_instance_id())
		var contact := damage_event.duplicate_event()
		contact.hit_position = enemy.global_position
		contacts.append(contact)
	var split_profiles: Array[Dictionary] = []
	if split_generation == 0:
		split_profiles = weapon.get_grenade_split_profiles()
	AudioManager.begin_combat_audio()
	for index in victims.size():
		var enemy := victims[index]
		if not is_instance_valid(enemy):
			continue
		impact_batches += 1
		var contact := contacts[index]
		EFFECTS.trigger_weapon_impact(get_parent(), weapon, contact, contact.hit_position, start_position.direction_to(contact.hit_position), enemy)
	for enemy in victims:
		if not is_instance_valid(enemy) or not enemy.is_alive():
			continue
		enemy.take_attack_damage(damage_event.damage, damage_event, damage_event.is_critical, target_position.direction_to(enemy.global_position))
	if not cancelled and not is_queued_for_deletion() and not split_profiles.is_empty():
		_spawn_split_grenades(contacts, split_profiles)
	AudioManager.play_weapon_hit_sfx(weapon.weapon_id, 150)
	AudioManager.end_combat_audio()
	detonated.emit(hit_target_ids.size())


func _spawn_split_grenades(contacts: Array[DamageEvent], profiles: Array) -> void:
	var excluded: Dictionary = {}
	for target_id in hit_target_ids:
		excluded[target_id] = true
	var reserved := excluded.duplicate()
	excluded.make_read_only()
	var candidates: Array[EnemyController] = []
	for enemy in EnemyRegistry.get_registered_enemies():
		if enemy.is_alive() and enemy.is_inside_tree() and not excluded.has(enemy.get_instance_id()):
			candidates.append(enemy)
	var search_range := weapon.get_attack_range()
	for contact in contacts:
		# Use the captured hit position even if native damage killed the enemy.
		var origin := contact.hit_position
		for profile: Dictionary in profiles:
			var count := int(profile.child_count)
			for index in count:
				var spawned := int(damage_event.attack_context.get("grenade_split_spawned", 0))
				if spawned >= MAX_SPLIT_GRENADES_PER_ATTACK:
					return
				damage_event.attack_context["grenade_split_spawned"] = spawned + 1
				var nearest: EnemyController
				var nearest_distance := search_range * search_range
				for enemy in candidates:
					if reserved.has(enemy.get_instance_id()):
						continue
					var distance := origin.distance_squared_to(enemy.global_position)
					if distance < nearest_distance:
						nearest = enemy
						nearest_distance = distance
				var angle := deg_to_rad(float(profile.spread_angle))
				var forward := start_position.direction_to(origin)
				if forward.is_zero_approx():
					forward = Vector2.RIGHT
				var direction := forward.rotated(lerpf(-angle * 0.5, angle * 0.5, float(index) / maxf(count - 1, 1)))
				var landing := origin + direction * minf(blast_radius * 1.5, search_range)
				if nearest != null:
					landing = nearest.global_position
					reserved[nearest.get_instance_id()] = true
				var event := damage_event.continue_after_split(profile)
				var multiplier := float(profile.damage_multiplier)
				event.damage = maxi(1, roundi(event.damage * multiplier))
				event.original_damage = maxi(1, roundi(event.original_damage * multiplier))
				event.element_damage_bonus = maxi(0, roundi(event.element_damage_bonus * multiplier))
				var child := GrenadeProjectile.new()
				get_parent().add_child(child)
				child.initialize(weapon, event, origin, landing)
				child.split_generation = split_generation + 1
				child.excluded_target_ids = excluded
				child.blast_radius = blast_radius * float(profile.radius_multiplier)
				child.elliptical_blast = elliptical_blast
				child.flight_seconds = float(profile.flight_seconds)
				child.arc_height = float(profile.arc_height)


func _draw() -> void:
	BLOCK_VFX.begin(self)
	if cancelled:
		return
	if exploded:
		if elliptical_blast:
			draw_set_transform(Vector2.ZERO, 0, Vector2(1, AttackFootprint.ELLIPSE_RATIO))
		_draw_explosion()
		draw_set_transform(Vector2.ZERO)
		return
	var progress := clampf(elapsed / flight_seconds, 0.0, 1.0)
	var height := -4.0 * arc_height * progress * (1.0 - progress)
	var center := Vector2(0, height).round()
	_draw_shell(center)


func _draw_shell(center: Vector2) -> void:
	var size_scale := weapon.get_projectile_visual_scale() * (0.65 if split_generation > 0 else 1.0)
	draw_set_transform(center, 0, Vector2.ONE * size_scale)
	center = Vector2.ZERO
	draw_rect(Rect2(center + Vector2(-4, -6), Vector2(8, 12)), Color("171e1d"))
	draw_rect(Rect2(center + Vector2(-6, -3), Vector2(12, 7)), Color("171e1d"))
	draw_rect(Rect2(center + Vector2(-4, -4), Vector2(8, 8)), Color("566462"))
	draw_rect(Rect2(center + Vector2(-3, -4), Vector2(4, 3)), Color("b3bda6"))
	draw_rect(Rect2(center + Vector2(-4, 1), Vector2(8, 2)), Color("a78b50"))
	draw_rect(Rect2(center + Vector2(-1, -7), Vector2(3, 2)), Color("d9b775"))
	draw_set_transform(Vector2.ZERO)


func _draw_explosion() -> void:
	BLOCK_VFX.draw(self, "grenade", (elapsed - flight_seconds) / BLAST_LIFETIME,
		Rect2(Vector2.ONE * -blast_radius, Vector2.ONE * blast_radius * 2.0),Color.WHITE,
		Transform2D.IDENTITY.scaled(Vector2(1,AttackFootprint.ELLIPSE_RATIO)) if elliptical_blast else Transform2D.IDENTITY)


func _draw_pixel(center: Vector2, size: float, color: Color) -> void:
	var side := maxf(2.0, snappedf(size, 2.0))
	var corner := (center - Vector2.ONE * side * 0.5).snapped(Vector2(2, 2))
	draw_rect(Rect2(corner, Vector2.ONE * side), color)


func _draw_ground() -> void:
	if cancelled or exploded: return
	var progress := clampf(elapsed / flight_seconds, 0.0, 1.0)
	var landing := target_position - global_position
	# Sparse square pixels replace the smooth gold reticle.
	var mark_radius := lerpf(16.0, 7.0, progress)
	for index in 4:
		_draw_ground_pixel(landing + Vector2.RIGHT.rotated(PI * 0.5 * index) * mark_radius, 2, Color(0.79, 0.64, 0.34, 0.5))
	_ground_visual.draw_rect(Rect2(-5, -2, 10, 4), Color(0.02, 0.025, 0.025, 0.55))


func _draw_ground_pixel(center: Vector2, size: float, color: Color) -> void:
	var side := maxf(2.0, snappedf(size, 2.0))
	var corner := (center - Vector2.ONE * side * 0.5).snapped(Vector2(2, 2))
	_ground_visual.draw_rect(Rect2(corner, Vector2.ONE * side), color)
