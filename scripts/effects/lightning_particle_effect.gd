extends Node2D
class_name LightningParticleEffect
## 程序化法术链的闪电连接特效：像素折线路径 + 两次明灭后消失。

const PIXEL_BOLT = preload("res://scripts/effects/lightning_pixel_bolt.gd")
const VISUAL_BUDGET = preload("res://scripts/effects/effect_visual_budget.gd")
const BOLTS_PER_FRAME: int = 8

const STEP_SECONDS := 0.08
const FLASH_SECONDS := STEP_SECONDS * 2.0
const DARK_SECONDS := 0.04
const TOTAL_SECONDS := FLASH_SECONDS * 2.0 + DARK_SECONDS
const CONTROL_JITTER_PIXELS := 20.0
const CONTROL_POINT_SPACING := 24.0
const CONTROL_POINT_JITTER: float = 26.0

var _path_pulses: Array[Dictionary] = []
var _finished := false
static var _bolt_frame := -1
static var _bolt_count := 0


static func show_program_link(parent: Node, start: Vector2, finish: Vector2) -> void:
	if not is_instance_valid(parent) or not parent.is_inside_tree() or start.distance_squared_to(finish) <= 1.0:
		return
	var tier := VISUAL_BUDGET.claim_visual(parent, "lightning_chain", start)
	if tier == VISUAL_BUDGET.Tier.SUPPRESSED:
		return
	var effect := LightningParticleEffect.new()
	parent.add_child(effect)
	effect._emit_bolt(start, finish, true)
	AudioManager.play_enchantment_sfx("lightning")


func _ready() -> void:
	add_to_group("combat_particle_counters")
	CombatRenderWorld.set_world_layer(self, CombatRenderWorld.BEAM_Z)


func _emit_bolt(start_position: Vector2, end_position: Vector2, finish_after := false) -> void:
	if start_position.distance_squared_to(end_position) <= 1.0:
		return
	var frame := Engine.get_process_frames()
	if frame != _bolt_frame:
		_bolt_frame = frame
		_bolt_count = 0
	if _bolt_count >= BOLTS_PER_FRAME:
		EffectScheduler.schedule(0.0, Callable(self, "_emit_bolt").bind(start_position, end_position, finish_after), self)
		return
	_bolt_count += 1
	var bolt := _create_bolt_path(start_position, end_position)
	_path_pulses.append({"bolt": bolt, "age": 0.0})
	if finish_after:
		_finished = true


func _create_bolt_path(start_position: Vector2, end_position: Vector2) -> Node2D:
	var spacing := minf(CONTROL_POINT_SPACING, start_position.distance_to(end_position) * 0.5)
	var direction := start_position.direction_to(end_position)
	var jitter := minf(CONTROL_JITTER_PIXELS, start_position.distance_to(end_position) * 0.3)
	var controls := _build_bolt_control_points(start_position, end_position, direction, direction.orthogonal(), jitter / CONTROL_POINT_JITTER, spacing)
	var bolt := PIXEL_BOLT.new()
	for point in controls:
		bolt.points.append(to_local(point).round())
	bolt.base_alpha = 1.0
	bolt.rim_enabled = false
	bolt.cell_size = 2
	bolt.grid_origin = to_local(Vector2.ZERO)
	bolt.build(true)
	add_child(bolt)
	return bolt


func _build_bolt_control_points(
	start_position: Vector2,
	end_position: Vector2,
	_bolt_direction: Vector2,
	perpendicular: Vector2,
	jitter_multiplier: float = 1.0,
	spacing: float = CONTROL_POINT_SPACING
) -> Array[Vector2]:
	var distance := start_position.distance_to(end_position)
	var control_count := maxi(1, int(ceil(distance / spacing)))
	var control_points: Array[Vector2] = [start_position]
	for control_index in range(1, control_count):
		var t := float(control_index) / float(control_count)
		var envelope := pow(sin(t * PI), 0.65)
		var offset := randf_range(-CONTROL_POINT_JITTER, CONTROL_POINT_JITTER) * jitter_multiplier * envelope
		control_points.append(start_position.lerp(end_position, t) + perpendicular * offset)
	control_points.append(end_position)
	return control_points


static func alpha_at(age: float) -> float:
	if age < 0.0 or age >= TOTAL_SECONDS:
		return 0.0
	if age >= FLASH_SECONDS and age < FLASH_SECONDS + DARK_SECONDS:
		return 0.0
	var local_age := age if age < FLASH_SECONDS else age - FLASH_SECONDS - DARK_SECONDS
	if local_age < STEP_SECONDS:
		return 1.0
	return 0.6


func _process(delta: float) -> void:
	var profiled := FrameProfiler.begin()
	_process_body(delta)
	FrameProfiler.finish(&"fx_lightning", profiled)


func _process_body(delta: float) -> void:
	if bool(GameGlobal.get_runtime_flag("battle_runtime_paused", false)):
		return
	for index in range(_path_pulses.size() - 1, -1, -1):
		var pulse := _path_pulses[index]
		pulse.age += delta
		if pulse.age >= TOTAL_SECONDS:
			pulse.bolt.queue_free()
			_path_pulses.remove_at(index)
			continue
		pulse.bolt.modulate.a = alpha_at(pulse.age)
	if _finished and _path_pulses.is_empty():
		queue_free()


func get_active_particle_count() -> int:
	return 0
