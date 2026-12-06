extends CanvasLayer
class_name BattleHud

var _flow: MainFlowCoordinator = null
var _player: PlayerController = null
var _wave_manager: WaveManager = null
var _drawer_open: bool = false
var _drawer_locked_open: bool = false
var _drawer_tween: Tween = null
var _stat_value_labels: Dictionary = {}
var _stat_name_labels: Dictionary = {}
var _stat_tooltip_panel: PanelContainer = null
var _stat_tooltip_label: Label = null
var _stat_tooltip_anchor: Control = null
var _stat_tooltip_id := ""
var _bond_indicator: Button = null
var _bond_tooltip_panel: PanelContainer = null
var _displayed_bond_id: String = ""
var _wave_toast: Label = null
var _resource_pop: Label = null
var _resource_pop_tween: Tween = null
var _drawer_audio: AudioStreamPlayer = null
var _drawer_scroll_hint: Label = null
var _progress_tweens: Dictionary = {}
var _pulse_tweens: Dictionary = {}
var _last_hp: int = -1
var _last_max_hp: int = -1
var _last_shield: int = -1
var _last_max_shield: int = -1
var _last_exp: int = -1
var _last_exp_required: int = -1
var _last_level: int = -1
var _last_gold: int = -1
var _last_finance_principal: int = -1
var _vitals_frame: Panel
var _experience_frame: Panel
var _bond_row: HBoxContainer
var _bond_buttons: Dictionary = {}
var _bond_effects_revision := -1
var _weapon_damage_meter: Control
var _performance_line: Label
var _economy_log: EconomyLogPanel
var _economy_log_layer: CanvasLayer
var _finance_economy_back: Panel
var quick_shop_button: Button
var _drawer_scene_layout := false
var _drawer_layout_initialized := false
var combat_bar: ActiveCombatWeaponBar
var combat_hints: Label
var cleanup_label: Label
var _finance_interest_hint: Label

const DRAWER_OPEN_LEFT := -480.0
const DRAWER_OPEN_RIGHT := 0.0
const DRAWER_CLOSED_LEFT := -42.0
const DRAWER_CLOSED_RIGHT := 438.0
const MOBILE_DRAWER_WIDTH := 28.0 + DRAWER_SKIN.MOBILE_DISPLAY_WIDTH
const DRAWER_ANIMATION_SECONDS := 0.36
const DRAWER_CLOSE_SECONDS := 0.32
const DRAWER_SKIN = preload("res://scripts/ui/stats_drawer_skin.gd")
const WEAPON_DAMAGE_METER = preload("res://scripts/ui/weapon_damage_meter.gd")
const DRAWER_OPEN_SOUND: AudioStream = preload("res://assets/audio/sfx/ui/stats_chain_open.wav")
const DRAWER_CLOSE_SOUND: AudioStream = preload("res://assets/audio/sfx/ui/stats_chain_close.wav")
const DRAWER_TEXT_COLOR := Color("39372e")
const TOP_BAR_HEIGHT := 56.0
const TOP_BAR_MARGIN := 12.0
const TOP_BAR_GAP := 12.0
const TOP_BAR_ACTIONS_WIDTH := 143.333333
const TOP_BAR_ACTIONS_SHIFT := 120.0
const MODAL_ECONOMY_WIDTH := 316.666667
const WAVE_PANEL_SIZE := Vector2(226.666667, 80.0)
const MODAL_SAFE_EDGE_MARGIN := 16.0
const MODAL_FALLBACK_TOP := 16.0
const MODAL_FALLBACK_RIGHT_OPEN := 496.0
const MODAL_FALLBACK_RIGHT_CLOSED := 58.0
const STAT_PREVIEW_GAIN_COLOR := Color("315b34")
const STAT_PREVIEW_LOSS_COLOR := Color("903c38")
const ELDRITCH_NAMING_THRESHOLD := 60.0
const HP_PULSE_COLOR := Color(1.18, 0.82, 0.78, 1.0)
const SHIELD_PULSE_COLOR := Color(0.84, 0.76, 1.16, 1.0)
const EXP_PULSE_COLOR := Color(0.83, 1.18, 0.76, 1.0)
const GOLD_PULSE_COLOR := Color(1.18, 1.08, 0.68, 1.0)
const DRAWER_LOCKED_OPEN_STATES: Array[String] = [
	MainFlowCoordinator.STATE_SHARED_REWARD_SHOP_POPUP,
	MainFlowCoordinator.STATE_SHOP_POPUP,
	MainFlowCoordinator.STATE_ESC_OVERLAY,
]
const DRAWER_AUTO_OPEN_STATES: Array[String] = [
	MainFlowCoordinator.STATE_SHARED_REWARD_SHOP_POPUP,
	MainFlowCoordinator.STATE_SHOP_POPUP,
	MainFlowCoordinator.STATE_FINANCE_POPUP,
	MainFlowCoordinator.STATE_QUICK_ENCHANTMENT,
	MainFlowCoordinator.STATE_ESC_OVERLAY,
	MainFlowCoordinator.STATE_INTEREST_SETTLEMENT,
]
const STATUS_HIDDEN_MODAL_STATES: Array[String] = [
	MainFlowCoordinator.STATE_BUNKER_SETTLEMENT,
	MainFlowCoordinator.STATE_WAVE_CHALLENGE,
	MainFlowCoordinator.STATE_SHARED_REWARD_SHOP_POPUP,
	MainFlowCoordinator.STATE_SHOP_POPUP,
	MainFlowCoordinator.STATE_FINANCE_POPUP,
	MainFlowCoordinator.STATE_QUICK_ENCHANTMENT,
	MainFlowCoordinator.STATE_ESC_OVERLAY,
	MainFlowCoordinator.STATE_INTEREST_SETTLEMENT,
]
const TOP_BAR_TIMER_HIDDEN_STATES: Array[String] = [
	MainFlowCoordinator.STATE_BUNKER_SETTLEMENT,
	MainFlowCoordinator.STATE_WAVE_CHALLENGE,
	MainFlowCoordinator.STATE_SHARED_REWARD_SHOP_POPUP,
	MainFlowCoordinator.STATE_SHOP_POPUP,
	MainFlowCoordinator.STATE_FINANCE_POPUP,
	MainFlowCoordinator.STATE_QUICK_ENCHANTMENT,
	MainFlowCoordinator.STATE_ESC_OVERLAY,
	MainFlowCoordinator.STATE_INTEREST_SETTLEMENT,
]
const STAT_DISPLAY_ORDER: Array[String] = [
	"max_hp",
	"hp_regen",
	"shield",
	"shield_regen",
	"revive_count",
	"armor",
	"damage_taken_percent",
	"move_speed",
	"melee_damage",
	"ranged_damage",
	"element_damage",
	"damage_percent",
	"attack_speed",
	"crit_chance",
	"crit_damage",
	"projectile_count",
	"area_size",
	"damage_area_size",
	"control_power",
	"pickup_radius",
	"exp_gain_percent",
	"drop_rate_percent",
	"health_pack_heal_plus",
	"luck",
	"currency_gain_percent",
	"finance",
	"interest_rate",
	"shop_price_percent",
	"shop_offer_count_bonus",
	"load_capacity",
	"enemy_spawn_rate_percent",
	"humanity",
	"divinity",
]
const MAIN_STAT_IDS: Array[String] = [
	"max_hp", "hp_regen", "armor", "shield_regen", "move_speed", "damage_percent",
	"melee_damage", "ranged_damage", "element_damage", "attack_speed", "crit_chance",
	"crit_damage", "projectile_count", "area_size", "damage_area_size", "control_power",
]
const STAT_VALUES_WITHOUT_PERCENT: Array[String] = [
	"damage_percent", "attack_speed", "area_size", "damage_area_size",
	"exp_gain_percent", "drop_rate_percent", "enemy_spawn_rate_percent",
]

@onready var status_panel: Control = get_node_or_null("StatusPanel")
@onready var top_left: NativeHudBox = get_node_or_null("StatusPanel/TopLeft")
@onready var level_label: Label = get_node_or_null("StatusPanel/TopLeft/LevelLabel")
@onready var hp_bar: ProgressBar = get_node_or_null("StatusPanel/TopLeft/HpRow/HpBar")
@onready var hp_label: Label = get_node_or_null("StatusPanel/TopLeft/HpRow/HpBar/Text")
@onready var shield_bar: ProgressBar = get_node_or_null("StatusPanel/TopLeft/ShieldRow/ShieldBar")
@onready var shield_label: Label = get_node_or_null("StatusPanel/TopLeft/ShieldRow/ShieldBar/Text")
@onready var battle_top_bar: CanvasLayer = get_node_or_null("../BattleTopBar")
@onready var wave_panel: PanelContainer = get_node_or_null("../BattleTopBar/WavePanel")
@onready var wave_label: Label = get_node_or_null("../BattleTopBar/WavePanel/Content/WaveLabel")
@onready var wave_timer_label: Label = get_node_or_null("../BattleTopBar/WavePanel/Content/TimerLabel")
@onready var economy_panel: NativeHudBox = get_node_or_null("../BattleTopBar/EconomyPanel")
@onready var encyclopedia_button: TextureButton = get_node_or_null("../BattleTopBar/TopRightActions/BaikeButton")
@onready var settings_button: TextureButton = get_node_or_null("../BattleTopBar/TopRightActions/PluginButton")
@onready var gold_label: Label = get_node_or_null("../BattleTopBar/EconomyPanel/GoldRow/Label")
@onready var finance_label: Label = get_node_or_null("../BattleTopBar/EconomyPanel/FinanceRow/Label")
@onready var exp_panel: VBoxContainer = get_node_or_null("StatusPanel/ExpPanel")
@onready var exp_label: Label = get_node_or_null("StatusPanel/ExpPanel/ExpLabel")
@onready var exp_bar: ProgressBar = get_node_or_null("StatusPanel/ExpPanel/ExpBar")
@onready var stats_drawer: Control = get_node_or_null("StatsDrawer")
@onready var drawer_toggle_button: Button = get_node_or_null("StatsDrawer/ToggleButton")
@onready var stats_list: VBoxContainer = get_node_or_null("StatsDrawer/DrawerPanel/DrawerBody/ContentMargin/Content/StatsScroll/StatsList")
@onready var stats_scroll: ScrollContainer = get_node_or_null("StatsDrawer/DrawerPanel/DrawerBody/ContentMargin/Content/StatsScroll")
@onready var modal_backdrop: ColorRect = get_node_or_null("../ModalBackdrop/Backdrop")


func _ready() -> void:
	L10n.locale_changed.connect(_on_locale_changed)
	_ensure_feedback_ui()
	_economy_log_layer = CanvasLayer.new()
	_economy_log_layer.name = "EconomyLogLayer"
	_economy_log_layer.layer = 31
	add_child(_economy_log_layer)
	_economy_log = EconomyLogPanel.new()
	_economy_log_layer.add_child(_economy_log)
	_style_combat_hud()
	combat_bar = ActiveCombatWeaponBar.new()
	combat_bar.name = "CombatWeaponBar"
	status_panel.add_child(combat_bar)
	combat_bar.slot_pressed.connect(func(index: int) -> void:
		var battle := get_parent() as BattleRoot
		if battle != null and battle.active_controller != null: battle.active_controller.select_slot(index))
	combat_hints = Label.new()
	combat_hints.name = "CombatHints"
	combat_hints.mouse_filter = Control.MOUSE_FILTER_IGNORE
	combat_hints.add_theme_font_size_override("font_size", 12)
	combat_hints.add_theme_color_override("font_color", Color("9bada7"))
	combat_hints.add_theme_constant_override("outline_size", 2)
	combat_hints.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	status_panel.add_child(combat_hints)
	cleanup_label = Label.new()
	cleanup_label.name = "CleanupStatus"
	cleanup_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cleanup_label.add_theme_font_size_override("font_size", 20)
	cleanup_label.add_theme_color_override("font_color", Color("f2a18e"))
	cleanup_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	battle_top_bar.add_child(cleanup_label)
	_finance_interest_hint = Label.new()
	_finance_interest_hint.name = "InterestEstimate"
	_finance_interest_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_finance_interest_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_finance_interest_hint.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_finance_interest_hint.add_theme_font_size_override("font_size", 20)
	_finance_interest_hint.add_theme_color_override("font_color", Color("e8d49a"))
	battle_top_bar.add_child(_finance_interest_hint)
	_weapon_damage_meter = WEAPON_DAMAGE_METER.new()
	_weapon_damage_meter.name = "WeaponDamageMeter"
	status_panel.add_child(_weapon_damage_meter)
	_performance_line = preload("res://scripts/ui/combat_performance_line.gd").new()
	_performance_line.name = "CombatPerformanceLine"
	status_panel.add_child(_performance_line)
	_create_stats_drawer_skin()
	_finance_economy_back = Panel.new()
	_finance_economy_back.name = "FinanceEconomyBacking"
	_finance_economy_back.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var economy_skin := FinanceFrameSkin.box("slim")
	_finance_economy_back.add_theme_stylebox_override("panel", economy_skin)
	_finance_economy_back.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	battle_top_bar.add_child(_finance_economy_back)
	battle_top_bar.move_child(_finance_economy_back, economy_panel.get_index())
	quick_shop_button = Button.new()
	quick_shop_button.name = "QuickShopButton"
	quick_shop_button.text = "ui.talent_tree.quick_shop"
	quick_shop_button.tooltip_text = "ui.talent_tree.quick_shop_description"
	FinanceUIStyle.bank_button(quick_shop_button)
	quick_shop_button.add_theme_font_size_override("font_size", 20)
	quick_shop_button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	battle_top_bar.add_child(quick_shop_button)
	quick_shop_button.pressed.connect(func():
		if _flow != null: _flow.request_quick_enchantment())
	_bind_viewport_resize()
	_apply_combat_layout()
	if drawer_toggle_button != null and not drawer_toggle_button.pressed.is_connected(_on_drawer_toggle_pressed):
		drawer_toggle_button.pressed.connect(_on_drawer_toggle_pressed)
	_hide_stats_scroll_bars()
	_set_drawer_locked_open(false)
	_set_drawer_open(false, false)
	_set_modal_backdrop_visible(false)


func _hud_frame_style(border_width := 1) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.027, 0.044, 0.039, 0.94)
	style.border_color = Color(0.34, 0.36, 0.25, 0.95)
	style.set_border_width_all(border_width)
	return style


func _style_combat_hud() -> void:
	_vitals_frame = Panel.new()
	_vitals_frame.name = "VitalsFrame"
	_vitals_frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_vitals_frame.add_theme_stylebox_override("panel", CombatHudFrame.make(3))
	status_panel.add_child(_vitals_frame)
	status_panel.move_child(_vitals_frame, 0)
	_experience_frame = Panel.new()
	_experience_frame.name = "ExperienceFrame"
	_experience_frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_experience_frame.add_theme_stylebox_override("panel", _hud_frame_style())
	status_panel.add_child(_experience_frame)
	status_panel.move_child(_experience_frame, 0)
	top_left.separation = 3.333333
	for bar in [hp_bar, shield_bar]:
		bar.add_theme_stylebox_override("background", NativeHudFlatStyle.from_flat(bar.get_theme_stylebox("background"), Vector4.ONE * 3.333333))
		bar.add_theme_stylebox_override("fill", NativeHudFlatStyle.from_flat(bar.get_theme_stylebox("fill"), Vector4(0, 3.333333, 0, 3.333333)))
	var wave_skin := CombatHudFrame.make(2, false, Vector4(17, 13, 17, 13))
	wave_panel.add_theme_stylebox_override("panel", wave_skin)
	wave_label.add_theme_color_override("font_color", CombatHudFrame.PALETTE.TEXT)
	level_label.add_theme_color_override("font_color", CombatHudFrame.PALETTE.TEXT)
	level_label.visible = true
	for label in [level_label, hp_label, shield_label, gold_label, finance_label, wave_label, wave_timer_label]:
		label.add_theme_font_override("font", preload("res://assets/font/native_hud/interface.res"))
	for label in [hp_label, shield_label, gold_label, finance_label]:
		label.add_theme_font_size_override("font_size", 23)
		label.add_theme_constant_override("outline_size", 3)
	wave_label.add_theme_font_size_override("font_size", 20)
	wave_timer_label.add_theme_font_size_override("font_size", 20)
	wave_timer_label.add_theme_color_override("font_color", Color(0.92, 0.86, 0.65))
	gold_label.add_theme_color_override("font_color", Color(0.89, 0.76, 0.45))
	finance_label.add_theme_color_override("font_color", Color(0.65, 0.8, 0.67))
	exp_label.add_theme_font_size_override("font_size", 12)
	exp_label.add_theme_color_override("font_color", Color(0.72, 0.83, 0.62))
	exp_panel.add_theme_constant_override("separation", 2)
	exp_bar.custom_minimum_size.y = 4
	exp_label.hide()
	exp_bar.show_percentage = false
	_experience_frame.hide()
	var exp_back := StyleBoxFlat.new()
	exp_back.bg_color = Color("152522")
	exp_bar.add_theme_stylebox_override("background", exp_back)
	var exp_fill := StyleBoxFlat.new()
	exp_fill.bg_color = Color("8ea968")
	exp_bar.add_theme_stylebox_override("fill", exp_fill)
	for button in [encyclopedia_button, settings_button]:
		button.custom_minimum_size = Vector2(66.666667, 66.666667)
		button.mouse_entered.connect(func() -> void: button.modulate = Color(1.2, 1.16, 1.03))
		button.mouse_exited.connect(func() -> void: button.modulate = Color.WHITE)
		button.button_down.connect(func() -> void: button.modulate = Color(0.76, 0.84, 0.75))
		button.button_up.connect(func() -> void: button.modulate = Color.WHITE)
	encyclopedia_button.pressed.connect(_on_encyclopedia_pressed)
	settings_button.pressed.connect(_on_settings_pressed)
	encyclopedia_button.tooltip_text = "ui.hud.encyclopedia"
	if MobileProfile.is_mobile():
		encyclopedia_button.texture_normal = preload("res://assets/ui/icons/mobile_pause.svg")
		encyclopedia_button.tooltip_text = "ui.hud.pause"
		encyclopedia_button.gui_input.connect(_on_pause_touch_input)
	settings_button.tooltip_text = "ui.hud.settings"
	drawer_toggle_button.tooltip_text = "ui.hud.stats.toggle_tooltip"

var _last_pause_touch_msec := -1000

func _on_pause_touch_input(event: InputEvent) -> void:
	# Mouse emulation only follows one finger; ESC must work while steering.
	if event is InputEventScreenTouch and not encyclopedia_button.disabled:
		encyclopedia_button.accept_event()
		_last_pause_touch_msec = Time.get_ticks_msec()
		if event.pressed:
			_toggle_mobile_inventory()


func _toggle_mobile_inventory() -> void:
	if _flow == null:
		return
	if _flow.current_state == MainFlowCoordinator.STATE_ESC_OVERLAY:
		_flow.close_esc_overlay()
	else:
		_flow.request_esc_overlay()


func _on_encyclopedia_pressed() -> void:
	if _flow != null:
		if MobileProfile.is_mobile():
			# A native touch can also emit Button.pressed through mouse emulation.
			if Time.get_ticks_msec() - _last_pause_touch_msec < 500:
				return
			_toggle_mobile_inventory()
		else:
			_flow.request_battle_utility("encyclopedia")


func _on_settings_pressed() -> void:
	if _flow != null:
		_flow.request_battle_utility("settings")


func _create_stats_drawer_skin() -> void:
	if stats_drawer == null:
		return
	var panel := stats_drawer.get_node("DrawerPanel") as PanelContainer
	panel.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	var skin := Control.new()
	skin.name = "ParchmentPanelSkin"
	skin.set_script(DRAWER_SKIN)
	stats_drawer.add_child(skin)
	stats_drawer.move_child(skin, 0)
	skin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	skin.offset_left = 28.0
	stats_drawer.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	var content := stats_scroll.get_parent() as VBoxContainer
	content.add_theme_constant_override("separation", 4)
	stats_list.add_theme_constant_override("separation", 3)
	_drawer_scroll_hint = Label.new()
	_drawer_scroll_hint.name = "ScrollHint"
	_drawer_scroll_hint.custom_minimum_size.y = 12.0
	_drawer_scroll_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_drawer_scroll_hint.add_theme_font_size_override("font_size", 10)
	_drawer_scroll_hint.add_theme_color_override("font_color", Color("655d4c"))
	_drawer_scroll_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# Keep the hint inside the paper, clear of the bottom edge and list.
	stats_drawer.add_child(_drawer_scroll_hint)
	_drawer_scroll_hint.anchor_top = 1.0
	_drawer_scroll_hint.anchor_right = 1.0
	_drawer_scroll_hint.anchor_bottom = 1.0
	_drawer_scroll_hint.offset_left = 72.0
	_drawer_scroll_hint.offset_right = -44.0
	_drawer_scroll_hint.offset_top = -68.0
	_drawer_scroll_hint.offset_bottom = -52.0
	stats_scroll.get_v_scroll_bar().changed.connect(_update_drawer_scroll_hint)
	stats_scroll.get_v_scroll_bar().value_changed.connect(func(_value: float) -> void: _update_drawer_scroll_hint())
	stats_scroll.get_v_scroll_bar().value_changed.connect(func(_value: float) -> void: _hide_stat_tooltip())
	for state in ["normal", "hover", "pressed", "disabled", "focus"]:
		drawer_toggle_button.add_theme_stylebox_override(state, StyleBoxEmpty.new())
	drawer_toggle_button.flat = false
	drawer_toggle_button.offset_left = 0.0
	drawer_toggle_button.offset_right = 28.0
	drawer_toggle_button.offset_top = -22.0
	drawer_toggle_button.offset_bottom = 22.0
	drawer_toggle_button.add_theme_font_size_override("font_size", 24)
	drawer_toggle_button.add_theme_color_override("font_color", Color("e4d5b6"))
	drawer_toggle_button.add_theme_color_override("font_hover_color", Color("fff0c9"))
	drawer_toggle_button.add_theme_color_override("font_pressed_color", Color("c6b185"))
	drawer_toggle_button.add_theme_color_override("font_disabled_color", Color("837b65"))
	drawer_toggle_button.add_theme_color_override("font_outline_color", Color("25261f"))
	drawer_toggle_button.add_theme_constant_override("outline_size", 2)
	_drawer_audio = AudioStreamPlayer.new()
	_drawer_audio.name = "DrawerChainAudio"
	_drawer_audio.bus = AudioManager.BUS_SFX
	_drawer_audio.process_mode = Node.PROCESS_MODE_ALWAYS
	_drawer_audio.volume_db = -2.0
	add_child(_drawer_audio)


func _update_drawer_scroll_hint() -> void:
	if _drawer_scroll_hint == null:
		return
	var bar := stats_scroll.get_v_scroll_bar()
	var maximum := maxf(bar.max_value - bar.page, 0.0)
	_drawer_scroll_hint.visible = maximum > 1.0
	if maximum <= 0.0:
		_drawer_scroll_hint.text = ""
	elif bar.value >= maximum - 1.0:
		_drawer_scroll_hint.text = "ui.hud.scroll.at_bottom"
	else:
		_drawer_scroll_hint.text = "ui.hud.scroll.drag" if MobileProfile.is_mobile() else "ui.hud.scroll.wheel"


func bind_context(flow: MainFlowCoordinator, player: PlayerController, wave_manager: WaveManager) -> void:
	if _flow != null and _flow != flow and _flow.state_changed.is_connected(_on_flow_state_changed):
		_flow.state_changed.disconnect(_on_flow_state_changed)
	_disconnect_combat_signals()
	_flow = flow
	_player = player
	_bond_effects_revision = -1
	_wave_manager = wave_manager
	_economy_log.bind_journal(wave_manager.economy_journal if wave_manager != null else null)
	_weapon_damage_meter.bind_context(wave_manager, flow.get_bound_loadout() if flow != null else null)
	_connect_combat_signals()
	if _flow != null and not _flow.state_changed.is_connected(_on_flow_state_changed):
		_flow.state_changed.connect(_on_flow_state_changed)
	_reset_combat_display_cache()
	_set_drawer_locked_open(false)
	_set_drawer_open(false, false)
	_set_modal_backdrop_visible(false)
	# Build and lay out the fixed attribute rows while the battle is prepared.
	# Opening the first reward must only update values, not create the drawer.
	if _player != null:
		_refresh_stats_drawer()
	_refresh_all()


func _process(_delta: float) -> void:
	var profiled := FrameProfiler.begin()
	_refresh_all()
	FrameProfiler.finish(&"hud", profiled)


func _on_locale_changed() -> void:
	_last_gold = -1
	_last_finance_principal = -1
	_bond_effects_revision = -1
	_refresh_all()


func _refresh_all() -> void:
	if _player == null or _wave_manager == null or _flow == null:
		return
	_refresh_labels()
	if _drawer_open or (_drawer_tween != null and _drawer_tween.is_running()):
		_refresh_stats_drawer()
	_refresh_bond_indicator()
	_refresh_visibility()
	_refresh_active_combat()


func _refresh_active_combat() -> void:
	var loadout := _flow.get_bound_loadout()
	var active := loadout != null and loadout.active_combat_enabled and _flow.get_current_state() == MainFlowCoordinator.STATE_WAVE_COMBAT
	combat_bar.visible = active
	# The hint line spells out mouse and keyboard bindings; a phone has neither.
	combat_hints.visible = active and CombatSettings.show_hints and not MobileProfile.is_mobile()
	if not active:
		return
	if combat_bar.weapons != loadout.weapon_instances:
		combat_bar.setup(loadout.weapon_instances)
		_apply_combat_layout()
	var battle := get_parent() as BattleRoot
	for i in loadout.weapon_instances.size():
		var weapon := loadout.weapon_instances[i]
		var state := loadout.active_casting.state_for(weapon)
		var selected := battle != null and battle.active_controller != null and battle.active_controller.selected_weapon == weapon
		if battle != null and battle.active_controller != null:
			selected = battle.active_controller.selected_weapon == weapon if battle.active_controller.selected_weapon != null else battle.active_controller.current_weapon == weapon
		combat_bar.update_slot(i, state.remaining, state.total, state.executing, selected)
	var move_text := L10n.text("ui.hud.controls.keyboard_move") if CombatSettings.keyboard_movement else L10n.text("ui.hud.controls.mouse_move")
	var skills_text := L10n.text("ui.hud.controls.skill_cast_suffix")
	if CombatSettings.keyboard_movement:
		combat_hints.text = move_text + skills_text + L10n.text("ui.hud.controls.manual_wheel_suffix") + (L10n.text("ui.hud.controls.quick_cast_suffix") if CombatSettings.quick_cast else L10n.text("ui.hud.controls.click_aim_suffix"))
		return
	combat_hints.text = move_text + skills_text + (L10n.text("ui.hud.controls.number_cast_suffix") if CombatSettings.quick_cast else L10n.text("ui.hud.controls.number_select_suffix"))


func _ensure_feedback_ui() -> void:
	_wave_toast = Label.new()
	_wave_toast.name = "WaveEndToast"
	_wave_toast.text = "ui.hud.dawn"
	_wave_toast.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_wave_toast.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_wave_toast.position = Vector2(-180.0, -96.0)
	_wave_toast.size = Vector2(360.0, 36.0)
	_wave_toast.modulate.a = 0.0
	_wave_toast.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_wave_toast.z_index = 20
	_wave_toast.add_theme_color_override("font_color", Color(0.70, 0.87, 0.54, 1.0))
	_wave_toast.add_theme_color_override("font_outline_color", Color(0.01, 0.02, 0.01, 0.96))
	_wave_toast.add_theme_constant_override("outline_size", 4)
	_wave_toast.add_theme_font_size_override("font_size", 14)
	add_child(_wave_toast)

	_resource_pop = Label.new()
	_resource_pop.name = "ResourcePop"
	_resource_pop.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_resource_pop.position = Vector2(-214.0, 64.0)
	_resource_pop.size = Vector2(178.0, 26.0)
	_resource_pop.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_resource_pop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_resource_pop.z_index = 20
	_resource_pop.modulate.a = 0.0
	_resource_pop.add_theme_color_override("font_color", Color(1.0, 0.86, 0.31, 1.0))
	_resource_pop.add_theme_color_override("font_outline_color", Color(0.01, 0.02, 0.01, 0.96))
	_resource_pop.add_theme_constant_override("outline_size", 3)
	_resource_pop.add_theme_font_size_override("font_size", 12)
	add_child(_resource_pop)


func show_wave_end_toast() -> void:
	if _wave_toast == null:
		return
	_wave_toast.position.y = -72.0
	_wave_toast.modulate.a = 0.0
	var tween := create_tween()
	tween.tween_property(_wave_toast, "position:y", -128.0, 0.55).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.parallel().tween_property(_wave_toast, "modulate:a", 1.0, 0.18)
	tween.tween_interval(1.2)
	tween.tween_property(_wave_toast, "modulate:a", 0.0, 0.4)


func _on_wave_finished_feedback(_wave_id: String) -> void:
	if AudioManager != null:
		AudioManager.play_wave_end_sfx()
	show_wave_end_toast()


func _refresh_labels() -> void:
	_sync_vitals(_last_hp >= 0)
	_sync_progress(_last_exp >= 0)
	_sync_economy(_last_gold >= 0)
	_refresh_wave_display()


func _connect_combat_signals() -> void:
	if _player != null and not _player.hp_changed.is_connected(_on_player_hp_changed):
		_player.hp_changed.connect(_on_player_hp_changed)
	if _wave_manager == null:
		return
	if not _wave_manager.exp_changed.is_connected(_on_exp_changed):
		_wave_manager.exp_changed.connect(_on_exp_changed)
	if not _wave_manager.gold_changed.is_connected(_on_gold_changed):
		_wave_manager.gold_changed.connect(_on_gold_changed)
	if not _wave_manager.finance_changed.is_connected(_on_finance_changed):
		_wave_manager.finance_changed.connect(_on_finance_changed)
	if not _wave_manager.wave_started.is_connected(_on_wave_started_feedback):
		_wave_manager.wave_started.connect(_on_wave_started_feedback)
	if not _wave_manager.wave_finished.is_connected(_on_wave_finished_feedback):
		_wave_manager.wave_finished.connect(_on_wave_finished_feedback)


func _disconnect_combat_signals() -> void:
	if _player != null and _player.hp_changed.is_connected(_on_player_hp_changed):
		_player.hp_changed.disconnect(_on_player_hp_changed)
	if _wave_manager == null:
		return
	if _wave_manager.exp_changed.is_connected(_on_exp_changed):
		_wave_manager.exp_changed.disconnect(_on_exp_changed)
	if _wave_manager.gold_changed.is_connected(_on_gold_changed):
		_wave_manager.gold_changed.disconnect(_on_gold_changed)
	if _wave_manager.finance_changed.is_connected(_on_finance_changed):
		_wave_manager.finance_changed.disconnect(_on_finance_changed)
	if _wave_manager.wave_started.is_connected(_on_wave_started_feedback):
		_wave_manager.wave_started.disconnect(_on_wave_started_feedback)
	if _wave_manager.wave_finished.is_connected(_on_wave_finished_feedback):
		_wave_manager.wave_finished.disconnect(_on_wave_finished_feedback)


func _reset_combat_display_cache() -> void:
	_last_hp = -1
	_last_max_hp = -1
	_last_shield = -1
	_last_max_shield = -1
	_last_exp = -1
	_last_exp_required = -1
	_last_level = -1
	_last_gold = -1
	_last_finance_principal = -1


func _on_player_hp_changed(_current_hp: int, _max_hp: int, _current_shield: int) -> void:
	_sync_vitals(true)


func _on_exp_changed(_current_exp: int, _required_exp: int, _level: int) -> void:
	_sync_progress(true)


func _on_gold_changed(current_gold: int) -> void:
	var delta := current_gold - _last_gold
	var had_displayed_value := _last_gold >= 0
	_sync_economy(true)
	if had_displayed_value and delta != 0:
		_show_resource_pop(L10n.text("ui.hud.gold_change") % delta, delta > 0)


func _on_finance_changed(_snapshot: Dictionary) -> void:
	_sync_economy(true)


func _on_wave_started_feedback(_wave_id: String, _duration_seconds: int) -> void:
	_refresh_wave_display()
	_pulse_control(wave_panel, EXP_PULSE_COLOR)


func _sync_vitals(animate: bool) -> void:
	if _player == null:
		return
	var max_hp := maxi(int(_player.get_stat("max_hp")), 1)
	var max_shield := maxi(_player.current_shield_capacity, _player.current_shield)
	var current_hp := clampi(_player.current_hp, 0, max_hp)
	var current_shield := clampi(_player.current_shield, 0, max_shield)
	if level_label != null:
		level_label.text = "Lv. %d" % maxi(_wave_manager.player_level if _wave_manager != null else 1, 1)
	if hp_label != null:
		hp_label.text = "%d/%d" % [current_hp, max_hp]
	if shield_label != null:
		shield_label.text = "%d/%d" % [current_shield, max_shield] if current_shield > 0 else "0/0"
		var shield_row := shield_bar.get_parent() as Control
		shield_row.modulate.a = 1.0 if current_shield > 0 else 0.5
	if _last_hp != current_hp or _last_max_hp != max_hp:
		_set_progress_value(hp_bar, float(current_hp) * 100.0 / float(max_hp), animate and current_hp < max_hp)
		if animate and _last_hp >= 0:
			_pulse_control(hp_bar, HP_PULSE_COLOR)
	if _last_shield != current_shield or _last_max_shield != max_shield:
		_set_progress_value(shield_bar, float(current_shield) * 100.0 / float(maxi(max_shield, 1)), animate)
		if animate and _last_shield >= 0:
			_pulse_control(shield_bar, SHIELD_PULSE_COLOR)
	_last_hp = current_hp
	_last_max_hp = max_hp
	_last_shield = current_shield
	_last_max_shield = max_shield


func _sync_progress(animate: bool) -> void:
	if _wave_manager == null:
		return
	var current_exp := maxi(_wave_manager.current_exp, 0)
	var required_exp := maxi(_wave_manager.get_required_exp_for_next_level(), 1)
	var level := maxi(_wave_manager.player_level, 1)
	if exp_label != null:
		exp_label.text = ""
	if level_label != null:
		level_label.text = "Lv. %d" % level
	if _last_exp != current_exp or _last_exp_required != required_exp:
		_set_progress_value(exp_bar, float(current_exp) * 100.0 / float(required_exp), animate)
		if animate and _last_exp >= 0:
			_pulse_control(exp_bar, EXP_PULSE_COLOR)
	if animate and _last_level >= 0 and _last_level != level:
		_pulse_control(exp_panel, EXP_PULSE_COLOR)
	_last_exp = current_exp
	_last_exp_required = required_exp
	_last_level = level


func _sync_economy(animate: bool) -> void:
	if _wave_manager == null:
		return
	var current_gold := maxi(_wave_manager.current_gold, 0)
	# The balance label does not need a full settlement/relic projection each frame.
	var finance := _wave_manager.finance_system
	var principal := maxi(finance.principal, 0) if finance != null else 0
	if _finance_interest_hint != null and finance != null:
		_finance_interest_hint.text = L10n.text("ui.hud.interest_estimate") % [HumanityEconomy.number(finance.get_interest_rate()), finance.get_estimated_interest()]
	if gold_label != null:
		var gold_text := _format_number(current_gold)
		if _wave_manager.pickup_gold_remainder_cents > 0:
			gold_text += ".%02d" % _wave_manager.pickup_gold_remainder_cents
		gold_label.text = L10n.text("ui.hud.gold") % gold_text
	if finance_label != null:
		finance_label.text = L10n.text("ui.hud.principal") % _format_number(principal)
	if animate and _last_gold >= 0 and _last_gold != current_gold:
		_pulse_control(gold_label, GOLD_PULSE_COLOR)
	if animate and _last_finance_principal >= 0 and _last_finance_principal != principal:
		_pulse_control(finance_label, GOLD_PULSE_COLOR)
	_last_gold = current_gold
	_last_finance_principal = principal


func _refresh_wave_display() -> void:
	if _wave_manager == null:
		return
	var wave_number := maxi(_wave_manager.current_wave_index + 1, 1)
	var time_left := maxf(_wave_manager.wave_time_left, 0.0)
	var evacuation := _wave_manager.evacuation
	if is_instance_valid(evacuation) and evacuation.is_active():
		cleanup_label.visible = _flow.get_current_state() == MainFlowCoordinator.STATE_WAVE_COMBAT
		cleanup_label.position = Vector2(get_viewport().get_visible_rect().size.x*.5-340,wave_panel.position.y+wave_panel.size.y+16)
		cleanup_label.size = Vector2(680,30)
		wave_label.text = (L10n.text("ui.hud.wave") % wave_number) + " · " + L10n.text("ui.evacuation.title")
		wave_timer_label.text = L10n.text("ui.evacuation.elapsed") % floori(evacuation.elapsed)
		wave_timer_label.add_theme_color_override("font_color",Color("8fdbf0"))
		wave_timer_label.modulate = Color.WHITE
		cleanup_label.text = L10n.text("ui.evacuation.pressure") % [evacuation.spawn_multiplier(),roundi(evacuation.reward_multiplier()*100)]
		return
	cleanup_label.visible = _wave_manager.cleanup_active and _flow.get_current_state() == MainFlowCoordinator.STATE_WAVE_COMBAT
	if _wave_manager.cleanup_active:
		time_left = _wave_manager.cleanup_time_left
		cleanup_label.text = L10n.text("ui.hud.enemies_remaining") % _wave_manager.get_living_enemy_count()
	if wave_label != null:
		wave_label.text = L10n.text("ui.hud.wave") % wave_number
		var challenge: Dictionary = _wave_manager.wave_challenges.active
		if int(challenge.get("wave", -1)) == wave_number:
			wave_label.text += L10n.text("ui.hud.wave.challenge_suffix")
			wave_label.tooltip_text = L10n.source(str(challenge.get("body", "")))
		else:
			wave_label.tooltip_text = ""
		var adaptive: Dictionary = _wave_manager.enemy_pressure.wave_bonus
		if int(adaptive.normal) > 0 or int(adaptive.elite) > 0:
			wave_label.text += L10n.text("ui.hud.wave.empowered_suffix")
			wave_label.tooltip_text += L10n.text("ui.hud.wave.adaptation_tooltip") % [adaptive.normal, adaptive.elite]
		if wave_panel != null:
			wave_panel.tooltip_text = wave_label.tooltip_text.strip_edges()
	if wave_timer_label != null:
		if _wave_manager.cleanup_active:
			wave_label.text = L10n.text("ui.hud.enemies_remaining") % _wave_manager.get_living_enemy_count()
		var awaiting_first_wave := _flow.current_state == MainFlowCoordinator.STATE_COMBAT_GUIDE and _flow.current_wave_index < 0
		wave_timer_label.text = "—" if awaiting_first_wave else "%ds" % ceili(time_left)
		if _wave_manager.cleanup_active and _wave_manager.is_final_wave():
			wave_timer_label.text = "—"
		if time_left > 0.0 and time_left <= 10.0:
			wave_timer_label.add_theme_color_override("font_color", Color(0.92, 0.25, 0.22, 1.0))
			var warning_pulse := 0.92 + 0.08 * sin(Time.get_ticks_msec() / 160.0)
			wave_timer_label.modulate = Color(1.14, 0.92, 0.88, warning_pulse)
		else:
			wave_timer_label.remove_theme_color_override("font_color")
			wave_timer_label.modulate = Color.WHITE
func _set_progress_value(progress_bar: ProgressBar, target_value: float, animate: bool) -> void:
	if progress_bar == null:
		return
	var clamped_value := clampf(target_value, 0.0, 100.0)
	var old_tween: Tween = _progress_tweens.get(progress_bar, null)
	if old_tween != null and old_tween.is_valid():
		old_tween.kill()
	_progress_tweens.erase(progress_bar)
	# A heal can restore the current displayed value before a damage tween has
	# advanced. Cancel that obsolete tween even when the new value is identical.
	if is_equal_approx(float(progress_bar.value), clamped_value):
		return
	if not animate:
		progress_bar.value = clamped_value
		return
	var tween := create_tween()
	tween.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.tween_property(progress_bar, "value", clamped_value, 0.20)
	_progress_tweens[progress_bar] = tween


func _pulse_control(control: Control, pulse_color: Color) -> void:
	if control == null:
		return
	var old_tween: Tween = _pulse_tweens.get(control, null)
	if old_tween != null and old_tween.is_valid():
		old_tween.kill()
	control.modulate = Color.WHITE
	var tween := create_tween()
	tween.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.tween_property(control, "modulate", pulse_color, 0.08)
	tween.tween_property(control, "modulate", Color.WHITE, 0.24)
	_pulse_tweens[control] = tween


func _show_resource_pop(text: String, is_gain: bool) -> void:
	if _resource_pop == null:
		return
	if _resource_pop_tween != null and _resource_pop_tween.is_valid():
		_resource_pop_tween.kill()
	_resource_pop.text = text
	_resource_pop.position = Vector2(-214.0, 64.0)
	_resource_pop.modulate = Color(0.72, 1.0, 0.66, 1.0) if is_gain else Color(1.0, 0.58, 0.48, 1.0)
	_resource_pop_tween = create_tween()
	_resource_pop_tween.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_resource_pop_tween.tween_property(_resource_pop, "position:y", 42.0, 0.52)
	_resource_pop_tween.parallel().tween_property(_resource_pop, "modulate:a", 0.0, 0.52)


func _format_number(value: int) -> String:
	var digits := str(absi(value))
	var result := ""
	for index in range(digits.length()):
		if index > 0 and (digits.length() - index) % 3 == 0:
			result += ","
		result += digits.substr(index, 1)
	return "-" + result if value < 0 else result


func _bind_viewport_resize() -> void:
	if get_viewport() == null:
		return
	var resize_callable := Callable(self, "_on_viewport_resized")
	if not get_viewport().size_changed.is_connected(resize_callable):
		get_viewport().size_changed.connect(resize_callable)


func _on_viewport_resized() -> void:
	if _flow != null and _flow.get_current_state() in [MainFlowCoordinator.STATE_FINANCE_POPUP, MainFlowCoordinator.STATE_QUICK_ENCHANTMENT]:
		var compact := get_viewport().get_visible_rect().size.x < 1000
		_set_drawer_locked_open(false)
		_set_drawer_open(not compact, false)
	call_deferred("_apply_combat_layout")


func _uses_finance_scene_layout() -> bool:
	return _flow != null and _flow.get_battle_display_state() in [MainFlowCoordinator.STATE_FINANCE_POPUP, MainFlowCoordinator.STATE_QUICK_ENCHANTMENT] and FinanceSceneLayout.supports(get_viewport().get_visible_rect().size)


func _uses_compact_mobile_drawer() -> bool:
	return _uses_finance_scene_layout() or (MobileProfile.is_mobile() and _flow != null and _flow.get_battle_display_state() == MainFlowCoordinator.STATE_SHARED_REWARD_SHOP_POPUP)


func _apply_combat_layout() -> void:
	if _economy_log != null:
		_economy_log.apply_layout(_flow != null and _flow.get_battle_display_state() == MainFlowCoordinator.STATE_SHARED_REWARD_SHOP_POPUP)
	if get_viewport() == null:
		return
	var finance_scene := _uses_finance_scene_layout()
	var compact_drawer := _uses_compact_mobile_drawer()
	if MobileProfile.is_mobile():
		for balance_label in [gold_label, finance_label]:
			balance_label.add_theme_font_size_override("font_size", 20 if finance_scene else 23)
			balance_label.add_theme_font_override("font", preload("res://assets/font/ark-pixel-12px-monospaced-zh_cn.otf") if finance_scene else preload("res://assets/font/native_hud/interface.res"))
	var drawer_skin := stats_drawer.get_node_or_null("ParchmentPanelSkin")
	if drawer_skin != null and drawer_skin.bank_layout != compact_drawer:
		drawer_skin.bank_layout = compact_drawer
		drawer_skin.queue_redraw()
	if not _drawer_layout_initialized or compact_drawer != _drawer_scene_layout:
		_drawer_layout_initialized = true
		_drawer_scene_layout = compact_drawer
		# Keep the metal below the balances, but extend the paper to the bottom.
		# Apply phone margins on the first layout as well as finance transitions.
		var drawer_top := 90.0
		var drawer_bottom := 8.0 if MobileProfile.is_mobile() else 90.0
		stats_drawer.offset_top = drawer_top
		stats_drawer.offset_bottom = -drawer_bottom
		if MobileProfile.is_mobile():
			_drawer_scroll_hint.add_theme_font_size_override("font_size", 16 if compact_drawer else 10)
			for stat_label in stats_list.find_children("*", "Label", true, false):
				stat_label.add_theme_font_size_override("font_size", 20 if compact_drawer else 22)
			var margin := stats_drawer.get_node_or_null("DrawerPanel/DrawerBody/ContentMargin") as MarginContainer
			if margin != null:
				# Keep the parchment frame at 85%, while the readable text block
				# uses a little more breathing room inside it (about 90% of the
				# previous mobile content area).
				margin.add_theme_constant_override("margin_left", 52 if compact_drawer else 64)
				margin.add_theme_constant_override("margin_right", 45 if compact_drawer else 57)
				margin.add_theme_constant_override("margin_top", 123)
				margin.add_theme_constant_override("margin_bottom", 84)
			_drawer_scroll_hint.offset_top = -58.0
			_drawer_scroll_hint.offset_bottom = -44.0
		# The toggle hangs on the drawer's left edge and is the only way back in
		# once the drawer closes, so it stays inside the drawer width.
		drawer_toggle_button.offset_left = 2 if compact_drawer else 0
		drawer_toggle_button.offset_right = 30 if compact_drawer else 28
		if MobileProfile.is_mobile():
			drawer_toggle_button.offset_top = -30.0
			drawer_toggle_button.offset_bottom = 30.0
			drawer_toggle_button.add_theme_font_size_override("font_size", 26)
		_set_drawer_open(_drawer_open, false)
	_finance_economy_back.visible = finance_scene
	var viewport_width := get_viewport().get_visible_rect().size.x
	var bar_width := clampf(viewport_width * 0.24, 200.0, 376.666667)
	var timer_size := WAVE_PANEL_SIZE
	top_left.position = Vector2(24, 14)
	_vitals_frame.position = Vector2(10, 2)
	_vitals_frame.size = Vector2(bar_width + 90, 128)
	level_label.add_theme_font_size_override("font_size", 20)
	_performance_line.position = Vector2(26.666667, 142)
	_performance_line.size = Vector2(maxf(bar_width + 53.333333, 350), 30)
	_weapon_damage_meter.position = Vector2(16.666667, 182)
	_weapon_damage_meter.size.x = (bar_width + 73.333333) * 0.5
	if hp_bar != null:
		hp_bar.custom_minimum_size.x = bar_width
	if shield_bar != null:
		shield_bar.custom_minimum_size.x = bar_width
	if wave_panel != null:
		wave_panel.anchor_left = 0.0
		wave_panel.anchor_top = 0.0
		wave_panel.anchor_right = 0.0
		wave_panel.anchor_bottom = 0.0
		wave_panel.position = Vector2(
			(viewport_width - timer_size.x) * 0.5,
			4.0
		)
		wave_panel.custom_minimum_size = timer_size
		wave_panel.size = timer_size
	var actions := encyclopedia_button.get_parent() as Control
	# Leave room for the corner scenery, reducing the inset on narrow windows.
	# A phone already lost that width to the UI lift, so it keeps the full margin.
	var actions_shift := 0.0 if MobileProfile.is_mobile() else clampf((viewport_width - 800.0) * 0.25, 0.0, TOP_BAR_ACTIONS_SHIFT)
	var actions_margin := TOP_BAR_MARGIN + actions_shift
	actions.offset_left = -actions_margin - TOP_BAR_ACTIONS_WIDTH
	actions.offset_right = actions.offset_left + TOP_BAR_ACTIONS_WIDTH
	actions.offset_top = 8.0
	actions.offset_bottom = 74.666667
	if economy_panel != null:
		var wave_right := (viewport_width + timer_size.x) * 0.5
		var actions_left := viewport_width + actions.offset_left
		# The finance backing extends 20 pixels beyond the balance content.
		# A phone keeps the panel clear of the weapon strip on its left instead of
		# pulling it further from the action buttons.
		var actions_clearance := TOP_BAR_GAP - (56.0 if MobileProfile.is_mobile() else 0.0)
		var economy_right := actions_left - actions_clearance - (20.0 if finance_scene else 0.0)
		var timer_hidden := _flow != null and TOP_BAR_TIMER_HIDDEN_STATES.has(_flow.get_current_state())
		var economy_left := wave_right + TOP_BAR_GAP
		# The quick-enchant button sits under the panel on a phone instead of
		# taking horizontal room the lifted layout no longer has.
		if _flow != null and _flow.can_open_quick_enchantment() and not MobileProfile.is_mobile(): economy_left += 112
		var economy_width := 280.0
		if timer_hidden:
			economy_width = minf(MODAL_ECONOMY_WIDTH, maxf(economy_right, 0.0))
			economy_left = economy_right - economy_width
		else:
			var available_width := maxf(economy_right - economy_left, 0.0)
			economy_width = minf(economy_width, available_width)
		if MobileProfile.is_mobile():
			# Align to the frame's open position even while the drawer is closed.
			economy_left = viewport_width - DRAWER_SKIN.MOBILE_DISPLAY_WIDTH
			# Reserve the backing's extra right edge as well as the content.
			economy_width = maxf(actions_left - TOP_BAR_GAP - economy_left - (20.0 if finance_scene else 0.0), 0.0)
		var economy_size := Vector2(economy_width, 70.0 if finance_scene else 73.333333)
		economy_panel.anchor_left = 0.0
		economy_panel.anchor_top = 0.0
		economy_panel.anchor_right = 0.0
		economy_panel.anchor_bottom = 0.0
		economy_panel.position = Vector2(economy_left, 7.0 if finance_scene else 6.0)
		economy_panel.size = economy_size
		_finance_economy_back.position = economy_panel.position - Vector2(10, 4)
		_finance_economy_back.size = economy_size + Vector2(30, 13.333333)
		_finance_interest_hint.visible = finance_scene
		_finance_interest_hint.position = economy_panel.position + Vector2(-324, 0)
		_finance_interest_hint.size = Vector2(300, economy_size.y)
		quick_shop_button.position = economy_panel.position + (Vector2(0, economy_size.y + 6) if MobileProfile.is_mobile() else Vector2(-112, 12))
		quick_shop_button.size = Vector2(100, 46)
		if MobileProfile.is_mobile():
			# The open parchment drawer starts at y=90 and covers the old button
			# below the balances. Reserve a separate slot to its left in both states.
			quick_shop_button.position.x = economy_left - quick_shop_button.size.x - 12.0
			quick_shop_button.position.y = economy_panel.position.y + (economy_size.y - quick_shop_button.size.y) * 0.5
	if exp_panel != null:
		if MobileProfile.is_mobile():
			exp_panel.anchor_left = 0.28
		else:
			exp_panel.anchor_left = 0.10 if viewport_width < 720.0 else 0.15
		exp_panel.anchor_right = 0.90 if viewport_width < 720.0 else 0.85
		exp_panel.offset_top = -14.0
		exp_panel.offset_bottom = -10.0
		_experience_frame.position = Vector2(viewport_width * exp_panel.anchor_left - 10, get_viewport().get_visible_rect().size.y - 43)
		_experience_frame.size = Vector2(viewport_width * (exp_panel.anchor_right - exp_panel.anchor_left) + 20, 37)
	if _bond_row != null:
		_bond_row.position = Vector2(viewport_width * exp_panel.anchor_left, get_viewport().get_visible_rect().size.y - 246.666667)
	if combat_bar != null:
		combat_bar.apply_layout()
		combat_hints.position = Vector2(8, combat_bar.position.y - 27)
		combat_hints.size = Vector2(viewport_width - 16, 20)
	if cleanup_label != null:
		cleanup_label.position = Vector2(viewport_width * 0.5 - 160, 57)
		cleanup_label.size = Vector2(320, 22)


func _get_weapon_strip_rect() -> Rect2:
	var current_scene := get_tree().current_scene
	if current_scene != null:
		for candidate in current_scene.find_children("WeaponStrip", "Control", true, false):
			var strip := candidate as Control
			if strip == null or not strip.is_visible_in_tree():
				continue
			var visible_rect := strip.get_global_rect()
			if visible_rect.size.x > 0.0 and visible_rect.size.y > 0.0:
				return visible_rect

	var safe := get_modal_safe_rect()
	if safe.size.x <= 0.0:
		return Rect2(Vector2(12.0, 18.0), Vector2(560.0, 62.0))
	var strip_width := minf(560.0, maxf(safe.size.x - 32.0, 0.0))
	return Rect2(
		Vector2(safe.position.x + (safe.size.x - strip_width) * 0.5, safe.position.y + 12.0),
		Vector2(strip_width, 62.0)
	)


func get_modal_safe_rect() -> Rect2:
	var viewport := get_viewport()
	if viewport == null:
		return Rect2()
	# HUD controls are positioned in the stretched logical canvas.  Using the
	# physical window size here makes modal panels too tall whenever it differs
	# from the 1920x1080 design canvas.
	var viewport_size := viewport.get_visible_rect().size
	if viewport_size.x <= 0.0 or viewport_size.y <= 0.0:
		return Rect2()
	var left := MODAL_SAFE_EDGE_MARGIN
	var top := minf(MODAL_FALLBACK_TOP, viewport_size.y * 0.18)
	var state := _flow.get_battle_display_state() if _flow != null else ""
	var right := MODAL_FALLBACK_RIGHT_CLOSED
	var compact_finance := state == MainFlowCoordinator.STATE_FINANCE_POPUP and viewport_size.x < 1000
	if _drawer_open or (DRAWER_AUTO_OPEN_STATES.has(state) and not compact_finance):
		right = _mobile_drawer_width() + 4.0 if MobileProfile.is_mobile() else MODAL_FALLBACK_RIGHT_OPEN
	if stats_drawer != null:
		var drawer_rect := stats_drawer.get_global_rect()
		if drawer_rect.size.x > 0.0 and drawer_rect.position.x < viewport_size.x:
			var drawer_gap := 4.0 if MobileProfile.is_mobile() else MODAL_SAFE_EDGE_MARGIN
			var drawer_reserved_right := viewport_size.x - drawer_rect.position.x + drawer_gap
			right = maxf(right, drawer_reserved_right)
	var safe_left := clampf(left, 0.0, viewport_size.x)
	var safe_top := clampf(top, 0.0, viewport_size.y)
	var safe_right := clampf(right, 0.0, viewport_size.x - safe_left)
	var bottom := MODAL_SAFE_EDGE_MARGIN
	return Rect2(
		Vector2(safe_left, safe_top),
		Vector2(maxf(viewport_size.x - safe_left - safe_right, 0.0), maxf(viewport_size.y - safe_top - bottom, 0.0))
	)


func _refresh_visibility() -> void:
	_economy_log_layer.visible = _flow != null and _flow.get_current_mode() == MainFlowCoordinator.MODE_BATTLE and _flow.get_current_state() not in [MainFlowCoordinator.STATE_CHARACTER_SELECT, MainFlowCoordinator.STATE_BATTLE_UTILITY, MainFlowCoordinator.STATE_FINANCE_POPUP, MainFlowCoordinator.STATE_QUICK_ENCHANTMENT, MainFlowCoordinator.STATE_WAVE_CHALLENGE, MainFlowCoordinator.STATE_ESC_OVERLAY]
	if _flow == null:
		visible = false
		if battle_top_bar != null:
			battle_top_bar.visible = false
		if status_panel != null:
			status_panel.visible = false
		return
	var in_battle := _flow.get_current_mode() == MainFlowCoordinator.MODE_BATTLE
	var state := _flow.get_battle_display_state()
	if MobileProfile.is_mobile():
		encyclopedia_button.disabled = _flow.battle_resolved or _flow._transaction_busy or _flow.current_state not in [MainFlowCoordinator.STATE_WAVE_COMBAT, MainFlowCoordinator.STATE_BATTLE_PREPARE, MainFlowCoordinator.STATE_FINANCE_POPUP, MainFlowCoordinator.STATE_ESC_OVERLAY]
	else:
		encyclopedia_button.disabled = not _flow.can_open_battle_utility("encyclopedia")
	settings_button.disabled = not _flow.can_open_battle_utility("settings")
	quick_shop_button.visible = _flow.can_open_quick_enchantment()
	# The character select screen is a 16:9 composition centered on a 20:9
	# phone, so the enlarged phone HUD would sit on the roster header and the
	# top card. Phones get a clean picker; desktop keeps the authored overlap.
	var phone_character_select := MobileProfile.is_mobile() and state == MainFlowCoordinator.STATE_CHARACTER_SELECT
	if not in_battle or _flow.battle_resolved:
		visible = false
	elif state == MainFlowCoordinator.STATE_BATTLE_RESULT:
		visible = false
	elif phone_character_select:
		visible = false
	else:
		visible = true
	if battle_top_bar != null:
		battle_top_bar.visible = in_battle and not _flow.battle_resolved and state != MainFlowCoordinator.STATE_BATTLE_RESULT and not phone_character_select
	if wave_panel != null:
		wave_panel.visible = battle_top_bar != null and battle_top_bar.visible and not TOP_BAR_TIMER_HIDDEN_STATES.has(state)
	if status_panel != null:
		status_panel.visible = visible and not STATUS_HIDDEN_MODAL_STATES.has(state)


func _mobile_drawer_width() -> float:
	return 28.0 + (DRAWER_SKIN.MOBILE_BANK_DISPLAY_WIDTH if _uses_compact_mobile_drawer() else DRAWER_SKIN.MOBILE_DISPLAY_WIDTH)


func _on_drawer_toggle_pressed() -> void:
	if _drawer_locked_open:
		return
	_set_drawer_open(not _drawer_open, true)


func _on_flow_state_changed(_previous_state: String, current_state: String) -> void:
	if _flow != null:
		current_state = _flow.get_battle_display_state()
	var compact_finance := current_state in [MainFlowCoordinator.STATE_FINANCE_POPUP, MainFlowCoordinator.STATE_QUICK_ENCHANTMENT] and get_viewport().get_visible_rect().size.x < 1000
	var lock_drawer_open := DRAWER_LOCKED_OPEN_STATES.has(current_state) and not compact_finance
	_set_drawer_locked_open(lock_drawer_open)
	_set_modal_backdrop_visible(lock_drawer_open or current_state in [MainFlowCoordinator.STATE_FINANCE_POPUP, MainFlowCoordinator.STATE_QUICK_ENCHANTMENT])
	if compact_finance:
		_set_drawer_open(false, false)
	elif DRAWER_AUTO_OPEN_STATES.has(current_state):
		_set_drawer_open(true, true)
	elif current_state == MainFlowCoordinator.STATE_WAVE_COMBAT:
		_set_drawer_open(false, true)
	else:
		_set_modal_backdrop_visible(false)
	call_deferred("_apply_combat_layout")


func is_stats_drawer_open() -> bool:
	return _drawer_open


func _set_drawer_open(open: bool, animated: bool) -> void:
	if stats_drawer == null:
		return
	# Flow transitions can request the same target repeatedly. Do not restart sound or motion.
	if animated and open == _drawer_open:
		return

	_drawer_open = open
	if open and _player != null:
		_refresh_stats_drawer()
	_hide_stat_tooltip()
	if drawer_toggle_button != null:
		drawer_toggle_button.text = ">" if open else "<"

	var target_left := DRAWER_OPEN_LEFT if open else DRAWER_CLOSED_LEFT
	var target_right := DRAWER_OPEN_RIGHT if open else DRAWER_CLOSED_RIGHT
	if _uses_finance_scene_layout():
		target_left = -470.0 if open else -42.0
		target_right = -10.0 if open else 418.0
	# A phone has no room for the peek strip: the drawer is either fully on screen
	# (open, the complete frame width) or leaves only its toggle on screen, and the toggle
	# button reopens it.
	if MobileProfile.is_mobile():
		var drawer_width := _mobile_drawer_width()
		var toggle_width := 28.0
		if drawer_toggle_button != null:
			toggle_width = maxf(28.0, drawer_toggle_button.offset_right - drawer_toggle_button.offset_left)
		if open:
			target_left = -drawer_width
			target_right = 0.0
		else:
			target_left = -toggle_width
			target_right = drawer_width - toggle_width
	if _drawer_tween != null:
		_drawer_tween.kill()
		_drawer_tween = null

	if not animated:
		if _drawer_audio != null:
			_drawer_audio.stop()
		stats_drawer.offset_left = target_left
		stats_drawer.offset_right = target_right
		_refresh_visibility()
		return

	var full_duration := DRAWER_ANIMATION_SECONDS if open else DRAWER_CLOSE_SECONDS
	var remaining := clampf(absf(target_left - stats_drawer.offset_left) / DRAWER_CLOSED_RIGHT, 0.0, 1.0)
	var duration := lerpf(0.18, full_duration, remaining)
	if _drawer_audio != null:
		_drawer_audio.stop()
		_drawer_audio.stream = DRAWER_OPEN_SOUND if open else DRAWER_CLOSE_SOUND
		_drawer_audio.pitch_scale = full_duration / duration
		_drawer_audio.play()
	_drawer_tween = create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	_drawer_tween.set_trans(Tween.TRANS_SINE)
	_drawer_tween.set_ease(Tween.EASE_IN_OUT)
	_drawer_tween.parallel().tween_property(stats_drawer, "offset_left", target_left, duration)
	_drawer_tween.parallel().tween_property(stats_drawer, "offset_right", target_right, duration)
	_drawer_tween.finished.connect(func() -> void: _drawer_tween = null)
	_refresh_visibility()


func _set_drawer_locked_open(locked: bool) -> void:
	_drawer_locked_open = locked
	if drawer_toggle_button != null:
		drawer_toggle_button.disabled = locked


func _set_modal_backdrop_visible(is_visible: bool) -> void:
	if modal_backdrop != null:
		modal_backdrop.visible = is_visible


func _hide_stats_scroll_bars() -> void:
	if stats_scroll == null:
		return
	stats_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	stats_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER


func _input(event: InputEvent) -> void:
	if not visible or not _drawer_open or stats_scroll == null or not stats_scroll.is_visible_in_tree() or not event is InputEventMouseButton:
		return
	var mouse_event := event as InputEventMouseButton
	if not mouse_event.pressed or not stats_scroll.get_global_rect().has_point(mouse_event.position):
		return
	var target_scroll := stats_scroll.scroll_vertical
	var bar := stats_scroll.get_v_scroll_bar()
	var max_scroll := maxi(roundi(bar.max_value - bar.page), 0)
	if mouse_event.button_index == MOUSE_BUTTON_WHEEL_UP:
		target_scroll -= 48
	elif mouse_event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
		target_scroll += 48
	else:
		return
	stats_scroll.scroll_vertical = clampi(target_scroll, 0, max_scroll)
	get_viewport().set_input_as_handled()


func _refresh_stats_drawer() -> void:
	_ensure_stat_rows()
	var preview := _flow.get_stat_preview() if _flow != null else {}
	for stat_id_variant in _stat_value_labels:
		var stat_id := str(stat_id_variant)
		var value_label := _stat_value_labels[stat_id_variant] as Label
		if value_label != null:
			var color := DRAWER_TEXT_COLOR
			if preview.has(stat_id):
				var preview_value := float(preview[stat_id])
				var current_value := _get_display_stat_value(stat_id)
				value_label.text = _format_stat_value(stat_id, preview_value)
				if not is_equal_approx(preview_value, current_value):
					color = STAT_PREVIEW_GAIN_COLOR if preview_value > current_value else STAT_PREVIEW_LOSS_COLOR
			else:
				value_label.text = _format_stat_value(stat_id, _get_display_stat_value(stat_id))
			if value_label.get_theme_color("font_color") != color:
				value_label.add_theme_color_override("font_color", color)
		var name_label := _stat_name_labels.get(stat_id_variant, null) as Label
		if name_label != null:
			name_label.text = _get_stat_display_name(stat_id)
	_refresh_stat_tooltip()


func _ensure_stat_rows() -> void:
	if stats_list == null or not _stat_value_labels.is_empty():
		return

	var main_rows := _create_stat_section("MainStats", false)
	var special_rows := _create_stat_section("SpecialStats", true)
	var ordered_ids := MAIN_STAT_IDS.duplicate()
	for stat_id in _get_ordered_stat_ids():
		if not ordered_ids.has(stat_id):
			ordered_ids.append(stat_id)
	for stat_id in ordered_ids:
		if stat_id == "damage_taken_percent" or stat_id == "shield" or stat_id == "finance":
			continue
		var row := HBoxContainer.new()
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.custom_minimum_size.y = 14.0
		row.add_theme_constant_override("separation", 3)
		var backing := PanelContainer.new()
		backing.name = stat_id
		backing.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		backing.mouse_filter = Control.MOUSE_FILTER_PASS
		# Dark ink sits directly on the parchment, without stacked row cards.
		var row_style := StyleBoxEmpty.new()
		row_style.content_margin_left = 5.0
		row_style.content_margin_right = 5.0
		row_style.content_margin_top = 2.0
		row_style.content_margin_bottom = 2.0
		backing.add_theme_stylebox_override("panel", row_style)
		backing.add_child(row)

		var name_label := Label.new()
		name_label.text = _get_stat_display_name(stat_id)
		name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		name_label.add_theme_font_size_override("font_size", 20 if MobileProfile.is_mobile() and _uses_compact_mobile_drawer() else 22)
		name_label.add_theme_color_override("font_color", DRAWER_TEXT_COLOR)
		name_label.add_theme_constant_override("outline_size", 0)
		name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(name_label)

		if stat_id in ["armor", "humanity", "divinity"]:
			backing.mouse_default_cursor_shape = Control.CURSOR_HELP
			backing.mouse_entered.connect(_show_stat_tooltip.bind(backing, stat_id))
			backing.mouse_exited.connect(_hide_stat_tooltip)

		var value_label := Label.new()
		value_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		value_label.custom_minimum_size = Vector2(44.0, 0.0)
		value_label.add_theme_font_size_override("font_size", 20 if MobileProfile.is_mobile() and _uses_compact_mobile_drawer() else 22)
		value_label.add_theme_color_override("font_color", DRAWER_TEXT_COLOR)
		value_label.add_theme_constant_override("outline_size", 0)

		row.add_child(value_label)
		var rows := main_rows if MAIN_STAT_IDS.has(stat_id) else special_rows
		rows.add_child(backing)
		_stat_value_labels[stat_id] = value_label
		_stat_name_labels[stat_id] = name_label


func _create_stat_section(section_name: String, special: bool) -> VBoxContainer:
	var section := PanelContainer.new()
	section.name = section_name
	section.mouse_filter = Control.MOUSE_FILTER_PASS
	stats_list.add_child(section)
	var style := StyleBoxFlat.new()
	# A faint ink rule separates the two sections on the same paper sheet.
	style.bg_color = Color(0.12, 0.18, 0.14, 0.12) if special else Color.TRANSPARENT
	style.border_color = Color(0.12, 0.10, 0.06, 0.68)
	style.border_width_top = 2 if special else 0
	style.content_margin_left = 4
	style.content_margin_right = 2
	style.content_margin_top = 6 if special else 3
	style.content_margin_bottom = 3
	section.add_theme_stylebox_override("panel", style)
	var rows := VBoxContainer.new()
	rows.add_theme_constant_override("separation", 0)
	section.add_child(rows)
	return rows


func _get_damage_tooltip_text() -> String:
	if _player == null:
		return L10n.text("ui.hud.armor.placeholder")
	var damage_taken_percent := _format_stat_value("damage_taken_percent", _player.get_stat("damage_taken_percent"))
	return L10n.text("ui.hud.armor.tooltip") % damage_taken_percent



func _get_stat_tooltip_text(stat_id: String) -> String:
	match stat_id:
		"armor":
			return _get_damage_tooltip_text()
		"humanity":
			var factors := HumanityEconomy.get_multipliers(_get_display_stat_value(stat_id))
			return L10n.text("ui.hud.sanity.tooltip") % [
				HumanityEconomy.number((float(factors.purchase) - 1.0) * 100.0),
				HumanityEconomy.number((1.0 - float(factors.sale)) * 100.0),
				HumanityEconomy.number((1.0 - float(factors.interest)) * 100.0),
			]
		"divinity":
			return L10n.text("ui.hud.corruption.tooltip")
	return ""


func _show_stat_tooltip(anchor_control: Control, stat_id: String) -> void:
	# A finger has no hover, so a second tap on the same row closes the tooltip
	# instead of leaving it on screen until the next touch elsewhere.
	if MobileProfile.is_mobile() and _stat_tooltip_id == stat_id and _stat_tooltip_panel != null and _stat_tooltip_panel.is_visible_in_tree():
		_hide_stat_tooltip()
		return
	_hide_stat_tooltip()
	if not _drawer_open or _get_stat_tooltip_text(stat_id).is_empty():
		return
	_stat_tooltip_id = stat_id
	_stat_tooltip_anchor = anchor_control
	_stat_tooltip_panel = PanelContainer.new()
	_stat_tooltip_panel.name = "StatTooltip"
	_stat_tooltip_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stat_tooltip_panel.z_index = 100
	var panel_style := StyleBoxFlat.new()
	panel_style.bg_color = Color("14201dfc")
	panel_style.border_color = Color("8c9274")
	panel_style.set_border_width_all(UIFrameScale.hairline())
	panel_style.content_margin_left = 8
	panel_style.content_margin_right = 8
	panel_style.content_margin_top = 6
	panel_style.content_margin_bottom = 6
	_stat_tooltip_panel.add_theme_stylebox_override("panel", panel_style)
	GameTooltipLayer.for_owner(self).add_child(_stat_tooltip_panel)
	_stat_tooltip_label = Label.new()
	_stat_tooltip_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stat_tooltip_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_stat_tooltip_label.add_theme_font_size_override("font_size", 14)
	_stat_tooltip_label.add_theme_color_override("font_color", Color("f1e6d2"))
	_stat_tooltip_panel.add_child(_stat_tooltip_label)
	_refresh_stat_tooltip()


func _refresh_stat_tooltip() -> void:
	if _stat_tooltip_panel == null:
		return
	if not visible or not _drawer_open or not is_instance_valid(_stat_tooltip_anchor) or not _stat_tooltip_anchor.is_visible_in_tree():
		_hide_stat_tooltip()
		return
	var text := _get_stat_tooltip_text(_stat_tooltip_id)
	if _stat_tooltip_label.text != text:
		var face := _stat_tooltip_label.get_theme_font("font")
		var width := minf(300.0, get_viewport().get_visible_rect().size.x - 32.0)
		width = minf(width, ceilf(face.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x))
		var paragraph := TextParagraph.new()
		paragraph.width = width
		paragraph.break_flags = TextServer.BREAK_MANDATORY | TextServer.BREAK_WORD_BOUND | TextServer.BREAK_ADAPTIVE
		paragraph.add_string(text, face, 14)
		_stat_tooltip_label.custom_minimum_size = Vector2(width, paragraph.get_size().y + maxf(0, paragraph.get_line_count() - 1) * _stat_tooltip_label.get_theme_constant("line_spacing"))
		# Give the label its wrapping width before setting text; otherwise its
		# first minimum-height calculation treats every character as a new line.
		_stat_tooltip_label.size = _stat_tooltip_label.custom_minimum_size
		_stat_tooltip_label.text = text
		_stat_tooltip_panel.reset_size()
	_position_stat_tooltip(_stat_tooltip_anchor, _stat_tooltip_panel)


func _position_stat_tooltip(anchor_control: Control, tooltip_panel: PanelContainer) -> void:
	if not is_instance_valid(anchor_control) or not is_instance_valid(tooltip_panel):
		return
	var anchor_rect := anchor_control.get_global_rect()
	var tooltip_position := anchor_rect.position + Vector2(anchor_rect.size.x + 8.0, -4.0)
	var viewport_size := get_viewport().get_visible_rect().size
	if tooltip_position.x + tooltip_panel.size.x > viewport_size.x:
		tooltip_position.x = anchor_rect.position.x - tooltip_panel.size.x - 8.0
	tooltip_position.x = clampf(tooltip_position.x, 4.0, maxf(4.0, viewport_size.x - tooltip_panel.size.x - 4.0))
	tooltip_position.y = clampf(tooltip_position.y, 4.0, maxf(4.0, viewport_size.y - tooltip_panel.size.y - 4.0))
	tooltip_panel.position = tooltip_position


func _hide_stat_tooltip() -> void:
	if _stat_tooltip_panel != null:
		_stat_tooltip_panel.hide()
		_stat_tooltip_panel.queue_free()
		_stat_tooltip_panel = null
	_stat_tooltip_label = null
	_stat_tooltip_anchor = null
	_stat_tooltip_id = ""


func _get_ordered_stat_ids() -> Array[String]:
	var stat_ids: Array[String] = []
	var defined_stat_ids := StatDefinitions.get_all_stat_ids()
	for stat_id in STAT_DISPLAY_ORDER:
		if defined_stat_ids.has(stat_id):
			stat_ids.append(stat_id)
	for stat_id in defined_stat_ids:
		if not stat_ids.has(stat_id):
			stat_ids.append(stat_id)
	return stat_ids


func _get_display_stat_value(stat_id: String) -> float:
	var finance := _wave_manager.finance_system if _wave_manager != null else null
	return StatPreviewBuilder.get_display_stat_value(_player, stat_id, finance)


func _get_stat_display_name(stat_id: String) -> String:
	if stat_id == "humanity":
		var eldritch_name_changed := _player != null and _player.get_stat("divinity") > ELDRITCH_NAMING_THRESHOLD
		return L10n.text("stat.humanity.legacy_name") if eldritch_name_changed else L10n.text("ui.hud.sanity.name")
	if stat_id == "divinity":
		return L10n.text("stat.divinity.name")
	return StatDefinitions.get_display_name(stat_id)


func _format_stat_value(stat_id: String, value: float) -> String:
	var text_value := "%.2f" % value
	if (StatDefinitions.is_integer_stat(stat_id) and stat_id != "shop_price_percent") or is_equal_approx(value, roundf(value)):
		text_value = "%d" % roundi(value)
	else:
		# Half points exist (health pack bonus), so drop the padded zeros.
		text_value = text_value.rstrip("0").rstrip(".")
	var show_percent := StatDefinitions.is_percent_stat(stat_id) and stat_id not in STAT_VALUES_WITHOUT_PERCENT
	return text_value + ("%" if show_percent else "")


func _refresh_bond_indicator() -> void:
	if _flow == null or _flow.get_current_state() != MainFlowCoordinator.STATE_WAVE_COMBAT:
		_bond_effects_revision = -1
		_displayed_bond_id = ""
		_hide_bond_tooltip()
		if _bond_row != null:
			_bond_row.visible = false
		return
	var revision := _player.relic_system.effects_revision
	if _bond_effects_revision == revision:
		return
	_bond_effects_revision = revision
	if _bond_row == null:
		_bond_row = HBoxContainer.new()
		_bond_row.name = "BondRow"
		_bond_row.add_theme_constant_override("separation", 6)
		_bond_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(_bond_row)
		call_deferred("_apply_combat_layout")
	var has_visible_bond := false
	for bond in DataRegistry.get_table("bonds"):
		if not (bond is Dictionary):
			continue
		var bond_id := str(bond.get("id", ""))
		# A grouping without threshold rewards has no combat status to display.
		if bond_id.is_empty() or bond.get("thresholds", {}).is_empty():
			continue
		var count := _player.relic_system.get_bond_count(bond_id)
		if not _bond_buttons.has(bond_id):
			var button := Button.new()
			button.name = bond_id
			button.focus_mode = Control.FOCUS_NONE
			button.custom_minimum_size = Vector2(86, 26)
			button.add_theme_font_size_override("font_size", 12)
			button.add_theme_stylebox_override("normal", _hud_frame_style())
			button.mouse_entered.connect(_inspect_bond.bind(bond_id, button))
			button.mouse_exited.connect(_hide_bond_tooltip)
			button.pressed.connect(_inspect_bond.bind(bond_id, button))
			_bond_row.add_child(button)
			_bond_buttons[bond_id] = button
		var indicator := _bond_buttons[bond_id] as Button
		indicator.visible = count > 0
		if indicator.visible:
			has_visible_bond = true
		indicator.text = "%s %d" % [BondDisplay.get_bond_name(bond_id), count]
		indicator.modulate = Color.WHITE if count >= 2 else Color(0.75, 0.8, 0.72)
	_bond_row.visible = has_visible_bond


func _inspect_bond(bond_id: String, indicator: Button) -> void:
	_displayed_bond_id = bond_id
	_bond_indicator = indicator
	_show_bond_tooltip()


func _show_bond_tooltip() -> void:
	if _displayed_bond_id.is_empty() or _player == null:
		return
	_hide_bond_tooltip()
	_bond_tooltip_panel = PanelContainer.new()
	_bond_tooltip_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bond_tooltip_panel.z_index = 100
	var panel_style := StyleBoxFlat.new()
	panel_style.bg_color = Color(0.04, 0.05, 0.07, 0.96)
	panel_style.border_color = Color(0.96, 0.84, 0.45, 1.0)
	panel_style.set_border_width_all(UIFrameScale.hairline())
	panel_style.set_corner_radius_all(4)
	_bond_tooltip_panel.add_theme_stylebox_override("panel", panel_style)
	GameTooltipLayer.for_owner(self).add_child(_bond_tooltip_panel)
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 8)
	margin.add_theme_constant_override("margin_top", 5)
	margin.add_theme_constant_override("margin_right", 8)
	margin.add_theme_constant_override("margin_bottom", 5)
	_bond_tooltip_panel.add_child(margin)
	var label := RichTextLabel.new()
	label.bbcode_enabled = true
	label.fit_content = true
	label.scroll_active = false
	label.custom_minimum_size = Vector2(220, 0)
	label.text = BondDisplay.build_bond_tooltip_text(_displayed_bond_id, _player.relic_system)
	margin.add_child(label)
	call_deferred("_position_bond_tooltip", _bond_tooltip_panel)


func _position_bond_tooltip(tooltip_panel: PanelContainer) -> void:
	if not is_instance_valid(tooltip_panel):
		return
	var viewport_size := get_viewport().get_visible_rect().size
	var tooltip_position := Vector2.ZERO
	if _bond_indicator != null:
		var indicator_rect := _bond_indicator.get_global_rect()
		tooltip_position = indicator_rect.position - Vector2(0.0, tooltip_panel.size.y + 8.0)
	tooltip_position.x = maxf(tooltip_position.x, 4.0)
	tooltip_position.y = clampf(tooltip_position.y, 4.0, viewport_size.y - tooltip_panel.size.y - 4.0)
	tooltip_panel.position = tooltip_position


func _hide_bond_tooltip() -> void:
	if _bond_tooltip_panel != null:
		_bond_tooltip_panel.queue_free()
		_bond_tooltip_panel = null
