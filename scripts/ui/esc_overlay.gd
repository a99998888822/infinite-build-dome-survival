extends Control
class_name EscOverlay

signal back_pressed

const HUD_STYLE = preload("res://scripts/ui/reward_hud_style.gd")
const PALETTE = HUD_STYLE.PALETTE
const RELIC_CELL_SIZE: Vector2 = Vector2(96, 96)
const RELIC_ICON_SCALE := 1.0 # 36px source displayed at 72px inside the 96px cell.
const GRID_EDGE_PADDING := 4
const MODAL_SAFE_EDGE_MARGIN: float = 16.0
const MODAL_FALLBACK_TOP: float = 16.0
const MODAL_FALLBACK_RIGHT: float = 336.0
const MODAL_TOP_OFFSET: float = 90.0
const MODAL_BOTTOM_MARGIN: float = 14.0
const WEAPON_STRIP_TOP_OFFSET: float = 12.0
const WEAPON_STRIP_HEIGHT: float = 128.0
const RARITY_ORDER: Array[String] = ["common", "uncommon", "rare", "epic", "mythic", "legendary"]
const RARITY_COLORS: Dictionary = {
	"common": Color(0.86, 0.86, 0.86, 1.0),
	"uncommon": Color(0.35, 0.92, 0.45, 1.0),
	"rare": Color(0.35, 0.62, 1.0, 1.0),
	"epic": Color(0.72, 0.42, 1.0, 1.0),
	"mythic": Color(1.0, 0.58, 0.22, 1.0),
	"legendary": Color(1.0, 0.24, 0.22, 1.0),
}

var _player: PlayerController = null
var standalone_weapon: WeaponInstance
var _relic_cells: Array[Control] = []
var _item_cards: Array[Control] = []
var _relic_tweens: Dictionary = {}
var _relic_pulse_tweens: Dictionary = {}
var _backdrop: ColorRect = null
var _show_tween: Tween = null
var _item_tooltip_panel: PanelContainer = null
var _grid_layout_retry_pending: bool = false
var _grid_layout_retry_in_progress: bool = false
var _listed_relic_player: PlayerController
var _listed_relic_counts: Dictionary = {}
static var _relic_glow_textures: Dictionary = {}
var _display_scale := 0.0

@onready var weapon_strip: WeaponStrip = get_node_or_null("WeaponStrip")
@onready var center_container: CenterContainer = get_node_or_null("CenterContainer")
@onready var relic_scroll: ScrollContainer = get_node_or_null("CenterContainer/RelicPanel/Content/RelicScroll")
@onready var relic_grid: GridContainer = get_node_or_null("CenterContainer/RelicPanel/Content/RelicScroll/GridMargin/RelicGrid")
@onready var total_label: Label = get_node_or_null("CenterContainer/RelicPanel/Content/TitleRow/TotalLabel")
@onready var back_button: Button = get_node_or_null("CenterContainer/RelicPanel/Content/TitleRow/BackButton")
@onready var relic_tooltip: PanelContainer = get_node_or_null("RelicTooltip")
@onready var relic_tooltip_label: RichTextLabel = get_node_or_null("RelicTooltip/TooltipMargin/TooltipLabel")
@onready var item_scroll: ScrollContainer = get_node_or_null("CenterContainer/RelicPanel/Content/ItemScroll")
@onready var item_grid: GridContainer = get_node_or_null("CenterContainer/RelicPanel/Content/ItemScroll/GridMargin/ItemGrid")
@onready var item_total_label: Label = get_node_or_null("CenterContainer/RelicPanel/Content/ItemTitleRow/ItemTotalLabel")


func _ready() -> void:
	visibility_changed.connect(_sync_relic_pulses)
	if weapon_strip != null:
		weapon_strip.minimum_height_changed.connect(_layout_overlay, CONNECT_DEFERRED)
	if relic_tooltip != null:
		relic_tooltip.reparent(GameTooltipLayer.for_owner(self), false)
	if relic_tooltip_label != null:
		GameTooltipLayer.apply_pixel_text(relic_tooltip_label)
	_ensure_backdrop()
	_apply_hud_style()
	if back_button != null and not back_button.pressed.is_connected(_on_back_pressed):
		back_button.pressed.connect(_on_back_pressed)
	if relic_grid != null:
		relic_grid.add_theme_constant_override("h_separation", 10)
		relic_grid.add_theme_constant_override("v_separation", 10)
		relic_grid.clip_contents = false
		_update_relic_grid_columns()
	if relic_scroll != null:
		relic_scroll.clip_contents = true
	for scroll in [relic_scroll, item_scroll]:
		if scroll != null:
			scroll.resized.connect(_queue_grid_layout_retry)
	if item_grid != null:
		item_grid.add_theme_constant_override("h_separation", 10)
		item_grid.add_theme_constant_override("v_separation", 10)
		_update_item_grid_columns()
	if get_viewport() != null:
		var viewport_callable := Callable(self, "_on_viewport_resized")
		if not get_viewport().size_changed.is_connected(viewport_callable):
			get_viewport().size_changed.connect(viewport_callable)
	_layout_overlay()


func _apply_hud_style() -> void:
	var panel := get_node("CenterContainer/RelicPanel") as PanelContainer
	panel.add_theme_stylebox_override("panel", FinanceFrameSkin.with_margins(panel, "panel", "panel"))
	for label in panel.find_children("*", "Label", true, false):
		label.add_theme_color_override("font_color", PALETTE.TEXT if label.name in ["TitleLabel", "ItemTitleLabel"] else PALETTE.MUTED)
	back_button.flat = false
	FinanceFrameSkin.button(back_button)
	for scroll in [relic_scroll, item_scroll]:
		FinanceFrameSkin.scrollbar(scroll.get_v_scroll_bar())
		FinanceFrameSkin.scrollbar(scroll.get_h_scroll_bar())
	relic_tooltip.add_theme_stylebox_override("panel", FinanceFrameSkin.box("panel"))
	relic_tooltip_label.add_theme_color_override("default_color", PALETTE.TEXT)
	weapon_strip.icon_slot_theme = HUD_STYLE.weapon_slot_theme()
	var strip_panel := weapon_strip.get_node("StripPanel") as PanelContainer
	strip_panel.add_theme_stylebox_override("panel", FinanceFrameSkin.with_margins(strip_panel, "panel", "panel"))
	weapon_strip.load_label.add_theme_color_override("font_color", PALETTE.TEXT)
	weapon_strip.weapon_tooltip.add_theme_stylebox_override("panel", FinanceFrameSkin.box("panel"))
	weapon_strip.weapon_tooltip_label.add_theme_color_override("default_color", PALETTE.TEXT)
	weapon_strip._attachment_tooltip.add_theme_stylebox_override("panel", FinanceFrameSkin.box("panel"))
	weapon_strip._attachment_tooltip_label.add_theme_color_override("font_color", PALETTE.TEXT)


func show_overlay() -> void:
	visible = true
	_layout_overlay()
	_queue_grid_layout_retry()
	if center_container == null:
		return
	center_container.pivot_offset = center_container.size * 0.5
	center_container.modulate.a = 0.0
	center_container.scale = Vector2.ONE
	if weapon_strip != null:
		weapon_strip.modulate.a = 0.0
	if _backdrop != null:
		_backdrop.modulate.a = 0.0
	if _show_tween != null and _show_tween.is_valid():
		_show_tween.kill()
	_show_tween = create_tween()
	_show_tween.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	if _backdrop != null:
		_show_tween.tween_property(_backdrop, "modulate:a", 1.0, 0.20)
	_show_tween.parallel().tween_property(center_container, "modulate:a", 1.0, 0.24)
	if weapon_strip != null:
		_show_tween.parallel().tween_property(weapon_strip, "modulate:a", 1.0, 0.22).set_delay(0.10)


func hide_overlay() -> void:
	if not visible:
		return
	_hide_item_tooltip()
	if _show_tween != null and _show_tween.is_valid():
		_show_tween.kill()
	_show_tween = create_tween()
	_show_tween.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	if _backdrop != null:
		_show_tween.tween_property(_backdrop, "modulate:a", 0.0, 0.16)
	if center_container != null:
		_show_tween.parallel().tween_property(center_container, "modulate:a", 0.0, 0.16)
	_show_tween.tween_callback(func() -> void:
		visible = false
		if center_container != null:
			center_container.modulate.a = 1.0
			center_container.scale = Vector2.ONE
		if weapon_strip != null:
			weapon_strip.modulate.a = 1.0
	)


func _ensure_backdrop() -> void:
	if _backdrop != null:
		return
	_backdrop = ColorRect.new()
	_backdrop.name = "EscBackdrop"
	_backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_backdrop.color = Color(PALETTE.SHADOW, 0.82)
	_backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_backdrop.z_index = -5
	add_child(_backdrop)
	move_child(_backdrop, 0)


func configure(player: PlayerController, loadout: WeaponLoadout) -> void:
	_player = player
	if weapon_strip != null and standalone_weapon != null:
		weapon_strip.set_standalone_weapon(standalone_weapon)
	elif weapon_strip != null:
		# Phones always attack automatically and have no cast policy to edit, but
		# the inventory is the only place a reserve weapon can be swapped in, so
		# the reserve list and its equip action stay available there.
		weapon_strip.set_loadout(loadout, false, not MobileProfile.is_mobile(), false, true)
	if is_instance_valid(_player) and _player.get_item_inventory() != null:
		var inventory := _player.get_item_inventory()
		if not inventory.items_changed.is_connected(_on_item_inventory_changed):
			inventory.items_changed.connect(_on_item_inventory_changed)
	_refresh_relic_list()
	_refresh_item_list()


func _on_item_inventory_changed() -> void:
	_refresh_item_list()


func _refresh_item_list() -> void:
	_hide_item_tooltip()
	for card in _item_cards:
		if is_instance_valid(card):
			card.queue_free()
	_item_cards.clear()
	if item_grid == null:
		return
	var items: Array[Dictionary] = []
	if is_instance_valid(_player) and _player.get_item_inventory() != null:
		items = _player.get_item_inventory().get_available_items()
	for item in items:
		var card := preload("res://scripts/ui/item_inventory_card.gd").new() as ItemInventoryCard
		if card == null:
			continue
		card.configure(item, false)
		FinanceFrameSkin.button(card, false, true)
		_size_item_card(card)
		card.item_tooltip_requested.connect(_show_item_tooltip)
		card.item_tooltip_hidden.connect(_hide_item_tooltip)
		item_grid.add_child(card)
		_item_cards.append(card)
	if item_total_label != null:
		item_total_label.text = L10n.text("ui.inventory.item_count") % items.size()
	_queue_grid_layout_retry()


func _show_item_tooltip(anchor_card: ItemInventoryCard, bbcode_text: String) -> void:
	_hide_item_tooltip()
	if anchor_card == null or bbcode_text.is_empty():
		return
	_item_tooltip_panel = PanelContainer.new()
	_item_tooltip_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_item_tooltip_panel.z_index = 120
	_item_tooltip_panel.add_theme_stylebox_override("panel", FinanceFrameSkin.box("panel"))
	GameTooltipLayer.for_owner(self).add_child(_item_tooltip_panel)

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 10)
	margin.add_theme_constant_override("margin_top", 8)
	margin.add_theme_constant_override("margin_right", 10)
	margin.add_theme_constant_override("margin_bottom", 8)
	_item_tooltip_panel.add_child(margin)

	var label := RichTextLabel.new()
	label.bbcode_enabled = true
	label.fit_content = true
	label.scroll_active = false
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.custom_minimum_size = Vector2(280.0, 0.0)
	label.add_theme_font_size_override("normal_font_size", 16)
	label.add_theme_color_override("default_color", PALETTE.TEXT)
	label.add_theme_constant_override("line_separation", 2)
	label.text = bbcode_text
	margin.add_child(label)
	call_deferred("_position_item_tooltip", anchor_card, _item_tooltip_panel)


func _position_item_tooltip(anchor_card: ItemInventoryCard, tooltip_panel: PanelContainer) -> void:
	if not is_instance_valid(anchor_card) or not is_instance_valid(tooltip_panel):
		return
	var anchor_rect := anchor_card.get_global_rect()
	var viewport_size := get_viewport().get_visible_rect().size
	var target := anchor_rect.position + Vector2(anchor_rect.size.x + 8.0, -4.0)
	if target.x + tooltip_panel.size.x > viewport_size.x:
		target.x = anchor_rect.position.x - tooltip_panel.size.x - 8.0
	if target.y + tooltip_panel.size.y > viewport_size.y:
		target.y = anchor_rect.end.y - tooltip_panel.size.y
	target.x = clampf(target.x, 4.0, maxf(4.0, viewport_size.x - tooltip_panel.size.x - 4.0))
	target.y = clampf(target.y, 4.0, maxf(4.0, viewport_size.y - tooltip_panel.size.y - 4.0))
	tooltip_panel.global_position = target


func _hide_item_tooltip() -> void:
	if _item_tooltip_panel != null:
		_item_tooltip_panel.queue_free()
		_item_tooltip_panel = null


func _on_viewport_resized() -> void:
	_layout_overlay()
	_update_relic_grid_columns()
	_update_item_grid_columns()


func _layout_overlay() -> void:
	if get_viewport() == null:
		return
	_sync_display_sizes()
	var safe := _get_modal_safe_rect()
	if safe.size.x <= 0.0 or safe.size.y <= 0.0:
		return
	var strip_height := maxf(WEAPON_STRIP_HEIGHT * _display_scale, weapon_strip.get_required_height() if weapon_strip != null else WEAPON_STRIP_HEIGHT)
	var strip_width := minf(840.0 * _display_scale, maxf(safe.size.x - 32.0, 0.0))
	var strip_left := safe.position.x + (safe.size.x - strip_width) * 0.5
	if MobileProfile.is_mobile():
		# Expand with a wider phone instead of leaving unused space on the left.
		strip_width = safe.size.x
		strip_left = safe.position.x
	var modal_top := maxf(MODAL_TOP_OFFSET, WEAPON_STRIP_TOP_OFFSET + strip_height + 16.0)
	if center_container != null:
		center_container.anchor_left = 0.0
		center_container.anchor_top = 0.0
		center_container.anchor_right = 0.0
		center_container.anchor_bottom = 0.0
		center_container.position = safe.position + Vector2(0.0, modal_top)
		var base_height := minf(767.0, maxf(safe.size.y - MODAL_TOP_OFFSET - MODAL_BOTTOM_MARGIN, 0.0))
		var target_size := Vector2(safe.size.x, maxf(0.0, base_height - (modal_top - MODAL_TOP_OFFSET)))
		var panel := center_container.get_node("RelicPanel") as PanelContainer
		var panel_limit := 1267.0
		if MobileProfile.is_mobile():
			# Both frames share their edges and sit beside the stats toggle.
			panel_limit = strip_width
			center_container.position.x = strip_left
			target_size.x = strip_width
		var panel_size := Vector2(minf(panel_limit, safe.size.x), target_size.y)
		# The panel is centred by a CenterContainer, which otherwise shrinks it to
		# its content and leaves it visibly narrower than the weapon strip above.
		panel.custom_minimum_size = panel_size
		panel.size = panel_size
		var compact := panel_size.x < 600.0 or panel_size.y < 360.0
		var content := panel.get_node("Content") as VBoxContainer
		content.add_theme_constant_override("separation", 6 if compact else 10)
		var title := content.get_node("TitleRow/TitleLabel") as Label
		title.add_theme_font_size_override("font_size", 18 if compact else 22)
		back_button.text = "ui.common.back" if compact else "ui.inventory.back"
		back_button.add_theme_font_size_override("font_size", 14 if compact else 16)
		back_button.custom_minimum_size = Vector2(60.0, 28.0) if compact else Vector2(90.0, 34.0)
		if MobileProfile.is_mobile():
			back_button.add_theme_font_size_override("font_size", title.get_theme_font_size("font_size"))
			back_button.custom_minimum_size = Vector2(108.0, 42.0)
		total_label.custom_minimum_size.x = back_button.custom_minimum_size.x
		var hint := content.get_node("HintLabel") as Label
		hint.text = "ui.inventory.view_only" if compact else "ui.inventory.edit_in_bank_hint"
		if CampProgression.get_upgrade_option_level("camp_upgrade_quick_shop") > 0:
			hint.text = "ui.reserve.inventory_hint"
		if MobileProfile.is_mobile(): hint.text = "ui.inventory.mobile_hint"
		panel.custom_minimum_size = panel_size
		panel.size = panel_size
		center_container.size = target_size
	if _backdrop != null:
		_backdrop.anchor_left = 0.0
		_backdrop.anchor_top = 0.0
		_backdrop.anchor_right = 0.0
		_backdrop.anchor_bottom = 0.0
		_backdrop.position = Vector2.ZERO
		_backdrop.size = Vector2(safe.end.x, get_viewport().get_visible_rect().size.y)
	if weapon_strip != null:
		weapon_strip.anchor_left = 0.0
		weapon_strip.anchor_top = 0.0
		weapon_strip.anchor_right = 0.0
		weapon_strip.anchor_bottom = 0.0
		weapon_strip.position = Vector2(strip_left, safe.position.y + WEAPON_STRIP_TOP_OFFSET)
		weapon_strip.size = Vector2(strip_width, strip_height)
	_update_relic_grid_columns()
	_update_item_grid_columns()


func _sync_display_sizes() -> void:
	var viewport := get_viewport_rect().size
	var next_scale := clampf(minf(viewport.x / 1280.0, viewport.y / 720.0), 0.5, 1.0)
	if is_equal_approx(next_scale, _display_scale): return
	_display_scale = next_scale
	weapon_strip.slot_size = 88
	weapon_strip.icon_size = 72
	weapon_strip.cast_mode_icon_size = roundf(28 * _display_scale)
	weapon_strip.load_label.add_theme_font_size_override("font_size", roundi(22 * maxf(0.75, _display_scale)))
	weapon_strip._refresh_weapon_strip()
	for cell in _relic_cells: _size_relic_cell(cell)
	for card in _item_cards: _size_item_card(card)


func _size_item_card(card: ItemInventoryCard) -> void:
	card.custom_minimum_size = (RELIC_CELL_SIZE * _display_scale).round()
	card.size = card.custom_minimum_size
	var augmentation := str(card.item_instance.get("icon", "")).get_base_dir() == "res://assets/ui/icons/augmentations"
	if augmentation:
		card.custom_minimum_size = card.custom_minimum_size.max(Vector2(80, 80))
		card.size = card.custom_minimum_size
		card.add_theme_constant_override("icon_max_width", 64)
		ItemIconArt.bind_button(card, FinanceUIStyle.item_icon(str(card.item_instance.get("icon", ""))), 32.0)
	else:
		card.add_theme_constant_override("icon_max_width", roundi(88 * _display_scale))


func _size_relic_cell(cell: Control) -> void:
	cell.custom_minimum_size = (RELIC_CELL_SIZE * _display_scale).round()
	var icon := cell.get_node_or_null("RelicIcon") as TextureRect
	if icon != null:
		FinanceUIStyle.set_item_icon(icon, icon.texture, RELIC_ICON_SCALE * _display_scale)
		if FinanceUIStyle.is_native_relic_icon(icon.texture):
			cell.custom_minimum_size = cell.custom_minimum_size.max(icon.custom_minimum_size + Vector2(8, 8))
	cell.size = cell.custom_minimum_size
	cell.pivot_offset = cell.size * 0.5
	var badge := cell.get_node_or_null("CountBadge") as Label
	if badge != null:
		badge.add_theme_font_size_override("font_size", roundi(18 * _display_scale))
		badge.offset_left = -28 * _display_scale
		badge.offset_top = -28 * _display_scale


func _update_relic_grid_columns() -> void:
	var cell_width := RELIC_CELL_SIZE.x * _display_scale
	for cell in _relic_cells:
		cell_width = maxf(cell_width, cell.custom_minimum_size.x)
	_update_grid_columns(relic_grid, relic_scroll, cell_width)


func _update_item_grid_columns() -> void:
	_update_grid_columns(item_grid, item_scroll, maxf(80.0, roundf(RELIC_CELL_SIZE.x * _display_scale)))


func _update_grid_columns(grid: GridContainer, scroll: ScrollContainer, cell_width: float) -> void:
	if grid == null or scroll == null or not visible:
		return
	if scroll.size.x <= 0.0:
		_queue_grid_layout_retry()
		return
	# Match the reserved scrollbar gutter on the left for stable side padding.
	# The grid starts at the left inset; unused row space stays on the right.
	var gutter := ceili(scroll.get_v_scroll_bar().get_combined_minimum_size().x)
	var margin := grid.get_parent() as MarginContainer
	margin.add_theme_constant_override("margin_left", gutter + GRID_EDGE_PADDING)
	margin.add_theme_constant_override("margin_right", GRID_EDGE_PADDING)
	var available := maxf(scroll.size.x - 2.0 * gutter - 2.0 * GRID_EDGE_PADDING, 0.0)
	var separation := float(grid.get_theme_constant("h_separation"))
	grid.columns = maxi(1, floori((available + separation) / (cell_width + separation)))


func _queue_grid_layout_retry() -> void:
	if not visible or _grid_layout_retry_pending or _grid_layout_retry_in_progress:
		return
	_grid_layout_retry_pending = true
	call_deferred("_retry_grid_layout_columns")


func _retry_grid_layout_columns() -> void:
	_grid_layout_retry_pending = false
	if not visible:
		return
	# Wrapped labels can briefly report an oversized minimum before their width
	# settles. Reapply the panel bounds as well as the grid columns afterwards.
	_grid_layout_retry_in_progress = true
	_layout_overlay()
	_grid_layout_retry_in_progress = false


func _get_modal_safe_rect() -> Rect2:
	var battle_hud := get_node_or_null("../../HUD") as BattleHud
	if battle_hud != null and battle_hud.has_method("get_modal_safe_rect"):
		return battle_hud.get_modal_safe_rect()
	var viewport_size := get_viewport().get_visible_rect().size
	if viewport_size.x <= 0.0 or viewport_size.y <= 0.0:
		return Rect2()
	var safe_left := MODAL_SAFE_EDGE_MARGIN
	var safe_top := minf(MODAL_FALLBACK_TOP, viewport_size.y * 0.18)
	var safe_right := minf(MODAL_FALLBACK_RIGHT, viewport_size.x * 0.30)
	return Rect2(Vector2(safe_left, safe_top), Vector2(maxf(viewport_size.x - safe_left - safe_right, 0.0), maxf(viewport_size.y - safe_top - MODAL_SAFE_EDGE_MARGIN, 0.0)))


func _on_back_pressed() -> void:
	back_pressed.emit()


func _refresh_relic_list() -> void:
	var counts := _player.get_relic_counts() if _player != null else {}
	if _listed_relic_player == _player and _listed_relic_counts == counts:
		return
	_listed_relic_player = _player
	_listed_relic_counts = counts.duplicate()
	for cell in _relic_cells:
		if is_instance_valid(cell):
			cell.queue_free()
	_relic_cells.clear()
	_relic_tweens.clear()
	for pulse in _relic_pulse_tweens.values():
		if pulse is Tween and pulse.is_valid():
			pulse.kill()
	_relic_pulse_tweens.clear()
	if relic_grid == null:
		return
	var relic_ids: Array[String] = []
	for relic_id_variant in counts.keys():
		var relic_id := str(relic_id_variant)
		if int(counts[relic_id_variant]) > 0:
			relic_ids.append(relic_id)
	relic_ids.sort_custom(Callable(self, "_compare_relics"))
	var total := 0
	for relic_id in relic_ids:
		var count := int(counts[relic_id])
		total += count
		relic_grid.add_child(_create_relic_cell(relic_id, count))
	if total_label != null:
		total_label.text = L10n.text("ui.inventory.entry_count") % total
	_queue_grid_layout_retry()


func _compare_relics(a: String, b: String) -> bool:
	var data_a := DataRegistry.get_record("relics", a)
	var data_b := DataRegistry.get_record("relics", b)
	var rank_a := RARITY_ORDER.find(str(data_a.get("rarity", "common")))
	var rank_b := RARITY_ORDER.find(str(data_b.get("rarity", "common")))
	if rank_a != rank_b:
		return rank_a < rank_b
	return L10n.source(str(data_a.get("display_name", a))) < L10n.source(str(data_b.get("display_name", b)))


func _create_relic_cell(relic_id: String, count: int) -> Control:
	var relic_data := DataRegistry.get_record("relics", relic_id)
	var rarity := str(relic_data.get("rarity", "common"))
	var display_name := L10n.source(str(relic_data.get("display_name", relic_id)))
	var cell := Button.new()
	cell.flat = false
	var rarity_color: Color = RARITY_COLORS.get(rarity, RARITY_COLORS["common"])
	FinanceFrameSkin.button(cell, false, true)
	cell.custom_minimum_size = RELIC_CELL_SIZE
	cell.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	cell.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	cell.size = RELIC_CELL_SIZE
	cell.focus_mode = Control.FOCUS_NONE
	cell.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	var glow := TextureRect.new()
	glow.name = "RarityGlow"
	glow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	glow.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	if not _relic_glow_textures.has(rarity):
		var gradient := Gradient.new()
		gradient.colors = PackedColorArray([Color(rarity_color, 0.40), Color(rarity_color, 0.0)])
		var glow_texture := GradientTexture2D.new()
		glow_texture.gradient = gradient
		glow_texture.fill = GradientTexture2D.FILL_RADIAL
		glow_texture.fill_from = Vector2(0.5, 0.5)
		glow_texture.fill_to = Vector2(1.0, 0.5)
		_relic_glow_textures[rarity] = glow_texture
	glow.texture = _relic_glow_textures[rarity]
	cell.add_child(glow)
	glow.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var icon_path := str(relic_data.get("icon", ""))
	if not icon_path.is_empty() and ResourceLoader.exists(icon_path):
		var texture := FinanceUIStyle.item_icon(icon_path)
		if texture is Texture2D:
			var icon_rect := TextureRect.new()
			icon_rect.name = "RelicIcon"
			icon_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			icon_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			cell.add_child(icon_rect)
			icon_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
			FinanceUIStyle.set_item_icon(icon_rect, texture, RELIC_ICON_SCALE)
			if FinanceUIStyle.is_native_relic_icon(texture):
				cell.custom_minimum_size = RELIC_CELL_SIZE.max(FinanceUIStyle.relic_icon_size(texture, RELIC_ICON_SCALE) + Vector2(8, 8))
				cell.size = cell.custom_minimum_size
			icon_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	else:
		var placeholder := PanelContainer.new()
		placeholder.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		placeholder.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var style := StyleBoxFlat.new()
		style.bg_color = RARITY_COLORS.get(rarity, RARITY_COLORS["common"])
		style.set_corner_radius_all(6)
		placeholder.add_theme_stylebox_override("panel", style)
		cell.add_child(placeholder)
		var name_label := Label.new()
		name_label.text = display_name.substr(0, 1)
		name_label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		name_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		name_label.add_theme_color_override("font_color", Color(0.05, 0.05, 0.06, 1.0))
		name_label.add_theme_font_size_override("font_size", 26)
		name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		placeholder.add_child(name_label)
	if count > 1:
		var badge := Label.new()
		badge.name = "CountBadge"
		badge.text = str(count)
		badge.anchor_left = 1.0
		badge.anchor_top = 1.0
		badge.anchor_right = 1.0
		badge.anchor_bottom = 1.0
		badge.offset_left = -14.0
		badge.offset_top = -14.0
		badge.offset_right = -2.0
		badge.offset_bottom = -2.0
		badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		badge.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		badge.add_theme_color_override("font_color", Color.WHITE)
		badge.add_theme_font_size_override("font_size", 9)
		badge.add_theme_constant_override("outline_size", 2)
		badge.add_theme_color_override("font_outline_color", Color(0.05, 0.05, 0.06, 0.95))
		badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
		cell.add_child(badge)
	_size_relic_cell(cell)
	cell.mouse_entered.connect(_on_relic_cell_hovered.bind(cell, relic_data))
	cell.mouse_exited.connect(_on_relic_cell_unhovered.bind(cell))
	_relic_cells.append(cell)
	if RARITY_ORDER.find(rarity) >= RARITY_ORDER.find("epic"):
		var pulse := create_tween().set_loops()
		pulse.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		pulse.tween_property(cell, "modulate", Color(1.08, 1.04, 0.92, 1.0), 1.2)
		pulse.tween_property(cell, "modulate", Color.WHITE, 1.2)
		_relic_pulse_tweens[cell] = pulse
		if not is_visible_in_tree(): pulse.pause()
	return cell


func _sync_relic_pulses() -> void:
	for pulse: Tween in _relic_pulse_tweens.values():
		if not pulse.is_valid(): continue
		if is_visible_in_tree(): pulse.play()
		else: pulse.pause()


func _on_relic_cell_hovered(cell: Control, relic_data: Dictionary) -> void:
	if cell == null:
		return
	var old_tween: Tween = _relic_tweens.get(cell)
	if old_tween != null and old_tween.is_valid():
		old_tween.kill()
	var rarity := str(relic_data.get("rarity", "common"))
	var rarity_color: Color = RARITY_COLORS.get(rarity, Color.WHITE)
	cell.modulate = Color(1.12, 1.08, 0.94, 1.0)
	cell.z_index = 30
	var tween := create_tween()
	tween.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	cell.scale = Vector2.ONE
	tween.tween_property(cell, "modulate", Color(1.12, 1.08, 0.94, 1.0), 0.12)
	_relic_tweens[cell] = tween
	_show_relic_tooltip(relic_data, cell)


func _on_relic_cell_unhovered(cell: Control) -> void:
	_hide_relic_tooltip()
	if cell == null:
		return
	cell.z_index = 0
	var old_tween: Tween = _relic_tweens.get(cell)
	if old_tween != null and old_tween.is_valid():
		old_tween.kill()
	var tween := create_tween()
	tween.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.tween_property(cell, "scale", Vector2.ONE, 0.12)
	tween.parallel().tween_property(cell, "modulate", Color.WHITE, 0.12)
	_relic_tweens[cell] = tween


func _show_relic_tooltip(relic_data: Dictionary, anchor_cell: Control) -> void:
	if relic_tooltip == null or relic_tooltip_label == null:
		return
	var rarity := str(relic_data.get("rarity", "common"))
	var display_name := L10n.source(str(relic_data.get("display_name", "")))
	var description := L10n.source(str(relic_data.get("description", "")))
	var rarity_color: Color = RARITY_COLORS.get(rarity, Color.WHITE)
	var tooltip_text := "[color=%s]%s[/color]\n%s" % [_color_to_bbcode(rarity_color), display_name, description]
	if _player != null:
		var innate_count := _player.relic_system.get_innate_relic_count(str(relic_data.get("id", "")))
		if innate_count > 0:
			tooltip_text += L10n.text("ui.inventory.innate_relic_note") % innate_count
	var bond_text := BondDisplay.build_item_bond_text(relic_data, _player.relic_system if _player != null else null)
	if not bond_text.is_empty():
		tooltip_text += "\n" + bond_text
	relic_tooltip_label.text = tooltip_text
	relic_tooltip.visible = true
	relic_tooltip.reset_size()
	_position_relic_tooltip(anchor_cell)
	# RichTextLabel resolves wrapped text height after the container layout.
	_position_relic_tooltip.call_deferred(anchor_cell)


func _position_relic_tooltip(anchor_cell: Control) -> void:
	if not is_instance_valid(anchor_cell) or relic_tooltip == null or not relic_tooltip.visible:
		return
	var safe := _get_modal_safe_rect()
	var target := anchor_cell.global_position + Vector2(0, anchor_cell.size.y + 6)
	target.x = clampf(target.x, safe.position.x, maxf(safe.position.x, safe.end.x - relic_tooltip.size.x))
	if target.y + relic_tooltip.size.y > safe.end.y:
		target.y = anchor_cell.global_position.y - relic_tooltip.size.y - 6
	target.y = clampf(target.y, safe.position.y, maxf(safe.position.y, safe.end.y - relic_tooltip.size.y))
	relic_tooltip.global_position = target


func _hide_relic_tooltip() -> void:
	if relic_tooltip != null:
		relic_tooltip.visible = false


func _color_to_bbcode(color: Color) -> String:
	return "#%02X%02X%02X" % [int(color.r * 255.0), int(color.g * 255.0), int(color.b * 255.0)]
