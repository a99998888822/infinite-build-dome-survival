extends Node2D
## One canvas item that draws every active damage number under its parent.
##
## Labels keep ownership of pooling, themes and the animation clock; when the
## "damage_numbers_batched" runtime flag is on they empty their own text and this
## layer draws it. Canvas commands only merge while the transform and the pass
## stay identical, so steady numbers are drawn without any transform, outlines in
## one sweep and fills in another, and the short pop window is split into scale
## buckets instead of one transform per number.
##
## Draw parameters are copied onto the number when it is acquired, so a frame
## does no theme lookups: 160 numbers used to cost 160 x ~8 theme queries.

const META := &"_damage_number_layer"
const CACHE_LIMIT := 512
const Z := 100
const SCALE_STEP := 0.05

var _lines: Dictionary = {}
var _offsets: Dictionary = {}


static func for_parent(parent: Node) -> Node:
	var layer: Node = parent.get_meta(META) if parent.has_meta(META) else null
	if is_instance_valid(layer):
		return layer
	layer = new()
	layer.name = "DamageNumberLayer"
	layer.z_index = Z
	parent.add_child(layer)
	parent.set_meta(META, layer)
	return layer


func _process(_delta: float) -> void:
	if _any_active():
		queue_redraw()


func _any_active() -> bool:
	var parent := get_parent()
	if parent == null:
		return false
	for child in parent.get_children():
		if child is CombatDamageNumber:
			var number := child as CombatDamageNumber
			if number.active and number.visible and not number.display_text.is_empty():
				return true
	return false


func _draw() -> void:
	var parent := get_parent()
	if parent == null:
		return
	var steady: Array[CombatDamageNumber] = []
	var buckets := {}
	for child in parent.get_children():
		if not (child is CombatDamageNumber):
			continue
		var number := child as CombatDamageNumber
		if not number.active or not number.visible or number.display_text.is_empty():
			continue
		var bucket := _bucket_of(number.scale.x)
		if bucket == 0:
			steady.append(number)
		else:
			if not buckets.has(bucket):
				buckets[bucket] = []
			(buckets[bucket] as Array).append(number)
	for outline_pass in [true, false]:
		for number in steady:
			_draw_flat(number, outline_pass)
		for bucket in buckets:
			var scale := float(bucket) * SCALE_STEP
			for number in buckets[bucket]:
				_draw_scaled(number, scale, outline_pass)


func _bucket_of(scale: float) -> int:
	# 1.0 (and anything close) is the steady state; the rest is quantised so a
	# whole bucket shares one canvas transform.
	if is_equal_approx(scale, 1.0):
		return 0
	return clampi(roundi(scale / SCALE_STEP), 1, roundi(1.0 / SCALE_STEP))


func _draw_flat(number: CombatDamageNumber, outline_pass: bool) -> void:
	var line := _line_for(number)
	if line == null:
		return
	var at := _centre(number) + _offset_for(number, line)
	var alpha := number.modulate.a
	if outline_pass:
		if number.outline_size > 0:
			line.draw_outline(get_canvas_item(), at, number.outline_size, _outline(number, alpha))
		return
	line.draw(get_canvas_item(), at, _fill(number, alpha))


func _draw_scaled(number: CombatDamageNumber, scale: float, outline_pass: bool) -> void:
	var line := _line_for(number)
	if line == null:
		return
	var alpha := number.modulate.a
	var at := _offset_for(number, line) * scale
	if outline_pass:
		if number.outline_size > 0:
			draw_set_transform(_centre(number), 0.0, Vector2(scale, scale))
			line.draw_outline(get_canvas_item(), at, number.outline_size, _outline(number, alpha))
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		return
	draw_set_transform(_centre(number), 0.0, Vector2(scale, scale))
	line.draw(get_canvas_item(), at, _fill(number, alpha))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _fill(number: CombatDamageNumber, alpha: float) -> Color:
	var color := number.color
	color.a *= alpha
	return color


func _outline(number: CombatDamageNumber, alpha: float) -> Color:
	var color := number.outline_color
	color.a *= alpha
	return color


## The label's rect centre is also its pivot, so the rise/scale curves keep the
## same anchor they had while the label was drawing itself. The rect comes from
## the shared constant: emptying the label text collapses its own size.
func _centre(number: CombatDamageNumber) -> Vector2:
	return number.position + EnemyController.DAMAGE_NUMBER_SIZE * 0.5


## Offset from the rect centre: Label centres the text width and the font line
## (ascent + descent), not the tight glyph box TextLine reports.
func _offset_for(number: CombatDamageNumber, line: TextLine) -> Vector2:
	var key := "%d|%s" % [number.font_size, number.display_text]
	var cached: Variant = _offsets.get(key)
	if cached is Vector2:
		return cached
	var ascent := number.font.get_ascent(number.font_size)
	var descent := number.font.get_descent(number.font_size)
	var offset := Vector2(-line.get_size().x * 0.5, -(ascent + descent) * 0.5).round()
	_offsets[key] = offset
	return offset


func _line_for(number: CombatDamageNumber) -> TextLine:
	var key := "%d|%s" % [number.font_size, number.display_text]
	var cached: Variant = _lines.get(key)
	if cached is TextLine:
		return cached
	if number.font == null:
		return null
	var line := TextLine.new()
	line.add_string(number.display_text, number.font, number.font_size)
	if _lines.size() >= CACHE_LIMIT:
		_lines.clear()
		_offsets.clear()
	_lines[key] = line
	return line
