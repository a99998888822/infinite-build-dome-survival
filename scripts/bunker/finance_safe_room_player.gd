extends PlayerController
## Use the battle player's locomotion with framing for the safe room.

var navigation_map: RID
var _route := PackedVector2Array()


func stop_room_movement() -> void:
	_route.clear()
	_clear_move_input()
	walk_audio.set_active(false)


func request_move(point: Vector2) -> void:
	if not navigation_map.is_valid() or NavigationServer2D.map_get_iteration_id(navigation_map) == 0:
		super.request_move(point)
		return
	var foot_offset := _body_shape.global_position - global_position
	var destination := NavigationServer2D.map_get_closest_point(navigation_map, point + foot_offset)
	_route = NavigationServer2D.map_get_path(navigation_map, _body_shape.global_position, destination, true)
	if not _route.is_empty():
		_route.remove_at(0)
	_next_waypoint()


func _next_waypoint() -> void:
	if _route.is_empty():
		has_move_destination = false
		return
	super.request_move(_route[0] - (_body_shape.global_position - global_position))
	_route.remove_at(0)


func _ready() -> void:
	super._ready()
	_body_shape.position = PlayerActionAnimator.GROUND_ANCHOR
	active_controls = true
	_sync_movement_scheme()
	_sync_camera()


func _physics_process(delta: float) -> void:
	_sync_movement_scheme()
	var previous_position := global_position
	if not has_move_destination and not _route.is_empty():
		_next_waypoint()
	_process_movement(delta)
	walk_audio.set_active(global_position.distance_squared_to(previous_position) > 0.001)
	_sync_camera(delta)
	if has_move_destination and get_slide_collision_count() > 0 \
			and previous_position.distance_squared_to(global_position) < 0.01:
		has_move_destination = false


func _sync_camera(_delta: float = 0.0) -> void:
	if camera_2d.is_current():
		camera_2d.global_position = global_position
		camera_2d.offset = Vector2(0, -75)
		camera_2d.force_update_scroll()


func _read_move_input() -> Vector2:
	if not MobileProfile.is_mobile():
		return super._read_move_input()
	if not has_move_destination:
		return Vector2.ZERO
	var to_destination := move_destination - global_position
	if to_destination.length_squared() <= 4.0:
		has_move_destination = false
		return Vector2.ZERO
	return to_destination.normalized()


func _unhandled_input(event: InputEvent) -> void:
	_sync_movement_scheme()
	if event is InputEventKey:
		var code: int = event.physical_keycode if event.physical_keycode != 0 else event.keycode
		if code == KEY_S and not keyboard_movement:
			if event.pressed and not event.echo:
				stop_room_movement()
			get_viewport().set_input_as_handled()
			return
	if keyboard_movement:
		if event is InputEventKey and accept_move_key(event as InputEventKey):
			get_viewport().set_input_as_handled()
		return
	var point: Vector2
	if event is InputEventMouseButton:
		if not MobileProfile.uses_pointer() or not event.pressed \
				or event.button_index != MOUSE_BUTTON_RIGHT:
			return
		point = event.position
	elif event is InputEventScreenTouch and event.pressed:
		point = event.position
	else:
		return
	var ground_point := get_canvas_transform().affine_inverse() * point
	request_move(ground_point - (_body_shape.global_position - global_position))
	get_viewport().set_input_as_handled()


func _sync_movement_scheme() -> void:
	var use_keyboard := MobileProfile.uses_pointer() and CombatSettings.keyboard_movement
	if keyboard_movement != use_keyboard:
		stop_room_movement()
		keyboard_movement = use_keyboard
