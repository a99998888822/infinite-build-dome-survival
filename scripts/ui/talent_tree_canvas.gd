extends Control
class_name TalentTreeCanvas
const PALETTE = preload("res://scripts/ui/hud_palette.gd")
var edges: Array[Dictionary] = []

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST

func _draw() -> void:
	var shadows := PackedVector2Array()
	var idle := PackedVector2Array()
	var lit := PackedVector2Array()
	for edge in edges:
		var from: Vector2 = edge.from
		var to: Vector2 = edge.to
		shadows.append(from)
		shadows.append(to)
		if edge.lit:
			lit.append(from)
			lit.append(to)
		else:
			idle.append(from)
			idle.append(to)
	if not shadows.is_empty(): draw_multiline(shadows, PALETTE.SHADOW, 4.0, true)
	if not idle.is_empty(): draw_multiline(idle, PALETTE.LINE_IDLE, 2.0, true)
	if not lit.is_empty(): draw_multiline(lit, PALETTE.LINE_ACTIVE, 2.0, true)
