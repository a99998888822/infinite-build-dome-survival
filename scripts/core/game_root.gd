extends Node
class_name GameRoot

const MAIN_FLOW_COORDINATOR_SCENE: PackedScene = preload("res://scenes/core/main_flow_coordinator.tscn")
const WORLD_RENDER_SIZE := Vector2i(1920, 1080)

var core_root: Node = null
var world_root: Node2D = null
var ui_root: CanvasLayer = null
var debug_root: Node = null
var _main_flow_coordinator: MainFlowCoordinator = null
var _world_viewport_layer: CanvasLayer = null
var _world_viewport_container: SubViewportContainer = null
var _world_viewport: SubViewport = null
var _world_viewport_root: Node2D = null
var _taptap_account_panel: CanvasLayer
var _taptap_blocked := false
var _paused_before_taptap := false


func _enter_tree() -> void:
	_configure_content_scale()


func _ready() -> void:
	# 根场景只负责准备通用容器，不写具体玩法规则。
	core_root = _ensure_child("CoreRoot", Node.new())
	world_root = _ensure_child("WorldRoot", Node2D.new()) as Node2D
	ui_root = _ensure_child("UiRoot", CanvasLayer.new()) as CanvasLayer
	debug_root = _ensure_child("DebugRoot", Node.new())
	_setup_world_viewport()
	_ensure_main_flow_coordinator()
	if TapTapSession.is_required():
		_taptap_account_panel = preload("res://scripts/ui/taptap_account_panel.gd").new()
		add_child(_taptap_account_panel)
		TapTapSession.state_changed.connect(_on_taptap_state_changed)
		CloudSave.profile_replaced.connect(_on_cloud_profile_replaced)
		_on_taptap_state_changed()
	GameGlobal.set_game_mode("game")
	GameGlobal.set_runtime_flag("game_root_ready", true)
	GameGlobal.log_debug("game root ready")


func _on_cloud_profile_replaced() -> void:
	# A different account or restored metaprogression cannot inherit an old run.
	_paused_before_taptap = false
	if _main_flow_coordinator != null:
		_main_flow_coordinator.enter_start_page()


func _on_taptap_state_changed() -> void:
	var blocked := not TapTapSession.can_enter_game()
	if blocked == _taptap_blocked:
		return
	_taptap_blocked = blocked
	if blocked:
		_paused_before_taptap = _main_flow_coordinator._battle_runtime_pause_requested
		GameGlobal.set_runtime_flag("battle_runtime_paused", true)
		# Disable gameplay/input without competing with hitstop's SceneTree pause.
		# The account panel uses PROCESS_MODE_ALWAYS and remains interactive.
		process_mode = Node.PROCESS_MODE_DISABLED
	else:
		process_mode = Node.PROCESS_MODE_INHERIT
		GameGlobal.set_runtime_flag("battle_runtime_paused", _paused_before_taptap)


func _configure_content_scale() -> void:
	var window := get_window()
	if window == null:
		return
	window.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	window.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
	# All platforms and review entry points use the production design canvas.
	window.content_scale_size = Vector2i(
		int(ProjectSettings.get_setting("display/window/size/viewport_width")),
		int(ProjectSettings.get_setting("display/window/size/viewport_height")),
	)
	if MobileProfile.is_mobile():
		MobileProfile.apply_to_window(window)


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST:
		_handle_android_back_request()


func _handle_android_back_request() -> void:
	if _taptap_account_panel != null and _taptap_account_panel.is_open():
		_taptap_account_panel.handle_back()
		return
	if bool(GameGlobal.get_runtime_flag("battle_loading", false)):
		return
	var flow := get_main_flow_coordinator()
	if flow == null:
		return
	match flow.get_current_state():
		MainFlowCoordinator.STATE_WAVE_COMBAT, MainFlowCoordinator.STATE_BATTLE_PREPARE:
			flow.request_esc_overlay()
		MainFlowCoordinator.STATE_ESC_OVERLAY:
			flow.close_esc_overlay()
		MainFlowCoordinator.STATE_QUICK_ENCHANTMENT:
			flow.close_quick_enchantment()
		MainFlowCoordinator.STATE_BATTLE_UTILITY:
			flow.close_battle_utility()
		MainFlowCoordinator.STATE_SHOP_POPUP:
			flow.close_shop_popup()
		MainFlowCoordinator.STATE_FINANCE_POPUP:
			var finance := find_child("FinancePopup", true, false) as FinancePopup
			if finance != null:
				finance.handle_back_request()
		MainFlowCoordinator.STATE_WAVE_CHALLENGE:
			flow.return_from_wave_challenge()
		MainFlowCoordinator.STATE_BUNKER_SETTLEMENT:
			flow.close_bunker_settlement()
		MainFlowCoordinator.STATE_INTEREST_SETTLEMENT:
			flow.close_interest_settlement()
		MainFlowCoordinator.STATE_BATTLE_RESULT:
			flow.confirm_battle_result()
		MainFlowCoordinator.STATE_CHARACTER_SELECT, MainFlowCoordinator.STATE_CAMP_ENTRY:
			flow.enter_start_page()
		MainFlowCoordinator.STATE_START_PAGE:
			get_tree().quit()


func get_main_flow_coordinator() -> MainFlowCoordinator:
	return _ensure_main_flow_coordinator()


func get_core_root() -> Node:
	return core_root


func get_world_root() -> Node2D:
	return world_root


func get_ui_root() -> CanvasLayer:
	return ui_root


func get_world_viewport_root() -> Node2D:
	return _world_viewport_root if _world_viewport_root != null else world_root


func get_world_presentation_surface() -> CanvasItem:
	return _world_viewport_container


func get_debug_root() -> Node:
	return debug_root


func add_to_core(node: Node) -> bool:
	# 供业务模块把全局性节点挂到核心层。
	return _attach_node(node, core_root)


func add_to_world(node: Node) -> bool:
	# 供战斗、营地、关卡等模块把实体挂到世界层。
	return _attach_node(node, world_root)


func add_to_ui(node: Node) -> bool:
	# 供界面模块把界面节点挂到 UI 层。
	return _attach_node(node, ui_root)


func _setup_world_viewport() -> void:
	if _world_viewport_root != null and is_instance_valid(_world_viewport_root):
		return
	_world_viewport_layer = CanvasLayer.new()
	_world_viewport_layer.name = "WorldViewportLayer"
	_world_viewport_layer.layer = -3
	add_child(_world_viewport_layer)
	_world_viewport_container = SubViewportContainer.new()
	_world_viewport_container.name = "WorldViewportContainer"
	# World and UI share the native 1920x1080 canvas. Window stretching is
	# applied once by the root viewport, including on smaller displays.
	_world_viewport_container.size = Vector2(WORLD_RENDER_SIZE)
	_world_viewport_container.stretch = true
	_world_viewport_container.stretch_shrink = 1
	_world_viewport_container.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_world_viewport_container.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_world_viewport_layer.add_child(_world_viewport_container)
	_world_viewport = SubViewport.new()
	_world_viewport.name = "WorldViewport"
	_world_viewport.size = WORLD_RENDER_SIZE
	_world_viewport.canvas_item_default_texture_filter = Viewport.DEFAULT_CANVAS_ITEM_TEXTURE_FILTER_NEAREST
	_world_viewport.snap_2d_transforms_to_pixel = true
	_world_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_world_viewport.transparent_bg = true
	_world_viewport.handle_input_locally = false
	_world_viewport_container.add_child(_world_viewport)
	_world_viewport_root = Node2D.new()
	_world_viewport_root.name = "WorldViewportRoot"
	_world_viewport.add_child(_world_viewport_root)
	_fit_world_viewport()
	get_viewport().size_changed.connect(_fit_world_viewport)


func _fit_world_viewport() -> void:
	if not is_instance_valid(_world_viewport_container):
		return
	var canvas_size := get_viewport().get_visible_rect().size
	var render_size := WORLD_RENDER_SIZE
	if MobileProfile.is_mobile() and canvas_size.x > 0.0 and canvas_size.y > 0.0:
		# A 20:9 phone expands the canvas horizontally. Stretching the 16:9 world
		# target into it made the container scale x 0.86 / y 0.69, so every sprite
		# rendered 25% wider (squashed). Matching the world target to the phone
		# aspect keeps the scale uniform: more battlefield, one world unit still
		# one physical pixel.
		render_size = Vector2i(
			int(round(float(WORLD_RENDER_SIZE.y) * canvas_size.x / canvas_size.y)),
			WORLD_RENDER_SIZE.y,
		)
	if _world_viewport != null and _world_viewport.size != render_size:
		_world_viewport.size = render_size
	_world_viewport_container.size = Vector2(render_size)
	_world_viewport_container.scale = Vector2.ONE * (canvas_size.y / float(render_size.y))



func _ensure_main_flow_coordinator() -> MainFlowCoordinator:
	# 主流程协调器优先复用场景里已有实例，没有则动态补上。
	if _main_flow_coordinator != null and is_instance_valid(_main_flow_coordinator):
		return _main_flow_coordinator
	if core_root == null:
		return null
	for child in core_root.get_children():
		if child is MainFlowCoordinator:
			_main_flow_coordinator = child
			return _main_flow_coordinator
	var coordinator := MAIN_FLOW_COORDINATOR_SCENE.instantiate() as MainFlowCoordinator
	if coordinator == null:
		push_error("[GameRoot] failed to instantiate main flow coordinator.")
		return null
	core_root.add_child(coordinator)
	_main_flow_coordinator = coordinator
	return _main_flow_coordinator


func _ensure_child(child_name: String, fallback_node: Node) -> Node:
	var existing := get_node_or_null(child_name)
	if existing != null and _is_expected_child_type(existing, fallback_node):
		fallback_node.free()
		return existing
	if existing != null:
		push_error("[GameRoot] child '%s' has an incompatible type: %s" % [child_name, existing.get_class()])
		remove_child(existing)
		existing.queue_free()
	fallback_node.name = child_name
	add_child(fallback_node)
	return fallback_node


func _is_expected_child_type(existing: Node, fallback_node: Node) -> bool:
	if fallback_node is CanvasLayer:
		return existing is CanvasLayer
	if fallback_node is Node2D:
		return existing is Node2D
	return existing is Node


func _attach_node(node: Node, target_parent: Node) -> bool:
	if node == null or target_parent == null:
		return false
	if node.get_parent() != null and node.get_parent() != target_parent:
		node.reparent(target_parent)
	elif node.get_parent() == null:
		target_parent.add_child(node)
	return true
