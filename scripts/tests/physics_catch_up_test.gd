extends Node
## Guards the catch-up budget: a low frame rate must not slow the game down.
##
## Godot drops the simulated time a frame cannot catch up on, so with a
## `max_physics_steps_per_frame` cap of N the game clock -- physics and `_process`
## alike -- advances at
##
##   min(fps * N, physics_ticks_per_second) / physics_ticks_per_second
##
## of real time. That is the "walking in syrup" late waves had: the desktop cap of
## 2 already diluted at 30 FPS. This test paces the loop at a measured frame rate
## and proves (a) the old cap really dilates, (b) the shipped cap does not, and
## (c) the engine follows the formula, i.e. it drops the remainder instead of
## carrying a backlog that would later burst.
##
##   godot --headless --path . --log-file <project>/catch_up.log \
##     --scene res://scenes/tests/physics_catch_up_test.tscn
##
## Add `--mobile-ui` for the handheld path (30 Hz ticks). `--physics-steps=N` pins
## the cap for A/B runs.

## Long enough to average out pacing jitter, short enough to keep the run quick.
const MEASURE_SECONDS := 1.2
const MOVEMENT_MEASURE_SECONDS := 3.0
## Discard the partial frame and any backlog left over by the cap switch.
const SETTLE_SECONDS := 0.25
## Tolerance against the formula, in simulated seconds per real second.
const MODEL_TOLERANCE := 0.06

var checks := 0
var failures := 0

## Wall-clock-independent clock: `_process` delta is dilated together with physics,
## so accumulating it proves the whole game slows, not only character movement.
var _process_clock := 0.0
var _movement_player: PlayerController


func _process(delta: float) -> void:
	_process_clock += delta


func _ready() -> void:
	_begin.call_deferred()


func _begin() -> void:
	# WindowSettings applies its scale over two deferred hops; wait for a stable
	# loop before pacing it.
	await get_tree().process_frame
	await get_tree().process_frame
	await _run()


func check(value: bool, note: String) -> void:
	checks += 1
	if not value:
		failures += 1
		push_error("FAIL " + note)


func _run() -> void:
	var mobile := MobileProfile.is_mobile()
	var ticks := Engine.physics_ticks_per_second
	var old_cap := 1 if mobile else 2
	var new_cap := MobileProfile.catch_up_steps()

	check(Engine.max_physics_steps_per_frame == new_cap, "the profile owns the live catch-up cap")
	check(MobileProfile.has_catch_up_override() or new_cap >= 3, "the cap holds full speed well below the target frame rate")
	check(ticks == MobileProfile.MOBILE_PHYSICS_TICKS_PER_SECOND if mobile else ticks > MobileProfile.MOBILE_PHYSICS_TICKS_PER_SECOND, "handheld path ticks slower than desktop")
	if "--measure-movement" in OS.get_cmdline_user_args():
		_movement_player = preload("res://scenes/player/player_root.tscn").instantiate() as PlayerController
		_movement_player.auto_initialize_on_ready = false
		add_child(_movement_player)
		check(_movement_player.initialize_from_character("character_void_hunter"), "initialize the movement subject")
		_movement_player.set_mobile_move_direction(Vector2.RIGHT)

	# Frame rate where the old cap diluted but the shipped cap does not.
	var target_fps := maxi(4, int(round(float(ticks) * 0.4)))
	# Below the shipped cap's threshold: this is the residual slow motion, and it is
	# the only budget the cap can no longer buy back.
	var slow_fps := maxi(3, int(round(float(ticks) * 0.25)))

	var before := await _measure(old_cap, target_fps)
	var after := await _measure(new_cap, target_fps)
	var residual := await _measure(new_cap, slow_fps)
	var movement_control := {}
	if _movement_player != null:
		movement_control = {"before": _report(await _measure(old_cap, 60)), "after": _report(await _measure(new_cap, 60))}
		_movement_player.set_mobile_move_direction(Vector2.ZERO)

	Engine.max_fps = 0
	Engine.max_physics_steps_per_frame = new_cap

	for phase in [before, after, residual]:
		check(absf(phase.sim_rate - phase.model) <= MODEL_TOLERANCE,
			"physics clock follows min(fps x steps, ticks) / ticks at %.1f FPS with %d steps (%.3f vs %.3f)" % [
				phase.fps, phase.cap, phase.sim_rate, phase.model])
		check(absf(phase.clock_rate - phase.model) <= MODEL_TOLERANCE,
			"the process clock dilates with physics at %.1f FPS with %d steps (%.3f vs %.3f)" % [
				phase.fps, phase.cap, phase.clock_rate, phase.model])

	# An override is an A/B hook, not the shipped setting: those two claims only
	# hold for the cap the profile actually applies.
	if not MobileProfile.has_catch_up_override():
		check(after.sim_rate >= 0.97, "the shipped cap keeps full speed at %.1f FPS (got %.3f)" % [after.fps, after.sim_rate])
		check(after.clock_rate >= 0.97, "the whole game clock keeps full speed at %.1f FPS (got %.3f)" % [after.fps, after.clock_rate])
		check(before.sim_rate <= after.sim_rate - 0.15,
			"the old %d-step cap was dilating at the same frame rate (%.3f vs %.3f)" % [old_cap, before.sim_rate, after.sim_rate])
		check(residual.sim_rate < after.sim_rate - 0.15,
			"the cap still bounds the worst frame rate instead of catching up forever (%.3f at %.1f FPS)" % [residual.sim_rate, residual.fps])

	print("PHYSICS_CATCH_UP_TEST ", JSON.stringify({
		"mode": "mobile" if mobile else "desktop",
		"ticks": ticks, "cap": new_cap, "old_cap": old_cap,
		"override": MobileProfile.has_catch_up_override(),
		"before": _report(before), "after": _report(after), "residual": _report(residual),
		"movement_control": movement_control,
		"checks": checks, "failures": failures,
	}))
	get_tree().quit(0 if failures == 0 else 1)


func _report(phase: Dictionary) -> Dictionary:
	var report := {
		"cap": phase.cap, "fps": snappedf(phase.fps, 0.1),
		"sim_rate": snappedf(phase.sim_rate, 0.001),
		"clock_rate": snappedf(phase.clock_rate, 0.001),
		"model": snappedf(phase.model, 0.001),
	}
	if phase.has("movement"):
		report["movement"] = phase.movement
	return report


## Paces the loop at `fps`, pins the catch-up cap for the whole phase and measures
## how much simulated time one second of real time bought.
func _measure(cap: int, fps: int) -> Dictionary:
	Engine.max_physics_steps_per_frame = cap
	Engine.max_fps = fps
	await _wait_wall(SETTLE_SECONDS)
	var wall_start := Time.get_ticks_usec()
	var physics_start := Engine.get_physics_frames()
	var process_start := Engine.get_process_frames()
	var clock_start := _process_clock
	var position_start := _movement_player.global_position if _movement_player != null else Vector2.ZERO
	await _wait_wall(MOVEMENT_MEASURE_SECONDS if _movement_player != null else MEASURE_SECONDS)
	var wall := float(Time.get_ticks_usec() - wall_start) / 1000000.0
	var simulated := float(Engine.get_physics_frames() - physics_start) / float(Engine.physics_ticks_per_second)
	var real_fps := float(Engine.get_process_frames() - process_start) / wall
	var phase := {
		"cap": cap,
		"wall": wall,
		"fps": real_fps,
		"sim_rate": simulated / wall,
		"clock_rate": (_process_clock - clock_start) / wall,
		"model": minf(real_fps * float(cap), float(Engine.physics_ticks_per_second)) / float(Engine.physics_ticks_per_second),
	}
	if _movement_player != null:
		var displacement := _movement_player.global_position - position_start
		var speed := _movement_player.get_stat("move_speed")
		check(simulated > 0.0 and absf(displacement.x - speed * simulated) <= 0.5 and is_zero_approx(displacement.y), "real player moves at configured speed per simulated second")
		phase["movement"] = {
			"wall_seconds": snappedf(wall, 0.001), "distance_px": snappedf(displacement.x, 0.01),
			"px_per_wall_second": snappedf(displacement.x / wall, 0.01),
			"px_per_sim_second": snappedf(displacement.x / maxf(simulated, 0.001), 0.01),
			"configured_px_per_sim_second": speed,
		}
	return phase


func _wait_wall(seconds: float) -> void:
	# Wall clock, never process time: the process clock is exactly what dilates.
	var deadline := Time.get_ticks_usec() + int(seconds * 1000000.0)
	while Time.get_ticks_usec() < deadline:
		await get_tree().process_frame
