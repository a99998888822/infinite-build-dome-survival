extends Control
class_name FinancePopup

signal trade_cancelled(reason: String)
signal trade_choice_made(accepted: bool)

const BACKGROUND: Texture2D = preload("res://assets/ui/finance/finance_background.png")
var scene_background: TextureRect
signal room_back_requested
var room_station := ""
var _room_close: Button
var _scene_wide := false
var _scene_shop_back: Panel
var _scene_enchant_back: Panel
var _scene_footer_back: Panel
var flow: MainFlowCoordinator
var payload: Dictionary = {}
var main_panel: Panel
var economy_log: EconomyLogPanel
var show_economy_log := true
var portrait: BankCounterPortrait
var trade_presentation: GoblinTradePresentation
var loan_presentation: GoblinLoanPresentation
var shop_grid: VirtualShopGrid
var workbench: EnchantmentWorkbench
var specialization_panel: BattleSpecializationPanel
var _specialization_tab: Button
var _specialization_wave := -1
var start_button: Button
var _enchantment_notice: PanelContainer
var _enchantment_notice_shown := false
var _title: Label
var _summary: Label
var _tabs: HBoxContainer
var _tab_buttons: Dictionary = {}
var _shop: Control
var _enchant_scroll: ScrollContainer
var _stock: Label
var _refresh: Button
var _buy_all: Button
var _workbench_dirty := true
var _feedback: Label
var _sale_layer: Control
var _sale_box: PanelContainer
var _sale_text: RichTextLabel
var _sale_confirm: Button
var _quote: Dictionary = {}
var _tooltip: PanelContainer
var _tooltip_text: RichTextLabel
var _tooltip_layout_frames := 0
var _tooltip_mouse_position := Vector2.ZERO
var _active_tab := "shop"
var _generation := -1
var _safe_rect := Rect2(16, 72, 800, 520)
var _compact := false
var _notice_timer: Timer
var _sale_icon: TextureRect
var _sale_items: HBoxContainer
var _live_trade_token := ""
var _refresh_glow := FinanceFrameSkin.box("selected", 6)
var _glow_time := 0.0
var _quick_mode := false
var _away_sign: PanelContainer


func _ready() -> void:
	L10n.locale_changed.connect(_on_locale_changed)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_build()
	_notice_timer = Timer.new()
	_notice_timer.one_shot = true
	_notice_timer.wait_time = 3.0
	_notice_timer.timeout.connect(func():
		if get_viewport().get_visible_rect().size.y < 480:
			_feedback.hide()
	)
	add_child(_notice_timer)
	_layout()


func bind_flow(coordinator: MainFlowCoordinator) -> void:
	flow = coordinator
	loan_presentation.flow = flow
	shop_grid.flow = flow
	workbench.flow = flow


func configure(next_payload: Dictionary) -> void:
	payload = next_payload
	_quick_mode = bool(payload.get("quick_enchantment", false))
	_title.text = "ui.talent_tree.quick_shop" if _quick_mode else "ui.bank.title"
	start_button.text = "ui.quick_shop.back" if _quick_mode else "ui.bank.next_wave"
	_refresh.visible = not _quick_mode
	_buy_all.visible = not _quick_mode
	_workbench_dirty = true
	if economy_log != null:
		economy_log.show()
		economy_log.bind_journal(flow.get_economy_journal() if flow != null else null)
	if _quick_mode:
		_generation = -1
		_active_tab = "enchant"
		shop_grid.set_offers([], true)
		specialization_panel.configure({}, 0)
		loan_presentation.configure({})
		_feedback.text = ""
		_refresh_workbench_if_needed()
		_layout()
		return
	var generation := int(payload.get("offer_generation", 0))
	var new_shelf := generation != _generation
	_generation = generation
	if new_shelf:
		shop_grid.set_offers(payload.get("offers", []), true)
	else:
		shop_grid.refresh_availability()
	var specialization: Dictionary = payload.get("battle_specialization", {})
	var wave := int(payload.get("wave_number", 0))
	if wave != _specialization_wave:
		_specialization_wave = wave
		if _active_tab == "specialization": _active_tab = "shop"
	specialization_panel.configure(specialization, int(payload.get("gold", 0)))
	if specialization.is_empty() and _active_tab == "specialization": _active_tab = "shop"
	var remaining := 0
	for offer in shop_grid.offers:
		if not bool(offer.get("purchased", false)): remaining += 1
	_stock.text = L10n.text("ui.bank.shop.remaining") % [remaining, shop_grid.offers.size()]
	_buy_all.disabled = remaining == 0 or flow == null or flow.is_loan_dialog_open()
	_refresh.text = L10n.text("ui.bank.shop.reroll_price") % int(payload.get("refresh_cost", 0))
	_refresh.disabled = int(payload.get("gold", 0)) < int(payload.get("refresh_cost", 0))
	FinanceUIStyle.bank_button(_refresh, false, false)
	if bool(payload.get("strong_refresh", false)):
		_refresh.text = "ui.bank.shop.power_reroll"
		_refresh.add_theme_stylebox_override("normal", _refresh_glow)
		_refresh.add_theme_stylebox_override("hover", _refresh_glow)
		_refresh.tooltip_text = "ui.bank.shop.power_reroll_tooltip"
	else:
		var free_refreshes := int(payload.get("free_refreshes_remaining", 0))
		if free_refreshes > 0: _refresh.text = L10n.text("ui.shop.free_rerolls") % free_refreshes
		_refresh.tooltip_text = "ui.shop.free_rerolls_tooltip" if free_refreshes > 0 else ""
		_refresh.remove_theme_color_override("font_hover_color")
	_refresh_workbench_if_needed()
	if new_shelf:
		_feedback.text = "ui.bank.ready_hint"
	_sync_live_trade()
	loan_presentation.configure(payload.get("goblin_loan",{}))
	_layout()


func _process(delta: float) -> void:
	if _tooltip != null and _tooltip.visible:
		_fit_tooltip(_tooltip_mouse_position)
		_tooltip_layout_frames = maxi(0, _tooltip_layout_frames - 1)
		_tooltip.modulate.a = 1.0 if _tooltip_layout_frames == 0 else 0.0
	if not visible or not bool(payload.get("strong_refresh", false)): return
	_glow_time += delta
	var color := Color.from_hsv(fmod(_glow_time * 0.18, 1.0), 0.55, 1.0)
	_refresh_glow.modulate_color = Color.WHITE.lerp(color, 0.22)
	_refresh.add_theme_color_override("font_color", color)
	_refresh.add_theme_color_override("font_hover_color", color)


func _sync_live_trade() -> void:
	var offer: Dictionary = payload.get("goblin_trade", {})
	if offer.is_empty():
		if not _live_trade_token.is_empty():
			_live_trade_token = ""
			cancel_trade("resolved")
		return
	var token := str(offer.get("token", ""))
	if token == _live_trade_token: return
	_live_trade_token = token
	present_trade(L10n.record_text(offer, "speech"), L10n.record_text(offer, "body"), L10n.record_text(offer, "detail"))
	trade_presentation._yes.tooltip_text = L10n.record_text(offer, "body")
	if not L10n.source(str(offer.detail)).is_empty():
		trade_presentation._yes.tooltip_text += "\n" + L10n.source(str(offer.detail))
	if str(offer.id) == "strong_refresh":
		trade_presentation._yes.tooltip_text += L10n.text("ui.bank.deposit_ownership_hint")
	trade_presentation.configure_offer(offer)
	_layout()


func show_popup() -> void:
	_sale_layer.hide()
	_tooltip.hide()
	_enchantment_notice.hide()
	_enchantment_notice_shown = false
	show()
	if _room_close == null:
		_room_close = Button.new()
		_room_close.text = "Esc"
		_room_close.z_index = 10
		_room_close.size = Vector2(92, 42)
		_room_close.pressed.connect(handle_back_request)
		add_child(_room_close)
	if not room_station.is_empty():
		_select_tab("enchant" if room_station == "enchant" else "shop")
	_layout()


func hide_popup() -> void:
	_enchantment_notice.hide()
	cancel_trade("finance_closed")
	hide()
	_sale_layer.hide()
	_tooltip.hide()
	if flow != null: flow.clear_stat_preview()


func _sync_loan_visibility() -> void:
	if loan_presentation != null: loan_presentation.visible = not _quick_mode and is_visible_in_tree() and main_panel.is_visible_in_tree()


func present_trade(speech: String, body: String, detail: String = "") -> void:
	# Also used by the isolated visual review.
	if trade_presentation == null:
		trade_presentation = GoblinTradePresentation.new()
		trade_presentation.finance_skin = true
		trade_presentation.z_index = 31
		main_panel.add_child(trade_presentation)
		main_panel.move_child(trade_presentation, economy_log.get_index())
		trade_presentation.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		trade_presentation.cancelled.connect(_on_trade_cancelled)
		trade_presentation.choice_made.connect(_on_trade_choice)
	trade_presentation.present(speech, body, detail)
	_layout()


func cancel_trade(reason: String) -> void:
	if trade_presentation != null: trade_presentation.cancel(reason)


func _on_trade_cancelled(reason: String) -> void:
	if reason in ["rejected", "accepted", "purchase", "sale", "refresh", "resolved"]:
		if flow != null: flow.clear_stat_preview()
	if not _live_trade_token.is_empty():
		_live_trade_token = ""
		if flow != null: flow.cancel_goblin_trade()
	_layout()
	trade_cancelled.emit(reason)


func _on_trade_choice(accepted: bool) -> void:
	trade_choice_made.emit(accepted)
	if not accepted or _live_trade_token.is_empty() or flow == null: return
	var result := flow.accept_goblin_trade(_live_trade_token)
	if bool(result.get("success", false)):
		_live_trade_token = ""
		cancel_trade("accepted")
		if flow.get_current_state() == MainFlowCoordinator.STATE_FINANCE_POPUP:
			configure(flow.get_preparation_payload())
			_feedback_message(L10n.text("ui.bank.trade_accepted"), true)
	else:
		show_error(str(result.get("reason", "trade_expired")))
		flow.cancel_goblin_trade()
		_live_trade_token = ""
		cancel_trade("expired")


func set_safe_rect(rect: Rect2) -> void:
	_safe_rect = rect
	if main_panel != null: _layout()


func show_error(code: String) -> void:
	_feedback_message(FinanceUIStyle.reason(code), false)


func _build() -> void:
	scene_background = TextureRect.new()
	scene_background.name = "BankSceneBackground"
	scene_background.texture = BACKGROUND
	scene_background.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	scene_background.mouse_filter = Control.MOUSE_FILTER_IGNORE
	scene_background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(scene_background)
	main_panel = Panel.new()
	main_panel.name = "MainPanel"
	main_panel.add_theme_stylebox_override("panel", FinanceFrameSkin.box())
	add_child(main_panel)
	_scene_shop_back = _scene_surface("panel")
	_scene_shop_back.hide()
	_scene_enchant_back = _scene_surface("panel")
	_scene_footer_back = _scene_surface("slim")
	_title = _label("ui.bank.title", main_panel, 37, FinanceUIStyle.TEXT)
	_summary = _label("", main_panel, 22, FinanceUIStyle.GOLD)
	_summary.hide()
	_summary.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_summary.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_summary.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	portrait = BankCounterPortrait.new()
	portrait.size_flags_vertical = Control.SIZE_EXPAND_FILL
	main_panel.add_child(portrait)
	_away_sign = PanelContainer.new()
	_away_sign.name = "ShopkeeperAwaySign"
	_away_sign.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_away_sign.add_theme_stylebox_override("panel", FinanceFrameSkin.box("selected", 16))
	main_panel.add_child(_away_sign)
	var sign_text := _label("ui.quick_shop.away", _away_sign, 27, FinanceUIStyle.GOLD)
	sign_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sign_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_away_sign.hide()
	_tabs = HBoxContainer.new()
	_tabs.add_theme_constant_override("separation", 8)
	main_panel.add_child(_tabs)
	for entry in [["shop", "ui.common.buy"], ["enchant", "ui.common.enchantments"]]:
		var tab := _button(entry[1], _tabs)
		tab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tab.pressed.connect(_select_tab.bind(entry[0]))
		_tab_buttons[entry[0]] = tab
	_shop = Control.new()
	main_panel.add_child(_shop)
	shop_grid = VirtualShopGrid.new()
	_shop.add_child(shop_grid)
	shop_grid.purchase_requested.connect(_buy)
	shop_grid.preview_requested.connect(func(offer):
		if flow != null: flow.set_stat_preview_from_offer(offer)
	)
	shop_grid.preview_cleared.connect(func():
		if flow != null: flow.clear_stat_preview()
	)
	_stock = _label("", _shop, 20, FinanceUIStyle.MUTED)
	_refresh = _button("ui.common.reroll", _shop)
	_refresh.pressed.connect(_refresh_shop)
	_buy_all = _button("ui.shop.buy_all", _shop)
	_buy_all.tooltip_text = "ui.shop.buy_all_tooltip"
	_buy_all.pressed.connect(_buy_all_offers)
	_enchant_scroll = preload("res://scripts/ui/touch_scroll_container.gd").new()
	FinanceUIStyle.bank_scroll(_enchant_scroll)
	main_panel.add_child(_enchant_scroll)
	workbench = EnchantmentWorkbench.new()
	workbench.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	workbench.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_enchant_scroll.add_child(workbench)
	workbench.sale_requested.connect(_open_sale)
	workbench.feedback_requested.connect(_feedback_message)
	workbench.tooltip_requested.connect(_show_tooltip)
	workbench.tooltip_hidden.connect(func(): _tooltip.hide())
	_specialization_tab = _button("ui.bank.specialization.tab_available", _tabs)
	_specialization_tab.name = "SpecializationEntry"
	_specialization_tab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_specialization_tab.pressed.connect(_select_tab.bind("specialization"))
	_specialization_tab.hide()
	specialization_panel = BattleSpecializationPanel.new()
	specialization_panel.name = "BattleSpecializationPanel"
	main_panel.add_child(specialization_panel)
	specialization_panel.purchase_requested.connect(_buy_specialization)
	specialization_panel.hide()
	_feedback = _label("", main_panel, 20, FinanceUIStyle.MUTED)
	_feedback.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_feedback.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	start_button = _button("ui.bank.next_wave", main_panel)
	FinanceUIStyle.bank_button(start_button, true, false)
	start_button.pressed.connect(_request_next_wave)
	_build_enchantment_notice()
	if show_economy_log:
		economy_log = EconomyLogPanel.new()
		economy_log.name = "FinanceLog"
		main_panel.add_child(economy_log)
	_build_sale_dialog()
	_tooltip = PanelContainer.new()
	_tooltip.add_theme_stylebox_override("panel", FinanceFrameSkin.box("panel", 12))
	_tooltip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tooltip.z_index = 20
	GameTooltipLayer.for_owner(main_panel).add_child(_tooltip)
	_tooltip_text = RichTextLabel.new()
	_tooltip_text.bbcode_enabled = true
	_tooltip_text.add_theme_color_override("default_color", FinanceUIStyle.TEXT)
	_tooltip_text.scroll_active = false
	_tooltip_text.mouse_filter = Control.MOUSE_FILTER_IGNORE
	GameTooltipLayer.apply_pixel_text(_tooltip_text)
	_tooltip_text.add_theme_font_size_override("normal_font_size", 16)
	_tooltip_text.add_theme_constant_override("line_separation", 4)
	_tooltip.add_child(_tooltip_text)
	_tooltip.hide()
	var loan_layer := CanvasLayer.new()
	loan_layer.name = "LoanLayer"
	loan_layer.layer = 32
	add_child(loan_layer)
	loan_presentation = GoblinLoanPresentation.new()
	loan_presentation.name = "GoblinLoanPresentation"
	loan_layer.add_child(loan_presentation)
	loan_presentation.error_requested.connect(show_error)
	visibility_changed.connect(_sync_loan_visibility)
	main_panel.visibility_changed.connect(_sync_loan_visibility)
	_sync_loan_visibility()


func _build_enchantment_notice() -> void:
	_enchantment_notice = PanelContainer.new()
	_enchantment_notice.name = "UnusedEnchantmentNotice"
	_enchantment_notice.z_index = 30
	_enchantment_notice.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var style := FinanceFrameSkin.box("dialog", 18)
	style.content_margin_top = 14
	style.content_margin_bottom = 14
	_enchantment_notice.add_theme_stylebox_override("panel", style)
	main_panel.add_child(_enchantment_notice)
	var body := VBoxContainer.new()
	body.mouse_filter = Control.MOUSE_FILTER_IGNORE
	body.add_theme_constant_override("separation", 10)
	_enchantment_notice.add_child(body)
	var message := _label("ui.bank.unused_enchantment_notice", body, 24, FinanceUIStyle.TEXT)
	message.mouse_filter = Control.MOUSE_FILTER_IGNORE
	message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var hint := _label("ui.bank.unused_enchantment_dismiss", body, 16, Color("8b9089"))
	hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_enchantment_notice.hide()
	_enchantment_notice.resized.connect(_layout_enchantment_notice)


func _has_unused_enchantments() -> bool:
	if flow == null: return false
	var player := flow.get_bound_player()
	var loadout := flow.get_bound_loadout()
	if player == null or loadout == null or player.item_inventory == null: return false
	if player.item_inventory.get_available_items().is_empty(): return false
	for weapon in loadout.get_weapon_instances():
		if weapon.has_available_attachment_slot(): return true
	return false


func _request_next_wave() -> void:
	if _quick_mode and flow != null:
		flow.close_quick_enchantment()
		return
	if flow == null or _sale_layer.visible or flow.get_current_state() != MainFlowCoordinator.STATE_FINANCE_POPUP: return
	if not _enchantment_notice_shown and _has_unused_enchantments():
		_enchantment_notice_shown = true
		_tooltip.hide()
		_enchantment_notice.show()
		_layout_enchantment_notice()
		return
	_enchantment_notice.hide()
	flow.close_finance_popup()


func _layout_enchantment_notice() -> void:
	if _enchantment_notice == null or not _enchantment_notice.visible: return
	_enchantment_notice.size = Vector2(minf(440, main_panel.size.x - 32), 0)
	var button_rect := start_button.get_rect()
	_enchantment_notice.position = Vector2(
		clampf(button_rect.end.x - _enchantment_notice.size.x, 16, maxf(16, main_panel.size.x - _enchantment_notice.size.x - 16)),
		button_rect.position.y - _enchantment_notice.size.y - 14
	).round()


func _build_sale_dialog() -> void:
	_sale_layer = Control.new()
	_sale_layer.z_index = 40
	_sale_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	main_panel.add_child(_sale_layer)
	var dimmer := ColorRect.new()
	dimmer.color = Color(FinanceFrameSkin.PALETTE.SHADOW, 0.88)
	dimmer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_sale_layer.add_child(dimmer)
	_sale_box = PanelContainer.new()
	_sale_box.add_theme_stylebox_override("panel", FinanceFrameSkin.box("dialog", 20))
	_sale_layer.add_child(_sale_box)
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 12)
	_sale_box.add_child(body)
	var sale_heading := HBoxContainer.new()
	sale_heading.add_theme_constant_override("separation", 12)
	body.add_child(sale_heading)
	_sale_icon = TextureRect.new()
	_sale_icon.custom_minimum_size = Vector2(36, 36)
	_sale_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_sale_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	var icon_well := PanelContainer.new()
	icon_well.add_theme_stylebox_override("panel", FinanceFrameSkin.box("slot", 6))
	sale_heading.add_child(icon_well)
	icon_well.add_child(_sale_icon)
	_label("ui.bank.sale.confirm", sale_heading, 26, FinanceUIStyle.TEXT)
	var details := PanelContainer.new()
	details.size_flags_vertical = Control.SIZE_EXPAND_FILL
	details.add_theme_stylebox_override("panel", FinanceFrameSkin.box("input", 12))
	body.add_child(details)
	_sale_text = RichTextLabel.new()
	_sale_text.bbcode_enabled = true
	_sale_text.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_sale_text.add_theme_color_override("default_color", FinanceUIStyle.TEXT)
	_sale_text.add_theme_font_size_override("normal_font_size", 16)
	_sale_text.add_theme_constant_override("line_separation", 3)
	FinanceFrameSkin.scrollbar(_sale_text.get_v_scroll_bar())
	details.add_child(_sale_text)
	_sale_items = HBoxContainer.new()
	_sale_items.add_theme_constant_override("separation", 8)
	body.add_child(_sale_items)
	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", 12)
	body.add_child(actions)
	var cancel := _button("ui.common.cancel", actions)
	cancel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cancel.pressed.connect(func(): _sale_layer.hide())
	_sale_confirm = _button("ui.bank.sale.confirm", actions)
	FinanceUIStyle.bank_button(_sale_confirm, true)
	_sale_confirm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_sale_confirm.pressed.connect(_confirm_sale)
	_sale_layer.hide()


func _scene_surface(kind: String) -> Panel:
	var panel := Panel.new()
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_theme_stylebox_override("panel", FinanceFrameSkin.box(kind))
	main_panel.add_child(panel)
	return panel


func _layout() -> void:
	_scene_wide = FinanceSceneLayout.supports(get_viewport_rect().size)
	portrait.background_counter = true
	if _room_close != null:
		_room_close.visible = not room_station.is_empty()
		_room_close.position = Vector2(maxf(16, _safe_rect.end.x - 126), 78)
	_summary.hide()
	for panel in [_scene_enchant_back, _scene_footer_back]:
		panel.visible = _scene_wide
	if _scene_wide:
		scene_background.visible = room_station.is_empty()
		main_panel.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
		FinanceSceneLayout.arrange(self)
		_layout_enchantment_notice()
		_apply_quick_mode()
		_layout_room_station()
		return
	main_panel.add_theme_stylebox_override("panel", FinanceFrameSkin.box())
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	main_panel.position = _safe_rect.position
	main_panel.size = _safe_rect.size
	var w := main_panel.size.x
	var h := main_panel.size.y
	var loan_space := loan_presentation.reserved_height() if loan_presentation != null else 0.0
	var footer_bottom := h-loan_space
	_compact = w < 700
	var short_window := get_viewport().get_visible_rect().size.y < 480
	var edge := 20.0
	var column_gap := 12.0 if _compact else 16.0
	FinanceUIStyle.label(_title, 30 if short_window else 37)
	_place(_title, Rect2(edge, 6 if short_window else 12, w - edge * 2, 26 if short_window else 30))
	var body_y := 36.0 if short_window else 48.0
	if short_window and loan_space>0 and _compact:
		_place(_title,Rect2(edge,4,w - edge * 2,22))
		body_y = 32.0
	var body_bottom := footer_bottom - (46.0 if short_window else 60.0)
	var bank_width := clampf(w * 0.23, 112.0, 150.0) if _compact else 226.0
	var work_x := edge + bank_width + column_gap
	var work_w := w - work_x - edge
	_place(_tabs, Rect2(work_x, body_y, work_w, 28 if short_window else 30))
	var content_y := body_y + (34.0 if short_window else 40.0)
	var content_h := maxf(24, body_bottom - content_y)
	var actor_size := minf(BankCounterPortrait.FRAME_SIZE, minf(bank_width, content_h))
	var actor := Rect2(edge, body_bottom - actor_size, actor_size, actor_size)
	portrait.show()
	_place(portrait, actor)
	if trade_presentation != null and trade_presentation.is_active():
		var trade_height := minf(trade_presentation.get_preferred_height(bank_width), maxf(82, content_h - actor_size))
		trade_presentation.arrange(Rect2(edge, body_y, bank_width, trade_height), actor, Rect2(Vector2.ZERO, main_panel.size))
	_place(_shop, Rect2(work_x, content_y, work_w, content_h))
	_place(_enchant_scroll, Rect2(work_x, content_y, work_w, content_h))
	workbench.custom_minimum_size.y = 296
	var separate_shop_row := short_window and work_w < 360
	_place(shop_grid, Rect2(0, 0, work_w, maxf(16, content_h if short_window and not separate_shop_row else content_h - 38)))
	var shop_footer_y := content_h + 8 if short_window and not separate_shop_row else content_h - 30
	# The short layout shares this row with the next-wave button.
	var action_width := minf(136, (work_w - (162 if short_window and not separate_shop_row else 8)) * 0.5)
	_refresh.clip_text = short_window
	_buy_all.clip_text = short_window
	_place(_stock, Rect2(0, shop_footer_y, maxf(0, work_w - action_width * 2 - 16), 28))
	_stock.visible = work_w >= 420
	_place(_buy_all, Rect2(0 if short_window else work_w - action_width * 2 - 8, shop_footer_y, action_width, 28))
	_place(_refresh, Rect2(action_width + 8 if short_window else work_w - action_width, shop_footer_y, action_width, 28))
	_place(_feedback, Rect2(84, footer_bottom - 50, maxf(50, w - 252), 38))
	_feedback.visible = not short_window
	_place(start_button, Rect2(w - 154, footer_bottom - 38 if short_window else footer_bottom - 50, 134, 30 if short_window else 36))
	if economy_log != null:
		_place(economy_log, Rect2(Vector2.ZERO, main_panel.size))
		economy_log.apply_finance_layout(Rect2(edge, body_y, w - edge * 2, body_bottom - body_y), Rect2(edge, start_button.position.y, 52, start_button.size.y))
	var sale_size := Vector2(minf(560, w - 32), minf(440, h - 32))
	_place(_sale_box, Rect2((Vector2(w, h) - sale_size) * 0.5, sale_size))
	_select_tab(_active_tab)
	if loan_presentation != null: loan_presentation.arrange(main_panel.get_global_rect())
	_layout_enchantment_notice()
	_apply_quick_mode()


func _layout_room_station() -> void:
	_scene_shop_back.visible = room_station == "bank" and _active_tab == "shop"
	if trade_presentation != null:
		trade_presentation.visible = room_station != "enchant"
	if room_station == "bank":
		_place(_scene_shop_back, _shop.get_rect().grow(12))
		start_button.hide()
		economy_log.hide()
		_feedback.hide()
	if room_station != "enchant":
		return
	var extent := Vector2(minf(900.0, _safe_rect.size.x - 48), minf(600.0, _safe_rect.size.y - 164))
	var frame := Rect2(_safe_rect.get_center() - extent * 0.5, extent)
	_place(_scene_enchant_back, frame)
	_place(_enchant_scroll, frame.grow(-24))
	for control: Control in [portrait, _tabs, _scene_footer_back, _shop, start_button, economy_log, _feedback]:
		control.hide()
	loan_presentation.hide()
	_place_room_title(_tab_buttons["enchant"].text, Rect2(frame.position - Vector2(0, 50), Vector2(extent.x, 44)))


func _place_room_title(title: String, rect: Rect2) -> void:
	FinanceUIStyle.label(_title, 30, FinanceUIStyle.GOLD)
	_title.text = title
	_place(_title, rect)


func _apply_quick_mode() -> void:
	_away_sign.visible = _quick_mode
	if not _quick_mode: return
	portrait.hide()
	_stock.hide()
	_refresh.hide()
	loan_presentation.hide()
	var actor := portrait.get_rect()
	var width := minf(300, maxf(112, actor.size.x))
	_place(_away_sign, Rect2(actor.get_center() - Vector2(width / 2, 40), Vector2(width, 100)))
	if MobileProfile.is_mobile():
		var left := portrait.position.x
		var right := _shop.position.x - 16.0
		_away_sign.size.x = minf(width, maxf(112.0, right - left))
		var column_right := right
		_away_sign.position.x = roundf(left + (column_right - left - _away_sign.size.x) * 0.5)
		if _scene_wide:
			var arch_center_x := scene_background.position.x + scene_background.size.x * (300.0 / 1672.0)
			_away_sign.position.x = roundf(arch_center_x - _away_sign.size.x * 0.5)


func _select_tab(tab: String) -> void:
	if _quick_mode and tab not in ["shop", "enchant"]: tab = "enchant"
	if tab == "specialization" and specialization_panel.offer.is_empty(): tab = "shop"
	_active_tab = tab
	_refresh_workbench_if_needed()
	_scene_enchant_back.visible = _scene_wide and tab == "enchant"
	_shop.visible = tab == "shop"
	_scene_shop_back.visible = _scene_wide and room_station == "bank" and tab == "shop"
	_enchant_scroll.visible = tab == "enchant"
	_specialization_tab.visible = not specialization_panel.offer.is_empty()
	var purchased := bool(specialization_panel.offer.get("purchased", false))
	_specialization_tab.text = L10n.text("ui.bank.specialization." + (("tab_short_purchased" if purchased else "tab_short_available") if _compact else ("tab_purchased" if purchased else "tab_available")))
	FinanceUIStyle.bank_tab(_specialization_tab, tab == "specialization")
	if tab != "specialization": _specialization_tab.add_theme_color_override("font_color", FinanceUIStyle.GOLD)
	specialization_panel.visible = tab == "specialization" and _specialization_tab.visible
	_place(specialization_panel, _shop.get_rect())
	specialization_panel.arrange()
	for key in _tab_buttons:
		var button: Button = _tab_buttons[key]
		button.show()
		FinanceUIStyle.bank_tab(button, key == tab)
	if _tooltip != null: _tooltip.hide()
	if flow != null: flow.clear_stat_preview()
	_apply_quick_mode()


func _refresh_workbench_if_needed() -> void:
	if _workbench_dirty and _active_tab == "enchant":
		_workbench_dirty = false
		workbench.refresh()


func _buy_all_offers() -> void:
	if flow == null or _buy_all.disabled: return
	_buy_all.disabled = true
	var result := flow.purchase_all_shop_offers()
	if bool(result.get("success", false)):
		if int(result.purchased) > 0: cancel_trade("purchase")
		_feedback_message(L10n.text("ui.shop.buy_all_done") % [int(result.purchased), int(result.spent)], int(result.purchased) > 0)
	else:
		show_error(str(result.get("reason", "")))
	_buy_all.disabled = flow.is_loan_dialog_open() or shop_grid.offers.all(func(offer): return bool(offer.get("purchased", false)))


func _buy(offer: Dictionary) -> void:
	if flow == null: return
	var result := flow.submit_shop_purchase(offer, "shop")
	if bool(result.get("success", false)):
		cancel_trade("purchase")
		_feedback_message(L10n.text("ui.bank.purchase_done_prefix") + L10n.record_text(offer, "display_name"), true)
	else: show_error(str(result.get("reason", "")))


func _buy_specialization(token: String, choice_id: String) -> void:
	if flow == null: return
	var result := flow.purchase_battle_specialization(token, choice_id)
	if bool(result.get("success", false)):
		_feedback_message(L10n.text("ui.bank.purchase_done_prefix") + L10n.text(str(result.name_key)), true)
	else:
		show_error(str(result.get("reason", "")))
		specialization_panel.refresh()


func _on_locale_changed() -> void:
	if payload.is_empty() or not is_node_ready():
		return
	# Existing generation and arrival IDs prevent rerolls and replayed payouts.
	configure(payload)
	var offer: Dictionary = payload.get("goblin_trade", {})
	if not offer.is_empty():
		trade_presentation._speech_text.text = L10n.record_text(offer, "speech")
		trade_presentation._body.text = L10n.record_text(offer, "body")
		trade_presentation._yes.tooltip_text = L10n.record_text(offer, "body")


func _refresh_shop() -> void:
	if flow == null: return
	var result := flow.request_shop_refresh()
	if bool(result.get("success", false)):
		cancel_trade("refresh")
		_feedback_message(L10n.text("ui.bank.power_reroll_done") if bool(result.get("strong_refresh", false)) else L10n.text("ui.bank.reroll_done"), true)
	else: show_error(str(result.get("reason", "")))


func _open_sale(kind: String, id: String) -> void:
	_quote = flow.get_inventory_sale_quote(kind, id)
	if not bool(_quote.get("success", false)):
		show_error(str(_quote.get("reason", "")))
		return
	_tooltip.hide()
	var sale_extent := 32.0 if kind == "enchantment" else 36.0
	# Reset a reused dialog's previous binding so weapon/enchantment tiers stay distinct.
	ItemIconArt.bind_texture(_sale_icon, null)
	_sale_icon.custom_minimum_size = Vector2.ONE * sale_extent
	ItemIconArt.bind_texture(_sale_icon, FinanceUIStyle.item_icon(str(_quote.get("icon", ""))), false, sale_extent, null, sale_extent)
	for child in _sale_items.get_children():
		_sale_items.remove_child(child)
		child.queue_free()
	_sale_items.visible = kind == "weapon" and not (_quote.get("returned_ids", []) as Array).is_empty()
	if _sale_items.visible:
		_label("ui.bank.return_to_inventory", _sale_items, 20, FinanceUIStyle.MUTED)
		for returned_id in _quote.get("returned_ids", []):
			var returned_item := flow.get_bound_player().item_inventory.find_item(str(returned_id))
			var icon := TextureRect.new()
			icon.custom_minimum_size = Vector2(32, 32)
			icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			icon.texture = FinanceUIStyle.item_icon(str(returned_item.get("icon", "")))
			icon.tooltip_text = L10n.source(str(returned_item.get("display_name", "")))
			var well := PanelContainer.new()
			well.add_theme_stylebox_override("panel", FinanceFrameSkin.box("slot", 4))
			_sale_items.add_child(well)
			well.add_child(icon)
			ItemIconArt.bind_texture(icon, icon.texture, false, 32.0, null, 32.0)
	var lines: Array[String] = ["[b]%s[/b]" % L10n.source(str(_quote.get("display_name", "")))]
	if kind == "weapon":
		lines.append(L10n.text("ui.bank.sale.weapon_breakdown") % [int(_quote.get("level", 1)), int(_quote.get("base_value", 0)), int(_quote.get("upgrade_value", 0))])
		if int(_quote.get("title_bonus", 0)) > 0: lines.append(L10n.text("ui.bank.sale.title_bonus") % [L10n.source(_quote.get("title", "")), int(_quote.get("title_bonus", 0))])
		var returned: Array[String] = []
		for item_name in _quote.get("returned_items", []): returned.append(L10n.source(item_name))
		lines.append(L10n.text("ui.bank.sale.returned_enchantments_prefix") + (", ".join(returned) if not returned.is_empty() else L10n.text("ui.common.none")))
	else:
		var detail := ItemInventoryCard.new()
		detail.item_instance = flow.get_bound_player().item_inventory.find_item(id)
		lines.append(detail._build_tooltip(false))
		detail.free()
	lines.append(HumanityEconomy.sale_tooltip(_quote))
	lines.append("[color=#%s]%s[/color]" % [FinanceUIStyle.GOLD.to_html(false), L10n.text("ui.bank.sale.proceeds") % int(_quote.get("total", 0))])
	_sale_text.text = "\n\n".join(lines)
	_sale_text.scroll_to_line(0)
	_sale_confirm.text = L10n.text("ui.bank.sale.price") % int(_quote.get("total", 0))
	_sale_layer.show()
	_sale_confirm.grab_focus()


func _confirm_sale() -> void:
	if not _sale_layer.visible or _quote.is_empty(): return
	var result := flow.submit_inventory_sale(str(_quote.get("kind", "")), str(_quote.get("target_id", "")), str(_quote.get("quote_token", "")))
	_sale_layer.hide()
	_quote.clear()
	if bool(result.get("success", false)):
		cancel_trade("sale")
		_feedback_message(L10n.text("ui.enchantment.sale_done") % int(result.get("gold_gained", 0)), true)
	else: show_error(str(result.get("reason", "")))


func _show_tooltip(content: String) -> void:
	if _sale_layer.visible: return
	var viewport_size := get_viewport_rect().size
	var tooltip_size := Vector2(minf(310, viewport_size.x - 24), 0)
	_tooltip_text.size.x = maxf(tooltip_size.x - 24, 1)
	_tooltip_text.text = content
	_tooltip.size.x = tooltip_size.x
	# Keep the first wrapping/layout pass invisible instead of flashing at a corner.
	_tooltip_layout_frames = 2
	_tooltip.modulate.a = 0.0
	_tooltip.show()
	_fit_tooltip(_tooltip_mouse_position)


func _fit_tooltip(mouse: Vector2) -> void:
	if not _tooltip.visible: return
	var viewport_size := get_viewport_rect().size
	var tooltip_size := Vector2(minf(310, viewport_size.x - 24), minf(float(_tooltip_text.get_content_height()) + 24, viewport_size.y - 24))
	var point := mouse + Vector2(14, 14)
	if point.x + tooltip_size.x > viewport_size.x - 12:
		point.x = mouse.x - tooltip_size.x - 14
	point.x = clampf(point.x, 12, viewport_size.x - tooltip_size.x - 12)
	point.y = clampf(point.y, 12, viewport_size.y - tooltip_size.y - 12)
	_place(_tooltip, Rect2(point, tooltip_size))


func _feedback_message(message: String, success: bool) -> void:
	_feedback.text = message
	FinanceUIStyle.label(_feedback, 20, FinanceUIStyle.GREEN if success else Color("e1a184"))
	if get_viewport().get_visible_rect().size.y < 480:
		# The removed summary no longer reserves a notification row above tabs.
		_place(_feedback, Rect2(84, start_button.position.y + 4, maxf(40, start_button.position.x - 92), 22))
		_feedback.show()
		_notice_timer.start()


func handle_back_request() -> bool:
	if visible and _quick_mode and flow != null and flow.current_state == MainFlowCoordinator.STATE_QUICK_ENCHANTMENT:
		flow.close_quick_enchantment()
		return true
	if not visible or flow == null or flow.get_current_state() != MainFlowCoordinator.STATE_FINANCE_POPUP:
		return false
	if loan_presentation.is_active():
		loan_presentation.dismiss_quote()
	elif _sale_layer.visible:
		_sale_layer.hide()
	else:
		_tooltip.hide()
		if room_station.is_empty():
			flow.request_esc_overlay()
		else:
			room_back_requested.emit()
	return true


func _input(event: InputEvent) -> void:
	if _enchantment_notice != null and _enchantment_notice.is_visible_in_tree() and flow != null and flow.get_current_state() == MainFlowCoordinator.STATE_FINANCE_POPUP:
		if event is InputEventKey and (event.keycode == KEY_SPACE or event.physical_keycode == KEY_SPACE):
			if event.pressed and not event.echo: _enchantment_notice.hide()
			get_viewport().set_input_as_handled()
			return
		if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
			_enchantment_notice.hide()
			# The next-wave button still receives this click and opens the challenge.
			if not start_button.get_global_rect().has_point(event.position):
				get_viewport().set_input_as_handled()
			return
	if event is InputEventMouseMotion and get_viewport_rect().has_point(event.position):
		# Use the pointer event that opens the tooltip, in viewport coordinates.
		_tooltip_mouse_position = event.position
	if MobileProfile.is_mobile() and event is InputEventScreenTouch and event.pressed:
		_tooltip_mouse_position = event.position
	if event is InputEventKey and not event.echo and event.is_action_pressed("ui_cancel") and handle_back_request():
		get_viewport().set_input_as_handled()
		return
	if event is InputEventMouseButton and event.button_index==MOUSE_BUTTON_LEFT and event.pressed:
		_observe_disabled_purchase(event.position)


func _observe_disabled_purchase(point: Vector2) -> void:
	if not is_visible_in_tree() or not main_panel.is_visible_in_tree() or flow == null or flow.get_current_state()!=MainFlowCoordinator.STATE_FINANCE_POPUP: return
	if _sale_layer.visible or loan_presentation.is_active() or not _shop.is_visible_in_tree(): return
	if economy_log.panel.visible and economy_log.panel.get_global_rect().has_point(point): return
	if not shop_grid.scroll.get_global_rect().has_point(point): return
	for card: PreparationOfferCard in shop_grid._pool:
		if card.is_visible_in_tree() and card.buy_button.disabled and card.buy_button.get_global_rect().has_point(point):
			if flow.record_loan_purchase_attempt(card.offer): get_viewport().set_input_as_handled()
			return


func _label(caption: String, parent: Control, font_size: int, color: Color) -> Label:
	var control := WrappedTooltipLabel.new()
	control.text = caption
	FinanceUIStyle.label(control, font_size, color)
	parent.add_child(control)
	return control


func _button(caption: String, parent: Control) -> Button:
	var control := Button.new()
	control.text = caption
	control.custom_minimum_size.y = 28
	FinanceUIStyle.bank_button(control)
	parent.add_child(control)
	return control


func _place(control: Control, rect: Rect2) -> void:
	control.position = rect.position
	control.size = rect.size
