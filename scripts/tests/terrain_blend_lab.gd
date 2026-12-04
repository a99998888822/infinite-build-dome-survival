extends Node2D
## Standalone lab for the procedural ground field + pixel-stepped cloud shadow.
##
## Deliberately independent of the battle scene: it owns its own parameters and
## does not read any cavern/meadow rendering code. Two ways to run it:
##   * interactive: open / F6 the scene, tune with the panel on the left;
##   * review: private-desktop capture through scripts/tools/run_godot_background.py
##     with `--capture=res://artifacts/previews/<dir>` in the user args.

const DEFAULT_CAPTURE_DIR := "res://artifacts/previews/terrain_blend_lab_r01"

## Shader parameter name -> [label, min, max, step]
const GROUND_SLIDERS := {
	"ground_scale": ["大块尺度 ground_scale", 40.0, 400.0, 1.0],
	"block_scale": ["块身份 block_scale", 60.0, 480.0, 1.0],
	"warp_px": ["边界扭曲 warp_px", 0.0, 90.0, 1.0],
	"threshold": ["草土分界 threshold", 0.2, 0.8, 0.005],
	"threshold_var": ["每块阈值浮动 threshold_var", 0.0, 0.6, 0.01],
	"clump_cell": ["碎块尺寸 clump_cell", 1.0, 6.0, 0.1],
	"clump_amp": ["碎化强度 clump_amp", 0.0, 0.25, 0.005],
	"clump_window": ["碎化窗口 clump_window", 0.005, 0.08, 0.001],
	"seam_band": ["接缝抖动 seam_band", 0.001, 0.030, 0.001],
	"stray_amount": ["抛点概率 stray_amount", 0.0, 1.0, 0.01],
	"stray_radius": ["抛点半径 stray_radius", 0.01, 0.15, 0.005],
	"rim_width": ["接缝亮边 rim_width", 0.0, 0.03, 0.001],
	"tuft_cell": ["草簇网格 tuft_cell", 4.0, 24.0, 1.0],
	"tuft_rate": ["草簇稀疏 tuft_rate", 0.5, 0.99, 0.005],
	"tuft_contrast": ["疏密对比 tuft_contrast", 0.0, 8.0, 0.1],
	"tuft_bias": ["疏多密少 tuft_bias", 0.0, 0.20, 0.005],
	"tuft_dense": ["密处再减半 tuft_dense", 0.0, 1.0, 0.05],
	"tuft_floor": ["疏处倍率 tuft_floor", 0.0, 1.0, 0.05],
	"tuft_ceiling": ["密处倍率 tuft_ceiling", 0.5, 16.0, 0.5],
	"tuft_bright_share": ["浅色草点占比 tuft_bright_share", 0.0, 1.0, 0.05],
	"tuft_tone": ["草点贴近地块 tuft_tone", 0.0, 1.0, 0.05],
	"tuft_seam_clear": ["草簇避让接缝 tuft_seam_clear", 0.0, 0.080, 0.0025],
	"grain_rate": ["沙粒密度 grain_rate", 0.0, 0.2, 0.005],
	"speck_rate": ["沙深点密度 speck_rate", 0.0, 0.06, 0.002],
	"tone_dim": ["整体压暗 tone_dim", 0.30, 1.0, 0.01],
}

## Shared by both materials, so the ground tilt cannot desync.
const SHARED_SLIDERS := {
	"projection_y": ["地面倾斜 projection_y", 0.40, 1.0, 0.001],
}

const CLOUD_SLIDERS := {
	"cloud_scale": ["云体尺度 cloud_scale", 40.0, 500.0, 1.0],
	"cloud_threshold": ["云覆盖率 cloud_threshold", 0.2, 0.8, 0.005],
	"cloud_softness": ["覆盖过渡 cloud_softness", 0.02, 0.5, 0.005],
	"cloud_steps": ["明暗档位 cloud_steps", 1.0, 5.0, 1.0],
	"edge_px": ["边缘抖动 edge_px (px)", 0.0, 6.0, 0.1],
	"cloud_amount": ["压暗强度 cloud_amount", 0.0, 1.0, 0.01],
	"contour_depth": ["暗轮廓 contour_depth", 0.0, 0.4, 0.01],
	"warp_ratio": ["云体扭曲 warp_ratio", 0.0, 1.2, 0.01],
}

## Ground tilt is taken from the battle scene's single source of truth so the
## lab can never drift from the real projection: AttackFootprint.ELLIPSE_RATIO
## (145/220) makes a ground circle read as a 1.52:1 wide ellipse.
const GROUND_TILT := AttackFootprint.ELLIPSE_RATIO

## Shader default values. ShaderMaterial.get_shader_parameter() only reports
## values that were explicitly assigned, so the lab keeps the defaults here and
## pushes them once at startup; sliders and presets then read real numbers.
const GROUND_DEFAULTS := {
	"seed": 7.0,
	"world_offset": Vector2.ZERO,
	"projection_y": GROUND_TILT,
	"ground_scale": 150.0,
	"block_scale": 210.0,
	"warp_px": 22.0,
	"threshold": 0.5,
	"threshold_var": 0.30,
	"clump_cell": 3.0,
	"clump_amp": 0.09,
	"clump_window": 0.026,
	"seam_band": 0.010,
	"rim_width": 0.006,
	"stray_radius": 0.030,
	"stray_threshold": 0.88,
	"stray_amount": 0.03,
	"tuft_cell": 7.0,
	"tuft_rate": 0.915,
	"tuft_contrast": 5.0,
	"tuft_bias": 0.06,
	"tuft_dense": 0.33,
	"tuft_floor": 0.0,
	"tuft_ceiling": 22.0,
	"tuft_bright_share": 0.30,
	"tuft_tone": 0.85,
	"tuft_seam_clear": 0.025,
	"grain_rate": 0.05,
	"speck_rate": 0.015,
	"tone_dim": 0.60,
	"show_seam_rim": false,
	"show_tufts": true,
	"show_grains": true,
}

const CLOUD_DEFAULTS := {
	"seed": 19.0,
	"world_offset": Vector2.ZERO,
	"projection_y": GROUND_TILT,
	"cloud_scale": 190.0,
	"cloud_threshold": 0.555,
	"cloud_softness": 0.16,
	"cloud_steps": 3.0,
	"edge_px": 1.5,
	"draw_contour": false,
	"contour_depth": 0.12,
	"cloud_amount": 1.0,
	"warp_ratio": 0.55,
	"time_override": 0.0,
}

var _ground: ColorRect
var _cloud: ColorRect
var _props: Node2D
var _world: SubViewport
var _panel: PanelContainer
var _tilt_probe: Node2D
var _ground_mat: ShaderMaterial
var _cloud_mat: ShaderMaterial

var _pan_enabled := false
var _pan_speed := 40.0
var _world_offset := Vector2.ZERO

var _default_ground := {}
var _default_cloud := {}


## Draws a circle measured on the ground plane. If the terrain tilt is right it
## reads as a 1.52:1 wide ellipse, the same as every ground indicator in battle.
class TiltProbe:
	extends Node2D

	var radius := 58.0
	var ratio := 0.659091

	func _draw() -> void:
		var points := PackedVector2Array()
		for index in 65:
			var angle := TAU * float(index) / 64.0
			points.append(Vector2(cos(angle) * radius, sin(angle) * radius * ratio))
		draw_polyline(points, Color(1.0, 0.98, 0.85, 0.75), 1.0, false)
		draw_rect(Rect2(Vector2(-1.0, -1.0), Vector2(2.0, 2.0)), Color(1.0, 0.98, 0.85, 0.85))


func _ready() -> void:
	_ground = $SubViewportHost/WorldViewport/Ground
	_cloud = $SubViewportHost/WorldViewport/CloudShadow
	_props = $SubViewportHost/WorldViewport/Props
	_world = $SubViewportHost/WorldViewport
	_ground_mat = _ground.material as ShaderMaterial
	_cloud_mat = _cloud.material as ShaderMaterial
	_build_tilt_probe()
	_snapshot_defaults()
	_build_panel()

	var args := OS.get_cmdline_user_args()
	Engine.max_fps = 60
	if args.has("--background-capture"):
		await _run_captures(args)
	elif DisplayServer.get_name() == "headless":
		print("[terrain_lab] headless boot ok; params=", _summary())
		get_tree().quit(0)


func _process(delta: float) -> void:
	if not _pan_enabled:
		return
	_world_offset += Vector2(-_pan_speed, 0.0) * delta
	_apply_world_offset()


func _build_tilt_probe() -> void:
	var probe := TiltProbe.new()
	probe.ratio = GROUND_TILT
	probe.position = Vector2(240.0, 140.0)
	probe.visible = false
	_world.add_child(probe)
	# Keep it under the cloud overlay so the shadow darkens the probe too.
	_world.move_child(probe, _cloud.get_index())
	_tilt_probe = probe


func _snapshot_defaults() -> void:
	_default_ground = GROUND_DEFAULTS.duplicate()
	_default_cloud = CLOUD_DEFAULTS.duplicate()
	for key: String in _default_ground:
		_ground_mat.set_shader_parameter(key, _default_ground[key])
	for key: String in _default_cloud:
		_cloud_mat.set_shader_parameter(key, _default_cloud[key])

func _build_panel() -> void:
	var layer := $UI as CanvasLayer
	_panel = PanelContainer.new()
	_panel.position = Vector2(16.0, 16.0)
	_panel.custom_minimum_size = Vector2(460.0, 0.0)
	layer.add_child(_panel)

	var margin := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 10)
	_panel.add_child(margin)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 2)
	margin.add_child(box)

	var title := Label.new()
	title.text = "地形拼接 + 像素云影 实验台"
	box.add_child(title)

	_add_shared_section(box, "视角（两个着色器共用）", SHARED_SLIDERS)
	_add_section(box, "地面 / 接缝", _ground_mat, GROUND_SLIDERS)
	_add_section(box, "云影", _cloud_mat, CLOUD_SLIDERS)

	var toggles := HBoxContainer.new()
	box.add_child(toggles)

	var cloud_toggle := CheckButton.new()
	cloud_toggle.text = "云影"
	cloud_toggle.button_pressed = true
	cloud_toggle.toggled.connect(func(on: bool) -> void: _cloud.visible = on)
	toggles.add_child(cloud_toggle)

	var rim_toggle := CheckButton.new()
	rim_toggle.text = "亮边"
	rim_toggle.button_pressed = true
	rim_toggle.toggled.connect(func(on: bool) -> void: _ground_mat.set_shader_parameter("show_seam_rim", on))
	toggles.add_child(rim_toggle)

	var tuft_toggle := CheckButton.new()
	tuft_toggle.text = "草簇"
	tuft_toggle.button_pressed = true
	tuft_toggle.toggled.connect(func(on: bool) -> void: _ground_mat.set_shader_parameter("show_tufts", on))
	toggles.add_child(tuft_toggle)

	var grain_toggle := CheckButton.new()
	grain_toggle.text = "沙粒"
	grain_toggle.button_pressed = true
	grain_toggle.toggled.connect(func(on: bool) -> void: _ground_mat.set_shader_parameter("show_grains", on))
	toggles.add_child(grain_toggle)

	var prop_toggle := CheckButton.new()
	prop_toggle.text = "道具"
	prop_toggle.button_pressed = true
	prop_toggle.toggled.connect(func(on: bool) -> void: _props.visible = on)
	toggles.add_child(prop_toggle)

	var buttons := HBoxContainer.new()
	box.add_child(buttons)

	var randomize_button := Button.new()
	randomize_button.text = "随机种子"
	randomize_button.pressed.connect(_randomize_seed)
	buttons.add_child(randomize_button)

	var reset_button := Button.new()
	reset_button.text = "重置参数"
	reset_button.pressed.connect(_reset_params)
	buttons.add_child(reset_button)

	var pan_toggle := CheckButton.new()
	pan_toggle.text = "镜头平移（测像素稳定）"
	pan_toggle.toggled.connect(func(on: bool) -> void: _pan_enabled = on)
	box.add_child(pan_toggle)

	var probe_toggle := CheckButton.new()
	probe_toggle.text = "倾斜参考圆（地面圆 = 1.52:1 椭圆）"
	probe_toggle.toggled.connect(func(on: bool) -> void: _tilt_probe.visible = on)
	box.add_child(probe_toggle)


func _add_shared_section(box: VBoxContainer, title_text: String, specs: Dictionary) -> void:
	var header := Label.new()
	header.text = "— " + title_text
	box.add_child(header)
	for key: String in specs:
		var spec: Array = specs[key]
		var row := HBoxContainer.new()
		var name_label := Label.new()
		name_label.text = spec[0]
		name_label.custom_minimum_size = Vector2(250.0, 0.0)
		row.add_child(name_label)
		var slider := HSlider.new()
		slider.min_value = spec[1]
		slider.max_value = spec[2]
		slider.step = spec[3]
		slider.custom_minimum_size = Vector2(130.0, 0.0)
		slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var current: Variant = _ground_mat.get_shader_parameter(key)
		slider.value = float(current) if current != null else float(spec[1])
		row.add_child(slider)
		var value_label := Label.new()
		value_label.custom_minimum_size = Vector2(58.0, 0.0)
		value_label.text = _format(slider.value, spec[3])
		row.add_child(value_label)
		slider.value_changed.connect(func(value: float) -> void:
			_ground_mat.set_shader_parameter(key, value)
			_cloud_mat.set_shader_parameter(key, value)
			value_label.text = _format(value, spec[3]))
		box.add_child(row)


func _add_section(box: VBoxContainer, title_text: String, mat: ShaderMaterial, specs: Dictionary) -> void:
	var header := Label.new()
	header.text = "— " + title_text
	box.add_child(header)
	for key: String in specs:
		var spec: Array = specs[key]
		var row := HBoxContainer.new()
		var name_label := Label.new()
		name_label.text = spec[0]
		name_label.custom_minimum_size = Vector2(250.0, 0.0)
		row.add_child(name_label)
		var slider := HSlider.new()
		slider.min_value = spec[1]
		slider.max_value = spec[2]
		slider.step = spec[3]
		slider.custom_minimum_size = Vector2(130.0, 0.0)
		slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var current: Variant = mat.get_shader_parameter(key)
		slider.value = float(current) if current != null else spec[1]
		row.add_child(slider)
		var value_label := Label.new()
		value_label.custom_minimum_size = Vector2(58.0, 0.0)
		value_label.text = _format(slider.value, spec[3])
		row.add_child(value_label)
		slider.value_changed.connect(func(value: float) -> void:
			mat.set_shader_parameter(key, value)
			value_label.text = _format(value, spec[3]))
		box.add_child(row)


func _format(value: float, step: float) -> String:
	if step >= 1.0:
		return "%d" % roundi(value)
	return "%.3f" % value


func _randomize_seed() -> void:
	var new_seed := float(randi() % 10000)
	_ground_mat.set_shader_parameter("seed", new_seed)
	_cloud_mat.set_shader_parameter("seed", new_seed + 12.0)
	print("[terrain_lab] seed=", new_seed)


func _reset_params() -> void:
	for key: String in _default_ground:
		_ground_mat.set_shader_parameter(key, _default_ground[key])
	for key: String in _default_cloud:
		_cloud_mat.set_shader_parameter(key, _default_cloud[key])
	_world_offset = Vector2.ZERO
	_apply_world_offset()


func _apply_world_offset() -> void:
	_ground_mat.set_shader_parameter("world_offset", _world_offset)
	_cloud_mat.set_shader_parameter("world_offset", _world_offset)
	_props.position = -_world_offset.round()


func _summary() -> String:
	return "seed=%s ground_scale=%s block_scale=%s steps=%s edge_px=%s amount=%s" % [
		str(_ground_mat.get_shader_parameter("seed")),
		str(_ground_mat.get_shader_parameter("ground_scale")),
		str(_ground_mat.get_shader_parameter("block_scale")),
		str(_cloud_mat.get_shader_parameter("cloud_steps")),
		str(_cloud_mat.get_shader_parameter("edge_px")),
		str(_cloud_mat.get_shader_parameter("cloud_amount")),
	]


# --- private-desktop review capture ------------------------------------------

func _run_captures(args: PackedStringArray) -> void:
	var dir := DEFAULT_CAPTURE_DIR
	for argument in args:
		if argument.begins_with("--capture="):
			dir = argument.trim_prefix("--capture=")
	var absolute := ProjectSettings.globalize_path(dir)
	DirAccess.make_dir_recursive_absolute(absolute)
	print("[terrain_lab] capture dir=", absolute)

	_settle_input_and_window()
	await _settle(6)

	_panel.visible = true
	await _save(absolute, "00_ui_panel", false)
	_panel.visible = false

	# 01..02: 1/3-screen blocks, cloud on / off.
	_apply_preset({}, {}, true)
	await _save(absolute, "01_default_blocks_1_3", true)
	_apply_preset({}, {}, false)
	await _save(absolute, "02_ground_only", true)

	# 03: blocks about 1/6 of the screen.
	_apply_preset({"ground_scale": 80.0, "block_scale": 120.0, "warp_px": 14.0}, {}, true)
	await _save(absolute, "03_blocks_1_6", true)

	# 04: blocks about 1/2 of the screen (upper bound sanity).
	_apply_preset({"ground_scale": 260.0, "block_scale": 340.0, "warp_px": 34.0}, {}, true)
	await _save(absolute, "04_blocks_1_2", true)

	# 05: pixel edge pushed hard (wide dither band).
	_apply_preset({}, {"edge_px": 3.0, "cloud_amount": 0.95}, true)
	await _save(absolute, "05_cloud_pixel_edge", true)

	# 06: two-step shadow, the most graphic option.
	_apply_preset({}, {"cloud_steps": 2.0, "edge_px": 2.2, "cloud_amount": 0.92}, true)
	await _save(absolute, "06_cloud_two_steps", true)

	# 07: same seed, camera panned by 37/21 px - checks that structure scrolls
	# instead of crawling inside pixels, and that the cloud keeps its edge.
	_apply_preset({}, {}, true)
	_world_offset = Vector2(37.0, 21.0)
	_apply_world_offset()
	await _save(absolute, "07_pan_plus_37x21", true)

	# 09: a circle measured on the ground plane. Under the 145/220 tilt it must
	# read as a 1.52:1 wide ellipse, same as every battle ground indicator.
	_apply_preset({}, {}, true)
	_tilt_probe.visible = true
	await _save(absolute, "09_tilt_probe", true)
	_tilt_probe.visible = false

	# 08: cloud animation, three times the same spot.
	_apply_preset({}, {}, true)
	for step in 3:
		_cloud_mat.set_shader_parameter("time_override", float(step) * 2.5)
		await _save(absolute, "08_cloud_drift_t%d" % step, false)

	print("[terrain_lab] done; params=", _summary())
	get_tree().quit(0)


func _apply_preset(ground: Dictionary, cloud: Dictionary, cloud_visible: bool) -> void:
	for key: String in _default_ground:
		_ground_mat.set_shader_parameter(key, _default_ground[key])
	for key: String in _default_cloud:
		_cloud_mat.set_shader_parameter(key, _default_cloud[key])
	for key: String in ground:
		_ground_mat.set_shader_parameter(key, ground[key])
	for key: String in cloud:
		_cloud_mat.set_shader_parameter(key, cloud[key])
	_cloud.visible = cloud_visible
	_cloud_mat.set_shader_parameter("time_override", 0.0)
	_world_offset = Vector2.ZERO
	_apply_world_offset()


func _settle_input_and_window() -> void:
	if DisplayServer.get_name() == "headless":
		return
	# Exact 1920x1080 keeps the 4x nearest upscale on whole pixels; a
	# differently sized window would resample the whole pixel grid.
	get_tree().root.size = Vector2i(1920, 1080)
	get_tree().root.unfocusable = true
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)


func _settle(frames: int) -> void:
	for _i in frames:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw


func _save(directory: String, name: String, native: bool) -> void:
	await _settle(3)
	var shot := get_tree().root.get_texture().get_image()
	if shot != null:
		shot.save_png(directory.path_join(name + "_1920.png"))
	if native:
		var full_frame := _world.get_texture().get_image()
		if full_frame != null:
			full_frame.save_png(directory.path_join(name + "_480x270.png"))
			# Pixel-exact 4x preview. The OS can clamp the real window to the
			# desktop work area, so the review image is rebuilt from the native
			# 480x270 target instead of trusting the window size.
			var preview := full_frame.duplicate() as Image
			preview.resize(1920, 1080, Image.INTERPOLATE_NEAREST)
			preview.save_png(directory.path_join(name + "_x4_1920x1080.png"))
	print("[terrain_lab] saved ", name)
