extends CanvasLayer
class_name MainMenuUIController

const MAIN_MENU_BACKGROUND_TEXTURE_PATH: String = "res://assets/ui/main_menu/bg_main_menu.png"
const CANDLE_FLAME_ORIGIN := Vector2(470, 114)
const MAIN_MENU_TITLE_TEXTURE_PATH: String = "res://assets/ui/main_menu/title_main_menu.png"
const MAIN_MENU_TITLE_SCALES := {
	MAIN_MENU_TITLE_TEXTURE_PATH: 2.0,
	"res://assets/ui/main_menu/title_main_menu_en.png": 1.0,
}
## A 1.45x phone only sees 745 design pixels of height. The authored column is
## 333 (title) + 53 (spacer) + 413 (buttons) = 799, which pushed the Quit button
## past the bottom edge, so the phone trims the band above the buttons instead.
const MOBILE_TITLE_HEIGHT := 264.0
const MOBILE_MIDDLE_SPACER := 24.0
const CHARACTER_SELECT_VIEW: Script = preload("res://scripts/ui/character_select_view.gd")
const QQ_GROUP_URL := "https://qun.qq.com/universal-share/share?ac=1&authKey=wYKpjGPLRH5rawPA0drxcmElNXTxdJPhJXVuXZxqleTHOuKO1CyRG1Gqo0cirhQ4&busi_data=eyJncm91cENvZGUiOiIxMDQyNjczNDIyIiwidG9rZW4iOiJ6dFovRVcxNDFCNHN0L1BBMkpUUzNKMjNzcnFIN0J0dXM0bHY5VnY5c09VNmR6VEpZNmpmUmMvWlE5R0xrSlpaIiwidWluIjoiODY3MTg3MjUwIn0%3D&data=2uJFKmgEKBAxvcbvAkQi6HzDhgWhfXFQhNSCLSl8M0k8fCs_Ouh2iuftRISCkvmyg43YNSUGHrG7fhZ3Ztns8A&svctype=4&tempid=h5_group_info"

var character_view: CharacterSelectView
var dungeon_loading: DungeonLoadingScreen

var _main_flow_coordinator: MainFlowCoordinator = null
var _selected_character_id: String = ""
var _selected_character_record: Dictionary = {}
var _selected_difficulty_id: String = BattleDifficulty.DEFAULT_ID
var _title_base_position := Vector2.ZERO
var _role_select_was_visible := false
var _settings_overlay: Control = null
var _settings_panel: GameSettingsPanel = null
var _music_slider: HSlider = null
var _sfx_slider: HSlider = null
var _resolution_option: OptionButton = null
var _fullscreen_yes_button: Button = null
var _fullscreen_no_button: Button = null
var _music_value_label: Label = null
var _sfx_value_label: Label = null
var _display_settings_note: Label = null
var _settings_tween: Tween = null
var _language_option: OptionButton

@onready var start_page: Control = get_node_or_null("StartPage")
@onready var start_page_background: TextureRect = get_node_or_null("StartPage/Background")
@onready var candle_flame: AnimatedSprite2D = get_node_or_null("StartPage/Background/CandleFlame")
@onready var title_art: TextureRect = get_node_or_null("StartPage/ContentMargin/ContentColumn/TitleArea/TitleCenter/TitleStack/TitleArt")
@onready var start_battle_button: Button = get_node_or_null("StartPage/ContentMargin/ContentColumn/ButtonArea/ButtonCenter/ButtonRow/StartBattleShell/StartBattleButton")
@onready var camp_entry_button: Button = get_node_or_null("StartPage/ContentMargin/ContentColumn/ButtonArea/ButtonCenter/ButtonRow/CampEntryShell/CampEntryButton")
@onready var settings_button: Button = get_node_or_null("StartPage/ContentMargin/ContentColumn/ButtonArea/ButtonCenter/ButtonRow/SettingsShell/SettingsButton")
@onready var quit_button: Button = get_node_or_null("StartPage/ContentMargin/ContentColumn/ButtonArea/ButtonCenter/ButtonRow/QuitShell/QuitButton")
@onready var character_select_page: Control = get_node_or_null("CharacterSelectPage")
@onready var stats_list: Control = null
@onready var weapon_list: NativeHudBox = null
@onready var passive_list: NativeHudBox = null
@onready var difficulty_list: Control = null
@onready var character_details_scroll: ScrollContainer = null
@onready var character_list: NativeHudBox = null
@onready var character_icon: TextureRect = null
@onready var character_name_label: Label = null
@onready var character_description_label: Label = null
@onready var character_stats_label: Label = null
@onready var character_weapon_label: Label = null
@onready var character_passive_label: Label = null
@onready var character_error_label: Label = null
@onready var character_back_button: Button = null
@onready var character_confirm_button: Button = null
@onready var battle_result_panel: RunSettlementPanel = get_node_or_null("BattleResultPanel")

var role_select_backdrop: Control = null


func _ready() -> void:
	dungeon_loading = DungeonLoadingScreen.new()
	dungeon_loading.name = "DungeonLoadingScreen"
	add_child(dungeon_loading)
	dungeon_loading.finished.connect(_on_dungeon_entry_finished)
	_setup_role_select_runtime_ui()
	_apply_start_page_assets()
	_apply_menu_icon_metrics()
	if title_art != null:
		title_art.get_parent().resized.connect(_layout_title_art)
	_create_language_selector()
	L10n.locale_changed.connect(_on_locale_changed)
	_create_settings_ui()
	_create_taptap_entry()
	_create_qq_entry()
	get_viewport().size_changed.connect(_layout_settings)
	get_viewport().size_changed.connect(_on_viewport_resized)
	_setup_menu_atmosphere()
	_apply_mobile_layout()
	if start_battle_button != null and not start_battle_button.pressed.is_connected(_on_start_battle_pressed):
		start_battle_button.pressed.connect(_on_start_battle_pressed)
	if camp_entry_button != null and not camp_entry_button.pressed.is_connected(_on_talents_pressed):
		camp_entry_button.pressed.connect(_on_talents_pressed)
	if settings_button != null and not settings_button.pressed.is_connected(_on_settings_pressed):
		settings_button.pressed.connect(_on_settings_pressed)
	if quit_button != null and not quit_button.pressed.is_connected(_on_quit_pressed):
		quit_button.pressed.connect(_on_quit_pressed)
	if character_back_button != null and not character_back_button.pressed.is_connected(_on_character_back_pressed):
		character_back_button.pressed.connect(_on_character_back_pressed)
	if character_confirm_button != null and not character_confirm_button.pressed.is_connected(_on_character_confirm_pressed):
		character_confirm_button.pressed.connect(_on_character_confirm_pressed)
	if battle_result_panel != null:
		battle_result_panel.back_requested.connect(_on_result_back_pressed)
	call_deferred("_bind_to_main_flow")


func _apply_menu_icon_metrics() -> void:
	# Glyphs and button skins both come straight from the icon sheet, so neither
	# the texture nor the box can drift away from the sheet's regions.
	_place_menu_icon(start_battle_button, "icon.menu_battle")
	_place_menu_icon(camp_entry_button, "icon.menu_talent")
	_place_menu_icon(settings_button, "icon.menu_settings")
	_place_menu_icon(quit_button, "icon.menu_quit")
	_place_menu_button_styles(start_battle_button)
	_place_menu_button_styles(camp_entry_button)
	_place_menu_button_styles(settings_button)
	_place_menu_button_styles(quit_button)


func _place_menu_button_styles(button: Button) -> void:
	if button == null:
		return
	button.add_theme_stylebox_override("normal", _menu_button_style("button.normal", 10.0, 10.0))
	button.add_theme_stylebox_override("hover", _menu_button_style("button.hover", 10.0, 10.0))
	button.add_theme_stylebox_override("pressed", _menu_button_style("button.normal", 12.0, 8.0))
	button.add_theme_stylebox_override("hover_pressed", _menu_button_style("button.normal", 12.0, 8.0))
	button.add_theme_stylebox_override("disabled", _menu_button_style("button.normal", 10.0, 10.0))
	button.add_theme_stylebox_override("focus", _menu_button_style("button.focus", 10.0, 10.0))


func _menu_button_style(icon_id: String, margin_top: float, margin_bottom: float) -> StyleBoxTexture:
	var style := StyleBoxTexture.new()
	style.texture = UiIconSheet.atlas(icon_id)
	style.texture_margin_left = 6.0
	style.texture_margin_top = 6.0
	style.texture_margin_right = 6.0
	style.texture_margin_bottom = 6.0
	style.content_margin_left = 28.0
	style.content_margin_top = margin_top
	style.content_margin_right = 28.0
	style.content_margin_bottom = margin_bottom
	return style


func _place_menu_icon(button: Button, icon_id: String) -> void:
	if button == null or not UiIconSheet.has_region(icon_id):
		return
	var icon := button.get_node_or_null("Icon") as TextureRect
	if icon == null:
		return
	var icon_size := float(UiIconSheet.menu_size())
	icon.texture = UiIconSheet.atlas(icon_id)
	icon.offset_left = 36.0
	icon.offset_right = 36.0 + icon_size
	icon.offset_top = -icon_size * 0.5
	icon.offset_bottom = icon_size * 0.5


func _create_qq_entry() -> void:
	var entry := LinkButton.new()
	entry.name = "QQGroupEntry"
	entry.text = "ui.menu.qq_group"
	entry.underline = LinkButton.UNDERLINE_MODE_ALWAYS
	entry.add_theme_font_size_override("font_size", 16)
	entry.add_theme_color_override("font_color", Color(0.77, 0.84, 0.78, 0.8))
	entry.add_theme_color_override("font_hover_color", Color("e8d49a"))
	start_page.add_child(entry)
	entry.pressed.connect(func(): OS.shell_open(QQ_GROUP_URL))
	var version := start_page.get_node("VersionLabel") as Label
	version.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	version.resized.connect(_layout_qq_entry, CONNECT_DEFERRED)
	version.item_rect_changed.connect(_layout_qq_entry, CONNECT_DEFERRED)
	L10n.locale_changed.connect(_layout_qq_entry, CONNECT_DEFERRED)
	_layout_qq_entry.call_deferred()


func _layout_qq_entry() -> void:
	var entry := start_page.get_node_or_null("QQGroupEntry") as LinkButton
	var version := start_page.get_node("VersionLabel") as Label
	if entry == null: return
	entry.reset_size()
	var version_width := version.get_theme_font("font").get_string_size(version.text, HORIZONTAL_ALIGNMENT_LEFT, -1, version.get_theme_font_size("font_size")).x
	entry.position = Vector2(version.position.x + version.size.x - version_width - 24 - entry.size.x,
		version.position.y + (version.size.y - entry.size.y) * 0.5)


func _process(_delta: float) -> void:
	var time := Time.get_ticks_msec() * 0.001
	if title_art != null and start_page != null and start_page.visible:
		var title_offset := roundf(sin(time * 1.7) * 4.0)
		title_art.position = _title_base_position + Vector2(0.0, title_offset)


func _setup_menu_atmosphere() -> void:
	_layout_title_art()
	if candle_flame != null:
		start_page_background.resized.connect(_layout_candle_flame)
		_layout_candle_flame()


func _layout_candle_flame() -> void:
	if start_page_background.texture == null:
		return
	var background_scale := start_page_background.size / start_page_background.texture.get_size()
	candle_flame.position = CANDLE_FLAME_ORIGIN * background_scale
	candle_flame.scale = background_scale


func _on_viewport_resized() -> void:
	_apply_mobile_background()


func _apply_mobile_layout() -> void:
	if not MobileProfile.is_mobile():
		return
	_apply_mobile_menu_metrics()
	_apply_mobile_background()


func _apply_mobile_menu_metrics() -> void:
	var content_margin := get_node_or_null("StartPage/ContentMargin") as Control
	var title_area := get_node_or_null("StartPage/ContentMargin/ContentColumn/TitleArea") as Control
	var middle_spacer := get_node_or_null("StartPage/ContentMargin/ContentColumn/MiddleSpacer") as Control
	var button_area := get_node_or_null("StartPage/ContentMargin/ContentColumn/ButtonArea") as Control
	var button_row := get_node_or_null("StartPage/ContentMargin/ContentColumn/ButtonArea/ButtonCenter/ButtonRow") as Control
	if content_margin == null or title_area == null or middle_spacer == null or button_area == null or button_row == null:
		return
	content_margin.anchor_top = 0.035
	content_margin.anchor_bottom = 0.965
	title_area.custom_minimum_size.y = MOBILE_TITLE_HEIGHT
	middle_spacer.custom_minimum_size.y = MOBILE_MIDDLE_SPACER
	# Keep the authored button height (78) and spacing; only the band above it
	# shrinks, so all four buttons stay reachable and thumb-sized.
	button_area.custom_minimum_size.y = button_row.get_combined_minimum_size().y


func _apply_mobile_background() -> void:
	if not MobileProfile.is_mobile() or start_page_background == null:
		return
	var source := Vector2(1024.0, 572.0)
	if start_page_background.texture != null:
		source = start_page_background.texture.get_size()
	var viewport_size := get_viewport().get_visible_rect().size
	# Cover the frame, then pin the right and bottom edges. Centering the 2x art
	# cropped the goblin's raised arm and the ledger; covering the width keeps
	# the whole 16:9 scene and only trims the cave ceiling.
	var cover := maxf(viewport_size.x / source.x, viewport_size.y / source.y)
	var art_size := (source * cover).round()
	start_page_background.set_anchors_preset(Control.PRESET_TOP_LEFT)
	start_page_background.size = art_size
	start_page_background.position = (viewport_size - art_size).round()


func _layout_title_art() -> void:
	if title_art == null or title_art.texture == null:
		return
	var title_parent := title_art.get_parent() as Control
	var display_scale := float(MAIN_MENU_TITLE_SCALES.get(title_art.texture.resource_path, 1.0))
	title_art.size = title_art.texture.get_size() * display_scale
	# Center the native-sized art in the existing title area; snap its screen
	# position without scaling it to fill the available container.
	var screen_origin := title_parent.global_position + (title_parent.size - title_art.size) * 0.5
	_title_base_position = screen_origin.round() - title_parent.global_position
	title_art.position = _title_base_position


func _bind_to_main_flow() -> void:
	var coordinator := _find_main_flow_coordinator()
	if coordinator == null:
		call_deferred("_bind_to_main_flow")
		return
	if _main_flow_coordinator == coordinator:
		return
	_unbind_main_flow()
	_main_flow_coordinator = coordinator
	var state_callable := Callable(self, "_on_flow_changed")
	var mode_callable := Callable(self, "_on_flow_changed")
	if not _main_flow_coordinator.state_changed.is_connected(state_callable):
		_main_flow_coordinator.state_changed.connect(state_callable)
	if not _main_flow_coordinator.mode_changed.is_connected(mode_callable):
		_main_flow_coordinator.mode_changed.connect(mode_callable)
	_main_flow_coordinator.battle_result_changed.connect(_on_result_changed)
	_refresh_visibility()


func _unbind_main_flow() -> void:
	if _main_flow_coordinator == null:
		return
	var state_callable := Callable(self, "_on_flow_changed")
	var mode_callable := Callable(self, "_on_flow_changed")
	if _main_flow_coordinator.state_changed.is_connected(state_callable):
		_main_flow_coordinator.state_changed.disconnect(state_callable)
	if _main_flow_coordinator.mode_changed.is_connected(mode_callable):
		_main_flow_coordinator.mode_changed.disconnect(mode_callable)
	if _main_flow_coordinator.battle_result_changed.is_connected(_on_result_changed):
		_main_flow_coordinator.battle_result_changed.disconnect(_on_result_changed)
	_main_flow_coordinator = null


func _find_main_flow_coordinator() -> MainFlowCoordinator:
	var current: Node = self
	while current != null:
		if current is GameRoot:
			return (current as GameRoot).get_main_flow_coordinator()
		current = current.get_parent()
	if get_tree() != null and get_tree().current_scene is GameRoot:
		return (get_tree().current_scene as GameRoot).get_main_flow_coordinator()
	return null


func _on_flow_changed(_previous: String, _current: String) -> void:
	_refresh_visibility()


func _refresh_visibility() -> void:
	var flow := _main_flow_coordinator
	if flow == null:
		return
	var mode := flow.get_current_mode()
	var state := flow.get_current_state()
	layer = 40 if state == MainFlowCoordinator.STATE_BATTLE_RESULT else 20
	var showing_character_select := mode == MainFlowCoordinator.MODE_BATTLE and state == MainFlowCoordinator.STATE_CHARACTER_SELECT
	if start_page != null:
		start_page.visible = mode == MainFlowCoordinator.MODE_BOOT
	if character_select_page != null:
		character_select_page.visible = showing_character_select
	if battle_result_panel != null:
		battle_result_panel.visible = mode == MainFlowCoordinator.MODE_BATTLE and state == MainFlowCoordinator.STATE_BATTLE_RESULT
	if showing_character_select and not _role_select_was_visible:
		_animate_character_page_in()
	_role_select_was_visible = showing_character_select
	if character_select_page != null and character_select_page.visible:
		_rebuild_character_list()
	if battle_result_panel != null and battle_result_panel.visible:
		_refresh_result_text()


func _on_start_battle_pressed() -> void:
	if not TapTapSession.require_login():
		return
	_selected_character_id = ""
	_selected_character_record.clear()
	_selected_difficulty_id = BattleDifficulty.DEFAULT_ID
	if character_error_label != null:
		character_error_label.text = ""
		character_error_label.visible = false
	if start_page != null:
		start_page.visible = false
	if character_select_page != null:
		_rebuild_character_list()
		character_select_page.visible = true


func _create_taptap_entry() -> void:
	if not TapTapSession.is_required() or start_page == null:
		return
	# A shared container keeps the account and language controls apart, including
	# after the window expands or translated labels change their minimum size.
	var actions := HBoxContainer.new()
	actions.name = "TopRightActions"
	start_page.add_child(actions)
	actions.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	actions.offset_left = -724
	actions.offset_right = -24
	actions.offset_top = 20
	actions.offset_bottom = 92
	actions.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	actions.alignment = BoxContainer.ALIGNMENT_END
	actions.add_theme_constant_override("separation", 24)
	var button := Button.new()
	button.name = "TapTapAccountButton"
	button.text = "TapTap 账号"
	button.custom_minimum_size = Vector2(280, 72)
	button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	button.add_theme_font_override("font", preload("res://assets/font/ark-pixel-12px-monospaced-zh_cn.otf"))
	button.add_theme_font_size_override("font_size", 30)
	button.pressed.connect(func(): TapTapSession.login_required.emit())
	actions.add_child(button)
	var language_row := start_page.get_node_or_null("LanguageSelector") as Control
	if language_row != null:
		language_row.reparent(actions, false)
		language_row.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
		language_row.custom_minimum_size.x = 396 if MobileProfile.is_mobile() else 248
		language_row.size_flags_vertical = Control.SIZE_SHRINK_CENTER


func _on_talents_pressed() -> void:
	if _main_flow_coordinator == null:
		_main_flow_coordinator = _find_main_flow_coordinator()
	if _main_flow_coordinator == null:
		return
	_main_flow_coordinator.enter_talents_flow()
	var game_root: GameRoot = null
	if get_tree() != null:
		game_root = get_tree().current_scene as GameRoot
	if game_root == null:
		return
	var talents_ui := game_root.get_node_or_null("UiRoot/CampBlueprintUIController") as CampBlueprintUIController
	if talents_ui != null:
		talents_ui.show_talents_page()


func show_start_page() -> void:
	if character_error_label != null:
		character_error_label.text = ""
		character_error_label.visible = false
	if character_select_page != null:
		character_select_page.visible = false
	_role_select_was_visible = false
	if battle_result_panel != null:
		battle_result_panel.visible = false
	if start_page != null:
		start_page.visible = true



func _create_settings_ui() -> void:
	_settings_overlay = Control.new()
	_settings_overlay.name = "SettingsOverlay"
	_settings_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_settings_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	_settings_overlay.visible = false
	add_child(_settings_overlay)
	var backdrop := ColorRect.new()
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	backdrop.color = Color(0.014, 0.022, 0.021, 0.78)
	backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	_settings_overlay.add_child(backdrop)
	_settings_panel = GameSettingsPanel.new()
	_settings_panel.name = "SettingsPanel"
	_settings_overlay.add_child(_settings_panel)
	_settings_panel.open_page(false)
	_settings_panel.back_requested.connect(_close_settings)
	_music_slider = _settings_panel.volume_controls.bgm_volume.slider
	_sfx_slider = _settings_panel.volume_controls.sfx_volume.slider
	_music_value_label = _settings_panel.volume_controls.bgm_volume.label
	_sfx_value_label = _settings_panel.volume_controls.sfx_volume.label
	_resolution_option = _settings_panel.resolution
	_fullscreen_yes_button = _settings_panel.fullscreen_yes
	_fullscreen_no_button = _settings_panel.fullscreen_no
	_display_settings_note = _settings_panel.display_note
	_layout_settings()


func _layout_settings() -> void:
	if _settings_panel != null:
		_settings_panel.fit_to_viewport(get_viewport().get_visible_rect().size)


func _input(event: InputEvent) -> void:
	if _settings_overlay == null or not _settings_overlay.is_visible_in_tree(): return
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
		if _resolution_option.get_popup().visible: return
		get_viewport().set_input_as_handled()
		_close_settings()


func _on_settings_pressed() -> void:
	if _settings_panel == null:
		return
	_settings_panel.open_page(false)
	_layout_settings()
	var overlay := _settings_panel.get_parent() as Control
	if overlay == null:
		return
	overlay.visible = true
	_settings_panel.pivot_offset = _settings_panel.size * 0.5
	_settings_panel.modulate.a = 0.0
	_settings_panel.scale = Vector2.ONE * 0.94
	if _settings_tween != null and _settings_tween.is_valid():
		_settings_tween.kill()
	_settings_tween = create_tween().set_parallel(true)
	_settings_tween.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_settings_tween.tween_property(_settings_panel, "modulate:a", 1.0, 0.20)
	_settings_tween.tween_property(_settings_panel, "scale", Vector2.ONE, 0.26)
	AudioManager.play_ui_sfx("modal_open")

func _close_settings() -> void:
	if _settings_panel == null:
		return
	var overlay := _settings_panel.get_parent() as Control
	if overlay == null:
		return
	if _settings_tween != null and _settings_tween.is_valid():
		_settings_tween.kill()
	_settings_tween = create_tween().set_parallel(true)
	_settings_tween.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	_settings_tween.tween_property(_settings_panel, "modulate:a", 0.0, 0.14)
	_settings_tween.tween_property(_settings_panel, "scale", Vector2.ONE * 0.94, 0.14)
	_settings_tween.chain().tween_callback(func() -> void:
		overlay.visible = false
		_settings_panel.scale = Vector2.ONE
	)
	AudioManager.play_ui_sfx("modal_close")

func _on_quit_pressed() -> void:
	if get_tree() != null:
		get_tree().quit()


func _on_character_back_pressed() -> void:
	_selected_character_id = ""
	_selected_character_record.clear()
	if _main_flow_coordinator != null and _main_flow_coordinator.get_current_mode() == MainFlowCoordinator.MODE_BATTLE:
		_main_flow_coordinator.enter_start_page()
		return
	if character_select_page != null:
		character_select_page.visible = false
	if start_page != null:
		start_page.visible = true


func _on_character_confirm_pressed() -> void:
	if _main_flow_coordinator == null or _selected_character_id.is_empty() or dungeon_loading.active or not _can_start_selected_character():
		return
	if character_confirm_button != null:
		character_confirm_button.disabled = true
	var modifiers: Array = CampProgression.get_outgame_modifiers()
	dungeon_loading.begin(_main_flow_coordinator, _selected_character_id, modifiers, _selected_difficulty_id)


func _on_dungeon_entry_finished(success: bool) -> void:
	if not success:
		if character_confirm_button != null: character_confirm_button.disabled = false
		if character_error_label != null:
			character_error_label.text = "error.main_menu.battle_start_failed"
			character_error_label.visible = true


func _setup_role_select_runtime_ui() -> void:
	if character_select_page == null:
		return
	character_view = CHARACTER_SELECT_VIEW.new() as CharacterSelectView
	character_view.name = "RoleSelectRuntime"
	character_select_page.add_child(character_view)
	character_view.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	character_view.character_selected.connect(_on_character_selected)
	character_view.difficulty_selected.connect(_on_difficulty_selected)
	character_list = character_view.character_list
	character_icon = character_view.character_icon
	character_name_label = character_view.name_label
	character_description_label = character_view.description_label
	character_details_scroll = character_view.details_scroll
	stats_list = character_view.stats_list
	weapon_list = character_view.weapon_list
	passive_list = character_view.passive_list
	difficulty_list = character_view.difficulty_list
	character_back_button = character_view.back_button
	character_confirm_button = character_view.confirm_button
	character_error_label = character_view.error_label
	role_select_backdrop = character_view.background


func _rebuild_character_list() -> void:
	if character_view == null:
		return
	_selected_character_id = ""
	_selected_character_record.clear()
	character_confirm_button.disabled = true
	var records: Array = DataRegistry.get_table("characters") if DataRegistry != null else []
	var first_id := character_view.rebuild_roster(records)
	character_view.set_difficulty(_selected_difficulty_id)
	if first_id.is_empty():
		character_error_label.text = "error.main_menu.no_characters"
		character_error_label.visible = true
		return
	_on_character_selected(first_id)


func _on_character_selected(character_id: String) -> void:
	if character_id == _selected_character_id and not _selected_character_record.is_empty():
		return
	_selected_character_id = character_id
	_selected_character_record = DataRegistry.get_record("characters", character_id) if DataRegistry != null else {}
	character_view.show_character(_selected_character_record, _get_character_starting_stats(_selected_character_record))
	character_error_label.text = "ui.character.release_locked"
	character_error_label.visible = bool(_selected_character_record.get("release_locked", false))
	character_confirm_button.disabled = not _can_start_selected_character()


func _can_start_selected_character() -> bool:
	return not _selected_character_record.is_empty() and bool(_selected_character_record.get("enabled", true)) and not bool(_selected_character_record.get("release_locked", false))


func _on_difficulty_selected(difficulty_id: String) -> void:
	_selected_difficulty_id = BattleDifficulty.normalize(difficulty_id)
	character_view.set_difficulty(_selected_difficulty_id)


func _animate_character_page_in() -> void:
	if character_view == null:
		return
	character_view.modulate.a = 0.0
	create_tween().tween_property(character_view, "modulate:a", 1.0, 0.25)


func _get_character_starting_stats(record: Dictionary) -> Dictionary:
	# Use the same acquisition/modifier path as a run, without touching live state.
	var preview := PlayerController.new()
	preview.auto_initialize_on_ready = false
	if not preview.initialize_from_character(str(record.get("id", ""))):
		preview.free()
		return {}
	var bank := BattleFinanceSystem.new()
	bank.initialize(preview, func(): return 0, func(_delta, _reason): return true)
	preview.relic_added.connect(bank.on_relic_added)
	preview.grant_starting_relics()
	var result: Dictionary = {}
	for stat_id in StatDefinitions.get_all_stat_ids():
		result[stat_id] = preview.get_stat(stat_id)
	result["finance"] = bank.principal
	result["interest_rate"] = bank.get_interest_rate()
	preview.free()
	return result

func _refresh_result_text() -> void:
	if _main_flow_coordinator == null:
		return
	if battle_result_panel != null and not _main_flow_coordinator.current_battle_summary.is_empty():
		battle_result_panel.present(_main_flow_coordinator.current_battle_summary)


func _on_result_changed(_victory: bool, _summary: Dictionary) -> void:
	_refresh_result_text()


func _on_result_back_pressed() -> void:
	if _main_flow_coordinator != null:
		_main_flow_coordinator.confirm_battle_result()


func _apply_start_page_assets() -> void:
	_ensure_texture(start_page_background, MAIN_MENU_BACKGROUND_TEXTURE_PATH)
	if title_art != null:
		var path := str(L10n.locale_definitions.get(L10n.locale, {}).get("title_texture", MAIN_MENU_TITLE_TEXTURE_PATH))
		title_art.texture = _load_menu_texture(path)
		title_art.stretch_mode = TextureRect.STRETCH_SCALE
		title_art.visible = title_art.texture != null
		_layout_title_art()


func _create_language_selector() -> void:
	if start_page == null:
		return
	var mobile := MobileProfile.is_mobile()
	# A phone gets a thumb-sized control; the desktop row keeps its authored size.
	var font_size := 20 if mobile else 16
	var option_size := Vector2(220, 58) if mobile else Vector2(160, 38)
	var row_top := 20.0 if mobile else 18.0
	var row := HBoxContainer.new()
	row.name = "LanguageSelector"
	start_page.add_child(row)
	row.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	row.offset_left = -420 if mobile else -268
	row.offset_right = -24 if mobile else -20
	row.offset_top = row_top
	row.offset_bottom = row_top + option_size.y
	row.add_theme_constant_override("separation", 12 if mobile else 8)
	var label := Label.new()
	label.text = "ui.main_menu.language"
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	if mobile:
		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", Color("dcc795"))
	row.add_child(label)
	_language_option = OptionButton.new()
	_language_option.name = "LanguageOption"
	_language_option.custom_minimum_size = option_size
	_language_option.size_flags_horizontal = Control.SIZE_SHRINK_END
	_language_option.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	_language_option.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	for id in L10n.supported_locales:
		_language_option.add_item(str(L10n.locale_definitions[id].native_name))
	_language_option.add_theme_font_size_override("font_size", font_size)
	_language_option.add_theme_color_override("font_color", Color("e2d5b3"))
	for state in ["normal", "hover", "pressed", "focus"]:
		_language_option.add_theme_stylebox_override(state, _language_style(state in ["hover", "focus"], mobile))
	var popup := _language_option.get_popup()
	popup.add_theme_stylebox_override("panel", _language_style(false, mobile))
	popup.add_theme_stylebox_override("hover", _language_style(true, mobile))
	popup.add_theme_color_override("font_color", Color("e2d5b3"))
	popup.add_theme_color_override("font_hover_color", Color("fff0bd"))
	popup.add_theme_font_size_override("font_size", font_size)
	popup.add_theme_constant_override("v_separation", 14 if mobile else 12)
	popup.add_theme_constant_override("start_padding", 12)
	popup.add_theme_constant_override("end_padding", 12)
	popup.add_theme_constant_override("indent", 10)
	for index in popup.item_count:
		popup.set_item_indent(index, 1)
	row.add_child(_language_option)
	_language_option.select(L10n.supported_locales.find(L10n.locale))
	_language_option.item_selected.connect(func(index: int): L10n.set_locale(L10n.supported_locales[index]))


func _language_style(highlighted: bool, mobile: bool = false) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color("27362b") if highlighted else Color("111d18")
	style.border_color = Color("d6b476") if highlighted else Color("887647")
	style.set_border_width_all(2)
	style.content_margin_left = 18 if mobile else 12
	style.content_margin_right = 18 if mobile else 12
	style.content_margin_top = 12 if mobile else 7
	style.content_margin_bottom = 12 if mobile else 7
	return style


func _on_locale_changed() -> void:
	_apply_start_page_assets()
	if _language_option != null:
		_language_option.select(L10n.supported_locales.find(L10n.locale))
	if _settings_panel != null:
		_settings_panel.sync_all()


func _ensure_texture(texture_rect: TextureRect, fallback_path: String) -> void:
	if texture_rect == null:
		return
	if texture_rect.texture == null:
		texture_rect.texture = _load_menu_texture(fallback_path)
	if texture_rect.texture != null:
		texture_rect.visible = true


func _load_menu_texture(path: String) -> Texture2D:
	if not ResourceLoader.exists(path):
		return null
	var resource := load(path)
	return resource as Texture2D
