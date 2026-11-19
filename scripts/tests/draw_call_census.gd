extends "res://scripts/tests/seven_weapon_performance.gd"
## Draw-call census for the seven-weapon stress fixture.
##
## One invocation runs ONE configuration. `--hide=<category>` suppresses that
## visual category for the whole run by hiding its CanvasItems as they appear;
## `--hide=none` is the baseline. The fixture is fixed-step with static enemies,
## so frame N is the same simulation in every run: comparing draw calls at the
## same frame index is causal, not a time-window average.
##
## Equivalence guard: every run records the damage receipt. A hidden category
## that changes any enemy's HP proves hiding leaked into gameplay.
##
## Usage: --scene res://scenes/tests/draw_call_census.tscn --
##        --hide=none|damage_numbers|... --frames=300 --output=<path>

const HIDDEN_ARG := "--hide="
const SCRIPT_ARG := "--hide-script="
const DEFAULT_CATEGORIES := ["none", "damage_numbers", "reaction_text", "hit_feedback",
	"spell_vfx", "projectiles", "status_visual", "enemies", "player"]

## Scripts that need an explicit bucket; everything else under scripts/effects/
## is a spell visual.
const SCRIPT_CATEGORY := {
	"res://scripts/effects/combat_damage_number.gd": "damage_numbers",
	"res://scripts/effects/damage_number_layer.gd": "damage_numbers",
	"res://scripts/effects/element_reaction_text.gd": "reaction_text",
	"res://scripts/effects/combat_hit_feedback.gd": "hit_feedback",
	"res://scripts/effects/hit_particle_burst.gd": "hit_feedback",
	"res://scripts/effects/enemy_hit_visual.gd": "hit_feedback",
	"res://scripts/effects/combat_impact_r02.gd": "hit_feedback",
	"res://scripts/effects/reaction_block_visual.gd": "hit_feedback",
	"res://scripts/effects/element_reaction_visual.gd": "hit_feedback",
	"res://scripts/effects/enchantment_block_vfx.gd": "hit_feedback",
	"res://scripts/effects/weapon_block_vfx.gd": "hit_feedback",
	"res://scripts/effects/enemy_status_visual.gd": "status_visual",
	"res://scripts/effects/lightning_status_visual.gd": "status_visual",
	"res://scripts/effects/enemy_frost_visual.gd": "status_visual",
	"res://scripts/effects/enemy_super_armor_visual.gd": "status_visual",
	"res://scripts/effects/ice_field_effect.gd": "status_visual",
	"res://scripts/effects/fire_patch.gd": "status_visual",
	"res://scripts/effects/fire_seed.gd": "status_visual",
}

var _graphical := false
var _hidden_category := ""
var _hidden_script := ""
var _recorded: Array[CanvasItem] = []
var _seen: Dictionary = {}
var _census: Dictionary = {}
var _frame_draws: Array[int] = []
var _frame_wall: Array[float] = []
var _frame_items: Array[int] = []
var _frame_hidden: Array[int] = []
var _phase_hidden := false


func _run() -> void:
	_graphical = DisplayServer.get_name() != "headless"
	var args := OS.get_cmdline_user_args()
	if _graphical and not "--background-capture" in args:
		get_tree().quit(2)
		return
	for arg in args:
		if arg.begins_with("--output="): output = arg.trim_prefix("--output=")
		if arg.begins_with("--frames="): sample_count = int(arg.trim_prefix("--frames="))
		if arg.begins_with("--seed="): random_seed = int(arg.trim_prefix("--seed="))
		if arg.begins_with(HIDDEN_ARG):
			var requested := arg.trim_prefix(HIDDEN_ARG)
			_hidden_category = "" if requested == "none" else requested
		if arg.begins_with(SCRIPT_ARG):
			_hidden_script = arg.trim_prefix(SCRIPT_ARG)
	enchantments = "--enchanted" in args
	if "--batched-numbers" in args:
		GameGlobal.set_runtime_flag(EnemyController.BATCHED_NUMBERS_FLAG, true)
	if _graphical:
		get_window().unfocusable = true
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	CampProgression.begin_transient_session()
	EffectScheduler.set_process(false)
	get_tree().node_added.connect(_on_node_added)
	var positions: Array = []
	for i in 48:
		positions.append(Vector2(100 + (i % 12) * 42, (i / 12 - 1.5) * 56))
	await prepare(BOW, positions)
	player.modifier_stack.set_base_stat("load_capacity", 1000)
	for id in [HAMMER, DAGGER, LAMP, PLASMA, SPEAR, COIN]:
		check(loadout.equip_weapon(id), "seven-weapon equip " + id)
	for w: WeaponInstance in loadout.weapon_instances:
		while w.level < 5: loadout.upgrade_weapon(w.weapon_id)
		if enchantments:
			for item_id in ["scroll_split", "scroll_fire", "scroll_lightning"]:
				var item := player.item_inventory.add_item_from_base(item_id, "seven_weapon_probe")
				check(loadout.attach_item_to_weapon(w.weapon_id, str(item.item_instance_id)), "probe attach " + item_id)
		weapon = w
		for pair in [["projectile_count", 7.0], ["area_size", 227.0], ["damage_area_size", 230.0], ["attack_speed", 39.0], ["crit_chance", 100.0], ["crit_damage", 590.0]]:
			total(pair[0], pair[1])
	loadout.set_process(false)
	loadout.set_physics_process(false)
	for enemy in enemies: enemy.current_hp = 100000000
	host.add_to_group("combat_render_world")
	host.position = Vector2(960, 540)
	for camera in player.find_children("*", "Camera2D", true, false):
		camera.enabled = false
	var camera := Camera2D.new()
	add_child(camera)
	camera.position = Vector2(960, 540)
	camera.make_current()
	_freeze(host)
	await frames()
	_thaw(host)
	seed(random_seed)
	for frame in sample_count:
		var started := Time.get_ticks_usec()
		# Paired A/B inside one run: even frames hide the category, odd frames
		# show it. Run-to-run drift cannot bias the comparison because both
		# arms experience the same seconds of the same simulation.
		var hide_now := _has_target() and frame % 2 == 0
		_thaw(host)
		loadout.active_casting.tick(1.0 / 60.0)
		loadout.active_casting.auto_attack()
		var ticking: Array[Node] = []
		_collect_ticks(host, ticking)
		for node in ticking:
			if not is_instance_valid(node) or node.is_queued_for_deletion(): continue
			if node.is_physics_processing() and node.has_method("_physics_process"): node.call("_physics_process", 1.0 / 60.0)
			if node.is_processing() and node.has_method("_process"): node.call("_process", 1.0 / 60.0)
		EffectScheduler._process(1.0 / 60.0)
		_freeze(host)
		if hide_now:
			_sweep_hidden()
		else:
			_restore_hidden()
		if _graphical: await RenderingServer.frame_post_draw
		await get_tree().process_frame
		_frame_hidden.append(1 if hide_now else 0)
		_frame_draws.append(int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)))
		_frame_wall.append(float(Time.get_ticks_usec() - started) / 1000.0)
		if not hide_now:
			_capture_census()
	var hp: Array = []
	for enemy in enemies: hp.append(enemy.current_hp)
	# Second phase: the simulation is already frozen, so the only difference
	# between paired frames is visibility. This isolates render cost from the
	# probe's own bookkeeping, which the alternating simulation phase cannot.
	var frozen := {}
	if _has_target():
		frozen = await _frozen_ab(120)
	var report := {
		"probe": "draw_call_census", "hidden": _hidden_category if not _hidden_category.is_empty() else "none",
		"hidden_script": _hidden_script,
		"graphical": _graphical, "seed": random_seed, "enchanted": enchantments,
		"frames": sample_count, "static_enemies": 48, "fixed_step": true, "paired_ab": true,
		"frame_draws": _frame_draws, "frame_wall_ms": _frame_wall, "frame_items": _frame_items,
		"frame_hidden": _frame_hidden, "census": _census, "frozen": frozen,
		"hp_receipt": hp, "failures": failures,
	}
	DirAccess.make_dir_recursive_absolute(output.get_base_dir())
	FileAccess.open(output, FileAccess.WRITE).store_string(JSON.stringify(report))
	var draws_float: Array[float] = []
	for value in _frame_draws:
		draws_float.append(float(value))
	print("CENSUS_RUN ", JSON.stringify({
		"hidden": report.hidden, "frames": sample_count,
		"draws_mean": _stats(draws_float).mean,
		"items_max": _total_items(), "hp": hp[0]}))
	host.queue_free()
	await frames()
	EffectScheduler.set_process(true)
	AudioManager.stop_combat_sfx()
	AudioManager.stop_bgm()
	CampProgression.end_transient_session()
	get_tree().quit(0 if failures == 0 else 1)


func _total_items() -> int:
	var total := 0
	for category in _census.keys():
		total += int(_census[category].items_max)
	return total


## Frozen A/B: nothing ticks, only the category's visibility alternates.
func _frozen_ab(frames: int) -> Dictionary:
	var shown_draws: Array[float] = []
	var hidden_draws: Array[float] = []
	var shown_wall: Array[float] = []
	var hidden_wall: Array[float] = []
	for frame in frames:
		var hide_now := _has_target() and frame % 2 == 0
		if hide_now:
			_sweep_hidden()
		else:
			_restore_hidden()
		var started := Time.get_ticks_usec()
		if _graphical: await RenderingServer.frame_post_draw
		await get_tree().process_frame
		var wall := float(Time.get_ticks_usec() - started) / 1000.0
		var draws := float(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
		if hide_now:
			hidden_draws.append(draws)
			hidden_wall.append(wall)
		else:
			shown_draws.append(draws)
			shown_wall.append(wall)
	_restore_hidden()
	var result := {
		"pairs": shown_draws.size(),
		"draws_shown": _stats(shown_draws).mean, "draws_hidden": _stats(hidden_draws).mean,
		"wall_shown_ms": _stats(shown_wall).mean, "wall_hidden_ms": _stats(hidden_wall).mean,
		"wall_saved_ms": _stats(shown_wall).mean - _stats(hidden_wall).mean,
		"draws_saved": _stats(shown_draws).mean - _stats(hidden_draws).mean,
	}
	return result


func _has_target() -> bool:
	return not _hidden_category.is_empty() or not _hidden_script.is_empty()


func _on_node_added(node: Node) -> void:
	if not _phase_hidden or not node is CanvasItem:
		return
	if _should_hide(node):
		_hide(node as CanvasItem)


func _sweep_hidden() -> void:
	_phase_hidden = true
	if _hidden_category.is_empty() and _hidden_script.is_empty():
		return
	for item in _drawing_items():
		if _should_hide(item):
			_hide(item)


## A category filter hides a whole bucket; a script filter hides only items whose
## own or ancestor script is that resource, so one effect can be measured alone.
func _should_hide(node: Node) -> bool:
	if not _hidden_script.is_empty():
		return _has_script_ancestor(node, _hidden_script)
	if _hidden_category.is_empty():
		return false
	return _category_of(node) == _hidden_category


func _has_script_ancestor(node: Node, path: String) -> bool:
	var current: Node = node
	while current != null:
		var script := current.get_script() as Script
		if script != null and script.resource_path == path:
			return true
		current = current.get_parent()
	return false


## Restores exactly the items this probe hid, so a category can be measured on
## alternating frames. Pooled damage labels are only shown again while active.
func _restore_hidden() -> void:
	_phase_hidden = false
	for item in _recorded:
		if is_instance_valid(item) and item.is_inside_tree():
			if item is CombatDamageNumber and not (item as CombatDamageNumber).active:
				continue
			item.visible = true
	_recorded.clear()
	_seen.clear()


func _hide(item: CanvasItem) -> void:
	if not item.visible:
		return
	item.visible = false
	var id := item.get_instance_id()
	if not _seen.has(id):
		_seen[id] = true
		_recorded.append(item)


func _drawing_items() -> Array[CanvasItem]:
	var result: Array[CanvasItem] = []
	_collect_drawing(get_tree().root, result)
	return result


func _collect_drawing(node: Node, result: Array[CanvasItem]) -> void:
	if node is CanvasItem and not (node as CanvasItem).visible:
		return
	if node is CanvasItem and _draws_something(node as CanvasItem):
		result.append(node as CanvasItem)
	for child in node.get_children():
		_collect_drawing(child, result)


## Containers such as Area2D, CollisionShape2D and plain Node2D submit nothing.
func _draws_something(item: CanvasItem) -> bool:
	if item is Sprite2D or item is AnimatedSprite2D or item is Label or item is Line2D \
			or item is Polygon2D or item is MultiMeshInstance2D or item is TextureRect \
			or item is ColorRect or item is NinePatchRect or item is TileMapLayer \
			or item is CPUParticles2D or item is GPUParticles2D:
		return true
	var script: Script = item.get_script()
	return script != null and item.has_method("_draw")


func _capture_census() -> void:
	var count := 0
	var snapshot := {}
	for item in _drawing_items():
		var category := _category_of(item)
		if not snapshot.has(category):
			snapshot[category] = {"items": 0, "classes": {}, "textures": {}, "scripts": {}}
		var bucket: Dictionary = snapshot[category]
		bucket.items = int(bucket.items) + 1
		count += 1
		var classes: Dictionary = bucket.classes
		var class_name_text := item.get_class()
		classes[class_name_text] = int(classes.get(class_name_text, 0)) + 1
		var textures: Dictionary = bucket.textures
		var key := _texture_key(item)
		textures[key] = int(textures.get(key, 0)) + 1
		var scripts: Dictionary = bucket.scripts
		var script := _owning_script(item)
		scripts[script] = int(scripts.get(script, 0)) + 1
	_frame_items.append(count)
	for category in snapshot.keys():
		if not _census.has(category):
			_census[category] = {"items_max": 0, "classes": {}, "textures": {}, "scripts": {}}
		var merged: Dictionary = _census[category]
		var source: Dictionary = snapshot[category]
		merged.items_max = maxi(int(merged.items_max), int(source.items))
		for key in source.classes:
			merged.classes[key] = maxi(int(merged.classes.get(key, 0)), int(source.classes[key]))
		for key in source.scripts:
			merged.scripts[key] = maxi(int(merged.scripts.get(key, 0)), int(source.scripts[key]))
		for key in source.textures:
			merged.textures[key] = maxi(int(merged.textures.get(key, 0)), int(source.textures[key]))


## The nearest ancestor script that owns this drawing item, so the census can
## rank effect scripts rather than only their node classes.
func _owning_script(item: CanvasItem) -> String:
	var current: Node = item
	while current != null:
		var script := current.get_script() as Script
		if script != null and not script.resource_path.is_empty():
			return script.resource_path
		current = current.get_parent()
	return "<none>"


func _texture_key(item: CanvasItem) -> String:
	if item is Sprite2D:
		var texture: Texture2D = (item as Sprite2D).texture
		if texture == null:
			return "<sprite-no-texture>"
		return texture.resource_path if not texture.resource_path.is_empty() else "<sprite-runtime>"
	if item is TextureRect:
		var texture: Texture2D = (item as TextureRect).texture
		if texture == null:
			return "<rect-no-texture>"
		return texture.resource_path if not texture.resource_path.is_empty() else "<rect-runtime>"
	if item is Label:
		return "<label-font>"
	if item is Line2D:
		return "<line2d>"
	if item is Polygon2D:
		return "<polygon2d>"
	if item is MultiMeshInstance2D:
		return "<multimesh>"
	if item is TileMapLayer:
		return "<tilemap>"
	return "<%s>" % item.get_class()


func _category_of(node: Node) -> String:
	var current: Node = node
	while current != null:
		var direct := _direct_category(current)
		if not direct.is_empty():
			return direct
		current = current.get_parent()
	if node is Control or node is CanvasLayer:
		return "ui"
	return "other"


func _direct_category(node: Node) -> String:
	var script := node.get_script() as Script
	if script != null:
		var path := script.resource_path
		if SCRIPT_CATEGORY.has(path):
			return str(SCRIPT_CATEGORY[path])
		if path.begins_with("res://scripts/effects/"):
			return "spell_vfx"
		if path.begins_with("res://scripts/weapons/"):
			return "projectiles"
		if path.begins_with("res://scripts/enemies/"):
			return "enemies"
		if path.begins_with("res://scripts/player/"):
			return "player"
		if path.begins_with("res://scripts/terrain/"):
			return "terrain"
		if path.begins_with("res://scripts/pickups/"):
			return "pickups"
		if path.begins_with("res://scripts/ui/"):
			return "ui"
	if node is CanvasLayer:
		return "ui"
	return ""
