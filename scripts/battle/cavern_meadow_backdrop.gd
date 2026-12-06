extends CavernBattleBackdrop
class_name CavernMeadowBackdrop
## Configured grassland surface inside the approved cavern depth layers.
## The surface is procedural; only the context image (which drives placement) is
## still an asset.
const SURFACE_SHADER = preload("res://shaders/terrain/meadow_ground.gdshader")
const SURFACE_CLOUD = preload("res://assets/sprites/background/meadow/sunlight/cloud_noise.png")
var surface_context: Image
var sample_offset := Vector2(1320,1120)

# Tiny grass tufts cut from the approved art sheet (artifacts/reference/grass_assets).
# They are scattered sparsely on the procedural grass patches: one sprite, or a pair
# when the hash allows, never near the seam. Their two colours are painted relative to
# the ground tone (grass_low * tone_dim): the stalk is ground * 0.75 and the leaf blade
# ground * 1.20, so each tuft reads as a deep stalk with a light tip. Recolour with
# scripts/tools/recolor_grass_tufts.py, never by hand.
const TUFT_TEXTURES: Array[Texture2D] = [
	preload("res://assets/sprites/background/meadow/grass_tufts/grass_tuft_a.png"),
	preload("res://assets/sprites/background/meadow/grass_tufts/grass_tuft_b.png"),
	preload("res://assets/sprites/background/meadow/grass_tufts/grass_tuft_c.png"),
	preload("res://assets/sprites/background/meadow/grass_tufts/grass_tuft_d.png"),
]
# The ground shader still uses its default seed; keep these in sync.
# Default matches the ground shader; the sunlight backdrop overrides it with the
# per-battle seed so the tufts follow the terrain that is actually drawn.
var terrain_seed := 7.0
const TUFT_SCALE := 4.0
const TUFT_STEP := Vector2(112.0, 104.0)
const TUFT_CHANCE := 0.80
const TUFT_PAIR_CHANCE := 0.30
# Signed distance to the grass/soil threshold a tuft must clear to be placed.
const TUFT_GRASS_MARGIN := 0.060

## True when the point and its four neighbours all sit well inside a grass patch.
## Testing a small cross instead of a single point keeps tufts off the seam even if the
## CPU port is a few pixels off from the shader.
func _on_grass(point: Vector2) -> bool:
	const OFFSET := 26.0
	for step: Vector2 in [Vector2.ZERO, Vector2(OFFSET, 0), Vector2(-OFFSET, 0),
			Vector2(0, OFFSET), Vector2(0, -OFFSET)]:
		if TerrainField.grass_amount(point + step, terrain_seed, AttackFootprint.ELLIPSE_RATIO) < TUFT_GRASS_MARGIN:
			return false
	return true

func _tuft_hash(key: Vector2i, col: int, row: int, salt: int) -> float:
	return TerrainField.hash12(Vector2(key.x * 97.0 + col * 13.0 + salt * 7.0,
		key.y * 89.0 + row * 17.0 + salt * 3.0), 13102026.0)

func _make_tuft(point: Vector2, variant: int, flip: bool) -> Sprite2D:
	var sprite := Sprite2D.new()
	sprite.texture = TUFT_TEXTURES[posmod(variant, TUFT_TEXTURES.size())]
	sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	sprite.position = point
	sprite.scale = Vector2.ONE * TUFT_SCALE
	sprite.flip_h = flip
	sprite.z_as_relative = false
	sprite.z_index = CombatRenderWorld.GRASS_Z
	# Bottom of the art sits on the ground point, like the grass batches.
	sprite.offset.y = -sprite.texture.get_height() * 0.5
	sprite.set_meta("scenery", {"kind": "tuft", "index": variant, "point": point})
	return sprite

## Sparsely scatter the tiny grass tufts over the grass patches inside one cell.
func scatter_tufts(key: Vector2i, parent: Node2D) -> Array[Node]:
	var made: Array[Node] = []
	var origin := Vector2(key) * CELL
	var cols := maxi(int(CELL.x / TUFT_STEP.x), 1)
	var rows := maxi(int(CELL.y / TUFT_STEP.y), 1)
	for row in rows:
		for col in cols:
			if _tuft_hash(key, col, row, 0) >= TUFT_CHANCE: continue
			var hx := _tuft_hash(key, col, row, 1)
			var hy := _tuft_hash(key, col, row, 2)
			var point := (origin + Vector2((float(col) + 0.2 + hx * 0.6) * TUFT_STEP.x,
				(float(row) + 0.2 + hy * 0.6) * TUFT_STEP.y)).round()
			if not _on_grass(point):
				continue
			var variant := int(hx * 4.0) % TUFT_TEXTURES.size()
			var tuft := _make_tuft(point, variant, hx < 0.5)
			parent.add_child(tuft)
			made.append(tuft)
			# Optional companion: a second tuft a few pixels to the side.
			var hp := _tuft_hash(key, col, row, 3)
			if hp < TUFT_PAIR_CHANCE:
				var side := -1.0 if hy < 0.5 else 1.0
				var pair_point := (point + Vector2(side * (3.0 + hp * 5.0), 1.0)).round()
				if _on_grass(pair_point):
					var pair := _make_tuft(pair_point, variant + 1 + int(hp * 2.0), !(hx < 0.5))
					parent.add_child(pair)
					made.append(pair)
	return made
func _stream_margin() -> float:
	# A continuous surface needs only the maximum prop/grass overhang loaded.
	return 180.0

func _setup() -> void:
	if initialized or not is_instance_valid(player) or not is_inside_tree(): return
	var surface_config: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(scenery_config_path))
	surface_context = (load(str(surface_config.surface_context)) as Texture2D).get_image()
	if surface_context.is_compressed(): surface_context.decompress()
	super._setup()
	ground_material.shader = SURFACE_SHADER
	ground_material.set_shader_parameter("cloud_texture",SURFACE_CLOUD)
	ground_material.set_shader_parameter("projection_y",AttackFootprint.ELLIPSE_RATIO)

func sample_surface(point: Vector2) -> Color:
	var pixel := Vector2(point.x,point.y/AttackFootprint.ELLIPSE_RATIO)+sample_offset
	return surface_context.get_pixel(posmod(floori(pixel.x/8.0),surface_context.get_width()),
		posmod(floori(pixel.y/8.0),surface_context.get_height()))

func _placement(kind: String, index: int, point: Vector2, factor: float, flip := false) -> Dictionary:
	var group: Array = config.grass if kind=="grass" else (config.rubble if kind=="rubble" else config.props)
	var row: Dictionary = group[index]
	var entry := {"kind":kind,"index":index,"point":point.round(),"scale":factor,"flip":flip,
		"anchor":Vector2(row.anchor[0],row.anchor[1]),"source_id":row.id}
	if row.has("collision_radius"):
		var radius: Array = row.collision_radius
		entry.collision_radius = Vector2(radius[0], radius[1])
	if row.has("shadow_overlap"):
		entry.shadow_overlap = float(row.shadow_overlap)
	return entry

func _plan_cell(key: Vector2i) -> Array[Dictionary]:
	var rng := RandomNumberGenerator.new()
	rng.seed = absi(key.x*73856093 ^ key.y*19349663 ^ 15102026)
	var origin := Vector2(key)*CELL
	var plan: Array[Dictionary] = []
	var solid_roots: Array[Vector2] = []
	# Two permanent world landmarks frame the starting clearing, rather than
	# following the camera. Their anchors also reserve space in adjacent cells.
	for group: Dictionary in config.initial_groups:
		var point := Vector2(group.point[0],group.point[1])
		solid_roots.append(point)
		if Vector2i((point/CELL).floor())==key:
			plan.append(_placement("prop",group.prop_index,point,2.0))
			plan.append(_placement("rubble",group.rubble_index,point+Vector2(48,17),1.0))
	# A few readable stone silhouettes, with the starting clearing left open.
	if rng.randf()<.22 and not prop_textures.is_empty():
		var point := origin+Vector2(rng.randf_range(95,435),rng.randf_range(85,200))
		var clear := point.length()>230
		for other: Vector2 in solid_roots:
			if point.distance_to(other)<170: clear = false
		if clear:
			var index := rng.randi_range(0,prop_textures.size()-1)
			plan.append(_placement("prop",index,point,2.0))
			solid_roots.append(point)
	for attempt in 2:
		if rng.randf()>.46: continue
		var point := origin+Vector2(rng.randf_range(40,490),rng.randf_range(35,220))
		var clear := true
		for other: Vector2 in solid_roots:
			if point.distance_to(other)<105: clear = false
		if not clear: continue
		var index := posmod(key.x*3+key.y*5+attempt*2,rubble_textures.size())
		plan.append(_placement("rubble",index,point,
			2.0 if rng.randf()<.28 else 1.0,rng.randf()<.5))
		solid_roots.append(point)
	# Grass follows the original meadow's green regions, gathered into groups
	# with clear soil between them. All sampling is performed when a cell loads.
	var groups: Array[Vector2] = []
	for cluster in 7:
		var center := origin+CELL*.5
		var best := -1.0
		for attempt in 5:
			var candidate := origin+Vector2(rng.randf_range(35,495),rng.randf_range(28,217))
			var score := sample_surface(candidate).a
			for previous: Vector2 in groups:
				if candidate.distance_to(previous)<65: score -= 1.0
			if score>best:
				best = score
				center = candidate
		if best<.15: continue
		groups.append(center)
		var points: Array[Vector2] = []
		for blade in rng.randi_range(4,8):
			var point := (center+Vector2(rng.randf_range(-42,42),rng.randf_range(-21,21))).round()
			var local := sample_surface(point)
			if local.a<.22 and rng.randf()>.18: continue
			var clear := true
			for other: Vector2 in solid_roots:
				if absf(point.x-other.x)<57 and point.y>other.y-95 and point.y<other.y+12: clear = false
			for other: Vector2 in points:
				if point.distance_to(other)<13: clear = false
			if not clear: continue
			points.append(point)
			var index := 3 if rng.randf()<maxf(0.0,.7-local.a)*.40 else rng.randi_range(0,2)
			var entry := _placement("grass",index,point,2.0 if rng.randf()<.10 else 1.0,rng.randf()<.5)
			entry.tint = Color(.82,.91,.90,1.0)
			plan.append(entry)
	return plan
