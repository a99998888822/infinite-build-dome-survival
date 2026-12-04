extends Button
class_name TalentNodeButton
## Resolution-independent metal frames; original pixel icons stay untouched.
const PALETTE = preload("res://scripts/ui/hud_palette.gd")
var icon_texture: Texture2D
var background_texture: Texture2D
var gray_icon: Texture2D
var lit := false
var selected := false
var building := false
# The circular HUD has a smaller inner face than its rectangular texture bounds.
const BUILDING_ICON_EXTENT := 64.0
const UPGRADE_ICON_EXTENT := 64.0
const NODE_EXTENT := 104.0
# Weapon art ships as 36px combat icons; the tree draws it at 2x so a weapon
# node reads with the same weight as the 64px talent art.
const SMALL_ICON_SCALE := 2.0
const SMALL_ICON_SOURCE_MAX := 36.0

func configure(record: Dictionary, is_building: bool, background: Texture2D) -> void:
	building = is_building
	icon_texture = load(str(record.icon)) as Texture2D
	background_texture = background
	gray_icon = _grayscale(icon_texture)
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	focus_mode = Control.FOCUS_NONE
	mouse_filter = Control.MOUSE_FILTER_STOP
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	for state in ["normal", "hover", "pressed", "focus", "disabled"]:
		add_theme_stylebox_override(state, StyleBoxEmpty.new())
	mouse_entered.connect(queue_redraw)
	mouse_exited.connect(queue_redraw)

func _draw() -> void:
	var active := selected and not disabled
	var hovered := is_hovered() and not disabled
	var center := size * 0.5
	var radius := minf(size.x, size.y) * 0.5 - 3.0
	var edge := PALETTE.WARM_ACTIVE if active else PALETTE.ACTIVE if hovered else PALETTE.METAL if lit else PALETTE.BORDER
	draw_circle(center + Vector2(0, 2), radius + 2, PALETTE.SHADOW, true, -1, true)
	draw_circle(center, radius, PALETTE.NODE_FILL if lit else PALETTE.PANEL_FILL, true, -1, true)
	draw_arc(center, radius, 0, TAU, 128, edge, 1.5, true)
	draw_arc(center, radius - 4, 0, TAU, 128, PALETTE.BORDER, 1, true)
	draw_arc(center, radius - 2, PI * 1.05, PI * 1.9, 64, edge.lightened(0.15), 1, true)
	draw_texture_rect(icon_texture if lit else gray_icon, get_icon_rect(), false)

func get_icon_rect() -> Rect2:
	# Talent art is 64px; weapon art reuses the 36px combat icons, so draw that
	# texture at an integer 2x instead of stretching it across the whole face.
	var extent := BUILDING_ICON_EXTENT if building else UPGRADE_ICON_EXTENT
	var texture_extent := Vector2.ONE * extent
	if icon_texture != null and icon_texture.get_size().x > 0.0 and icon_texture.get_size().y > 0.0:
		texture_extent = icon_texture.get_size()
	var draw_extent := texture_extent
	if maxf(texture_extent.x, texture_extent.y) <= SMALL_ICON_SOURCE_MAX:
		draw_extent = texture_extent * SMALL_ICON_SCALE
	else:
		var fit_scale := floorf(minf(extent / texture_extent.x, extent / texture_extent.y))
		draw_extent = texture_extent * clampf(fit_scale, 1.0, 4.0)
	return Rect2(((size - draw_extent) * 0.5).round(), draw_extent)

static func _grayscale(texture: Texture2D) -> Texture2D:
	var source := texture.get_image()
	if source.is_compressed(): source.decompress()
	for y in source.get_height():
		for x in source.get_width():
			var c := source.get_pixel(x, y)
			var value := (c.r * 0.299 + c.g * 0.587 + c.b * 0.114) * 0.70
			source.set_pixel(x, y, Color(value, value, value, c.a))
	return ImageTexture.create_from_image(source)
