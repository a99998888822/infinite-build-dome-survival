extends Node2D
## 木箭载体的像素视觉与短拖尾；元素箭使用同一图集重新着色。
const ARROW := preload("res://assets/effects/approved_weapons/arrow.png")
const PALETTES = preload("res://scripts/effects/weapon_element_palettes.gd")
const TRAIL_SPACING := 12.0
const FRAME_COUNT := 3
const FRAME_SIZE := Vector2(92, 20)
const FRAME_ORIGIN := Vector2(-72, -10)
var elapsed := 0.0
var frame := -1
var element := ""
var _atlas: Texture2D
var _trail_colors: Array = []
var _trail := PackedVector2Array()


func set_element(next_element: String) -> void:
	element = next_element
	_atlas = null
	_trail_colors = []
	_trail.clear()
	if PALETTES.COLORS.has(element):
		_atlas = PALETTES.arrow_texture(element)
		_trail_colors = PALETTES.COLORS[element]


func sample_trail(from: Vector2, to: Vector2) -> void:
	if _trail_colors.is_empty() or from.is_equal_approx(to):
		return
	var tail := Vector2.from_angle(rotation) * 43.0 * scale.x
	var start := (from - tail).snapped(Vector2(2, 2))
	var finish := (to - tail).snapped(Vector2(2, 2))
	var anchor := start if _trail.is_empty() else _trail[-1]
	var gap := anchor.distance_to(finish)
	if gap >= TRAIL_SPACING:
		var count := mini(3, floori(gap / TRAIL_SPACING))
		for index in range(count, 0, -1):
			_trail.append(finish.move_toward(anchor, (index - 1) * TRAIL_SPACING).snapped(Vector2(2, 2)))
		if _trail.size() > 3:
			_trail = _trail.slice(_trail.size() - 3)
	queue_redraw()


func advance(delta: float) -> void:
	elapsed += delta
	var next := 0 if elapsed < 0.02 else 1 if elapsed < 0.06 else 2
	if next != frame:
		frame = next
		queue_redraw()


func _draw() -> void:
	for index in _trail.size():
		var size_px := float((index + 1) * 2) / 2.0
		draw_rect(Rect2(to_local(_trail[index]) - Vector2.ONE * size_px * 0.5,
			Vector2.ONE * size_px), _trail_colors[mini(index, 2)])
	var texture: Texture2D = _atlas if _atlas != null else ARROW
	var frame_index := clampi(maxi(frame, 0), 0, FRAME_COUNT - 1)
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	draw_texture_rect_region(texture, Rect2(FRAME_ORIGIN, FRAME_SIZE),
		Rect2(Vector2(frame_index * FRAME_SIZE.x, 0.0), FRAME_SIZE))
