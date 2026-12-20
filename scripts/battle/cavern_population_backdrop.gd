extends CavernMeadowBackdrop
class_name CavernPopulationBackdrop
## Approved cavern population, base-sorted props and obstacle streaming.
const LANDMARK_STEP := Vector2(1850,1100)
const BATTLE_OBSTACLE_SCALE := 2.0
# --- Obstacle clusters --------------------------------------------------------------
# Obstacles are generated from a cluster field, not from a hand-placed opening set: every
# OBSTACLE_BLOCK square rolls one cluster, and a cell collects the trees of every cluster
# that reaches it. That makes the population fully random per wave, deterministic per
# (seed, position) and independent of streaming order.
# Anchor block. A 700x480 block over a 1920x1080 view is ~6.2 blocks, so the chance below
# times the mean cluster size lands the screen at the approved 15-18 trees.
const OBSTACLE_BLOCK := Vector2(700.0, 480.0)
const OBSTACLE_CLUSTER_CHANCE := 0.76
# Cluster sizes: 1 tree (weight 3), 2 trees (5), 3-5 trees (10), 6-10 trees (5).
const OBSTACLE_CLUSTER_BOUNDS: Array[int] = [1, 2, 5, 10]
const OBSTACLE_CLUSTER_WEIGHTS: Array[float] = [3.0, 5.0, 10.0, 5.0]
# Half of the 1920x1080 camera view. Only used to report "the obstacles on the opening
# screen" for reviews and tests.
const BATTLE_OPENING_HALF_SIZE := Vector2(960.0, 540.0)
# How far a cluster's trees can reach from its anchor; block scans grow by this.
const OBSTACLE_CLUSTER_REACH := 380.0
const OCCLUSION_SHADER = preload("res://shaders/battle/cavern_player_occlusion.gdshader")
const ENEMY_OCCLUSION = preload("res://scripts/battle/cavern_enemy_occlusion.gd")
# Zero requests a fresh per-battle seed; explicit seeds reproduce review layouts.
@export var population_seed: int = 0
## Obstacle seed for the current wave. Zero derives it from `population_seed`, so a battle
## starts from a random layout and every wave rerolls it (see `reroll_obstacles`).
var obstacle_seed := 0
var peak_cells := 0
var profile_enabled := false
var update_profile: Array[Dictionary] = []
var occluding_rocks: Array[Sprite2D] = []
var shadow_enabled := true
var shadow_active_count := 0
var enemy_shadow_active_count := 0
var use_enemy_occlusion_grid := false
var scenery_bounds: Dictionary = {}
var _bounds_to_warm: Array[String] = []
var _obstacle_weights := PackedFloat32Array()
var _obstacle_rng := RandomNumberGenerator.new()

func _init() -> void:
	scenery_config_path = "res://data_config/cavern_meadow_battlefield.json"

func _stream_margin() -> float:
	# Cover a 320 px dash while the next scenery cells stream.
	return 400.0

func _setup() -> void:
	if initialized or not is_instance_valid(player) or not is_inside_tree(): return
	if population_seed == 0:
		var seed_rng := RandomNumberGenerator.new()
		seed_rng.randomize()
		population_seed = maxi(1, seed_rng.randi())
	super._setup()
	# Ground litter reads its alpha bounds for the fixed shadow under each piece, so its
	# textures warm with the rest instead of loading on the first streamed cell.
	for group in [config.props, config.rubble, config.get("ground_decor", [])]:
		for row: Dictionary in group: _bounds_to_warm.append(row.texture)

## The wave manager hands itself over here; every new wave rerolls the obstacle field.
func set_world_context(subject: PlayerController, wave_manager: WaveManager) -> void:
	super.set_world_context(subject, wave_manager)
	if is_instance_valid(wave_manager) and not wave_manager.wave_started.is_connected(_on_wave_started):
		wave_manager.wave_started.connect(_on_wave_started)

func _stream_prewarm_ready() -> bool:
	return _bounds_to_warm.is_empty()

func _step_stream_prewarm() -> void:
	_scenery_bounds(_bounds_to_warm.pop_back())

func landmark(key: Vector2i) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = absi(key.x*83492791 ^ key.y*297121507 ^ population_seed ^ 20261013)
	# One obstacle per broad region, with enough margin between adjacent regions.
	var point := Vector2(key)*LANDMARK_STEP+Vector2(rng.randf_range(-660,660),rng.randf_range(-380,380))
	if point.length()<260.0:
		point = (point.normalized() if not point.is_zero_approx() else Vector2.RIGHT)*260.0
	return _placement("prop",rng.randi_range(0,config.props.size()-1),point,2.0,rng.randf()<.5)

func _nearby_landmarks(point: Vector2) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var block := Vector2i((point/LANDMARK_STEP).floor())
	for y in range(block.y-1,block.y+2):
		for x in range(block.x-1,block.x+2): result.append(landmark(Vector2i(x,y)))
	return result

func _clear_of_large(point: Vector2, nearby: Array[Dictionary], margin: float) -> bool:
	for entry: Dictionary in nearby:
		var d: Vector2 = point-entry.point
		if absf(d.x)<76+margin and d.y>-120-margin and d.y<20+margin: return false
	return true

## Obstacle seed for this battle or wave. Zero means "derive from the battle seed".
func _obstacle_seed_value() -> int:
	return obstacle_seed if obstacle_seed != 0 else population_seed


## Variant weights, built once from the catalog so cluster rolls stay deterministic.
func _obstacle_weight_table() -> PackedFloat32Array:
	if _obstacle_weights.is_empty():
		for row: Dictionary in config.props:
			_obstacle_weights.append(maxf(float(row.get("weight", 1.0)), 0.001))
	return _obstacle_weights


## Cluster size from the approved weights: 1 tree (3), 2 trees (5), 3-5 trees (10),
## 6-10 trees (5). The bucket is picked first, then a size uniformly inside it.
func _cluster_size(rng: RandomNumberGenerator) -> int:
	var bucket := rng.rand_weighted(PackedFloat32Array(OBSTACLE_CLUSTER_WEIGHTS))
	var low := 1 if bucket == 0 else OBSTACLE_CLUSTER_BOUNDS[bucket - 1] + 1
	return rng.randi_range(low, OBSTACLE_CLUSTER_BOUNDS[bucket])


## Every tree of the cluster anchored in one block. Rows stagger sideways and each tree
## gets its own depth step, so a grove layers both left-to-right and top-to-bottom instead
## of reading as a flat grid.
func _cluster_entries(block: Vector2i, seed_value: int) -> Array[Dictionary]:
	var entries: Array[Dictionary] = []
	var rng := RandomNumberGenerator.new()
	rng.seed = absi(block.x * 92837111 ^ block.y * 689287499 ^ seed_value ^ 20261130)
	if rng.randf() >= OBSTACLE_CLUSTER_CHANCE: return entries
	var size := _cluster_size(rng)
	var anchor := Vector2(block) * OBSTACLE_BLOCK + Vector2(
		rng.randf_range(90.0, OBSTACLE_BLOCK.x - 90.0), rng.randf_range(80.0, OBSTACLE_BLOCK.y - 80.0))
	var per_row := clampi(ceili(sqrt(float(size))), 1, 4)
	var column := rng.randf_range(86.0, 106.0)
	var row_shift := column * rng.randf_range(0.46, 0.50) * (-1.0 if rng.randi_range(0, 1) == 0 else 1.0)
	var depth := rng.randf_range(26.0, 32.0) * (-1.0 if rng.randi_range(0, 1) == 0 else 1.0)
	# Trees sitting side by side also step forward or back along the diagonal, which is
	# what makes the crowns overlap up-and-down as well as left-and-right.
	var slope := depth * (0.32 + rng.randf_range(0.0, 0.5)) * (-1.0 if rng.randi_range(0, 1) == 0 else 1.0)
	var mirror := -1.0 if rng.randi_range(0, 1) == 0 else 1.0
	var weights := _obstacle_weight_table()
	for index in size:
		var row := index / per_row
		var col := index % per_row
		var spread := col - (per_row - 1) * 0.5
		var offset := Vector2((spread * column + row * row_shift) * mirror,
			row * depth + spread * slope + rng.randf_range(-depth * 0.18, depth * 0.18))
		var point := (anchor + offset + Vector2(rng.randf_range(-6.0, 6.0), 0.0)).round()
		var variant := rng.rand_weighted(weights)
		entries.append(_placement("prop", variant, point, BATTLE_OBSTACLE_SCALE, rng.randf() < 0.5))
	return entries


## Every obstacle whose base lands inside `rect`, assembled from the clusters of every
## block that can reach it. Independent of streaming order: a cell always sees the same
## trees, whichever cell was built first.
func _obstacles_in(rect: Rect2, seed_value: int) -> Array[Dictionary]:
	var entries: Array[Dictionary] = []
	var reach := Vector2.ONE * OBSTACLE_CLUSTER_REACH
	var first := Vector2i(((rect.position - reach) / OBSTACLE_BLOCK).floor())
	var last := Vector2i(((rect.end + reach) / OBSTACLE_BLOCK).floor())
	for block_y in range(first.y, last.y + 1):
		for block_x in range(first.x, last.x + 1):
			for entry: Dictionary in _cluster_entries(Vector2i(block_x, block_y), seed_value):
				if rect.has_point(entry.point): entries.append(entry)
	return entries


## Every obstacle on the opening screen for the given seed. Reviews and the population
## tests use this; the battle itself streams cells through `_solid_plan`.
func _plan_battle_obstacles(layout_seed: int) -> Array[Dictionary]:
	var screen := Rect2(-BATTLE_OPENING_HALF_SIZE, BATTLE_OPENING_HALF_SIZE * 2.0)
	return _obstacles_in(screen, layout_seed)


## Subclasses clear their own per-cell bookkeeping here before every cell is rebuilt.
func _before_cell_reset() -> void:
	pass


## Rerolls the obstacle field for a new wave. Fully random, so a battle never replays the
## same groves twice; the terrain seed is untouched, so only the props move.
func reroll_obstacles() -> void:
	obstacle_seed = maxi(_obstacle_rng.randi(), 1)
	if not initialized: return
	_before_cell_reset()
	for key: Vector2i in cells.keys():
		_retire_cell(key)
	cells.clear()
	_cell_jobs.clear()
	_pending_cells.clear()
	# Clearing the rect forces `_update_area` to plan and stream every cell again.
	cell_rect = Rect2i()
	_update_area()


## Called once per wave: the meadow's obstacles are regenerated from a fresh seed.
func _on_wave_started(_wave_id: String, _duration_seconds: int) -> void:
	reroll_obstacles()


func _solid_plan(key: Vector2i) -> Array[Dictionary]:
	var rng := RandomNumberGenerator.new()
	rng.seed = absi(key.x*73856093 ^ key.y*19349663 ^ population_seed ^ 14102026)
	var origin := Vector2(key)*CELL
	var plan: Array[Dictionary] = []
	if not battle_obstacle_catalog_path.is_empty():
		# Cluster field: a cell owns the trees whose bases land inside it, so the field is
		# continuous across cell borders and every wave can reroll it.
		var seed_value := _obstacle_seed_value()
		return _obstacles_in(Rect2(origin, CELL), seed_value)
	var nearby := _nearby_landmarks(origin+CELL*.5)
	for entry: Dictionary in nearby:
		if Vector2i((entry.point/CELL).floor())==key: plan.append(entry)
	# At most two small objects per cell. Choose distinct jitter slots so gaps
	# also hold across streamed cell borders, independent of loading order.
	var slots: Array[int] = [0,1,2,3,4,5,6,7]
	var previous_index := -1
	for attempt in rng.randi_range(0,2):
		var slot: int = slots.pop_at(rng.randi_range(0,slots.size()-1))
		var point := origin+Vector2((slot%4+.5)*CELL.x/4,((slot/4)+.5)*CELL.y/2)
		point += Vector2(rng.randf_range(-38,38),rng.randf_range(-34,34))
		if not _clear_of_large(point,nearby,12): continue
		var index := rng.randi_range(0,config.rubble.size()-1)
		if index==previous_index: index = (index+rng.randi_range(1,config.rubble.size()-1))%config.rubble.size()
		previous_index = index
		var factor := 1.0 if index<2 else rng.randf_range(.85,1.16)
		plan.append(_placement("rubble",index,point,factor,rng.randf()<.5))
	return plan

func _scenery_bounds(path: String) -> Rect2:
	# Read alpha bounds once per texture, never during per-frame updates.
	if not scenery_bounds.has(path):
		var source := (load(path) as Texture2D).get_image()
		if source.is_compressed(): source.decompress()
		scenery_bounds[path] = Rect2(source.get_used_rect())
	return scenery_bounds[path]

func _allows_solid(_entry: Dictionary) -> bool:
	return true

func _plan_cell(key: Vector2i) -> Array[Dictionary]:
	return _solid_plan(key).filter(_allows_solid)

func _make_cell(key: Vector2i) -> void:
	var nodes: Array[Node] = []
	cells[key] = nodes
	var plan_started := FrameProfiler.begin()
	var plan := _plan_cell(key)
	FrameProfiler.finish(&"terrain_cell_plan", plan_started)
	# Publish collision and its complete visual before a player can enter.
	var props_started := FrameProfiler.begin()
	for entry: Dictionary in plan:
		_make_solid(entry, nodes)
	FrameProfiler.finish(&"terrain_cell_props", props_started)
	peak_cells = maxi(peak_cells,cells.size())
func _decorate_solid(_sprite: Sprite2D, _nodes: Array[Node]) -> void:
	pass

func _retire_cell(key: Vector2i) -> void:
	for node: Node in cells[key]:
		if node is Sprite2D: occluding_rocks.erase(node)
	super._retire_cell(key)

func _make_solid(entry: Dictionary, nodes: Array[Node]) -> void:
	var sprite := Sprite2D.new()
	sprite.texture = prop_textures[entry.index] if entry.kind=="prop" else rubble_textures[entry.index]
	sprite.position = entry.point
	sprite.scale = Vector2.ONE*float(entry.scale)
	if entry.kind=="rubble": sprite.scale /= float(config.rubble[entry.index].get("texture_density",1.0))
	sprite.flip_h = entry.flip
	var anchor: Vector2 = entry.anchor
	if sprite.flip_h: anchor.x = sprite.texture.get_width()-anchor.x
	sprite.offset = sprite.texture.get_size()*.5-anchor
	sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	sprite.material = decoration_material
	sprite.set_meta("scenery",entry)
	roots.add_child(sprite)
	nodes.append(sprite)
	if entry.kind=="prop":
		# Obstacles block movement at their ground footprint.
		var body := BattleTerrainObstacle.new()
		body.collision_layer = BattleTerrainObstacle.SCENERY_MASK
		body.collision_mask = 0
		var shape := CollisionPolygon2D.new()
		var polygon := PackedVector2Array()
		var radius: Vector2 = entry.get("collision_radius", Vector2(31,12) if entry.index==0 else Vector2(28,5))
		var center := Vector2(0, -radius.y * 0.55) if entry.has("collision_radius") else Vector2(0,-6)
		for i in 12:
			polygon.append(Vector2(cos(i*TAU/12),sin(i*TAU/12))*radius+center)
		shape.polygon = polygon
		body.add_child(shape)
		sprite.add_child(body)
		if entry.index==0 or entry.has("collision_radius"):
			var occlusion_material := ShaderMaterial.new()
			occlusion_material.shader = OCCLUSION_SHADER
			sprite.material = occlusion_material
			occluding_rocks.append(sprite)
	_decorate_solid(sprite, nodes)

func _update_area() -> void:
	var started := Time.get_ticks_usec()
	var previous_rect := cell_rect
	super._update_area()
	var shadow_started := FrameProfiler.begin()
	_update_player_shadow()
	FrameProfiler.finish(&"terrain_occlusion", shadow_started)
	if profile_enabled:
		update_profile.append({"microseconds":Time.get_ticks_usec()-started,"streamed":previous_rect!=cell_rect or last_stream_steps>0,"stream_usec":last_stream_usec,"pending":_pending_cells.size()})

func _update_player_shadow() -> void:
	shadow_active_count = 0
	var source := player.sprite
	var player_rect := source.get_rect()
	var inverse := source.global_transform.affine_inverse()
	var row_x := Vector3(inverse.x.x,inverse.y.x,inverse.origin.x-player_rect.position.x)/player_rect.size.x
	var row_y := Vector3(inverse.x.y,inverse.y.y,inverse.origin.y-player_rect.position.y)/player_rect.size.y
	if source.flip_h: row_x = -row_x+Vector3(0,0,1)
	if source.flip_v: row_y = -row_y+Vector3(0,0,1)
	var hero_area: Rect2 = source.global_transform*player_rect
	for i in range(occluding_rocks.size()-1,-1,-1):
		var rock := occluding_rocks[i]
		if not is_instance_valid(rock) or rock.is_queued_for_deletion():
			occluding_rocks.remove_at(i)
			continue
		var material := rock.material as ShaderMaterial
		var rock_area: Rect2 = rock.global_transform*rock.get_rect()
		var active := shadow_enabled and player.alive and source.is_visible_in_tree() and proxy.global_position.y<rock.global_position.y and hero_area.intersects(rock_area)
		material.set_shader_parameter("shadow_strength",1.0 if active else 0.0)
		material.set_shader_parameter("view_size",horizon.view_size)
		material.set_shader_parameter("fade_start",horizon.far_height()*.62)
		material.set_shader_parameter("fade_end",horizon.ground_fade_end())
		if not active: continue
		shadow_active_count += 1
		material.set_shader_parameter("player_texture",source.texture)
		material.set_shader_parameter("player_uv_x",row_x)
		material.set_shader_parameter("player_uv_y",row_y)
		material.set_shader_parameter("player_frame_origin",Vector2(source.frame_coords)/Vector2(source.hframes,source.vframes))
		material.set_shader_parameter("player_frame_size",Vector2.ONE/Vector2(source.hframes,source.vframes))
		material.set_shader_parameter("player_pixel",Vector2.ONE/player_rect.size)
	enemy_shadow_active_count = ENEMY_OCCLUSION.update(occluding_rocks, shadow_enabled, horizon, use_enemy_occlusion_grid)

func population_stats() -> Dictionary:
	var area: Rect2 = get_viewport().get_canvas_transform().affine_inverse()*get_viewport_rect()
	var stats := {"cells":cells.size(),"small_visible":0,"large_visible":[],"scenery_nodes":0}
	for nodes: Array in cells.values():
		stats.scenery_nodes += nodes.size()
		for node: Node in nodes:
			var entry: Dictionary = node.get_meta("scenery")
			if not area.has_point(entry.point): continue
			if entry.kind=="prop": stats.large_visible.append(entry.index)
			else:
				var screen: Vector2 = world_to_ui*entry.point
				if screen.y>horizon.reveal_at(screen.x): stats.small_visible += 1
	return stats

func get_darkness_entry_direction(world_point: Vector2) -> Vector2:
	if not initialized: return Vector2.ZERO
	var point := world_to_ui*world_point
	# Enemies must approach the local curved edge, not the old horizontal band.
	var threshold: float = horizon.reveal_at(point.x)+16.0
	if point.y>=threshold: return Vector2.ZERO
	var target := world_to_ui.affine_inverse()*Vector2(point.x,threshold+8.0)
	return world_point.direction_to(target)
