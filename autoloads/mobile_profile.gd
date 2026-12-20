extends Node
## One switch for the mobile presentation and input model.
##
## Every mobile branch asks this node instead of OS.has_feature("mobile"), so a
## desktop run can exercise the phone layout with `--mobile-ui`. While the mode
## is off every answer here is the historical desktop one, which keeps this
## branch mergeable with master.

const FORCE_ARG := "--mobile-ui"
const SCALE_ARG_PREFIX := "--mobile-ui-scale="
const PHYSICS_STEPS_ARG_PREFIX := "--physics-steps="
## The UI layout still uses its authored 1080-line coordinates.
const UI_LAYOUT_SCALE := 0.5
## Phones lift the authored UI into a readable range.
const DEFAULT_UI_SCALE := 1.45
## Clearance above the handheld home-indicator strip, in logical pixels.
const BOTTOM_INSET := 16.0
## Handhelds run the simulation at the rate they can afford instead of paying for
## a full 60 Hz tick set on every rendered frame. Measured on the seven-weapon
## stress scene: the 60 Hz path reached 39 FPS and the 30 Hz path 51 FPS, and the
## catch-up loop that produced the 150-330 ms spikes disappears once a frame is
## capped to a few steps instead of chasing every missed tick.
const MOBILE_PHYSICS_TICKS_PER_SECOND := 30
## How many physics ticks one rendered frame may run. Godot drops the time a frame
## cannot catch up on, so this cap is also the frame rate below which the whole
## game slows down:
##
##   simulated seconds / real seconds = min(fps * steps, ticks) / ticks
##
## Measured (paced headless run, physics_catch_up_test): at 24 FPS a cap of 2 runs
## the clock at 0.80x and a cap of 3 at 1.00x; the engine really does drop the
## remainder rather than carrying a backlog. With 3 steps full speed holds down to
## 20 FPS at 60 Hz and down to 10 FPS at 30 Hz; the previous 2 (desktop) / 1
## (handheld) already diluted at 30 FPS, which is why late waves felt like walking
## in syrup. Physics work per second does not change at or above those frame rates
## -- the tick rate, not the cap, decides how many ticks a healthy second contains
## -- so the extra steps are only spent inside the band that used to slow down.
const MAX_PHYSICS_STEPS := 3

var ui_scale := 1.0

var _forced := false
var _scale_override := 0.0
var _physics_steps_override := 0


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	_forced = FORCE_ARG in args
	for arg in args:
		if arg.begins_with(SCALE_ARG_PREFIX):
			_scale_override = float(arg.trim_prefix(SCALE_ARG_PREFIX))
		elif arg.begins_with(PHYSICS_STEPS_ARG_PREFIX):
			# A/B hook: pins the catch-up cap so a run can reproduce an older one.
			_physics_steps_override = clampi(int(arg.trim_prefix(PHYSICS_STEPS_ARG_PREFIX)), 1, 16)
	ui_scale = _scale_override if _scale_override > 0.0 else DEFAULT_UI_SCALE if is_mobile() else 1.0
	apply_simulation_budget()
	if get_tree() != null and get_tree().root != null:
		apply_to_window(get_tree().root)


## Keeps the simulation inside the frame the device can actually render. The cap
## is what bounds a slow frame: an unbounded catch-up loop turned a 45 ms frame
## into a 300 ms one because every long frame queued more physics behind it. It is
## deliberately not 1 -- one step deletes simulated time the moment a frame misses
## 33 ms, which is the slow motion this budget is supposed to prevent.
func apply_simulation_budget() -> void:
	if is_mobile():
		Engine.physics_ticks_per_second = MOBILE_PHYSICS_TICKS_PER_SECOND
	Engine.max_physics_steps_per_frame = catch_up_steps()


## Physics ticks a single rendered frame may run. See MAX_PHYSICS_STEPS for the
## frame rate this holds full speed down to. `--physics-steps=N` pins it.
func catch_up_steps() -> int:
	if _physics_steps_override > 0:
		return _physics_steps_override
	return MAX_PHYSICS_STEPS


func has_catch_up_override() -> bool:
	return _physics_steps_override > 0


func apply_to_window(window: Window) -> void:
	## WindowSettings re-applies this whenever the display settings change; the
	## profile sets it first so the very first frame is already readable.
	if window == null:
		return
	window.content_scale_factor = ui_scale * UI_LAYOUT_SCALE
	# A 20:9 handheld is wider than the 16:9 canvas. Expanding keeps the vertical
	# field of view and lets the extra width show more battlefield instead of
	# letterboxing 240 px on each side. Desktop keeps the authored aspect.
	window.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND if is_mobile() else Window.CONTENT_SCALE_ASPECT_KEEP
	# The mobile UI owns the whole display. Capture hosts keep their requested
	# dimensions on a private desktop instead of changing the native window mode.
	if is_mobile() and DisplayServer.get_name() != "headless" and not window.is_embedded() \
			and not "--background-capture" in OS.get_cmdline_user_args():
		window.mode = Window.MODE_FULLSCREEN


func is_mobile() -> bool:
	## Presentation and input model. Also true under `--mobile-ui` on desktop.
	return _forced or OS.has_feature("mobile")


func is_device() -> bool:
	## Real handheld hardware only; presentation locks also apply in preview mode.
	return not _forced and OS.has_feature("mobile")


func is_forced() -> bool:
	## A desktop run pretending to be a phone; useful for screenshot reviews.
	return _forced


func uses_pointer() -> bool:
	return not is_mobile()


func bottom_inset() -> float:
	## Handhelds reserve a home-indicator strip at the bottom edge. The value is
	## in logical pixels and stays adjustable until a device pass measures it.
	return BOTTOM_INSET if is_mobile() else 0.0


func weapon_available(weapon_id: String) -> bool:
	## A phone has one stick and no aim pointer, so steering weapons are never
	## offered there. Copies that already exist are dropped by
	## WeaponLoadout.sanitize_for_platform().
	if not is_mobile() or weapon_id.is_empty():
		return true
	var data := DataRegistry.get_record("weapons", weapon_id)
	if data.is_empty():
		return true
	return str(data.get("projectile_behavior", "")) not in WeaponInstance.MOBILITY_BEHAVIORS
