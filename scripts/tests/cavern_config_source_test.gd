extends Node
## Alternate inputs must survive every production backdrop setup layer.

class FixtureBackdrop extends CavernSunlightBackdrop:
	func _ready() -> void:
		set_process(false)

func _ready() -> void:
	_run.call_deferred()

func _run() -> void:
	var config: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data_config/cavern_meadow_battlefield.json"))
	config.props[0].texture = CavernSunlightBackdrop.ROCK_FACE_MASK.resource_path
	var path := "user://cavern_config_source_test_%d.json" % Time.get_ticks_usec()
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(JSON.stringify(config))
	file.close()
	var player := preload("res://scenes/player/player_root.tscn").instantiate() as PlayerController
	player.auto_initialize_on_ready = false
	add_child(player)
	player.initialize_from_character("character_void_hunter")
	player.set_physics_process(false)
	var horizon := CavernPitHorizon.new()
	add_child(horizon)
	var backdrop := FixtureBackdrop.new()
	backdrop.scenery_config_path = path
	backdrop.player = player
	backdrop.horizon = horizon
	add_child(backdrop)
	backdrop._setup()
	backdrop.set_process(false)
	var shader_ok := backdrop.ground_material.shader != null \
		and backdrop.ground_material.shader.resource_path == "res://shaders/terrain/meadow_ground.gdshader"
	var prop_ok := backdrop.prop_textures[0] == CavernSunlightBackdrop.ROCK_FACE_MASK
	print("PASS " if shader_ok else "FAIL ", "ground material runs the production procedural shader")
	print("PASS " if prop_ok else "FAIL ", "alternate prop texture survives backdrop setup")
	backdrop.detach_player()
	backdrop.free()
	horizon.free()
	player.free()
	DirAccess.remove_absolute(path)
	var failures := int(not shader_ok) + int(not prop_ok)
	print("CAVERN_CONFIG_SOURCE_TEST checks=2 failures=", failures)
	get_tree().quit(1 if failures else 0)
