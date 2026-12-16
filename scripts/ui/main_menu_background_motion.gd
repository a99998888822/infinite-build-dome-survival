extends Node2D
## Plays the baked menu layers in the background texture's pixel coordinates.

const Frames = preload("res://assets/ui/main_menu/main_menu_motion_frames.gd")
const ATLAS: Texture2D = preload("res://assets/ui/main_menu/main_menu_motion_atlas.png")
const SOURCE_SIZE := Vector2(960, 540)
const FPS := 12.0
const LOOP_FRAMES := 864
const RUNE_COUNT := 5
const CANDLE_COUNT := 3

@onready var _background: TextureRect = get_parent()
var _elapsed := 0.0
var _frame := 0


func _ready() -> void:
	_background.resized.connect(queue_redraw)
	visibility_changed.connect(_update_processing)
	_update_processing()


func _update_processing() -> void:
	set_process(is_visible_in_tree())


func _process(delta: float) -> void:
	_elapsed = fposmod(_elapsed + delta, LOOP_FRAMES / FPS)
	var next_frame := int(_elapsed * FPS) % LOOP_FRAMES
	if next_frame != _frame:
		_frame = next_frame
		queue_redraw()


func _draw() -> void:
	if not is_instance_valid(_background):
		return
	draw_set_transform(Vector2.ZERO, 0.0, _background.size / SOURCE_SIZE)
	var rune_start := (_frame % (Frames.RUNE_OFFSETS.size() / RUNE_COUNT)) * RUNE_COUNT
	for index in range(RUNE_COUNT):
		_draw_region(Frames.RUNE_LIGHTS[rune_start + index])
	for index in range(RUNE_COUNT):
		_draw_region(Frames.STONES[index], Frames.RUNE_OFFSETS[rune_start + index])
	var scene_frame := _frame % Frames.EYES.size()
	for index in range(CANDLE_COUNT):
		_draw_region(Frames.CANDLES[scene_frame * CANDLE_COUNT + index])
	_draw_region(Frames.EYES[scene_frame])


func _draw_region(index: int, offset_y: int = 0) -> void:
	if index < 0:
		return
	var region: Rect2i = Frames.REGIONS[index]
	var origin: Vector2i = Frames.ORIGINS[index]
	draw_texture_rect_region(ATLAS, Rect2(origin + Vector2i(0, offset_y), region.size), Rect2(region))
