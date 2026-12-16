extends Button
class_name WeaponSlotButton

signal item_drop_requested(weapon_id: String, item_instance_id: String)

var weapon: WeaponInstance = null
var attachment_editing_enabled: bool = false


func configure(next_weapon: WeaponInstance, allow_attachment_editing: bool) -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	weapon = next_weapon
	attachment_editing_enabled = allow_attachment_editing
	custom_minimum_size = Vector2(142.0, 50.0)
	focus_mode = Control.FOCUS_NONE
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	flat = false
	_refresh_text()


func set_attachment_editing_enabled(enabled: bool) -> void:
	attachment_editing_enabled = enabled


func _refresh_text() -> void:
	# Both hosts render weapon details in their own rich-text HUD.
	tooltip_text = ""
	if weapon == null:
		text = ""
		return
	var weapon_name := L10n.source(str(weapon.weapon_data.get("display_name", weapon.weapon_id)))
	if weapon is ProgramBow or weapon is ProgramDagger:
		weapon_name = weapon.name_text()
	var slot_count := weapon.get_attachment_slot_count()
	if slot_count <= 0:
		text = weapon_name
		return
	var attached_count := weapon.get_attached_item_instances().size()
	text = L10n.text("ui.weapon.tooltip.enchantment_slots") % [weapon_name, attached_count, slot_count]


func _can_drop_data(_at_position: Vector2, data: Variant) -> bool:
	if not attachment_editing_enabled or weapon == null:
		return false
	if not (data is Dictionary):
		return false
	if str(data.get("type", "")) != "augmentation_item":
		return false
	return weapon.has_available_attachment_slot()


func _drop_data(_at_position: Vector2, data: Variant) -> void:
	if not _can_drop_data(Vector2.ZERO, data):
		return
	item_drop_requested.emit(weapon.weapon_id, str(data.get("item_instance_id", "")))
