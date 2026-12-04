extends Node2D

const GPU_SHADER = preload("res://assets/shaders/particle_gpu.gdshader")
const SQUARE_PNG = preload("res://assets/effects/pixel_baked/particle_square.png")
const CIRCLE_PNG = preload("res://assets/effects/pixel_baked/particle_circle.png")
var _gpu_clock := 0.0
var _gpu_birth := PackedFloat32Array()
var _gpu_pending := PackedInt32Array()
var _gpu_pending_flags := PackedByteArray()
var _gpu_image: Image
var _gpu_texture: ImageTexture
var _gpu_material: ShaderMaterial


const PARTICLE_EVENT_SCRIPT = preload("res://scripts/effects/particle_event.gd")
const PARTICLE_EMITTER_RUNTIME_SCRIPT = preload("res://scripts/effects/particle_emitter_runtime.gd")
const PARTICLE_WORLD_PATH: String = "res://scripts/effects/particle_world.gd"
const PARTICLE_LIGHT_FIELD_PATH: String = "res://scripts/effects/particle_light_field.gd"

const MAX_PARTICLES: int = 900
const BATCH = preload("res://scripts/effects/pixel_particle_batch.gd")
const PROFILE_DEFINITIONS: Dictionary = {
	"impact_green": {
		"count": 26,
		"speed": Vector2(72.0, 205.0),
		"gravity": Vector2(0.0, 1.0),
		"gravity_strength": Vector2(55.0, 135.0),
		"drag": Vector2(30.0, 76.0),
		"size_min": Vector2(5.0, 5.0),
		"size_max": Vector2(9.0, 9.0),
		"lifetime": Vector2(0.36, 0.62),
		"spread_radians": PI * 0.72,
		"initial_radius": 4.5,
		"alpha": 1.0,
		"colors": [
			Color(0.17, 0.38, 0.27, 1.0),
			Color(0.22, 0.49, 0.32, 1.0),
			Color(0.28, 0.57, 0.37, 1.0),
			Color(0.35, 0.65, 0.42, 1.0),
			Color(0.43, 0.72, 0.48, 1.0),
			Color(0.25, 0.52, 0.46, 1.0),
		],
	},
	"projectile_trail": {
		"count": 1,
		"speed": Vector2(8.0, 28.0),
		"gravity": Vector2.ZERO,
		"gravity_strength": Vector2.ZERO,
		"drag": Vector2(18.0, 36.0),
		"size_min": Vector2(2.0, 2.0),
		"size_max": Vector2(4.0, 4.0),
		"lifetime": Vector2(0.10, 0.20),
		"spread_radians": PI * 0.45,
		"initial_radius": 1.5,
		"alpha": 0.62,
		"colors": [Color(0.43, 0.72, 0.48, 1.0)],
	},
	"impact_terrain": {
		"count": 9,
		"speed": Vector2(28.0, 92.0),
		"gravity": Vector2(0.0, 1.0),
		"gravity_strength": Vector2(80.0, 160.0),
		"drag": Vector2(25.0, 60.0),
		"size_min": Vector2(3.0, 3.0),
		"size_max": Vector2(6.0, 6.0),
		"lifetime": Vector2(0.24, 0.44),
		"spread_radians": PI * 0.85,
		"initial_radius": 2.0,
		"alpha": 0.94,
		"colors": [
			Color(0.36, 0.25, 0.16, 1.0),
			Color(0.50, 0.36, 0.21, 1.0),
			Color(0.63, 0.48, 0.30, 1.0),
			Color(0.46, 0.46, 0.38, 1.0),
		],
	},

	"fire_flame": {
		"count": 5,
		"speed": Vector2(18.0, 76.0),
		"gravity": Vector2(0.0, -1.0),
		"gravity_strength": Vector2(24.0, 68.0),
		"drag": Vector2(12.0, 34.0),
		"size_min": Vector2(3.0, 3.0),
		"size_max": Vector2(7.0, 7.0),
		"lifetime": Vector2(0.18, 0.42),
		"spread_radians": PI,
		"initial_radius": 12.0,
		"alpha": 0.90,
		"shape": "square",
		"glow": 1.4,
		"light_color": Color(1.0, 0.22, 0.04, 1.0),
		"light_energy": 0.0,
		"light_radius": 52.0,
		"colors": [Color(1.0, 0.22, 0.02, 1.0), Color(1.0, 0.55, 0.04, 1.0), Color(1.0, 0.88, 0.20, 1.0)],
		"fire_distribution": "triangle",
		"fire_half_width": 32.0,
		"fire_height": 42.0,
		"fire_edge_power": 0.85,
		"fire_center_lifetime": Vector2(0.45, 0.75),
		"fire_edge_lifetime": Vector2(0.18, 0.35),
		"fire_mid_color": Color(1.0, 0.66, 0.06, 1.0),
		"fire_end_color": Color(1.0, 0.94, 0.62, 1.0),
	},
	"fire_pool_flame": {
		"count": 2,
		"speed": Vector2(26.0, 76.0),
		"gravity": Vector2(0.0, -1.0),
		"gravity_strength": Vector2(20.0, 60.0),
		"drag": Vector2(12.0, 30.0),
		"size_min": Vector2(6.0, 6.0),
		"size_max": Vector2(12.0, 12.0),
		"lifetime": Vector2(0.76, 1.56),
		"spread_radians": PI * 0.30,
		"initial_radius": 4.0,
		"spawn_shape": "ellipse",
		"spawn_extent": Vector2(32.0, 3.0),
		"alpha": 0.94,
		"rotation_jitter": 0.16,
		"shape": "square",
		"glow": 0.58,
		"glow_shape": "streak",
		"light_color": Color(1.0, 0.24, 0.04, 1.0),
		"light_energy": 0.0,
		"light_radius": 42.0,
		"colors": [Color(0.76, 0.05, 0.01, 1.0), Color(1.0, 0.16, 0.01, 1.0), Color(1.0, 0.38, 0.01, 1.0)],
		"end_colors": [Color(1.0, 0.28, 0.01, 1.0), Color(1.0, 0.58, 0.02, 1.0), Color(1.0, 0.82, 0.16, 1.0)],
		"fire_distribution": "triangle",
		"fire_half_width": 16.0,
		"fire_height": 180.0,
		"fire_rise_multiplier": 2.2,
		"fire_edge_power": 0.85,
		"fire_center_lifetime": Vector2(0.90, 1.50),
		"fire_edge_lifetime": Vector2(0.36, 0.70),
		"fire_mid_color": Color(1.0, 0.66, 0.06, 1.0),
		"fire_end_color": Color(1.0, 0.94, 0.62, 1.0),
	},
	"fire_pool_base": {
		"count": 5,
		"speed": Vector2(8.0, 30.0),
		"gravity": Vector2(0.0, -1.0),
		"gravity_strength": Vector2(6.0, 26.0),
		"drag": Vector2(18.0, 38.0),
		"size_min": Vector2(4.0, 4.0),
		"size_max": Vector2(8.0, 8.0),
		"lifetime": Vector2(0.68, 1.32),
		"spread_radians": PI * 0.16,
		"initial_radius": 2.0,
		"spawn_shape": "ellipse",
		"spawn_extent": Vector2(34.0, 4.0),
		"alpha": 0.88,
		"rotation_jitter": 0.08,
		"glow": 0.45,
		"glow_shape": "streak",
		"colors": [Color(0.52, 0.02, 0.005, 1.0), Color(0.76, 0.05, 0.005, 1.0), Color(0.96, 0.12, 0.01, 1.0)],
		"end_colors": [Color(0.90, 0.10, 0.01, 1.0), Color(1.0, 0.24, 0.01, 1.0), Color(1.0, 0.46, 0.02, 1.0)],
		"fire_distribution": "triangle",
		"fire_half_width": 17.0,
		"fire_height": 128.0,
		"fire_rise_multiplier": 1.8,
		"fire_edge_power": 0.8,
		"fire_center_lifetime": Vector2(0.80, 1.24),
		"fire_edge_lifetime": Vector2(0.32, 0.60),
		"fire_mid_color": Color(1.0, 0.58, 0.03, 1.0),
		"fire_end_color": Color(1.0, 0.86, 0.34, 1.0),
	},
	"fire_pool_tongue": {
		"count": 3,
		"speed": Vector2(32.0, 96.0),
		"gravity": Vector2(0.0, -1.0),
		"gravity_strength": Vector2(42.0, 100.0),
		"drag": Vector2(20.0, 46.0),
		"size_min": Vector2(4.0, 4.0),
		"size_max": Vector2(9.0, 9.0),
		"lifetime": Vector2(0.68, 1.56),
		"spread_radians": PI * 0.23,
		"initial_radius": 3.0,
		"spawn_shape": "ellipse",
		"spawn_extent": Vector2(34.0, 4.0),
		"alpha": 0.95,
		"rotation_jitter": 0.16,
		"shape": "square",
		"glow": 0.68,
		"glow_shape": "streak",
		"colors": [Color(1.0, 0.14, 0.01, 1.0), Color(1.0, 0.32, 0.01, 1.0), Color(1.0, 0.56, 0.02, 1.0)],
		"end_colors": [Color(1.0, 0.44, 0.01, 1.0), Color(1.0, 0.70, 0.04, 1.0), Color(1.0, 0.92, 0.24, 1.0)],
		"fire_distribution": "triangle",
		"fire_half_width": 17.0,
		"fire_height": 240.0,
		"fire_rise_multiplier": 2.5,
		"fire_edge_power": 0.9,
		"fire_center_lifetime": Vector2(0.96, 1.56),
		"fire_edge_lifetime": Vector2(0.36, 0.68),
		"fire_mid_color": Color(1.0, 0.68, 0.05, 1.0),
		"fire_end_color": Color(1.0, 0.96, 0.68, 1.0),
	},
	"fire_pool_core": {
		"count": 3,
		"speed": Vector2(24.0, 74.0),
		"gravity": Vector2(0.0, -1.0),
		"gravity_strength": Vector2(26.0, 70.0),
		"drag": Vector2(18.0, 42.0),
		"size_min": Vector2(3.0, 3.0),
		"size_max": Vector2(7.0, 7.0),
		"lifetime": Vector2(0.56, 1.16),
		"spread_radians": PI * 0.16,
		"initial_radius": 2.0,
		"spawn_shape": "ellipse",
		"spawn_extent": Vector2(26.0, 3.0),
		"alpha": 0.98,
		"rotation_jitter": 0.12,
		"shape": "square",
		"glow": 0.92,
		"glow_shape": "streak",
		"colors": [Color(1.0, 0.62, 0.04, 1.0), Color(1.0, 0.84, 0.20, 1.0), Color(1.0, 0.98, 0.74, 1.0)],
		"end_colors": [Color(1.0, 0.28, 0.01, 1.0), Color(1.0, 0.52, 0.02, 1.0), Color(1.0, 0.80, 0.10, 1.0)],
		"fire_distribution": "triangle",
		"fire_half_width": 13.0,
		"fire_height": 184.0,
		"fire_rise_multiplier": 2.2,
		"fire_edge_power": 0.95,
		"fire_center_lifetime": Vector2(0.84, 1.32),
		"fire_edge_lifetime": Vector2(0.28, 0.56),
		"fire_mid_color": Color(1.0, 0.76, 0.12, 1.0),
		"fire_end_color": Color(1.0, 0.98, 0.78, 1.0),
	},
	"fire_pool_ember": {
		"count": 2,
		"speed": Vector2(20.0, 62.0),
		"gravity": Vector2(0.0, -1.0),
		"gravity_strength": Vector2(10.0, 30.0),
		"drag": Vector2(18.0, 42.0),
		"size_min": Vector2(1.0, 1.0),
		"size_max": Vector2(3.0, 3.0),
		"lifetime": Vector2(0.68, 1.48),
		"spread_radians": PI * 0.8,
		"initial_radius": 3.0,
		"spawn_shape": "ellipse",
		"spawn_extent": Vector2(32.0, 4.0),
		"alpha": 0.96,
		"shape": "square",
		"glow": 1.0,
		"colors": [Color(1.0, 0.94, 0.36, 1.0), Color(1.0, 0.62, 0.04, 1.0)],
		"end_colors": [Color(1.0, 0.30, 0.01, 1.0), Color(0.78, 0.06, 0.01, 1.0)],
		"fire_distribution": "triangle",
		"fire_half_width": 16.0,
		"fire_height": 256.0,
		"fire_rise_multiplier": 2.4,
		"fire_edge_power": 1.0,
		"fire_center_lifetime": Vector2(0.80, 1.36),
		"fire_edge_lifetime": Vector2(0.28, 0.52),
		"fire_mid_color": Color(1.0, 0.76, 0.12, 1.0),
		"fire_end_color": Color(1.0, 0.95, 0.62, 1.0),
	},
	"fire_spark": {
		"count": 7,
		"speed": Vector2(36.0, 110.0),
		"gravity": Vector2(0.0, 1.0),
		"gravity_strength": Vector2(30.0, 90.0),
		"drag": Vector2(24.0, 56.0),
		"size_min": Vector2(2.0, 2.0),
		"size_max": Vector2(4.0, 4.0),
		"lifetime": Vector2(0.16, 0.34),
		"spread_radians": TAU,
		"initial_radius": 7.0,
		"alpha": 0.95,
		"shape": "square",
		"glow": 1.8,
		"colors": [Color(1.0, 0.78, 0.22, 1.0), Color(1.0, 0.45, 0.06, 1.0)],
	},
	"explosion_burst": {
		"count": 96,
		"speed": Vector2.ZERO,
		"gravity": Vector2.ZERO,
		"gravity_strength": Vector2.ZERO,
		"drag": Vector2.ZERO,
		"size_min": Vector2(4.0, 4.0),
		"size_max": Vector2(4.0, 4.0),
		"lifetime": Vector2(0.24, 0.38),
		"travel_distance": Vector2(130.0, 230.0),
		"spread_radians": TAU,
		"initial_radius": 0.0,
		"alpha": 1.0,
		"shape": "square",
		"rotation_jitter": 0.0,
		"spin": Vector2.ZERO,
		"glow": 0.45,
		"glow_shape": "circle",
		"colors": [Color(1.0, 0.78, 0.22, 1.0)],
	},
	"ice_burst": {
		"count": 72,
		"speed": Vector2(24.0, 78.0),
		"gravity": Vector2.ZERO,
		"gravity_strength": Vector2.ZERO,
		"drag": Vector2(22.0, 48.0),
		"size_min": Vector2(2.0, 2.0),
		"size_max": Vector2(5.0, 5.0),
		"lifetime": Vector2(0.28, 0.58),
		"travel_distance": Vector2(22.0, 68.0),
		"spread_radians": TAU,
		"initial_radius": 8.0,
		"alpha": 0.95,
		"shape": "square",
		"rotation_jitter": 0.35,
		"spin": Vector2(-2.0, 2.0),
		"glow": 0.85,
		"colors": [Color.WHITE, Color(0.78, 0.94, 1.0, 1.0), Color(0.48, 0.78, 1.0, 1.0)],
	},
	"steam_burst": {
		"count": 28,
		"speed": Vector2(16.0, 48.0),
		"gravity": Vector2(0.0, -1.0),
		"gravity_strength": Vector2(8.0, 24.0),
		"drag": Vector2(12.0, 32.0),
		"size_min": Vector2(3.0, 3.0),
		"size_max": Vector2(7.0, 7.0),
		"lifetime": Vector2(0.35, 0.72),
		"spread_radians": PI,
		"initial_radius": 5.0,
		"alpha": 0.62,
		"shape": "square",
		"glow": 0.20,
		"colors": [Color(0.78, 0.86, 0.90, 1.0), Color(0.92, 0.96, 1.0, 1.0), Color(0.62, 0.72, 0.80, 1.0)],
	},
	"lightning_core": {
		"count": 3,
		"speed": Vector2(24.0, 72.0),
		"gravity": Vector2.ZERO,
		"gravity_strength": Vector2.ZERO,
		"drag": Vector2(36.0, 72.0),
		"size_min": Vector2(3.0, 3.0),
		"size_max": Vector2(6.0, 6.0),
		"lifetime": Vector2(0.20, 0.36),
		"spread_radians": TAU,
		"initial_radius": 2.0,
		"alpha": 1.0,
		"shape": "square",
		"glow": 0.9,
		"colors": [Color.WHITE, Color(0.90, 0.96, 1.0, 1.0)],
	},
	"lightning_blue": {
		"count": 2,
		"speed": Vector2(30.0, 110.0),
		"gravity": Vector2.ZERO,
		"gravity_strength": Vector2.ZERO,
		"drag": Vector2(40.0, 84.0),
		"size_min": Vector2(3.0, 3.0),
		"size_max": Vector2(6.0, 6.0),
		"lifetime": Vector2(0.24, 0.42),
		"spread_radians": TAU,
		"initial_radius": 3.0,
		"alpha": 0.86,
		"shape": "square",
		"glow": 0.7,
		"colors": [Color(0.12, 0.50, 1.0, 1.0), Color(0.34, 0.76, 1.0, 1.0), Color(0.16, 0.32, 0.92, 1.0)],
	},
	"lightning_spark": {
		"count": 2,
		"speed": Vector2(55.0, 180.0),
		"gravity": Vector2(0.0, 1.0),
		"gravity_strength": Vector2(10.0, 40.0),
		"drag": Vector2(30.0, 70.0),
		"size_min": Vector2(2.0, 2.0),
		"size_max": Vector2(3.0, 3.0),
		"lifetime": Vector2(0.28, 0.52),
		"spread_radians": TAU,
		"initial_radius": 4.0,
		"alpha": 1.0,
		"shape": "square",
		"glow": 0.5,
		"colors": [Color.WHITE, Color(0.82, 0.94, 1.0, 1.0), Color(0.58, 0.78, 1.0, 1.0)],
	},
	"lightning_flash": {
		"count": 5,
		"speed": Vector2(2.0, 10.0),
		"gravity": Vector2.ZERO,
		"gravity_strength": Vector2.ZERO,
		"drag": Vector2(46.0, 90.0),
		"size_min": Vector2(4.0, 4.0),
		"size_max": Vector2(9.0, 9.0),
		"lifetime": Vector2(0.18, 0.32),
		"spread_radians": TAU,
		"initial_radius": 2.0,
		"alpha": 1.0,
		"shape": "square",
		"glow": 2.4,
		"light_color": Color.WHITE,
		"light_energy": 1.0,
		"light_radius": 86.0,
		"colors": [Color.WHITE, Color(0.88, 0.97, 1.0, 1.0)],
	},
	"lightning_impact": {
		"count": 30,
		"speed": Vector2(0.0, 0.0),
		"gravity": Vector2(0.0, 1.0),
		"gravity_strength": Vector2(10.0, 55.0),
		"drag": Vector2(0.0, 0.0),
		"size_min": Vector2(2.0, 2.0),
		"size_max": Vector2(5.0, 5.0),
		"lifetime": Vector2(0.18, 0.38),
		"travel_distance": Vector2(100.0, 200.0),
		"spread_radians": TAU,
		"initial_radius": 4.0,
		"alpha": 1.0,
		"shape": "square",
		"glow": 1.15,
		"light_color": Color(0.76, 0.92, 1.0, 1.0),
		"light_energy": 0.65,
		"light_radius": 200.0,
		"colors": [Color.WHITE, Color(0.94, 0.99, 1.0, 1.0), Color(0.52, 0.78, 1.0, 1.0)],
	},
}

var _particle_order: Array[int] = []
var _free_particle_slots: Array[int] = []
var _particle_active: PackedByteArray = PackedByteArray()
var _particle_positions: PackedVector2Array = PackedVector2Array()
var _particle_velocities: PackedVector2Array = PackedVector2Array()
var _particle_gravities: PackedVector2Array = PackedVector2Array()
var _particle_sizes: PackedVector2Array = PackedVector2Array()
var _particle_colors: PackedColorArray = PackedColorArray()
var _particle_end_colors: PackedColorArray = PackedColorArray()
var _particle_mid_colors: PackedColorArray = PackedColorArray()
var _particle_final_colors: PackedColorArray = PackedColorArray()
var _particle_ages: PackedFloat32Array = PackedFloat32Array()
var _particle_lifetimes: PackedFloat32Array = PackedFloat32Array()
var _particle_drags: PackedFloat32Array = PackedFloat32Array()
var _particle_rotations: PackedFloat32Array = PackedFloat32Array()
var _particle_spins: PackedFloat32Array = PackedFloat32Array()
var _particle_alpha_multipliers: PackedFloat32Array = PackedFloat32Array()
var _particle_glows: PackedFloat32Array = PackedFloat32Array()
var _particle_glow_radius_multipliers: PackedFloat32Array = PackedFloat32Array()
var _particle_fire_flags: PackedByteArray = PackedByteArray()
var _particle_glow_streak_flags: PackedByteArray = PackedByteArray()
var _particle_circle_flags: PackedByteArray = PackedByteArray()
var _light_field: Node = null
var _emitter_pool: Array[Node2D] = []
var _random := RandomNumberGenerator.new()
var _batch: MultiMeshInstance2D
var _render_batches: Dictionary = {}
var _render_buffers: Dictionary = {}
var _particle_render_layers := PackedInt32Array()
var _render_dirty := true


func _ready() -> void:
	CombatRenderWorld.set_effect_layer(self, 80)
	add_to_group("particle_worlds")
	add_to_group("combat_particle_counters")
	_random.randomize()
	_gpu_birth.resize(MAX_PARTICLES)
	_gpu_pending_flags.resize(MAX_PARTICLES)
	_gpu_image = Image.create(MAX_PARTICLES,9,false,Image.FORMAT_RGBAF)
	_gpu_texture = ImageTexture.create_from_image(_gpu_image)
	_gpu_material = ShaderMaterial.new()
	_gpu_material.shader = GPU_SHADER
	_gpu_material.set_shader_parameter("particle_data",_gpu_texture)
	_gpu_material.set_shader_parameter("square_png",SQUARE_PNG)
	_gpu_material.set_shader_parameter("circle_png",CIRCLE_PNG)
	_batch = _ensure_render_batch(-129)
	queue_redraw()


func _ensure_render_batch(layer: int) -> MultiMeshInstance2D:
	if _render_batches.has(layer): return _render_batches[layer]
	var batch := BATCH.create(MAX_PARTICLES)
	batch.name = "ParticleLayer%d" % layer
	batch.material = _gpu_material
	CombatRenderWorld.set_world_layer(batch, layer)
	batch.multimesh.custom_aabb = AABB(Vector3(-100000,-100000,-1),Vector3(200000,200000,2))
	var buffer := PackedFloat32Array()
	buffer.resize(MAX_PARTICLES * 16)
	for index in MAX_PARTICLES:
		buffer[index * 16] = 1.0
		buffer[index * 16 + 5] = 1.0
	_render_buffers[layer] = buffer
	_render_batches[layer] = batch
	add_child(batch)
	return batch


func _sync_render_batches() -> void:
	if not _render_dirty: return
	_render_dirty = false
	var slots: Dictionary = {}
	for slot in _particle_order:
		var layer := _particle_render_layers[slot]
		if not slots.has(layer): slots[layer] = []
		slots[layer].append(slot)
	for layer: int in slots:
		var batch := _ensure_render_batch(layer)
		var buffer: PackedFloat32Array = _render_buffers[layer]
		for index in slots[layer].size():
			buffer[index * 16 + 12] = float(slots[layer][index])
		_render_buffers[layer] = buffer
		batch.multimesh.buffer = buffer
	for layer: int in _render_batches:
		_render_batches[layer].multimesh.visible_instance_count = slots.get(layer, []).size()


static func profile_render_layer(profile_id: String) -> int:
	if profile_id == "impact_terrain": return -129
	if profile_id.begins_with("fire_"): return -86
	if profile_id == "projectile_trail": return CombatRenderWorld.ATTACK_Z
	if profile_id == "ice_burst": return CombatRenderWorld.REACTION_Z
	if profile_id == "steam_burst": return CombatRenderWorld.STEAM_Z
	return CombatRenderWorld.IMPACT_Z


func get_active_particle_count() -> int:
	return _particle_order.size()


func _exit_tree() -> void:
	# Pooled emitters have been detached, so freeing the world does not free them.
	# Replays and scene transitions must release that detached ownership too.
	for emitter in _emitter_pool:
		if is_instance_valid(emitter):
			emitter.free()
	_emitter_pool.clear()


static func emit_profile(
	parent: Node,
	profile_id: String,
	global_position: Vector2,
	direction: Vector2 = Vector2.ZERO,
	intensity: float = 1.0,
	color_override: Color = Color.TRANSPARENT,
	parameters: Dictionary = {}
) -> Node2D:
	var event: Variant = PARTICLE_EVENT_SCRIPT.create({
		"profile_id": profile_id,
		"global_position": global_position,
		"direction": direction,
		"intensity": intensity,
		"color_override": color_override,
		"parameters": parameters.duplicate(true),
	})
	return emit(parent, event)


static func emit(parent: Node, event: Variant) -> Node2D:
	if parent == null or event == null:
		return null
	var world: Node2D = _find_world(parent)
	if world == null:
		var world_script: Script = load(PARTICLE_WORLD_PATH)
		world = world_script.new() as Node2D
		world.name = "ParticleWorld"
		CombatRenderWorld.set_effect_layer(world, 80)
		parent.add_child(world)
	world.call("emit_event", event)
	return world


static func create_emitter(
	parent: Node,
	profile_id: String,
	context: Variant = null,
	options: Dictionary = {}
) -> Node2D:
	if parent == null:
		return null
	var world: Node2D = _find_world(parent)
	if world == null:
		var world_script: Script = load(PARTICLE_WORLD_PATH)
		world = world_script.new() as Node2D
		world.name = "ParticleWorld"
		CombatRenderWorld.set_effect_layer(world, 80)
		parent.add_child(world)
	if world.has_method("acquire_emitter"):
		return world.call("acquire_emitter", parent, profile_id, context, options) as Node2D
	var emitter := PARTICLE_EMITTER_RUNTIME_SCRIPT.new() as Node2D
	if emitter == null:
		return null
	parent.add_child(emitter)
	emitter.call("configure", world, profile_id, context, options, parent)
	return emitter


static func _find_world(parent: Node) -> Node2D:
	var current: Node = parent
	while current != null:
		if _is_particle_world(current):
			return current as Node2D
		var child := current.get_node_or_null("ParticleWorld") as Node2D
		if child != null and _is_particle_world(child):
			return child
		current = current.get_parent()
	var render_world := find_render_world(parent)
	if render_world != null:
		var shared_world := render_world.get_node_or_null("ParticleWorld") as Node2D
		if shared_world != null and _is_particle_world(shared_world):
			return shared_world
	return null


static func _is_particle_world(node: Node) -> bool:
	var script: Script = node.get_script()
	return script != null and script.resource_path == PARTICLE_WORLD_PATH


static func find_render_world(parent: Node) -> Node2D:
	if parent == null:
		return null
	var current: Node = parent
	while current != null:
		if current.is_in_group("combat_render_world"):
			return current as Node2D
		current = current.get_parent()
	var tree := parent.get_tree()
	if tree != null:
		var registered := tree.get_first_node_in_group("combat_render_world")
		if registered is Node2D and is_instance_valid(registered) and not registered.is_queued_for_deletion():
			return registered as Node2D
		var root := tree.current_scene
		if root != null:
			var found := root.find_child("CombatRenderWorld", true, false)
			if found is Node2D and is_instance_valid(found) and not found.is_queued_for_deletion():
				return found as Node2D
	return null


func emit_event(event: Variant) -> void:
	var profile_id: String = str(event.get("profile_id"))
	if profile_id.is_empty() or not PROFILE_DEFINITIONS.has(profile_id):
		return
	var profile: Dictionary = PROFILE_DEFINITIONS[profile_id]
	var render_layer := profile_render_layer(profile_id)
	var intensity: float = maxf(float(event.get("intensity")), 0.05)
	var parameters: Dictionary = event.get("parameters", {})
	var count_multiplier := maxf(float(parameters.get("count_multiplier", 1.0)), 0.0)
	var count := maxi(1, int(roundi(float(profile["count"]) * intensity * count_multiplier)))
	# Reserve capacity for impacts; persistent flames and trails yield first.
	var particle_limit := MAX_PARTICLES - 180 if profile_id.begins_with("fire_") or profile_id == "projectile_trail" else MAX_PARTICLES
	if profile_id == "projectile_trail" or profile_id.begins_with("fire_"):
		count = mini(count, maxi(particle_limit - _particle_order.size(),0))
	else:
		count = mini(count,MAX_PARTICLES)
		# Keep new impact feedback under saturation; reuse the oldest slots.
		var retire_count := maxi(_particle_order.size() + count - MAX_PARTICLES,0)
		for retired_index in retire_count:
			_release_particle_slot(_particle_order[retired_index])
		if retire_count > 0: _particle_order = _particle_order.slice(retire_count)
	var speed_multiplier := maxf(float(parameters.get("speed_multiplier", 1.0)), 0.0)
	var size_multiplier := maxf(float(parameters.get("size_multiplier", 1.0)), 0.0)
	var lifetime_multiplier := maxf(float(parameters.get("lifetime_multiplier", 1.0)), 0.01)
	var gravity_multiplier := maxf(float(parameters.get("gravity_multiplier", 1.0)), 0.0)
	var drag_multiplier := maxf(float(parameters.get("drag_multiplier", 1.0)), 0.0)
	var alpha_multiplier := maxf(float(parameters.get("alpha_multiplier", 1.0)), 0.0)
	var glow_multiplier := maxf(float(parameters.get("glow_multiplier", 1.0)), 0.0)
	var glow_radius_multiplier := maxf(float(parameters.get("glow_radius_multiplier", 1.0)), 0.0)
	var spawn_extent_multiplier := maxf(float(parameters.get("spawn_extent_multiplier", 1.0)), 0.0)
	var event_color: Color = event.get("color_override")
	var color_tint: Color = parameters.get("color_tint", Color.WHITE)
	var rotation_jitter := float(profile.get("rotation_jitter", 0.35))
	var spin_range: Vector2 = profile.get("spin", Vector2(-5.0, 5.0))
	var align_to_direction := bool(profile.get("align_to_direction", false))
	var event_direction: Vector2 = event.get("direction")
	var base_direction: Vector2 = event_direction.normalized() if not event_direction.is_zero_approx() else Vector2.ZERO
	var event_position: Vector2 = event.get("global_position")
	var position: Vector2 = to_local(event_position)
	for index in count:
		if _particle_order.size() >= MAX_PARTICLES:
			break
		var direction := Vector2.from_angle(_random.randf_range(0.0, TAU))
		if not base_direction.is_zero_approx():
			direction = base_direction.rotated(_random.randf_range(-float(profile["spread_radians"]), float(profile["spread_radians"])))
		var speed_range: Vector2 = profile["speed"]
		var gravity_range: Vector2 = profile["gravity_strength"]
		var drag_range: Vector2 = profile["drag"]
		var size_min: Vector2 = profile["size_min"]
		var size_max: Vector2 = profile["size_max"]
		var lifetime_range: Vector2 = profile["lifetime"]

		var size := Vector2(
			float(_random.randi_range(int(size_min.x), int(size_max.x))),
			float(_random.randi_range(int(size_min.y), int(size_max.y)))
		) * size_multiplier
		var particle_lifetime := _random.randf_range(lifetime_range.x, lifetime_range.y) * lifetime_multiplier
		var particle_speed := _random.randf_range(speed_range.x, speed_range.y) * speed_multiplier
		var spawn_position := position
		var fire_edge_ratio := 0.0
		var fire_allowed_height := 0.0
		var is_fire_particle := str(profile.get("fire_distribution", "")) == "triangle"
		var fire_rise_multiplier := maxf(float(profile.get("fire_rise_multiplier", 1.0)), 1.0)
		if is_fire_particle:
			var fire_half_width := maxf(float(profile.get("fire_half_width", 32.0)) * spawn_extent_multiplier, 1.0)
			var fire_height := maxf(float(profile.get("fire_height", 48.0)) * spawn_extent_multiplier, 1.0)
			var fire_edge_power := maxf(float(profile.get("fire_edge_power", 0.85)), 0.1)
			var fire_x := _random.randf_range(-fire_half_width, fire_half_width)
			fire_edge_ratio = pow(absf(fire_x) / fire_half_width, fire_edge_power)
			fire_allowed_height = maxf(fire_height * (1.0 - fire_edge_ratio), 4.0)
			spawn_position += Vector2(fire_x, -_random.randf_range(0.0, minf(3.0, fire_allowed_height)))
			var center_lifetime: Vector2 = profile.get("fire_center_lifetime", lifetime_range)
			var edge_lifetime: Vector2 = profile.get("fire_edge_lifetime", lifetime_range)
			particle_lifetime = lerpf(_random.randf_range(center_lifetime.x, center_lifetime.y), _random.randf_range(edge_lifetime.x, edge_lifetime.y), fire_edge_ratio) * lifetime_multiplier
			particle_speed *= lerpf(1.12, 0.72, fire_edge_ratio)
			particle_lifetime = minf(particle_lifetime, fire_allowed_height / maxf(particle_speed, 1.0) * 1.35)
		else:
			var spawn_shape := str(profile.get("spawn_shape", ""))
			if spawn_shape == "ellipse":
				var spawn_extent: Vector2 = profile.get("spawn_extent", Vector2.ZERO)
				var spawn_angle := _random.randf_range(0.0, TAU)
				var spawn_radius := sqrt(_random.randf())
				spawn_position += Vector2(cos(spawn_angle) * spawn_extent.x, sin(spawn_angle) * spawn_extent.y) * spawn_radius * spawn_extent_multiplier
		var travel_distance: Vector2 = profile.get("travel_distance", Vector2.ZERO)
		if travel_distance.x > 0.0 or travel_distance.y > 0.0:
			var distance_multiplier := maxf(float(parameters.get("distance_multiplier", 1.0)), 0.0)
			var desired_distance := _random.randf_range(travel_distance.x, travel_distance.y) * distance_multiplier * speed_multiplier
			particle_speed = desired_distance / maxf(particle_lifetime, 0.01)
		var particle_color := _resolve_color(profile, event_color, color_tint)
		var particle_end_color := _resolve_color(profile, event_color, color_tint, "end_colors") if profile.has("end_colors") else particle_color
		var particle_mid_color := particle_color
		var particle_final_color := particle_end_color
		if is_fire_particle:
			if bool(parameters.get("fire_white", false)):
				particle_color = Color.WHITE
				particle_mid_color = Color.WHITE
				particle_final_color = Color.WHITE
			elif bool(parameters.get("fire_dark", false)):
				particle_color = Color(0.005, 0.005, 0.008, 1.0)
				particle_mid_color = particle_color
				particle_final_color = particle_color
			else:
				particle_mid_color = _resolve_special_color(profile, "fire_mid_color", color_tint, particle_color)
				particle_final_color = _resolve_special_color(profile, "fire_end_color", color_tint, Color(1.0, 0.96, 0.68, 1.0))
		var particle_rotation := _random.randf_range(-rotation_jitter, rotation_jitter)
		if align_to_direction and not base_direction.is_zero_approx():
			particle_rotation = base_direction.angle() + _random.randf_range(-rotation_jitter, rotation_jitter)
		var initial_offset := Vector2.ZERO if is_fire_particle else direction * _random.randf_range(0.0, float(profile["initial_radius"]))
		var particle_velocity := direction * particle_speed
		if is_fire_particle:
			particle_velocity.y -= maxf(-particle_velocity.y, 0.0) * (fire_rise_multiplier - 1.0)
		var slot := _acquire_particle_slot()
		_particle_render_layers[slot] = render_layer
		_render_dirty = true
		_gpu_birth[slot] = _gpu_clock
		if _gpu_pending_flags[slot] == 0:
			_gpu_pending.append(slot)
			_gpu_pending_flags[slot] = 1
		_particle_positions[slot] = spawn_position + initial_offset
		_particle_velocities[slot] = particle_velocity
		_particle_gravities[slot] = Vector2(profile["gravity"].x, profile["gravity"].y * _random.randf_range(gravity_range.x, gravity_range.y) * gravity_multiplier)
		_particle_drags[slot] = _random.randf_range(drag_range.x, drag_range.y) * drag_multiplier
		_particle_rotations[slot] = particle_rotation
		_particle_spins[slot] = _random.randf_range(spin_range.x, spin_range.y)
		_particle_sizes[slot] = size
		_particle_colors[slot] = particle_color
		_particle_end_colors[slot] = particle_end_color
		_particle_mid_colors[slot] = particle_mid_color
		_particle_final_colors[slot] = particle_final_color
		_particle_ages[slot] = 0.0
		_particle_lifetimes[slot] = particle_lifetime
		_particle_alpha_multipliers[slot] = alpha_multiplier
		_particle_glows[slot] = float(profile.get("glow", 0.0)) * glow_multiplier
		_particle_glow_radius_multipliers[slot] = glow_radius_multiplier
		_particle_fire_flags[slot] = 1 if is_fire_particle else 0
		_particle_glow_streak_flags[slot] = 1 if str(profile.get("glow_shape", "circle")) == "streak" else 0
		_particle_circle_flags[slot] = 1 if str(profile.get("shape", "square")) == "circle" else 0
	_emit_profile_light(profile, event_position, intensity, glow_radius_multiplier)
	queue_redraw()


func _emit_profile_light(profile: Dictionary, event_position: Vector2, intensity: float, glow_radius_multiplier: float) -> void:
	var light_energy := float(profile.get("light_energy", 0.0)) * intensity
	if light_energy <= 0.0:
		return
	var field := _find_light_field()
	if field != null:
		field.call("add_light", event_position, profile.get("light_color", Color.WHITE), light_energy, float(profile.get("light_radius", 64.0)) * glow_radius_multiplier)


static func find_light_field(parent: Node) -> Node:
	if parent == null:
		return null
	var current: Node = parent
	while current != null:
		var direct := current.get_node_or_null("ParticleLightField")
		if direct != null and direct.has_method("add_light"):
			return direct
		current = current.get_parent()
	var tree := parent.get_tree()
	if tree != null:
		var registered := tree.get_first_node_in_group("particle_light_field")
		if registered != null and registered.has_method("add_light"):
			return registered
		var root := tree.current_scene
		if root != null:
			var found := root.find_child("ParticleLightField", true, false)
			if found != null and found.has_method("add_light"):
				return found
	return null


func _find_light_field() -> Node:
	if _light_field != null and is_instance_valid(_light_field) and _light_field.has_method("add_light"):
		return _light_field
	_light_field = find_light_field(self)
	return _light_field


func _resolve_special_color(profile: Dictionary, color_key: String, color_tint: Color, fallback: Color) -> Color:
	var color: Color = profile.get(color_key, fallback)
	return Color(
		clampf(color.r * color_tint.r, 0.0, 1.0),
		clampf(color.g * color_tint.g, 0.0, 1.0),
		clampf(color.b * color_tint.b, 0.0, 1.0),
		color.a * color_tint.a
	)


func _resolve_color(profile: Dictionary, color_override: Color, color_tint: Color = Color.WHITE, color_key: String = "colors") -> Color:
	var color := color_override
	if color.a <= 0.0:
		var colors: Array = profile.get(color_key, profile["colors"])
		color = colors[_random.randi_range(0, colors.size() - 1)]
	var brightness := _random.randf_range(0.84, 1.16)
	color = Color(
		clampf(color.r * color_tint.r * brightness, 0.0, 1.0),
		clampf(color.g * color_tint.g * brightness, 0.0, 1.0),
		clampf(color.b * color_tint.b * brightness, 0.0, 1.0),
		color.a * color_tint.a
	)
	color.a *= float(profile["alpha"])
	return color


func _process(delta: float) -> void:
	var profiled := FrameProfiler.begin()
	_process_body(delta)
	FrameProfiler.finish(&"fx_particles", profiled)


func _process_body(delta: float) -> void:
	if bool(GameGlobal.get_runtime_flag("battle_runtime_paused", false)):
		return
	_gpu_clock += delta
	_gpu_material.set_shader_parameter("clock",_gpu_clock)
	var expired := false
	for order_index in range(_particle_order.size() - 1, -1, -1):
		var slot := _particle_order[order_index]
		_particle_ages[slot] += delta
		if _particle_ages[slot] >= _particle_lifetimes[slot]:
			_particle_order[order_index] = -1
			expired = true
			_release_particle_slot(slot)
	if expired:
		# Keep painter order and the original reverse-order free-slot release.
		var write_index := 0
		for slot in _particle_order:
			if slot >= 0:
				_particle_order[write_index] = slot
				write_index += 1
		_particle_order.resize(write_index)
	_sync_render_batches()



func acquire_emitter(owner_node: Node, profile_id: String, context: Variant = null, options: Dictionary = {}) -> Node2D:
	var emitter: Node2D = _emitter_pool.pop_back() if not _emitter_pool.is_empty() else null
	if emitter == null:
		emitter = PARTICLE_EMITTER_RUNTIME_SCRIPT.new() as Node2D
	if emitter == null:
		return null
	# Emitters are children of the shared world, so effects do not add one
	# runtime node below every projectile/field. The owner is tracked by the
	# runtime to preserve attached motion and release it when the owner exits.
	if emitter.get_parent() == null:
		add_child(emitter)
	elif emitter.get_parent() != self:
		emitter.reparent(self, false)
	var owner_node_2d: Node2D = owner_node as Node2D if is_instance_valid(owner_node) else null
	emitter.global_position = owner_node_2d.global_position if owner_node_2d != null else global_position
	emitter.call("configure", self, profile_id, context, options, owner_node)
	return emitter


func release_emitter(emitter: Node2D) -> void:
	if emitter == null or not is_instance_valid(emitter) or emitter.get_parent() != self:
		return
	emitter.call("release_to_pool")
	emitter.hide()
	remove_child(emitter)
	_emitter_pool.append(emitter)


func _acquire_particle_slot() -> int:
	var slot := -1
	if not _free_particle_slots.is_empty():
		slot = _free_particle_slots.pop_back()
	else:
		slot = _particle_positions.size()
		_particle_positions.append(Vector2.ZERO)
		_particle_velocities.append(Vector2.ZERO)
		_particle_gravities.append(Vector2.ZERO)
		_particle_sizes.append(Vector2.ZERO)
		_particle_colors.append(Color.TRANSPARENT)
		_particle_end_colors.append(Color.TRANSPARENT)
		_particle_mid_colors.append(Color.TRANSPARENT)
		_particle_final_colors.append(Color.TRANSPARENT)
		_particle_ages.append(0.0)
		_particle_lifetimes.append(0.0)
		_particle_drags.append(0.0)
		_particle_rotations.append(0.0)
		_particle_spins.append(0.0)
		_particle_alpha_multipliers.append(1.0)
		_particle_glows.append(0.0)
		_particle_glow_radius_multipliers.append(1.0)
		_particle_fire_flags.append(0)
		_particle_glow_streak_flags.append(0)
		_particle_circle_flags.append(0)
		_particle_active.append(0)
		_particle_render_layers.append(-129)
	_particle_active[slot] = 1
	_particle_order.append(slot)
	return slot


func _release_particle_slot(slot: int) -> void:
	if slot < 0 or slot >= _particle_active.size() or _particle_active[slot] == 0:
		return
	_particle_active[slot] = 0
	_render_dirty = true
	_free_particle_slots.append(slot)


func _draw() -> void:
	if _gpu_pending.is_empty(): return
	for slot in _gpu_pending:
		_gpu_pending_flags[slot] = 0
		var p := _particle_positions[slot]
		var v := _particle_velocities[slot]
		var g := _particle_gravities[slot]
		var s := _particle_sizes[slot]
		_gpu_image.set_pixel(slot,0,Color(p.x,p.y,v.x,v.y))
		_gpu_image.set_pixel(slot,1,Color(g.x,g.y,_particle_drags[slot],_particle_lifetimes[slot]))
		_gpu_image.set_pixel(slot,2,Color(s.x,s.y,_particle_rotations[slot],_particle_spins[slot]))
		_gpu_image.set_pixel(slot,3,_particle_colors[slot])
		_gpu_image.set_pixel(slot,4,_particle_end_colors[slot])
		_gpu_image.set_pixel(slot,5,Color(_particle_glows[slot],_particle_glow_radius_multipliers[slot],_particle_alpha_multipliers[slot],_gpu_birth[slot]))
		_gpu_image.set_pixel(slot,6,_particle_mid_colors[slot])
		_gpu_image.set_pixel(slot,7,_particle_final_colors[slot])
		_gpu_image.set_pixel(slot,8,Color(_particle_circle_flags[slot],_particle_fire_flags[slot],_particle_glow_streak_flags[slot],0))
	_gpu_pending.clear()
	_gpu_texture.update(_gpu_image)
	_sync_render_batches()
