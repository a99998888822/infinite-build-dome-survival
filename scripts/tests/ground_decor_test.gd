extends Node
## Flat ground litter: the approved single-screen density, the drawing contract and the
## promise that the pieces decorate the walkable ground without blocking or shadowing.
## Usage: --headless --path . --scene res://scenes/tests/ground_decor_test.tscn

var game: GameRoot
var flow: MainFlowCoordinator
var battle: BattleRoot
var player: PlayerController
var ground: CavernSunlightBackdrop
var checks := 0
var failures: Array[String] = []
var decor_report: Dictionary = {}

func _ready() -> void:
	WindowSettings._startup_applied = true
	_run.call_deferred()

func frames(count: int = 4) -> void:
	for i in count: await get_tree().process_frame

func check(ok: bool, label: String) -> void:
	checks += 1
	print("PASS " if ok else "FAIL ", label)
	if not ok: failures.append(label)

func wait_for_stream() -> void:
	for i in 600:
		if ground.is_initial_stream_ready() and ground._retiring_nodes.is_empty(): return
		await frames(1)
	check(false, "terrain stream and retired nodes finish within 600 frames")

## Every streamed litter sprite, keyed by its contact point.
func litter_nodes() -> Dictionary:
	var result := {}
	if not is_instance_valid(ground): return result
	for nodes: Array in ground.cells.values():
		for node: Node in nodes:
			if not node is Sprite2D or not node.has_meta("scenery"): continue
			var entry: Dictionary = node.get_meta("scenery")
			if str(entry.kind) == "ground_decor": result[entry.point] = node
	return result

func verify_scatter_field() -> void:
	var probe := CavernSunlightBackdrop.new()
	probe.config = ground.config
	# `ground_fade_end()` is where the decoration receiver reaches full opacity, so a piece
	# above that screen row is faded into the far scenery rather than read as litter.
	var opaque_from: float = ground.horizon.ground_fade_end()
	var screens: Array[Rect2] = [Rect2(-960.0,-540.0,1920.0,1080.0),Rect2(137.0,-311.0,1920.0,1080.0),Rect2(-2733.0,877.0,1920.0,1080.0)]
	var total := 0
	var visible_total := 0
	var samples := 0
	var minimum := 1<<30
	var maximum := 0
	var visible_minimum := 1<<30
	var visible_maximum := 0
	var ids := {}
	for screen: Rect2 in screens:
		for index in 60:
			probe.population_seed = 1000+index*7+int(screen.position.x)
			var pieces := probe._ground_decor_in(screen)
			var visible := 0
			for entry: Dictionary in pieces:
				if entry.point.y-screen.position.y <= opaque_from: continue
				visible += 1
				ids[entry.source_id] = true
			total += pieces.size()
			visible_total += visible
			samples += 1
			minimum = mini(minimum,pieces.size())
			maximum = maxi(maximum,pieces.size())
			visible_minimum = mini(visible_minimum,visible)
			visible_maximum = maxi(visible_maximum,visible)
	var mean := float(total)/float(maxi(samples,1))
	var visible_mean := float(visible_total)/float(maxi(samples,1))
	check(visible_mean >= 1.8 and visible_mean <= 3.0,
		"a 1920x1080 screen shows the sparse 2-3 pieces (mean %.2f, range %d-%d)" % [visible_mean,visible_minimum,visible_maximum])
	check(maximum <= 8,
		"the scatter never crowds a screen (%d planned at most, mean %.2f)" % [maximum,mean])
	check(ids.size() == ground.config.ground_decor.size(),
		"every supplied piece appears in the scatter field %s" % [ids.keys()])
	# Pieces of one block keep their distance instead of stacking, and the field is
	# deterministic in (block, seed) so a wave reroll cannot move it.
	var separated := true
	var stable := true
	for block_y in range(-2,3):
		for block_x in range(-2,3):
			probe.population_seed = 424242
			var block := probe._ground_decor_block(Vector2i(block_x,block_y))
			stable = stable and block == probe._ground_decor_block(Vector2i(block_x,block_y))
			for i in block.size():
				for j in range(i+1,block.size()):
					separated = separated and block[i].point.distance_to(block[j].point) >= CavernSunlightBackdrop.GROUND_DECOR_SEPARATION
	check(separated, "pieces of one block keep their separation instead of heaping up")
	check(stable, "litter is deterministic in block and population seed")
	# The block field must tile without a seam: a piece planned in one block is owned by
	# exactly one streamed cell, so nothing is drawn twice on a cell border.
	var owned := 0
	var planned := {}
	var screen := screens[0]
	probe.population_seed = ground.population_seed
	var first := Vector2i((screen.position/CavernBattleBackdrop.CELL).floor())
	var last := Vector2i((screen.end/CavernBattleBackdrop.CELL).floor())
	for key_y in range(first.y,last.y+1):
		for key_x in range(first.x,last.x+1):
			for entry: Dictionary in probe._ground_decor_in(Rect2(Vector2(key_x,key_y)*CavernBattleBackdrop.CELL,CavernBattleBackdrop.CELL)):
				owned += 1
				planned[entry.point] = true
	check(owned == planned.size(), "each planned piece belongs to exactly one cell")
	decor_report["visible_mean_per_screen"] = visible_mean
	decor_report["visible_range"] = [visible_minimum,visible_maximum]
	decor_report["planned_mean_per_screen"] = mean
	decor_report["planned_range"] = [minimum,maximum]
	decor_report["opaque_from"] = opaque_from
	decor_report["samples"] = samples
	probe.free()

func verify_litter_nodes() -> void:
	var nodes := litter_nodes()
	check(not nodes.is_empty(), "the streamed cells carry flat ground litter")
	var nearest := CavernSunlightBackdrop.SHADERS + "decoration.gdshader"
	var exact_scale := true
	var exact_pixels := true
	var flat_lit := true
	var no_children := true
	var below_effects := true
	var synced := true
	for node: Sprite2D in nodes.values():
		var entry: Dictionary = node.get_meta("scenery")
		exact_scale = exact_scale and node.scale == Vector2.ONE*CavernSunlightBackdrop.GROUND_DECOR_SCALE
		exact_scale = exact_scale and node.texture_filter == CanvasItem.TEXTURE_FILTER_NEAREST
		exact_pixels = exact_pixels and node.position == node.position.round() and entry.point == node.position
		exact_pixels = exact_pixels and node.texture == ground.ground_decor_textures[entry.index]
		no_children = no_children and node.get_child_count() == 0
		below_effects = below_effects and node.get_parent() == ground.decals \
			and node.z_as_relative and node.z_index == 0 \
			and ground.decals.z_index < CombatRenderWorld.EFFECT_BASE_Z
		var material := node.material as ShaderMaterial
		flat_lit = flat_lit and material != null and material.shader.resource_path == nearest
		flat_lit = flat_lit and material.get_shader_parameter("flat_ground") == true
		flat_lit = flat_lit and material.get_shader_parameter("cloud_texture") == CavernSunlightBackdrop.CLOUD_TEXTURE
		synced = synced and absf(float(material.get_shader_parameter("sun_time"))-ground.environment_time) < .04
	check(exact_scale, "litter keeps the exact 2x grain with nearest filtering")
	check(exact_pixels, "litter textures and contact points match the configuration")
	check(no_children, "litter carries no collision body")
	check(below_effects, "litter draws on the ground decal layer, below effects and actors")
	check(flat_lit, "litter uses the production decoration receiver with flat ground shading")
	check(synced, "litter shares the current cloud time with every other receiver")
	verify_ground_shadows(nodes, nearest)

func shadow_rings() -> Dictionary:
	var result := {}
	if not is_instance_valid(ground): return result
	for nodes: Array in ground.cells.values():
		for node: Node in nodes:
			if not node is Sprite2D or not node.has_meta("scenery"): continue
			var entry: Dictionary = node.get_meta("scenery")
			if str(entry.kind) == "ground_decor_shadow": result[entry.point] = node
	return result

## The fixed ground shadow: one extra sprite per piece, the piece's own silhouette mirrored
## about its contact line and squashed, with `GROUND_DECOR_SHADOW_OVERLAP` of it tucked
## behind the artwork, drawn one layer lower with the obstacles' own shadow receiver.
func verify_ground_shadows(pieces: Dictionary, _nearest: String) -> void:
	var shadows := shadow_rings()
	check(shadows.size() == pieces.size(), "every piece carries exactly one fixed ground shadow")
	# Only the lowest 30% of the squashed silhouette may show below the contact line.
	var visible_share := 1.0-CavernSunlightBackdrop.GROUND_DECOR_SHADOW_OVERLAP
	var squash_ok := true
	var overlap_ok := true
	var behind := true
	var shadow_material_ok := true
	var shadow_receiver := CavernSunlightBackdrop.SHADERS + "shadow.gdshader"
	for point: Vector2 in pieces:
		var piece: Sprite2D = pieces[point]
		var shadow := shadows.get(point) as Sprite2D
		if shadow == null: continue
		var transform := shadow.transform
		squash_ok = squash_ok and shadow.texture == piece.texture and shadow.flip_h == piece.flip_h
		squash_ok = squash_ok and shadow.texture_filter == CanvasItem.TEXTURE_FILTER_NEAREST
		squash_ok = squash_ok and is_zero_approx(transform.y.x)
		var art_height: float = shadow.texture.get_height()*piece.scale.y
		squash_ok = squash_ok and absf(transform.y.y+CavernSunlightBackdrop.GROUND_DECOR_SHADOW_SQUASH*piece.scale.y) < .001
		# The quad's bottom row is the deepest pixel; the strip below the contact line must be
		# the visible share of the squashed height, and the rest sits behind the artwork.
		var bottom := transform.origin.y+transform.y.y*shadow.get_rect().position.y
		var top := transform.origin.y+transform.y.y*shadow.get_rect().end.y
		var height := bottom-top
		overlap_ok = overlap_ok and absf(height-CavernSunlightBackdrop.GROUND_DECOR_SHADOW_SQUASH*art_height) < .01
		overlap_ok = overlap_ok and absf((bottom-point.y)/height-visible_share) < .02
		behind = behind and shadow.z_index < piece.z_index and shadow.get_parent() == piece.get_parent()
		var material := shadow.material as ShaderMaterial
		shadow_material_ok = shadow_material_ok and material != null
		shadow_material_ok = shadow_material_ok and material.shader.resource_path == shadow_receiver
		shadow_material_ok = shadow_material_ok and material.get_shader_parameter("object_root") == point
	check(squash_ok, "the shadow is the piece's own silhouette mirrored and squashed onto the ground")
	check(overlap_ok, "%.0f%% of the shadow hides behind the piece, %.0f%% reads under it"
		% [CavernSunlightBackdrop.GROUND_DECOR_SHADOW_OVERLAP*100.0,visible_share*100.0])
	check(behind, "the shadow sits one layer under its piece, on the same ground decal node")
	check(shadow_material_ok, "the shadow uses the obstacle shadow receiver, anchored on the piece")

func verify_non_blocking() -> void:
	var props := 0
	var bodies := 0
	for nodes: Array in ground.cells.values():
		for node: Node in nodes:
			if not node is Sprite2D or not node.has_meta("scenery"): continue
			if str(node.get_meta("scenery").kind) != "prop": continue
			props += 1
			for child in node.get_children():
				if child is BattleTerrainObstacle: bodies += 1
	check(props > 0 and bodies == props, "litter adds no collision body, only the obstacles block")
	# One piece per planned entry: the shadow is its own node, not a second copy of the art.
	var planned := {}
	for key: Vector2i in ground.cells:
		for entry: Dictionary in ground._ground_decor_in(Rect2(Vector2(key)*CavernBattleBackdrop.CELL,CavernBattleBackdrop.CELL)):
			planned[entry.point] = true
	check(litter_nodes().size() == planned.size(),
		"litter draws exactly one flat piece per planned entry")
	var litter_shadows := 0
	var shadows := 0
	for pair: Dictionary in ground._cast_shadows:
		shadows += 1
		var source: Sprite2D = pair.sprite
		if not is_instance_valid(source) or not source.has_meta("scenery"): continue
		if str(source.get_meta("scenery").kind) != "prop": litter_shadows += 1
	check(shadows > 0 and litter_shadows == 0,
		"litter never joins the re-aimed obstacle shadow list")
	var contact_offsets := {}
	for child: Node in ground.decals.get_children():
		if not child is Sprite2D or not child.has_meta("scenery"): continue
		if str(child.get_meta("scenery").kind) != "contact": continue
		contact_offsets[(child as Sprite2D).position - Vector2(0,2)] = true
	var contact_free := true
	for point: Vector2 in litter_nodes().keys():
		contact_free = contact_free and not contact_offsets.has(point)
	check(contact_free, "litter gets no contact ellipse, only its fixed ground shadow")
	decor_report["streamed"] = litter_nodes().size()
	decor_report["shadows"] = shadow_rings().size()
	decor_report["props"] = props

func verify_wave_stability() -> void:
	var before := litter_nodes().keys()
	before.sort()
	battle.wave_manager.wave_started.emit("litter_probe", 10)
	await wait_for_stream()
	await frames(2)
	var after := litter_nodes().keys()
	after.sort()
	check(not before.is_empty() and before == after,
		"a wave reroll moves the obstacles but leaves the ground litter in place")

func _run() -> void:
	CampProgression.begin_transient_session()
	CombatSettings.combat_guide_seen = true
	get_tree().root.size = Vector2i(1152, 648)
	game = load("res://scenes/core/game_root.tscn").instantiate() as GameRoot
	get_tree().root.add_child(game)
	get_tree().current_scene = game
	await frames(12)
	flow = game.get_main_flow_coordinator()
	flow.enter_battle_selection("character_void_hunter", ["weapon_void_blade"])
	await frames()
	check(flow.confirm_character_selection(), "normal character selection enters battle")
	await frames(16)
	battle = (game.get_node("SceneDirector") as GameSceneDirector).battle_root as BattleRoot
	player = battle.player
	ground = get_tree().get_first_node_in_group("battle_cavern") as CavernSunlightBackdrop
	if ground == null:
		check(false, "production battle exposes the sunlight backdrop")
		get_tree().quit(1)
		return
	battle.wave_manager.set_process(false)
	battle.wave_manager.clear_battle_entities()
	player.set_physics_process(false)
	await wait_for_stream()
	check(ground.ground_decor_textures.size() == ground.config.ground_decor.size(),
		"every configured litter texture loads")
	verify_scatter_field()
	verify_litter_nodes()
	verify_non_blocking()
	await verify_wave_stability()
	flow.enter_start_page()
	await frames(15)
	check(get_tree().get_nodes_in_group("battle_cavern").is_empty(), "litter releases with the battle scenery")
	print("GROUND_DECOR_REPORT ", JSON.stringify(decor_report))
	AudioManager.stop_bgm()
	AudioManager.stop_combat_sfx()
	print("GROUND_DECOR_TEST_COMPLETE checks=", checks, " failures=", failures)
	get_tree().quit(0 if failures.is_empty() else 1)
