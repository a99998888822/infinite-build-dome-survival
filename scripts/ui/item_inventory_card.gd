extends Button
class_name ItemInventoryCard

const RARITY_COLORS: Dictionary = {
	"common": Color(0.70, 0.74, 0.78, 1.0),
	"uncommon": Color(0.35, 0.92, 0.45, 1.0),
	"rare": Color(0.35, 0.62, 1.0, 1.0),
	"epic": Color(0.72, 0.42, 1.0, 1.0),
	"mythic": Color(1.0, 0.58, 0.22, 1.0),
	"legendary": Color(1.0, 0.24, 0.22, 1.0),
}
const RARITY_LABELS: Dictionary = {
	"common": "普通",
	"uncommon": "优秀",
	"rare": "稀有",
	"epic": "史诗",
	"mythic": "神话",
	"legendary": "传说",
}
const RARITY_COLOR_CODES: Dictionary = {
	"common": "#B3BDC7",
	"uncommon": "#59EB73",
	"rare": "#599EFF",
	"epic": "#B86BFF",
	"mythic": "#FF9438",
	"legendary": "#FF5C54",
}
const CATEGORY_LABELS: Dictionary = {
	"enchantment_scroll": "附魔卷轴",
	"wizard_scroll": "术士卷轴",
}
const ENCHANTMENT_TYPE_LABELS := {"buff": "增益", "spell": "法术", "element": "元素"}
const EFFECT_LABELS: Dictionary = {
	"radial": "环射",
	"orbit": "环绕",
	"giant": "巨弹",
	"guard": "格挡",
	"satellite": "卫星",
	"fire": "火焰",
	"water": "水",
	"explosion": "震荡",
	"lightning": "电火花",
	"electric_spark": "落雷",
	"ice": "冰冻",
	"wind": "风刃",
	"tornado": "龙卷",
	"light_sword": "光辉剑",
	"black_hole": "黑洞",
	"split": "分裂",
	"pierce": "穿透",
	"bounce": "弹跳",
	"might": "巨力",
	"wisdom": "智慧",
	"multishot": "多投",
	"domain": "领域",
	"precision": "会心",
	"lethality": "致命",
	"haste": "迅捷",
}
const TOOLTIP_LABEL_COLOR := "#C7D3E4"
const TOOLTIP_VALUE_COLOR := "#BFD8FF"
const MODIFIER_LABELS: Dictionary = {
	"damage": "伤害",
	"burn_duration": "燃烧时间",
	"burn_tick_damage": "燃烧伤害",
	"wet_duration": "打湿时间",
	"wet_slow_multiplier": "打湿移速倍率",
	"damage_multiplier": "范围伤害倍率",
	"freeze_duration": "冻结时间",
	"glow_multiplier": "辉光强度",
	"particle_rate": "粒子发射",
	"count_multiplier": "粒子数量",
	"radius": "爆炸范围",
	"patch_duration": "火焰池持续时间",
	"chain_count": "连续传递",
	"jump_radius": "连锁范围",
	"detonate_burning": "燃烧引爆",
	"child_count": "分裂数量",
	"spread_angle": "分裂角度",
	"extra_target_hits": "额外命中",
	"knockback_speed": "击退力度",
	"knockback_duration": "击退时间",
	"field_radius_multiplier": "场地扩张",
	"wet_propagation_radius": "打湿传播范围",
	"wet_propagation_limit": "打湿传播数量",
}
const INVENTORY_ICON_SIZE: Vector2 = Vector2(48.0, 48.0)
const INVENTORY_ICON_MAX_WIDTH: int = 44

signal item_tooltip_requested(anchor_card: ItemInventoryCard, bbcode_text: String)
signal item_tooltip_hidden

var item_instance: Dictionary = {}
var drag_enabled: bool = true


func _ready() -> void:
	mouse_entered.connect(_on_mouse_entered)
	mouse_exited.connect(_on_mouse_exited)


func configure(next_item: Dictionary, allow_drag: bool = true) -> void:
	item_instance = next_item.duplicate(true)
	drag_enabled = allow_drag
	custom_minimum_size = INVENTORY_ICON_SIZE
	size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	size_flags_vertical = Control.SIZE_SHRINK_CENTER
	size = INVENTORY_ICON_SIZE
	focus_mode = Control.FOCUS_NONE
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if drag_enabled else Control.CURSOR_ARROW
	flat = false
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_update_icon(str(item_instance.get("icon", "")))
	text = ""
	tooltip_text = ""


func _update_icon(icon_path: String) -> void:
	icon = null
	if icon_path.is_empty() or not ResourceLoader.exists(icon_path):
		return
	var resource := load(icon_path)
	if not resource is Texture2D:
		return
	icon = resource as Texture2D
	var is_augmentation := icon_path.get_base_dir() == "res://assets/ui/icons/augmentations"
	# Native 32px inventory art must not shrink with theme padding.
	expand_icon = not is_augmentation
	icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_theme_constant_override("icon_max_width", 32 if is_augmentation else INVENTORY_ICON_MAX_WIDTH)


func _get_drag_data(_position: Vector2) -> Variant:
	if not drag_enabled or item_instance.is_empty():
		return null
	var preview := TextureRect.new()
	var icon_path := str(item_instance.get("icon", ""))
	if not icon_path.is_empty() and ResourceLoader.exists(icon_path):
		var resource := load(icon_path)
		if resource is Texture2D:
			preview.texture = resource as Texture2D
	preview.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	preview.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	var is_augmentation := icon_path.get_base_dir() == "res://assets/ui/icons/augmentations"
	var preview_size := Vector2(32, 32) if is_augmentation else INVENTORY_ICON_SIZE
	# Set the intended minimum once; shrinking a cached 48px minimum can clamp size.
	preview.custom_minimum_size = preview_size
	preview.size = preview_size
	preview.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	preview.mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_drag_preview(preview)
	return {
		"type": "augmentation_item",
		"item_instance_id": str(item_instance.get("item_instance_id", "")),
	}


func _append_rolled_parameter_lines(lines: Array[String]) -> void:
	var rolled_parameters: Variant = item_instance.get("rolled_parameters", {})
	if not (rolled_parameters is Dictionary) or rolled_parameters.is_empty():
		rolled_parameters = item_instance.get("effect_parameters", {})
	if not (rolled_parameters is Dictionary):
		return
	match str(item_instance.get("base_item_id", "")):
		ProgramPlan.LIGHTNING:
			if rolled_parameters.has("chain_damage"):
				lines.append("本卡雷伤倍率 %.0f%%" % (100.0 * float(rolled_parameters.chain_damage)))
		ProgramPlan.ICE:
			if rolled_parameters.has("frost_damage"):
				lines.append("本卡霜伤倍率 %.0f%%" % (100.0 * float(rolled_parameters.frost_damage)))
		ProgramPlan.VOLLEY:
			if rolled_parameters.has("spread_reduction"):
				lines.append("本卡散射缩小 %.0f°" % float(rolled_parameters.spread_reduction))
	if rolled_parameters.has("chain_count"):
		lines.append(L10n.text("ui.item.tooltip.chain_count") % [TOOLTIP_LABEL_COLOR, int(rolled_parameters["chain_count"])])
	if rolled_parameters.has("chain_interval"):
		lines.append(L10n.text("ui.item.tooltip.chain_interval") % [TOOLTIP_LABEL_COLOR, float(rolled_parameters["chain_interval"])])
	if rolled_parameters.has("stun_duration"):
		lines.append(L10n.text("ui.item.tooltip.paralysis_duration") % [TOOLTIP_LABEL_COLOR, float(rolled_parameters["stun_duration"])])
	if rolled_parameters.has("child_count"):
		lines.append(L10n.text("ui.item.tooltip.split_count") % [TOOLTIP_LABEL_COLOR, int(rolled_parameters["child_count"])])
	if rolled_parameters.has("spread_angle"):
		lines.append(L10n.text("ui.item.tooltip.split_angle") % [TOOLTIP_LABEL_COLOR, int(rolled_parameters["spread_angle"])])
	if rolled_parameters.has("extra_target_hits"):
		lines.append(L10n.text("ui.item.tooltip.extra_hits") % [TOOLTIP_LABEL_COLOR, int(rolled_parameters["extra_target_hits"])])


func _build_tooltip(include_title := true) -> String:
	var lines: Array[String] = []
	var rarity := str(item_instance.get("rarity", "common"))
	var rarity_color := str(RARITY_COLOR_CODES.get(rarity, "#FFFFFF"))
	if include_title:
		lines.append("[color=%s][b]%s[/b][/color]" % [rarity_color, L10n.source(str(item_instance.get("display_name", L10n.text("ui.common.item"))))])
	lines.append(L10n.text("ui.item.tooltip.type_rarity") % [
		_get_type_label(),
		L10n.source(str(RARITY_LABELS.get(rarity, L10n.text("ui.common.unknown")))),
	])
	var load_cost := ItemInventory.get_load_cost(item_instance)
	if load_cost > 0:
		lines.append(L10n.text("ui.weapon.stats.load") % load_cost)
	var description := L10n.source(str(item_instance.get("description", "")))
	if not description.is_empty():
		lines.append("[color=#FFFFFF]%s[/color]" % description)
	return "\n".join(lines)


func _get_type_label() -> String:
	var kind := str(item_instance.get("enchantment_type", ""))
	if kind.is_empty():
		var base_id := str(item_instance.get("base_item_id", item_instance.get("id", "")))
		kind = str(DataRegistry.get_record("augmentations", base_id).get("enchantment_type", ""))
	return L10n.source(str(ENCHANTMENT_TYPE_LABELS.get(kind, CATEGORY_LABELS.get(str(item_instance.get("category", "")), L10n.text("item.type.special")))))


func _on_mouse_entered() -> void:
	if not item_instance.is_empty():
		item_tooltip_requested.emit(self, _build_tooltip())


func _on_mouse_exited() -> void:
	item_tooltip_hidden.emit()


func _get_effect_names() -> String:
	var names: Array[String] = []
	var effect_ids: Variant = item_instance.get("effect_ids", [])
	if effect_ids is Array:
		for effect_id in effect_ids:
			names.append(L10n.source(str(EFFECT_LABELS.get(str(effect_id), L10n.text("ui.item.tooltip.enchantment_effect")))))
	return "、".join(names)


func _format_modifier(modifier: Dictionary) -> String:
	var channel := str(modifier.get("channel", ""))
	var operation := str(modifier.get("operation", ""))
	var effect_id := str(modifier.get("effect_id", ""))
	if channel == "visual.color":
		return L10n.text("ui.item.tooltip.particle_color") % [
			TOOLTIP_LABEL_COLOR,
			TOOLTIP_VALUE_COLOR,
			_get_visual_color_name(effect_id),
		]
	if channel == "detonate_burning":
		return L10n.text("ui.item.tooltip.ignite_enabled") % TOOLTIP_LABEL_COLOR
	var label := L10n.source(str(MODIFIER_LABELS.get(channel, L10n.text("ui.item.tooltip.effect_upgrade"))))
	var value: Variant = modifier.get("value", 0.0)
	if not (value is int or value is float):
		return L10n.text("ui.item.tooltip.effect_active") % [TOOLTIP_LABEL_COLOR, label]
	var number := float(value)
	if operation == "multiply":
		var percent := (number - 1.0) * 100.0
		return _format_colored_value(label, _format_signed_number(percent) + "%", percent)
	if operation == "add_flat":
		var suffix := L10n.text("ui.unit.seconds_suffix") if channel == "burn_duration" else " 次" if channel in ["chain_count", "child_count", "extra_target_hits"] else "°" if channel == "spread_angle" else ""
		return _format_colored_value(label, _format_signed_number(number) + suffix, number)
	if operation == "override":
		return "[color=%s]%s：[/color][color=#7FD88F]%.2f[/color]" % [TOOLTIP_LABEL_COLOR, label, number]
	return L10n.text("ui.item.tooltip.effect_active") % [TOOLTIP_LABEL_COLOR, label]


func _format_colored_value(label: String, value_text: String, number: float) -> String:
	var color := "#7FD88F" if number >= 0.0 else "#FF827A"
	return "[color=%s]%s：[/color][color=%s]%s[/color]" % [TOOLTIP_LABEL_COLOR, label, color, value_text]


func _format_signed_number(number: float) -> String:
	var sign := "+" if number >= 0.0 else ""
	if is_equal_approx(number, roundf(number)):
		return "%s%d" % [sign, roundi(number)]
	return "%s%.2f" % [sign, number]


func _get_visual_color_name(effect_id: String) -> String:
	match effect_id:
		"fire":
			return L10n.text("ui.color.fire_orange")
		"explosion":
			return L10n.text("ui.color.ash_white")
		"lightning":
			return L10n.text("ui.color.ice_blue")
		"electric_spark":
			return L10n.text("ui.color.electric_yellow")
		"split":
			return L10n.text("ui.color.pink_white")
		"pierce":
			return L10n.text("ui.color.light_blue")
		_:
			return L10n.text("ui.color.custom")
