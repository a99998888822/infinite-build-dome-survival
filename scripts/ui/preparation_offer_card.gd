extends PanelContainer
class_name PreparationOfferCard

signal purchase_requested(offer: Dictionary)
signal preview_requested(offer: Dictionary)
signal preview_cleared
signal minimum_height_requested(height: float)
const ICON_FRAME_SIZE := Vector2(72, 72)
const MOBILE_ICON_FRAME_SIZE := Vector2(56, 56)
const TITLE_FONT_SIZE := 16
const KIND_FONT_SIZE := 16
const DESCRIPTION_FONT_SIZE := 16
const DESCRIPTION_MIN_FONT_SIZE := 16
const TEXT_LEFT_PADDING := 8
var offer: Dictionary = {}
var _icon: TextureRect
var _icon_frame: Control
var _rarity_glow: TextureRect
var _name_label: Label
var _kind_label: Label
var _description: RichTextLabel
var _price: Label
var buy_button: Button
var _description_fit_queued := false
var _hovered := false


func _ready() -> void:
	add_theme_stylebox_override("panel", FinanceFrameSkin.box("card", 9))
	mouse_filter = Control.MOUSE_FILTER_PASS
	mouse_entered.connect(func(): _hovered = true; _update_frame())
	mouse_exited.connect(_update_pointer_frame)
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 4)
	add_child(body)
	var heading := HBoxContainer.new()
	heading.add_theme_constant_override("separation", 8 if MobileProfile.is_mobile() else 12)
	body.add_child(heading)
	_icon_frame = Panel.new()
	_icon_frame.add_theme_stylebox_override("panel", FinanceFrameSkin.box("slot"))
	_icon_frame.custom_minimum_size = _icon_frame_size()
	_icon_frame.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	_icon_frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	heading.add_child(_icon_frame)
	var gradient := Gradient.new()
	gradient.offsets = PackedFloat32Array([0.0, 0.35, 1.0])
	gradient.colors = PackedColorArray([Color(1, 1, 1, 0.8), Color(1, 1, 1, 0.35), Color(1, 1, 1, 0)])
	var glow_texture := GradientTexture2D.new()
	glow_texture.gradient = gradient
	glow_texture.width = 64
	glow_texture.height = 64
	glow_texture.fill = GradientTexture2D.FILL_RADIAL
	glow_texture.fill_from = Vector2(0.5, 0.5)
	glow_texture.fill_to = Vector2(1.0, 0.5)
	_rarity_glow = TextureRect.new()
	_rarity_glow.texture = glow_texture
	_rarity_glow.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	_rarity_glow.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_rarity_glow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_icon_frame.add_child(_rarity_glow)
	_rarity_glow.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_rarity_glow.offset_left = -12
	_rarity_glow.offset_top = -12
	_rarity_glow.offset_right = 12
	_rarity_glow.offset_bottom = 12
	_icon = TextureRect.new()
	_icon.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_icon.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_icon_frame.add_child(_icon)
	var titles := VBoxContainer.new()
	titles.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	heading.add_child(titles)
	_name_label = Label.new()
	_name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_name_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_name_label.max_lines_visible = 2
	FinanceUIStyle.label(_name_label, TITLE_FONT_SIZE)
	titles.add_child(_name_label)
	_kind_label = Label.new()
	_kind_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_kind_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_kind_label.max_lines_visible = 2 if MobileProfile.is_mobile() else 1
	_kind_label.mouse_filter = Control.MOUSE_FILTER_PASS
	FinanceUIStyle.label(_kind_label, KIND_FONT_SIZE, FinanceUIStyle.MUTED)
	titles.add_child(_kind_label)
	var description_margin := MarginContainer.new()
	description_margin.add_theme_constant_override("margin_left", TEXT_LEFT_PADDING)
	description_margin.size_flags_vertical = Control.SIZE_EXPAND_FILL
	description_margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	body.add_child(description_margin)
	_description = RichTextLabel.new()
	_description.bbcode_enabled = true
	_description.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_description.scroll_active = false
	_description.custom_minimum_size.y = 32
	_description.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_description.add_theme_font_size_override("normal_font_size", DESCRIPTION_FONT_SIZE)
	var text_font := _name_label.get_theme_font("font")
	for key in ["normal_font", "bold_font", "italics_font", "bold_italics_font", "mono_font"]:
		_description.add_theme_font_override(key, text_font)
	_description.add_theme_color_override("default_color", FinanceUIStyle.MUTED)
	description_margin.add_child(_description)
	_description.resized.connect(_queue_description_fit)
	var footer_margin := MarginContainer.new()
	footer_margin.add_theme_constant_override("margin_left", TEXT_LEFT_PADDING)
	body.add_child(footer_margin)
	var footer := HBoxContainer.new()
	footer_margin.add_child(footer)
	_price = WrappedTooltipLabel.new()
	_price.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_price.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	FinanceUIStyle.label(_price, 20, FinanceUIStyle.GOLD)
	footer.add_child(_price)
	buy_button = Button.new()
	buy_button.custom_minimum_size = Vector2(58, 26)
	buy_button.alignment = HORIZONTAL_ALIGNMENT_CENTER
	FinanceUIStyle.bank_button(buy_button)
	if MobileProfile.is_mobile():
		# Include the label's height before scaling the original button footprint.
		var minimum := buy_button.get_combined_minimum_size()
		var label_height := buy_button.get_theme_font("font").get_height(buy_button.get_theme_font_size("font_size"))
		minimum.y = maxf(minimum.y, label_height + buy_button.get_theme_stylebox("normal").get_minimum_size().y)
		buy_button.custom_minimum_size = minimum * 1.6
	buy_button.mouse_entered.connect(func(): _hovered = true; _update_frame())
	buy_button.mouse_exited.connect(_update_pointer_frame)
	buy_button.clip_text = true
	footer.add_child(buy_button)
	buy_button.pressed.connect(func(): purchase_requested.emit(offer))
	buy_button.mouse_entered.connect(func(): preview_requested.emit(offer))
	buy_button.mouse_exited.connect(func(): preview_cleared.emit())
	buy_button.focus_entered.connect(func(): preview_requested.emit(offer))
	buy_button.focus_exited.connect(func(): preview_cleared.emit())
	mouse_entered.connect(func(): preview_requested.emit(offer))
	mouse_exited.connect(func(): preview_cleared.emit())


func configure(value: Dictionary, unavailable: String, gold: int) -> void:
	offer = value
	var title := L10n.record_text(offer, "display_name")
	_name_label.text = title
	_kind_label.text = L10n.source(str({"new_weapon": "ui.common.weapons", "relic": "ui.common.relic", "weapon_upgrade": "ui.shop.weapon_upgrade"}.get(offer.get("offer_type", ""), "")))
	_description.text = L10n.source(str(offer.get("description", "")))
	var new_weapon := str(offer.get("offer_type", "")) == "new_weapon"
	if new_weapon:
		var weapon := DataRegistry.get_record("weapons", str(offer.get("target_id", "")))
		_description.text = L10n.source(str(weapon.get("shop_description", weapon.get("description", offer.get("description", "")))))
		var summary := ShopOfferGenerator.get_weapon_variant_summary(offer)
		if not summary.is_empty():
			_description.text = summary + "\n" + _description.text
	# Keep item details on the title, so an empty purchase tooltip cannot
	# inherit the card's text through Godot's parent tooltip lookup.
	tooltip_text = ""
	_name_label.tooltip_text = "" if new_weapon else title + "\n" + _description.get_parsed_text()
	var path := str(offer.get("icon", ""))
	var texture := FinanceUIStyle.item_icon(path, "relics" if str(offer.get("offer_type", "")) == "relic" else "weapons", str(offer.get("target_id", "")))
	# Every offer reserves the same frame and art footprint, including pooled
	# cards switching between weapons, upgrades and native relic artwork.
	_icon_frame.custom_minimum_size = _icon_frame_size()
	_icon.custom_minimum_size = Vector2.ZERO
	_icon.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	var extent := 40.0 if MobileProfile.is_mobile() else 48.0
	_icon.offset_left = -extent * 0.5
	_icon.offset_top = -extent * 0.5
	_icon.offset_right = extent * 0.5
	_icon.offset_bottom = extent * 0.5
	ItemIconArt.bind_texture(_icon, texture)
	var rarity := str(offer.get("rarity", "common"))
	var rarity_color: Color = ItemInventoryCard.RARITY_COLORS.get(rarity, ItemInventoryCard.RARITY_COLORS["common"])
	_rarity_glow.visible = str(offer.get("offer_type", "")) == "relic"
	_rarity_glow.modulate = rarity_color
	var rarity_label := L10n.source(str(ItemInventoryCard.RARITY_LABELS.get(rarity, L10n.text("rarity.common"))))
	_kind_label.text = rarity_label if str(offer.get("offer_type", "")) == "relic" else _kind_label.text + ("\n" if MobileProfile.is_mobile() else " · ") + rarity_label
	_kind_label.tooltip_text = _kind_label.text
	_kind_label.add_theme_color_override("font_color", rarity_color)
	_update_frame()
	refresh_availability(unavailable, gold)
	_queue_description_fit()


func refresh_availability(unavailable: String, gold: int) -> void:
	var cost := int(offer.get("shop_cost", 0))
	_price.text = L10n.text("ui.shop.gold_price") % HumanityEconomy.price_text(cost, int(offer.get("shop_cost_without_humanity", cost)))
	_price.mouse_filter = Control.MOUSE_FILTER_PASS
	_price.tooltip_text = HumanityEconomy.purchase_tooltip(offer)
	buy_button.disabled = not unavailable.is_empty()
	# Let the completed-state caption set its natural width in every language.
	# Clipping a three-character label into the old two-character slot also
	# makes the remaining visible text appear off-center.
	buy_button.clip_text = unavailable != "already_purchased"
	buy_button.text = "ui.common.buy" if unavailable.is_empty() else ("error.bank.already_purchased" if unavailable == "already_purchased" else "不可购买")
	buy_button.tooltip_text = ""
	if unavailable == "insufficient_gold":
		buy_button.text = L10n.text("ui.shop.gold_shortfall") % maxi(0, cost - gold)
	var next_modulate := Color(0.62, 0.62, 0.62) if bool(offer.get("purchased", false)) else Color.WHITE
	if modulate != next_modulate:
		modulate = next_modulate
		_update_frame()


func _icon_frame_size() -> Vector2:
	return MOBILE_ICON_FRAME_SIZE if MobileProfile.is_mobile() else ICON_FRAME_SIZE


func _update_pointer_frame() -> void:
	_hovered = get_global_rect().has_point(get_global_mouse_position())
	_update_frame()


func _update_frame() -> void:
	var panel := FinanceFrameSkin.box("card_hover" if _hovered and not bool(offer.get("purchased", false)) else "card", 9)
	panel.content_margin_top = 10
	add_theme_stylebox_override("panel", panel)


func _queue_description_fit() -> void:
	if _description_fit_queued:
		return
	_description_fit_queued = true
	# Wait for the nested containers to settle after pooled cards are resized.
	get_tree().process_frame.connect(_fit_description, CONNECT_ONE_SHOT)


func _fit_description() -> void:
	_description_fit_queued = false
	if not is_inside_tree() or _description.size.x <= 0 or _description.size.y <= 0:
		return
	# Measure shaped, wrapped text after layout; character counts miss newlines,
	# translation lengths and changes in the available card width.
	var available_height := floorf(_description.size.y)
	_description.scroll_active = false
	for font_size in range(DESCRIPTION_FONT_SIZE, DESCRIPTION_MIN_FONT_SIZE - 1, -1):
		for font_key in ["normal_font_size", "bold_font_size", "italics_font_size", "bold_italics_font_size", "mono_font_size"]:
			_description.add_theme_font_size_override(font_key, font_size)
		if _description.get_content_height() <= available_height:
			return
	# Keep very long descriptions readable. The virtual grid reserves more row
	# height only if shrinking to the minimum still cannot show the complete text.
	if MobileProfile.is_mobile():
		# A narrow phone card must not inflate the entire virtual shelf from a
		# transient wrapped-text measurement. Keep its body scrollable instead.
		_description.scroll_active = true
		_description.mouse_filter = Control.MOUSE_FILTER_PASS
		return
	# Derive the height from intrinsic content. Pooled cards may still have the
	# previous row's allocated height; adding to that makes repeated binds grow
	# an entire shelf even when the description has not changed.
	var required := get_combined_minimum_size().y + maxf(0, _description.get_content_height() - _description.custom_minimum_size.y)
	minimum_height_requested.emit(ceilf(required))
