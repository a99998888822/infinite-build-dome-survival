extends Node2D
class_name BunkerSafeRoom
## Bunker interior shell: a 720x405 pixel plate shown at 2x (1440x810) on a pure
## black 1920x1080 field, with the battle player walking inside it.
##
## The plate carries its own alpha: everything outside the cave's rock frame is
## transparent, so the cave floats in the black backdrop instead of filling the screen.
## The camera is the player's own battle camera, so the framing, the sprite scale and
## the input path are exactly the ones the combat scene uses; the plate simply slides
## underneath. The walk area is clamped to the plate's floor so he cannot step out
## into the black.

const PLATE_SCALE := 2.0
## The player sheet is authored at 72px; the room shows it at the same 2x as the plate,
## so his frame is 144px on screen. The battle keeps its own 1.5x.
const PLAYER_DISPLAY_SCALE := 2.0

## Floor rectangle in world units. The 720x405 plate is centred on the origin, so its
## world extent is x -360..360, y -202.5..202.5 and these numbers sit inside the rock
## frame: the open flagstone band, from just below the back wall down to the dark
## foreground rim.
@export var walk_bounds: Rect2 = Rect2(-240.0, 82.0, 480.0, 78.0)
@export var player_start: Vector2 = Vector2(0.0, 120.0)
## Keep false so the battle framing (hero 7% below the centre line) is preserved; the
## review harness flips it to true when it needs the player pinned to the exact centre.
@export var center_player: bool = false

@onready var player: PlayerController = get_node_or_null("PlayerRoot") as PlayerController
@onready var plate: Sprite2D = get_node_or_null("RoomLayer/RoomPlate") as Sprite2D


func _ready() -> void:
	if plate != null:
		plate.scale = Vector2.ONE * PLATE_SCALE
	if player == null:
		return
	# 72px sheet at 2x = a 144px frame, matching the plate's 2x. Set on the animator so
	# its ground-anchor maths and any later reconfigure keep the same scale.
	player.action_animator.apply_display_scale(PLAYER_DISPLAY_SCALE)
	player.position = player_start
	player.active_controls = true
	player.keyboard_movement = MobileProfile.uses_pointer() and CombatSettings.keyboard_movement


func _process(_delta: float) -> void:
	if player == null:
		return
	var point := player.global_position
	var clamped := Vector2(
		clampf(point.x, walk_bounds.position.x, walk_bounds.end.x),
		clampf(point.y, walk_bounds.position.y, walk_bounds.end.y)
	)
	if not clamped.is_equal_approx(point):
		player.global_position = clamped
		player.has_move_destination = false
	if center_player and player.camera_2d != null and player.camera_2d.is_current():
		# The controller rewrites the framing offset every physics tick, so this has to
		# be re-applied after it, on the render frame.
		player.camera_2d.offset.y = 0.0


func _unhandled_input(event: InputEvent) -> void:
	if player == null:
		return
	if player.keyboard_movement:
		if event is InputEventKey and player.accept_move_key(event as InputEventKey):
			get_viewport().set_input_as_handled()
		return
	if event is InputEventMouseButton:
		var mouse := event as InputEventMouseButton
		if mouse.pressed and mouse.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]:
			player.request_move(get_global_mouse_position())
			get_viewport().set_input_as_handled()
	elif event is InputEventScreenTouch:
		var touch := event as InputEventScreenTouch
		if touch.pressed:
			player.request_move(get_canvas_transform().affine_inverse() * touch.position)
			get_viewport().set_input_as_handled()
