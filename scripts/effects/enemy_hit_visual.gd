extends Node
## Presentation offset is independent of animation pose, jump height and collision.
const WHITE_SHADER = preload("res://assets/shaders/enemy_hit_white.gdshader")
const SHAKE_SECONDS := 0.18
const SHAKE_PIXELS := 14.0 / 3.0
const WHITE_HOLD_SECONDS := 0.07
const WHITE_FADE_SECONDS := 0.05
const DIRECTIONS := [Vector2(1, -0.35), Vector2(-1, 0.55), Vector2(0.65, 1), Vector2(-0.8, -0.7)]

var sprite: Sprite2D
var elapsed := SHAKE_SECONDS
var applied_offset := Vector2.ZERO
var white_material: ShaderMaterial
var original_material: Material
var flash_white := false
var _pulse_frame := -1
var _pulse_offset := Vector2.ZERO
var _pulse_transform := Transform2D.IDENTITY
var _pulse_material: Material


func _ready() -> void:
	sprite = get_parent().get_node_or_null("Sprite2D") as Sprite2D
	process_priority = 5 # After animation, before the armor outline copies sprite.offset.
	set_process(false)


func pulse(allow_white: bool) -> void:
	if not is_instance_valid(sprite): return
	var frame := Engine.get_process_frames()
	# Repeated contacts in one frame restart the same pose. Avoid resubmitting
	# identical offsets/material uniforms, but respect animation or material edits
	# made between damage callbacks. Damage and its signals remain synchronous.
	if frame == _pulse_frame and elapsed == 0.0 and flash_white == allow_white and is_processing() \
			and sprite.offset == _pulse_offset and sprite.global_transform == _pulse_transform \
			and sprite.material == _pulse_material:
		return
	elapsed = 0.0
	_pulse_frame = frame
	flash_white = allow_white
	if flash_white:
		if white_material == null:
			white_material = ShaderMaterial.new()
			white_material.shader = WHITE_SHADER
		if sprite.material != white_material:
			original_material = sprite.material
		sprite.material = white_material
	set_process(true)
	_sync()
	_pulse_offset = sprite.offset
	_pulse_transform = sprite.global_transform
	_pulse_material = sprite.material


func _process(delta: float) -> void:
	var profiled := FrameProfiler.begin()
	_process_body(delta)
	FrameProfiler.finish(&"fx_hit_feedback", profiled)


func _process_body(delta: float) -> void:
	if bool(GameGlobal.get_runtime_flag("battle_runtime_paused", false)): return
	# The current frame's delta predates contact; always draw the full white pose once.
	if Engine.get_process_frames() == _pulse_frame: return
	elapsed = minf(elapsed + delta, SHAKE_SECONDS)
	_sync()
	if elapsed >= SHAKE_SECONDS: reset()


func _sync() -> void:
	if not is_instance_valid(sprite): return
	sprite.offset -= applied_offset
	var strength := pow(1.0 - clampf(elapsed / SHAKE_SECONDS, 0.0, 1.0), 1.5)
	var direction: Vector2 = DIRECTIONS[int(elapsed * 60.0) % DIRECTIONS.size()]
	var world_offset := (direction * SHAKE_PIXELS * strength).round()
	# Basis only: never cache/restore the animation's position or scale.
	applied_offset = sprite.global_transform.affine_inverse().basis_xform(world_offset)
	sprite.offset += applied_offset
	if flash_white and sprite.material == white_material:
		var amount := 1.0 - clampf((elapsed - WHITE_HOLD_SECONDS) / WHITE_FADE_SECONDS, 0.0, 1.0)
		white_material.set_shader_parameter("white_amount", amount)
		if amount <= 0.0: sprite.material = original_material


func reset() -> void:
	var actor := get_parent()
	if actor != null and actor.has_method("_cancel_pending_hit_visual"):
		actor._cancel_pending_hit_visual()
	if is_instance_valid(sprite):
		sprite.offset -= applied_offset
		if sprite.material == white_material and white_material != null:
			sprite.material = original_material
	applied_offset = Vector2.ZERO
	elapsed = SHAKE_SECONDS
	set_process(false)


func _exit_tree() -> void:
	reset()
