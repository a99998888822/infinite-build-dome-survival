extends Control
class_name WeaponStrip

signal minimum_height_changed

const WEAPON_SLOT_BUTTON_SCRIPT = preload("res://scripts/ui/weapon_slot_button.gd")
const CAST_MODE_ICON_SCRIPT = preload("res://scripts/ui/weapon_cast_mode_icon.gd")
const WEAPON_DRAG_TYPE := "esc_weapon_reorder"
const ROW_PADDING := 20

@export var slot_size: int = 88
@export var icon_size: int = 72
@export var load_font_size: int = 16
@export var icon_slot_theme: Theme
@export var cast_mode_icon_size: float = WeaponCastModeIcon.ICON_SIZE

class ReorderButton extends Button:
	var direction := 1
	func _draw() -> void:
		var center := (size * 0.5).round()
		var color := Color("666b56") if disabled else Color("dec48a")
		var shadow := Color("10180f")
		if has_theme_color("reorder_color"):
			color = get_theme_color("reorder_hover_color" if is_hovered() else "reorder_color")
			shadow = get_theme_color("reorder_shadow")
		var points := PackedVector2Array([
			center + Vector2(direction * 3, 0),
			center + Vector2(-direction * 3, -4),
			center + Vector2(-direction * 3, 4)])
		# A dark one-pixel edge keeps the small corner mark readable over art.
		draw_polyline(PackedVector2Array([points[0], points[1], points[2], points[0]]), shadow, 2.0)
		draw_colored_polygon(points, color)

var _loadout: WeaponLoadout = null
var _weapon_buttons: Array[Button] = []
var _cast_mode_buttons: Array[WeaponCastModeIcon] = []
var _cast_mode_layer: Control
var _automation_editing_enabled := false
var _reordering_enabled := false
## Reserve weapons and the equip action belong to the inventory on every
## platform; only the cast-policy controls are desktop-only.
var _reserve_editing_enabled := false
var _selected_weapon_id := ""
var _reorder_buttons: Array[Dictionary] = []
var _drag_scroll_remainder := 0.0
var _attachment_editing_enabled: bool = false
var _hovered_weapon_button: WeaponSlotButton = null
var _tooltip_attachment_rows: Array[Dictionary] = []
var _tooltip_weapon_id: String = ""
var _attachment_tooltip: Panel
var _attachment_tooltip_label: Label
var _hovered_attachment_id := ""
var _tooltip_mouse_position := Vector2.ZERO
var _rendered_row_state: Array = []
var _standalone_weapon: WeaponInstance
var _reserve_dialog: Control
var _reserve_choices: VBoxContainer
var _reserve_scroll: ScrollContainer
var _reserve_hint: Label
var _pending_reserve_id := ""
var _load_help: Button
var _load_help_popup: PanelContainer

@onready var weapon_list: HBoxContainer = get_node_or_null("StripPanel/StripMargin/StripBody/WeaponScroll/WeaponList")
@onready var load_label: Label = get_node_or_null("StripPanel/StripMargin/StripBody/LoadLabel")
@onready var weapon_tooltip: PanelContainer = get_node_or_null("WeaponTooltip")
@onready var weapon_tooltip_label: RichTextLabel = get_node_or_null("WeaponTooltip/TooltipMargin/TooltipLabel")


func _ready() -> void:
	L10n.locale_changed.connect(_refresh_weapon_strip)
	if load_label != null:
		load_label.add_theme_font_size_override("font_size", load_font_size)
		_load_help = Button.new()
		_load_help.name = "LoadHelp"
		_load_help.text = "?"
		_load_help.custom_minimum_size = Vector2(32, 32)
		_load_help.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		FinanceUIStyle.bank_button(_load_help)
		load_label.get_parent().add_child(_load_help)
		load_label.get_parent().move_child(_load_help, load_label.get_index())
		_load_help_popup = PanelContainer.new()
		_load_help_popup.add_theme_stylebox_override("panel", FinanceFrameSkin.box("panel", 12))
		GameTooltipLayer.for_owner(self).add_child(_load_help_popup)
		var help_text := Label.new()
		help_text.text = "ui.weapon.load_help"
		FinanceUIStyle.label(help_text, 20, FinanceUIStyle.TEXT)
		_load_help_popup.add_child(help_text)
		_load_help_popup.hide()
		_load_help.pressed.connect(func():
			if MobileProfile.is_mobile(): _show_load_help())
		_load_help.mouse_entered.connect(func():
			if not MobileProfile.is_mobile(): _show_load_help())
		_load_help.mouse_exited.connect(func():
			if not MobileProfile.is_mobile(): _load_help_popup.hide())
	_cast_mode_layer = Control.new()
	_cast_mode_layer.name = "CastModesBelowFrame"
	_cast_mode_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_cast_mode_layer.clip_contents = true
	add_child(_cast_mode_layer)
	resized.connect(_layout_cast_mode_icons, CONNECT_DEFERRED)
	if weapon_list != null:
		weapon_list.minimum_size_changed.connect(func(): minimum_height_changed.emit())
		weapon_list.minimum_size_changed.connect(_layout_row_padding, CONNECT_DEFERRED)
		weapon_list.sort_children.connect(_layout_cast_mode_icons, CONNECT_DEFERRED)
		var scroll := weapon_list.get_parent() as ScrollContainer
		scroll.resized.connect(_layout_cast_mode_icons, CONNECT_DEFERRED)
		scroll.get_h_scroll_bar().value_changed.connect(func(_value: float): _layout_cast_mode_icons.call_deferred())
		scroll.get_h_scroll_bar().visibility_changed.connect(_layout_row_padding, CONNECT_DEFERRED)
		_layout_row_padding.call_deferred()
	if weapon_tooltip != null:
		weapon_tooltip.reparent(GameTooltipLayer.for_owner(self), false)
		weapon_tooltip.mouse_filter = Control.MOUSE_FILTER_IGNORE
		weapon_tooltip.add_theme_stylebox_override("panel", FinanceUIStyle.box("17231c", "98956a", 0))
	if weapon_tooltip_label != null:
		GameTooltipLayer.apply_pixel_text(weapon_tooltip_label)
		weapon_tooltip_label.add_theme_constant_override("line_separation", 4)
	_build_attachment_tooltip()
	visibility_changed.connect(func():
		if not is_visible_in_tree() and _load_help_popup != null: _load_help_popup.hide()
		if not is_visible_in_tree() and _reserve_dialog != null: _reserve_dialog.hide())


func _show_load_help() -> void:
	_load_help_popup.reset_size()
	var point := _load_help.global_position + Vector2(0, _load_help.size.y + 10)
	point.x = clampf(point.x, 12, maxf(12, get_viewport_rect().size.x-_load_help_popup.size.x-12))
	_load_help_popup.position = point
	_load_help_popup.show()


func set_loadout(loadout: WeaponLoadout, allow_attachment_editing: bool = false, allow_automation_editing: bool = false, allow_reordering: bool = false, allow_reserve_editing: bool = false) -> void:
	if loadout != null:
		_standalone_weapon = null
	if _loadout != loadout and is_instance_valid(_loadout):
		if _loadout.loadout_changed.is_connected(_on_loadout_changed):
			_loadout.loadout_changed.disconnect(_on_loadout_changed)
		if _loadout.weapon_attachment_changed.is_connected(_on_weapon_attachment_changed):
			_loadout.weapon_attachment_changed.disconnect(_on_weapon_attachment_changed)
	_loadout = loadout
	_attachment_editing_enabled = allow_attachment_editing
	_automation_editing_enabled = allow_automation_editing
	# Cast-policy editing has always implied the reserve list for the desktop UI.
	_reserve_editing_enabled = allow_reserve_editing or allow_automation_editing
	_reordering_enabled = allow_reordering or allow_automation_editing
	if _loadout != null and not _loadout.weapon_attachment_changed.is_connected(_on_weapon_attachment_changed):
		_loadout.weapon_attachment_changed.connect(_on_weapon_attachment_changed)
	if _loadout != null and not _loadout.loadout_changed.is_connected(_on_loadout_changed):
		_loadout.loadout_changed.connect(_on_loadout_changed)
	_refresh_load_label()
	_refresh_weapon_strip()


func set_standalone_weapon(weapon: WeaponInstance) -> void:
	_standalone_weapon = weapon
	set_loadout(null, false, not MobileProfile.is_mobile())


func _on_loadout_changed() -> void:
	_refresh_load_label()
	_refresh_weapon_strip()


func _make_reorder_button(weapon_id: String, direction: int) -> ReorderButton:
	var arrow := ReorderButton.new()
	arrow.direction = direction
	arrow.name = "MoveLeft" if direction < 0 else "MoveRight"
	arrow.custom_minimum_size = Vector2(14, 14)
	arrow.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT if direction < 0 else Control.PRESET_BOTTOM_RIGHT)
	arrow.offset_top = -14
	arrow.offset_bottom = 0
	arrow.offset_left = 0 if direction < 0 else -14
	arrow.offset_right = 14 if direction < 0 else 0
	arrow.focus_mode = Control.FOCUS_NONE
	arrow.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	arrow.tooltip_text = "向左移动一位" if direction < 0 else "向右移动一位"
	if icon_slot_theme != null:
		arrow.theme = icon_slot_theme
	arrow.add_theme_stylebox_override("normal", StyleBoxEmpty.new())
	for state in ["hover", "pressed"]:
		var feedback := arrow.get_theme_stylebox("reorder_hover") if icon_slot_theme != null else FinanceUIStyle.box("394336", "8c7b4c", 0)
		arrow.add_theme_stylebox_override(state, feedback)
	arrow.pressed.connect(_move_weapon.bind(weapon_id, direction))
	arrow.mouse_entered.connect(_hide_weapon_tooltip)
	return arrow


func _select_weapon(weapon_id: String) -> void:
	_selected_weapon_id = weapon_id


func _move_weapon(weapon_id: String, direction: int) -> void:
	if not _reordering_enabled or _loadout == null: return
	_hide_weapon_tooltip()
	_selected_weapon_id = weapon_id
	if _loadout.move_weapon(weapon_id, direction):
		_reveal_selected_weapon.call_deferred()


func _get_weapon_drag_data(_at_position: Vector2, button: WeaponSlotButton) -> Variant:
	if not _reordering_enabled or _loadout == null or _weapon_buttons.size() < 2:
		return null
	if button.weapon == null or not _loadout.has_weapon(button.weapon.weapon_id):
		return null
	_hide_weapon_tooltip()
	_select_weapon(button.weapon.weapon_id)
	var preview := Control.new()
	preview.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var art := TextureRect.new()
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	art.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	art.size = Vector2(36, 36)
	art.position = -art.size * 0.5
	var icon_path := str(button.weapon.weapon_data.get("icon", ""))
	if not icon_path.is_empty() and ResourceLoader.exists(icon_path):
		art.texture = ItemIconArt.texture_for(load(icon_path) as Texture2D, 36.0)
	preview.add_child(art)
	button.set_drag_preview(preview)
	return {"type": WEAPON_DRAG_TYPE, "loadout": _loadout, "weapon_id": button.weapon.weapon_id}


func _is_weapon_drag_data(data: Variant) -> bool:
	return _reordering_enabled and _loadout != null and data is Dictionary \
		and data.get("type") == WEAPON_DRAG_TYPE and data.get("loadout") == _loadout \
		and _loadout.has_weapon(str(data.get("weapon_id", "")))


func _can_drop_weapon(_at_position: Vector2, data: Variant, button: WeaponSlotButton) -> bool:
	return is_visible_in_tree() and _is_weapon_drag_data(data) and button.weapon != null \
		and button.weapon.weapon_id != str(data.get("weapon_id", "")) \
		and _loadout.weapon_instances.has(button.weapon)


func _drop_weapon(at_position: Vector2, data: Variant, button: WeaponSlotButton) -> void:
	if not _can_drop_weapon(at_position, data, button): return
	_selected_weapon_id = str(data.weapon_id)
	_hide_weapon_tooltip()
	if _loadout.move_weapon_to_index(_selected_weapon_id, _loadout.weapon_instances.find(button.weapon)):
		_reveal_selected_weapon.call_deferred()


func _scroll_during_weapon_drag(delta: float) -> void:
	if not is_visible_in_tree() or not get_viewport().gui_is_dragging() \
		or not _is_weapon_drag_data(get_viewport().gui_get_drag_data()):
		_drag_scroll_remainder = 0.0
		return
	var scroll := weapon_list.get_parent() as ScrollContainer
	var rect := scroll.get_global_rect()
	var direction := 0
	if rect.has_point(_tooltip_mouse_position):
		if _tooltip_mouse_position.x < rect.position.x + 20: direction = -1
		elif _tooltip_mouse_position.x > rect.end.x - 20: direction = 1
	if direction == 0:
		_drag_scroll_remainder = 0.0
		return
	_drag_scroll_remainder += direction * 220.0 * delta
	var pixels := int(_drag_scroll_remainder)
	_drag_scroll_remainder -= pixels
	scroll.scroll_horizontal += pixels


func _reveal_selected_weapon() -> void:
	# Rebuilt nested containers need their final positions before scrolling.
	await get_tree().process_frame
	if weapon_list == null: return
	for button in _weapon_buttons:
		if (button as WeaponSlotButton).weapon.weapon_id == _selected_weapon_id:
			var scroll := weapon_list.get_parent() as ScrollContainer
			scroll.ensure_control_visible(button.get_parent() as Control)
			# ensure_control_visible also adds a vertical scroll margin.
			# This is a single horizontal row; retain its original baseline.
			scroll.scroll_vertical = 0
	_layout_cast_mode_icons()


func _refresh_load_label() -> void:
	if load_label == null:
		return
	if _loadout == null:
		load_label.text = "ui.weapon.load_empty" if _standalone_weapon == null else L10n.text("ui.weapon.load") % [
			_standalone_weapon.get_load_cost(), int(_standalone_weapon.owner_player.get_stat("load_capacity"))]
		return
	load_label.text = L10n.text("ui.weapon.load") % [_loadout.get_total_load_cost(), _loadout.get_load_capacity()]
	if _reserve_editing_enabled and _loadout.reserve_capacity > 0:
		load_label.text += "\n" + L10n.text("ui.reserve.slots") % [_loadout.reserve_weapons.size(), _loadout.reserve_capacity]


func _refresh_weapon_strip() -> void:
	_hide_weapon_tooltip()
	if weapon_list == null:
		return
	var weapons: Array[WeaponInstance] = []
	if _loadout != null:
		weapons = _loadout.get_owned_weapons() if _reserve_editing_enabled else _loadout.get_weapon_instances()
	elif _standalone_weapon != null:
		weapons.append(_standalone_weapon)
	# The buttons hold live WeaponInstances. Stats/attachments and cast policy
	# can change without rebuilding the row; identity, order and layout cannot.
	var row_state: Array = [slot_size, icon_size, icon_slot_theme, cast_mode_icon_size,
		_attachment_editing_enabled, _automation_editing_enabled, _reordering_enabled,
		_reserve_editing_enabled]
	for weapon in weapons:
		row_state.append([weapon, str(weapon.weapon_data.get("icon", "")), _loadout == null or _loadout.is_weapon_equipped(weapon.weapon_id)])
	if row_state == _rendered_row_state:
		for mode in _cast_mode_buttons:
			mode.sync_policy()
		return
	_rendered_row_state = row_state
	if weapon_list != null:
		for child in weapon_list.get_children():
			weapon_list.remove_child(child)
			child.queue_free()
	_weapon_buttons.clear()
	_reorder_buttons.clear()
	for mode in _cast_mode_buttons:
		_cast_mode_layer.remove_child(mode)
		mode.queue_free()
	_cast_mode_buttons.clear()
	if _loadout != null and not _loadout.has_weapon(_selected_weapon_id):
		_selected_weapon_id = "" if _loadout.weapon_instances.is_empty() else _loadout.weapon_instances[0].weapon_id
	for index in weapons.size():
		var weapon := weapons[index]
		var equipped := _loadout == null or _loadout.is_weapon_equipped(weapon.weapon_id)
		var button := WEAPON_SLOT_BUTTON_SCRIPT.new() as WeaponSlotButton
		if button == null:
			continue
		button.configure(weapon, _attachment_editing_enabled)
		button.custom_minimum_size = Vector2.ONE * slot_size
		button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		button.flat = true
		if icon_slot_theme != null:
			button.theme = icon_slot_theme
			button.flat = false
		button.text = ""
		button.tooltip_text = ""
		if get_parent() is EscOverlay:
			var weight := Label.new()
			weight.name = "WeaponLoadCost"
			weight.text = str(weapon.get_load_cost())
			weight.mouse_filter = Control.MOUSE_FILTER_IGNORE
			weight.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
			weight.offset_top = -30
			weight.offset_bottom = -5
			weight.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			FinanceUIStyle.label(weight, 20, FinanceUIStyle.TEXT)
			weight.add_theme_color_override("font_outline_color", Color("10141b"))
			weight.add_theme_constant_override("outline_size", 5)
			button.add_child(weight)
		var icon_path := str(weapon.weapon_data.get("icon", ""))
		if not icon_path.is_empty() and ResourceLoader.exists(icon_path):
			var texture := load(icon_path)
			if texture is Texture2D:
				if not equipped: texture = TalentNodeButton._grayscale(texture)
				button.icon = texture
				button.expand_icon = true
				button.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
				button.add_theme_constant_override("icon_max_width", icon_size)
				ItemIconArt.bind_button(button, texture, 32.0)
		if _attachment_editing_enabled and not button.item_drop_requested.is_connected(_on_item_drop_requested):
			button.item_drop_requested.connect(_on_item_drop_requested)
		if _loadout != null and _reordering_enabled and equipped:
			button.set_drag_forwarding(_get_weapon_drag_data.bind(button), _can_drop_weapon.bind(button), _drop_weapon.bind(button))
			var group := MarginContainer.new()
			group.name = "Weapon_" + weapon.weapon_id
			group.custom_minimum_size = Vector2.ONE * slot_size
			group.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			group.mouse_filter = Control.MOUSE_FILTER_IGNORE
			weapon_list.add_child(group)
			group.add_child(button)
			button.resized.connect(_layout_cast_mode_icons, CONNECT_DEFERRED)
			var arrows := {"left": null, "right": null}
			if index > 0:
				arrows.left = _make_reorder_button(weapon.weapon_id, -1)
				button.add_child(arrows.left)
			if index < _loadout.weapon_instances.size() - 1:
				arrows.right = _make_reorder_button(weapon.weapon_id, 1)
				button.add_child(arrows.right)
			_reorder_buttons.append(arrows)
			if icon_slot_theme == null:
				button.add_theme_stylebox_override("normal", StyleBoxEmpty.new())
			button.pressed.connect(_select_weapon.bind(weapon.weapon_id))
		else:
			weapon_list.add_child(button)
		if not equipped and _reserve_editing_enabled:
			var equip_label := Label.new()
			equip_label.name = "EquipWeaponLabel"
			equip_label.text = "ui.reserve.equip"
			equip_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			equip_label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
			equip_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			equip_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			equip_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
			# A phone slot is 88 px wide, so the four-character action has to fit on
			# one line instead of breaking across two or bleeding over the frame.
			FinanceUIStyle.label(equip_label, 14 if MobileProfile.is_mobile() else 20, FinanceUIStyle.TEXT)
			if MobileProfile.is_mobile():
				equip_label.autowrap_mode = TextServer.AUTOWRAP_OFF
			equip_label.add_theme_constant_override("outline_size", 6)
			equip_label.add_theme_color_override("font_outline_color", Color("111816"))
			button.add_child(equip_label)
			button.pressed.connect(_equip_reserve.bind(weapon.weapon_id))
		if _automation_editing_enabled and equipped and not MobileProfile.is_mobile():
			var mode := CAST_MODE_ICON_SCRIPT.new() as WeaponCastModeIcon
			mode.icon_extent = cast_mode_icon_size
			mode.theme = icon_slot_theme
			var panel_style: StyleBox = get_node("StripPanel").get_theme_stylebox("panel")
			var frame_color: Color = panel_style.bg_color if panel_style is StyleBoxFlat else Color("05080a")
			mode.configure(weapon, true, frame_color)
			_cast_mode_layer.add_child(mode)
			mode.mouse_entered.connect(_hide_weapon_tooltip)
			_cast_mode_buttons.append(mode)
		button.mouse_entered.connect(_show_weapon_tooltip.bind(weapon, button))
		_weapon_buttons.append(button)
	_layout_cast_mode_icons.call_deferred()


func _equip_reserve(weapon_id: String) -> void:
	if _loadout == null: return
	_hide_weapon_tooltip()
	if _loadout.equip_reserve_weapon(weapon_id): return
	if not _loadout.reserve_weapons.has(_loadout.get_weapon_instance(weapon_id)): return
	_pending_reserve_id = weapon_id
	if _reserve_dialog == null: _build_reserve_dialog()
	_reserve_scroll.custom_minimum_size.y = minf(64 * _loadout.weapon_instances.size(), minf(360, get_viewport_rect().size.y - 200))
	for child in _reserve_choices.get_children():
		_reserve_choices.remove_child(child)
		child.queue_free()
	var any_blocked := false
	for weapon in _loadout.weapon_instances:
		var choice := Button.new()
		choice.text = L10n.text("ui.reserve.choice") % [L10n.source(str(weapon.weapon_data.display_name)), weapon.get_load_cost()]
		choice.icon = FinanceUIStyle.item_icon(str(weapon.weapon_data.get("icon", "")), "weapons", weapon.weapon_id)
		choice.expand_icon = true
		choice.add_theme_constant_override("icon_max_width", 40)
		choice.custom_minimum_size.y = 60
		FinanceUIStyle.bank_button(choice)
		choice.disabled = not _loadout.can_equip_reserve(weapon_id, weapon.weapon_id)
		if choice.disabled:
			any_blocked = true
			choice.tooltip_text = "ui.reserve.no_room"
			# The shared bank skin ships no disabled art, so dim the whole row:
			# on a touch screen this is the only cue that the row cannot be used.
			choice.modulate = Color(1, 1, 1, 0.45)
		choice.pressed.connect(_replace_reserve.bind(weapon.weapon_id))
		_reserve_choices.add_child(choice)
	if _reserve_hint != null:
		_reserve_hint.visible = any_blocked
	_reserve_dialog.show()


func _replace_reserve(replace_id: String) -> void:
	if _loadout.equip_reserve_weapon(_pending_reserve_id, replace_id):
		_reserve_dialog.hide()
	else:
		_equip_reserve(_pending_reserve_id)


func _build_reserve_dialog() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 45
	add_child(layer)
	_reserve_dialog = Control.new()
	_reserve_dialog.name = "ReserveWeaponDialog"
	_reserve_dialog.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	layer.add_child(_reserve_dialog)
	var backdrop := ColorRect.new()
	backdrop.color = Color(0.02, 0.03, 0.02, 0.8)
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_reserve_dialog.add_child(backdrop)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_reserve_dialog.add_child(center)
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", FinanceFrameSkin.box("panel", 20))
	center.add_child(panel)
	var column := VBoxContainer.new()
	column.custom_minimum_size.x = minf(480, get_viewport_rect().size.x - 80)
	column.add_theme_constant_override("separation", 16)
	panel.add_child(column)
	var title := Label.new()
	title.text = "ui.reserve.replace"
	FinanceUIStyle.label(title, 27)
	column.add_child(title)
	var scroll := ScrollContainer.new()
	_reserve_scroll = scroll
	column.add_child(scroll)
	_reserve_choices = VBoxContainer.new()
	_reserve_choices.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_reserve_choices)
	# A phone has no hover tooltip, so a swap blocked by load capacity has to
	# explain itself in the dialog body instead of only in a tooltip.
	_reserve_hint = Label.new()
	_reserve_hint.name = "ReserveLoadHint"
	_reserve_hint.text = "ui.reserve.no_room"
	_reserve_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_reserve_hint.visible = false
	FinanceUIStyle.label(_reserve_hint, 18, FinanceUIStyle.MUTED)
	column.add_child(_reserve_hint)
	var cancel := Button.new()
	cancel.text = "ui.common.cancel"
	FinanceUIStyle.bank_button(cancel)
	cancel.pressed.connect(func(): _reserve_dialog.hide())
	column.add_child(cancel)


func get_required_height() -> float:
	if weapon_list == null: return float(slot_size)
	var panel := get_node("StripPanel") as PanelContainer
	var row_height := maxf(float(slot_size), weapon_list.get_combined_minimum_size().y)
	return maxf(row_height, load_label.get_combined_minimum_size().y) \
		+ ROW_PADDING * 2 \
		+ panel.get_theme_stylebox("panel").get_minimum_size().y


func _layout_row_padding() -> void:
	var scroll := weapon_list.get_parent() as ScrollContainer
	var bar := scroll.get_h_scroll_bar()
	var margin := get_node("StripPanel/StripMargin") as MarginContainer
	# Keep the weapon slots centered in the frame. The scrollbar occupies the
	# lower padding instead of shifting the row upward when it becomes visible.
	for side: String in ["left", "top", "right", "bottom"]:
		var padding := ROW_PADDING
		if side == "bottom" and bar.visible:
			padding -= ceili(bar.get_combined_minimum_size().y)
		var key := "margin_" + side
		if margin.get_theme_constant(key) != padding:
			margin.add_theme_constant_override(key, padding)


func _layout_cast_mode_icons() -> void:
	if _cast_mode_layer == null or weapon_list == null: return
	_cast_mode_layer.visible = not MobileProfile.is_mobile() and _automation_editing_enabled and not _cast_mode_buttons.is_empty()
	var scroll := weapon_list.get_parent() as ScrollContainer
	var panel := get_node("StripPanel") as Control
	# Center the glyph on the bottom border without changing the original frame.
	# Clip only horizontally to the visible weapon row, and follow its scrolling.
	_cast_mode_layer.position = Vector2(scroll.global_position.x - global_position.x, panel.position.y + panel.size.y - 1 - cast_mode_icon_size * 0.5)
	_cast_mode_layer.size = Vector2(scroll.size.x, cast_mode_icon_size)
	for i in _cast_mode_buttons.size():
		var mode := _cast_mode_buttons[i]
		mode.size = Vector2(maxf(28, cast_mode_icon_size + 8), cast_mode_icon_size)
		mode.position = Vector2(roundf(_weapon_buttons[i].get_global_rect().get_center().x - _cast_mode_layer.global_position.x - mode.size.x * 0.5), 0)


func _on_item_drop_requested(weapon_id: String, item_instance_id: String) -> void:
	if not _attachment_editing_enabled or _loadout == null:
		return
	if _loadout.request_manual_attachment(weapon_id, item_instance_id):
		_refresh_weapon_strip()


func _on_weapon_attachment_changed(weapon_id: String, _item_instance_id: String) -> void:
	var should_restore_tooltip := weapon_tooltip != null and weapon_tooltip.visible and _tooltip_weapon_id == weapon_id
	var preserved_tooltip_position := weapon_tooltip.global_position if should_restore_tooltip else Vector2.ZERO
	_refresh_weapon_strip()
	if should_restore_tooltip:
		call_deferred("_restore_weapon_tooltip", weapon_id, preserved_tooltip_position)


func _restore_weapon_tooltip(weapon_id: String, preserved_position: Vector2) -> void:
	if _loadout == null:
		return
	var weapon := _loadout.get_weapon_instance(weapon_id)
	if weapon == null:
		return
	for button in _weapon_buttons:
		var weapon_button := button as WeaponSlotButton
		if weapon_button != null and weapon_button.weapon != null and weapon_button.weapon.weapon_id == weapon_id:
			_show_weapon_tooltip(weapon, weapon_button, preserved_position, true)
			return


func _process(delta: float) -> void:
	_scroll_during_weapon_drag(delta)
	if weapon_tooltip == null or not weapon_tooltip.visible:
		return
	var mouse_position := _tooltip_mouse_position
	var over_weapon := _hovered_weapon_button != null and is_instance_valid(_hovered_weapon_button) and _hovered_weapon_button.get_global_rect().has_point(mouse_position)
	var over_tooltip := weapon_tooltip.get_global_rect().has_point(mouse_position)
	if not over_weapon and not over_tooltip:
		_hide_weapon_tooltip()
		return
	_update_attachment_tooltip(mouse_position)


func _show_weapon_tooltip(weapon: WeaponInstance, anchor_button: Button, preserved_position: Vector2 = Vector2.ZERO, keep_position: bool = false) -> void:
	if _reserve_dialog != null and _reserve_dialog.visible: return
	if get_viewport().gui_is_dragging(): return
	if weapon_tooltip == null or weapon_tooltip_label == null or weapon == null:
		return
	_hide_weapon_tooltip()
	_hovered_weapon_button = anchor_button as WeaponSlotButton
	_tooltip_weapon_id = weapon.weapon_id
	weapon_tooltip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	weapon_tooltip_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var attached_items := weapon.get_attached_item_instances()
	weapon_tooltip_label.text = weapon.build_full_stats_text()
	weapon_tooltip.visible = true
	weapon_tooltip.reset_size()
	if not attached_items.is_empty():
		for slot_index in range(attached_items.size()):
			var item_instance_id := str(attached_items[slot_index].get("item_instance_id", ""))
			if not item_instance_id.is_empty():
				_tooltip_attachment_rows.append({
					"item_instance_id": item_instance_id,
					"slot_index": slot_index,
					"item": attached_items[slot_index],
				})
		_update_tooltip_attachment_rows()
		call_deferred("_update_tooltip_attachment_rows")
	if keep_position:
		weapon_tooltip.global_position = preserved_position.round()
		return
	var viewport_rect := get_viewport_rect()
	var target := Vector2.ZERO
	if anchor_button != null:
		# The tooltip lives on an unscaled canvas layer; use the displayed bounds.
		var anchor_rect := anchor_button.get_global_rect()
		target = Vector2(anchor_rect.position.x, anchor_rect.end.y - 2)
		if _automation_editing_enabled and not _attachment_editing_enabled:
			# Reward details start below the cast controls so every button stays usable.
			target.y = maxf(target.y, _cast_mode_layer.get_global_rect().end.y + 2)
		elif _automation_editing_enabled:
			# Keep the mode button clear, and keep an unbroken path into item details.
			target = Vector2(anchor_rect.end.x - 2, anchor_rect.position.y)
			if target.x + weapon_tooltip.size.x > viewport_rect.size.x:
				target.x = maxf(0, anchor_button.global_position.x - weapon_tooltip.size.x + 2)
	if target.x + weapon_tooltip.size.x > viewport_rect.size.x:
		target.x = maxf(viewport_rect.size.x - weapon_tooltip.size.x - 8, 0)
	if target.y + weapon_tooltip.size.y > viewport_rect.size.y and anchor_button != null:
		target.y = maxf(anchor_button.global_position.y - weapon_tooltip.size.y + 2, 0)
	weapon_tooltip.global_position = target.round()


func _update_tooltip_attachment_rows() -> void:
	if weapon_tooltip_label == null:
		return
	var face := weapon_tooltip_label.get_theme_font("normal_font")
	var font_size := weapon_tooltip_label.get_theme_font_size("normal_font_size")
	var header_width := face.get_string_size(L10n.text("ui.common.enchantments") + WeaponInstance.ATTACHMENT_ICON_GAP, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	var gap_width := face.get_string_size(WeaponInstance.ATTACHMENT_ICON_GAP, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	var row_y := weapon_tooltip_label.get_paragraph_offset(weapon_tooltip_label.get_paragraph_count() - 1)
	for attachment_row in _tooltip_attachment_rows:
		var slot_index := int(attachment_row.get("slot_index", 0))
		attachment_row["rect"] = Rect2(
			Vector2(header_width + slot_index * (WeaponInstance.ATTACHMENT_ICON_SIZE + gap_width), row_y),
			Vector2.ONE * WeaponInstance.ATTACHMENT_ICON_SIZE
		)


func _build_attachment_tooltip() -> void:
	_attachment_tooltip = Panel.new()
	_attachment_tooltip.name = "AttachmentTooltip"
	_attachment_tooltip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_attachment_tooltip.z_index = 4096
	_attachment_tooltip.add_theme_stylebox_override("panel", FinanceUIStyle.box("17231c", "98956a", 0))
	_attachment_tooltip_label = Label.new()
	_attachment_tooltip_label.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_attachment_tooltip_label.position = Vector2(10, 8)
	_attachment_tooltip_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_attachment_tooltip_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_attachment_tooltip_label.add_theme_color_override("font_color", Color("ffffff"))
	if weapon_tooltip_label != null:
		_attachment_tooltip_label.add_theme_font_override("font", weapon_tooltip_label.get_theme_font("normal_font"))
		_attachment_tooltip_label.add_theme_font_size_override("font_size", weapon_tooltip_label.get_theme_font_size("normal_font_size"))
	_attachment_tooltip.add_child(_attachment_tooltip_label)
	GameTooltipLayer.for_owner(self).add_child(_attachment_tooltip)
	_attachment_tooltip.hide()


func _update_attachment_tooltip(mouse_position: Vector2) -> void:
	if weapon_tooltip_label == null:
		return
	var local_mouse := mouse_position - weapon_tooltip_label.global_position
	for row in _tooltip_attachment_rows:
		var rect: Rect2 = row.get("rect", Rect2())
		if rect.has_point(local_mouse):
			var item_id := str(row.get("item_instance_id", ""))
			if _hovered_attachment_id != item_id or not _attachment_tooltip.visible:
				_hovered_attachment_id = item_id
				_show_attachment_tooltip(row.get("item", {}), rect)
			return
	_hide_attachment_tooltip()


func _show_attachment_tooltip(item: Dictionary, icon_rect: Rect2) -> void:
	var base := DataRegistry.get_record("augmentations", str(item.get("base_item_id", "")))
	var title := L10n.source(str(item.get("display_name", base.get("display_name", L10n.text("ui.common.enchantments")))))
	var description := L10n.source(str(item.get("description", base.get("description", ""))))
	var text := title + ("\n" + description if not description.is_empty() else "")
	var viewport_size := get_viewport_rect().size
	var width := minf(280.0, viewport_size.x - 40.0)
	var paragraph := TextParagraph.new()
	paragraph.width = width
	paragraph.break_flags = TextServer.BREAK_MANDATORY | TextServer.BREAK_WORD_BOUND | TextServer.BREAK_ADAPTIVE
	paragraph.add_string(text, _attachment_tooltip_label.get_theme_font("font"), _attachment_tooltip_label.get_theme_font_size("font_size"))
	var height := paragraph.get_size().y + maxf(0, paragraph.get_line_count() - 1) * _attachment_tooltip_label.get_theme_constant("line_spacing")
	_attachment_tooltip_label.text = text
	_attachment_tooltip_label.size = Vector2(width, height)
	_attachment_tooltip.size = Vector2(width + 20, height + 16)
	var weapon_rect := weapon_tooltip.get_global_rect()
	var point := Vector2(weapon_rect.end.x + 8, weapon_tooltip_label.global_position.y + icon_rect.position.y)
	if point.x + _attachment_tooltip.size.x > viewport_size.x - 8:
		point.x = weapon_rect.position.x - _attachment_tooltip.size.x - 8
		if point.x < 8:
			point.x = weapon_rect.position.x
			point.y = weapon_rect.end.y + 8
			if point.y + _attachment_tooltip.size.y > viewport_size.y - 8:
				point.y = weapon_tooltip_label.global_position.y + icon_rect.position.y - _attachment_tooltip.size.y - 8
	point.x = clampf(point.x, 8, maxf(8, viewport_size.x - _attachment_tooltip.size.x - 8))
	point.y = clampf(point.y, 8, maxf(8, viewport_size.y - _attachment_tooltip.size.y - 8))
	_attachment_tooltip.position = point.round()
	_attachment_tooltip.show()


func _hide_attachment_tooltip() -> void:
	_hovered_attachment_id = ""
	if _attachment_tooltip != null:
		_attachment_tooltip.hide()


func _input(event: InputEvent) -> void:
	if _load_help_popup != null and _load_help_popup.visible:
		if (event is InputEventScreenTouch and event.pressed) or (event is InputEventMouseButton and event.pressed):
			if not _load_help.get_global_rect().has_point(event.position): _load_help_popup.hide()
	if _reserve_dialog != null and _reserve_dialog.visible and event.is_action_pressed("ui_cancel"):
		_reserve_dialog.hide()
		get_viewport().set_input_as_handled()
		return
	if event is InputEventMouse:
		# Use the same viewport coordinates as the rendered tooltip layer.
		_tooltip_mouse_position = event.position
	if weapon_tooltip == null or not weapon_tooltip.visible:
		return
	if not (event is InputEventMouseButton):
		return
	var mouse_event := event as InputEventMouseButton
	if mouse_event.button_index != MOUSE_BUTTON_RIGHT or not mouse_event.pressed:
		return
	if not weapon_tooltip.get_global_rect().has_point(mouse_event.position):
		return
	print("[WeaponStrip] tooltip right-click: editable=%s rows=%d" % [_attachment_editing_enabled, _tooltip_attachment_rows.size()])
	if not _attachment_editing_enabled or weapon_tooltip_label == null:
		return
	var local_mouse_position := mouse_event.position - weapon_tooltip_label.global_position
	for attachment_row in _tooltip_attachment_rows:
		var row_rect: Rect2 = attachment_row.get("rect", Rect2())
		if row_rect.has_point(local_mouse_position):
			_detach_tooltip_attachment(_tooltip_weapon_id, str(attachment_row.get("item_instance_id", "")))
			return


func _detach_tooltip_attachment(weapon_id: String, item_instance_id: String) -> void:
	print("[WeaponStrip] detach request: weapon=%s item=%s editable=%s has_loadout=%s" % [weapon_id, item_instance_id, _attachment_editing_enabled, _loadout != null])
	if not _attachment_editing_enabled or _loadout == null:
		print("[WeaponStrip] detach rejected before loadout call.")
		return
	var detached := _loadout.request_manual_detachment(weapon_id, item_instance_id)
	if detached.is_empty():
		print("[WeaponStrip] detach failed: loadout returned no item.")
		return
	print("[WeaponStrip] detach succeeded: item=%s" % str(detached.get("item_instance_id", "")))
	get_viewport().set_input_as_handled()


func _hide_weapon_tooltip() -> void:
	_hide_attachment_tooltip()
	_tooltip_attachment_rows.clear()
	_tooltip_weapon_id = ""
	if weapon_tooltip != null:
		weapon_tooltip.visible = false
		weapon_tooltip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hovered_weapon_button = null
