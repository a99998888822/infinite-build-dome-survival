extends Node
## Captures the bunker shell: the plate at 2x on black, and the player walking with
## the camera keeping him centred. Writes PNGs plus a small JSON of the measurements.

var output := ""
var report: Dictionary = {}
var _guard := 0.0


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--capture-dir="):
			output = arg.trim_prefix("--capture-dir=")
	_run.call_deferred()


func _process(delta: float) -> void:
	# Never leave a private-desktop capture spinning if a step fails.
	_guard += delta
	if _guard > 40.0:
		get_tree().quit()


func frames(count: int = 4) -> void:
	for i in count:
		await get_tree().process_frame


func capture(label: String) -> void:
	await frames(3)
	await RenderingServer.frame_post_draw
	get_tree().root.get_texture().get_image().save_png(output.path_join(label + ".png"))


func _run() -> void:
	if DisplayServer.get_name() == "headless":
		get_tree().quit()
		return
	DirAccess.make_dir_recursive_absolute(output)
	get_tree().root.unfocusable = true
	get_tree().root.size = Vector2i(1920, 1080)

	var room := load("res://scenes/bunker/safe_room_root.tscn").instantiate() as BunkerSafeRoom
	add_child(room)
	await frames(12)

	var player := room.get_node("PlayerRoot") as PlayerController
	var plate := room.get_node("RoomLayer/RoomPlate") as Sprite2D
	player.keyboard_movement = false

	report.plate = {
		"texture": plate.texture.resource_path,
		"source_size": [plate.texture.get_width(), plate.texture.get_height()],
		"scale": [plate.scale.x, plate.scale.y],
		"screen_size": [plate.texture.get_width() * plate.scale.x, plate.texture.get_height() * plate.scale.y],
		"camera_zoom": [player.camera_2d.zoom.x, player.camera_2d.zoom.y],
		"filter": plate.texture_filter,
	}
	report.walk_bounds = _rect(room.walk_bounds)
	await capture("01_idle_1920")

	var idle_screen := player.sprite.get_global_transform_with_canvas().origin
	var idle_world := player.global_position

	player.request_move(Vector2(-230.0, 110.0))
	await get_tree().create_timer(1.1).timeout
	var moved_screen := player.sprite.get_global_transform_with_canvas().origin
	var moved_world := player.global_position
	await capture("02_walk_left_1920")

	player.request_move(Vector2(230.0, 95.0))
	await get_tree().create_timer(1.4).timeout
	var right_screen := player.sprite.get_global_transform_with_canvas().origin
	await capture("03_walk_right_1920")

	# A/B on the display scale: the room shows the 72px sheet at 2x (144px). Shoot the
	# battle's 1.5x (108px) for comparison, then put the room's scale back.
	player.global_position = room.player_start
	await frames(4)
	player.sprite.scale = Vector2.ONE * 1.5
	await capture("04_player_1_5x_108")
	player.action_animator.apply_display_scale(BunkerSafeRoom.PLAYER_DISPLAY_SCALE)
	await frames(4)

	report.player = {
		"idle_screen": [idle_screen.x, idle_screen.y],
		"moved_screen": [moved_screen.x, moved_screen.y],
		"right_screen": [right_screen.x, right_screen.y],
		"idle_world": [idle_world.x, idle_world.y],
		"moved_world": [moved_world.x, moved_world.y],
		"screen_drift": [moved_screen.x - idle_screen.x, moved_screen.y - idle_screen.y],
		"sprite_scale": [player.sprite.scale.x, player.sprite.scale.y],
		"animator_display_scale": player.action_animator.display_scale,
		"texture": player.sprite.texture.resource_path,
		"camera_offset": [player.camera_2d.offset.x, player.camera_2d.offset.y],
		"viewport": [get_viewport().get_visible_rect().size.x, get_viewport().get_visible_rect().size.y],
	}
	var file := FileAccess.open(output.path_join("report.json"), FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify(report, " "))
		file.close()
	await frames(3)
	get_tree().quit()


func _rect(rect: Rect2) -> Array:
	return [rect.position.x, rect.position.y, rect.size.x, rect.size.y]
