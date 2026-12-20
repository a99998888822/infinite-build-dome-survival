extends Node

var output := ""
var requested_output := Vector2i.ZERO
var character_id := "character_void_hunter"
var failed := false
var game: GameRoot
var flow: MainFlowCoordinator


func _ready() -> void:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--capture-dir="):
			output = argument.trim_prefix("--capture-dir=")
		elif argument.begins_with("--character="):
			character_id = argument.trim_prefix("--character=")
		elif argument.begins_with("--test-output="):
			var dimensions := argument.trim_prefix("--test-output=").split("x")
			if dimensions.size() == 2:
				requested_output = Vector2i(int(dimensions[0]), int(dimensions[1]))
	if output.is_empty() or not OS.get_cmdline_user_args().has("--background-capture"):
		get_tree().quit(2)
		return
	_run.call_deferred()


func _capture(label: String) -> void:
	for index in 12:
		await get_tree().process_frame
	if DisplayServer.get_name() == "headless":
		return
	await RenderingServer.frame_post_draw
	var window := get_tree().root
	if window.get_texture().get_image().save_png(output.path_join(label + ".png")) != OK:
		push_error("Could not save capture " + label)
		failed = true


func _check_scale(item: CanvasItem, presentation: Vector2, expected: float) -> void:
	var screen_scale := get_viewport().get_stretch_transform().get_scale()
	var actual := item.get_global_transform_with_canvas().get_scale() * presentation * screen_scale
	print("ART_SCALE %s actual=%s expected=%s" % [item.name, actual, expected])
	if not actual.is_equal_approx(Vector2.ONE * expected):
		push_error("Unexpected output scale for " + str(item.name))
		failed = true


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(output)
	CampProgression.begin_transient_session()
	CombatSettings.combat_guide_seen = true
	seed(540)
	game = preload("res://scenes/core/game_root.tscn").instantiate()
	get_tree().root.add_child(game)
	get_tree().current_scene = game
	flow = game.get_main_flow_coordinator()
	var menu := game.get_node("UiRoot/MainMenuUIController") as MainMenuUIController
	var window := get_tree().root
	if DisplayServer.get_name() == "headless" and requested_output != Vector2i.ZERO:
		window.size = requested_output
		await get_tree().process_frame
	var output_size := (window.get_visible_rect().size * window.get_stretch_transform().get_scale()).round()
	if requested_output != Vector2i.ZERO and Vector2i(output_size) != requested_output:
		push_error("Output did not reach requested test size")
		failed = true
	var background_multiple := ceilf(maxf(output_size.x / 960.0, output_size.y / 540.0))
	await _capture("01-menu")
	var menu_art := menu.start_page_background
	_check_scale(menu_art, menu_art.size / menu_art.texture.get_size(), background_multiple)
	menu._on_settings_pressed()
	await _capture("01b-settings")
	menu._close_settings()
	menu._on_talents_pressed()
	await _capture("02-talents")
	flow.enter_start_page()
	menu._on_start_battle_pressed()
	menu._on_character_selected(character_id)
	await _capture("03-character")
	var selection := menu.find_child("CharacterSprite", true, false) as TextureRect
	var selection_background := selection.get_parent().get_node("Background") as TextureRect
	_check_scale(selection_background, selection_background.size / selection_background.texture.get_size(), background_multiple)
	_check_scale(selection, selection.size / selection.texture.get_size(), 6.0 if output_size.x >= 2560.0 else 4.0)
	menu._on_character_confirm_pressed()
	await _capture("loading")
	for index in 600:
		if not menu.dungeon_loading.active:
			break
		await get_tree().process_frame
	if flow.get_bound_player() == null or menu.dungeon_loading.active:
		push_error("Battle could not be started")
		get_tree().quit(1)
		return
	var director := game.get_node("SceneDirector") as GameSceneDirector
	var battle := director.battle_root as BattleRoot
	var world := battle.player.get_viewport()
	if Vector2(world.size) != output_size or world.get_visible_rect().size != output_size:
		push_error("World must render at the output size")
		failed = true
	var backdrop := world.get_node("WorldViewportRoot/CombatRenderWorld/Backdrop") as CavernSunlightBackdrop
	var visuals: Dictionary = DataRegistry.get_record("characters", character_id).combat_visuals
	var animator := battle.player.action_animator
	animator.tick(0.0, true)
	if battle.player.sprite.texture.resource_path != visuals.walk or battle.player.sprite.hframes != 4:
		push_error("Expected the selected character's four-frame run sheet")
		failed = true
	animator.reset()
	if battle.player.sprite.texture.resource_path != visuals.idle or battle.player.sprite.texture.get_size() != Vector2(192, 48):
		push_error("Expected the selected character's four-frame 48px idle sheet")
		failed = true
	backdrop.population_seed = 540
	backdrop.roll_environment(540)
	backdrop._obstacle_rng.seed = 540
	backdrop.reroll_obstacles()
	battle.wave_manager.set_process(false)
	battle.wave_manager.clear_enemies()
	battle.player.set_physics_process(false)
	var aim := battle.active_controller
	var target := battle.player.global_position + Vector2(300, -80)
	var surface := world.get_parent() as SubViewportContainer
	_check_scale(surface, Vector2.ONE, 1.0)
	_check_scale(battle.player.sprite, surface.get_global_transform_with_canvas().get_scale(), 2.0)
	var ground_pixel := float(backdrop.ground_material.get_shader_parameter("art_px"))
	print("GROUND_PIXEL actual=%s" % ground_pixel)
	if not is_equal_approx(ground_pixel, 4.0 if output_size.y == 1440.0 else 3.0):
		push_error("Unexpected grass and soil pixel size")
		failed = true
	aim._pointer_position = surface.get_global_transform_with_canvas() * world.get_canvas_transform() * target
	aim._has_pointer_position = true
	if not aim.pointer_world().is_equal_approx(target):
		push_error("Pointer did not round-trip through the world viewport")
		failed = true
	aim._has_pointer_position = false
	print("CANVAS root=%s output=%s world=%s world_scale=%s" % [
		window.get_visible_rect(), output_size, world.size, surface.scale * window.get_stretch_transform().get_scale()])
	var enemy := battle.wave_manager.spawn_enemy("enemy_mutated_grub", battle.player.global_position + Vector2(125, -28))
	if not is_instance_valid(enemy) or enemy.get_viewport() != world:
		push_error("Review enemy must render in the battle viewport")
		failed = true
	else:
		enemy.process_mode = Node.PROCESS_MODE_DISABLED
	await _capture("04-battle")
	battle.wave_manager.clear_enemies()
	flow.request_esc_overlay()
	await _capture("05-pause")
	flow.close_esc_overlay()
	flow.finish_current_wave()
	await _capture("06-finance")
	var finance := game.get_node("UiRoot/FinanceUIController") as FinanceUIController
	var room_player := finance._room.get_node("PlayerRoot") as PlayerController
	if room_player.sprite.texture.resource_path != visuals.idle:
		push_error("Bunker must use the selected character's idle sheet")
		failed = true
	_check_scale(room_player.sprite, Vector2.ONE, 2.0)
	finance._open_station("bank")
	await _capture("06b-shop")
	finance._close_station()
	finance._open_station("enchant")
	await _capture("06c-workbench")
	finance._close_station()
	flow.close_finance_popup()
	await _capture("07-preparation")
	get_tree().quit(int(failed))
