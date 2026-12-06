extends Node
class_name WaveManager

signal wave_started(wave_id: String, duration_seconds: int)
signal wave_finished(wave_id: String)
signal exp_changed(current_exp: int, required_exp: int, level: int)
signal gold_changed(current_gold: int)
signal finance_changed(snapshot: Dictionary)
signal interest_settled(result: Dictionary)
signal shared_reward_shop_requested(level: int)
signal wave_end_absorb_started(wave_id: String)
signal relic_choice_requested(reward_id: String)
signal weapon_damage_changed

const DEFAULT_PLAYER_LEVEL: int = 1
const SPAWN_MIN_DISTANCE: float = 400.0
const SPAWN_MAX_DISTANCE: float = 500.0
const SPAWN_SEPARATION_DISTANCE: float = 32.0
const SPAWN_CLUSTER_HALF_ANGLE: float = PI / 22.5 # Eight degrees either side.
const SPAWN_POSITION_ATTEMPTS: int = 24
const MIN_SPAWN_INTERVAL_MS: float = 300.0
const SPAWN_COUNT_PRECISION: int = 10000
## Spawns that the population limit refused are owed, not lost. They are paid out
## as soon as the player frees a slot, at a capped rate so the refill never turns
## into one frame of hitching.
const PENDING_SPAWN_LIMIT: int = 600
const PENDING_SPAWN_DRAIN_PER_FRAME: int = 6
const DAY_SPAWNS_PER_FRAME := 6
const DAY_SPAWN_BUDGET_USEC := 2500
const DROP_REWARD_SYSTEM_SCRIPT: Script = preload("res://scripts/rewards/drop_reward_system.gd")
const BATTLE_FINANCE_SYSTEM_SCRIPT: Script = preload("res://scripts/rewards/battle_finance_system.gd")
const EXP_ORB_FIELD_SCRIPT: Script = preload("res://scripts/pickups/exp_orb_field.gd")

@export var auto_start: bool = false
@export var enemy_root_path: NodePath
@export var pickup_root_path: NodePath

var player: PlayerController = null
var current_wave_index: int = -1
var current_wave: Dictionary = {}
var wave_time_left: float = 0.0
var spawn_timers_ms: Array[float] = []
var _enemy_spawn_remainder_units: int = 0
## Enemy ids owed while the population limit was full, oldest first.
var _pending_spawns: Array[String] = []
## Scheduled daytime bodies have a reserved slot and keep their batch's bearing.
class DaySpawnBatch:
	var enemy_ids: Array[String] = []
	var angle := NAN

var _day_spawn_batches: Array[DaySpawnBatch] = []
var running: bool = false
const CLEANUP_SECONDS := 10.0
var cleanup_active := false
var cleanup_time_left := 0.0
var evacuation: Node
var _wave_finish_queued := false
var final_kill_sequence: Node
var difficulty_id: String = BattleDifficulty.DEFAULT_ID
var _difficulty: Dictionary = BattleDifficulty.get_profile(BattleDifficulty.DEFAULT_ID)
var player_level: int = DEFAULT_PLAYER_LEVEL
var current_exp: int = 0
var current_gold: int = 0
var collected_exp_this_wave: int = 0
var collected_gold_this_wave: int = 0
var pickup_gold_remainder_cents := 0
## Bunker absorption: gold vacuumed in on extraction is credited once, after the
## flat cut, so the receipt always reads absorbed - taxed = received.
var _bunker_absorbing := false
var _bunker_absorbed_raw_gold := 0
var _bunker_gold_remainder_cents := 0
var bunker_absorbed_gold := 0
var bunker_taxed_gold := 0
var bunker_net_gold := 0
var bunker_tax_rate := 0.0
var challenge_vault: ChallengeVault
var _vault_attacker_counter := 0
var weapon_damage_this_wave: Dictionary = {}
var _reward_remainders: Dictionary = {}
var _reward_hud_dirty := false

var reward_snapshot: RewardSnapshot = RewardSnapshot.new()
var run_statistics := RunStatistics.new()
var goblin_loans := GoblinLoanSystem.new()
var economy_journal: EconomyJournal = EconomyJournal.new()
var _wave_income_recorded: bool = false
var drop_reward_system: DropRewardSystem = DROP_REWARD_SYSTEM_SCRIPT.new()
var finance_system: BattleFinanceSystem = BATTLE_FINANCE_SYSTEM_SCRIPT.new()
var goblin_trades := GoblinTradeSystem.new()
var battle_specialization := BattleSpecializationSystem.new()
var wave_challenges := WaveChallengeSystem.new()
var enemy_pressure := EnemyWavePressure.new()
var _challenge_elite_schedule: Array[float] = []
var _challenge_elite_spawned := 0
var _challenge_elite_planned := 0
var _last_settled_wave := -1
var enemy_scene_cache: Dictionary = {}
var exp_orb_field: Node
var _pending_wave_end_absorb_count: int = 0
var _finishing_wave_id: String = ""
var _pending_reward_batches: Array[Dictionary] = []
const REWARD_SPAWNS_PER_FRAME := 12
const REWARD_SPAWN_BUDGET_USEC := 1500
var _pending_reward_cursor := 0
var _pending_reward_action := 0
var _reward_clock := 0.0
var _elite_profile: Dictionary = {}
var _elite_spawn_schedule: Array[float] = []
var _elite_planned_count: int = 0
var _elite_expected_count: float = 0.0
var _elite_quota_rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _elite_spawned_count: int = 0
var _elite_spawn_deadline: float = 0.0
var _elite_erosion_snapshot: float = 0.0
var _wave_erosion_pressure: Dictionary = {}
var _augmentation_valid_kills: int = 0
var _pending_relic_choices: Dictionary = {}

@onready var enemy_root: Node = _get_optional_node(enemy_root_path)
@onready var pickup_root: Node = _get_optional_node(pickup_root_path)


func _ready() -> void:
	final_kill_sequence = preload("res://scripts/battle/final_kill_sequence.gd").new()
	add_child(final_kill_sequence)
	final_kill_sequence.manager = self
	if enemy_root == null:
		enemy_root = get_node_or_null("EnemyRoot")
	if pickup_root == null:
		pickup_root = get_node_or_null("PickupRoot")
	if enemy_root == null:
		enemy_root = self
	if pickup_root == null:
		pickup_root = self
	exp_orb_field = EXP_ORB_FIELD_SCRIPT.new()
	exp_orb_field.name = "ExpOrbField"
	add_child(exp_orb_field)
	if auto_start:
		start_next_wave()


func _process(delta: float) -> void:
	var profiled := FrameProfiler.begin()
	_process_wave(delta)
	FrameProfiler.finish(&"wave_manager", profiled)


func _process_wave(delta: float) -> void:
	_flush_reward_hud()
	if is_instance_valid(final_kill_sequence) and final_kill_sequence.active:
		return # Keep drops and wave-end modals behind the final-hit presentation.
	_process_pending_rewards(delta)
	if not running:
		return
	if bool(GameGlobal.get_runtime_flag("battle_runtime_paused", false)):
		return
	if player == null or not player.is_alive() or run_statistics.frozen:
		return
	# Survival time only accrues inside an active combat wave; the early returns
	# above already exclude pauses, settlements and the result screen.
	run_statistics.record_survival(delta)
	var evacuating: bool = is_instance_valid(evacuation) and evacuation.is_active()
	var active_delta := maxf(0.0,delta if evacuating else minf(delta, cleanup_time_left if cleanup_active else wave_time_left))
	enemy_pressure.advance(active_delta)
	wave_challenges.advance_enemy_lifetimes(active_delta)
	if cleanup_active and not evacuating and not is_final_wave():
		cleanup_time_left = maxf(0.0, cleanup_time_left - delta)
	elif not evacuating:
		wave_time_left = maxf(0.0, wave_time_left - delta)
	var live_enemies := 0
	for enemy in EnemyRegistry.get_registered_enemies():
		if enemy is EnemyController and enemy.is_alive(): live_enemies += 1
	goblin_trades.sample_enemies(delta, live_enemies)
	if player != null:
		wave_challenges.sample_health(delta, player.current_hp, int(player.get_stat("max_hp")))
	if wave_time_left > 0.0 and not cleanup_active:
		var spawn_started := FrameProfiler.begin()
		var deadline := Time.get_ticks_usec() + DAY_SPAWN_BUDGET_USEC
		var attempted := _process_spawn_timers(delta, deadline)
		if _day_spawn_batches.is_empty():
			_drain_pending_spawns(DAY_SPAWNS_PER_FRAME - attempted, deadline)
		FrameProfiler.finish(&"day_spawns", spawn_started)
	if finance_system != null:
		finance_system.tick(delta)
	if evacuating:
		var night_started := FrameProfiler.begin()
		evacuation.advance(delta)
		FrameProfiler.finish(&"night_advance", night_started)
		var drain_started := FrameProfiler.begin()
		_drain_pending_spawns()
		FrameProfiler.finish(&"pending_spawns", drain_started)
		return
	if wave_time_left <= 0.0:
		if is_instance_valid(evacuation) and not is_final_wave():
			# Night uses its own placement rules. Scheduled bodies become owed.
			for batch in _day_spawn_batches:
				for id in batch.enemy_ids:
					defer_spawn(id, 1)
			_day_spawn_batches.clear()
			evacuation.begin()
			return
		if not cleanup_active:
			_day_spawn_batches.clear()
			spawn_timers_ms.clear()
			_elite_spawn_schedule.clear()
			_challenge_elite_schedule.clear()
			if get_living_enemy_count() > 0:
				cleanup_active = true
				cleanup_time_left = CLEANUP_SECONDS
		if is_instance_valid(final_kill_sequence) and final_kill_sequence.active:
			return
		if not cleanup_active or (not is_final_wave() and cleanup_time_left <= 0.0) or get_living_enemy_count() == 0:
			if not _wave_finish_queued:
				_wave_finish_queued = true
				_finish_elapsed_wave.call_deferred()


func is_final_wave() -> bool:
	return current_wave_index >= 0 and current_wave_index == DataRegistry.get_table("waves").size() - 1


func _try_final_hit(enemy: EnemyController, damage: int) -> bool:
	if not running or wave_time_left > 0.0 or not is_final_wave() or _wave_finish_queued or run_statistics.frozen:
		return false
	if player == null or not player.is_alive() or bool(GameGlobal.get_runtime_flag("battle_runtime_paused", false)):
		return false
	if get_living_enemy_count() != 1 or final_kill_sequence.active:
		return false
	var boss := str(enemy.enemy_data.get("enemy_type", "normal")) in ["elite", "boss"]
	if boss and enemy.current_hp - damage >= 100:
		return false
	return final_kill_sequence.begin(enemy)


func get_living_enemy_count() -> int:
	var count := 0
	for enemy in EnemyRegistry.get_registered_enemies():
		if enemy is EnemyController and enemy.is_alive() and enemy_root.is_ancestor_of(enemy):
			count += 1
	return count


func get_living_miniboss_count() -> int:
	var count := 0
	for enemy in EnemyRegistry.get_registered_enemies():
		if enemy is EnemyController and enemy.is_alive() and enemy_root.is_ancestor_of(enemy) and str(enemy.enemy_data.get("enemy_type", "")) == "elite":
			count += 1
	return count


func _finish_elapsed_wave() -> void:
	_wave_finish_queued = false
	if not running or player == null or not player.is_alive() or run_statistics.frozen or bool(GameGlobal.get_runtime_flag("battle_runtime_paused", false)):
		return
	finish_current_wave()


func initialize(target_player: PlayerController, selected_difficulty: String = BattleDifficulty.DEFAULT_ID) -> void:
	if is_instance_valid(final_kill_sequence): final_kill_sequence.cancel()
	if is_instance_valid(evacuation): evacuation.reset()
	cleanup_active = false
	cleanup_time_left = 0.0
	_wave_finish_queued = false
	if is_instance_valid(player):
		if player.relic_added.is_connected(_on_player_relic_added): player.relic_added.disconnect(_on_player_relic_added)
		if player.health_damage_taken.is_connected(_record_trade_damage): player.health_damage_taken.disconnect(_record_trade_damage)
		if player.hp_changed.is_connected(_record_trade_health): player.hp_changed.disconnect(_record_trade_health)
	player = target_player
	if exp_orb_field != null:
		exp_orb_field.set("player", target_player)
	run_statistics.reset()
	goblin_loans.reset()
	goblin_trades.reset()
	battle_specialization.reset()
	wave_challenges.reset()
	enemy_pressure.reset()
	_challenge_elite_schedule.clear()
	_challenge_elite_spawned = 0
	_challenge_elite_planned = 0
	_last_settled_wave = -1
	if player != null:
		player.health_damage_taken.connect(_record_trade_damage)
		player.hp_changed.connect(_record_trade_health)
	difficulty_id = BattleDifficulty.normalize(selected_difficulty)
	_difficulty = BattleDifficulty.get_profile(difficulty_id)
	economy_journal.clear()
	_wave_income_recorded = false
	current_wave_index = -1
	_enemy_spawn_remainder_units = 0
	running = false
	player_level = DEFAULT_PLAYER_LEVEL
	if CampProgression != null and CampProgression.has_method("has_unlock") and CampProgression.has_unlock("run_start_double_level"):
		player_level += 2
	if player != null:
		player.set_run_level(player_level)
	current_exp = 0
	current_gold = 0
	pickup_gold_remainder_cents = 0
	_reward_remainders.clear()
	# Flush once after the reset so an already bound HUD shows the new run's zeroes.
	_reward_hud_dirty = true
	collected_exp_this_wave = 0
	collected_gold_this_wave = 0
	weapon_damage_this_wave.clear()
	weapon_damage_changed.emit()
	_pending_wave_end_absorb_count = 0
	_finishing_wave_id = ""
	_pending_reward_batches.clear()
	_pending_reward_cursor = 0
	_pending_reward_action = 0
	_reward_clock = 0.0
	if not is_instance_valid(drop_reward_system.pickup_pool):
		var pool := preload("res://scripts/pickups/reward_pickup_pool.gd").new()
		pool.name = "RewardPickupPool"
		add_child(pool)
		drop_reward_system.pickup_pool = pool
		drop_reward_system.pickup_pool.warmup()
	_elite_spawn_schedule.clear()
	_elite_planned_count = 0
	_elite_expected_count = 0.0
	_elite_quota_rng.randomize()
	_elite_spawned_count = 0
	_elite_erosion_snapshot = 0.0
	_wave_erosion_pressure = calculate_enemy_erosion_pressure(0.0)
	_pending_relic_choices.clear()
	clear_pending_spawns()
	if not drop_reward_system.relic_choice_collected.is_connected(_on_relic_choice_collected):
		drop_reward_system.relic_choice_collected.connect(_on_relic_choice_collected)
	if finance_system != null:
		_connect_finance_system()
		finance_system.initialize(player, Callable(self, "get_current_gold"), Callable(self, "apply_gold_delta"))
	_connect_player_relic_signal()
	if player != null and not player.grant_starting_relics():
		push_error("[WaveManager] failed to grant character starting relics.")
	reward_snapshot.reset()
	drop_reward_system.reset_run()
	_augmentation_valid_kills = 0
	clear_battle_entities()
	if is_instance_valid(exp_orb_field):
		# Orbs from the previous run stay in the pickup root; re-register them so
		# the field keeps culling and waking them for the new player.
		exp_orb_field.call("reset", pickup_root)


func _get_optional_node(path: NodePath) -> Node:
	if path.is_empty():
		return null
	return get_node_or_null(path)


func start_next_wave() -> bool:
	var waves := DataRegistry.get_table("waves")
	if current_wave_index + 1 >= waves.size():
		return false
	cleanup_active = false
	cleanup_time_left = 0.0
	_wave_finish_queued = false
	clear_pending_spawns()
	goblin_loans.leave_preparation(run_statistics)
	current_wave_index += 1
	enemy_pressure.begin_wave(current_wave_index + 1)
	goblin_trades.begin_combat()
	wave_challenges.begin_combat()
	collected_exp_this_wave = 0
	collected_gold_this_wave = 0
	_wave_income_recorded = false
	pickup_gold_remainder_cents = 0
	_bunker_absorbing = false
	_bunker_absorbed_raw_gold = 0
	_bunker_gold_remainder_cents = 0
	bunker_absorbed_gold = 0
	bunker_taxed_gold = 0
	bunker_net_gold = 0
	bunker_tax_rate = 0.0
	current_wave = waves[current_wave_index]
	weapon_damage_this_wave.clear()
	weapon_damage_changed.emit()
	reward_snapshot.reset(str(current_wave.get("id", "")))
	drop_reward_system.begin_wave(current_wave_index + 1)
	drop_reward_system.gold_terms = wave_challenges.gold_terms(current_wave_index + 1)
	_augmentation_valid_kills = 0
	wave_time_left = float(current_wave.get("duration_seconds", 0))
	spawn_timers_ms.clear()
	_enemy_spawn_remainder_units = 0
	var spawn_groups: Array = current_wave.get("spawn_groups", [])
	for index in spawn_groups.size():
		# Stagger the groups instead of surrounding a new player immediately.
		spawn_timers_ms.append((float(_difficulty.opening_delay) + index * 0.6) * 1000.0)
	if finance_system != null:
		finance_system.begin_wave(current_wave_index + 1)
	if player != null and player.is_alive():
		player.reset_wave_shield()
		player.process_relic_runtime_trigger(BattleFinanceSystem.TRIGGER_WAVE_START)
	if player != null and player.is_alive():
		player.heal(int(player.get_stat("max_hp")))
	_wave_erosion_pressure = calculate_enemy_erosion_pressure(player.get_stat("divinity") if player != null else 0.0)
	_initialize_elite_schedule()
	_challenge_elite_schedule.clear()
	_challenge_elite_spawned = 0
	_challenge_elite_planned = wave_challenges.extra_elites(current_wave_index + 1)
	var challenge_progress: Array = wave_challenges.definition("extra_elites").get("spawn_progress", [0.18, 0.36])
	for index in _challenge_elite_planned:
		_challenge_elite_schedule.append(wave_time_left * float(challenge_progress[mini(index, challenge_progress.size() - 1)]))
	_spawn_challenge_vault()
	running = true
	_spawn_debt_target()
	wave_started.emit(str(current_wave.get("id", "")), int(current_wave.get("duration_seconds", 0)))
	return true


func finish_current_wave() -> void:
	if not running:
		return
	if is_instance_valid(final_kill_sequence) and final_kill_sequence.active:
		return
	goblin_trades.finish_combat(int(_difficulty.enemy_limit))
	var evacuated: bool = is_instance_valid(evacuation) and evacuation.extraction_pending
	wave_challenges.finish_combat(goblin_trades.pressure_snapshot, not evacuated and cleanup_active and cleanup_time_left <= 0.0, get_living_enemy_count())
	wave_challenges.pressure["evacuated"] = evacuated
	wave_challenges.pressure["evacuation_seconds"] = evacuation.elapsed if evacuated else 0.0
	if evacuated or (cleanup_active and cleanup_time_left <= 0.0):
		wave_challenges.resolve_debt_target(current_wave_index + 1, false, goblin_loans, finance_system)
	finance_system.end_capital_protection(current_wave_index + 1)
	enemy_pressure.finish_wave(wave_challenges.pressure)
	running = false
	# Include deaths deferred from this frame before clearing or settling rewards.
	cleanup_active = false
	cleanup_time_left = 0.0
	_flush_pending_reward_batches()
	_finishing_wave_id = str(current_wave.get("id", ""))
	# Capture this before the signal: the evacuation clears its own pending flag
	# while emitting, and only a ring extraction may charge the bunker tax.
	var absorbed_by_bunker := evacuated
	wave_end_absorb_started.emit(_finishing_wave_id)
	collect_all_relic_pickups()
	clear_battle_entities()
	_start_wave_end_exp_absorb(absorbed_by_bunker)


func spawn_enemy(enemy_id: String, position: Vector2 = Vector2.ZERO, debt_target := false) -> EnemyController:
	return _spawn_enemy(enemy_id, position, debt_target, NAN)


func spawn_enemy_in_sector(enemy_id: String, angle: float = NAN) -> EnemyController:
	return _spawn_enemy(enemy_id, Vector2.INF, false, angle)


func _spawn_enemy(enemy_id: String, position: Vector2, debt_target: bool, spawn_angle: float) -> EnemyController:
	if running and is_final_wave() and wave_time_left <= 0.0:
		return null
	var evacuation_spawn: bool = position.is_finite() and is_instance_valid(evacuation) and evacuation.allows_spawn(position)
	if _wave_finish_queued or not _finishing_wave_id.is_empty() or ((cleanup_active or (running and wave_time_left <= 0.0)) and not evacuation_spawn):
		return null
	var enemy_data := DataRegistry.get_record("enemies", enemy_id)
	if enemy_data.is_empty():
		return null
	var lookup_started := FrameProfiler.begin()
	var enemy_scene := _load_enemy_scene(enemy_data)
	FrameProfiler.finish(&"spawn_scene_lookup", lookup_started)
	if enemy_scene == null:
		return null
	var construct_started := FrameProfiler.begin()
	var enemy := enemy_scene.instantiate() as EnemyController
	if enemy == null:
		FrameProfiler.finish(&"spawn_construct", construct_started)
		return null
	if not position.is_finite():
		position = _find_clear_spawn_position(enemy, spawn_angle)
		if not position.is_finite():
			enemy.free()
			FrameProfiler.finish(&"spawn_construct", construct_started)
			return null
	enemy.auto_initialize_on_ready = false
	var world_root := enemy_root as Node2D
	if world_root != null:
		enemy.position = world_root.to_local(position)
	enemy_root.add_child(enemy)
	if world_root == null:
		enemy.global_position = position
	FrameProfiler.finish(&"spawn_construct", construct_started)
	var initialize_started := FrameProfiler.begin()
	var runtime_modifiers := _build_wave_enemy_modifiers(str(enemy_data.get("enemy_type", "normal")))
	runtime_modifiers.append_array(_build_erosion_enemy_modifiers())
	runtime_modifiers.append_array(enemy_pressure.build_modifiers(str(enemy_data.get("enemy_type", "normal"))))
	runtime_modifiers.append_array(wave_challenges.enemy_modifiers(current_wave_index + 1, debt_target))
	for stat in ["max_hp", "melee_damage", "ranged_damage", "element_damage", "move_speed", "armor"]:
		var key := "health" if stat == "max_hp" else ("speed" if stat == "move_speed" else ("armor" if stat == "armor" else "damage"))
		runtime_modifiers.append({"id": "difficulty_" + stat, "source_type": "difficulty", "source_id": difficulty_id,
			"target_scope": "enemy", "stat": stat, "operation": Modifier.OPERATION_MULTIPLY,
			"value": float(_difficulty[key]), "duration": Modifier.PERMANENT_DURATION, "stack_rule": Modifier.STACK_RULE_UNIQUE})
	var initialized := enemy.initialize(enemy_id, player, runtime_modifiers)
	FrameProfiler.finish(&"spawn_initialize", initialize_started)
	if not initialized:
		push_error("[WaveManager] enemy initialization failed: %s" % enemy_id)
		enemy.queue_free()
		return null
	FrameProfiler.count_frame_event(&"enemies_spawned")
	enemy.died.connect(_on_enemy_died)
	enemy.final_hit_resolver = _try_final_hit
	wave_challenges.record_enemy_spawn(enemy.get_instance_id())
	enemy.damage_received.connect(_on_enemy_damage_received)
	enemy.damage_received.connect(_on_enemy_damage_counted)
	enemy.damage_received.connect(_on_enemy_pressure_damage.bind(enemy, current_wave_index + 1))
	if is_instance_valid(challenge_vault) and challenge_vault.alive and str(enemy_data.get("enemy_type", "normal")) != "elite" and enemy.get_stat("melee_damage") > 0:
		_vault_attacker_counter += 1
		if _vault_attacker_counter % int(wave_challenges.active.get("attacker_stride", 3)) == 0:
			enemy.challenge_target = challenge_vault
	return enemy


func _spawn_debt_target() -> void:
	var contract := wave_challenges.active
	if str(contract.get("id", "")) != "debt_hunter" or int(contract.get("wave", -1)) != current_wave_index + 1: return
	var positions: Array[Vector2] = []
	var target := spawn_enemy(str(contract.boss_template), _get_batch_spawn_position(positions), true)
	if target == null:
		push_error("Debt challenge target could not spawn")
		contract.debt_resolved = true # A missing target must never incur a penalty.
		return
	contract.target_instance = target.get_instance_id()
	target.set_meta("debt_challenge_target", true)
	target.apply_body_scale(float(contract.size_multiplier))
	target.add_child(preload("res://scripts/battle/debt_target_marker.gd").new())


func _spawn_challenge_vault() -> void:
	_vault_attacker_counter = 0
	if str(wave_challenges.active.get("id", "")) != "capital_custody" or int(wave_challenges.active.get("wave", -1)) != current_wave_index + 1: return
	challenge_vault = preload("res://scenes/battle/challenge_vault.tscn").instantiate() as ChallengeVault
	pickup_root.add_child(challenge_vault)
	challenge_vault.global_position = player.resolve_mobility_destination(player.global_position + Vector2(100, 0))
	challenge_vault.initialize(ceili(player.get_stat("max_hp") * float(wave_challenges.active.health_multiplier)), player.get_stat("armor"))
	challenge_vault.destroyed.connect(func(): wave_challenges.vault_intact = false)


func _on_enemy_pressure_damage(_source_id: String, damage: int, enemy: EnemyController, wave: int) -> void:
	if not running or wave != current_wave_index + 1 or damage <= 0 or run_statistics.frozen:
		return
	# Adaptation records only the first hit per enemy. Avoid repeating player,
	# metadata and tag checks after that sample has already been recorded.
	if not enemy_pressure.needs_damage_sample(enemy.get_instance_id()): return
	if bool(GameGlobal.get_runtime_flag("battle_runtime_paused", false)) or player == null or not player.is_alive():
		return
	if bool(enemy.get_meta("exclude_reward_progress", false)) or (enemy.enemy_data.get("tags", []) as Array).has("summoned"):
		return
	enemy_pressure.record_damage(enemy.get_instance_id(), str(enemy.enemy_data.get("enemy_type", "normal")))


func _on_enemy_damage_received(source_id: String, damage: int) -> void:
	if not running or damage <= 0 or not DataRegistry.has_record("weapons", source_id):
		return
	weapon_damage_this_wave[source_id] = int(weapon_damage_this_wave.get(source_id, 0)) + damage
	weapon_damage_changed.emit()


func _on_enemy_damage_counted(_source_id: String, damage: int) -> void:
	# Every source counts here (weapons, burn, reactions); overkill was already
	# clipped by the enemy before the signal.
	if not running or damage <= 0:
		return
	run_statistics.record_damage(damage)


func spawn_exp_orb(amount: int, position: Vector2) -> ExpOrb:
	return drop_reward_system.spawn_exp_orb(amount, position, pickup_root, player, reward_snapshot, Callable(self, "_on_exp_orb_collected"))


func spawn_health_pack(amount: int, position: Vector2) -> HealthPack:
	return drop_reward_system.spawn_health_pack(amount, position, pickup_root, player, reward_snapshot, Callable(self, "_on_health_pack_collected"))


func collect_all_exp_orbs() -> void:
	_flush_pending_reward_batches()
	collect_exp_orbs_in_root(pickup_root)


func collect_all_reward_pickups() -> void:
	_flush_pending_reward_batches()
	collect_all_relic_pickups()
	collect_all_augmentation_pickups()
	collect_all_exp_orbs()


func collect_all_augmentation_pickups() -> void:
	_flush_pending_reward_batches()
	var pickups: Array[Node] = []
	if pickup_root != null:
		_collect_reward_pickups_recursive(pickup_root, pickups)
	for pickup in pickups:
		if is_instance_valid(pickup) and pickup is AugmentationPickup and not pickup.is_queued_for_deletion():
			pickup.collect()


func collect_all_relic_pickups() -> void:
	_flush_pending_reward_batches()
	var pickups: Array[Node] = []
	if pickup_root != null:
		_collect_reward_pickups_recursive(pickup_root, pickups)
	for pickup in pickups:
		if is_instance_valid(pickup) and pickup is RelicPickup and not pickup.is_queued_for_deletion():
			pickup.collect()


func clear_enemies() -> void:
	for enemy in EnemyRegistry.get_registered_enemies():
		if enemy is EnemyController and enemy.is_inside_tree():
			enemy.fade_out_and_free()


func clear_battle_entities() -> void:
	if is_instance_valid(final_kill_sequence): final_kill_sequence.cancel()
	CombatHitFeedback.clear()
	if is_instance_valid(challenge_vault):
		challenge_vault.queue_free()
		challenge_vault = null
	if is_inside_tree():
		for grenade in get_tree().get_nodes_in_group("grenade_projectiles"):
			grenade.cancel()
		for effect in get_tree().get_nodes_in_group("weapon_runtime_effects"):
			effect.cancel()
		for decoration in get_tree().get_nodes_in_group("combat_impacts_r02"):
			decoration.cancel()
		for reaction_text in get_tree().get_nodes_in_group("element_reaction_texts"):
			reaction_text.cancel()
	_pending_reward_batches.clear()
	_pending_reward_cursor = 0
	_pending_reward_action = 0
	_elite_spawn_schedule.clear()
	_day_spawn_batches.clear()
	_clear_non_exp_reward_pickups()
	clear_enemies()


func _collect_exp_orbs_recursive(node: Node, result: Array[ExpOrb]) -> void:
	if node is ExpOrb:
		result.append(node)
	for child in node.get_children():
		if child is Node:
			_collect_exp_orbs_recursive(child, result)


func collect_exp_orbs_in_root(root: Node) -> void:
	var exp_orbs: Array[ExpOrb] = []
	if root != null:
		_collect_exp_orbs_recursive(root, exp_orbs)
	for orb in exp_orbs:
		if is_instance_valid(orb) and orb.is_inside_tree():
			orb.collect()


func _start_wave_end_exp_absorb(from_bunker: bool = false) -> void:
	var exp_orbs: Array[ExpOrb] = []
	var pickups: Array[Node] = []
	if pickup_root != null:
		_collect_exp_orbs_recursive(pickup_root, exp_orbs)
		_collect_reward_pickups_recursive(pickup_root, pickups)
	_pending_wave_end_absorb_count = 0
	# The bunker keeps a flat cut of the gold it vacuums in. The final wave ends
	# without an extraction, so it never charges the tax.
	_bunker_absorbing = from_bunker and not is_final_wave()
	_bunker_absorbed_raw_gold = 0
	for pickup in pickups:
		if not pickup is AugmentationPickup or not pickup.is_inside_tree() or pickup.is_queued_for_deletion() or pickup.collected_once:
			continue
		_pending_wave_end_absorb_count += 1
		var absorbed_callable := Callable(self, "_on_wave_end_augmentation_absorbed")
		if not pickup.collected.is_connected(absorbed_callable):
			pickup.collected.connect(absorbed_callable)
		pickup.start_wave_end_collection(player)
	for orb in exp_orbs:
		if not is_instance_valid(orb) or not orb.is_inside_tree() or orb.is_queued_for_deletion() or orb.collected_once:
			continue
		_pending_wave_end_absorb_count += 1
		var absorbed_callable := Callable(self, "_on_wave_end_exp_orb_absorbed")
		# Count the orb only after all of its contributions have been paid out.
		if not orb.collection_completed.is_connected(absorbed_callable):
			orb.collection_completed.connect(absorbed_callable, CONNECT_ONE_SHOT)
		orb.start_wave_end_collection(player)
	if _pending_wave_end_absorb_count <= 0:
		_complete_wave_end_absorb()


func _on_wave_end_exp_orb_absorbed(_orb: ExpOrb) -> void:
	_on_wave_end_pickup_absorbed()


func _on_wave_end_augmentation_absorbed(_pickup: AugmentationPickup, _item_instance_id: String) -> void:
	_on_wave_end_pickup_absorbed()


func _on_wave_end_pickup_absorbed() -> void:
	if _pending_wave_end_absorb_count <= 0:
		return
	_pending_wave_end_absorb_count -= 1
	if _pending_wave_end_absorb_count <= 0:
		_complete_wave_end_absorb()


func _complete_wave_end_absorb() -> void:
	if _finishing_wave_id.is_empty() or run_statistics.frozen or player == null or not player.is_alive(): return
	_pending_wave_end_absorb_count = 0
	_settle_bunker_tax()
	record_wave_income()
	process_wave_end_settlements()
	drop_reward_system.finish_wave(_augmentation_valid_kills, player, reward_snapshot)
	run_statistics.complete_wave(current_wave_index + 1)
	var finished_wave_id := _finishing_wave_id
	_finishing_wave_id = ""
	wave_finished.emit(finished_wave_id)


## Credits whatever the bunker vacuumed in for this wave, after one flat cut of
## the gold. The cut is taken from the batch total (never per orb), experience is
## never taxed, and only the net reaches the wallet, the wave income and the run
## statistics.
func _settle_bunker_tax() -> void:
	if not _bunker_absorbing:
		return
	_bunker_absorbing = false
	var raw_gold := _bunker_absorbed_raw_gold
	_bunker_absorbed_raw_gold = 0
	bunker_absorbed_gold = 0
	bunker_taxed_gold = 0
	bunker_net_gold = 0
	bunker_tax_rate = clampf(player.get_stat("bunker_tax_percent") if player != null else StatDefinitions.get_default_value("bunker_tax_percent"), 0.0, 100.0)
	if raw_gold <= 0:
		return
	var bonus := player.get_stat("currency_gain_percent") if player != null else 0.0
	# The currency bonus is applied to the gross once, so the receipt arithmetic
	# (absorbed - taxed = received) stays exact.
	var cents := roundi(float(raw_gold) * maxf(0.0, 1.0 + bonus / 100.0) * 100.0) + _bunker_gold_remainder_cents
	var gross := cents / 100
	_bunker_gold_remainder_cents = cents % 100
	var taxed := floori(float(gross) * bunker_tax_rate / 100.0)
	var net := maxi(0, gross - taxed)
	bunker_absorbed_gold = gross
	bunker_taxed_gold = taxed
	bunker_net_gold = net
	if net > 0:
		# The bonus was applied to the gross above; credit without repeating it.
		add_exp_and_gold(0, float(net), false, false)
	if current_wave_index >= 0:
		var message := L10n.message("log.combat.bunker_tax", [gross, taxed, roundi(bunker_tax_rate), net])
		economy_journal.append({"wave": current_wave_index + 1, "kind": "bunker_tax", "text": L10n.render_message(message), "message": message, "gold": net})


## A completed extraction gets a receipt even if there was no gold to collect.
func get_bunker_tax_report() -> Dictionary:
	if is_final_wave() or not bool(wave_challenges.pressure.get("evacuated", false)):
		return {}
	return {
		"wave": maxi(1, current_wave_index + 1),
		"absorbed": bunker_absorbed_gold,
		"taxed": bunker_taxed_gold,
		"net": bunker_net_gold,
		"rate": bunker_tax_rate,
	}


func record_wave_income(completed: bool = true) -> void:
	if _wave_income_recorded or current_wave_index < 0:
		return
	settle_pickup_gold(completed)
	_wave_income_recorded = true
	var income_message := L10n.message("log.combat.gold_earned", [collected_gold_this_wave, "" if completed else "log.combat.incomplete_wave_suffix"])
	economy_journal.append({"wave": current_wave_index + 1, "kind": "wave_income", "text": L10n.render_message(income_message), "message": income_message, "gold": collected_gold_this_wave})


func _clear_non_exp_reward_pickups() -> void:
	var pickups: Array[Node] = []
	if pickup_root != null:
		_collect_reward_pickups_recursive(pickup_root, pickups)
	for pickup in pickups:
		if pickup is ExpOrb:
			continue
		# A failed grant stays visible for retry; successful ones already queue_free.
		if pickup is RelicPickup and not _finishing_wave_id.is_empty() and not pickup.collected_once:
			continue
		if pickup is AugmentationPickup and not _finishing_wave_id.is_empty() and not pickup.collected_once:
			continue
		if is_instance_valid(pickup) and pickup.is_inside_tree():
			pickup.queue_free()


func _collect_reward_pickups_recursive(node: Node, result: Array[Node]) -> void:
	if node.is_in_group("reward_pickups"):
		result.append(node)
	for child in node.get_children():
		if child is Node:
			_collect_reward_pickups_recursive(child, result)


func calculate_wave_duration(wave_index: int) -> int:
	var waves := DataRegistry.get_table("waves")
	return int(waves[clampi(wave_index, 0, waves.size() - 1)].duration_seconds) if not waves.is_empty() else 25


func get_required_exp_for_next_level() -> int:
	return ceili(0.45 * pow(float(player_level) + 1.8, 2.9))


func add_exp_and_gold(exp_amount: int, gold_amount: float, notify: bool = true, apply_currency_bonus: bool = true) -> void:
	if run_statistics.frozen: return
	var final_exp := _apply_percent_bonus(exp_amount, "exp_gain_percent")
	var bonus := player.get_stat("currency_gain_percent") if player != null and apply_currency_bonus else 0.0
	# Integer cents avoid repeated whole-coin rounding and floating-point drift.
	var cents := roundi(maxf(0, gold_amount) * maxf(0, 1.0 + bonus / 100.0) * 100.0)
	cents += pickup_gold_remainder_cents
	var final_gold := cents / 100
	pickup_gold_remainder_cents = cents % 100
	current_exp += final_exp
	current_gold += final_gold
	collected_exp_this_wave += final_exp
	collected_gold_this_wave += final_gold
	run_statistics.record_combat_gold(final_gold)
	_process_level_ups()
	if notify:
		exp_changed.emit(current_exp, get_required_exp_for_next_level(), player_level)
		gold_changed.emit(current_gold)
	else:
		_reward_hud_dirty = true


func _flush_reward_hud() -> void:
	if not _reward_hud_dirty:
		return
	_reward_hud_dirty = false
	exp_changed.emit(current_exp, get_required_exp_for_next_level(), player_level)
	gold_changed.emit(current_gold)


func get_precise_gold() -> float:
	return current_gold + pickup_gold_remainder_cents / 100.0


func settle_pickup_gold(completed: bool = true) -> void:
	var top_up := 1 if completed and pickup_gold_remainder_cents > 0 else 0
	pickup_gold_remainder_cents = 0
	if top_up > 0:
		current_gold += top_up
		collected_gold_this_wave += top_up
		run_statistics.record_combat_gold(top_up)
	gold_changed.emit(current_gold)


func get_current_gold() -> int:
	return current_gold


func apply_gold_delta(delta: int, reason: String = "") -> bool:
	var next_gold := current_gold + delta
	if next_gold < 0:
		return false
	current_gold = next_gold
	gold_changed.emit(current_gold)
	return true


func deposit_finance(amount: int, free_principal: bool = false, reason: String = "manual") -> Dictionary:
	if finance_system == null:
		return {"success": false, "reason": "finance_system_missing"}
	return finance_system.deposit(amount, free_principal, reason)


func withdraw_finance(amount: int) -> Dictionary:
	if finance_system == null:
		return {"success": false, "reason": "finance_system_missing"}
	return finance_system.withdraw(amount)


func apply_finance_operation(action: String, amount: int) -> Dictionary:
	if finance_system == null:
		return {"success": false, "reason": "finance_system_missing"}
	return finance_system.apply_finance_operation(action, amount)


func trigger_finance_interest(source: String = "manual") -> Dictionary:
	if finance_system == null:
		return {"success": false, "reason": "finance_system_missing"}
	return finance_system.trigger_manual_interest(source)


func process_wave_end_settlements() -> Array[Dictionary]:
	if _last_settled_wave == current_wave_index:
		return finance_system.last_settlement_results.duplicate(true) if finance_system != null else []
	_last_settled_wave = current_wave_index
	var results: Array[Dictionary] = []
	if finance_system != null:
		results = finance_system.process_wave_end_settlements()
	if player != null and player.is_alive():
		player.process_relic_runtime_trigger(BattleFinanceSystem.TRIGGER_WAVE_END)
		goblin_trades.settle_wave(current_wave_index + 1, player, finance_system)
	var loan_result: Dictionary = {}
	if player != null and player.is_alive():
		loan_result = goblin_loans.settle_wave(current_wave_index + 1,finance_system)
	if not loan_result.is_empty() and not results.is_empty():
		results.back()["loan_settlement"] = loan_result
	var challenge_result := wave_challenges.settle_wave(current_wave_index + 1, player, finance_system)
	if not challenge_result.is_empty() and not results.is_empty():
		results.back()["challenge_settlement"] = challenge_result
	if finance_system != null: finance_system.last_settlement_results = results.duplicate(true)
	return results


func _record_trade_damage(before: int, after: int, maximum: int) -> void:
	if running: goblin_trades.record_damage(before, after, maximum)
	if running: wave_challenges.record_health(after, maximum)


func _record_trade_health(hp: int, maximum: int, shield: int) -> void:
	if running: goblin_trades.record_health(hp, maximum, shield)
	if running: wave_challenges.record_health(hp, maximum)


func tick_finance(delta: float) -> void:
	if finance_system != null:
		finance_system.tick(delta)


func get_finance_popup_payload(source: String = "wave_start") -> Dictionary:
	if finance_system == null:
		return {}
	return finance_system.build_finance_popup_payload(source)


func get_finance_snapshot() -> Dictionary:
	if finance_system == null:
		return {}
	return finance_system.get_state_snapshot()


func prepare_finance_for_wave(wave_number: int) -> Dictionary:
	if finance_system == null:
		return {}
	return finance_system.prepare_wave(wave_number)


func add_relic(relic_id: String) -> bool:
	return player != null and player.add_relic(relic_id)


func _connect_player_relic_signal() -> void:
	if player == null:
		return
	var relic_added_callable := Callable(self, "_on_player_relic_added")
	if not player.relic_added.is_connected(relic_added_callable):
		player.relic_added.connect(relic_added_callable)


func _on_player_relic_added(relic_id: String) -> void:
	if finance_system != null:
		finance_system.on_relic_added(relic_id)


func _connect_finance_system() -> void:
	if finance_system == null:
		return
	if not finance_system.activity_recorded.is_connected(economy_journal.append):
		finance_system.activity_recorded.connect(economy_journal.append)
	var changed_callable := Callable(self, "_on_finance_changed")
	var settled_callable := Callable(self, "_on_interest_settled")
	if not finance_system.finance_changed.is_connected(changed_callable):
		finance_system.finance_changed.connect(changed_callable)
	if not finance_system.interest_settled.is_connected(settled_callable):
		finance_system.interest_settled.connect(settled_callable)


func _on_finance_changed(snapshot: Dictionary) -> void:
	finance_changed.emit(snapshot.duplicate(true))


func _on_interest_settled(result: Dictionary) -> void:
	run_statistics.record_interest(result)
	interest_settled.emit(result.duplicate(true))


## Bodies that never consume the ordinary crowd budget. Minibosses arrive on top of
## the ordinary cap, so a wave can show a full crowd and still announce its elites;
## challenge hunters and debt targets were already outside it.
func is_crowd_quota_exempt(enemy: Node) -> bool:
	if not is_instance_valid(enemy):
		return false
	if enemy.has_meta("wave_challenge_elite") or enemy.has_meta("debt_challenge_target"):
		return true
	return enemy is EnemyController and enemy.is_miniboss()


## Alive ordinary bodies under this wave's enemy root. The crowd budget counts these
## instead of the raw registry so minibosses cannot push ordinary spawns out.
func ordinary_enemy_count() -> int:
	var count := 0
	for enemy in EnemyRegistry.get_registered_enemies():
		if enemy is EnemyController and enemy.is_alive() and enemy_root.is_ancestor_of(enemy) \
				and not is_crowd_quota_exempt(enemy):
			count += 1
	return count


## Population slots left for ordinary wave bodies.
func ordinary_spawn_room() -> int:
	return maxi(0, int(_difficulty.enemy_limit) - ordinary_enemy_count())


## Bodies the population limit refused. Kept in order and bounded, so a long
## capped stretch cannot become an unbounded burst later.
func defer_spawn(enemy_id: String, count: int) -> void:
	if enemy_id.is_empty() or count <= 0:
		return
	for _index in count:
		if _pending_spawns.size() >= PENDING_SPAWN_LIMIT:
			return
		_pending_spawns.append(enemy_id)


func pending_spawn_count() -> int:
	return _pending_spawns.size()


func clear_pending_spawns() -> void:
	_pending_spawns.clear()
	_day_spawn_batches.clear()


## Pays owed spawns once the player frees slots. Bounded per frame so the refill
## never lands as a single hitch, and it stops on the first failed placement so a
## blocked route cannot spin.
func _drain_pending_spawns(limit := PENDING_SPAWN_DRAIN_PER_FRAME, deadline := 0) -> void:
	if _pending_spawns.is_empty() or not running or _wave_finish_queued:
		return
	var evacuating_phase: bool = is_instance_valid(evacuation) and evacuation.is_active()
	# The night lockdown closes the spawn channels for good; owed bodies must not be
	# paid out afterwards, even if the queue was refilled behind the phase's back.
	if evacuating_phase and evacuation.is_locked_down():
		return
	if cleanup_active and not evacuating_phase:
		return
	var room := maxi(0, int(_difficulty.enemy_limit) - get_living_enemy_count()) if evacuating_phase else ordinary_spawn_room()
	var budget := mini(mini(room, _pending_spawns.size()), limit)
	if budget <= 0:
		return
	var batch_angle := NAN
	for _index in budget:
		if _pending_spawns.is_empty() or (deadline > 0 and Time.get_ticks_usec() >= deadline):
			return
		var pending_id := _pending_spawns[0]
		var spawned: EnemyController = null
		# Owed bodies keep the wave's composition: the variant mix applies on the way
		# in, so a capped night still returns the ranged variant.
		if evacuating_phase:
			spawned = evacuation.spawn_deferred(_select_spawn_variant(pending_id))
		else:
			spawned = spawn_enemy_in_sector(_select_spawn_variant(pending_id), batch_angle)
		if spawned == null:
			return
		if not evacuating_phase and is_nan(batch_angle):
			batch_angle = _spawn_bearing(spawned.global_position)
		_pending_spawns.pop_front()


func _process_spawn_timers(delta: float, deadline := 0) -> int:
	if cleanup_active or _wave_finish_queued or (running and wave_time_left <= 0.0):
		return 0
	# Expire the first-half quota even when no regular group is due this frame.
	if float(current_wave.get("duration_seconds", 0)) - wave_time_left >= _elite_spawn_deadline:
		_elite_spawn_schedule.clear()
	# All spawns due in this update share a cluster, including elite replacements.
	var challenge_positions: Array[Vector2] = []
	var challenge_attempts := _process_challenge_elites(challenge_positions)
	var room := ordinary_spawn_room()
	var available := room
	for queued in _day_spawn_batches:
		available -= queued.enemy_ids.size()
	available = maxi(available, 0)
	var batch: DaySpawnBatch
	var spawn_groups: Array = current_wave.get("spawn_groups", [])
	for index in range(spawn_groups.size()):
		var group: Dictionary = spawn_groups[index]
		spawn_timers_ms[index] -= delta * 1000.0
		if spawn_timers_ms[index] > 0.0:
			continue
		spawn_timers_ms[index] = calculate_spawn_interval(float(group.get("spawn_interval_ms", 1000)))
		var wanted := _take_enemy_spawn_count(int(group.get("count_per_spawn", 1)))
		var spawn_count := mini(available, wanted)
		var base_id := str(group.get("enemy_id", ""))
		if wanted > spawn_count:
			# A full population does not cancel the spawn: it becomes owed and is
			# released as soon as the player clears a slot.
			defer_spawn(base_id, wanted - spawn_count)
		if spawn_count <= 0: continue
		if batch == null:
			batch = DaySpawnBatch.new()
			if not challenge_positions.is_empty():
				var origin := player.global_position if player != null else Vector2.ZERO
				batch.angle = (challenge_positions[0] - origin).angle()
			_day_spawn_batches.append(batch)
		for _index in spawn_count:
			batch.enemy_ids.append(base_id)
		available -= spawn_count
	if challenge_attempts > 0 and deadline > 0 and Time.get_ticks_usec() >= deadline:
		return challenge_attempts
	return challenge_attempts + _drain_day_spawn_batches(room, DAY_SPAWNS_PER_FRAME - challenge_attempts, deadline)


func _drain_day_spawn_batches(room: int, limit: int, deadline: int) -> int:
	if _day_spawn_batches.is_empty(): return 0
	var attempts := 0
	while not _day_spawn_batches.is_empty() and attempts < limit:
		# A single spawn may overrun the soft time budget. Always make progress
		# on the oldest batch, then leave the remaining bodies for later frames.
		if attempts > 0 and deadline > 0 and Time.get_ticks_usec() >= deadline: break
		var batch := _day_spawn_batches[0]
		var base_id: String = batch.enemy_ids.pop_front()
		if batch.enemy_ids.is_empty(): _day_spawn_batches.pop_front()
		if room <= 0:
			defer_spawn(base_id, 1)
			continue
		attempts += 1
		var replacement := str(DataRegistry.get_record("enemies", base_id).get("elite_replacement_id", ""))
		var elite_due := not replacement.is_empty() and _is_elite_spawn_due()
		var id := _select_miniboss_variant(replacement) if elite_due else _select_spawn_variant(base_id)
		var enemy := spawn_enemy_in_sector(id, batch.angle)
		if enemy == null:
			defer_spawn(base_id, 1)
			continue
		if is_nan(batch.angle):
			batch.angle = _spawn_bearing(enemy.global_position)
		room -= 1
		if elite_due:
			_elite_spawned_count += 1
			_elite_spawn_schedule.pop_front()
	return attempts


func _spawn_variant_roll() -> float:
	return randf()


func _select_spawn_variant(base_id: String) -> String:
	# Mix ordinary enemies only after reserving due miniboss replacements.
	# Direct spawn_enemy calls retain their explicitly requested enemy type.
	var variants: Array = DataRegistry.get_record("enemies", base_id).get("spawn_variants", [])
	if variants.is_empty(): return base_id
	var total := 0.0
	for entry: Dictionary in variants: total += float(entry.weight)
	var roll := _spawn_variant_roll() * total
	for entry: Dictionary in variants:
		roll -= float(entry.weight)
		if roll < 0.0: return str(entry.enemy_id)
	return str(variants.back().enemy_id)


func _process_challenge_elites(batch_positions: Array[Vector2]) -> int:
	var elapsed := float(current_wave.get("duration_seconds", 0)) - wave_time_left
	var attempts := 0
	# Exactly two additive spawns, independent of replacement quotas and crowd caps.
	# Ordinary spawns remain capped; at most two extra entities can exceed that cap.
	while not _challenge_elite_schedule.is_empty() and elapsed >= _challenge_elite_schedule[0]:
		attempts += 1
		var angle := NAN if batch_positions.is_empty() else _spawn_bearing(batch_positions[0])
		var elite := spawn_enemy_in_sector(_select_miniboss_variant("enemy_elite_rusher"), angle)
		if elite == null: break
		batch_positions.append(elite.global_position)
		elite.set_meta("wave_challenge_elite", true)
		_challenge_elite_schedule.pop_front()
		_challenge_elite_spawned += 1
	return attempts


func _miniboss_variant_roll() -> float:
	return randf()


func _select_miniboss_variant(base_id: String) -> String:
	# One type is selected for an already-reserved slot, never an extra spawn.
	# Ordinary mixtures and explicitly requested spawn_enemy IDs stay independent.
	var variants: Array = DataRegistry.get_record("enemies", base_id).get("miniboss_variants", [])
	if variants.is_empty(): return base_id
	var total := 0.0
	for entry: Dictionary in variants: total += float(entry.weight)
	var roll := _miniboss_variant_roll()*total
	for entry: Dictionary in variants:
		roll -= float(entry.weight)
		if roll < 0.0: return str(entry.enemy_id)
	return str(variants.back().enemy_id)


func _initialize_elite_schedule() -> void:
	_elite_profile = DataRegistry.get_record("enemies", "enemy_elite_rusher").get("elite_profile", {})
	_elite_erosion_snapshot = float(_wave_erosion_pressure.get("erosion", 0.0))
	_elite_expected_count = calculate_miniboss_expected_count(current_wave_index + 1, _elite_erosion_snapshot)
	_elite_expected_count = minf(float(_elite_profile.get("quota_cap", 9)), _elite_expected_count * float(_difficulty.elite_count))
	if current_wave_index + 1 < int(_difficulty.first_elite_wave):
		_elite_expected_count = 0.0
	_elite_planned_count = _sample_miniboss_quota(_elite_expected_count)
	_elite_spawned_count = 0
	_elite_spawn_schedule.clear()
	var duration := float(current_wave.get("duration_seconds", 0))
	# Reserve enough time for the warning to finish before the halfway mark.
	_elite_spawn_deadline = maxf(0.0, duration * minf(50.0, float(_elite_profile.get("spawn_window_percent", 50))) / 100.0 - float(_elite_profile.get("spawn_warning_ms", 750)) / 1000.0)
	var first := minf(float(_elite_profile.get("spawn_first_ms", 5000)) / 1000.0, _elite_spawn_deadline * 0.5)
	for index in _elite_planned_count:
		_elite_spawn_schedule.append(first + (_elite_spawn_deadline - first) * float(index) / float(_elite_planned_count))


func calculate_miniboss_expected_count(wave_number: int, erosion: float) -> float:
	if wave_number <= 1:
		return 0.0
	var profile: Dictionary = DataRegistry.get_record("enemies", "enemy_elite_rusher").get("elite_profile", {})
	var cap := maxi(0, int(profile.get("quota_cap", 9)))
	var base := maxf(float(profile.get("minimum_quota", 1)), float(wave_number) / maxf(1.0, float(profile.get("expectation_wave_divisor", 8))))
	var erosion_ratio := clampf(erosion / maxf(1.0, float(profile.get("erosion_bonus_full_at", 100))), 0.0, 1.0)
	var bonus := erosion_ratio * maxf(0.0, float(profile.get("erosion_bonus_max_percent", 100))) / 100.0
	return minf(base * (1.0 + bonus), float(cap))


func _sample_miniboss_quota(expected_count: float) -> int:
	# Sample once at wave start: adjacent integers preserve E[N] without large spikes.
	var whole := floori(expected_count)
	var fraction := expected_count - float(whole)
	if fraction <= 0.0:
		return whole
	return whole + (1 if _elite_quota_rng.randf() < fraction else 0)


func _is_elite_spawn_due() -> bool:
	var elapsed := float(current_wave.get("duration_seconds", 0)) - wave_time_left
	if elapsed >= _elite_spawn_deadline:
		_elite_spawn_schedule.clear()
		return false
	return not _elite_spawn_schedule.is_empty() and elapsed >= _elite_spawn_schedule[0]


func get_miniboss_spawn_snapshot() -> Dictionary:
	return {"expected": _elite_expected_count, "planned": _elite_planned_count, "spawned": _elite_spawned_count, "erosion": _elite_erosion_snapshot, "spawn_deadline": _elite_spawn_deadline, "schedule": _elite_spawn_schedule.duplicate(),
		"challenge_planned": _challenge_elite_planned, "challenge_spawned": _challenge_elite_spawned, "challenge_schedule": _challenge_elite_schedule.duplicate()}


func _on_relic_choice_collected(reward_id: String) -> void:
	_pending_relic_choices[reward_id] = true
	relic_choice_requested.emit(reward_id)


func complete_relic_choice(reward_id: String, selected: bool) -> void:
	if not _pending_relic_choices.has(reward_id):
		return
	_pending_relic_choices.erase(reward_id)
	if selected:
		reward_snapshot.selected_relics += 1


func calculate_enemy_spawn_count(base_count: int) -> float:
	var spawn_rate_percent := player.get_stat("enemy_spawn_rate_percent") if player != null else 0.0
	var wave_multiplier := 1.0 + float(_difficulty.count_growth) * float(maxi(current_wave_index, 0)) / 100.0
	var scaled_count := maxi(0, int(ceil(float(maxi(base_count, 0)) * float(_difficulty.spawn_count) * wave_multiplier)))
	# A read-only expected count: only real scheduled batches consume the fraction.
	var erosion_multiplier := float(_wave_erosion_pressure.get("spawn_count_multiplier", 1.0))
	return StatDefinitions.calculate_enemy_spawn_count(scaled_count, spawn_rate_percent) * erosion_multiplier * int(_difficulty.spawn_count_multiplier)


func _take_enemy_spawn_count(base_count: int) -> int:
	# Two integer percentages multiply to ten-thousandths. Retain both bonuses
	# exactly (e.g. 1.33 * 1.01 = 1.3433) until the scheduled batch is consumed.
	# All groups share one wave's remainder. Bodies the population limit refuses
	# are owed by the caller through defer_spawn, not discarded.
	var units := roundi(calculate_enemy_spawn_count(base_count) * SPAWN_COUNT_PRECISION) + _enemy_spawn_remainder_units
	_enemy_spawn_remainder_units = units % SPAWN_COUNT_PRECISION
	return floori(float(units) / SPAWN_COUNT_PRECISION)


func calculate_spawn_interval(base_interval_ms: float) -> float:
	var wave_growth := float(_difficulty.interval_growth) * float(maxi(current_wave_index, 0)) / 100.0
	var density := BattleDifficulty.SPAWN_DENSITY_CURVE[clampi(current_wave_index, 0, BattleDifficulty.SPAWN_DENSITY_CURVE.size() - 1)]
	return maxf(MIN_SPAWN_INTERVAL_MS, maxf(base_interval_ms, 0.0) * float(_difficulty.spawn_interval) / (1.0 + wave_growth) / density)


func calculate_enemy_erosion_pressure(erosion: float) -> Dictionary:
	return EnemyWavePressure.calculate_erosion(erosion)


func get_enemy_erosion_snapshot() -> Dictionary:
	return _wave_erosion_pressure.duplicate(true)


func _build_erosion_enemy_modifiers() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var factors := {
		"max_hp": float(_wave_erosion_pressure.get("max_hp_multiplier", 1.0)),
		"armor": float(_wave_erosion_pressure.get("armor_multiplier", 1.0)),
		"melee_damage": float(_wave_erosion_pressure.get("damage_multiplier", 1.0)),
		"ranged_damage": float(_wave_erosion_pressure.get("damage_multiplier", 1.0)),
		"element_damage": float(_wave_erosion_pressure.get("damage_multiplier", 1.0)),
	}
	for stat in factors:
		if is_equal_approx(float(factors[stat]), 1.0):
			continue
		result.append({
			"id": "erosion_enemy_" + stat, "source_type": "erosion", "source_id": "wave_start",
			"target_scope": "enemy", "stat": stat, "operation": Modifier.OPERATION_MULTIPLY,
			"value": factors[stat], "duration": Modifier.PERMANENT_DURATION,
			"stack_rule": Modifier.STACK_RULE_UNIQUE,
		})
	return result


func _build_wave_enemy_modifiers(enemy_type: String = "normal") -> Array[Dictionary]:
	var modifiers: Array[Dictionary] = []
	var wave_step := float(maxi(current_wave_index, 0))
	var hp_multiplier := 1.0 + float(_difficulty.normal_hp_growth) * wave_step if enemy_type == "normal" else pow(1.0 + float(_difficulty.hp_growth), wave_step)
	if enemy_type in ["elite", "boss"]:
		hp_multiplier *= BattleDifficulty.EARLY_ELITE_HP_SCALE[clampi(current_wave_index, 0, BattleDifficulty.EARLY_ELITE_HP_SCALE.size() - 1)]
	modifiers.append(_build_wave_modifier("max_hp", Modifier.OPERATION_MULTIPLY, hp_multiplier))
	# Opening waves ramp damage back to its unchanged late-game value.
	var early_damage := BattleDifficulty.early_damage_scale(current_wave_index)
	for stat in ["melee_damage", "ranged_damage", "element_damage"]:
		modifiers.append(_build_wave_modifier(stat, Modifier.OPERATION_ADD_PERCENT, float(_difficulty.damage_growth) * wave_step))
		if early_damage < 1.0:
			var early := _build_wave_modifier(stat, Modifier.OPERATION_MULTIPLY, early_damage)
			early["id"] = "wave_%d_%s_early" % [current_wave_index + 1, stat]
			modifiers.append(early)
	modifiers.append(_build_wave_modifier("move_speed", Modifier.OPERATION_ADD_PERCENT, float(_difficulty.speed_growth) * wave_step))
	modifiers.append(_build_wave_modifier("armor", Modifier.OPERATION_ADD_FLAT, float(_difficulty.armor_growth) * wave_step))
	return modifiers


func _build_wave_modifier(stat_id: String, operation: String, value: float) -> Dictionary:
	var source_id := str(current_wave.get("id", ""))
	if source_id.is_empty():
		source_id = "wave_%d" % (current_wave_index + 1)
	return {
		"id": "wave_%d_%s" % [current_wave_index + 1, stat_id],
		"source_type": "wave",
		"source_id": source_id,
		"target_scope": "enemy",
		"stat": stat_id,
		"operation": operation,
		"value": value,
		"duration": Modifier.PERMANENT_DURATION,
		"stack_rule": Modifier.STACK_RULE_UNIQUE,
	}


func get_random_spawn_position(cluster_angle: float = NAN) -> Vector2:
	var profiled := FrameProfiler.begin()
	var origin := player.global_position if player != null else Vector2.ZERO
	var fallback := origin
	var best_clearance := -1.0
	var enemies := get_tree().get_nodes_in_group("enemies")
	for attempt in range(SPAWN_POSITION_ATTEMPTS):
		var angle := randf() * TAU if is_nan(cluster_angle) else cluster_angle + randf_range(-SPAWN_CLUSTER_HALF_ANGLE, SPAWN_CLUSTER_HALF_ANGLE)
		var distance := randf_range(SPAWN_MIN_DISTANCE, SPAWN_MAX_DISTANCE)
		var candidate := origin + Vector2.RIGHT.rotated(angle) * distance
		var clearance := _get_spawn_clearance_squared(candidate, enemies)
		if clearance > best_clearance:
			fallback = candidate
			best_clearance = clearance
		if clearance >= SPAWN_SEPARATION_DISTANCE * SPAWN_SEPARATION_DISTANCE:
			break
	# Crowding may relax spacing, but never the annulus or the batch's sector.
	FrameProfiler.finish(&"spawn_placement", profiled)
	return fallback


func _find_clear_spawn_position(enemy: EnemyController, cluster_angle: float) -> Vector2:
	var body := enemy.get_node_or_null("CollisionShape2D") as CollisionShape2D
	var world_root := enemy_root as Node2D
	if body == null or body.shape == null or body.disabled or world_root == null:
		return get_random_spawn_position(cluster_angle)
	var started := FrameProfiler.begin()
	var query := PhysicsShapeQueryParameters2D.new()
	query.shape = body.shape
	query.margin = enemy.safe_margin
	query.collision_mask = (1 << (EnemyController.ENEMY_BODY_LAYER - 1)) \
		| BattleTerrainObstacle.SCENERY_MASK | BattleTerrainObstacle.TERRAIN_MASK
	var root_transform := world_root.global_transform * enemy.transform
	var space := world_root.get_world_2d().direct_space_state
	var origin := player.global_position if player != null else Vector2.ZERO
	# Nodes added this frame are not guaranteed to appear in a physics query yet.
	var other_bodies: Array[CollisionShape2D] = []
	var other_bounds: Array[Rect2] = []
	for node in EnemyRegistry.get_registered_enemies():
		if not is_instance_valid(node) or node.get_viewport() != world_root.get_viewport(): continue
		var body_shape := node.get_node_or_null("CollisionShape2D") as CollisionShape2D
		if body_shape == null or body_shape.shape == null or body_shape.disabled: continue
		other_bodies.append(body_shape)
		other_bounds.append(body_shape.global_transform * body_shape.shape.get_rect())
	var terrain_bounds: Array[Rect2] = []
	for obstacle in BattleTerrainObstacle.active:
		if not is_instance_valid(obstacle) or obstacle.collision_layer == 0 or obstacle.get_viewport() != world_root.get_viewport(): continue
		terrain_bounds.append(obstacle.global_transform * obstacle.footprint)
	# Prefer the batch's sector. If it fills up, search the rest of the annulus.
	var attempts := SPAWN_POSITION_ATTEMPTS if is_nan(cluster_angle) else 2 * SPAWN_POSITION_ATTEMPTS
	for attempt in attempts:
		var in_sector := not is_nan(cluster_angle) and attempt < SPAWN_POSITION_ATTEMPTS
		var angle := cluster_angle + randf_range(-SPAWN_CLUSTER_HALF_ANGLE, SPAWN_CLUSTER_HALF_ANGLE) if in_sector else randf() * TAU
		var candidate := origin + Vector2.RIGHT.rotated(angle) * randf_range(SPAWN_MIN_DISTANCE, SPAWN_MAX_DISTANCE)
		root_transform.origin = candidate
		query.transform = root_transform * body.transform
		var bounds := (query.transform * body.shape.get_rect()).grow(enemy.safe_margin)
		if _spawn_overlaps(bounds, query, other_bodies, other_bounds, terrain_bounds): continue
		if space.intersect_shape(query, 1).is_empty():
			FrameProfiler.finish(&"spawn_placement", started)
			return candidate
	FrameProfiler.finish(&"spawn_placement", started)
	return Vector2.INF


func _spawn_overlaps(bounds: Rect2, query: PhysicsShapeQueryParameters2D, bodies: Array[CollisionShape2D],
		body_bounds: Array[Rect2], terrain_bounds: Array[Rect2]) -> bool:
	for index in bodies.size():
		var body := bodies[index]
		if bounds.intersects(body_bounds[index]) and query.shape.collide(query.transform, body.shape, body.global_transform):
			return true
	for terrain in terrain_bounds:
		if bounds.intersects(terrain): return true
	return false


func _spawn_bearing(position: Vector2) -> float:
	var origin := player.global_position if player != null else Vector2.ZERO
	return (position - origin).angle()


func _get_batch_spawn_position(batch_positions: Array[Vector2]) -> Vector2:
	var origin := player.global_position if player != null else Vector2.ZERO
	var angle := NAN if batch_positions.is_empty() else (batch_positions[0] - origin).angle()
	var position := get_random_spawn_position(angle)
	batch_positions.append(position)
	return position


func _get_spawn_clearance_squared(candidate: Vector2, enemies: Variant = null) -> float:
	var nearest := INF
	var crowd: Array[Node] = get_tree().get_nodes_in_group("enemies") if enemies == null else enemies
	for node in crowd:
		var enemy := node as Node2D
		if enemy == null or not enemy.is_inside_tree():
			continue
		nearest = minf(nearest, candidate.distance_squared_to(enemy.global_position))
	return nearest


func _on_enemy_died(enemy: EnemyController, drop_table_id: String, death_position: Vector2) -> void:
	if not is_instance_valid(enemy) or not run_statistics.record_kill(enemy.get_instance_id(), enemy.enemy_id): return
	FrameProfiler.count_frame_event(&"enemies_killed")
	if enemy.get_instance_id() == int(wave_challenges.active.get("target_instance", -1)):
		wave_challenges.resolve_debt_target(current_wave_index + 1, true, goblin_loans, finance_system)
	if player == null or not player.is_alive(): return
	if running and not bool(GameGlobal.get_runtime_flag("battle_runtime_paused", false)):
		enemy_pressure.record_kill(enemy.get_instance_id())
		wave_challenges.record_enemy_death(enemy.get_instance_id())
	if running and DataRegistry.has_record("enemies", enemy.enemy_id) and not bool(enemy.get_meta("exclude_reward_progress", false)) and not (enemy.enemy_data.get("tags", []) as Array).has("summoned"):
		_augmentation_valid_kills += 1
	var reward_table := "drop_basic_enemy" if bool(enemy.get_meta("evacuation_hunter",false)) else drop_table_id
	var actions := drop_reward_system.build_drop_actions(reward_table, player)
	var tip_tray_amount := finance_system.roll_enemy_kill_bonus_drops() if finance_system != null else 0
	if tip_tray_amount > 0:
		actions.append({"type": "exp_orb", "amount": tip_tray_amount})
	# Night decay is applied when the orb is collected, not when it drops.
	_queue_drop_actions(actions, death_position)

func _spawn_tip_tray_drop(amount: int, drop_position: Vector2) -> void:
	if amount <= 0 or pickup_root == null or player == null or run_statistics.frozen or not player.is_alive():
		return
	drop_reward_system.spawn_exp_orb(amount, drop_position, pickup_root, player, reward_snapshot, Callable(self, "_on_exp_orb_collected"))


func _flush_pending_reward_batches() -> void:
	_drain_reward_batches(true)


func _queue_drop_actions(actions: Array[Dictionary], drop_position: Vector2) -> void:
	var prepared: Array[Dictionary] = []
	for action in actions:
		var recipe := drop_reward_system.prepare_action(action, pickup_root, player)
		if not recipe.is_empty(): prepared.append(recipe)
	if not prepared.is_empty():
		_pending_reward_batches.append({"actions": prepared, "position": drop_position, "born": _reward_clock})


func _process_pending_rewards(delta: float) -> void:
	if bool(GameGlobal.get_runtime_flag("battle_runtime_paused", false)) or get_tree().paused:
		return
	if not is_instance_valid(player) or not player.is_alive() or run_statistics.frozen: return
	_reward_clock += maxf(delta, 0.0)
	_drain_reward_batches(false)


func _drain_reward_batches(flush_all: bool) -> void:
	var started := Time.get_ticks_usec()
	var spawned := 0
	while _pending_reward_cursor < _pending_reward_batches.size():
		var batch := _pending_reward_batches[_pending_reward_cursor]
		var actions: Array = batch.actions
		while _pending_reward_action < actions.size():
			var action: Dictionary = actions[_pending_reward_action]
			_pending_reward_action += 1
			action.pending_age = maxf(0.0, _reward_clock - float(batch.get("born", _reward_clock)))
			_spawn_drop_actions([action], batch.position)
			spawned += 1
			if not flush_all and (spawned >= REWARD_SPAWNS_PER_FRAME or Time.get_ticks_usec() - started >= REWARD_SPAWN_BUDGET_USEC):
				return
		_pending_reward_cursor += 1
		_pending_reward_action = 0
	_pending_reward_batches.clear()
	_pending_reward_cursor = 0
	_pending_reward_action = 0


func _spawn_drop_actions(actions: Array[Dictionary], drop_position: Vector2) -> void:
	if pickup_root == null or player == null or run_statistics.frozen or not player.is_alive():
		return
	for action in actions:
		drop_reward_system.spawn_action(
			action,
			drop_position,
			pickup_root,
			player,
			reward_snapshot,
			Callable(self, "_on_exp_orb_collected"),
			Callable(self, "_on_health_pack_collected")
		)


func _on_exp_orb_collected(orb: ExpOrb, exp_amount: int, gold_amount: int) -> void:
	if player == null or not player.is_alive() or run_statistics.frozen: return
	var exp_out := exp_amount
	var gold_out := gold_amount
	if is_instance_valid(evacuation):
		var decayed: Vector2i = evacuation.decay_exp_orb(exp_amount, gold_amount)
		exp_out = decayed.x
		gold_out = decayed.y
	var paid_gold := int(roundi(float(gold_out) * orb.gold_multiplier))
	reward_snapshot.record_exp_collection(exp_out, paid_gold)
	if _bunker_absorbing:
		# Experience is credited immediately; the bunker holds the gold until the
		# whole absorb is finished, then takes its flat cut from the batch total.
		_bunker_absorbed_raw_gold += paid_gold
		if exp_out > 0: add_exp_and_gold(exp_out, 0.0, false)
	else:
		add_exp_and_gold(exp_out, float(paid_gold), false)


func _on_health_pack_collected(_pickup: HealthPack, heal_amount: int) -> void:
	reward_snapshot.record_health_collection(heal_amount)


func _apply_percent_bonus(base_amount: int, stat_id: String) -> int:
	if base_amount <= 0:
		return 0
	var bonus := player.get_stat(stat_id) if player != null else StatDefinitions.get_default_value(stat_id)
	var accumulated := float(base_amount) * maxf(0.0, 1.0 + bonus / 100.0) + float(_reward_remainders.get(stat_id, 0.0))
	var whole_amount := floori(accumulated + 0.00000001)
	_reward_remainders[stat_id] = maxf(0.0, accumulated - float(whole_amount))
	return whole_amount


func _process_level_ups() -> void:
	while current_exp >= get_required_exp_for_next_level():
		current_exp -= get_required_exp_for_next_level()
		player_level += 1
		if player != null:
			player.set_run_level(player_level)
		reward_snapshot.record_level_up()
		shared_reward_shop_requested.emit(player_level)


func prepare_enemy_scene(enemy_data: Dictionary) -> bool:
	# Keep only the resource; spawning still creates/initializes the live enemy.
	return _load_enemy_scene(enemy_data) != null


func _load_enemy_scene(enemy_data: Dictionary) -> PackedScene:
	var scene_path := str(enemy_data.get("scene", ""))
	if scene_path.is_empty():
		return null
	if enemy_scene_cache.has(scene_path):
		return enemy_scene_cache[scene_path]
	var loaded_scene := load(scene_path) as PackedScene
	if loaded_scene != null:
		enemy_scene_cache[scene_path] = loaded_scene
	return loaded_scene


func get_reward_snapshot() -> Dictionary:
	var snapshot := reward_snapshot.to_dictionary()
	snapshot["elite_relics_dropped"] = drop_reward_system.get_elite_relics_dropped_this_wave()
	snapshot.merge(drop_reward_system.get_augmentation_snapshot())
	return snapshot
