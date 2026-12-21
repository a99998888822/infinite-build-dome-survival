extends RefCounted
class_name ProgramWeaponCasting
## 程序化武器的自动施法与冷却状态：冷却表与 HUD 共用，这里负责推进冷却，
## 并在冷却结束时按规则索敌、生成施法随机流并发射载体。

var random := RandomNumberGenerator.new()
var states: Dictionary = {}


func _init() -> void:
	random.randomize()


func state_for(weapon: WeaponInstance) -> Dictionary:
	if not states.has(weapon.instance_id):
		states[weapon.instance_id] = {"executing": false, "remaining": 0.0, "total": 0.0, "tail": 0.0, "body": null, "feedback_pending": false}
	return states[weapon.instance_id]


func tick(loadout: WeaponLoadout, delta: float) -> void:
	if bool(GameGlobal.get_runtime_flag("battle_runtime_paused", false)):
		return
	var can_fire := loadout.active_combat_enabled and str(GameGlobal.get_runtime_flag("main_flow_state", "")) in [MainFlowCoordinator.STATE_WAVE_COMBAT, MainFlowCoordinator.STATE_FREE_COMBAT]
	for weapon in loadout.weapon_instances:
		if not weapon.is_program_weapon():
			continue
		var state := state_for(weapon)
		if float(state.remaining) > 0.0:
			state.remaining = maxf(0.0, float(state.remaining) - delta)
		if float(state.remaining) <= 0.0:
			if bool(state.get("feedback_pending", false)):
				state.feedback_pending = false
				weapon.cooldown_ready_changed.emit(true)
			if can_fire:
				try_fire(loadout, weapon)


func try_fire(loadout: WeaponLoadout, weapon: WeaponInstance) -> bool:
	if not is_instance_valid(loadout.owner_player) or not loadout.owner_player.alive:
		return false
	if bool(GameGlobal.get_runtime_flag("battle_runtime_paused", false)):
		return false
	if not loadout.weapon_instances.has(weapon):
		return false
	var bow: Variant = weapon
	var bow_plan: Variant = bow.get("plan")
	if bow_plan == null or not str(bow_plan.issue).is_empty():
		return false
	var state := state_for(weapon)
	if float(state.remaining) > 0.0:
		return false
	var target := nearest_target(bow)
	if target == null:
		return false
	var cast_random := RandomNumberGenerator.new()
	cast_random.seed = random.randi()
	var aim_point: Vector2 = bow.get_auto_target_position(target)
	var parent := loadout.get_visual_root()
	var shot_count := maxi(1, int(bow.get_stat("projectile_count")))
	var fired := 0
	for _index in shot_count:
		if bow.fire_at(parent, aim_point, cast_random) != null:
			fired += 1
	if fired == 0:
		return false
	var origin: Vector2 = bow.get_attack_origin()
	var aim: Vector2 = origin.direction_to(aim_point)
	if aim.is_zero_approx():
		aim = loadout.owner_player.last_move_direction
	state.total = bow.get_active_cooldown_seconds()
	state.remaining = state.total
	state.feedback_pending = true
	bow.cooldown_ready_changed.emit(false)
	loadout.weapon_fired.emit(bow.weapon_id, fired)
	loadout.owner_player.play_weapon_action(bow.weapon_id, null, 0.0, aim)
	return true


static func nearest_target(weapon: WeaponInstance) -> EnemyController:
	var origin := weapon.get_attack_origin()
	var radius := weapon.get_base_attack_range()
	var best: EnemyController
	var best_distance := INF
	for node in EnemyRegistry.get_registered_enemies():
		var enemy := node as EnemyController
		if enemy == null or not is_instance_valid(enemy) or not enemy.is_inside_tree() or not enemy.is_alive():
			continue
		if enemy is EliteRusher and enemy.skill_state == "spawn":
			continue
		var distance := origin.distance_squared_to(enemy.global_position)
		if distance > radius * radius or distance >= best_distance:
			continue
		best = enemy
		best_distance = distance
	return best
