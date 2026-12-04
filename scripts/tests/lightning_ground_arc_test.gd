extends Node2D
const LIGHTNING = preload("res://scripts/effects/lightning_particle_effect.gd")
const WORLD = preload("res://scripts/effects/particle_world.gd")
const ENEMY = preload("res://scenes/enemy/mutated_grub.tscn")
const FOOTPRINT = preload("res://scripts/effects/spell_footprint.gd")
const DIAGNOSTICS = preload("res://scripts/battle/combat_diagnostics.gd")
var checks := 0
var failures := 0

func check(value: bool, message: String) -> void:
	checks += 1
	if not value:
		failures += 1
		push_error(message)

func _ready() -> void:
	_run.call_deferred()

func fixture(multiplier: float = 1.0) -> Node2D:
	var strike := LIGHTNING.new()
	add_child(strike)
	strike.set_process(false)
	strike._parent_root = self
	strike._is_ground_strike = true
	strike._resolved_parameters = {"lifetime_multiplier": multiplier, "alpha_multiplier": 0.35}
	strike._emit_bolt(Vector2(121.2, -81), Vector2(121.2, 101.4))
	return strike

func _test_ground_candidates() -> void:
	var strike := LIGHTNING.new()
	add_child(strike)
	strike.set_process(false)
	var targets: Array[EnemyController] = []
	for point in [Vector2(0, 18), Vector2(70, 0), Vector2(25, 0), Vector2(260, 100)]:
		var target := ENEMY.instantiate() as EnemyController
		target.position = point
		add_child(target)
		target.set_physics_process(false)
		targets.append(target)
	await get_tree().physics_frame
	await get_tree().physics_frame
	EnemyRegistry.unregister_enemy(targets[2])
	targets[3].global_position = Vector2(-25, 0)
	var fast_path := LIGHTNING.ground_query_fast_path
	LIGHTNING.ground_query_fast_path = false
	var original := strike._ground_enemy_candidates(Vector2.ZERO, 60.0).keys()
	LIGHTNING.ground_query_fast_path = true
	var current := strike._ground_enemy_candidates(Vector2.ZERO, 60.0).keys()
	LIGHTNING.ground_query_fast_path = fast_path
	var expected := targets.map(func(target: EnemyController): return target.get_instance_id())
	expected = [expected[0], expected[1], expected[3], expected[2]]
	check(original == expected and current == original, "ground query preserves registry order, live transforms, edge contact and native-only fallback")
	var target := targets[0]
	var body := target.get_node(^"CollisionShape2D") as CollisionShape2D
	var axes := FOOTPRINT.axes(60.0)
	var shape := FOOTPRINT.shape(axes)
	var pose := Transform2D.IDENTITY
	var padded_bounds := (pose * shape.get_rect()).grow(0.001)
	var circle := CircleShape2D.new()
	circle.radius = 14.0
	var capsule := CapsuleShape2D.new()
	capsule.radius = 11.0
	capsule.height = 44.0
	var rectangle := RectangleShape2D.new()
	rectangle.size = Vector2(13.0, 41.0)
	var polygon := ConvexPolygonShape2D.new()
	polygon.points = PackedVector2Array([Vector2(-12, 4), Vector2(10, 8), Vector2(3, 24)])
	for candidate_shape: Shape2D in [circle, capsule, rectangle, polygon]:
		body.shape = candidate_shape
		for angle_index in 24:
			var angle := TAU * angle_index / 24.0
			body.rotation = angle * 0.71
			body.scale = Vector2(0.85, 1.15)
			body.position = Vector2(5, -7)
			for factor in [0.0, 0.96, 0.99, 1.0, 1.18, 1.4, 1.9]:
				target.position = Vector2.from_angle(angle) * axes * float(factor)
				var exact := FOOTPRINT.ATTACK.body_overlaps(shape, pose, target)
				var fast := FOOTPRINT.ATTACK.ground_ellipse_overlaps(shape, pose, axes, padded_bounds, target, false)
				check(fast == exact, "tight ellipse query matches exact shape boundary")
	for enemy in targets:
		enemy.free()
	strike.free()

func _test_merged_hit_bursts() -> void:
	var original_merge := LIGHTNING.merge_ground_hit_bursts
	var original_diagnostics := DIAGNOSTICS.enabled
	var snapshots: Array = []
	for merge in [false, true]:
		var arena := Node2D.new()
		add_child(arena)
		var enemy := ENEMY.instantiate() as EnemyController
		arena.add_child(enemy)
		enemy.set_physics_process(false)
		enemy.current_hp = 10000
		var damage_signals: Array[int] = []
		enemy.damage_received.connect(func(_source: String, damage: int): damage_signals.append(damage))
		var strike := LIGHTNING.new()
		arena.add_child(strike)
		strike.set_process(false)
		strike._parent_root = arena
		strike._is_ground_strike = true
		strike._ground_strike_damage_radius = 50.0
		strike._resolved_parameters = {"damage": 20.0, "stun_duration": 0.5}
		strike._damage_event = DamageEvent.create({"damage": 20})
		LIGHTNING.merge_ground_hit_bursts = merge
		DIAGNOSTICS.enabled = true
		DIAGNOSTICS.reset()
		seed(741)
		strike._damage_ground_enemies(Vector2.ZERO)
		strike._damage_ground_enemies(Vector2(2.0, 0.0))
		check(damage_signals.size() == 2 and enemy.current_hp < 10000, "overlapping ground hits still apply twice")
		check(DIAGNOSTICS.counters.get(&"ground_hit_burst_requests", 0) == 2, "both damaging hits request a burst")
		check(DIAGNOSTICS.counters.get(&"ground_hit_burst_merged", 0) == (1 if merge else 0), "only the visual burst is merged")
		snapshots.append([damage_signals, enemy.current_hp, enemy._stunned_remaining, randi()])
		if merge:
			var other_cast := DamageEvent.create({"damage": 20})
			DamageEvent.feedback_attack_id(other_cast.attack_context)
			check(LIGHTNING._should_request_ground_hit_burst(other_cast, enemy), "another cast can show its own burst in the same frame")
			await get_tree().process_frame
			await get_tree().process_frame
			check(LIGHTNING._should_request_ground_hit_burst(strike._damage_event, enemy), "the same cast can show a later frame's burst")
		arena.free()
	check(snapshots[0] == snapshots[1], "burst merging preserves damage notifications, health, stun and gameplay RNG")
	DIAGNOSTICS.reset()
	DIAGNOSTICS.enabled = original_diagnostics
	LIGHTNING.merge_ground_hit_bursts = original_merge


func _run() -> void:
	CampProgression.begin_transient_session()
	await _test_ground_candidates()
	await _test_merged_hit_bursts()
	# Ground accents remain owned, pause with the bolt, and use no extra RNG.
	var decorated = fixture()
	var first = decorated._path_pulses[0].bolt
	var core = first.impact
	check(first.forks.is_empty() and first.cell_size == 2 and first.stroke_extra_px == 1, "initial ground flash is one 1.5x trunk without forks")
	check(core.z_index == CombatRenderWorld.IMPACT_Z and not core.z_as_relative, "small impact core stays above actors")
	decorated._process(0.06)
	var core_alpha: float = core.modulate.a
	check(core_alpha > 0.0 and core_alpha < 1.0, "impact core fades before main path")
	GameGlobal.set_runtime_flag("battle_runtime_paused", true)
	decorated._process(1.0)
	check(is_equal_approx(core.modulate.a, core_alpha), "pause freezes the impact accent")
	GameGlobal.set_runtime_flag("battle_runtime_paused", false)
	decorated._process(0.06)
	check(is_zero_approx(core.modulate.a), "impact accent ends before initial main flash")
	decorated._process(0.09)
	var echo = decorated._path_pulses[0].bolt
	check(echo.forks.is_empty() and echo.cell_size == 1 and echo.stroke_extra_px == 1 and echo.impact == null, "echo is thinner, un-forked and has no impact core")
	decorated.free()
	check(not is_instance_valid(first) and not is_instance_valid(core), "controller cleanup owns every accent")
	var random_results: Array[int] = []
	for ground in [false, true]:
		var rng_fixture := LIGHTNING.new()
		add_child(rng_fixture)
		rng_fixture._is_ground_strike = ground
		seed(10242026)
		var path := rng_fixture._create_bolt_path(Vector2.ZERO, Vector2(0, 182))
		rng_fixture._create_bolt_path(Vector2.ZERO, Vector2(0, 182), path.points)
		random_results.append(randi())
		rng_fixture.free()
	check(random_results[0] == random_results[1], "ground-only decoration consumes no additional gameplay RNG")
	var baked_rng := LIGHTNING.new()
	add_child(baked_rng)
	baked_rng.set_process(false)
	baked_rng._parent_root=self
	baked_rng._context=RefCounted.new()
	baked_rng._is_ground_strike=true
	baked_rng._ground_strike_damage_applied=true
	seed(10242026)
	baked_rng._strike_ground(Vector2(0,182))
	baked_rng._process(0.21)
	check(randi()==random_results[1],"baked primary and echo preserve combat RNG consumption")
	baked_rng.free()
	# The ground arc was removed; the main bolt must retain its timing and damage.
	# Exercise the real controller with wall-clock deltas around every boundary.
	var samples := [0.0, 0.07999, 0.08001, 0.15999, 0.16001, 0.19999, 0.20001, 0.27999, 0.28001, 0.35999]
	var alphas := [1.0, 1.0, 0.6, 0.6, 0.0, 0.0, 0.42, 0.42, 0.252, 0.252]
	for multiplier in [0.1, 0.5, 1.0, 2.0, 4.0]:
		var strike = fixture(multiplier)
		var pulse: Dictionary = strike._path_pulses[0]
		var lifetime_scale := clampf(multiplier, 0.5, 2.0)
		check(is_equal_approx(pulse.scale, lifetime_scale), "lifetime scale follows main bolt clamp")
		check(get_tree().get_nodes_in_group("lightning_ground_arc_bursts").is_empty(), "ground strike creates no ground arc")
		var previous := 0.0
		for index in samples.size():
			var age: float = samples[index]
			strike._process((age - previous) * lifetime_scale)
			previous = age
			check(is_equal_approx(pulse.age, age), "shared normalized clock")
			check(is_equal_approx(pulse.bolt.modulate.a, alphas[index]), "main bolt brightness boundary")
			check(pulse.echoed == (age >= 0.20), "main bolt still switches to echo")
			check(get_tree().get_nodes_in_group("lightning_ground_arc_bursts").is_empty(), "echo creates no ground arc")
			GameGlobal.set_runtime_flag("battle_runtime_paused", true)
			strike._process(1.0)
			check(is_equal_approx(pulse.age, age) and is_equal_approx(pulse.bolt.modulate.a, alphas[index]), "pause freezes the main bolt")
			GameGlobal.set_runtime_flag("battle_runtime_paused", false)
		var bolt = pulse.bolt
		strike._process(0.00002 * lifetime_scale)
		check(strike._path_pulses.is_empty() and bolt.is_queued_for_deletion(), "main bolt ends on scaled lifetime")
		strike.free()
	# A dropped frame may cross the gap, shape switch, or entire lifetime.
	var skipped = fixture()
	skipped._process(0.31)
	var skipped_bolt = skipped._path_pulses[0].bolt
	check(skipped._path_pulses[0].echoed and is_equal_approx(skipped_bolt.modulate.a, 0.252), "large delta catches up to echo")
	skipped._process(1.0)
	check(skipped_bolt.is_queued_for_deletion(), "large delta ends the bolt")
	skipped.free()
	var early = fixture()
	var owned_bolt = early._path_pulses[0].bolt
	early.free()
	check(not is_instance_valid(owned_bolt), "early controller removal leaves no orphan bolt")
	# Keep the ordinary pool full while triggering the real ground-strike path.
	var world := WORLD.new()
	world.name = "ParticleWorld"
	add_child(world)
	world.set_process(false)
	WORLD.emit_profile(self, "explosion_burst", Vector2(-5000,-5000), Vector2.ZERO, 10.0)
	check(world.get_active_particle_count() == 900, "pool full fixture")
	var chain := LIGHTNING.new()
	add_child(chain)
	chain._parent_root = self
	chain._emit_bolt(Vector2(100,100), Vector2(150,100))
	chain._emit_hit_burst(Vector2(120,100), Vector2.RIGHT)
	check(get_tree().get_nodes_in_group("lightning_ground_arc_bursts").is_empty(), "chain hits still create no ground arc")
	var weapon := WeaponInstance.new()
	check(weapon.initialize("weapon_void_blade", null), "fixture weapon")
	var event := DamageEvent.create({"damage":20,"original_damage":20,"source_weapon_id":weapon.weapon_id})
	var enemy := ENEMY.instantiate() as EnemyController
	add_child(enemy)
	enemy.set_physics_process(false)
	enemy.global_position = Vector2(121.2,101.4)
	enemy.current_hp = 1000
	var real_strike := LIGHTNING.spawn_ground_strike(self, Vector2(121.2,101.4), weapon, event)
	EffectScheduler.cancel_owner(real_strike)
	real_strike.set_process(false)
	var landings := [0]
	real_strike.ground_strike_landed.connect(func(): landings[0] += 1)
	real_strike._strike_ground(Vector2(121.2,101.4))
	check(get_tree().get_nodes_in_group("lightning_ground_arc_bursts").is_empty(), "real landing creates no ground arc")
	check(real_strike._path_pulses.is_empty() and real_strike._baked_strike != null and real_strike._ground_strike_impact_age == 0.0, "real ground strike plays baked R01 without building paths")
	check(landings[0] == 1 and enemy.current_hp < 1000, "landing signal and damage still occur")
	var hp_after := enemy.current_hp
	check(world.get_active_particle_count() == 900, "landing works with a full particle pool")
	real_strike._strike_ground(Vector2(121.2,101.4))
	check(enemy.current_hp == hp_after, "duplicate landing cannot deal damage twice")
	real_strike._process(0.21)
	check(enemy.current_hp == hp_after and real_strike._baked_rng_echoed and landings[0] == 1, "echo stays visual only")
	check(is_equal_approx(real_strike._baked_strike.age,0.21), "duplicate landing does not reset playback")
	GameGlobal.set_runtime_flag("battle_runtime_paused", true)
	real_strike._process(1.0)
	check(is_equal_approx(real_strike._baked_strike.age,0.21), "pause freezes baked lightning and sparks")
	GameGlobal.set_runtime_flag("battle_runtime_paused", false)
	real_strike._process(0.22)
	check(real_strike._baked_strike.is_active() and not real_strike.is_queued_for_deletion(), "spark tail survives main flash and ground arcs")
	real_strike._process(0.13)
	check(real_strike.is_queued_for_deletion(), "completed spark tail releases controller")
	check(get_tree().get_nodes_in_group("lightning_ground_arc_bursts").is_empty(), "real echo creates no ground arc")
	real_strike.free()
	enemy.free()
	chain.free()
	world.free()
	for burst in get_tree().get_nodes_in_group("lightning_hit_sprite_bursts"): burst.queue_free()
	AudioManager.stop_combat_sfx()
	for voice in AudioManager.get_children():
		if voice is AudioStreamPlayer:
			voice.stop()
			voice.stream = null
	weapon = null
	event = null
	for frame in 3: await get_tree().process_frame
	await get_tree().create_timer(0.3).timeout
	OS.delay_msec(120)
	CampProgression.end_transient_session()
	print("GROUND_ARC_TEST checks=",checks," failures=",failures)
	get_tree().quit(1 if failures else 0)
