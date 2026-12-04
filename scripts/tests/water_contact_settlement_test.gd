extends "res://scripts/tests/lightning_settlement_test.gd"

class WetCallbackEnemy extends EnemyController:
	var callback := ""
	func apply_wet(duration: float = 5.0, slow: float = 0.8, power: float = -1.0) -> void:
		super.apply_wet(duration, slow, power)
		if callback == "holy": apply_burning(3, 7, "callback", true, false)
		if callback == "dark": apply_burning(3, 7, "callback", false, true)
		if callback == "freeze_light":
			apply_freeze(1, {}, 0)
			apply_light(5)
		if callback == "dead": alive = false

func exercise_water(native: bool, actor: String, status: String, duration: float, slow: float, callback := "", in_audio_scope := false, persistent := false) -> Dictionary:
	seed(731)
	var host := Node2D.new()
	add_child(host)
	var enemy: EnemyController
	if actor == "callback":
		enemy = WetCallbackEnemy.new()
		enemy.callback = callback
	else: enemy = load("res://scenes/enemy/" + actor + ".tscn").instantiate()
	host.add_child(enemy)
	enemy.set_physics_process(false)
	enemy.current_hp = 10000
	prepare(enemy, status)
	if status == "slowed": enemy.apply_slow(3, 0.6, 0)
	var event := DamageEvent.create({"damage":20,"original_damage":20,"control_power":40,"source_weapon_id":"water_probe"})
	var source_player: PlayerController
	if persistent:
		source_player = preload("res://scenes/player/player_root.tscn").instantiate() as PlayerController
		source_player.auto_initialize_on_ready = false
		host.add_child(source_player)
		source_player.character_data = {"traits": [{"effect_id": "persistent_wet"}]}
		event.source_player = source_player
	var audio: RefCounted = AudioManager.begin_combat_audio()
	var rows: Array = []
	for step in 5:
		if native:
			AFTER.apply_water_contact(enemy, host, event, duration, slow, in_audio_scope)
		else:
			AFTER.apply_element(enemy, "water", {"parent":host,"hit_position":enemy.global_position,
				"source_id":event.source_weapon_id,"damage":event.damage,
				"original_damage":event.get_elemental_base_damage(),"damage_event":event,
				"wet_duration":duration,"wet_slow_multiplier":slow})
		var state := state_of(enemy)
		state["persistent_wet_remaining"] = enemy._persistent_wet_remaining
		rows.append(state)
	var result := {"states":rows,"random":randf(),"requests":audio.requests.duplicate(true),
		"suppressed":audio.suppressed_cues.duplicate(true),"reactions":audio.reactions.duplicate(true),
		"retained_scope":AudioManager.current_combat_audio() == audio}
	AudioManager.end_combat_audio()
	host.free()
	return result

func trace_wet_writes(actor: String, skip_writes: bool, persistent: bool) -> Array:
	var original := EnemyController.skip_unchanged_wet_writes
	EnemyController.skip_unchanged_wet_writes = skip_writes
	var enemy := load("res://scenes/enemy/" + actor + ".tscn").instantiate() as EnemyController
	add_child(enemy)
	enemy.set_physics_process(false)
	enemy.sprite.show()
	var states: Array = []
	for step in 10:
		if step == 5:
			enemy.clear_wet()
		var duration := 5.0 if step < 7 else 7.0
		var slow := 0.8 if step < 8 else 0.5
		if persistent:
			enemy.apply_persistent_wet(duration, 40.0)
		else:
			enemy.apply_wet(duration, slow, 40.0)
		var state := state_of(enemy)
		state["persistent_wet_remaining"] = enemy._persistent_wet_remaining
		states.append(state)
		enemy._tick_super_armor(0.31)
	enemy.free()
	EnemyController.skip_unchanged_wet_writes = original
	return states

func run() -> void:
	CampProgression.begin_transient_session()
	for actor in ["mutated_grub", "elite_rusher", "underworld_wolf"]:
		for status in ["plain","wet","burn","wet_burn","holy_burn","dark_burn","slowed","frozen","light_frozen","dead"]:
			for values in [[5.0,0.8],[-1.0,2.0],[0.2,-1.0]]:
				var baseline := exercise_water(false,actor,status,values[0],values[1])
				for in_audio_scope in [false, true]:
					check(baseline == exercise_water(true,actor,status,values[0],values[1],"",in_audio_scope), "water state/audio/RNG equivalence " + actor + " " + status)
	for callback in ["holy","dark","freeze_light","dead"]:
		var baseline := exercise_water(false,"callback","plain",5,0.8,callback)
		for in_audio_scope in [false, true]:
			check(baseline == exercise_water(true,"callback","plain",5,0.8,callback,in_audio_scope), "water callback equivalence " + callback)
	for status in ["plain", "wet", "slowed", "dark_burn", "light_frozen"]:
		var baseline := exercise_water(false,"mutated_grub",status,5,0.8,"",false,true)
		check(baseline == exercise_water(true,"mutated_grub",status,5,0.8,"",true,true), "persistent wet equivalence " + status)
	for actor in ["mutated_grub", "elite_rusher", "underworld_wolf"]:
		for persistent in [false, true]:
			var reference := trace_wet_writes(actor, false, persistent)
			check(reference == trace_wet_writes(actor, true, persistent), "wet write elision preserves full state for " + actor + " persistent=" + str(persistent))
			if actor == "elite_rusher" and not persistent:
				check(reference.any(func(row): return row["_super_armor_remaining"] > 0.0), "repeated wet still reaches elite control threshold")
	AudioManager.stop_combat_sfx()
	CampProgression.end_transient_session()
	print("WATER_CONTACT_SETTLEMENT checks=",checks," failures=",failures)
	get_tree().quit(0 if failures == 0 else 1)
