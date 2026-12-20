extends CavernBattleBackdrop
class_name CavernMeadowBackdrop
## Configured grassland surface inside the approved cavern depth layers.
const SURFACE_SHADER = preload("res://shaders/terrain/meadow_ground.gdshader")
const SURFACE_CLOUD = preload("res://assets/sprites/background/meadow/sunlight/cloud_noise.png")
func _stream_margin() -> float:
	# A continuous surface needs only the maximum prop overhang loaded.
	return 180.0

func _setup() -> void:
	if initialized or not is_instance_valid(player) or not is_inside_tree(): return
	super._setup()
	ground_material.shader = SURFACE_SHADER
	ground_material.set_shader_parameter("cloud_texture",SURFACE_CLOUD)
	ground_material.set_shader_parameter("projection_y",AttackFootprint.ELLIPSE_RATIO)

func _placement(kind: String, index: int, point: Vector2, factor: float, flip := false) -> Dictionary:
	var group: Array = config.rubble if kind=="rubble" else config.props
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
	if not rubble_textures.is_empty():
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
	return plan
