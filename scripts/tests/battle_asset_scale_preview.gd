extends Node

func _ready() -> void:
	run.call_deferred()

func frames(count: int) -> void:
	for i in count:
		await get_tree().process_frame

func run() -> void:
	WindowSettings._startup_applied = true
	CampProgression.begin_transient_session()
	CombatSettings.combat_guide_seen = true
	seed(1016)
	var game := load("res://scenes/core/game_root.tscn").instantiate() as GameRoot
	get_tree().root.add_child(game)
	get_tree().current_scene = game
	await frames(12)
	var window := get_tree().root
	window.mode = Window.MODE_WINDOWED
	window.size = Vector2i(1920, 1080)
	window.content_scale_size = Vector2i(1920, 1080)
	var flow := game.get_main_flow_coordinator()
	flow.enter_battle_selection("character_void_hunter", [])
	await frames(4)
	flow.confirm_character_selection()
	await frames(12)
	var battle: BattleRoot = (game.get_node("SceneDirector") as GameSceneDirector).battle_root
	battle.set_process(false)
	var manager = battle.wave_manager
	manager.set_process(false)
	manager.clear_enemies()
	var player: PlayerController = battle.player
	player.set_physics_process(false)
	for runtime in get_tree().get_nodes_in_group("weapon_runtime_effects"):
		runtime.queue_free()
	await frames(4)
	var units: Array[EnemyController] = []
	for row in [["enemy_mutated_grub", Vector2(-360, 100)], ["enemy_echo_bat", Vector2(-200, 185)], ["enemy_elite_rusher", Vector2(0, 215)], ["enemy_underworld_wolf", Vector2(360, 170)]]:
		var unit: EnemyController = manager.spawn_enemy(row[0], player.global_position + row[1])
		units.append(unit)
		unit.set_physics_process(false)
		unit.sprite.show()
		if unit is EliteRusher: unit.skill_state = "chase"
		if unit is UnderworldWolf: unit.state = "chase"
	await frames(18)
	get_tree().paused = true
	apply_preview_size(player.sprite, 72)
	for unit in units:
		apply_preview_size(unit.sprite, 128 if unit is EliteRusher or unit is UnderworldWolf else 64)
	print("ASSET_SCALE_PREVIEW_READY")
	if DisplayServer.get_name() == "headless":
		get_tree().quit()
		return
	if OS.get_cmdline_user_args().has("--background-capture"):
		await RenderingServer.frame_post_draw
		var image := window.get_texture().get_image()
		var path := "res://artifacts/previews/player_battle_1080/05_battle_72_64_128_x2.png"
		var result := image.save_png(path)
		print("CAPTURE ", image.get_size(), " save=", result)
		get_tree().quit(0 if result == OK and image.get_size() == Vector2i(1920, 1080) else 1)


func apply_preview_size(sprite: Sprite2D, target_size: int) -> void:
	const DISPLAY_SCALE := 2.0
	var texture := sprite.texture
	var texture_region := Rect2i(Vector2i.ZERO, Vector2i(texture.get_size()))
	if texture is AtlasTexture:
		texture_region = Rect2i(texture.region)
		texture = texture.atlas
	var sheet := texture.get_image()
	if sheet.is_compressed():
		sheet.decompress()
	var frame_size := Vector2i(texture_region.size / Vector2i(sprite.hframes, sprite.vframes))
	var source := sheet.get_region(Rect2i(texture_region.position + sprite.frame_coords * frame_size, frame_size))
	var old_bottom := source.get_used_rect().end.y - frame_size.y * 0.5
	var foot_y := sprite.position.y + old_bottom * sprite.scale.y
	if source.get_size() != Vector2i(target_size, target_size):
		source.resize(target_size, target_size, Image.INTERPOLATE_NEAREST)
	sprite.frame = 0
	sprite.hframes = 1
	sprite.vframes = 1
	sprite.texture = ImageTexture.create_from_image(source)
	sprite.material = null
	sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	sprite.scale = Vector2.ONE * DISPLAY_SCALE
	sprite.position.y = roundf(foot_y - source.get_used_rect().end.y * DISPLAY_SCALE + target_size * 0.5 * DISPLAY_SCALE)
	print("PREVIEW_SPRITE ", sprite.get_parent().name, " ", source.get_size(), " scale=", DISPLAY_SCALE, " canvas=", sprite.get_global_transform_with_canvas().get_scale())
