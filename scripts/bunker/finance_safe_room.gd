extends Node2D

signal station_requested(station: String)

const ART_DIR := "res://assets/sprites/background/bunker/"
const OUTLINE := preload("res://shaders/ui/finance_station_outline.gdshader")
const PLAYER_SCALE := 2.0
const ENTRY_BANNER := preload("res://shaders/ui/finance_entry_banner.gdshader")

var _stations: Dictionary = {}
var _station_footprints: Dictionary = {}
var _station := ""
var _interactive := true
var _hint: Button
var _entry_banner: ColorRect
var _navigation_map: RID

@onready var player: PlayerController = $PlayerRoot


func _ready() -> void:
	$Backdrop.layer = -2
	z_index = 1
	$RoomPlate.texture = load(ART_DIR + "finance_room_plate_clean.png")
	get_viewport().size_changed.connect(_fit_player_scale)
	_fit_player_scale()
	player.z_index = 1
	player.collision_layer = 0
	player.collision_mask = 16
	player.get_node("PickupArea").process_mode = Node.PROCESS_MODE_DISABLED
	_add_station("bank", "counter_room_prop.png", Vector2(123, 218), Vector2(-420, 184))
	_add_station("enchant", "altar_room_prop.png", Vector2(575, 229), Vector2(430, 132))
	_add_station("door", "door_room_prop.png", Vector2(372, 139), Vector2(10, 32))
	_station_footprints = {"bank": $WalkBounds/Counter, "enchant": $WalkBounds/EnchantmentTable}
	_hint = Button.new()
	_hint.text = "按e交互"
	_hint.add_theme_font_size_override("font_size", 22)
	_hint.z_index = 2
	_hint.focus_mode = Control.FOCUS_NONE
	_hint.hide()
	_hint.pressed.connect(_interact)
	add_child(_hint)
	_setup_navigation()
	_show_entry_banner()


func _show_entry_banner() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 19
	add_child(layer)
	_entry_banner = ColorRect.new()
	_entry_banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var material := ShaderMaterial.new()
	material.shader = ENTRY_BANNER
	_entry_banner.material = material
	layer.add_child(_entry_banner)

	var title := Label.new()
	title.text = "哥布林商店"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	FinanceUIStyle.label(title, 30, Color.WHITE)
	_entry_banner.add_child(title)
	title.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var fit := func() -> void:
		var width := get_viewport_rect().size.x
		_entry_banner.size = Vector2(roundf(width * 0.6), 64)
		_entry_banner.position = Vector2(roundf((width - _entry_banner.size.x) * 0.5), 108)
		material.set_shader_parameter("banner_size", _entry_banner.size)
	get_viewport().size_changed.connect(fit)
	layer.tree_exiting.connect(func(): get_viewport().size_changed.disconnect(fit))
	fit.call()
	var tween := layer.create_tween()
	tween.tween_interval(3.0)
	tween.tween_property(_entry_banner, "modulate:a", 0.0, 0.35)
	tween.tween_callback(layer.queue_free)


func configure_character(id: String) -> void:
	player.initialize_from_character(id)
	_fit_player_scale()
	player.collision_mask = 16


func _fit_player_scale() -> void:
	var screen_scale := get_viewport().get_stretch_transform().get_scale().y
	player.action_animator.apply_display_scale(PLAYER_SCALE / screen_scale)


func _add_station(id: String, filename: String, source_origin: Vector2, anchor: Vector2) -> void:
	var prop := Sprite2D.new()
	prop.texture = load(ART_DIR + filename)
	prop.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	prop.centered = false
	prop.scale = Vector2(2, 2)
	prop.position = anchor
	prop.offset = source_origin - Vector2(400, 225) - anchor / 2.0
	var material := ShaderMaterial.new()
	material.shader = OUTLINE
	prop.material = material
	add_child(prop)
	_stations[id] = prop


func _setup_navigation() -> void:
	var polygon := NavigationPolygon.new()
	polygon.agent_radius = 17
	var floor_boundary: CollisionPolygon2D = $WalkBounds/FloorBoundary
	polygon.add_outline(floor_boundary.polygon)
	for obstacle: CollisionPolygon2D in [$WalkBounds/Counter, $WalkBounds/EnchantmentTable]:
		polygon.add_outline(obstacle.polygon)
	NavigationServer2D.bake_from_source_geometry_data(polygon, NavigationMeshSourceGeometryData2D.new())
	_navigation_map = NavigationServer2D.map_create()
	NavigationServer2D.map_set_active(_navigation_map, true)
	var region := NavigationRegion2D.new()
	region.navigation_polygon = polygon
	add_child(region)
	region.set_navigation_map(_navigation_map)
	player.set("navigation_map", _navigation_map)


func _exit_tree() -> void:
	if _navigation_map.is_valid():
		NavigationServer2D.free_rid(_navigation_map)


func set_interactive(enabled: bool) -> void:
	_interactive = enabled
	player.set_physics_process(enabled)
	player.set_process_unhandled_input(enabled)
	if not enabled:
		if is_instance_valid(_entry_banner): _entry_banner.hide()
		player.call("stop_room_movement")
		_set_station("")


func _process(_delta: float) -> void:
	if not _interactive:
		return
	var nearest := ""
	var distance := INF
	var feet := player.global_position + PlayerActionAnimator.GROUND_ANCHOR
	for id: String in _stations:
		var prop: Sprite2D = _stations[id]
		var next_distance := feet.distance_to(prop.global_position)
		var reach := 116.0
		var footprint := _station_footprints.get(id) as CollisionPolygon2D
		if footprint != null:
			var point := footprint.to_local(feet)
			var polygon := footprint.polygon
			next_distance = INF
			for index in polygon.size():
				var edge := Geometry2D.get_closest_point_to_segment(point, polygon[index], polygon[(index + 1) % polygon.size()])
				next_distance = minf(next_distance, point.distance_to(edge))
			reach = 72.0
		if next_distance < reach and next_distance < distance:
			distance = next_distance
			nearest = id
	_set_station(nearest)


func _set_station(id: String) -> void:
	if id == _station:
		return
	_station = id
	for key: String in _stations:
		var prop: Sprite2D = _stations[key]
		(prop.material as ShaderMaterial).set_shader_parameter("highlight", key == id)
	_hint.visible = not id.is_empty()
	if _hint.visible:
		var prop: Sprite2D = _stations[id]
		_hint.text = "按e进入战斗" if id == "door" else "按e交互"
		_hint.reset_size()
		_hint.position = prop.position + Vector2(prop.offset.x * 2 + prop.texture.get_width() - _hint.size.x * 0.5, prop.offset.y * 2 - 46)


func _unhandled_key_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and (event.keycode == KEY_E or event.physical_keycode == KEY_E):
		if _interact():
			get_viewport().set_input_as_handled()


func _interact() -> bool:
	if not _interactive or _station.is_empty():
		return false
	station_requested.emit(_station)
	return true
