extends CavernGrasslandBackdrop
class_name CavernSunlightBackdrop
## R02 cloud shadows and moving sunlit patches on the approved grassland.
const SHADERS := "res://shaders/battle/meadow/sunlight/"
const CLOUD_TEXTURE: Texture2D = preload("res://assets/sprites/background/meadow/sunlight/cloud_noise.png")
const ROCK_FACE_MASK: Texture2D = preload("res://assets/sprites/background/meadow/sunlight/rock_face_mask.png")
const ROCK_SHADER: Shader = preload(SHADERS + "rock.gdshader")
## Procedural surface: same tilt, fade and receive_sun() call as the textured
## ground, so the scene's cloud shadows keep working on top of it.
const MEADOW_GROUND_SHADER: Shader = preload("res://shaders/terrain/meadow_ground.gdshader")
## The lab tunes against a 480x270 target that is then shown 4x. Battle runs the
## same field on a 4x4 art-pixel grid, so patches, seam band and litter all magnify
## together and the pixel dots stay visible at scene scale.
const GROUND_ART_PX := 4.0
## Surface brightness before lighting. The scene's sun pass darkens shade to ~0.7
## and lifts lit patches to ~1.2, so the base stays dim to match the cavern mood.
# The reference palette was too bright next to the rest of the scene; the ground keeps
# the earlier dimmed tone so it sits with the props instead of glowing.
const GROUND_TONE_DIM := 0.62

var lighting_ready := false
var lit_objects: Array[Sprite2D] = []
var _tuft_cells: Dictionary = {}
var hero_material: ShaderMaterial
var old_hero_material: Material
var _receiver_view := Vector4.ZERO

var cloud_shift := Vector2.ZERO
var phase_start := 0.0

## Everything that should differ between battles: the ground field seed, the cloud
## pattern offset and the cloud drift phase. Deterministic in `roll` so a review run can
## reproduce a specific look.
func apply_environment(roll: float) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = int(absf(roll) * 977.0) + 17
	terrain_seed = maxf(rng.randf_range(1.0, 999.0), 1.0) + 0.5
	cloud_shift = Vector2(rng.randf_range(-1200.0, 1200.0), rng.randf_range(-900.0, 900.0))
	phase_start = rng.randf_range(0.0, 240.0)
	environment_time = phase_start
	if is_instance_valid(ground_material):
		_push_environment_to_materials()
	_rebuild_tufts()

## Rolled once per battle from the layout seed.
func roll_environment(seed_value: int) -> void:
	apply_environment(float(maxi(seed_value, 1)))

func _push_environment_to_materials() -> void:
	ground_material.set_shader_parameter("seed", terrain_seed)
	ground_material.set_shader_parameter("cloud_shift", cloud_shift)
	ground_material.set_shader_parameter("sun_time", environment_time)
	for sprite: Sprite2D in lit_objects:
		if not is_instance_valid(sprite): continue
		var material := sprite.material as ShaderMaterial
		if material == null: continue
		material.set_shader_parameter("cloud_shift", cloud_shift)
		material.set_shader_parameter("sun_time", environment_time)
	if grass_material != null:
		grass_material.set_shader_parameter("cloud_shift", cloud_shift)
		grass_material.set_shader_parameter("sun_time", environment_time)
	if hero_material != null:
		hero_material.set_shader_parameter("cloud_shift", cloud_shift)
		hero_material.set_shader_parameter("sun_time", environment_time)

## Tuft placement follows the ground field, so they are rebuilt whenever it changes.
func _rebuild_tufts() -> void:
	if not initialized: return
	for key: Vector2i in cells.keys():
		var kept: Array[Node] = []
		for node: Node in cells[key]:
			if node is Sprite2D and node.has_meta("scenery") and str(node.get_meta("scenery").kind) == "tuft":
				if is_instance_valid(node): node.queue_free()
			else:
				kept.append(node)
		cells[key] = kept
	_tuft_cells.clear()
	_update_area()

func _setup() -> void:
	if initialized or not is_instance_valid(player) or not is_inside_tree(): return
	super._setup()
	ground_material.shader = MEADOW_GROUND_SHADER
	ground_material.set_shader_parameter("tone_dim", GROUND_TONE_DIM)
	# Terrain + cloud pattern are rolled per battle, after super._setup() has resolved
	# the layout seed.
	roll_environment(population_seed)
	ground_material.set_shader_parameter("projection_y", AttackFootprint.ELLIPSE_RATIO)
	# Palette and contrast follow the approved reference frame: the sampled grass tone
	# comes out at its authored value (tone_dim 1.0) and the shadow is only mildly
	# darker, so the meadow reads bright instead of the earlier dark olive.
	ground_material.set_shader_parameter("art_px", GROUND_ART_PX)
	ground_material.set_shader_parameter("ground_scale", 150.0)
	ground_material.set_shader_parameter("block_scale", 210.0)
	ground_material.set_shader_parameter("warp_px", 22.0)
	ground_material.set_shader_parameter("clump_cell", 4.0)
	ground_material.set_shader_parameter("clump_amp", 0.012)
	# Wide speckled soil/grass border, like the reference path edge.
	# Soil/grass border: wide band where a 2-3 px noise field interlocks the two
	# materials into blobs (mode 3), matching the reference path edge.
	ground_material.set_shader_parameter("seam_band", 0.010)
	ground_material.set_shader_parameter("seam_mode", 3.0)
	ground_material.set_shader_parameter("stray_amount", 0.0)
	ground_material.set_shader_parameter("stray_radius", 0.015)
	ground_material.set_shader_parameter("stray_threshold", 0.92)
	ground_material.set_shader_parameter("tuft_cell", 9.0)
	ground_material.set_shader_parameter("tuft_seam_clear", 0.015)
	ground_material.set_shader_parameter("mark_scale", 1.0)
	ground_material.set_shader_parameter("threshold", 0.45)
	# One grass tone and one soil tone: flat blocks with pixel dots, no tonal patch.
	ground_material.set_shader_parameter("grass_tone_blocks", false)
	# Pale sand patches with a scattered edge.
	ground_material.set_shader_parameter("sand_patch_threshold", 0.54)
	ground_material.set_shader_parameter("sand_patch_soft", 0.10)
	# Shadow: three flat levels with a one-block checker band on each boundary. The
	# deep level comes from a large-radius low pass, so it only appears in the middle
	# of a big shadow (a second threshold on `direct` is all-or-nothing: that value is
	# clamped to its plateau inside a cloud).
	ground_material.set_shader_parameter("shade_direct", 0.50)
	ground_material.set_shader_parameter("deep_level", 0.16)
	ground_material.set_shader_parameter("deep_blur_px", 96.0)
	ground_material.set_shader_parameter("light_edge_px", 2.0)
	ground_material.set_shader_parameter("light_shade", 0.85)
	ground_material.set_shader_parameter("light_deep", 0.72)
	ground_material.set_shader_parameter("patch_mix", 0.0)
	# Deep soil specks stayed readable inside shadows and read as grit floating in the
	# dark; keep only the light grain so shadowed ground stays clean.
	ground_material.set_shader_parameter("grain_rate", 0.02)
	ground_material.set_shader_parameter("speck_rate", 0.0)

	grass_material.shader = preload(SHADERS + "grass.gdshader")
	for material: ShaderMaterial in [ground_material, grass_material]: _bind_light(material)
	for key: Vector2i in cells: _light_cell(key)
	old_hero_material = player.sprite.material
	hero_material = ShaderMaterial.new()
	hero_material.shader = preload(SHADERS + "player.gdshader")
	_bind_light(hero_material)
	player.sprite.material = hero_material
	# Receiver materials replace the old additive screen-space light pool.
	(horizon as CavernPitHorizon).pit_light.visible = false
	lighting_ready = true

func _bind_light(material: ShaderMaterial) -> void:
	material.set_shader_parameter("cloud_texture", CLOUD_TEXTURE)

func _rock_material(flipped: bool) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = ROCK_SHADER
	material.set_shader_parameter("face_mask", ROCK_FACE_MASK)
	material.set_shader_parameter("mask_flip", flipped)
	return material

func prepare_render_warmup(parent: Node2D) -> void:
	# The initial camera can contain no rocks. Draw the real receiver shader
	# under the loading curtain without adding scenery, colliders or receivers.
	var sample := Sprite2D.new()
	sample.name = "EntryRockWarmup"
	sample.texture = prop_textures[0]
	sample.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	var material := _rock_material(false)
	_bind_light(material)
	_set_receiver_view(material, Vector4(horizon.view_size.x, horizon.view_size.y,
		horizon.far_height() * .62, horizon.ground_fade_end()))
	sample.material = material
	parent.add_child(sample)

func _set_receiver_view(material: ShaderMaterial, view: Vector4) -> void:
	material.set_shader_parameter("view_size", Vector2(view.x, view.y))
	material.set_shader_parameter("fade_start", view.z)
	material.set_shader_parameter("fade_end", view.w)

func _grass_batch(blades: Array[Dictionary], key: Vector2i, reverse: bool) -> MultiMeshInstance2D:
	var batch := super._grass_batch(blades, key, reverse)
	for i in blades.size():
		var entry: Dictionary = blades[blades.size() - 1 - i if reverse else i]
		batch.multimesh.set_instance_custom_data(i, Color(float(entry.index), entry.point.x, entry.point.y, float(entry.scale)))
	return batch

func _decorate_solid(sprite: Sprite2D, nodes: Array[Node]) -> void:
	var first := nodes.size()-1
	super._decorate_solid(sprite, nodes)
	if lighting_ready:
		for index in range(first,nodes.size()): _light_sprite(nodes[index] as Sprite2D)

func _light_cell(key: Vector2i) -> void:
	for node: Node in cells[key]:
		if node is Sprite2D: _light_sprite(node)


func _retire_cell(key: Vector2i) -> void:
	for node: Node in cells[key]:
		if node is Sprite2D: lit_objects.erase(node)
	_tuft_cells.erase(key)
	super._retire_cell(key)

func _light_sprite(sprite: Sprite2D) -> void:
	var entry: Dictionary = sprite.get_meta("scenery")
	if entry.kind == "contact": return
	var material := ShaderMaterial.new()
	if entry.kind == "cast_shadow":
		material.shader = preload(SHADERS + "shadow.gdshader")
	elif entry.kind == "prop" and entry.index == 0:
		material = _rock_material(sprite.flip_h)
	else:
		material.shader = preload(SHADERS + "decoration.gdshader")
	_bind_light(material)
	material.set_shader_parameter("object_root", sprite.position)
	# Streaming can add a receiver while the view stays unchanged.
	_set_receiver_view(material, Vector4(horizon.view_size.x, horizon.view_size.y,
		horizon.far_height() * .62, horizon.ground_fade_end()))
	sprite.material = material
	lit_objects.append(sprite)

func _update_area() -> void:
	super._update_area()
	if not lighting_ready: return
	# Tiny grass tufts: filled in once per streamed cell, on the procedural grass
	# patches. Cells appear progressively, so this runs from the area update rather
	# than from setup.
	for key: Vector2i in cells.keys():
		if _tuft_cells.has(key): continue
		_tuft_cells[key] = true
		for node: Node in scatter_tufts(key, decals):
			var tuft := node as Sprite2D
			_light_sprite(tuft)
			cells[key].append(tuft)
	# Inherited environment_time advances only while combat is running, so
	# all receivers pause together and continue without jumping after a modal.
	for material: ShaderMaterial in [ground_material, grass_material, hero_material]:
		material.set_shader_parameter("sun_time", environment_time)
	hero_material.set_shader_parameter("object_root", player.global_position)
	var view := Vector4(horizon.view_size.x, horizon.view_size.y,
		horizon.far_height() * .62, horizon.ground_fade_end())
	var view_changed := view != _receiver_view
	_receiver_view = view
	for i in range(lit_objects.size() - 1, -1, -1):
		var sprite := lit_objects[i]
		if not is_instance_valid(sprite) or sprite.is_queued_for_deletion():
			lit_objects.remove_at(i)
			continue
		var material := sprite.material as ShaderMaterial
		material.set_shader_parameter("sun_time", environment_time)
		if view_changed:
			_set_receiver_view(material, view)

func detach_player() -> void:
	if is_instance_valid(player) and is_instance_valid(player.sprite) and hero_material != null:
		player.sprite.material = old_hero_material
	if is_instance_valid(horizon): (horizon as CavernPitHorizon).pit_light.visible = true
	super.detach_player()
