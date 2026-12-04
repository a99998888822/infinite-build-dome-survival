extends "res://scripts/tests/pixel_combat_effect_test.gd"
## Before/after review of the grid-based AoE target query.
##
## Spawns the three rebuilt area spells at fixed offsets over a fixed enemy grid,
## drives every effect clock by hand (so the frame is a pure function of elapsed
## time, not of frame pacing), saves one PNG and prints a damage/status
## fingerprint. An equivalent query must reproduce the fingerprint exactly.
##
##   godot --path . --log-file out.log --scene res://scenes/tests/aoe_query_review.tscn -- \
##     --capture=res://artifacts/performance/aoe_query.png

const WATER = preload("res://scripts/effects/water_wave_effect.gd")
const ICE = preload("res://scripts/effects/ice_field_effect.gd")
const EXPLOSION = preload("res://scripts/effects/explosion_effect.gd")
const STEP := 0.04
const STEPS := 30

var capture_path := ""
var _effects: Array[Node] = []


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--capture="):
			capture_path = arg.trim_prefix("--capture=")
	super._ready()


func _run() -> void:
	var positions: Array = []
	for row in 5:
		for column in 5:
			positions.append(Vector2(float(column) * 48.0 - 96.0, float(row) * 40.0 - 80.0))
	await setup(positions, {
		"radius": 130.0, "blast_radius": 130.0, "damage": 50.0, "damage_multiplier": 1.0,
		"wet_duration": 5.0, "slow_duration": 3.0, "slow_multiplier": 0.6, "freeze_duration": 1.0,
	})
	if capture_path.is_empty():
		push_error("pass --capture=<res://path.png>")
		get_tree().quit(2)
		return
	GameGlobal.set_runtime_flag("battle_runtime_paused", false)
	# Centre the fixed enemy grid, otherwise the whole scene sits in a screen corner.
	var camera := Camera2D.new()
	camera.position = Vector2.ZERO
	host.add_child(camera)
	camera.make_current()
	_spawn(WATER, "water", Vector2(-104, -8))
	_spawn(ICE, "ice", Vector2(104, -8))
	_spawn(EXPLOSION, "explosion", Vector2(0, 104))
	await frames()
	# Manual clock: the same elapsed time for both revisions, independent of fps.
	for effect in _effects:
		if is_instance_valid(effect):
			effect.set_process(false)
	for step in STEPS:
		for effect in _effects:
			if is_instance_valid(effect) and not effect.is_queued_for_deletion():
				effect.call("_process", STEP)
	await frames()
	var image := get_tree().root.get_texture().get_image()
	var saved := image.save_png(capture_path)
	var damaged := 0
	var fingerprint: Array[String] = []
	for index in enemies.size():
		var enemy := enemies[index]
		var lost := 10000 - enemy.current_hp
		if lost > 0:
			damaged += 1
		fingerprint.append("%d:%d:%d%d%d%d" % [
			index, lost,
			int(enemy.has_status("wet")), int(enemy.has_status("frozen")),
			int(enemy.has_status("slowed")), int(enemy.has_status("burning")),
		])
	print("AOE_QUERY_REVIEW ", JSON.stringify({
		"enemies": enemies.size(), "damaged": damaged,
		"capture": capture_path, "saved": saved == OK,
		"fingerprint": fingerprint,
	}))
	await frames()
	get_tree().quit(0 if saved == OK else 1)


func _spawn(script: Script, effect_id: String, at: Vector2) -> void:
	weapon._attached_item_instances[0]["effect_ids"] = [effect_id]
	if script == EXPLOSION:
		# The fixture weapon has no explosion socket, so pin the blast explicitly.
		EXPLOSION.spawn(host, at, weapon, event, "", 1.0, 130.0)
		for child in host.get_children():
			if child.get_script() == script and not _effects.has(child):
				_effects.append(child)
				return
	var before := host.get_child_count()
	script.spawn(host, at, weapon, event)
	for child in host.get_children():
		if child.get_script() == script and not _effects.has(child):
			_effects.append(child)
			(child as Node2D).global_position = at
			return
	push_error("effect did not spawn: %s (%d -> %d children)" % [effect_id, before, host.get_child_count()])
