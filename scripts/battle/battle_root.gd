extends Node
class_name BattleRoot

const PLAYER_START_POSITION := Vector2.ZERO

@onready var player: PlayerController = get_node_or_null("Player")
@onready var loadout: WeaponLoadout = get_node_or_null("Loadout")
@onready var wave_manager: WaveManager = get_node_or_null("WaveManager")
@onready var enemy_root: Node2D = wave_manager.enemy_root if wave_manager != null else get_node_or_null("CombatRenderWorld/EnemyRoot")
@onready var hud: CanvasLayer = get_node_or_null("HUD")
@onready var esc_overlay: EscOverlay = get_node_or_null("EscLayer/EscOverlay")
@onready var utility_overlay: BattleUtilityOverlay = get_node_or_null("BattleUtilityOverlay")
@onready var mobile_joystick: MobileJoystick = get_node_or_null("MobileControls/MobileJoystick")

var _main_flow_coordinator: MainFlowCoordinator = null
var active_controller: ActiveCombatController
var combat_guide: CombatGuideOverlay
var _low_resolution_world_parent: Node2D = null
var _low_resolution_world_nodes: Array[Node] = []


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	var backdrop := get_node_or_null("CombatRenderWorld/Backdrop") as CavernPopulationBackdrop
	if backdrop != null:
		backdrop.use_enemy_occlusion_grid = not args.has("--occlusion-original")
	if wave_manager != null:
		if not args.has("--crowd-original"):
			wave_manager.crowd_mode = 1 if args.has("--crowd-route-only") else 2
	if player != null:
		player.position = PLAYER_START_POSITION
	_attach_world_nodes_to_low_resolution_viewport()
	if player != null and not MobileProfile.is_mobile() and player.get_viewport() is SubViewport:
		player.action_animator.apply_display_scale(2.0)
	var game_root := _find_game_root()
	if game_root != null and player != null:
		var layers: Array[CanvasLayer] = []
		var sky := get_node_or_null("BattleSky") as CanvasLayer
		if sky != null: layers.append(sky)
		CombatHitFeedback.bind_battle(player.get_viewport(), layers, game_root.get_world_presentation_surface())
	if enemy_root != null:
		EnemyController.prepare_damage_number_pool(enemy_root)
	_bind_mobile_joystick()
	_bind_to_flow()
	if wave_manager != null and player != null:
		var evacuation := NightEvacuation.new()
		wave_manager.add_child(evacuation)
		evacuation.initialize(wave_manager,player)
	var input_receivers: Array[Node] = [player]
	if loadout != null:
		active_controller = ActiveCombatController.new()
		add_child(active_controller)
		active_controller.initialize(self)
		input_receivers.append(active_controller)
	if mobile_joystick != null: input_receivers.append(mobile_joystick)
	CombatHitFeedback.set_input_receivers(input_receivers)
	if wave_manager != null:
		combat_guide = CombatGuideOverlay.new()
		add_child(combat_guide)
		combat_guide.initialize(self, _main_flow_coordinator)


func _exit_tree() -> void:
	CombatHitFeedback.unbind_battle()
	restore_world_nodes()


func _attach_world_nodes_to_low_resolution_viewport() -> void:
	var game_root := _find_game_root()
	if game_root == null:
		return
	_low_resolution_world_parent = game_root.get_world_viewport_root()
	if _low_resolution_world_parent == null:
		return
	var backdrop := get_node_or_null("CombatRenderWorld/Backdrop")
	for node in [get_node_or_null("CombatRenderWorld"), player, loadout, wave_manager]:
		if node == null or node.get_parent() == _low_resolution_world_parent:
			continue
		_low_resolution_world_nodes.append(node)
		node.reparent(_low_resolution_world_parent, false)
	if backdrop != null and backdrop.has_method("set_world_context"):
		backdrop.set_world_context(player, wave_manager)
		if wave_manager == null:
			backdrop.enemy_sort_root = enemy_root


func restore_world_nodes() -> void:
	for node in _low_resolution_world_nodes:
		if is_instance_valid(node):
			var backdrop := node.get_node_or_null("Backdrop")
			if backdrop != null and backdrop.has_method("detach_player"):
				backdrop.detach_player()
	for node in _low_resolution_world_nodes:
		if is_instance_valid(node) and node.get_parent() != self:
			node.reparent(self, false)
	_low_resolution_world_nodes.clear()
	_low_resolution_world_parent = null


func _process(delta: float) -> void:
	if _main_flow_coordinator == null or loadout == null:
		return
	if _main_flow_coordinator.get_current_state() not in [MainFlowCoordinator.STATE_WAVE_COMBAT, MainFlowCoordinator.STATE_FREE_COMBAT]:
		return
	loadout.tick(delta)


func _unhandled_input(event: InputEvent) -> void:
	if OS.has_feature("android"):
		return
	if _main_flow_coordinator == null:
		return
	if not (event is InputEventKey):
		return
	var key_event := event as InputEventKey
	if not key_event.pressed or key_event.echo:
		return
	if key_event.keycode != KEY_ESCAPE:
		return
	if active_controller != null and active_controller.cancel_aim():
		get_viewport().set_input_as_handled()
		return
	var state := _main_flow_coordinator.get_current_state()
	if state in [MainFlowCoordinator.STATE_FREE_COMBAT, MainFlowCoordinator.STATE_WAVE_COMBAT, MainFlowCoordinator.STATE_BATTLE_PREPARE]:
		_main_flow_coordinator.request_esc_overlay()
	elif state == MainFlowCoordinator.STATE_ESC_OVERLAY:
		_main_flow_coordinator.close_esc_overlay()
	elif state == MainFlowCoordinator.STATE_BATTLE_UTILITY:
		_main_flow_coordinator.close_battle_utility()


func _bind_to_flow() -> void:
	var coordinator := _find_main_flow_coordinator()
	if coordinator == null:
		return
	_main_flow_coordinator = coordinator
	coordinator.bind_battle_context(player, loadout, wave_manager)
	if utility_overlay != null:
		utility_overlay.bind_flow(coordinator)
	if hud != null and hud.has_method("bind_context"):
		hud.bind_context(coordinator, player, wave_manager)
	if not coordinator.state_changed.is_connected(_on_flow_state_changed):
		coordinator.state_changed.connect(_on_flow_state_changed)
	if esc_overlay != null and not esc_overlay.back_pressed.is_connected(_on_esc_back_pressed):
		esc_overlay.back_pressed.connect(_on_esc_back_pressed)
	_apply_esc_overlay_visibility(coordinator.get_current_state())
	_apply_mobile_controls(coordinator.get_current_state())


func _on_flow_state_changed(previous_state: String, current_state: String) -> void:
	if current_state != MainFlowCoordinator.STATE_WAVE_COMBAT:
		CombatHitFeedback.clear()
	if active_controller != null:
		active_controller.clear_input()
	if loadout != null and loadout.active_combat_enabled and current_state in [MainFlowCoordinator.STATE_WAVE_END_ABSORB, MainFlowCoordinator.STATE_BATTLE_RESULT]:
		for weapon in loadout.weapon_instances:
			loadout._clear_weapon_runtime(weapon)
	var settings_over_esc := current_state == MainFlowCoordinator.STATE_BATTLE_UTILITY and _main_flow_coordinator.get_battle_display_state() == MainFlowCoordinator.STATE_ESC_OVERLAY
	var returning_to_esc := previous_state == MainFlowCoordinator.STATE_BATTLE_UTILITY and current_state == MainFlowCoordinator.STATE_ESC_OVERLAY
	if previous_state == MainFlowCoordinator.STATE_COMBAT_GUIDE and settings_over_esc:
		_apply_esc_overlay_visibility(MainFlowCoordinator.STATE_ESC_OVERLAY)
	if not settings_over_esc and not returning_to_esc:
		_apply_esc_overlay_visibility(current_state)
	_apply_mobile_controls(current_state)


func _bind_mobile_joystick() -> void:
	if mobile_joystick == null:
		return
	if not mobile_joystick.direction_changed.is_connected(_on_mobile_joystick_direction_changed):
		mobile_joystick.direction_changed.connect(_on_mobile_joystick_direction_changed)
	# Top-bar actions are siblings of HUD, so reserve their touch regions too.
	mobile_joystick.set_touch_blocker_root(hud, [get_node("BattleTopBar")])
	mobile_joystick.set_mobile_input_enabled(false)


func _apply_mobile_controls(state: String) -> void:
	var should_enable := MobileProfile.is_mobile() and state in [MainFlowCoordinator.STATE_FREE_COMBAT, MainFlowCoordinator.STATE_WAVE_COMBAT]
	if mobile_joystick != null:
		mobile_joystick.set_mobile_input_enabled(should_enable)
	if not should_enable and player != null:
		player.set_mobile_move_direction(Vector2.ZERO)


func _on_mobile_joystick_direction_changed(direction: Vector2) -> void:
	if player == null:
		return
	var can_move := _main_flow_coordinator != null and _main_flow_coordinator.get_current_state() in [MainFlowCoordinator.STATE_FREE_COMBAT, MainFlowCoordinator.STATE_WAVE_COMBAT]
	player.set_mobile_move_direction(direction if can_move else Vector2.ZERO)


func _apply_esc_overlay_visibility(state: String) -> void:
	if esc_overlay == null:
		return
	var should_show := state == MainFlowCoordinator.STATE_ESC_OVERLAY
	if should_show and _main_flow_coordinator != null and esc_overlay.has_method("configure"):
		esc_overlay.configure(_main_flow_coordinator.get_bound_player(), _main_flow_coordinator.get_bound_loadout())
	if should_show:
		esc_overlay.show_overlay()
	else:
		esc_overlay.hide_overlay()


func _on_esc_back_pressed() -> void:
	if _main_flow_coordinator != null:
		_main_flow_coordinator.close_esc_overlay()


func _find_game_root() -> GameRoot:
	var current: Node = self
	while current != null:
		if current is GameRoot:
			return current as GameRoot
		current = current.get_parent()
	return null


func _find_main_flow_coordinator() -> MainFlowCoordinator:
	var current: Node = self
	while current != null:
		if current is GameRoot:
			return (current as GameRoot).get_main_flow_coordinator()
		current = current.get_parent()
	return null
