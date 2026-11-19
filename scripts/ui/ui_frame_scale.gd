extends RefCounted
class_name UIFrameScale
## PC windows smaller than the 1920x1080 HUD canvas scale the interface down.
## A one-canvas-pixel frame line then covers less than one screen pixel and
## visually drops out of the panel, which reads as a missing border. Below 0.9
## scale every hairline widens by one canvas pixel so the frame stays closed.

const MIN_SCALE := 0.9

static var _cached_window := Vector2i.ZERO
static var _cached_scale := 1.0


static func window_scale() -> float:
	var root := root_window()
	if root == null:
		return 1.0
	if root.size == _cached_window:
		return _cached_scale
	var logical := root.get_visible_rect().size
	var result := 1.0
	if logical.x > 0.0 and logical.y > 0.0:
		result = minf(float(root.size.x) / logical.x, float(root.size.y) / logical.y)
	_cached_window = root.size
	_cached_scale = result
	return result


static func boost() -> int:
	return 1 if window_scale() >= MIN_SCALE else 2


static func hairline(base: int = 1) -> int:
	return maxi(1, base * boost())


static func root_window() -> Window:
	var loop := Engine.get_main_loop()
	if loop is SceneTree:
		return (loop as SceneTree).root
	return null
