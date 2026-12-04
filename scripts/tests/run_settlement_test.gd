extends Node

class FailingSave:
	extends "res://autoloads/camp_progression.gd"
	func save_state() -> bool: return false

var checks := 0
var failures := 0
var completed := false
var capture_dir := ""
var game: GameRoot
var flow: MainFlowCoordinator
var manager: WaveManager


func _ready() -> void:
	L10n.set_locale("zh_CN", false)
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--capture-dir="): capture_dir = arg.trim_prefix("--capture-dir=")
	_run.call_deferred()


func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok: failures += 1
	print("PASS " if ok else "FAIL ", label)


func frames(count := 5) -> void:
	for i in count: await get_tree().process_frame


func _run() -> void:
	# Desktop-canvas contract: this suite drives the pointer over coordinates
	# derived from the 1920x1080 canvas, which the phone profile lifts.
	if MobileProfile.is_mobile():
		print("run_settlement_test skipped: desktop-canvas contract")
		get_tree().quit(0)
		return
	CampProgression.begin_transient_session()
	_rules()
	await _live()
	check(completed, "all live assertions reached")
	if is_instance_valid(game): game.queue_free()
	AudioManager.stop_bgm()
	await frames()
	print("RUN_SETTLEMENT_COMPLETE checks=%d failures=%d" % [checks, failures])
	get_tree().quit(1 if failures else 0)


func _rules() -> void:
	var config := RunSettlement.configuration()
	var gold_gradient := RunSettlement.gradient_of(config, "gold")
	var hit_gradient := RunSettlement.gradient_of(config, "max_hit")
	var damage_gradient := RunSettlement.gradient_of(config, "damage")
	check(RunSettlement.points_per_wave(config) == 3, "every cleared wave pays three points before the difficulty tier")
	check(int(gold_gradient.get("first_digit_count", 0)) == 3 and roundi(float(gold_gradient.get("base_points", 0.0))) == 60
		and is_equal_approx(float(gold_gradient.get("step_multiplier", 0.0)), 2.0), "gold pays from three digits, sixty points, doubled per extra digit")
	check(str(hit_gradient.get("mode", "")) == "ladder" and int(hit_gradient.get("gate_value", 0)) == 50
		and int(hit_gradient.get("first_value", 0)) == 100
		and roundi(float(hit_gradient.get("base_points", 0.0))) == 60
		and is_equal_approx(float(hit_gradient.get("value_step", 0.0)), 2.0)
		and roundi(float(hit_gradient.get("points_increment", 0.0))) == 12
		and str(hit_gradient.get("round", "")) == "up", "largest hit pays nothing below 50, then sixty points and twelve more per doubled tier without a cap")
	check(int(damage_gradient.get("first_digit_count", 0)) == 5 and roundi(float(damage_gradient.get("base_points", 0.0))) == 60
		and is_equal_approx(float(damage_gradient.get("step_multiplier", 0.0)), 2.0), "total damage pays from five digits, sixty points, doubled per extra digit")
	var outcomes: Dictionary = config.get("outcome_multipliers", {})
	check(is_equal_approx(float(outcomes.get("victory", 0.0)), 1.0) and is_equal_approx(float(outcomes.get("defeat", 0.0)), 0.6)
		and is_equal_approx(float(outcomes.get("retreat", 0.0)), 0.6), "victory pays in full while defeat and retreat pay sixty percent")
	check(not config.has("defeat_compensation"), "the old defeat compensation is retired")
	# A gradient pays nothing below its first paying digit count and steps once
	# per additional digit, so the money scales itself without a budget reference.
	check(RunSettlement.gradient_points(99, gold_gradient) == 0 and RunSettlement.gradient_points(100, gold_gradient) == 60
		and RunSettlement.gradient_points(999, gold_gradient) == 60 and RunSettlement.gradient_points(1000, gold_gradient) == 120
		and RunSettlement.gradient_points(10000, gold_gradient) == 240 and RunSettlement.gradient_points(100000, gold_gradient) == 480, "gold gradient steps 0 / 60 / 120 / 240 / 480")
	check(RunSettlement.gradient_points(49, hit_gradient) == 0 and RunSettlement.gradient_points(50, hit_gradient) == 60
		and RunSettlement.gradient_points(100, hit_gradient) == 60 and RunSettlement.gradient_points(101, hit_gradient) == 72
		and RunSettlement.gradient_points(200, hit_gradient) == 72 and RunSettlement.gradient_points(201, hit_gradient) == 84
		and RunSettlement.gradient_points(1600, hit_gradient) == 108 and RunSettlement.gradient_points(1601, hit_gradient) == 120
		and RunSettlement.gradient_points(3201, hit_gradient) == 132 and RunSettlement.gradient_points(12800, hit_gradient) == 144
		and RunSettlement.gradient_points(12801, hit_gradient) == 156, "largest hit tiers 0 / 60 / 72 / 84 / 108 / 120 / 132 / 144 / 156 with a fading slope")
	check(RunSettlement.gradient_points(9999, damage_gradient) == 0 and RunSettlement.gradient_points(10000, damage_gradient) == 60
		and RunSettlement.gradient_points(100000, damage_gradient) == 120 and RunSettlement.gradient_points(1000000, damage_gradient) == 240,
		"total damage gradient steps 0 / 60 / 120 / 240")
	check(RunSettlement.digit_count(0) == 1 and RunSettlement.digit_count(9999) == 4 and RunSettlement.digit_count(10000) == 5, "decimals drive every gradient")
	for index in BattleDifficulty.IDS.size():
		var id := BattleDifficulty.IDS[index]
		var tier := RunSettlement.difficulty_tier(config, id)
		check(tier == index + 1 and is_equal_approx(RunSettlement.difficulty_factor(config, tier), [1.0, 1.5, 2.0][index]), "difficulty pays 1.0 / 1.5 / 2.0: " + id)
	var last_time := -1.0
	for time in config.presentation.stage_times:
		check(float(time) > last_time, "ordered animation stages")
		last_time = float(time)
	for reaction in config.reactions:
		var voice_path := str(config.reactions[reaction].get("voice_path", "")).strip_edges()
		check(voice_path.is_empty() or ResourceLoader.exists(voice_path, "AudioStream"), "optional voice configured " + reaction)
	var s := RunStatistics.new()
	check(s.record_kill(10, "enemy_mutated_grub") and not s.record_kill(10, "enemy_mutated_grub"), "duplicate death counted once")
	s.record_kill(11, "enemy_elite_rusher")
	s.record_combat_gold(500)
	s.record_combat_gold(-300)
	s.record_damage(120)
	s.record_damage(-40)
	s.record_survival(1.5)
	s.record_survival(-1.0)
	s.complete_wave(1)
	s.complete_wave(1)
	s.complete_wave(2)
	s.record_interest({"event_id": "a", "success": true, "gain": 50})
	s.record_interest({"event_id": "a", "success": true, "gain": 50})
	s.record_interest({"event_id": "b", "success": true, "gain": 25})
	s.record_interest({"event_id": "c", "success": false, "gain": 100})
	check(s.kills == 2 and s.monsters.size() == 2 and s.combat_gold == 500 and s.interest == 75 and s.completed_waves == 2, "independent cumulative counters and event deduplication")
	check(s.damage_dealt == 120 and s.max_hit == 120 and is_equal_approx(s.survived_seconds, 1.5), "damage, largest hit and survival counters ignore negative samples")
	s.record_damage(750)
	check(s.damage_dealt == 870 and s.max_hit == 750, "largest hit tracks the biggest single sample, not the sum")
	check(s.snapshot().damage == 870 and s.snapshot().max_hit == 750 and is_equal_approx(float(s.snapshot().seconds), 1.5), "snapshot exposes damage, largest hit and survival for settlement")
	s.decide_advice("trade", "unseen", true)
	check(not s.snapshot().has_advice, "unshown advice never contributes a decision")
	s.show_advice("trade", "1")
	s.show_advice("trade", "1")
	s.decide_advice("trade", "1", true)
	s.decide_advice("trade", "1", false)
	s.show_advice("challenge", "1")
	s.decide_advice("challenge", "1", false)
	check(s.snapshot().accepted == 1 and s.snapshot().refused == 1 and not s.snapshot().followed, "trade and challenge namespaced, ties use last decision")
	s.show_advice("trade", "2")
	s.decide_advice("trade", "2", true)
	check(s.snapshot().followed, "majority accepted selects followed reaction")
	var frozen := s.freeze()
	s.record_kill(12, "enemy_mutated_grub")
	s.record_combat_gold(999)
	s.record_damage(999)
	s.record_survival(9.0)
	s.complete_wave(3)
	s.record_interest({"event_id": "late", "success": true, "gain": 500})
	check(s.snapshot() == frozen, "frozen result rejects late combat and finance events")
	var before_id := s.run_id
	s.reset()
	check(s.run_id != before_id and s.kills == 0 and s.interest == 0 and s.damage_dealt == 0 and s.max_hit == 0 and is_zero_approx(s.survived_seconds) and not s.frozen and not s.snapshot().has_advice, "new run resets all statistics and identity")
	# Fixture: 8 waves, 1,234,567 total damage, a 12,345 largest hit and 123,456
	# gold plus interest (100,000 picked up + 23,456 bank interest).
	var example := {"waves": 8, "kills": 1800, "damage": 1234567, "max_hit": 12345, "seconds": 600,
		"gold": 100000, "interest": 23456, "has_advice": true, "followed": true}
	var report := RunSettlement.build(example, false)
	check(report.values == [8, 123456, 12345, 1234567], "each line reports the counter it settled")
	check(report.gradients == [0, 480, 144, 240] and report.contributions == [24, 480, 144, 240], "waves pay difficulty x three per wave, the other lines pay factor x gradient")
	check(report.base_talent_points == 888 and report.talent_points == 533 and report.reaction == "death_followed", "a defeat pays sixty percent of the eight-wave subtotal")
	var expected_base: Array[int] = [888, 1344, 1800]
	var expected_defeat: Array[int] = [533, 806, 1080]
	for index in BattleDifficulty.IDS.size():
		var id := BattleDifficulty.IDS[index]
		for victory in [false, true]:
			var scaled := RunSettlement.build(example, victory, id)
			check(scaled.difficulty_id == id and scaled.difficulty_tier == index + 1 and is_equal_approx(scaled.difficulty_factor, [1.0, 1.5, 2.0][index]), "receipt freezes the selected difficulty: " + id)
			check(scaled.base_talent_points == expected_base[index], "difficulty scales every money line and the wave step: " + id)
			check(scaled.talent_points == (expected_base[index] if victory else expected_defeat[index]), "the outcome multiplier is applied once to the subtotal: " + id)
			if victory:
				check(is_equal_approx(scaled.reward_multiplier, 1.0) and scaled.outcome == "victory", "victory keeps the whole subtotal: " + id)
			else:
				check(is_equal_approx(scaled.reward_multiplier, 0.6) and scaled.outcome == "defeat", "defeat keeps sixty percent: " + id)
		check(RunSettlement.build({}, false, id).talent_points == 0, "empty run remains zero on difficulty " + id)
	check(RunSettlement.build(example, false, "unknown").talent_points == 533 and RunSettlement.build(example, false, "nightmare").talent_points == 1080, "settlement normalizes missing and legacy difficulties")
	# Gold means picked-up combat gold plus bank interest; neither can be written
	# into the counter through a shop gift or a loan because those never record.
	check(RunSettlement.build({"interest": 10000}, true).talent_points == 240 and RunSettlement.build({"gold": 10000}, true).talent_points == 240, "bank interest and picked-up gold reach the same tier")
	check(RunSettlement.build({"gold": 99, "interest": 0}, true).talent_points == 0 and RunSettlement.build({"gold": 100, "interest": 0}, true).talent_points == 60, "a two-digit wallet pays nothing while three digits open the line")
	var huge := {"waves": 12, "gold": 2147483647, "max_hit": 2147483647, "damage": 2147483647}
	check(RunSettlement.build(huge, true, "3").talent_points > RunSettlement.build(huge, true, "1").talent_points, "gradients keep growing with the digit count")
	# A realistic twelve-wave clear, line by line, on all three difficulties.
	var actual_clear := {"waves": 12, "kills": 5511, "damage": 300000, "max_hit": 8000, "seconds": 900}
	for index in BattleDifficulty.IDS.size():
		var receipt := RunSettlement.build(actual_clear, true, BattleDifficulty.IDS[index])
		check(receipt.contributions == [[36, 0, 144, 120], [72, 0, 216, 180], [108, 0, 288, 240]][index] and receipt.talent_points == [300, 468, 636][index], "reference clear pays 300 / 468 / 636: " + BattleDifficulty.IDS[index])
	# The talent tree is still measured from the real records so a settlement
	# increase is always comparable with what it buys.
	var tree_total := 0
	for record: Dictionary in CampProgression.get_building_records():
		for option: Dictionary in record.get("upgrade_options", []):
			var cost := int(option.get("cost", 0))
			var max_level := maxi(1, int(option.get("max_level", 1)))
			for level in range(1, max_level + 1):
				tree_total += cost * level
	check(tree_total == 10290, "talent tree total measured from the real records matches the repricing")
	for id in BattleDifficulty.IDS:
		var defeat := RunSettlement.build(example, false, id)
		var retreat := RunSettlement.build(example, false, id, true)
		check(retreat.talent_points == defeat.talent_points and retreat.outcome == "retreat" and retreat.reaction.is_empty(), "retreat pays the same sixty percent without a compensation: " + id)
	check(not RunSettlement.build(example, false).has("compensation"), "the receipt no longer carries a compensation field")
	check(RunSettlement.build({}, false).talent_points == 0 and RunSettlement.build({}, false).reaction == "death_no_advice", "first-wave death gets its own dialogue without accusing an unseen refusal")
	var balance := CampProgression.get_talent_points()
	check(CampProgression.apply_run_settlement(497, "test-receipt"), "receipt stored successfully")
	check(CampProgression.apply_run_settlement(497, "test-receipt") and CampProgression.get_talent_points() == balance + 497, "duplicate persisted receipt never pays twice")
	check(not CampProgression.apply_run_settlement(999, "test-receipt"), "conflicting amount for claimed run rejected")
	var round_trip: Dictionary = JSON.parse_string(JSON.stringify(CampProgression.get_state()))
	var migrated: Dictionary = CampProgression._merge_state(CampProgression._build_default_state(), round_trip)
	check(migrated.run_settlements["test-receipt"] == 497 and int(migrated.currencies.talent_points) == balance + 497 and not migrated.currencies.has("camp_currency"), "settlement IDs and Talent Points survive save serialization and migration")
	# Legacy camp coins convert once into the new field at one percent, capped.
	var legacy := CampProgression._sanitize_state({"currencies": {"camp_currency": 250000}})
	check(int(legacy.currencies.talent_points) == 1000 and not legacy.currencies.has("camp_currency"), "legacy camp coins convert at one percent, capped at one thousand")
	var small_legacy := CampProgression._sanitize_state({"currencies": {"camp_currency": 1234}})
	check(int(small_legacy.currencies.talent_points) == 12 and not small_legacy.currencies.has("camp_currency"), "legacy camp coins convert once at one percent")
	check(CampProgression._sanitize_state(small_legacy) == small_legacy, "reloading a converted save never pays the retired balance again")
	var old_cloud := {"schema_version": 1, "profile_id": CampProgression.PROFILE_ID, "currencies": {"camp_currency": 500},
		"building_levels": {}, "upgrade_levels": {}, "run_settlements": {}}
	var new_cloud := old_cloud.duplicate(true)
	new_cloud["schema_version"] = CampProgression.SCHEMA_VERSION
	new_cloud["currencies"] = {"talent_points": 5}
	check(CampProgression.valid_cloud_progress(old_cloud) and CampProgression.valid_cloud_progress(new_cloud), "cloud archives from either schema still validate")
	new_cloud["schema_version"] = CampProgression.SCHEMA_VERSION + 1
	check(not CampProgression.valid_cloud_progress(new_cloud), "a future schema is still rejected")
	var failed := FailingSave.new()
	failed.state = failed._build_default_state()
	check(not failed.apply_run_settlement(100, "failed") and failed.get_talent_points() == 0 and not failed.state.get("run_settlements", {}).has("failed"), "failed persistence rolls back Talent Points and receipt")
	failed.free()


func click_at(point: Vector2) -> void:
	var event := InputEventMouseButton.new()
	event.position = point
	event.global_position = point
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = true
	Input.parse_input_event(event)
	event = event.duplicate()
	event.pressed = false
	Input.parse_input_event(event)
	await frames()


func _live() -> void:
	game = load("res://scenes/core/game_root.tscn").instantiate() as GameRoot
	get_tree().root.add_child(game)
	get_tree().current_scene = game
	await frames(12)
	get_tree().root.size = Vector2i(1152, 768)
	get_tree().root.content_scale_size = Vector2i(1152, 768)
	await frames()
	flow = game.get_main_flow_coordinator()
	flow.enter_battle_selection("character_void_hunter", ["weapon_void_blade"], [], "2")
	await frames()
	check(flow.confirm_character_selection(), "real first wave started")
	await frames()
	manager = flow._bound_wave_manager
	manager.set_process(false)
	manager.player.set_physics_process(false)
	manager.add_exp_and_gold(0, 500)
	var combat_gold := manager.collected_gold_this_wave
	var enemy := manager.spawn_enemy("enemy_mutated_grub", Vector2(5000, 5000))
	manager._on_enemy_died(enemy, "drop_basic_enemy", enemy.position)
	manager._on_enemy_died(enemy, "drop_basic_enemy", enemy.position)
	check(manager.run_statistics.kills == 1, "real enemy callback deduplicates drops and kills")
	manager.collect_all_exp_orbs()
	combat_gold = manager.collected_gold_this_wave
	manager.finance_system.deposit(200)
	var first := manager.finance_system.settle_interest("test")
	var second := manager.finance_system.settle_interest("test")
	var earned := int(first.gain) + int(second.gain)
	manager._on_interest_settled(first)
	manager.apply_gold_delta(100, "goblin_trade")
	manager.apply_gold_delta(100, "sale")
	check(earned > 0 and first.event_id != second.event_id and manager.run_statistics.interest == earned, "same-wave interest payments have unique event IDs, replay ignored")
	check(manager.run_statistics.combat_gold == combat_gold, "interest, gifts, sales and deposits excluded from combat gold")
	var pact := manager.goblin_trades.definition("interest_pact")
	pact.minimum_sanity = 0
	manager.goblin_trades.config.trades = [pact]
	flow.finish_current_wave()
	await frames(18)
	check(manager.run_statistics.completed_waves == 1 and flow.current_state == flow.STATE_FINANCE_POPUP, "completed wave counted after absorption and interest")
	var token := str(manager.goblin_trades.offer.get("token", ""))
	check(not token.is_empty() and flow.accept_goblin_trade(token).success, "visible bank advice accepted")
	check(manager.run_statistics.snapshot().accepted == 1 and not flow.accept_goblin_trade(token).success, "one valid decision for bank advice")
	# This accelerated fixture has no observation interval; explicitly make a challenge eligible.
	manager.wave_challenges.pressure.struggling = true
	flow.close_finance_popup()
	await frames()
	check(flow.current_state == flow.STATE_WAVE_CHALLENGE, "challenge is shown before next wave")
	token = str(manager.wave_challenges.offer.token)
	flow.return_from_wave_challenge()
	flow.close_finance_popup()
	check(manager.wave_challenges.offer.token == token and manager.run_statistics.snapshot().refused == 0, "return and reopen preserve pending advice")
	flow.decide_wave_challenge(token, false)
	check(manager.run_statistics.snapshot().refused == 1 and not manager.run_statistics.snapshot().followed, "normal start counts one challenge refusal")
	manager.add_exp_and_gold(0, 30)
	var late_enemy := manager.spawn_enemy("enemy_elite_rusher", Vector2(6000, 6000))
	var interest_before_death := manager.run_statistics.interest
	var gold_before_death := manager.run_statistics.combat_gold
	var balance := CampProgression.get_talent_points()
	manager.player.take_damage(999999, "settlement_test")
	manager._on_enemy_died(late_enemy, "drop_basic_enemy", late_enemy.position)
	manager._on_exp_orb_collected(null, 0, 500)
	await frames(10)
	var report := flow.current_battle_summary.duplicate(true)
	check(flow.current_state == flow.STATE_BATTLE_RESULT and report.paid and manager.run_statistics.frozen, "death freezes and persists receipt before presentation")
	check(report.kills == 2 and report.waves == 1 and report.interest == interest_before_death and report.combat_gold == gold_before_death and report.gold == gold_before_death + report.interest, "same-frame kills included, incomplete wave and uncollected gold excluded")
	check(report.reaction == "death_refused" and CampProgression.get_talent_points() == balance + int(report.talent_points), "live taunt and Talent Point payout")
	check(report.difficulty_id == "2" and is_equal_approx(report.difficulty_factor, 1.5) and report.talent_points == roundi(int(report.base_talent_points) * 0.6), "live death receipt includes difficulty and the defeat share")
	flow.present_battle_result(true, {"gold": 999999})
	check(flow.current_battle_summary == report and CampProgression.get_talent_points() == balance + int(report.talent_points), "duplicate outcome cannot change frozen result or award again")
	var ui := game.find_child("BattleResultPanel", true, false) as RunSettlementPanel
	check(ui != null and ui.visible and not ui.back_button.disabled, "new result UI and return action immediately available")
	var current_portraits := ["res://assets/ui/settlement/monsters/enemy_mutated_grub.png", "res://assets/ui/settlement/monsters/enemy_elite_rusher.png"]
	check(ui._monster_nodes.size() == 2, "both defeated enemy types have portraits")
	for monster in ui._monster_nodes:
		check(monster.icon.texture.resource_path in current_portraits, "settlement uses its independent source-derived thumbnail")
	check((ui.get_parent() as CanvasLayer).layer > 31, "result covers combat header and journal overlay")
	ui.sound_enabled = false
	ui.set_process(false)
	ui.sound_enabled = true
	ui.seek(0)
	for i in 5:
		ui._process(0.56 if i == 0 else (0.8 if i < 4 else 0.9))
		check(ui._last_stage == i and ui._cue.stream.resource_path.ends_with("stage_%d.wav" % (i + 1)), "stage sound and counter advance " + str(i + 1))
	ui._process(0.8)
	var voice_ok := not ui._voice.playing and ui._voice.stream == null if ui._voice_path.is_empty() else ui._voice.stream != null and ui._voice.stream.resource_path == ui._voice_path
	check(ui._voice_started and voice_ok and ui._speech.visible, "optional goblin audio respects configuration while dialogue stays visible")
	ui.sound_enabled = false
	ui.skip()
	check(ui._total_title.tr(ui._total_title.text) == "本次获得天赋点", "settlement names the permanent reward Talent Points")
	var tips := ui._row_tooltips(RunSettlement.configuration())
	check(tips[0].contains("3 点") and tips[1].contains("3 位数") and tips[1].contains("×2") and tips[1].contains("60 点")
		and tips[2].contains("50 点给 0 点") and tips[2].contains("+12") and tips[3].contains("5 位数") and tips[3].contains("60 点"),
		"row tooltips read the live per-wave points, the ladder start and the fading increment")
	check(not ui._cue.playing and not ui._voice.playing and ui._total_value.text == "+ " + ui._number(int(report.talent_points)), "skip finishes every number and cancels queued audio")
	check(ui._subtitle.text.contains("难度 2") and ui._heading.text == "结算 ×60%" and ui._conversion.text == ui._number(int(report.talent_points)), "result shows the selected tier, the defeat multiplier and the paid number")
	ui.present(report)
	check(ui._skipped and ui._elapsed == 20, "same receipt presentation does not restart animation")
	await _capture_variants(ui)
	ui.present(report)
	ui.back_button.grab_focus()
	var space := InputEventKey.new()
	space.keycode = KEY_SPACE
	space.pressed = true
	Input.parse_input_event(space)
	space = space.duplicate()
	space.pressed = false
	Input.parse_input_event(space)
	await frames()
	check(ui._skipped and flow.current_state == flow.STATE_BATTLE_RESULT, "space skips with return focused without leaving result")
	ui.report.clear()
	ui.present(report)
	await click_at(ui._title.get_global_rect().get_center())
	check(ui._skipped, "blank-area pointer input skips presentation")
	await click_at(ui.back_button.get_global_rect().get_center())
	check(flow.current_state == flow.STATE_START_PAGE and not ui.visible and not ui._voice.playing, "return closes result and stops its sounds")
	flow.enter_battle_selection("character_void_hunter", ["weapon_void_blade"], [], "3")
	await frames()
	flow.confirm_character_selection()
	await frames()
	manager = flow._bound_wave_manager
	manager.set_process(false)
	manager.player.set_physics_process(false)
	check(manager.run_statistics.kills == 0 and manager.run_statistics.interest == 0 and manager.run_statistics.run_id != report.run_id, "next run starts with fresh statistics")
	# Jump the test fixture to the final combat to exercise its real settlement ordering.
	manager.current_wave_index = DataRegistry.get_table("waves").size() - 1
	flow.current_wave_index = manager.current_wave_index
	manager.finance_system.current_wave_number = manager.current_wave_index + 1
	manager.finance_system.deposit(1000, true, "test")
	manager.add_exp_and_gold(0, 100)
	manager.wave_challenges.active = manager.wave_challenges.definition("all_in")
	manager.wave_challenges.active.wave = manager.current_wave_index + 1
	var victory_balance := CampProgression.get_talent_points()
	flow.finish_current_wave()
	await frames(16)
	check(flow.current_victory and flow.current_battle_summary.interest > 0 and manager.current_gold == 0 and manager.finance_system.principal > 1100, "final-wave interest and all-in transfer finish before victory receipt")
	check(flow.current_battle_summary.combat_gold == 100 and flow.current_battle_summary.waves == 1, "fixture counts actual completed waves and earnings despite empty victory wallet")
	var victory_report := flow.current_battle_summary
	check(victory_report.difficulty_id == "3" and victory_report.talent_points == int(victory_report.base_talent_points) and CampProgression.get_talent_points() == victory_balance + int(victory_report.talent_points), "next run pays the tier three subtotal in full on victory")
	completed = true


func _capture_variants(ui: RunSettlementPanel) -> void:
	var first_wave := RunSettlement.build({"run_id": "first-wave-no-advice", "end_wave": 1}, false)
	first_wave.paid = true
	ui.present(first_wave)
	var voice_time := float(RunSettlement.configuration().presentation.voice_time)
	ui.seek(voice_time + 1.0)
	check(ui._speech.visible and not ui._speech_label.text.is_empty() and ui._speech_label.visible_characters > 0, "first-wave death displays goblin dialogue")
	L10n.set_locale("en", false)
	check(ui._speech_label.text == L10n.text("ui.settlement.death_no_advice"), "first-wave dialogue updates with language")
	L10n.set_locale("zh_CN", false)
	ui.seek(0.3)
	check((ui._portrait.texture as AtlasTexture).region.position.x == 0, "goblin keeps first frame for 0.4 seconds")
	ui.seek(0.5)
	check((ui._portrait.texture as AtlasTexture).region.position.x == ui.GOBLIN.get_width() / 4.0, "goblin advances at half the previous animation frequency")
	ui.skip()
	check(ui._speech.visible and ui._speech_label.visible_characters == -1, "skip retains complete first-wave dialogue")
	var empty_label := ui._monster_list.get_child(0) as Label
	check(empty_label.size.x > 0 and empty_label.size.y > 0 and ui._monster_scroll.get_global_rect().encloses(empty_label.get_global_rect()), "no-kills placeholder has visible bounds inside the grid")
	await _capture(ui, "death_no_advice")
	var sample := {"kills": 1800, "gold": 2500, "waves": 8, "interest": 1600, "has_advice": true, "monsters": {"enemy_mutated_grub": 1782, "enemy_elite_rusher": 18}}
	sample.monsters = {"enemy_mutated_grub": 1400, "enemy_echo_bat": 370, "enemy_elite_rusher": 18, "enemy_underworld_wolf": 12}
	for victory in [false, true]:
		for followed in [true, false]:
			sample.run_id = str(victory) + str(followed)
			sample.followed = followed
			var receipt := RunSettlement.build(sample, victory)
			receipt.paid = true
			ui.present(receipt)
			ui.skip()
			check(ui._speech_label.text == str(RunSettlement.configuration().reactions[receipt.reaction].speech), "exact goblin text " + receipt.reaction)
			await _capture(ui, receipt.reaction)
	for id in BattleDifficulty.IDS:
		var receipt := RunSettlement.build(sample, false, id)
		receipt.run_id = "difficulty_preview_" + id
		receipt.paid = true
		ui.present(receipt)
		ui.skip()
		check(ui._heading.text == "结算 ×%d%%" % roundi(float(receipt.reward_multiplier) * 100.0) and ui._total_value.text == "+ " + ui._number(int(receipt.talent_points)), "each difficulty preview shows its final receipt: " + id)
		await _capture(ui, "difficulty_" + id)
	var first_icon: TextureRect = ui._monster_nodes[0].icon
	var formal_thumbnail := first_icon.texture
	first_icon.texture = UiIconSheet.atlas("icon.max_hit")
	ui._arrange()
	check(first_icon.size == Vector2(36, 36), "missing-enemy fallback also uses its native 36px size")
	first_icon.texture = formal_thumbnail
	ui._arrange()
	check(first_icon.size == Vector2(48, 48), "formal enemy thumbnail restores its native 48px size")
	for bounds in [Vector2i(2560, 1440), Vector2i(1920, 1080), Vector2i(1280, 720), Vector2i(1152, 648), Vector2i(1024, 576), Vector2i(900, 600), Vector2i(640, 360), Vector2i(360, 640)]:
		get_tree().root.size = bounds
		get_tree().root.content_scale_size = bounds
		await frames()
		check(ui.get_global_rect().encloses(ui.back_button.get_global_rect()) and ui._portrait.visible and ui._scroll.get_global_rect().end.y <= ui.back_button.get_global_rect().position.y, "compact/portrait keeps goblin and navigation, scroll excludes footer " + str(bounds))
		if bounds.x >= 1120 and bounds.y >= 860:
			check(not ui._scroll.get_v_scroll_bar().visible and not ui._scroll.get_h_scroll_bar().visible, "design canvas fits without scrolling " + str(bounds))
		check(ui._portrait.size == Vector2(372, 372) and ui._portrait.texture.get_size() == Vector2(372, 372), "goblin source and display stay native in every layout " + str(bounds))
		check(ui._total_icon.size == Vector2(72, 72) and ui._total_icon.texture.get_size() == Vector2(36, 36), "talent-point icon stays native 72px in every layout " + str(bounds))
		for locale in ["en", "zh_CN"]:
			L10n.set_locale(locale, false)
			await frames()
			for monster in ui._monster_nodes:
				check(ui._monster_scroll.get_global_rect().encloses(monster.tile.get_global_rect()), "all enemy cards fit together " + locale + str(bounds))
				check(monster.icon.texture.resource_path == str(RunSettlement.configuration().monster_portraits[monster.id]), "enemy uses its own formal portrait " + str(monster.id))
				check(monster.icon.size == Vector2(48, 48) and monster.icon.texture.get_size() == Vector2(48, 48), "enemy thumbnail stays native " + str(monster.id))
				var name_width: float = monster.label.get_theme_font("font").get_string_size(monster.label.text, HORIZONTAL_ALIGNMENT_LEFT, -1, monster.label.get_theme_font_size("font_size")).x
				check(name_width <= monster.label.size.x, "complete enemy name fits " + locale + str(monster.id) + str(bounds))
		check(ui._content.get_global_rect().encloses(ui._total.get_global_rect()) and ui._content.get_global_rect().encloses(ui._portrait.get_global_rect()), "total and full portrait are contained in reachable scroll content " + str(bounds))
		for row in ui._rows:
			check(ui._content.get_global_rect().encloses(row.panel.get_global_rect()) and row.icon.size == Vector2(36, 36), "settlement row fits and its icon stays native " + str(bounds))
		ui._scroll.scroll_vertical = 10000
		ui._scroll.scroll_horizontal = 10000
		await frames()
		check(ui._content.get_global_rect().end.y <= ui._scroll.get_global_rect().end.y + 1 and ui._content.get_global_rect().end.x <= ui._scroll.get_global_rect().end.x + 1, "scroll can reach the bottom and right of all native art " + str(bounds))
		ui._scroll.scroll_vertical = 0
		ui._scroll.scroll_horizontal = 0
		await _capture(ui, "layout_%dx%d" % [bounds.x, bounds.y])
	get_tree().root.size = Vector2i(1152, 768)
	get_tree().root.content_scale_size = Vector2i(1152, 768)
	await frames()


func _capture(_ui: RunSettlementPanel, name: String) -> void:
	if capture_dir.is_empty() or DisplayServer.get_name() == "headless": return
	DirAccess.make_dir_recursive_absolute(capture_dir)
	await frames()
	await RenderingServer.frame_post_draw
	check(get_tree().root.get_texture().get_image().save_png(capture_dir.path_join(name + ".png")) == OK, "captured " + name)
