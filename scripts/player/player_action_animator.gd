extends RefCounted
class_name PlayerActionAnimator
## Visual-only actions. Movement and collision remain on PlayerController.
const PIXEL_MINIFY = preload("res://shaders/player/pixel_minify.gdshader")
const DISPLAY_SCALE := 1.5
## Effective on-screen scale. Rooms that show the same 72px sheet at 2x (the bunker
## safe room) raise this before/after setup; the battle keeps the default.
var display_scale := DISPLAY_SCALE
const GROUND_ANCHOR := Vector2(0.0, 41.0)

var enabled := false
var use_move_for_actions := false
var locomotion_only := false
var current_clip := "idle"
var current_frame := 0
var action := ""
var facing_direction := Vector2.ZERO
var _elapsed := 0.0
var _action_hold_at := -1.0
var _action_hold_speed := 1.0
var _move_time := 0.0
var _hold_time := 0.0
var _loop_time := 0.0
var _moving := false
var _sprite: Sprite2D
var _base_position := Vector2.ZERO
var _authored_scale := 1.0
var _clips: Dictionary = {}
var _sustains: Array[Dictionary] = []
var _minify_material: ShaderMaterial


func configure(sprite: Sprite2D, visuals: Dictionary) -> void:
	_sprite = sprite
	enabled = false
	locomotion_only = bool(visuals.get("locomotion_only", false))
	use_move_for_actions = not locomotion_only and bool(visuals.get("use_move_for_actions", false))
	_clips.clear()
	reset()
	if sprite == null:
		return
	if sprite.material == _minify_material:
		sprite.material = null
	sprite.scale = Vector2.ONE * display_scale
	sprite.position = Vector2.ZERO
	_base_position = Vector2.ZERO
	var clips: Dictionary
	var path := str(visuals.get("action_animations", ""))
	if use_move_for_actions or (locomotion_only and path.is_empty()):
		clips = {
			"idle": {"texture": visuals.get("idle", ""), "frames": visuals.get("idle_frames", 1), "fps": visuals.get("idle_fps", 1)},
			"move": {"texture": visuals.get("walk", ""), "frames": visuals.get("walk_frames", 1), "fps": visuals.get("walk_fps", 1)},
		}
	else:
		if path.is_empty() or not FileAccess.file_exists(path):
			return
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
		if not parsed is Dictionary:
			return
		clips = parsed.get("clips", {})
	for key: String in clips:
		var clip: Dictionary = clips[key].duplicate(true)
		if key == "idle" and visuals.has("idle_fps"):
			clip.fps = visuals.idle_fps
		elif key == "move" and visuals.has("walk_fps"):
			clip.fps = visuals.walk_fps
		var texture_path := str(clip.get("texture", ""))
		if not ResourceLoader.exists(texture_path):
			push_error("[PlayerActionAnimator] missing texture: " + texture_path)
			return
		clip.texture = load(texture_path) as Texture2D
		_clips[key] = clip
	enabled = _clips.has_all(["idle", "move"]) and (locomotion_only or use_move_for_actions or _clips.has_all(["attack", "move_attack", "sustain", "move_sustain", "jump_forward", "jump_backward"]))
	if not enabled:
		return
	if bool(visuals.get("preserve_pixel_outline", false)):
		if _minify_material == null:
			_minify_material = ShaderMaterial.new()
			_minify_material.shader = PIXEL_MINIFY
		sprite.material = _minify_material
	_authored_scale = float(visuals.get("action_scale_percent", 50)) / 100.0
	var offset: Array = visuals.get("action_offset", [0.0, -4.0])
	_base_position = Vector2(float(offset[0]), float(offset[1]))
	_show("idle", 0)


func get_frame_layouts() -> Array[Dictionary]:
	var layouts: Array[Dictionary] = []
	for clip: Dictionary in _clips.values():
		layouts.append({"texture": clip.texture, "grid": Vector2i(int(clip.get("frames", 1)), 1)})
	return layouts


func reset() -> void:
	_reset_actions()
	_loop_time = 0.0
	if enabled and is_instance_valid(_sprite):
		_show("idle", 0)


func finish_mobility_action() -> void:
	if action not in ["jump_forward", "jump_backward"]:
		return
	if locomotion_only:
		_reset_actions()
	else:
		reset()


func _reset_actions() -> void:
	action = ""
	_action_hold_at = -1.0
	facing_direction = Vector2.ZERO
	_elapsed = 0.0
	_move_time = 0.0
	_hold_time = 0.0
	_sustains.clear()


func play(next: String, direction: Vector2 = Vector2.ZERO) -> void:
	if not enabled or (not use_move_for_actions and not _clips.has(next)):
		return
	# Every new request replaces the prior action, including the same action.
	action = next
	_action_hold_at = -1.0
	facing_direction = direction
	_elapsed = 0.0
	if use_move_for_actions:
		_show_loop("move", 0.0)
	else:
		_show(next, 0)


func hold_action_at(seconds: float, playback_speed: float = 1.0) -> void:
	if use_move_for_actions:
		return
	_action_hold_at = maxf(0.0, seconds)
	_action_hold_speed = maxf(0.01, playback_speed)


func resume_action() -> void:
	_action_hold_at = -1.0


func start_sustain(source: Node = null, seconds: float = 0.0, direction: Vector2 = Vector2.ZERO) -> void:
	if not enabled or locomotion_only:
		return
	_sustains.append({"source": weakref(source) if is_instance_valid(source) else null,
		"remaining": seconds, "timed": seconds > 0.0, "direction": direction})
	action = "sustain_enter"
	_action_hold_at = -1.0
	facing_direction = direction
	_elapsed = 0.0
	_hold_time = 0.0
	if use_move_for_actions:
		_show_loop("move", 0.0)
	else:
		_show("sustain", 0)


func tick(delta: float, moving: bool, mobility: bool = false) -> void:
	if not enabled or not is_instance_valid(_sprite):
		return
	if locomotion_only:
		_show_loop("move" if moving else "idle", delta)
	_moving = moving
	_move_time = _move_time + delta if moving else 0.0
	_hold_time += delta
	# Only the approach to a held pose uses this speed; landing resumes normally.
	_elapsed += delta * (_action_hold_speed if _action_hold_at >= 0.0 else 1.0)
	if _action_hold_at >= 0.0:
		_elapsed = minf(_elapsed, _action_hold_at)
	for index in range(_sustains.size() - 1, -1, -1):
		var state := _sustains[index]
		state.remaining = float(state.remaining) - delta
		var live: Variant = state.source.get_ref() if state.source is WeakRef else null
		var active := false
		if bool(state.timed):
			active = float(state.remaining) > 0.0
		elif is_instance_valid(live) and not live.is_queued_for_deletion() and not live.cancelled:
			if live is CopperLamp:
				active = live.burst_active
			elif live is MutantTentacle:
				active = live.attacking
			elif live is MeteorFlail:
				active = live.is_swinging()
			elif live.has_method("is_attacking"):
				active = live.is_attacking()
		if not active:
			_sustains.remove_at(index)
	if use_move_for_actions:
		_tick_move_actions(delta, moving, mobility)
		return
	if action in ["sustain_enter", "sustain_hold"] and _sustains.is_empty():
		action = "sustain_exit"
		_elapsed = 0.0
	if action in ["sustain_enter", "sustain_hold"]:
		_update_sustain_facing()
	if action == "sustain_enter":
		if _elapsed < 4.0 / _fps("sustain"):
			_show("sustain", mini(3, int(_elapsed * _fps("sustain"))))
			return
		action = "sustain_hold"
	if action == "sustain_hold":
		if moving:
			_show("move_sustain", int(_move_time * _fps("move_sustain")) % _count("move_sustain"))
		else:
			_show("sustain", 4 + int(_hold_time * 3.0) % 2)
		return
	if action == "sustain_exit":
		if _elapsed < 2.0 / _fps("sustain"):
			_show("sustain", 6 + mini(1, int(_elapsed * _fps("sustain"))))
			return
		action = ""
	elif not action.is_empty():
		var frame := _frame_at_time(action, _elapsed)
		if frame < _count(action):
			_show(action, frame)
			return
		action = ""
	if not _sustains.is_empty():
		# Resume the hold, not the interrupted windup or an expired action.
		action = "sustain_hold"
		_update_sustain_facing()
		if moving:
			_show("move_sustain", int(_move_time * _fps("move_sustain")) % _count("move_sustain"))
		else:
			_show("sustain", 4 + int(_hold_time * 3.0) % 2)
	elif locomotion_only:
		facing_direction = Vector2.ZERO
	elif moving:
		facing_direction = Vector2.ZERO
		_show("move", int(_move_time * _fps("move")) % _count("move"))
	else:
		facing_direction = Vector2.ZERO
		_show_loop("idle", delta)


func _tick_move_actions(delta: float, moving: bool, mobility: bool) -> void:
	var action_held := (action == "sustain_enter" and not _sustains.is_empty()) or (mobility and action.begins_with("jump_"))
	if not action_held and _elapsed >= _count("move") / _fps("move"):
		action = ""
	if not _sustains.is_empty() and (action.is_empty() or action == "sustain_enter"):
		action = "sustain_enter"
		_update_sustain_facing()
	if action.is_empty():
		facing_direction = Vector2.ZERO
	_show_loop("move" if moving or mobility or not action.is_empty() else "idle", delta)


func _show_loop(clip: String, delta: float) -> void:
	if current_clip == clip:
		_loop_time += delta
	else:
		_loop_time = 0.0
	_show(clip, int(_loop_time * _fps(clip) + 0.000001) % _count(clip))


func _update_sustain_facing() -> void:
	# The latest live sustain owns the pose, including after an interrupt ends.
	var state: Dictionary = _sustains.back()
	var direction: Vector2 = state.direction
	var live: Variant = state.source.get_ref() if state.source is WeakRef else null
	if is_instance_valid(live) and live is CopperLamp:
		direction = live.heading
	if not is_zero_approx(direction.x):
		facing_direction = direction


func _fps(clip: String) -> float:
	return maxf(0.1, float(_clips[clip].get("fps", 10.0)))


func _count(clip: String) -> int:
	return maxi(1, int(_clips[clip].get("frames", 1)))


func _frame_at_time(clip: String, seconds: float) -> int:
	var durations: Array = _clips[clip].get("frame_durations", [])
	if durations.size() == _count(clip):
		var end := 0.0
		for index in durations.size():
			end += maxf(0.001, float(durations[index]))
			if seconds < end - 0.000001:
				return index
		return _count(clip)
	return int(seconds * _fps(clip))


func _show(clip: String, frame: int) -> void:
	if locomotion_only and clip not in ["idle", "move"]:
		return
	var frame_count := _count(clip)
	if current_clip != clip or _sprite.texture != _clips[clip].texture or _sprite.hframes != frame_count:
		_sprite.frame = 0
		_sprite.hframes = 1
		_sprite.vframes = 1
		_sprite.texture = _clips[clip].texture
		_sprite.hframes = frame_count
	current_clip = clip
	current_frame = clampi(frame, 0, frame_count - 1)
	_sprite.frame = current_frame
	var offset: Array = _clips[clip].get("offset", [0.0, 0.0])
	var authored_position := _base_position + Vector2(float(offset[0]), float(offset[1]))
	var authored_scale := maxf(0.01, _authored_scale * float(_clips[clip].get("scale_multiplier", 1.0)))
	_sprite.position = GROUND_ANCHOR + (authored_position - GROUND_ANCHOR) * (display_scale / authored_scale)


## Switch the on-screen scale at runtime (e.g. the bunker room shows the 72px sheet at
## 2x). The sprite scale and the ground anchor are both re-applied, so the feet stay put.
func apply_display_scale(scale: float) -> void:
	display_scale = maxf(0.01, scale)
	if _sprite == null:
		return
	_sprite.scale = Vector2.ONE * display_scale
	if _clips.has(current_clip):
		_show(current_clip, current_frame)
