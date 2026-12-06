extends Node
## Measurement probe: maxed talents, difficulty 3, twelve waves of real combat.
##
## The player is kept invincible and the weapons auto-attack, so the run reaches
## wave twelve; every number printed is a real run_statistics value, not a
## synthetic one. Run headless:
##   --scene res://scenes/tests/talent_max_damage_probe.tscn
## Optional user args: --time-scale=6 --max-seconds=400

const MAX_UPGRADE_SPEND := 5_000_000
const DAMAGE_RELICS: Array[String] = [
	"relic_hostile_takeover", "relic_golden_rangefinder", "relic_steel_vault",
	"relic_broken_crystal", "relic_quant_trading",
]

var game: GameRoot
var flow: MainFlowCoordinator
var manager: WaveManager
var time_scale := 6.0
var max_seconds := 420.0
var boost_damage := 0.0
var pickup_radius := 0.0
var wave_seconds := 18.0
var fund_principal := true
var relic_stacks := 0
var log_lines: Array[String] = []


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--time-scale="): time_scale = float(arg.trim_prefix("--time-scale="))
		elif arg.begins_with("--max-seconds="): max_seconds = float(arg.trim_prefix("--max-seconds="))
		elif arg.begins_with("--boost="): boost_damage = float(arg.trim_prefix("--boost="))
		elif arg.begins_with("--pickup="): pickup_radius = float(arg.trim_prefix("--pickup="))
		elif arg.begins_with("--wave-seconds="): wave_seconds = float(arg.trim_prefix("--wave-seconds="))
		elif arg == "--no-principal": fund_principal = false
		elif arg.begins_with("--relic-stacks="): relic_stacks = int(arg.trim_prefix("--relic-stacks="))
	_run.call_deferred()


func frames(count := 6) -> void:
	for _i in count: await get_tree().process_frame


func note(text: String) -> void:
	log_lines.append(text)
	print(text)


func _run() -> void:
	L10n.set_locale("zh_CN", false)
	CampProgression.begin_transient_session()
	_max_talents()
	CombatSettings.complete_combat_guide()
	game = load("res://scenes/core/game_root.tscn").instantiate() as GameRoot
	get_tree().root.add_child(game)
	get_tree().current_scene = game
	await frames(14)
	flow = game.get_main_flow_coordinator()
	var modifiers: Array = CampProgression.get_outgame_modifiers()
	note("outgame modifiers=%d" % modifiers.size())
	flow.enter_battle_selection("character_void_hunter", ["weapon_mutant_tentacle"], modifiers, "3")
	await frames(4)
	note("character selection confirmed: %s" % str(flow.confirm_character_selection()))
	await frames(10)
	manager = flow._bound_wave_manager
	var player := flow.get_bound_player()
	note("battle started difficulty=%s state=%s waves=%d hp=%d" % [
		flow.current_difficulty_id, flow.current_state, manager.current_wave_index + 1,
		int(player.get_stat("max_hp"))])
	player.set("_invincibility_timer", 1.0e9)
	_add_damage_relics(player)
	if fund_principal: _fund_principal()
	if relic_stacks > 0: _stack_melee_relics(player)
	_max_weapons()
	await frames(6)
	note("weapons: " + str(_weapon_summary()))
	note("damage stats after relics: damage_percent=%.1f crit_chance=%.1f crit_damage=%.1f melee=%.1f" % [
		player.get_stat("damage_percent"), player.get_stat("crit_chance"),
		player.get_stat("crit_damage"), player.get_stat("melee_damage")])
	if boost_damage > 0.0:
		player.modifier_stack.set_base_stat("damage_percent", boost_damage)
		note("PROBE BOOST: damage_percent base forced to %.0f (max_hit is inflated)" % boost_damage)
	if pickup_radius > 0.0:
		player.modifier_stack.set_base_stat("pickup_radius", pickup_radius)
		note("PROBE PICKUP: pickup_radius forced to %.0f" % pickup_radius)

	Engine.time_scale = maxf(1.0, time_scale)
	var started := Time.get_ticks_msec()
	var guard := started + int(max_seconds * 1000.0)
	var last_wave := -1
	var wave_started := Time.get_ticks_msec()
	while Time.get_ticks_msec() < guard and flow.current_state != flow.STATE_BATTLE_RESULT:
		var state: String = flow.current_state
		if state == flow.STATE_FINANCE_POPUP:
			var bank := game.find_child("FinancePopup", true, false) as FinancePopup
			if bank != null: bank.interest_arrival.skip()
			flow.close_finance_popup()
			await frames(4)
			continue
		if state == flow.STATE_WAVE_CHALLENGE:
			flow.decide_wave_challenge(str(manager.wave_challenges.offer.token), false)
			await frames(4)
			continue
		if state == flow.STATE_SHARED_REWARD_SHOP_POPUP:
			flow.close_shared_reward_shop_popup()
			await frames(4)
			continue
		if state == flow.STATE_INTEREST_SETTLEMENT:
			flow.close_interest_settlement()
			await frames(4)
			continue
		if state == flow.STATE_BUNKER_SETTLEMENT:
			flow.close_bunker_settlement()
			await frames(4)
			continue
		if state == flow.STATE_SHOP_POPUP:
			flow.close_shop_popup()
			await frames(4)
			continue
		if state == flow.STATE_ESC_OVERLAY:
			flow.close_esc_overlay()
			await frames(4)
			continue
		player.set("_invincibility_timer", 1.0e9)
		if manager.current_wave_index != last_wave:
			last_wave = manager.current_wave_index
			wave_started = Time.get_ticks_msec()
			var stats := manager.run_statistics
			note("wave %2d start  t=%5.1fs  kills=%4d  damage=%9d  max_hit=%6d" % [
				last_wave + 1, (Time.get_ticks_msec() - started) / 1000.0, stats.kills,
				stats.damage_dealt, stats.max_hit])
		elif state == flow.STATE_WAVE_COMBAT and (Time.get_ticks_msec() - wave_started) / 1000.0 >= wave_seconds:
			# A stationary probe cannot clear a wave by itself, so the wave is
			# closed after a fixed combat window and the run continues.
			manager.clear_enemies()
			flow.finish_current_wave()
			await frames(6)
			continue
		await frames(12)
	Engine.time_scale = 1.0

	var stats := manager.run_statistics
	var snapshot := stats.snapshot()
	note("--- final run_statistics ---")
	note("waves=%d kills=%d damage=%d max_hit=%d combat_gold=%d interest=%d seconds=%.1f" % [
		int(snapshot.get("waves", 0)), int(snapshot.get("kills", 0)), int(snapshot.get("damage", 0)),
		int(snapshot.get("max_hit", 0)), int(snapshot.get("combat_gold", 0)),
		int(snapshot.get("interest", 0)), float(snapshot.get("seconds", 0.0))])
	var report := RunSettlement.build(snapshot, flow.current_state == flow.STATE_BATTLE_RESULT and flow.current_victory, "3")
	note("settlement values=%s contributions=%s base=%d talent_points=%d" % [
		str(report.get("values", [])), str(report.get("contributions", [])),
		int(report.get("base_talent_points", 0)), int(report.get("talent_points", 0))])
	note("gradients=%s" % str(report.get("gradients", [])))

	var file := "res://artifacts/reviews/talent_max_damage_probe.txt"
	DirAccess.make_dir_recursive_absolute(file.get_base_dir())
	var handle := FileAccess.open(file, FileAccess.WRITE)
	if handle != null:
		handle.store_string("\n".join(log_lines) + "\n")
		handle.close()
	game.queue_free()
	await frames(4)
	get_tree().quit(0)


func _max_talents() -> void:
	CampProgression.add_talent_points(MAX_UPGRADE_SPEND)
	var buildings := DataRegistry.get_table("camp_buildings")
	var levels := 0
	var upgrades := 0
	for building in buildings:
		var id := str(building.get("id", ""))
		if not CampProgression.is_building_unlocked(id):
			CampProgression.purchase_building_unlock(id)
		for level in range(2, CampProgression.get_building_max_level(id) + 1):
			if CampProgression.set_building_level(id, level): levels += 1
		for option in building.get("upgrade_options", []):
			var option_id := str(option.get("id", ""))
			var maximum := int(option.get("max_level", 1))
			for _step in maximum:
				if not CampProgression.purchase_upgrade(option_id): break
				upgrades += 1
	note("talents maxed: building_levels=%d upgrades=%d talent_points_left=%d" % [
		levels, upgrades, CampProgression.get_talent_points()])


func _add_damage_relics(player: PlayerController) -> void:
	var applied: Array[String] = []
	for relic_id in DAMAGE_RELICS:
		if player.add_relic(relic_id): applied.append(relic_id)
	note("relics applied=%d %s" % [applied.size(), str(applied)])
	note("damage stats: damage_percent=%.1f crit_chance=%.1f crit_damage=%.1f melee=%.1f" % [
		player.get_stat("damage_percent"), player.get_stat("crit_chance"),
		player.get_stat("crit_damage"), player.get_stat("melee_damage")])


func _stack_melee_relics(player: PlayerController) -> void:
	# The shop charges 15-35 gold per relic and max_stack 0 means unlimited, so a
	# run that keeps buying flat melee relics keeps raising weapon damage.
	var added := 0
	for _index in relic_stacks:
		if player.add_relic("relic_executioner_bracer"): added += 1
		if player.add_relic("relic_worn_fighting_gloves"): added += 1
	note("PROBE STACKS: added %d melee relics, melee_damage=%.1f" % [added, player.get_stat("melee_damage")])


func _fund_principal() -> void:
	# hostile_takeover and the vault relics read the bank principal: 100 principal
	# per +1% damage (capped at 30%), so a funded run reaches their cap.
	var finance := manager.finance_system
	if finance == null:
		note("finance system missing")
		return
	var result: Dictionary = finance.deposit(60_000, true, "probe")
	note("principal deposit: %s" % str(result))


func _max_weapons() -> void:
	for weapon in _weapons():
		for _step in 8:
			if not weapon.upgrade(): break


func _weapons() -> Array:
	var battle_root := manager.get_parent()
	var loadout := battle_root.get_node_or_null("Loadout") if battle_root != null else null
	if loadout == null: return []
	return loadout.weapon_instances


func _weapon_summary() -> String:
	var parts: Array[String] = []
	for weapon in _weapons():
		parts.append("%s dmg=%.1f level=%d" % [
			str(weapon.weapon_id), weapon.get_base_attack_damage(), int(weapon.level)])
	return ", ".join(parts)
