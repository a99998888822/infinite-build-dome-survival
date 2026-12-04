extends CanvasLayer
## A modal on Android only; the native SDK owns its authorization screens.

const ACCOUNT_FONT := preload("res://assets/font/ark-pixel-12px-monospaced-zh_cn.otf")
var session: Node
var cloud: Node
var _overlay: Control
var _status: Label
var _consent: CheckBox
var _primary: Button
var _logout: Button
var _close: Button
var _policy: Button
var _agreement: Button
var _last_state := ""
var _last_can_enter := false
var _panel: PanelContainer
var _cloud_status: Label
var _cloud_retry: Button
var _cloud_offline: Button
var _cloud_choices: VBoxContainer
var _choice_signature := ""
var _scroll: ScrollContainer
var _last_cloud_can_continue := false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	layer = 110
	if session == null:
		session = TapTapSession
	if cloud == null:
		cloud = CloudSave
	_build_ui()
	session.state_changed.connect(_refresh)
	session.login_required.connect(show_panel)
	cloud.state_changed.connect(_refresh)
	get_viewport().size_changed.connect(_fit_panel)
	_refresh()
	if not session.can_enter_game():
		show_panel()


func show_panel() -> void:
	_overlay.show()
	_refresh()


func is_open() -> bool:
	return _overlay != null and _overlay.visible


func handle_back() -> void:
	if session.can_enter_game():
		_overlay.hide()
	# Pending authentication belongs to TapSDK; never dismiss into gameplay.


func _build_ui() -> void:
	_overlay = Control.new()
	_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_overlay)
	_overlay.hide()
	var shade := ColorRect.new()
	shade.color = Color(0.025, 0.02, 0.015, 0.94)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_overlay.add_child(shade)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_overlay.add_child(center)
	var panel := PanelContainer.new()
	_panel = panel
	_fit_panel()
	var style := StyleBoxFlat.new()
	style.bg_color = Color("282a23")
	style.border_color = Color("b5ab7a")
	style.set_border_width_all(3)
	style.content_margin_left = 42
	style.content_margin_right = 42
	style.content_margin_top = 28
	style.content_margin_bottom = 28
	panel.add_theme_stylebox_override("panel", style)
	panel.add_theme_font_override("font", ACCOUNT_FONT)
	center.add_child(panel)
	var scroll := TouchScrollContainer.new()
	_scroll = scroll
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	panel.add_child(scroll)
	var column := VBoxContainer.new()
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.add_theme_constant_override("separation", 16)
	scroll.add_child(column)
	var title := Label.new()
	title.text = "TapTap 账号"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_override("font", ACCOUNT_FONT)
	title.add_theme_font_size_override("font_size", 42)
	column.add_child(title)
	_status = Label.new()
	_status.custom_minimum_size = Vector2(900, 108)
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_status.add_theme_font_override("font", ACCOUNT_FONT)
	_status.add_theme_font_size_override("font_size", 30)
	column.add_child(_status)
	# Keep cloud recovery actions above account links, including on short screens.
	_cloud_status = Label.new()
	_cloud_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_cloud_status.add_theme_font_override("font", ACCOUNT_FONT)
	_cloud_status.add_theme_font_size_override("font_size", 26)
	column.add_child(_cloud_status)
	_cloud_offline = _button("使用本机存档继续", column, func(): cloud.continue_offline())
	_cloud_retry = _button("同步云存档", column, func(): cloud.retry())
	_cloud_choices = VBoxContainer.new()
	_cloud_choices.add_theme_constant_override("separation", 12)
	column.add_child(_cloud_choices)
	var links := HBoxContainer.new()
	links.alignment = BoxContainer.ALIGNMENT_CENTER
	links.add_theme_constant_override("separation", 24)
	column.add_child(links)
	_policy = _button("隐私政策", links, func(): _open_url(session.policy_url()))
	_agreement = _button("用户协议", links, func(): _open_url(session.agreement_url()))
	_consent = CheckBox.new()
	_consent.text = "我已阅读并同意隐私政策与用户协议"
	# This selects the UI only; consent is persisted after the Continue click.
	_consent.button_pressed = true
	_consent.custom_minimum_size.y = 68
	_consent.add_theme_font_override("font", ACCOUNT_FONT)
	_consent.add_theme_font_size_override("font_size", 30)
	_consent.toggled.connect(func(_checked: bool): _refresh())
	column.add_child(_consent)
	_primary = _button("TapTap 登录", column, _on_primary)
	_logout = _button("切换 TapTap 账号", column, func(): session.logout())
	_close = _button("返回游戏", column, handle_back)
	_button("退出游戏", column, func(): get_tree().quit())
	_fit_panel()


func _fit_panel() -> void:
	if _panel == null: return
	var available := get_viewport().get_visible_rect().size
	_panel.custom_minimum_size = Vector2(minf(1020, available.x - 48), maxf(200, minf(900, available.y - 48)))


func _button(text: String, parent: Node, action: Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size.y = 68
	button.add_theme_font_override("font", ACCOUNT_FONT)
	button.add_theme_font_size_override("font_size", 30)
	button.pressed.connect(action)
	parent.add_child(button)
	return button


func _refresh() -> void:
	if _status == null:
		return
	_status.text = session.status_message
	_consent.visible = not session.has_consent()
	_consent.disabled = not session.configuration_ready() or session.is_busy()
	_policy.disabled = session.policy_url().is_empty()
	_agreement.visible = session.has_user_agreement()
	_consent.text = "我已阅读并同意隐私政策与用户协议" if session.has_user_agreement() else "我已阅读并同意隐私政策"
	_close.visible = session.can_enter_game()
	_primary.text = "退出 TapTap 登录" if session.can_enter_game() else "TapTap 登录"
	if session.has_account() and not session.can_enter_game():
		_primary.text = "重新检查防沉迷"
	if session.state == "checking_compliance":
		_primary.text = "正在进行防沉迷检查…"
	_logout.visible = session.has_account() and not session.can_enter_game()
	_logout.disabled = session.is_busy()
	if not session.has_consent():
		_primary.text = "同意并继续"
	_primary.disabled = session.is_busy() or not session.configuration_ready() \
		or session.state == "unavailable" or (not session.has_consent() and not _consent.button_pressed)
	var show_cloud: bool = cloud.enabled and session.is_authenticated()
	_cloud_status.visible = show_cloud
	_cloud_status.text = cloud.status_message
	_cloud_retry.visible = show_cloud and cloud.state != "conflict"
	_cloud_retry.disabled = cloud.is_busy() or cloud.state == "unavailable"
	_cloud_offline.visible = show_cloud and cloud.can_continue_offline() and not session.can_enter_game()
	if _cloud_offline.visible and not _last_cloud_can_continue:
		_scroll.set_deferred("scroll_vertical", 0)
	_last_cloud_can_continue = _cloud_offline.visible
	_cloud_choices.visible = show_cloud and cloud.state == "conflict"
	var choices: Array = cloud.conflict_options() if _cloud_choices.visible else []
	var signature := JSON.stringify(choices)
	if signature != _choice_signature:
		_choice_signature = signature
		for child in _cloud_choices.get_children():
			_cloud_choices.remove_child(child)
			child.queue_free()
		for i in choices.size():
			var choice: Dictionary = choices[i]
			var progress: Dictionary = choice.progress
			var currencies: Dictionary = progress.get("currencies", {})
			var talent_points := maxi(int(currencies.get("talent_points", currencies.get("camp_currency", 0))), 0)
			var label := "保留本机进度" if choice.get("local", false) else "恢复云端进度 %d" % i
			label += " · 天赋点 %d · 已购天赋 %d" % [talent_points, progress.upgrade_levels.size()]
			_button(label, _cloud_choices, cloud.choose_progress.bind(i))
	if show_cloud:
		_primary.text = "退出 TapTap 登录"
		_logout.visible = false
	if not session.can_enter_game():
		_overlay.show()
	elif session.can_enter_game() and not _last_can_enter:
		_overlay.hide()
	_last_state = session.state
	_last_can_enter = session.can_enter_game()


func _on_primary() -> void:
	if session.is_authenticated():
		session.logout()
	elif not session.has_consent():
		session.accept_consent()
	else:
		session.login()


func _open_url(url: String) -> void:
	if url.begins_with("https://"):
		OS.shell_open(url)
