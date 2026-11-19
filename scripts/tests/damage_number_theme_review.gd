extends Node2D
## Specimen sheet for the production damage-number label.
##
## It renders the real theme from EnemyController._get_damage_number_theme and
## builds labels the same way _acquire_damage_number does, on dark, bright and
## mid-tone ground. `--shadow=1` re-applies the pre-change shadow pass on the
## specimen's own theme instance, so before/after differ in exactly that pass.
##
## Usage: --scene res://scenes/tests/damage_number_theme_review.tscn --
##        --capture=res://artifacts/reviews/dn_theme.png [--shadow=1]

const VALUES := [9, 999, 99999, 1000000, 9999999]
const COLUMN_X := 200.0
const COLUMN_STEP := 340.0
const GROUNDS := [
	{"color": Color("16201b"), "caption": "夜色草地 #16201b", "top": 0.0, "normal": 150.0, "critical": 265.0},
	{"color": Color("b9c39a"), "caption": "日照地面 #b9c39a", "top": 380.0, "normal": 530.0, "critical": 645.0},
	{"color": Color("4a5a3f"), "caption": "林间苔地 #4a5a3f", "top": 760.0, "normal": 910.0, "critical": 1025.0},
]

var _capture := ""
var _legacy_shadow := false
var _batched := false
const DAMAGE_NUMBER_LAYER = preload("res://scripts/effects/damage_number_layer.gd")


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--capture="):
			_capture = arg.trim_prefix("--capture=")
		if arg == "--shadow=1":
			_legacy_shadow = true
		if arg == "--batched=1":
			_batched = true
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
	print("DAMAGE_NUMBER_SPECIMEN capture=%s shadow=%s" % [_capture, _legacy_shadow])
	get_tree().quit(0)


func _build() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 1
	add_child(layer)
	if _batched:
		# The batching layer reads the same labels, so the sheet stays identical.
		DAMAGE_NUMBER_LAYER.for_parent(layer)
	for ground in GROUNDS:
		var panel := ColorRect.new()
		panel.color = ground.color
		panel.position = Vector2(0, ground.top)
		panel.size = Vector2(1920, 360)
		panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
		layer.add_child(panel)
		_caption(layer, ground.caption, Vector2(24, ground.top + 14), Color(1, 1, 1, 0.45))
		for column in VALUES.size():
			var x := COLUMN_X + column * COLUMN_STEP
			_place(layer, VALUES[column], false, Vector2(x, ground.normal))
			_place(layer, VALUES[column], true, Vector2(x, ground.critical))
	_caption(layer, "每行上：普通命中 18 号字　下：暴击 26 号字", Vector2(24, 1076 - 300), Color(1, 1, 1, 0.75))


func _place(parent: Node, value: int, critical: bool, at: Vector2) -> void:
	var label := CombatDamageNumber.new()
	label.theme = _theme_for(value, critical)
	label.text = str(value)
	label.name = "DamageNumber"
	label.active = true
	EnemyController._copy_number_style(label, label.theme)
	label.display_text = str(value) if _batched else ""
	if _batched:
		label.text = ""
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.z_index = 100
	label.size = EnemyController.DAMAGE_NUMBER_SIZE
	label.pivot_offset = EnemyController.DAMAGE_NUMBER_SIZE * 0.5
	label.scale = Vector2(0.92, 0.92) if critical else Vector2(0.84, 0.84)
	label.position = at
	parent.add_child(label)


func _theme_for(value: int, critical: bool) -> Theme:
	var style := EnemyController._get_damage_number_theme(value, critical)
	if not _legacy_shadow:
		return style
	# The exact pre-change shadow constants, applied to this run's theme copy.
	var shadowed := style.duplicate() as Theme
	shadowed.set_color("font_shadow_color", "Label", Color(0.0, 0.0, 0.0, 0.92))
	shadowed.set_constant("shadow_offset_x", "Label", 2)
	shadowed.set_constant("shadow_offset_y", "Label", 3)
	shadowed.set_constant("shadow_outline_size", "Label", 2)
	return shadowed


func _caption(parent: Node, text: String, at: Vector2, color: Color) -> void:
	var label := Label.new()
	label.text = text
	label.position = at
	label.size = Vector2(900, 34)
	label.add_theme_font_size_override("font_size", 22)
	label.add_theme_color_override("font_color", color)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(label)
