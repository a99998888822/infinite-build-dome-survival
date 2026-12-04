extends "res://scripts/tests/active_combat_integration_test.gd"
## Both desktop movement schemes share one casting contract: with Quick Cast on a
## number key releases at the pointer; with it off the same key only aims and the
## left click confirms.

const POINTER := Vector2(860, 370)

func press_key(code: Key, echo := false) -> void:
	if DisplayServer.get_name() != "headless":
		await key(code, true, echo)
		await key(code, false)
	else:
		var event := InputEventKey.new()
		event.physical_keycode = code
		event.pressed = true
		event.echo = echo
		controller._unhandled_input(event)
		await frames()

func press_mouse(button: MouseButton) -> void:
	if DisplayServer.get_name() != "headless":
		await mouse(POINTER, button)
		await mouse(POINTER, button, false)
	else:
		var event := InputEventMouseButton.new()
		event.position = POINTER
		event.button_index = button
		event.pressed = true
		controller._input(event)
		controller._unhandled_input(event)
		event.pressed = false
		controller._input(event)
		await frames()

func arm(weapon: WeaponInstance) -> void:
	# Reopen one skill between checks without waiting out its real cooldown.
	loadout.active_casting.interrupt(weapon)
	loadout.active_casting.states.erase(weapon.instance_id)
	controller.cancel_aim()

func _run() -> void:
	CampProgression.begin_transient_session()
	preload("res://scripts/tests/cast_policy_test_support.gd").apply(false)
	game = load("res://scenes/core/game_root.tscn").instantiate()
	get_tree().root.add_child(game)
	get_tree().current_scene = game
	get_tree().root.size = Vector2i(1280, 720)
	get_tree().root.content_scale_size = Vector2i(1280, 720)
	await frames(12)
	await boot()
	battle.set_process(false)
	player.set_physics_process(false)
	check(controller.can_control(), "production battle accepts combat input")
	var bow := loadout.weapon_instances[0]
	for keyboard_mode in [false, true]:
		var label := " WASD=" + str(keyboard_mode)
		var cast_key := KEY_KP_1 if keyboard_mode else KEY_1
		CombatSettings.set_option("keyboard_movement", keyboard_mode, false)
		# Quick Cast on: one key press releases at the pointer.
		CombatSettings.set_option("quick_cast", true, false)
		await arm(bow)
		var before := bow.volley_index
		await press_key(cast_key, true)
		check(bow.volley_index == before, "echo never casts an available skill" + label)
		await press_mouse(MOUSE_BUTTON_LEFT)
		check(bow.volley_index == before and controller.selected_weapon == null, "quick cast needs no confirmation click" + label)
		await press_mouse(MOUSE_BUTTON_WHEEL_DOWN)
		check(bow.volley_index == before and controller.selected_weapon == null, "the wheel never casts or aims" + label)
		await press_key(cast_key)
		check(bow.volley_index == before + 1 and controller.selected_weapon == null, "number key releases at once while quick cast is on" + label)
		await press_key(cast_key)
		check(bow.volley_index == before + 1, "cooldown rejects another key press" + label)
		await press_mouse(MOUSE_BUTTON_RIGHT)
		check(player.has_move_destination == not keyboard_mode, "right click moves only in the mouse movement scheme" + label)
		check(controller.selected_weapon == null and not controller.indicator.visible, "right click never starts an aim" + label)
		# Quick Cast off: the number key aims, the left click confirms.
		CombatSettings.set_option("quick_cast", false, false)
		await arm(bow)
		before = bow.volley_index
		await press_key(cast_key)
		check(bow.volley_index == before and controller.selected_weapon == bow and controller.indicator.visible, "number key only aims when quick cast is off" + label)
		check(battle.find_child("CurrentWeaponCursor", true, false) == null, "manual aim does not create a cursor weapon icon" + label)
		await press_mouse(MOUSE_BUTTON_LEFT)
		check(bow.volley_index == before + 1 and controller.selected_weapon == null and not controller.indicator.visible, "left click confirms the aimed skill" + label)
		check(player.has_move_destination == not keyboard_mode, "casting preserves the movement order" + label)
		await arm(bow)
		await press_key(cast_key)
		await press_mouse(MOUSE_BUTTON_RIGHT)
		check(controller.selected_weapon == null and not controller.indicator.visible, "right click cancels the aim" + label)
		check(bow.volley_index == before + 1, "cancelled aim never releases the skill" + label)

	# Automatic skills keep their own policy in both schemes.
	CombatSettings.set_option("quick_cast", true, false)
	CombatSettings.set_weapon_auto_cast(bow.weapon_id, true, false)
	await arm(bow)
	var before_auto := bow.volley_index
	await press_key(KEY_1)
	check(bow.volley_index == before_auto and controller.selected_weapon == null, "automatic attack policy is not overridden by its hotkey")

	for record: Dictionary in DataRegistry.get_table("weapons"):
		if loadout.weapon_instances.size() >= 8:
			break
		if str(record.id) not in ["weapon_camp_dagger", "weapon_plasma_cannon"] and not loadout.has_weapon(record.id):
			loadout.equip_weapon(record.id)
	check(loadout.weapon_instances.size() == 8, "fill the first eight equipment slots")
	check(loadout.equip_weapon("weapon_camp_dagger") and loadout.equip_weapon("weapon_plasma_cannon"), "equip skills in the ninth and tenth slots")
	var ninth := loadout.weapon_instances[8]
	var tenth := loadout.weapon_instances[9]
	await press_key(KEY_9)
	check(ninth.volley_index == 1 and tenth.volley_index == 0, "key 9 releases the ninth skill")
	await press_key(KEY_0)
	check(tenth.volley_index == 0, "key 0 is not a cast binding")
	await press_key(KEY_TAB)
	check(controller.hotkey_page == 1 and tenth.volley_index == 0, "Tab switches pages without firing")
	await press_key(KEY_1)
	check(tenth.volley_index == 1, "the tenth skill casts with key 1 on the next page")
	loadout.remove_weapon(tenth.weapon_id)
	check(controller.hotkey_page == 0, "removing the last page restores the first hotkey page")

	CombatSettings.set_option("quick_cast", true, false)
	flow.enter_start_page()
	await frames(6)
	AudioManager.stop_combat_sfx()
	AudioManager.stop_bgm()
	AudioManager._bgm_player.stream = null
	await frames(6)
	print("KEYBOARD_MOUSE_CAST_COMPLETE checks=%d failures=%d" % [checks, failures])
	get_tree().quit(1 if failures else 0)
