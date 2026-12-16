extends Node
class_name FinanceUIController

@onready var finance_popup: FinancePopup = $PopupLayer/FinancePopup
const SAFE_ROOM := preload("res://scenes/bunker/finance_safe_room.tscn")
var _room: Node2D
var _room_payload: Dictionary
var _original_backdrop_material: Material
var _hidden_world_layers: Array[CanvasLayer] = []
var _flow: MainFlowCoordinator
var _hud: BattleHud
var _attempts := 0
var _last_rect := Rect2()
var _suspended_for_inspection := false
var challenge_popup: WaveChallengePopup
var bunker_receipt: InterestArrivalPresentation


func _ready() -> void:
	challenge_popup = WaveChallengePopup.new()
	challenge_popup.name = "WaveChallengePopup"
	var challenge_layer := CanvasLayer.new()
	challenge_layer.name = "ChallengeLayer"
	challenge_layer.layer = 30 # Above the HUD drawer (29); suspended when settings open.
	add_child(challenge_layer)
	challenge_layer.add_child(challenge_popup)
	bunker_receipt = InterestArrivalPresentation.new()
	bunker_receipt.name = "BunkerSettlementReceipt"
	bunker_receipt.modal = true
	challenge_layer.add_child(bunker_receipt)
	bunker_receipt.finished.connect(_on_receipt_finished)
	get_viewport().size_changed.connect(_layout_bunker_receipt)
	_bind.call_deferred()


func _bind() -> void:
	var current: Node = self
	while current != null:
		if current is GameRoot:
			_flow = current.get_main_flow_coordinator()
			break
		current = current.get_parent()
	if _flow == null:
		_attempts += 1
		if _attempts < 30: _bind.call_deferred()
		return
	_flow.modal_requested.connect(_on_modal_requested)
	_flow.modal_closed.connect(_on_modal_closed)
	_flow.preparation_changed.connect(_on_preparation_changed)
	_flow.state_changed.connect(_on_flow_state_changed)
	_flow.flow_reset.connect(_on_flow_reset)
	finance_popup.bind_flow(_flow)
	finance_popup.room_back_requested.connect(_close_station)
	challenge_popup.flow = _flow


func _on_modal_requested(state: String, payload: Dictionary) -> void:
	if state == MainFlowCoordinator.STATE_BUNKER_SETTLEMENT:
		_layout_bunker_receipt()
		bunker_receipt.present(BunkerTaxReport.build(payload))
		return
	if state == MainFlowCoordinator.STATE_WAVE_CHALLENGE:
		challenge_popup.present(payload)
		return
	if state not in [MainFlowCoordinator.STATE_FINANCE_POPUP, MainFlowCoordinator.STATE_QUICK_ENCHANTMENT]: return
	if state == MainFlowCoordinator.STATE_FINANCE_POPUP:
		_room_payload = payload
		if not is_instance_valid(_room):
			_room = SAFE_ROOM.instantiate()
			var game := _flow.get_parent().get_parent() as GameRoot
			game.add_child(_room)
			for name: String in ["WorldViewportLayer", "BattleEnvironment", "BattleSky"]:
				var layer := game.find_child(name, true, false) as CanvasLayer
				if layer != null and layer.visible:
					_hidden_world_layers.append(layer)
					layer.hide()
			_hud = game.find_child("HUD", true, false) as BattleHud
			_update_room_backdrop(false)
			if is_instance_valid(_flow._bound_player):
				_room.configure_character(_flow._bound_player.character_id)
			_room.station_requested.connect(_open_station)
		return
	_open_finance(payload)


func _on_receipt_finished() -> void:
	if _flow.current_state == MainFlowCoordinator.STATE_BUNKER_SETTLEMENT:
		_flow.close_bunker_settlement()
	elif is_instance_valid(_room) and _flow.current_state == MainFlowCoordinator.STATE_FINANCE_POPUP:
		_room.set_interactive(true)


func _unhandled_key_input(event: InputEvent) -> void:
	if not is_instance_valid(_room) or _flow.current_state != MainFlowCoordinator.STATE_FINANCE_POPUP:
		return
	if finance_popup.visible or not event.is_action_pressed("ui_cancel"):
		return
	get_viewport().set_input_as_handled()
	if bunker_receipt.is_active():
		bunker_receipt.skip()
	else:
		_flow.request_esc_overlay()


func _open_station(station: String) -> void:
	if _flow.current_state != MainFlowCoordinator.STATE_FINANCE_POPUP or finance_popup.visible:
		return
	if station == "door":
		_flow.close_finance_popup()
		return
	finance_popup.room_station = station
	_room.set_interactive(false)
	_open_finance(_room_payload)
	_update_room_backdrop(true)


func _open_finance(payload: Dictionary) -> void:
	_suspended_for_inspection = false
	_apply_safe_rect(true)
	finance_popup.configure(payload)
	finance_popup.show_popup()


func _close_station() -> void:
	finance_popup.hide()
	finance_popup.room_station = ""
	if is_instance_valid(_room):
		_room.set_interactive(true)
	_update_room_backdrop(false)


func _release_room() -> void:
	for layer in _hidden_world_layers:
		if is_instance_valid(layer): layer.show()
	_hidden_world_layers.clear()
	if is_instance_valid(_room):
		bunker_receipt.stop()
		_room.hide()
		if is_instance_valid(_flow._bound_player):
			_flow._bound_player.camera_2d.make_current()
		if is_instance_valid(_hud) and _original_backdrop_material != null:
			_hud.modal_backdrop.material = _original_backdrop_material
		_original_backdrop_material = null
		_room.queue_free()
	_room = null
	finance_popup.room_station = ""


func _on_preparation_changed(payload: Dictionary) -> void:
	_room_payload = payload
	if finance_popup.visible:
		finance_popup.configure(payload)


func _on_modal_closed(state: String) -> void:
	if state == MainFlowCoordinator.STATE_BUNKER_SETTLEMENT: bunker_receipt.stop()
	if state == MainFlowCoordinator.STATE_WAVE_CHALLENGE: challenge_popup.dismiss()
	if state in [MainFlowCoordinator.STATE_FINANCE_POPUP, MainFlowCoordinator.STATE_QUICK_ENCHANTMENT]:
		_suspended_for_inspection = false
		finance_popup.hide_popup()


func _on_flow_state_changed(previous: String, current: String) -> void:
	if current == MainFlowCoordinator.STATE_BATTLE_RESULT: challenge_popup.dismiss()
	var in_room := current == MainFlowCoordinator.STATE_FINANCE_POPUP
	var room_overlay := current in [MainFlowCoordinator.STATE_ESC_OVERLAY, MainFlowCoordinator.STATE_BATTLE_UTILITY]
	if not in_room and not room_overlay:
		_release_room()
	elif is_instance_valid(_room):
		_room.set_interactive(in_room and not finance_popup.visible and not bunker_receipt.is_active())
		if in_room:
			_restore_room_backdrop.call_deferred()
			call_deferred("_restore_room_backdrop_late")
	if previous == MainFlowCoordinator.STATE_WAVE_CHALLENGE and current == MainFlowCoordinator.STATE_BATTLE_UTILITY:
		challenge_popup.hide()
	elif previous == MainFlowCoordinator.STATE_BATTLE_UTILITY and current == MainFlowCoordinator.STATE_WAVE_CHALLENGE:
		challenge_popup.show()
	if previous == MainFlowCoordinator.STATE_FINANCE_POPUP and current == MainFlowCoordinator.STATE_ESC_OVERLAY and finance_popup.visible:
		_suspended_for_inspection = true
		# Preserve the existing widgets and scroll state while the list is open.
		finance_popup.hide()
	elif _suspended_for_inspection and current == MainFlowCoordinator.STATE_FINANCE_POPUP:
		_suspended_for_inspection = false
		_apply_safe_rect(true)
		finance_popup.show()
		if is_instance_valid(_room):
			_room.set_interactive(false)


func _on_flow_reset() -> void:
	_release_room()
	challenge_popup.dismiss()
	bunker_receipt.stop()
	_suspended_for_inspection = false
	finance_popup.hide_popup()


func _process(_delta: float) -> void:
	if finance_popup.visible: _apply_safe_rect()


func _restore_room_backdrop() -> void:
	if is_instance_valid(_room) and _flow.current_state == MainFlowCoordinator.STATE_FINANCE_POPUP:
		_update_room_backdrop(finance_popup.visible)


func _restore_room_backdrop_late() -> void:
	if is_instance_valid(_room) and _flow.current_state == MainFlowCoordinator.STATE_FINANCE_POPUP:
		_update_room_backdrop(finance_popup.visible)


func _update_room_backdrop(panel_open: bool) -> void:
	if not is_instance_valid(_hud) or _hud.modal_backdrop == null:
		return
	if _original_backdrop_material == null:
		_original_backdrop_material = _hud.modal_backdrop.material
		var material := _original_backdrop_material.duplicate() as ShaderMaterial
		material.set_shader_parameter("blur_radius", 2.0)
		material.set_shader_parameter("dark_tint", Color(0.03, 0.05, 0.08, 0.27))
		_hud.modal_backdrop.material = material
	_hud._set_modal_backdrop_visible(panel_open)


func _layout_bunker_receipt() -> void:
	var viewport := get_viewport().get_visible_rect()
	bunker_receipt.arrange(viewport.size, Vector2(88, 56), Rect2(Vector2.ZERO, viewport.size).grow(-16))


func _apply_safe_rect(force: bool = false) -> void:
	if not is_instance_valid(_hud):
		var game := get_tree().current_scene
		if game != null: _hud = game.find_child("HUD", true, false) as BattleHud
	var viewport := get_viewport().get_visible_rect().size
	finance_popup.main_panel.visible = viewport.x >= 1000 or _hud == null or not _hud.is_stats_drawer_open()
	var safe := _hud.get_modal_safe_rect() if _hud != null else Rect2(16, 72, viewport.x - 352, viewport.y - 128)
	if FinanceSceneLayout.supports(viewport):
		var right := viewport.x - 36
		if _hud != null and _hud.is_stats_drawer_open():
			right = minf(right, _hud.stats_drawer.global_position.x - 14)
		safe = Rect2(0, 0, right, viewport.y)
		if force or safe != _last_rect:
			_last_rect = safe
			finance_popup.set_safe_rect(safe)
		return
	var top := minf(72, viewport.y * 0.18)
	var bottom := minf(56, viewport.y * 0.14)
	if viewport.y < 480:
		top = 60
		bottom = 8
	safe.position.y = top
	safe.size.y = maxf(180, viewport.y - top - bottom)
	if viewport.x < 1000:
		safe.position.x = 12
		safe.size.x = viewport.x - 56
	if force or safe != _last_rect:
		_last_rect = safe
		finance_popup.set_safe_rect(safe)
