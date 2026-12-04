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
## Flat ground litter: the slab, pebble and brick-scatter pieces lie on the walkable
## ground as decoration only. They never join `config.props`/`config.rubble`, so they get
## no collider and no contact ellipse; they exist so the sun/cloud receivers have
## something small lying under the fight.
## Litter is rolled per `GROUND_DECOR_BLOCK` instead of per streamed cell: a 1920x1080
## screen is 2x2 blocks, so `GROUND_DECOR_BASE_COUNT + GROUND_DECOR_EXTRA_CHANCE` pieces
## per block put ~3 pieces on a screen, and the far fade then hides one of them, leaving
## roughly 2 clearly visible pieces at any camera position. That is a third of the earlier
## 6-8 pass, and the approved sparse scatter for the ground.
const GROUND_DECOR_BLOCK := Vector2(960.0, 540.0)
const GROUND_DECOR_BASE_COUNT := 0
const GROUND_DECOR_EXTRA_CHANCE := 0.78
## Same 2x display grain as the obstacles and props.
const GROUND_DECOR_SCALE := 2.0
## Keeps a piece inside its own block, so neighbouring blocks never fight over one spot.
const GROUND_DECOR_INSET := 70.0
## A block's pieces keep this distance from each other instead of stacking.
const GROUND_DECOR_SEPARATION := 170.0
## Litter shadow uses the obstacles' own recipe: the piece's silhouette mirrored about its
## contact line and squashed onto the ground. `GROUND_DECOR_SHADOW_OVERLAP` of that
## silhouette stays behind the artwork, so only the lower 30% reads as a shadow under the
## piece instead of an outline around it. It never leans or shifts, so unlike an obstacle's
## projected shadow it stays put while the hero moves.
const GROUND_DECOR_SHADOW_OVERLAP := 0.70
const GROUND_DECOR_SHADOW_SQUASH := 0.45

@export var obstacle_shadow_min_opacity := 0.07

var lighting_ready := false
var lit_objects: Array[Sprite2D] = []
var _tuft_cells: Dictionary = {}
## Cells whose litter is already built; cleared with the cell so re-streaming rebuilds it.
var _decor_cells: Dictionary = {}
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

## Litter rows are configuration, like the props: id, texture and the contact anchor
## measured from the artwork's top-left corner.
func _decor_row(index: int) -> Dictionary:
	var rows: Array = config.get("ground_decor", [])
	return rows[index] if index >= 0 and index < rows.size() else {}

func _decor_placement(index: int, point: Vector2, flip: bool) -> Dictionary:
	var row := _decor_row(index)
	return {"kind":"ground_decor","index":index,"point":point.round(),
		"scale":GROUND_DECOR_SCALE,"flip":flip,"anchor":Vector2(row.anchor[0],row.anchor[1]),
		"source_id":row.id}

## Every piece of litter anchored inside one block. Deterministic in
## (block, population_seed), so a battle keeps its litter across waves, revisits and
## stream order while another battle rolls its own.
func _ground_decor_block(block: Vector2i) -> Array[Dictionary]:
	var entries: Array[Dictionary] = []
	var rows: Array = config.get("ground_decor", [])
	if rows.is_empty(): return entries
	var rng := RandomNumberGenerator.new()
	rng.seed = absi(block.x * 486187739 ^ block.y * 265443576 ^ population_seed ^ 20261203)
	var origin := Vector2(block) * GROUND_DECOR_BLOCK
	var inner := GROUND_DECOR_BLOCK - Vector2.ONE * GROUND_DECOR_INSET * 2.0
	var count := GROUND_DECOR_BASE_COUNT + int(rng.randf() < GROUND_DECOR_EXTRA_CHANCE)
	for index in count:
		var point := (origin + Vector2.ONE * GROUND_DECOR_INSET
			+ Vector2(rng.randf() * inner.x, rng.randf() * inner.y)).round()
		# Give every piece room instead of dropping it on top of another one, so a block
		# reads as scattered litter rather than one heap.
		for attempt in 5:
			var clear := true
			for placed: Dictionary in entries:
				if point.distance_to(placed.point) < GROUND_DECOR_SEPARATION: clear = false
			if clear: break
			point = (origin + Vector2.ONE * GROUND_DECOR_INSET
				+ Vector2(rng.randf() * inner.x, rng.randf() * inner.y)).round()
		var variant := rng.randi_range(0, rows.size() - 1)
		entries.append(_decor_placement(variant, point, rng.randf() < 0.5))
	return entries

## Every piece whose contact point lands inside `rect`, gathered from the blocks that
## can reach it. A streamed cell therefore sees the same litter whichever cell was
## built first, and the block borders carry no seam.
func _ground_decor_in(rect: Rect2) -> Array[Dictionary]:
	var entries: Array[Dictionary] = []
	var first := Vector2i((rect.position / GROUND_DECOR_BLOCK).floor())
	var last := Vector2i((rect.end / GROUND_DECOR_BLOCK).floor())
	for block_y in range(first.y, last.y + 1):
		for block_x in range(first.x, last.x + 1):
			for entry: Dictionary in _ground_decor_block(Vector2i(block_x, block_y)):
				if rect.has_point(entry.point): entries.append(entry)
	return entries

## The shadow under one piece, built the way `_apply_cast_shadow` builds an obstacle's: the
## same texture, mirrored about the contact line and squashed onto the ground, with the
## upper share of it tucked behind the artwork. No lean and no shift, so it never re-aims.
func _decor_shadow_sprite(piece: Sprite2D, anchor: Vector2, parent: Node2D) -> Sprite2D:
	var texture := piece.texture
	var shadow := Sprite2D.new()
	shadow.texture = texture
	shadow.centered = false
	shadow.offset = Vector2.ZERO
	shadow.flip_h = piece.flip_h
	shadow.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	# One step below every decal, so the part tucked behind the piece is really hidden.
	shadow.z_index = -1
	var used := _scenery_bounds(texture.resource_path)
	var scale := piece.scale
	var art_origin: Vector2 = piece.position + (piece.offset-texture.get_size()*.5)*scale
	var art_height := used.size.y*scale.y
	var shadow_height := GROUND_DECOR_SHADOW_SQUASH*art_height
	var bottom := piece.position.y+(1.0-GROUND_DECOR_SHADOW_OVERLAP)*shadow_height
	var basis_y := Vector2(0.0, -GROUND_DECOR_SHADOW_SQUASH*scale.y)
	shadow.transform = Transform2D(Vector2(scale.x, 0.0), basis_y,
		Vector2(art_origin.x, bottom-basis_y.y*used.position.y))
	shadow.set_meta("scenery", {"kind": "ground_decor_shadow", "point": anchor,
		"index": 0, "source_id": "ground_decor"})
	parent.add_child(shadow)
	return shadow

## Builds the litter of one streamed cell: one flat piece plus its fixed ground shadow.
## The caller registers every sprite with the lighting receivers; nothing here collides.
func scatter_ground_decor(key: Vector2i, parent: Node2D) -> Array[Node]:
	var made: Array[Node] = []
	for entry: Dictionary in _ground_decor_in(Rect2(Vector2(key) * CELL, CELL)):
		var sprite := Sprite2D.new()
		sprite.texture = ground_decor_textures[entry.index]
		sprite.position = entry.point
		sprite.scale = Vector2.ONE * float(entry.scale)
		sprite.flip_h = entry.flip
		sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		var anchor: Vector2 = entry.anchor
		if sprite.flip_h: anchor.x = sprite.texture.get_width() - anchor.x
		# The contact anchor sits on the near edge of the piece and stays on the ground
		# line, so the artwork extends away from the viewer like the rubble decals.
		sprite.offset = sprite.texture.get_size() * .5 - anchor
		sprite.set_meta("scenery", entry)
		parent.add_child(sprite)
		made.append(sprite)
		made.append(_decor_shadow_sprite(sprite, entry.point, parent))
	return made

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
	ground_material.set_shader_parameter("tuft_cell", 7.0)
	ground_material.set_shader_parameter("tuft_seam_clear", 0.015)
	ground_material.set_shader_parameter("mark_scale", 1.0)
	# Light pixel litter on the grass field. The mark shapes are fixed in the shader to
	# three readable ones: two horizontal pixels, two vertical pixels, and a 3x3 "Y"
	# sprout.
	ground_material.set_shader_parameter("tuft_rate", 0.915)
	# Uneven litter with a hard split: lush patches are dotted, bare patches grow nothing.
	# Two clump octaves decide where, tuft_bias pushes the field toward bare ground so the
	# lush patches stay islands, and tuft_contrast makes the transition snap instead of
	# fading. tuft_dense then thins only the lush end, so bare and mid ground keep their
	# density.
	ground_material.set_shader_parameter("tuft_contrast", 5.0)
	ground_material.set_shader_parameter("tuft_bias", 0.06)
	ground_material.set_shader_parameter("tuft_dense", 0.33)
	ground_material.set_shader_parameter("tuft_floor", 0.0)
	ground_material.set_shader_parameter("tuft_ceiling", 22.0)
	# Colour: the field stays the dominant tone. Marks keep only a step-and-a-half of the
	# light palette (tuft_tone 0.85 toward the field) so they read as grass texture
	# rather than pale specks, and only 30% get the brighter step.
	ground_material.set_shader_parameter("tuft_bright_share", 0.30)
	ground_material.set_shader_parameter("tuft_tone", 0.85)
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

func _rock_material(flipped: bool, has_face_mask := true) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = ROCK_SHADER
	if has_face_mask:
		material.set_shader_parameter("face_mask", ROCK_FACE_MASK)
	material.set_shader_parameter("has_face_mask", has_face_mask)
	material.set_shader_parameter("mask_flip", flipped)
	return material

func prepare_render_warmup(parent: Node2D) -> void:
	# The initial camera can contain no rocks. Draw the real receiver shader
	# under the loading curtain without adding scenery, colliders or receivers.
	var sample := Sprite2D.new()
	sample.name = "EntryRockWarmup"
	sample.texture = prop_textures[0]
	sample.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	var material := _rock_material(false, battle_obstacle_catalog_path.is_empty())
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
	_decor_cells.erase(key)
	super._retire_cell(key)

func _light_sprite(sprite: Sprite2D) -> void:
	var entry: Dictionary = sprite.get_meta("scenery")
	if entry.kind == "contact": return
	# Ground litter shadows share the obstacles' receiver, so a piece and a boulder cast the
	# same shadow; they are anchored on the piece's contact point instead of re-aiming.
	var is_shadow: bool = entry.kind == "cast_shadow" or entry.kind == "ground_decor_shadow"
	var material := ShaderMaterial.new()
	if is_shadow:
		material.shader = preload(SHADERS + "shadow.gdshader")
		material.set_shader_parameter("opacity_multiplier", obstacle_shadow_strength)
		material.set_shader_parameter("min_opacity", obstacle_shadow_min_opacity)
	elif entry.kind == "prop" and (entry.index == 0 or entry.has("collision_radius")):
		material = _rock_material(sprite.flip_h, not entry.has("collision_radius"))
	else:
		material.shader = preload(SHADERS + "decoration.gdshader")
		# Litter lies flat, so it samples the ground row it was placed on instead of
		# the standing silhouette the rubble and grass receivers shade.
		material.set_shader_parameter("flat_ground", entry.kind == "ground_decor")
	_bind_light(material)
	material.set_shader_parameter("object_root", entry.point if is_shadow else sprite.global_position)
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
	# Flat litter follows the same once-per-cell streaming. It is decoration on the
	# walkable ground: no collider, no contact ellipse, and its shadow is the fixed
	# squashed silhouette the piece brings along, not a re-aimed projection.
	for key: Vector2i in cells.keys():
		if _decor_cells.has(key): continue
		_decor_cells[key] = true
		for node: Node in scatter_ground_decor(key, decals):
			var litter := node as Sprite2D
			_light_sprite(litter)
			cells[key].append(litter)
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
