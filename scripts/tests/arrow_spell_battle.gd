extends Node
## 木弓程序化法术系统在主流程中的接入验证。
## 走正式流程：game_root → 角色选择/确认 → battle_root(WaveManager) → WeaponLoadout →
## 快捷附魔工坊装配 → 自动施法(ProgramWeaponCasting) → 木箭命中/射程耗尽 → 伤害结算。

const BOW_ID := "weapon_void_blade"
const TARGET_SCENE := preload("res://scenes/enemy/mutated_grub.tscn")
const BOW_RANGE := 480.0

var failures := 0
var checks := 0
var game: GameRoot
var flow: MainFlowCoordinator
var battle: BattleRoot
var player: PlayerController
var loadout: WeaponLoadout
var manager: WaveManager
var bow: WeaponInstance


func _ready() -> void:
	CampProgression.begin_transient_session()
	_run.call_deferred()
	_watchdog.call_deferred()


func _watchdog() -> void:
	await get_tree().create_timer(120).timeout
	push_error("ARROW_SPELL_BATTLE_TIMEOUT")
	get_tree().quit(99)


func _frames(count: int = 3) -> void:
	for index in count:
		await get_tree().process_frame


func _check(ok: bool, label: String) -> void:
	checks += 1
	if ok:
		print("PASS ", label)
	else:
		failures += 1
		push_error("ARROW_SPELL_BATTLE: " + label)


func _run() -> void:
	CombatSettings.set_option("keyboard_movement", false, false)
	CombatSettings.set_option("quick_cast", false, false)
	game = load("res://scenes/core/game_root.tscn").instantiate() as GameRoot
	get_tree().root.add_child(game)
	get_tree().current_scene = game
	await _frames(12)
	flow = game.get_main_flow_coordinator()
	flow.enter_battle_selection("character_void_hunter", [BOW_ID])
	await _frames(2)
	_check(flow.confirm_character_selection(), "主流程开始战斗")
	await _frames(8)
	battle = (game.get_node("SceneDirector") as GameSceneDirector).battle_root as BattleRoot
	_check(battle != null, "主流程创建 battle_root")
	if battle == null:
		_finish()
		return
	player = battle.player
	loadout = battle.loadout
	manager = battle.wave_manager
	if not OS.get_cmdline_user_args().has("--verify-program-battle"):
		return
	manager.set_process(false)
	manager.clear_enemies()
	for enemy in EnemyRegistry.get_registered_enemies().duplicate():
		enemy.free()
	player.set_physics_process(false)
	battle.set_process(false)
	_verify_bow_and_attachment()
	if failures == 0:
		await _verify_casting()
	_finish()


func _finish() -> void:
	print("ARROW_SPELL_BATTLE checks=%d failures=%d" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)


func _verify_bow_and_attachment() -> void:
	player.modifier_stack.set_base_stat("ranged_damage", 0)
	player.modifier_stack.set_base_stat("damage_percent", 0)
	player.modifier_stack.set_base_stat("crit_chance", 0)
	bow = loadout.get_weapon_instance(BOW_ID)
	_check(bow != null and bow.is_program_weapon(), "主流程装备程序化木弓 (ProgramWoodenBow)")
	if bow == null:
		return
	bow.runtime_stats.crit_chance = 0
	var starter := bow.get_attached_item_instances()
	_check(starter.size() == 1 and str(starter[0].get("base_item_id", "")) == "chain_lightning", "初心者木弓开局自带闪电链")
	if not starter.is_empty():
		loadout.detach_item_from_weapon(BOW_ID, str(starter[0].get("item_instance_id", "")))
	_check(loadout.active_combat_enabled, "主流程启用主动战斗调度")
	_check(bow.get_attachment_slot_count() == 3, "木弓基础槽位 3")
	_check(is_equal_approx(bow.get_active_cooldown_seconds(), 2.5), "4 号表冷却 2.50s")
	_check(is_equal_approx(bow.get_attack_range(), BOW_RANGE), "4 号表攻击距离 480")
	_check(is_equal_approx(bow.get_projectile_speed(), 800.0), "4 号表弹速 800")
	_check(is_equal_approx(bow.get_spread_angle(), 12.0), "4 号表散射 12°")
	_check(is_equal_approx(bow.get_stat("ranged_damage"), 12.0), "4 号表基础伤害 12")
	_check(bow.get_load_cost() == 20, "4 号表负载 20")

	CampProgression.set_camp_currency(10000)
	CampProgression.purchase_upgrade("camp_upgrade_quick_shop")
	_check(flow.request_quick_enchantment(), "主流程打开快捷附魔")
	_check(flow.current_state == MainFlowCoordinator.STATE_QUICK_ENCHANTMENT, "进入快捷附魔状态")
	var crit := player.item_inventory.add_item_from_base("spell_crit", "test")
	var lightning := player.item_inventory.add_item_from_base("chain_lightning", "test")
	var echo := player.item_inventory.add_item_from_base("terminal_echo", "test")
	_check(not crit.is_empty() and bool(crit.get("program_card", false)) and int(crit.load_cost) == 2, "蓄势由配置生成并标记为程序卡")
	_check(not lightning.is_empty() and bool(lightning.get("program_card", false)) and int(lightning.load_cost) == 3, "闪电链由配置生成并标记为程序卡")
	_check(not echo.is_empty() and bool(echo.get("program_card", false)) and int(echo.load_cost) == 2, "终局回响由配置生成并标记为程序卡")
	var rejected := flow.submit_enchantment_operation("attach", BOW_ID, str(echo.item_instance_id))
	_check(not rejected.success and rejected.reason == "incompatible_enchantment", "仅装配终局回响被工坊拒绝")
	_check(flow.submit_enchantment_operation("attach", BOW_ID, str(crit.item_instance_id)).success, "工坊装配蓄势")
	_check(flow.submit_enchantment_operation("attach", BOW_ID, str(lightning.item_instance_id)).success, "工坊装配闪电链")
	_check(flow.submit_enchantment_operation("attach", BOW_ID, str(echo.item_instance_id)).success, "工坊装配终局回响")
	_check(bow.get_attached_item_instances().size() == 3, "三张牌装入三个槽位")
	_check(bow.plan != null and bow.plan.has_lightning() and bow.plan._critical and bow.plan._echo, "编译出 蓄势→闪电链→终局回响 的程序")
	_check(is_equal_approx(bow.get_load_cost(), 27.0), "负载 20 + 2 + 3 + 2 = 27")
	flow.close_quick_enchantment()
	_check(flow.current_state == MainFlowCoordinator.STATE_WAVE_COMBAT and not bool(GameGlobal.get_runtime_flag("battle_runtime_paused", false)), "关闭快捷附魔回到战斗")
	# 记录条目 id 供后续场景切换使用
	set_meta("crit_id", str(crit.item_instance_id))
	set_meta("lightning_id", str(lightning.item_instance_id))
	set_meta("echo_id", str(echo.item_instance_id))


func _verify_casting() -> void:
	var origin := player.global_position
	var a := _spawn_target(origin + Vector2(130, 0))
	var b := _spawn_target(origin + Vector2(130, 300))
	var c := _spawn_target(origin + Vector2(130, 600))
	if a == null or b == null or c == null:
		_check(false, "创建三个固定目标")
		return
	await get_tree().physics_frame
	var crit_id := str(get_meta("crit_id"))
	var echo_id := str(get_meta("echo_id"))

	# A. 完整程序：命中 A，闪电链到 B；终局回响从 B 再次链出。出手后卸下终局回响，飞行中的箭应保留出手时的计划。
	_reset_targets(a, b, c)
	loadout.get_weapon_cast_state(bow).remaining = 0.0
	loadout.tick(0.0)
	loadout.detach_item_from_weapon(BOW_ID, echo_id)
	await _wait_arrows_done()
	var da := 1000 - a.current_hp
	var db := 1000 - b.current_hp
	var dc := 1000 - c.current_hp
	_check(db == 20 and ((da == 22 and dc == 10) or (da == 32 and dc == 0)), "完整程序：法术暴击闪电链 + 终局回响，且飞行快照保留旧计划 (A=%d B=%d C=%d)" % [da, db, dc])

	# B. 蓄势→闪电链：仅闪电链暴击，基础箭不暴击。
	_reset_targets(a, b, c)
	await _cast_once()
	_check([1000 - a.current_hp, 1000 - b.current_hp, 1000 - c.current_hp] == [22, 10, 0], "蓄势修饰闪电链（暴击）")

	# C. 仅有闪电链：基础箭 12 + 5，链到 B 5。
	loadout.detach_item_from_weapon(BOW_ID, crit_id)
	_reset_targets(a, b, c)
	await _cast_once()
	_check([1000 - a.current_hp, 1000 - b.current_hp, 1000 - c.current_hp] == [17, 5, 0], "单独闪电链：30%～50% 范围默认取中值 40%")

	# D. 链接距离边界：初始攻击距离恰好 480 有效，超出 1 无效。
	_reset_targets(a, b, c)
	b.global_position = a.global_position + Vector2(0, BOW_RANGE)
	await _cast_once()
	_check(a.current_hp == 983 and b.current_hp == 995, "恰好处于武器初始攻击距离的链接有效")
	_reset_targets(a, b, c)
	b.global_position = a.global_position + Vector2(0, BOW_RANGE + 1.0)
	await _cast_once()
	_check(a.current_hp == 988 and b.current_hp == 1000, "超出武器初始攻击距离的链接被拒绝")

	# E. 终局回响：射程耗尽时从最近敌人再次触发首个法术（独立调用 fire_at 走真实射程耗尽路径）。
	loadout.attach_item_to_weapon(BOW_ID, echo_id)
	_reset_targets(a, b, c)
	a.global_position = origin + Vector2(530, 80)
	b.global_position = origin + Vector2(530, 200)
	c.global_position = origin + Vector2(530, 700)
	var random := RandomNumberGenerator.new()
	random.seed = 7
	var arrow: Node2D = bow.fire_at(loadout.get_visual_root(), origin + Vector2(BOW_RANGE, 0), random)
	_check(arrow != null, "木弓发射木箭载体")
	await _wait_arrows_done()
	_check(a.current_hp == 995 and b.current_hp == 995 and c.current_hp == 1000, "射程耗尽触发终局回响：最近敌人 A 与链接目标 B 各受 5")

	# F. 取消的箭不触发回响。
	_reset_targets(a, b, c)
	var cancelled_arrow: Node2D = bow.fire_at(loadout.get_visual_root(), origin + Vector2(BOW_RANGE, 0), random)
	_check(cancelled_arrow != null and cancelled_arrow.has_method("cancel"), "木箭可被取消")
	cancelled_arrow.cancel()
	await _wait_arrows_done()
	_check(a.current_hp == 1000 and b.current_hp == 1000, "取消的箭不触发终局回响")

	# G. 尾部悬空的修饰落到默认基础攻击：闪电链→蓄势 时基础箭必定暴击。
	_reset_targets(a, b, c)
	loadout.detach_item_from_weapon(BOW_ID, echo_id)
	loadout.attach_item_to_weapon(BOW_ID, crit_id)
	_check(bow.plan != null and bow.plan.has_basic_crit() and not bow.plan._critical, "蓄势位于末尾时修饰基础攻击")
	_reset_targets(a, b, c)
	await _cast_once()
	_check([1000 - a.current_hp, 1000 - b.current_hp, 1000 - c.current_hp] == [23, 5, 0], "末尾蓄势令基础箭暴击：18 + 5")

	# H. 换序只影响下一次出手：移回首位后闪电链重新吃到蓄势。
	_check(bow.move_attachment_instance(crit_id, 0), "蓄势移到首位")
	_check(bow.plan != null and bow.plan._critical and not bow.plan.has_basic_crit(), "换序后重新编译计划")
	_reset_targets(a, b, c)
	await _cast_once()
	_check([1000 - a.current_hp, 1000 - b.current_hp, 1000 - c.current_hp] == [22, 10, 0], "换序后下一次出手读取新计划")

	# 程序化木弓的冷却状态由 ProgramWeaponCasting 推进，与 HUD 共用。
	var cast_state := loadout.get_weapon_cast_state(bow)
	_check(is_equal_approx(float(cast_state.total), 2.5) and float(cast_state.remaining) > 0.0, "程序化木弓出手后进入 2.5s 冷却状态")
	a.free()
	b.free()
	c.free()


func _reset_targets(a: EnemyController, b: EnemyController, c: EnemyController) -> void:
	var origin := player.global_position
	a.global_position = origin + Vector2(130, 0)
	b.global_position = origin + Vector2(130, 300)
	c.global_position = origin + Vector2(130, 600)
	a.current_hp = 1000
	b.current_hp = 1000
	c.current_hp = 1000


func _cast_once() -> void:
	loadout.get_weapon_cast_state(bow).remaining = 0.0
	loadout.tick(0.0)
	await _wait_arrows_done()


func _wait_arrows_done() -> void:
	for frame in 120:
		await get_tree().physics_frame
		if _active_arrows().is_empty():
			return
	push_error("ARROW_SPELL_BATTLE: arrow did not finish")


func _active_arrows() -> Array:
	var result := []
	var root: Node = loadout.get_visual_root()
	for child in root.get_children():
		var script: Script = child.get_script() as Script
		if script == null or not script.resource_path.ends_with("program_wooden_arrow.gd"):
			continue
		if bool(child.get("active")):
			result.append(child)
	return result


func _spawn_target(point: Vector2) -> EnemyController:
	var enemy := TARGET_SCENE.instantiate() as EnemyController
	enemy.auto_initialize_on_ready = false
	var root := battle.enemy_root
	enemy.position = root.to_local(point)
	root.add_child(enemy)
	if not enemy.initialize("enemy_mutated_grub", battle.player):
		enemy.queue_free()
		return null
	enemy.set_physics_process(false)
	enemy.current_hp = 1000
	return enemy
