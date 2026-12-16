extends GameRoot

const PROGRAM_BATTLE := preload("res://scenes/battle/program_battle_root.tscn")
const PLAYTEST_ENEMY_LIMIT := 36
const PLAYTEST_PLAYER_STATS := {
	"max_hp": 180,
	"armor": 200,
	"hp_regen": 2,
	"move_speed": 195,
	"attack_speed": 50,
}


func _ready() -> void:
	CampProgression.begin_transient_session()
	super._ready()
	var director := get_node("SceneDirector") as GameSceneDirector
	director.battle_scene = PROGRAM_BATTLE
	var args := OS.get_cmdline_user_args()
	var random := RandomNumberGenerator.new()
	random.randomize()
	if not args.has("--verify-program-battle") and not args.has("--verify-program-stress") and not args.has("--profile-program-crowd"):
		director.program_bow_attributes = ProgramBow.roll(random)
	for argument in args:
		if argument.begins_with("--bow-seed="):
			var seed_text := argument.trim_prefix("--bow-seed=")
			if not seed_text.is_valid_int():
				push_error("Expected an integer for --bow-seed.")
				get_tree().quit(1)
				return
			random.seed = seed_text.to_int()
			director.program_bow_attributes = ProgramBow.roll(random)
	_start_battle.call_deferred()


func _start_battle() -> void:
	var flow := get_main_flow_coordinator()
	flow.enter_battle_selection("character_void_hunter", [ProgramBow.ID])
	var args := OS.get_cmdline_user_args()
	var verify := args.has("--verify-program-battle")
	var stress := args.has("--verify-program-stress") or args.has("--profile-program-crowd")
	if not flow.confirm_character_selection(true):
		push_error("The program battle could not initialize.")
		get_tree().quit(1)
		return
	var battle := (get_node("SceneDirector") as GameSceneDirector).battle_root as BattleRoot
	if stress:
		_configure_stress_battle(battle)
	elif not verify:
		_configure_playtest(battle)
	if not flow.request_next_wave():
		push_error("The program battle could not start.")
		get_tree().quit(1)
		return
	if verify:
		await preload("res://scripts/tests/program_battle_checks.gd").new().run(self)
	elif args.has("--verify-program-stress"):
		await preload("res://scripts/tests/program_battle_checks.gd").new().run_stress(self)
	elif args.has("--profile-program-crowd"):
		await preload("res://scripts/tests/program_battle_checks.gd").new().profile_crowd(self)
	elif args.has("--verify-program-playtest"):
		await preload("res://scripts/tests/program_battle_checks.gd").new().run_playtest(self)


func _configure_playtest(battle: BattleRoot) -> void:
	battle.wave_manager.stress_enemy_limit = PLAYTEST_ENEMY_LIMIT
	battle.wave_manager.stress_normal_hp_multiplier = 1.75
	var player := battle.player
	for stat in PLAYTEST_PLAYER_STATS:
		player.modifier_stack.set_base_stat(stat, PLAYTEST_PLAYER_STATS[stat])
	player.restore_full_health()
	player.stats_changed.emit()


func _configure_stress_battle(battle: BattleRoot) -> void:
	battle.wave_manager.stress_enemy_limit = 100
	var player := battle.player
	player.modifier_stack.set_base_stat("max_hp", 1000)
	player.modifier_stack.set_base_stat("projectile_count", 3)
	player.modifier_stack.set_base_stat("ranged_damage", 10)
	player.restore_full_health()
	player.stats_changed.emit()
	var bow := battle.loadout.get_weapon_instance(ProgramBow.ID) as ProgramBow
	bow.weapon_data["attachment_slots"] = 6
	battle.loadout.loadout_changed.emit()
