extends Control
class_name CampBlueprintUIController

const PALETTE = preload("res://scripts/ui/hud_palette.gd")
const NODE_BACKGROUND = PALETTE.NODE
const HUD_BACKGROUND = PALETTE.BUTTON
const HUD_BORDER_BACKGROUND = PALETTE.FRAME
const HOVER_SKIN = PALETTE.BUTTON_SELECTED
const UPGRADE_ARROW = PALETTE.UPGRADE_ARROW
const PIXEL_FONT = preload("res://assets/font/ark-pixel-12px-monospaced-zh_cn.otf")
const PANEL_FONT = preload("res://assets/font/native_hud/interface.res")
const PAGE_FRAME = preload("res://scripts/ui/talent_page_frame.gd")
const TEXT := PALETTE.TEXT
const GOLD := PALETTE.BRONZE
const MUTED := PALETTE.MUTED
# Expand node positions, not textures, to preserve label and arrow clearance.
const NODE_SPACING := 1.1

var _main_flow_coordinator: MainFlowCoordinator
var _content: Control
var _tree: TalentTreeCanvas
var _tree_coordinate_offset := Vector2.ZERO
var _nodes: Dictionary = {}
var _records: Dictionary = {}
var _node_labels: Dictionary = {}
var _node_levels: Dictionary = {}
var _summary_values: Dictionary = {}
var _summary_panel: Panel
var _summary_title: Label
var _summary_empty: Label
var _detail_panel: Panel
var _detail_title: Label
var _detail_effect: Label
var _detail_next: Label
var _detail_cost: Label
var _detail_purchase: Button
var _currency_label: Label
var _currency_icon: TextureRect
var _reset_button: Button
var _back_button: Button
var _hint: Label
var _upgrade_button: TextureButton
var _upgrade_tooltip: Panel
var _upgrade_tooltip_text: Label
var _tooltip_anchor: Control
var _selected_id := ""
var _zoom := 1.0
var _pan := Vector2.ZERO
var _dragging := false
var _drag_button := MOUSE_BUTTON_NONE
var _drag_touch_index := -1
var _drag_touch_position := Vector2.ZERO
const MOBILE_PAN_SENSITIVITY := 0.55
var _layout_initialized := false


func _ready() -> void:
	set_process(false)
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	clip_contents = true
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_build_interface()
	_bind_main_flow.call_deferred()
	get_viewport().size_changed.connect(_layout_content)
	CampProgression.state_changed.connect(_refresh_all)
	L10n.locale_changed.connect(_refresh_all)
	_layout_content()
	_refresh_all()


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), PALETTE.BACKDROP)
	for y in range(0, int(size.y), 8):
		draw_rect(Rect2(0, y, size.x, 1), Color(0.5, 0.5, 0.5, 0.018))


func _build_interface() -> void:
	_content = Control.new()
	_content.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_content)
	_tree = TalentTreeCanvas.new()
	_content.add_child(_tree)
	var buildings := CampProgression.get_building_records()
	_layout_tree_canvas(buildings)
	for building in buildings:
		_add_node(building, true)
		for option in building.get("upgrade_options", []): _add_node(option, false)
	_upgrade_button = TextureButton.new()
	_upgrade_button.texture_normal = UPGRADE_ARROW
	_upgrade_button.texture_disabled = TalentNodeButton._grayscale(UPGRADE_ARROW)
	_upgrade_button.ignore_texture_size = true
	_upgrade_button.stretch_mode = TextureButton.STRETCH_KEEP_ASPECT_CENTERED
	_upgrade_button.size = Vector2(16, 17)
	if MobileProfile.is_mobile():
		_upgrade_button.size *= 1.6
	_upgrade_button.focus_mode = Control.FOCUS_NONE
	_upgrade_button.mouse_filter = Control.MOUSE_FILTER_STOP
	_upgrade_button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_upgrade_button.pressed.connect(_purchase_selected)
	_upgrade_button.gui_input.connect(_on_node_input.bind(_upgrade_button))
	_upgrade_button.mouse_entered.connect(_show_upgrade_tooltip)
	_upgrade_button.mouse_exited.connect(_hide_upgrade_tooltip)
	_tree.add_child(_upgrade_button)
	_upgrade_button.visible = false
	_detail_panel = _panel()
	_content.add_child(_detail_panel)
	_detail_title = _label(27, TEXT)
	_detail_effect = _label(20, TEXT)
	_detail_next = _label(20, PALETTE.ACTIVE)
	_detail_cost = _label(20, GOLD)
	for label in [_detail_title, _detail_effect, _detail_next, _detail_cost]: _detail_panel.add_child(label)
	_detail_title.position = Vector2(30, 23.333333)
	_detail_effect.position = Vector2(30, 70)
	_detail_next.position = Vector2(30, 106.666667)
	_detail_cost.position = Vector2(30, 150)
	# The detail box repeats the tree arrow's purchase so no panning is required.
	_detail_purchase = _button("", 23)
	_detail_purchase.add_theme_color_override("font_disabled_color", MUTED)
	_detail_purchase.pressed.connect(_purchase_selected)
	_detail_panel.add_child(_detail_purchase)
	_summary_panel = _panel()
	_content.add_child(_summary_panel)
	_summary_title = _label(27, TEXT)
	_summary_title.position = Vector2(26.666667, 23.333333)
	_summary_panel.add_child(_summary_title)
	_summary_empty = _label(20, MUTED)
	_summary_empty.position = Vector2(26.666667, 86.666667)
	_summary_panel.add_child(_summary_empty)
	_currency_label = _label(33, TEXT)
	_currency_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_content.add_child(_currency_label)
	# The balance shares the settlement's talent-point glyph from the UI sheet.
	_currency_icon = TextureRect.new()
	_currency_icon.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_currency_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_currency_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_currency_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_currency_icon.texture = UiIconSheet.atlas("icon.talent_points")
	_content.add_child(_currency_icon)
	var index := 0
	for building in CampProgression.get_building_records():
		for option in building.get("upgrade_options", []):
			if not option.has("stat"): continue
			var row := _label(20, MUTED)
			row.position = Vector2(26.666667 + floori(index / 14.0) * 236.666667, 86.666667 + (index % 14) * 33.333333)
			row.size = Vector2(233.333333, 33.333333)
			_summary_panel.add_child(row)
			var stat_key := str(option.stat)
			if not _summary_values.has(stat_key):
				_summary_values[stat_key] = []
			_summary_values[stat_key].append(row)
			index += 1
	_reset_button = _button("", 20)
	_reset_button.pressed.connect(_on_reset_pressed)
	_summary_panel.add_child(_reset_button)
	_back_button = _button("", 23)
	_back_button.pressed.connect(_on_back_pressed)
	_content.add_child(_back_button)
	_hint = _label(20, MUTED)
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_content.add_child(_hint)
	# A local hover panel appears immediately, independent of the global tooltip delay.
	_upgrade_tooltip = _panel()
	_upgrade_tooltip.add_theme_stylebox_override("panel", PixelTooltipStyle.new())
	_upgrade_tooltip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_upgrade_tooltip.z_index = 10
	_upgrade_tooltip.visible = false
	_upgrade_tooltip_text = _label(20, PALETTE.ACTIVE)
	_upgrade_tooltip_text.position = Vector2(20, 13.333333)
	_upgrade_tooltip.add_child(_upgrade_tooltip_text)
	_content.add_child(_upgrade_tooltip)
	var page_frame := Control.new()
	page_frame.set_script(PAGE_FRAME)
	page_frame.name = "PageFrame"
	page_frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	page_frame.z_index = 20
	add_child(page_frame)
	page_frame.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


func _add_node(record: Dictionary, building: bool) -> void:
	var id := str(record.id)
	var node := TalentNodeButton.new()
	node.configure(record, building, NODE_BACKGROUND)
	node.name = id
	var extent := TalentNodeButton.NODE_EXTENT
	node.size = Vector2.ONE * extent
	var point: Array = record.get("tree_position", [0, 0])
	node.position = (Vector2(float(point[0]), float(point[1])) * NODE_SPACING + _tree_coordinate_offset - node.size / 2.0).round()
	node.pressed.connect(select_node.bind(id))
	node.gui_input.connect(_on_node_input.bind(node))
	node.mouse_entered.connect(_show_release_tooltip.bind(id))
	node.mouse_exited.connect(_hide_upgrade_tooltip)
	_tree.add_child(node)
	_nodes[id] = node
	_records[id] = record
	var caption := _label(12, TEXT, false)
	caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	caption.position = Vector2(0, extent + 6)
	node.add_child(caption)
	_node_labels[id] = caption
	var level := _label(18, TEXT, false)
	level.add_theme_color_override("font_outline_color", PALETTE.BACKDROP)
	level.add_theme_constant_override("outline_size", 3)
	node.add_child(level)
	_node_levels[id] = level


func _layout_tree_canvas(buildings: Array) -> void:
	var minimum := Vector2(INF, INF)
	var maximum := Vector2(-INF, -INF)
	for building in buildings:
		var records: Array = [building]
		records.append_array(building.get("upgrade_options", []))
		for record in records:
			var point: Array = record.get("tree_position", [0, 0])
			var center := Vector2(float(point[0]), float(point[1])) * NODE_SPACING
			minimum = Vector2(minf(minimum.x, center.x), minf(minimum.y, center.y))
			maximum = Vector2(maxf(maximum.x, center.x), maxf(maximum.y, center.y))
	var margin := TalentNodeButton.NODE_EXTENT + 16.0
	_tree_coordinate_offset = Vector2.ONE * margin - minimum
	_tree.size = maximum - minimum + Vector2.ONE * margin * 2.0


func _append_edge(parent_id: String, child_id: String) -> void:
	var parent: TalentNodeButton = _nodes[parent_id]
	var child: TalentNodeButton = _nodes[child_id]
	var start := parent.position + parent.size * 0.5
	var end := child.position + child.size * 0.5
	var direction := start.direction_to(end)
	var from := _edge_endpoint(parent_id, start, end, direction)
	var to := _edge_endpoint(child_id, end, start, -direction)
	if (to - from).dot(direction) > 0.0:
		_tree.edges.append({"from": from, "to": to, "lit": child.lit})


func _edge_endpoint(id: String, center: Vector2, other: Vector2, direction: Vector2) -> Vector2:
	var endpoint := center + direction * (TalentNodeButton.NODE_EXTENT * 0.5 + 4.0)
	var node: TalentNodeButton = _nodes[id]
	var caption: Label = _node_labels[id]
	var label_bounds := Rect2(node.position + caption.position, caption.size).grow(4.0)
	var corners := [label_bounds.position, Vector2(label_bounds.end.x, label_bounds.position.y),
		label_bounds.end, Vector2(label_bounds.position.x, label_bounds.end.y)]
	for side in 4:
		var crossing: Variant = Geometry2D.segment_intersects_segment(center, other, corners[side], corners[(side + 1) % 4])
		if crossing != null and (crossing - endpoint).dot(direction) > 0.0:
			endpoint = crossing
	return endpoint


func _panel() -> Panel:
	var panel := Panel.new()
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	panel.add_theme_stylebox_override("panel", _skin(Color.WHITE, HUD_BORDER_BACKGROUND))
	return panel


func _skin(tint: Color = Color.WHITE, texture: Texture2D = HUD_BACKGROUND) -> StyleBox:
	var skin := NativeHudTextureStyle.new()
	skin.texture = texture
	skin.modulate_color = tint
	for side in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]:
		skin.set_texture_margin(side, 6 if texture == HUD_BORDER_BACKGROUND else 4)
		skin.set_native_margin(side, 10.0 if texture == HUD_BORDER_BACKGROUND else 6.666667)
		skin.set_content_margin(side, 13.333333)
	return skin


func _button(caption: String, font_size: int) -> Button:
	var button := Button.new()
	button.text = caption
	button.focus_mode = Control.FOCUS_NONE
	button.mouse_filter = Control.MOUSE_FILTER_STOP
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.add_theme_font_override("font", PANEL_FONT)
	button.add_theme_font_size_override("font_size", font_size)
	button.add_theme_color_override("font_color", TEXT)
	button.add_theme_color_override("font_hover_color", PALETTE.ACTIVE)
	button.add_theme_color_override("font_pressed_color", PALETTE.ACTIVE)
	button.add_theme_stylebox_override("normal", _skin())
	button.add_theme_stylebox_override("hover", _skin(Color.WHITE, HOVER_SKIN))
	button.add_theme_stylebox_override("pressed", _skin(Color(0.8, 0.8, 0.8), HOVER_SKIN))
	button.add_theme_stylebox_override("disabled", _skin(Color(0.65, 0.65, 0.65)))
	button.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	return button


func _label(font_size: int, color: Color, panel_text := true) -> Label:
	var label := Label.new()
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_override("font", PANEL_FONT if panel_text else PIXEL_FONT)
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	label.add_theme_color_override("font_shadow_color", PALETTE.BACKDROP)
	label.add_theme_constant_override("shadow_offset_x", 2 if panel_text else 1)
	label.add_theme_constant_override("shadow_offset_y", 2 if panel_text else 1)
	return label


func _layout_content() -> void:
	if _content == null: return
	var viewport_size := get_viewport_rect().size
	_content.size = viewport_size
	var extent := _content.size
	_detail_panel.position = Vector2(53.333333, 53.333333)
	_detail_panel.size = Vector2(533.333333, 206.666667)
	_summary_panel.position = Vector2(extent.x - 556.666667, 53.333333)
	_summary_panel.size = Vector2(503.333333, 580)
	_currency_label.position = Vector2(extent.x * 0.47 - 300, 50)
	_currency_label.size = Vector2(600, 60)
	_reset_button.size = Vector2(156.666667, 53.333333)
	_reset_button.position = Vector2(_summary_panel.size.x - _reset_button.size.x - 26.666667, 16.666667)
	_summary_title.size = Vector2(_reset_button.position.x - _summary_title.position.x - 16, 53.333333)
	_summary_title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_back_button.position = Vector2(53.333333, extent.y - 106.666667)
	_back_button.size = Vector2(220, 53.333333)
	_hint.position = Vector2(extent.x - 443.333333, extent.y - 93.333333)
	_hint.size = Vector2(390, 40)
	if not _layout_initialized:
		# Preserve the readable default scale as branches open; icons keep HUD padding.
		_zoom = 1.0
		_layout_initialized = true
	# Re-apply the selected record so a resized viewport keeps the details intact.
	if _selected_id.is_empty(): _layout_detail_purchase()
	else: _refresh_detail()
	_layout_currency_icon()
	_apply_view()
	queue_redraw()


func _layout_currency_icon() -> void:
	## The balance text is centered in a wide label, so the glyph is placed from
	## the measured text edge instead of a fixed offset. Vertically it follows the
	## font's ascent/descent, not the label rect: the label is top aligned, so a
	## rect-centred glyph sat visibly below the digits.
	if _currency_icon == null or _currency_label == null: return
	var icon_size := float(UiIconSheet.stat_size())
	var gap := 10.0
	var font := _currency_label.get_theme_font("font")
	var font_size := _currency_label.get_theme_font_size("font_size")
	var text_width := font.get_string_size(_currency_label.text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	var text_left := _currency_label.position.x + (_currency_label.size.x - text_width) * 0.5
	var text_center := _currency_label.position.y + (font.get_ascent(font_size) + font.get_descent(font_size)) * 0.5
	_currency_icon.size = Vector2.ONE * icon_size
	_currency_icon.position = Vector2(
		roundf(text_left - gap - icon_size),
		roundf(text_center - icon_size * 0.5))


func _layout_detail_purchase(cost_row_y := 150.0) -> void:
	if _detail_purchase == null or _detail_panel == null: return
	var extent := Vector2(160, 53.333333)
	if MobileProfile.is_mobile(): extent.y = 56
	_detail_purchase.size = extent
	# Sit beside the cost row, clear of the wrapped benefit text above it.
	_detail_purchase.position = Vector2(
		roundf(_detail_panel.size.x - extent.x - 30),
		roundf(cost_row_y + 13 - extent.y * 0.5))


func _apply_view() -> void:
	_hide_upgrade_tooltip()
	_tree.scale = Vector2.ONE * _zoom
	_apply_pan()


func _apply_pan() -> void:
	set_process(false)
	# Leave the newly revealed upper branch below the fixed currency heading.
	_tree.position = (_tree_view_origin() - _tree_coordinate_offset * _zoom).round()


func _process(_delta: float) -> void:
	_apply_pan()


func _tree_view_origin() -> Vector2:
	return _content.size * Vector2(0.47, 0.61) + Vector2(-0.733333, 0.133333) + _pan


func zoom_at(pointer: Vector2, factor: float) -> void:
	var old_zoom := _zoom
	_zoom = clampf(_zoom * factor, 0.5, 3.0)
	var origin := _tree_view_origin()
	_pan += (pointer - origin) * (1.0 - _zoom / old_zoom)
	_apply_view()


func _input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		_stop_drag()
		return
	if event is InputEventScreenTouch and event.index == _drag_touch_index and not event.pressed:
		if is_processing(): _apply_pan()
		_stop_drag()
		get_viewport().set_input_as_handled()
		return
	if event is InputEventScreenDrag and event.index == _drag_touch_index:
		_pan += (event.position - _drag_touch_position) * MOBILE_PAN_SENSITIVITY
		_drag_touch_position = event.position
		set_process(true)
		get_viewport().set_input_as_handled()
		return
	if event is InputEventMouseButton:
		if _drag_touch_index >= 0: return
		if not event.pressed and event.button_index == _drag_button:
			_stop_drag()
			get_viewport().set_input_as_handled()
			return
		# Capture right drag before HUD panels and buttons can consume it.
		if event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
			_start_drag(MOUSE_BUTTON_RIGHT)
			get_viewport().set_input_as_handled()
			return
	if _dragging and _drag_touch_index < 0 and event is InputEventMouseMotion:
		_pan += event.relative * (MOBILE_PAN_SENSITIVITY if MobileProfile.is_mobile() else 1.0)
		_apply_pan()
		get_viewport().set_input_as_handled()


func _gui_input(event: InputEvent) -> void:
	if event is InputEventScreenTouch and event.pressed and _drag_touch_index < 0:
		select_node("")
		_drag_touch_index = event.index
		_drag_touch_position = event.position
		_dragging = true
		_hide_upgrade_tooltip()
		accept_event()
		return
	if event is InputEventMouseButton:
		if event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			zoom_at(get_local_mouse_position(), 1.12 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0 / 1.12)
			accept_event()
		elif event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			select_node("")
			_start_drag(MOUSE_BUTTON_LEFT)
			accept_event()


func _start_drag(button: MouseButton) -> void:
	_drag_button = button
	_dragging = true
	_hide_upgrade_tooltip()


func _stop_drag() -> void:
	_dragging = false
	_drag_button = MOUSE_BUTTON_NONE
	_drag_touch_index = -1


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_WINDOW_FOCUS_OUT or (what == NOTIFICATION_VISIBILITY_CHANGED and not is_visible_in_tree()):
		_stop_drag()
		_hide_upgrade_tooltip()


func _on_node_input(event: InputEvent, source: Control) -> void:
	if not event is InputEventMouseButton: return
	if event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
		var pointer: Vector2 = (source.get_global_transform() * event.position)
		zoom_at(pointer, 1.12 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0 / 1.12)
		source.accept_event()


func select_node(id: String) -> void:
	_hide_upgrade_tooltip()
	var next := id if _nodes.has(id) and _nodes[id].visible and not _nodes[id].disabled else ""
	if next == _selected_id: return
	var previous := _selected_id
	_selected_id = next
	if not previous.is_empty(): _refresh_node_selection(previous)
	if not next.is_empty(): _refresh_node_selection(next)
	_refresh_detail()


func _refresh_node_selection(id: String) -> void:
	var node: TalentNodeButton = _nodes[id]
	node.selected = id == _selected_id
	node.queue_redraw()
	var color := PALETTE.WARM_ACTIVE if node.selected else TEXT if node.lit else MUTED
	_node_labels[id].add_theme_color_override("font_color", color)
	_node_levels[id].add_theme_color_override("font_color", color)


func _refresh_all() -> void:
	if _tree == null: return
	_tree.edges.clear()
	for id in _nodes:
		var node: TalentNodeButton = _nodes[id]
		node.disabled = node.building and CampProgression.is_building_release_locked(id)
		node.mouse_default_cursor_shape = Control.CURSOR_ARROW if node.disabled else Control.CURSOR_POINTING_HAND
		node.visible = node.building or CampProgression.is_upgrade_visible(id)
		var level := CampProgression.get_building_level(id) if node.building else CampProgression.get_upgrade_option_level(id)
		var maximum := CampProgression.get_building_max_level(id) if node.building else int(_records[id].max_level)
		node.lit = level > 0 and not node.disabled
		var caption: Label = _node_labels[id]
		caption.text = L10n.source(str(_records[id].name))
		caption.size = caption.get_minimum_size()
		caption.position = Vector2(roundf((node.size.x - caption.size.x) / 2.0), node.size.y + 6)
		var badge: Label = _node_levels[id]
		badge.visible = not node.disabled
		badge.text = "%d/%d" % [level, maximum]
		badge.size = badge.get_minimum_size()
		badge.position = Vector2(roundf((node.size.x - badge.size.x) / 2.0), node.size.y - badge.size.y - 2)
	if not _selected_id.is_empty() and (not _nodes[_selected_id].visible or _nodes[_selected_id].disabled): _selected_id = ""
	for id in _nodes:
		_refresh_node_selection(id)
		var node: TalentNodeButton = _nodes[id]
		if not node.building and node.visible:
			var parent := str(_records[id].get("requires_upgrade", ""))
			if parent.is_empty(): parent = CampProgression.get_upgrade_option_parent_building_id(id)
			_append_edge(parent, id)
	_tree.queue_redraw()
	_refresh_detail()
	_refresh_summary()


func _refresh_summary() -> void:
	var totals: Dictionary = {}
	for modifier in CampProgression.get_outgame_modifiers():
		var stat := str(modifier.stat)
		totals[stat] = float(totals.get(stat, 0.0)) + float(modifier.value)
	var visible_count := 0
	for stat in _summary_values:
		var value := float(totals.get(stat, 0.0))
		# Two facilities may sell the same attribute; only the first row is used.
		var labels: Array = _summary_values[stat]
		for label: Label in labels:
			label.visible = false
		if is_zero_approx(value):
			continue
		var label: Label = labels[0]
		label.visible = true
		label.text = "%s %s" % [_stat_name(stat), _signed_number(value)]
		label.position = Vector2(26.666667 + floori(visible_count / 14.0) * 236.666667, 86.666667 + (visible_count % 14) * 33.333333)
		label.add_theme_color_override("font_color", PALETTE.ACTIVE)
		visible_count += 1
	_summary_empty.text = L10n.text("ui.talent_tree.empty")
	_summary_empty.visible = visible_count == 0
	_currency_label.text = L10n.text("ui.talent_tree.balance") % str(CampProgression.get_camp_currency())
	_layout_currency_icon()
	_summary_title.text = L10n.source("升级属性汇总")
	_reset_button.text = L10n.text("ui.camp.reset_upgrades")
	_back_button.text = L10n.text("ui.common.return_to_main_menu")
	_hint.text = L10n.text("ui.talent_tree.navigation_touch" if MobileProfile.is_mobile() else "ui.talent_tree.navigation")


func _refresh_detail() -> void:
	_detail_panel.visible = not _selected_id.is_empty()
	_upgrade_button.visible = _detail_panel.visible
	if _selected_id.is_empty():
		_hide_upgrade_tooltip()
		return
	var record: Dictionary = _records[_selected_id]
	var node: TalentNodeButton = _nodes[_selected_id]
	var level := CampProgression.get_building_level(_selected_id) if node.building else CampProgression.get_upgrade_option_level(_selected_id)
	var maximum := CampProgression.get_building_max_level(_selected_id) if node.building else int(record.max_level)
	var cost := 0
	var next_level := mini(level + 1, maximum)
	if node.building:
		cost = int(record.get("unlock_condition", {}).get("cost", 0)) if level == 0 else CampProgression.get_building_upgrade_cost(_selected_id)
		_detail_effect.text = L10n.text("ui.talent_tree.obtained") % _building_benefits(record, level)
		_detail_next.text = L10n.text("ui.talent_tree.after_upgrade") % _building_benefits(record, next_level)
		_upgrade_button.disabled = not (CampProgression.can_purchase_building_unlock(_selected_id) if level == 0 else CampProgression.can_purchase_building_upgrade(_selected_id))
	else:
		cost = CampProgression.get_upgrade_cost(_selected_id)
		_detail_effect.text = L10n.text("ui.talent_tree.obtained") % _upgrade_benefits(record, level)
		_detail_next.text = L10n.text("ui.talent_tree.after_upgrade") % _upgrade_benefits(record, next_level)
		_upgrade_button.disabled = not CampProgression.can_purchase_upgrade(_selected_id)
	_detail_title.text = L10n.source(str(record.name)) + "："
	_detail_next.visible = level < maximum
	var functional := record.has("description") and not node.building
	_detail_effect.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART if functional else TextServer.AUTOWRAP_OFF
	_detail_effect.size = Vector2(470, 90 if functional else 30)
	_detail_next.position.y = 170 if functional else 106.666667
	_detail_panel.size.y = 270 if functional else 206.666667
	if functional:
		_detail_effect.text = L10n.source(str(record.description))
		match str(record.get("feature", "")):
			"reserve_weapons": _detail_next.text = L10n.text("ui.talent_tree.reserve_progress") % [level, next_level]
			"restock": _detail_next.text = L10n.text("ui.talent_tree.restock_progress") % [level, next_level]
			_: _detail_next.text = L10n.text("ui.talent_tree.unlock_after_purchase")
	_detail_cost.text = L10n.source("已升满") if level >= maximum else L10n.text("ui.talent_tree.cost") % cost
	_detail_cost.position.y = (216 if level < maximum else 180) if functional else (150 if level < maximum else 113.333333)
	_detail_cost.add_theme_color_override("font_color", Color("bd786d") if cost > CampProgression.get_camp_currency() and level < maximum else GOLD)
	_upgrade_button.position = node.position + Vector2(node.size.x + 6, (node.size.y - _upgrade_button.size.y) / 2)
	_upgrade_button.move_to_front()
	_upgrade_tooltip_text.text = L10n.text("ui.talent_tree.maxed") if level >= maximum else L10n.text("ui.talent_tree.upgrade_tooltip") % cost
	# Offer the same purchase inside the fixed detail box; hide it once nothing is left.
	_detail_purchase.visible = level < maximum
	_detail_purchase.disabled = _upgrade_button.disabled or level >= maximum
	_detail_purchase.text = L10n.text("ui.common.buy")
	_detail_purchase.tooltip_text = "" if level >= maximum else L10n.text("ui.talent_tree.upgrade_tooltip") % cost
	_layout_detail_purchase(_detail_cost.position.y)
	if _upgrade_tooltip.visible: _position_upgrade_tooltip()


func _show_upgrade_tooltip() -> void:
	if _dragging or not is_visible_in_tree() or not _upgrade_button.visible: return
	_tooltip_anchor = _upgrade_button
	_refresh_detail()
	_position_upgrade_tooltip()
	_upgrade_tooltip.show()


func _show_release_tooltip(id: String) -> void:
	if _dragging or not is_visible_in_tree() or not _nodes[id].disabled: return
	_tooltip_anchor = _nodes[id]
	_upgrade_tooltip_text.text = L10n.text("ui.character.release_locked")
	_position_upgrade_tooltip()
	_upgrade_tooltip.show()


func _hide_upgrade_tooltip() -> void:
	if _upgrade_tooltip != null: _upgrade_tooltip.hide()


func _position_upgrade_tooltip() -> void:
	_upgrade_tooltip_text.size = _upgrade_tooltip_text.get_minimum_size()
	_upgrade_tooltip.size = _upgrade_tooltip_text.size + Vector2(40, 26.666667)
	var anchor := _tooltip_anchor if is_instance_valid(_tooltip_anchor) else _upgrade_button
	var arrow := anchor.get_global_rect()
	var point := _content.get_global_transform().affine_inverse() * Vector2(arrow.end.x, arrow.position.y)
	point += Vector2(16.666667, 0)
	if point.x + _upgrade_tooltip.size.x > _content.size.x - 13.333333:
		point.x -= _upgrade_tooltip.size.x + arrow.size.x + 33.333333
	_upgrade_tooltip.position = point.clamp(Vector2(13.333333, 13.333333), _content.size - _upgrade_tooltip.size - Vector2(13.333333, 13.333333)).round()


func _upgrade_benefits(record: Dictionary, level: int) -> String:
	if record.has("description"):
		if level == 0: return L10n.text("ui.talent_tree.not_unlocked")
		var description := L10n.source(str(record.description))
		if str(record.id) == "camp_upgrade_reserve_weapons":
			description += L10n.text("ui.talent_tree.reserve_count") % level
		elif str(record.id) == "camp_upgrade_restock":
			description += L10n.text("ui.talent_tree.restock_count") % level
		return description
	return _stat_name(str(record.stat)) + _signed_number(float(record.value_per_level) * level)


func _building_benefits(record: Dictionary, level: int) -> String:
	# Building levels add cumulative bonuses; preview only this node's contribution.
	var stats: Dictionary = {}
	var perks := PackedStringArray()
	var first_tier := false
	var opening_levels := 0
	for level_key in record.get("levels", {}):
		if int(level_key) > level: continue
		for effect in record.levels[level_key]:
			if effect.has("stat"):
				var stat := str(effect.stat)
				stats[stat] = float(stats.get(stat, 0.0)) + float(effect.value)
			else:
				var unlock := str(effect.get("unlock", ""))
				if unlock.begins_with("camp_upgrade_"): first_tier = true
				elif unlock == "run_start_random_relic": perks.append(L10n.text("ui.talent_tree.start_relic"))
				elif unlock == "run_start_level_one" or unlock == "run_start_level_two": opening_levels += 1
				else: perks.append(L10n.source(str(effect.get("name", ""))))
	if opening_levels > 0:
		perks.append(L10n.text("ui.talent_tree.start_levels") % opening_levels)
	var entries := PackedStringArray()
	for stat in stats: entries.append(_stat_name(stat) + _signed_number(float(stats[stat])))
	entries.append_array(perks)
	if entries.is_empty():
		return L10n.text("ui.talent_tree.first_tier_obtained" if first_tier and level <= 1 else "ui.talent_tree.none")
	return L10n.text("ui.talent_tree.benefit_separator").join(entries)


func _signed_number(value: float) -> String:
	return ("+" if value >= 0 else "") + _number(value)


func _stat_name(stat: String) -> String:
	if stat == "shop_offer_count_bonus": return L10n.source("商店选项")
	return L10n.source(StatDefinitions.get_display_name(stat))


func _number(value: float) -> String:
	return str(int(value)) if is_equal_approx(value, roundf(value)) else ("%.2f" % value).trim_suffix("0").trim_suffix("0").trim_suffix(".")


func _purchase_selected() -> void:
	if _selected_id.is_empty(): return
	var node: TalentNodeButton = _nodes[_selected_id]
	if node.disabled: return
	var visible_before := _visible_node_ids()
	var success := false
	if node.building:
		success = CampProgression.upgrade_building(_selected_id) if node.lit else CampProgression.purchase_building_unlock(_selected_id)
	else: success = CampProgression.purchase_upgrade(_selected_id)
	if success: AudioManager.play_ui_sfx("purchase_success")
	_refresh_all()
	if success: _reveal_new_nodes(visible_before)


func _visible_node_ids() -> Dictionary:
	var ids: Dictionary = {}
	for id in _nodes:
		if _nodes[id].visible: ids[id] = true
	return ids


func _reveal_new_nodes(before: Dictionary) -> void:
	# The next node in a chain appears the moment its prerequisite is bought, but
	# it can land above or below the page. Pan just enough to show it instead of
	# leaving the purchase looking like it did nothing.
	var bounds := Rect2()
	var found := false
	var to_content := _content.get_global_transform().affine_inverse()
	for id in _nodes:
		var node: TalentNodeButton = _nodes[id]
		if not node.visible or before.has(id): continue
		var screen := node.get_global_rect()
		var rect := Rect2(to_content * screen.position, screen.size)
		bounds = rect if not found else bounds.merge(rect)
		found = true
	if not found: return
	var safe := Rect2(Vector2(24, 130), _content.size - Vector2(48, 250))
	if safe.intersects(bounds): return
	_pan += safe.get_center() - bounds.get_center()
	_apply_view()


func _on_reset_pressed() -> void:
	CampProgression.reset_upgrade_options_and_refund()
	_refresh_all()


func _bind_main_flow() -> void:
	var current: Node = self
	while current != null:
		if current is GameRoot:
			_main_flow_coordinator = (current as GameRoot).get_main_flow_coordinator()
			break
		current = current.get_parent()
	if _main_flow_coordinator == null and get_tree().current_scene is GameRoot:
		_main_flow_coordinator = (get_tree().current_scene as GameRoot).get_main_flow_coordinator()
	if _main_flow_coordinator != null:
		if not _main_flow_coordinator.mode_changed.is_connected(_on_mode_changed):
			_main_flow_coordinator.mode_changed.connect(_on_mode_changed)
		_on_mode_changed("", _main_flow_coordinator.get_current_mode())


func _on_mode_changed(_previous: String, current: String) -> void:
	if current == MainFlowCoordinator.MODE_TALENTS: show_talents_page()
	else:
		visible = false
		_stop_drag()


func show_talents_page() -> void:
	visible = true
	move_to_front()
	_layout_content()
	_refresh_all()


func _on_back_pressed() -> void:
	if _main_flow_coordinator == null: _bind_main_flow()
	if _main_flow_coordinator != null: _main_flow_coordinator.enter_start_page()
	visible = false
	_stop_drag()
	var game_root := get_tree().current_scene as GameRoot
	if game_root != null:
		var menu := game_root.get_node_or_null("UiRoot/MainMenuUIController") as MainMenuUIController
		if menu != null: menu.show_start_page()
