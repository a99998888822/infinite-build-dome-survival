extends Node2D
## Specimen sheet for the production element-reaction text.
##
## It spawns texts through element_reaction_text.spawn and then freezes age, so
## the layout is deterministic and a before/after capture differs only in the
## draw passes. `_paint()` is called once to place the frozen specimens.
##
## Usage: --scene res://scenes/tests/reaction_text_theme_review.tscn --
##        --capture=res://artifacts/reviews/reaction_text.png

const KINDS := ["thunder_fire", "conduct"]
const REACTION_TEXT = preload("res://scripts/effects/element_reaction_text.gd")
const GROUNDS := [
	{"color": Color("16201b"), "caption": "夜色草地 #16201b", "top": 0.0},
	{"color": Color("b9c39a"), "caption": "日照地面 #b9c39a", "top": 360.0},
	{"color": Color("4a5a3f"), "caption": "林间苔地 #4a5a3f", "top": 720.0},
]
const AGES := [0.05, 0.20, 0.40, 0.55, 0.70]

var _capture := ""


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--capture="):
			_capture = arg.trim_prefix("--capture=")
	_run.call_deferred()


func _run() -> void:
	if DisplayServer.get_name() != "headless":
		get_tree().root.size = Vector2i(1920, 1080)
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	_build()
	for i in 4:
		await get_tree().process_frame
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
	if not _capture.is_empty():
		DirAccess.make_dir_recursive_absolute(_capture.get_base_dir())
		get_viewport().get_texture().get_image().save_png(_capture)
	print("REACTION_TEXT_SPECIMEN capture=", _capture)
	get_tree().quit(0)


func _build() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 1
	add_child(layer)
	for ground in GROUNDS:
		var panel := ColorRect.new()
		panel.color = ground.color
		panel.position = Vector2(0, ground.top)
		panel.size = Vector2(1920, 360)
		panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
		layer.add_child(panel)
		_caption(layer, ground.caption, Vector2(24, ground.top + 14), Color(1, 1, 1, 0.45))
		for kind_index in KINDS.size():
			for age_index in AGES.size():
				var at := Vector2(220 + age_index * 330, ground.top + 120 + kind_index * 130)
				_place(layer, KINDS[kind_index], AGES[age_index], at)
	_caption(layer, "两行分别是 雷火 / 导电；每一列对应动画时间 0.05/0.20/0.40/0.55/0.70 s",
		Vector2(24, 1076 - 60), Color(1, 1, 1, 0.7))


func _place(parent: Node, kind: String, age: float, at: Vector2) -> void:
	var text: Node2D = REACTION_TEXT.spawn(parent, kind, at)
	if text == null:
		return
	text.set_physics_process(false)
	text.age = age
	text.remove_from_group(text.GROUP)
	text._paint()


func _caption(parent: Node, text: String, at: Vector2, color: Color) -> void:
	var label := Label.new()
	label.text = text
	label.position = at
	label.size = Vector2(1400, 34)
	label.add_theme_font_size_override("font_size", 22)
	label.add_theme_color_override("font_color", color)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(label)
