extends CavernPopulationBackdrop
class_name CavernGrasslandBackdrop
## Approved R03 grassland: dark soil, layered grass and sparse per-battle props.

@export var grass_clusters_enabled := true
@export var obstacle_shadow_strength := 1.0

var contact_texture: Texture2D
var cast_shadow_material: ShaderMaterial
var shelter_clearance := Rect2()
var _cast_shadows: Array[Dictionary] = []
var _shadow_anchor := Vector2(INF, INF)

func reserve_shelter(area: Rect2) -> void:
	var changed := shelter_clearance.merge(area) if shelter_clearance.has_area() and area.has_area() else (shelter_clearance if not area.has_area() else area)
	shelter_clearance = area
	if not initialized or not is_inside_tree(): return
	for key: Vector2i in cells.keys():
		if not Rect2(Vector2(key)*CELL,CELL).grow(40).intersects(changed): continue
		_retire_cell(key)
		cells.erase(key)
		_cell_jobs.erase(key)
		grass_cells.erase(key)
	cell_rect = Rect2i()
	_update_area()

func _setup() -> void:
	if initialized or not is_instance_valid(player) or not is_inside_tree(): return
	contact_texture = load("res://assets/sprites/background/meadow/pit-contact-shadow.png")
	cast_shadow_material = ShaderMaterial.new()
	cast_shadow_material.shader = load("res://shaders/battle/meadow/pit_shadow.gdshader")
	cast_shadow_material.set_shader_parameter("shadow_opacity", 0.22 * obstacle_shadow_strength)
	super._setup()
	grass_material.shader = load("res://shaders/battle/meadow/pit_grass.gdshader")

func _begin_plan(key: Vector2i) -> Dictionary:
	var state := super._begin_plan(key)
	if not grass_clusters_enabled: return state
	# The second layer starts at the same post-solid RNG position, independently
	# of the first layer. Copy the state instead of planning the solids twice.
	var undergrowth_rng := RandomNumberGenerator.new()
	undergrowth_rng.seed = state.rng.seed
	undergrowth_rng.state = state.rng.state
	state.undergrowth_solids = {"entries":state.solids,"rng":undergrowth_rng}
	state.population_done = false
	state.undergrowth_patch = 0
	return state

func _step_plan(state: Dictionary) -> bool:
	if not grass_clusters_enabled:
		state.plan = state.plan.filter(_allows_solid)
		return true
	if not state.population_done:
		if super._step_plan(state):
			for entry: Dictionary in state.plan:
				if entry.kind=="grass":
					entry.tint = Color(.65,.73,.70) if entry.index!=3 else Color(.66,.69,.65)
			state.population_done = true
		return false
	if state.undergrowth_patch < 119:
		_plan_undergrowth_patch(state, int(state.undergrowth_patch)/17, int(state.undergrowth_patch)%17)
		state.undergrowth_patch += 1
		return false
	if shelter_clearance.has_area():
		state.plan = state.plan.filter(func(entry: Dictionary): return not shelter_clearance.has_point(entry.point))
	return true

func _allows_solid(entry: Dictionary) -> bool:
	return not shelter_clearance.has_area() or not shelter_clearance.has_point(entry.point)

func _plan_undergrowth_patch(state: Dictionary, row: int, col: int) -> void:
	var plan: Array[Dictionary] = state.plan
	var solids: Dictionary = state.undergrowth_solids
	var rng: RandomNumberGenerator = solids.rng
	var origin := Vector2(state.key)*CELL
	var center := origin+Vector2((col+.5)*CELL.x/17,(row+.5)*CELL.y/7)
	center += Vector2(rng.randf_range(-13,13),rng.randf_range(-12,12))
	var moisture := sample_surface(center).a
	if moisture<.5 or rng.randf()>moisture: return
	for blade in rng.randi_range(4,7):
		var point := center+Vector2(rng.randf_range(-22,22),rng.randf_range(-13,13))
		point = point.clamp(origin+Vector2(3,3),origin+CELL-Vector2(3,3)).round()
		var surface := sample_surface(point)
		if surface.a<.43: continue
		var clear := true
		for solid: Dictionary in solids.entries:
			var d: Vector2 = point-solid.point
			if solid.kind=="prop" and absf(d.x)<66 and d.y>-22 and d.y<7: clear = false
			if solid.kind=="rubble" and d.length()<16: clear = false
		if not clear: continue
		var index := rng.randi_range(0,2)
		rng.randf_range(.48,.78) # Keep placement/mirror randomness, not size jitter.
		var entry := _placement("grass",index,point,1.0,rng.randf()<.5)
		var shade := rng.randf_range(.93,1.04)
		entry.tint = Color(.60*shade,.67*shade,.65*shade)
		entry.suitability = surface.a
		entry.undergrowth = true
		plan.append(entry)

func _decorate_solid(sprite: Sprite2D, nodes: Array[Node]) -> void:
	super._decorate_solid(sprite, nodes)
	var entry: Dictionary = sprite.get_meta("scenery")
	# Wide flat props (the dead log) get their ground contact from the cast shadow
	# below; the extra contact ellipse sat clear of the sprite and read as a second,
	# detached shadow.
	if entry.has("collision_radius") or not (entry.kind == "prop" and entry.index != 0):
		var contact := Sprite2D.new()
		contact.texture = contact_texture
		contact.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		contact.position = sprite.position+Vector2(0,2)
		var width := 94.0 if entry.kind=="prop" and entry.index==0 else (90.0 if entry.kind=="prop" else 18.0)
		var height := 25.0 if entry.kind=="prop" and entry.index==0 else (13.0 if entry.kind=="prop" else 7.0)
		if entry.has("collision_radius"):
			var radius: Vector2 = entry.collision_radius
			width = radius.x * sprite.scale.x * 2.0
			height = radius.y * sprite.scale.y * 1.6
		contact.scale = Vector2(width/96,height/48)
		contact.material = decoration_material
		contact.set_instance_shader_parameter("opacity_multiplier", obstacle_shadow_strength)
		contact.set_meta("scenery",{"kind":"contact"})
		decals.add_child(contact)
		nodes.append(contact)
	# Props (rock, dead log) and loose stones are solid obstacles that should block the
	# light; grass keeps only its contact ellipse.
	if entry.kind != "prop" and entry.kind != "rubble": return
	var shadow := Sprite2D.new()
	shadow.texture = sprite.texture
	shadow.offset = Vector2.ZERO
	shadow.centered = false
	shadow.flip_h = sprite.flip_h
	shadow.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	shadow.material = cast_shadow_material
	# Low stones sit closer to the ground, so their silhouette is squashed harder and
	# swings less than a tall prop.
	var is_prop: bool = entry.kind == "prop"
	var squash := 0.55 if is_prop else 0.45
	var overlap := 0.34 if is_prop else 0.28
	var lean_strength := (0.42 if entry.index != 0 else 0.62) if is_prop else 0.34
	var item := {"sprite": sprite, "shadow": shadow, "squash": squash,
		"overlap": overlap, "lean": lean_strength, "cover": 0.10,
		"shift_px": 26.0 if is_prop else 13.0}
	_cast_shadows.append(item)
	_apply_cast_shadow(item)
	shadow.set_meta("scenery",{"kind":"cast_shadow","point":sprite.global_position})
	decals.add_child(shadow)
	# Draw the shadow behind the prop so the overlap that keeps it attached is hidden
	# under the art instead of smudging it.
	if is_instance_valid(sprite) and sprite.get_parent() == decals:
		decals.move_child(shadow, sprite.get_index())
	nodes.append(shadow)

## Places one cast shadow under its prop. The anchor comes from the texture's *alpha
## bounds* (`_scenery_bounds`), so the silhouette starts at the visible bottom row of the
## art instead of at the padded rect edge. The top `item.cover` fraction of the shadow is
## tucked under the obstacle, which is what keeps the two visually welded together.
## The far end leans away from the hero: hero on the left, shadow falling right.
func _apply_cast_shadow(item: Dictionary) -> void:
	var sprite: Sprite2D = item.sprite
	var shadow: Sprite2D = item.shadow
	if not is_instance_valid(sprite) or not is_instance_valid(shadow): return
	if sprite.texture == null: return
	var sx := sprite.scale.x
	var sy := sprite.scale.y
	var squash: float = item.squash
	var texture_size := sprite.texture.get_size()
	var used := Rect2(Vector2.ZERO, texture_size)
	if sprite.texture.resource_path != "":
		used = _scenery_bounds(sprite.texture.resource_path)
	# Texture top-left in the parent's space (Sprite2D is centred by default).
	var art_origin := sprite.position + (sprite.offset - texture_size * 0.5) * Vector2(sx, sy)
	var art_left := art_origin.x + used.position.x * sx
	var art_bottom := art_origin.y + (used.position.y + used.size.y) * sy
	# The authored anchor sits on the ground line; prop textures often bake a dark contact
	# smudge below it, so use the anchor rather than the alpha bound as the contact row.
	art_bottom = sprite.position.y
	var art_height := used.size.y * sy
	var player_point := decals.to_local(player.global_position)
	var delta := sprite.position - player_point
	var away := delta.normalized() if delta.length() > 0.001 else Vector2.RIGHT
	var reach := clampf(delta.length() / 240.0, 0.35, 1.0)
	# The silhouette is mirrored about its contact line, squashed onto the ground and
	# pulled `cover` of its own height up under the obstacle.
	var basis_x := Vector2(sx, 0.0)
	var basis_y := Vector2(-away.x * float(item.lean) * reach, -squash * sy)
	var entry: Dictionary = sprite.get_meta("scenery")
	if entry.has("collision_radius"):
		var anchor := texture_size * 0.5 - sprite.offset
		var anchored_origin := sprite.position - basis_x * anchor.x - basis_y * anchor.y
		# Tuck the projection under raised roots by the authored number of source pixels.
		anchored_origin.y -= float(entry.get("shadow_overlap", 0.0)) * sy
		shadow.transform = Transform2D(basis_x, basis_y, anchored_origin)
		return
	var shadow_height := squash * art_height
	var cover: float = item.get("cover", 0.10)
	var shift_px: float = item.get("shift_px", 26.0)
	# Never slide the shadow further than a quarter of the obstacle width, or a small
	# stone ends up with its shadow beside it instead of under it.
	shift_px = minf(shift_px, used.size.x * sx * 0.25)
	# Some prop textures bake a dark contact smudge into their bottom rows, so the alpha
	# bound sits below the actual body. Pulling the shadow up by `cover` of the obstacle
	# height as well welds the two together whatever the texture does at the base.
	var target := Vector2(art_left + away.x * shift_px * reach,
		art_bottom - cover * art_height - cover * shadow_height)
	var origin := target - (basis_x * used.position.x
		+ basis_y * (used.position.y + used.size.y))
	shadow.transform = Transform2D(basis_x, basis_y, origin)
## Cell retirement leaves cast-shadow pairings behind until the next prune, so a wholesale
## re-plan (the per-wave obstacle reroll) drops them here first.
func _before_cell_reset() -> void:
	_cast_shadows.clear()
	_shadow_anchor = Vector2(INF, INF)


## Cast shadows are re-aimed whenever the hero moves far enough to change their shape.
func _update_cast_shadows() -> void:
	if _cast_shadows.is_empty(): return
	var player_point := decals.to_local(player.global_position)
	if player_point.distance_squared_to(_shadow_anchor) < 36.0: return
	_shadow_anchor = player_point
	var kept: Array[Dictionary] = []
	for item: Dictionary in _cast_shadows:
		if not is_instance_valid(item.sprite) or not is_instance_valid(item.shadow):
			continue
		_apply_cast_shadow(item)
		kept.append(item)
	_cast_shadows = kept

func _update_area() -> void:
	super._update_area()
	if not initialized: return
	if cast_shadow_material != null:
		cast_shadow_material.set_shader_parameter("view_size",horizon.view_size)
		cast_shadow_material.set_shader_parameter("fade_start",horizon.far_height()*.62)
		cast_shadow_material.set_shader_parameter("fade_end",horizon.far_height()+68.0*horizon.art_scale)
	_update_cast_shadows()
