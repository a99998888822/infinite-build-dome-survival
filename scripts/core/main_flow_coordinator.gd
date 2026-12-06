extends Node
class_name MainFlowCoordinator

signal mode_changed(previous_mode: String, current_mode: String)
signal state_changed(previous_state: String, current_state: String)
signal modal_requested(modal_state: String, payload: Dictionary)
signal modal_closed(modal_state: String)
signal interest_notice_requested(payload: Dictionary)
signal battle_result_changed(victory: bool, summary: Dictionary)
signal flow_reset
signal preparation_changed(payload: Dictionary)

var _economy_refresh_queued := false
var _battle_runtime_pause_requested := false

const MODE_BOOT: String = "boot"
const MODE_BATTLE: String = "battle"
const MODE_CAMP: String = "camp"
const MODE_TALENTS: String = "talents"

const STATE_START_PAGE: String = "start_page"
const STATE_CHARACTER_SELECT: String = "character_select"
const STATE_BATTLE_PREPARE: String = "battle_prepare"
const STATE_WAVE_COMBAT: String = "wave_combat"
const STATE_SHARED_REWARD_SHOP_POPUP: String = "shared_reward_shop_popup"
const STATE_WAVE_END_ABSORB: String = "wave_end_absorb"
const STATE_BUNKER_SETTLEMENT: String = "bunker_settlement"
const STATE_INTEREST_SETTLEMENT: String = "interest_settlement"
const STATE_SHOP_POPUP: String = "shop_popup"
const STATE_ESC_OVERLAY: String = "esc_overlay"
const STATE_BATTLE_UTILITY: String = "battle_utility"
const STATE_COMBAT_GUIDE: String = "combat_guide"
const STATE_FINANCE_POPUP: String = "finance_popup"
const STATE_QUICK_ENCHANTMENT: String = "quick_enchantment"
const STATE_WAVE_CHALLENGE: String = "wave_challenge"
const STATE_BATTLE_RESULT: String = "battle_result"
const STATE_CAMP_ENTRY: String = "camp_entry"
const STATE_TALENTS: String = "talents"
const BASE_SHOP_OFFER_COUNT: int = 3

var current_mode: String = MODE_BOOT
var current_state: String = STATE_START_PAGE
var current_wave_index: int = -1
var current_wave_id: String = ""
var current_wave_duration_seconds: int = 0
var current_character_id: String = ""
var current_start_weapon_ids: Array[String] = []
var current_outgame_modifiers: Array = []
var current_difficulty_id: String = BattleDifficulty.DEFAULT_ID
var current_battle_summary: Dictionary = {}
var current_victory: bool = false
var battle_resolved: bool = false
var _pending_death_run_id := ""

var _resume_state_after_modal: String = STATE_START_PAGE
var _quick_enchantment_return := STATE_WAVE_COMBAT
var _utility_resume_state: String = STATE_START_PAGE
var _utility_resume_paused: bool = false
var _utility_page: String = ""
var _first_guide_pending := false
var _guide_resume_state := STATE_BATTLE_PREPARE
var _guide_resume_paused := false
var _active_level_up_level: int = 0
var _pending_level_up_levels: Array[int] = []
var _pending_relic_choices: Array[String] = []
var _active_relic_choice: String = ""
var _relic_choice_selected: bool = false
var _weapon_upgrade_miss_count: int = 0
var _principal_weapon_upgrade_wave := -1
var _early_wave_weapon_offered: Dictionary = {}
var _wave_end_ready: bool = false
var _pending_interest_payload: Dictionary = {}
var _pending_finance_payload: Dictionary = {}
var _pending_wave_start_after_finance: bool = false
var _stat_preview: Dictionary = {}
var _active_shop_offer_ids: Array[String] = []
var _active_shop_offers: Dictionary = {}
var _wave_refresh_count: int = 0
var _total_refresh_count: int = 0
var _wave_free_shop_refresh_count: int = 0
var _total_free_shop_refresh_count: int = 0
var _shop_generation: int = 0
var _paid_purchase_count: int = 0
var _preparation_offers: Array = []
var _transaction_busy: bool = false
var _bulk_purchase_busy := false
var _trade_service := InventoryTradeService.new()

var _bound_player: PlayerController = null
var _bound_loadout: WeaponLoadout = null
var _bound_wave_manager: WaveManager = null
var _bound_camp_root: CampRoot = null


func _ready() -> void:
	reset_flow()


func reset_flow() -> void:
	_unbind_battle_context()
	_bound_camp_root = null
	current_character_id = ""
	current_start_weapon_ids.clear()
	current_outgame_modifiers.clear()
	current_difficulty_id = BattleDifficulty.DEFAULT_ID
	current_wave_index = -1
	current_wave_id = ""
	current_wave_duration_seconds = 0
	current_battle_summary.clear()
	current_victory = false
	battle_resolved = false
	_pending_death_run_id = ""
	_resume_state_after_modal = STATE_START_PAGE
	_utility_resume_state = STATE_START_PAGE
	_utility_resume_paused = false
	_utility_page = ""
	_first_guide_pending = false
	_guide_resume_state = STATE_BATTLE_PREPARE
	_guide_resume_paused = false
	_active_level_up_level = 0
	_pending_level_up_levels.clear()
	_pending_relic_choices.clear()
	_active_relic_choice = ""
	_relic_choice_selected = false
	_weapon_upgrade_miss_count = 0
	_principal_weapon_upgrade_wave = -1
	_early_wave_weapon_offered.clear()
	_wave_end_ready = false
	_pending_interest_payload.clear()
	_pending_finance_payload.clear()
	_pending_wave_start_after_finance = false
	_stat_preview.clear()
	_active_shop_offer_ids.clear()
	_active_shop_offers.clear()
	_wave_refresh_count = 0
	_total_refresh_count = 0
	_wave_free_shop_refresh_count = 0
	_total_free_shop_refresh_count = 0
	_paid_purchase_count = 0
	_preparation_offers.clear()
	_transaction_busy = false
	_set_battle_runtime_paused(false)
	_set_mode(MODE_BOOT)
	_set_state(STATE_START_PAGE)
	_sync_bgm_for_flow()
	flow_reset.emit()


func enter_start_page() -> void:
	reset_flow()


func enter_battle_selection(character_id: String = "", start_weapon_ids: Array[String] = [], outgame_modifiers: Array = [], difficulty_id: String = BattleDifficulty.DEFAULT_ID) -> void:
	current_character_id = _sanitize_text(character_id)
	current_start_weapon_ids = _sanitize_string_array(start_weapon_ids)
	current_outgame_modifiers = outgame_modifiers.duplicate(true)
	current_difficulty_id = BattleDifficulty.normalize(difficulty_id)
	_set_mode(MODE_BATTLE)
	_set_state(STATE_CHARACTER_SELECT)


func confirm_character_selection(defer_start: bool = false) -> bool:
	if not TapTapSession.require_login():
		return false
	if _bound_player == null or _bound_loadout == null:
		push_error("[MainFlowCoordinator] missing battle context before character confirm.")
		return false

	if current_character_id.is_empty():
		current_character_id = PlayerController.DEFAULT_CHARACTER_ID

	var character := DataRegistry.get_record("characters", current_character_id)
	if character.is_empty() or not character.get("enabled", true) or character.get("release_locked", false):
		return false

	var player_ok := _bound_player.initialize_from_character(current_character_id, current_outgame_modifiers, current_start_weapon_ids)
	var loadout_ok: bool = _bound_loadout.initialize(_bound_player, _bound_wave_manager.finance_system if _bound_wave_manager != null else null)
	if _bound_wave_manager != null:
		_bound_wave_manager.initialize(_bound_player, current_difficulty_id)

	if not player_ok or not loadout_ok:
		return false

	battle_resolved = false
	current_victory = false
	_pending_death_run_id = ""
	current_battle_summary.clear()
	_principal_weapon_upgrade_wave = -1
	_paid_purchase_count = 0
	_early_wave_weapon_offered.clear()
	_active_level_up_level = 0
	_pending_level_up_levels.clear()
	_wave_end_ready = false
	_set_mode(MODE_BATTLE)
	_set_state(STATE_BATTLE_PREPARE)
	if defer_start:
		_set_battle_runtime_paused(true)
		return true
	return start_confirmed_battle()


func start_confirmed_battle() -> bool:
	if not TapTapSession.require_login():
		return false
	if current_mode != MODE_BATTLE or current_state != STATE_BATTLE_PREPARE or _bound_player == null:
		return false
	_first_guide_pending = CombatSettings.should_show_combat_guide()
	if _first_guide_pending:
		_set_battle_runtime_paused(true)
		var opening_levels := CampProgression.get_run_start_level_bonus()
		if opening_levels > 0:
			for offset in opening_levels:
				request_shared_reward_shop_popup(2 + offset, "camp_start_level")
		else:
			_begin_combat_guide()
		return true
	var started := request_next_wave()
	if started and CampProgression != null and CampProgression.has_method("get_run_start_level_bonus"):
		for offset in CampProgression.get_run_start_level_bonus():
			request_shared_reward_shop_popup(2 + offset, "camp_start_level")
	return started


func bind_battle_context(player: PlayerController, loadout: WeaponLoadout, wave_manager: WaveManager = null) -> void:
	_unbind_battle_context()
	_bound_player = player
	_bound_loadout = loadout
	if _bound_loadout != null:
		_bound_loadout.weapon_attachment_changed.connect(_on_trade_attachment_changed)
		_bound_loadout.loadout_changed.connect(_on_trade_loadout_changed)
	if _bound_player != null:
		var player_callable := Callable(self, "_on_player_died")
		if not _bound_player.died.is_connected(player_callable):
			_bound_player.died.connect(player_callable)
		if not _bound_player.stats_changed.is_connected(_queue_economy_refresh):
			_bound_player.stats_changed.connect(_queue_economy_refresh)
	bind_wave_manager(wave_manager)


func bind_wave_manager(wave_manager: WaveManager) -> void:
	if _bound_wave_manager == wave_manager:
		return
	_unbind_wave_manager()
	_bound_wave_manager = wave_manager
	if _bound_wave_manager == null:
		return
	var wave_started_callable := Callable(self, "_on_wave_started")
	var wave_finished_callable := Callable(self, "_on_wave_finished")
	var wave_absorb_started_callable := Callable(self, "_on_wave_end_absorb_started")
	var shared_reward_callable := Callable(self, "_on_shared_reward_shop_requested")
	if not _bound_wave_manager.wave_started.is_connected(wave_started_callable):
		_bound_wave_manager.wave_started.connect(wave_started_callable)
	if not _bound_wave_manager.wave_finished.is_connected(wave_finished_callable):
		_bound_wave_manager.wave_finished.connect(wave_finished_callable)
	if not _bound_wave_manager.wave_end_absorb_started.is_connected(wave_absorb_started_callable):
		_bound_wave_manager.wave_end_absorb_started.connect(wave_absorb_started_callable)
	if not _bound_wave_manager.shared_reward_shop_requested.is_connected(shared_reward_callable):
		_bound_wave_manager.shared_reward_shop_requested.connect(shared_reward_callable)
	if not _bound_wave_manager.relic_choice_requested.is_connected(_on_relic_choice_requested):
		_bound_wave_manager.relic_choice_requested.connect(_on_relic_choice_requested)


func bind_camp_context(camp_root: CampRoot) -> void:
	_bound_camp_root = camp_root


func enter_camp_flow(camp_root: CampRoot = null) -> void:
	if camp_root != null:
		bind_camp_context(camp_root)
	_set_mode(MODE_CAMP)
	_set_state(STATE_CAMP_ENTRY)


func enter_talents_flow() -> void:
	_set_mode(MODE_TALENTS)
	_set_state(STATE_TALENTS)


func request_next_wave() -> bool:
	if _bound_wave_manager == null:
		return false
	if current_mode != MODE_BATTLE or battle_resolved:
		return false
	if current_state != STATE_BATTLE_PREPARE:
		return false
	if _first_guide_pending:
		return false
	var next_wave_number := _get_next_wave_number()
	if not _has_next_wave():
		return false
	if next_wave_number <= 1:
		_pending_wave_start_after_finance = true
		_pending_finance_payload.clear()
		return _start_prepared_wave()
	return _request_wave_end_finance()


func finish_current_wave() -> void:
	if _bound_wave_manager != null:
		_set_state(STATE_WAVE_END_ABSORB)
		_bound_wave_manager.finish_current_wave()


func request_shared_reward_shop_popup(level: int, source: String = "wave_manager") -> void:
	if current_mode != MODE_BATTLE or battle_resolved or level <= 0:
		return
	if current_state == STATE_WAVE_END_ABSORB or _final_kill_active():
		if not _pending_level_up_levels.has(level):
			_pending_level_up_levels.append(level)
		return
	if current_state == STATE_SHARED_REWARD_SHOP_POPUP:
		if level == _active_level_up_level:
			return
		if not _pending_level_up_levels.has(level):
			_pending_level_up_levels.append(level)
		return

	_active_level_up_level = level
	_resume_state_after_modal = STATE_SHOP_POPUP if _wave_end_ready else current_state
	_set_battle_runtime_paused(true)
	_set_state(STATE_SHARED_REWARD_SHOP_POPUP)
	modal_requested.emit(STATE_SHARED_REWARD_SHOP_POPUP, _build_shared_reward_shop_payload(level, source, false))


func close_shared_reward_shop_popup() -> void:
	if current_state != STATE_SHARED_REWARD_SHOP_POPUP:
		return
	if _active_relic_choice.is_empty():
		_restore_player_full_health()
	elif _bound_wave_manager != null:
		_bound_wave_manager.complete_relic_choice(_active_relic_choice, _relic_choice_selected)
	_active_relic_choice = ""
	_relic_choice_selected = false
	_active_shop_offers.clear()
	_active_shop_offer_ids.clear()
	modal_closed.emit(STATE_SHARED_REWARD_SHOP_POPUP)
	if not _pending_level_up_levels.is_empty():
		var next_level := int(_pending_level_up_levels.pop_front())
		_active_level_up_level = next_level
		modal_requested.emit(STATE_SHARED_REWARD_SHOP_POPUP, _build_shared_reward_shop_payload(next_level, "queued", true))
		return
	_active_level_up_level = 0
	if _open_next_relic_choice():
		return
	if _first_guide_pending:
		_set_state(STATE_BATTLE_PREPARE)
		_begin_combat_guide()
		return
	if _wave_end_ready:
		_set_battle_runtime_paused(false)
		_finish_wave_rewards()
	else:
		_set_state(_resume_state_after_modal)
		_set_battle_runtime_paused(false)


func _on_relic_choice_requested(reward_id: String) -> void:
	if current_mode != MODE_BATTLE or battle_resolved or reward_id.is_empty():
		return
	if reward_id == _active_relic_choice or _pending_relic_choices.has(reward_id):
		return
	_pending_relic_choices.append(reward_id)
	if _final_kill_active(): return
	if current_state in [STATE_WAVE_COMBAT, STATE_BATTLE_PREPARE] and not _transaction_busy:
		_resume_state_after_modal = current_state
		_open_next_relic_choice()


func _final_kill_active() -> bool:
	return is_instance_valid(_bound_wave_manager) and is_instance_valid(_bound_wave_manager.final_kill_sequence) and _bound_wave_manager.final_kill_sequence.active


func _open_next_relic_choice() -> bool:
	if _pending_relic_choices.is_empty() or battle_resolved:
		return false
	_active_relic_choice = _pending_relic_choices.pop_front()
	_relic_choice_selected = false
	_active_level_up_level = 0
	_set_battle_runtime_paused(true)
	_set_state(STATE_SHARED_REWARD_SHOP_POPUP)
	modal_requested.emit(STATE_SHARED_REWARD_SHOP_POPUP, _build_shared_reward_shop_payload(0, "miniboss_relic", true))
	return true


func _finish_wave_rewards() -> void:
	if not _has_next_wave():
		var gold := _bound_wave_manager.get_current_gold() if _bound_wave_manager != null else 0
		present_battle_result(true, {"reason": "all_waves_cleared", "gold": gold})
		return
	var bunker := _bound_wave_manager.get_bunker_tax_report() if _bound_wave_manager != null else {}
	if bunker.is_empty():
		_request_wave_end_finance()
		return
	_set_battle_runtime_paused(true)
	_set_state(STATE_BUNKER_SETTLEMENT)
	modal_requested.emit(STATE_BUNKER_SETTLEMENT, bunker)


func submit_finance_operation(action: String, amount: int) -> Dictionary:
	if is_loan_dialog_open(): return {"success":false,"reason":"loan_dialog_open"}
	if current_state != STATE_FINANCE_POPUP or _bound_wave_manager == null:
		return {"success": false, "reason": "finance_popup_not_active"}
	if _transaction_busy:
		return {"success": false, "reason": "transaction_busy"}
	if action not in ["deposit", "withdraw"]:
		return {"success": false, "reason": "invalid_action"}
	_transaction_busy = true
	var before := _bound_wave_manager.get_finance_popup_payload()
	var result := _bound_wave_manager.apply_finance_operation(action, amount)
	_transaction_busy = false
	result["source_balance_before"] = int(before.get("gold" if action == "deposit" else "principal", 0))
	if bool(result.get("success", false)): cancel_goblin_trade()
	_notify_preparation_changed()
	return result


func purchase_battle_specialization(token: String, choice_id: String) -> Dictionary:
	if is_loan_dialog_open(): return {"success": false, "reason": "loan_dialog_open"}
	if current_state != STATE_FINANCE_POPUP or _bound_wave_manager == null or battle_resolved or not _has_next_wave():
		return {"success": false, "reason": "specialization_expired"}
	if _transaction_busy: return {"success": false, "reason": "transaction_busy"}
	_transaction_busy = true
	var result := _bound_wave_manager.battle_specialization.purchase(token, choice_id, _bound_wave_manager.finance_system)
	_transaction_busy = false
	if bool(result.get("success", false)): clear_stat_preview()
	_notify_preparation_changed()
	return result


func close_finance_popup() -> void:
	if is_loan_dialog_open():
		dismiss_goblin_loan()
		return
	if current_state != STATE_FINANCE_POPUP or _transaction_busy:
		return
	clear_stat_preview()
	modal_closed.emit(STATE_FINANCE_POPUP)
	cancel_goblin_trade()
	if _bound_wave_manager != null and _has_next_wave():
		var challenges := _bound_wave_manager.wave_challenges
		var proposal := challenges.prepare(_get_next_wave_number(), WaveChallengeSystem.combat_snapshot(_bound_player, _bound_loadout),
			{"principal": _bound_wave_manager.finance_system.principal, "remaining_waves": DataRegistry.get_table("waves").size() - _get_next_wave_number() + 1,
			"debt_due": int(_bound_wave_manager.goblin_loans.debt.get("due", 0)), "debt_id": _bound_wave_manager.goblin_loans.debt_identity()})
		if not proposal.is_empty():
			_bound_wave_manager.run_statistics.show_advice("challenge", str(proposal.token), str(proposal.id))
			_set_battle_runtime_paused(true)
			_set_state(STATE_WAVE_CHALLENGE)
			modal_requested.emit(STATE_WAVE_CHALLENGE, proposal)
			return
	_pending_finance_payload.clear()
	_wave_end_ready = false
	if not _start_prepared_wave():
		_set_state(STATE_BATTLE_PREPARE)


func decide_wave_challenge(token: String, accepted: bool) -> bool:
	if current_state != STATE_WAVE_CHALLENGE or _transaction_busy or battle_resolved or not _has_next_wave() or _bound_wave_manager == null:
		return false
	_transaction_busy = true
	var success := _bound_wave_manager.wave_challenges.decide(token, accepted, _bound_player, _bound_wave_manager.finance_system, _bound_wave_manager.goblin_loans)
	_transaction_busy = false
	if not success: return false
	_bound_wave_manager.run_statistics.decide_advice("challenge", token, accepted)
	modal_closed.emit(STATE_WAVE_CHALLENGE)
	_pending_finance_payload.clear()
	_wave_end_ready = false
	if not _start_prepared_wave(): _set_state(STATE_BATTLE_PREPARE)
	return true


func return_from_wave_challenge() -> void:
	if current_state != STATE_WAVE_CHALLENGE or _transaction_busy: return
	modal_closed.emit(STATE_WAVE_CHALLENGE)
	_set_state(STATE_FINANCE_POPUP)
	modal_requested.emit(STATE_FINANCE_POPUP, get_preparation_payload())


func close_interest_settlement() -> void:
	if current_state != STATE_INTEREST_SETTLEMENT:
		return
	modal_closed.emit(STATE_INTEREST_SETTLEMENT)
	_request_wave_end_finance()


func close_bunker_settlement() -> void:
	if current_state != STATE_BUNKER_SETTLEMENT:
		return
	modal_closed.emit(STATE_BUNKER_SETTLEMENT)
	_request_wave_end_finance()


func close_shop_popup() -> void:
	if current_state != STATE_SHOP_POPUP:
		return
	modal_closed.emit(STATE_SHOP_POPUP)
	if _wave_end_ready:
		_request_wave_end_finance()
	else:
		_set_state(STATE_BATTLE_PREPARE)


func can_open_quick_enchantment() -> bool:
	return current_mode == MODE_BATTLE and not battle_resolved and not _transaction_busy \
		and current_state in [STATE_WAVE_COMBAT, STATE_BATTLE_PREPARE] \
		and CampProgression.get_upgrade_option_level("camp_upgrade_quick_shop") > 0


func request_quick_enchantment() -> bool:
	if not can_open_quick_enchantment(): return false
	_quick_enchantment_return = current_state
	clear_stat_preview()
	_set_battle_runtime_paused(true)
	_set_state(STATE_QUICK_ENCHANTMENT)
	modal_requested.emit(STATE_QUICK_ENCHANTMENT, {"quick_enchantment": true, "offers": []})
	return true


func close_quick_enchantment() -> void:
	if current_state != STATE_QUICK_ENCHANTMENT: return
	modal_closed.emit(STATE_QUICK_ENCHANTMENT)
	_set_state(_quick_enchantment_return)
	_set_battle_runtime_paused(false)


func request_esc_overlay() -> void:
	if current_mode != MODE_BATTLE or battle_resolved or _transaction_busy:
		return
	if current_state not in [STATE_WAVE_COMBAT, STATE_BATTLE_PREPARE, STATE_FINANCE_POPUP]:
		return
	_resume_state_after_modal = current_state
	clear_stat_preview()
	_set_battle_runtime_paused(true)
	_set_state(STATE_ESC_OVERLAY)
	modal_requested.emit(STATE_ESC_OVERLAY, {})


func close_esc_overlay() -> void:
	if current_state != STATE_ESC_OVERLAY:
		return
	modal_closed.emit(STATE_ESC_OVERLAY)
	_set_battle_runtime_paused(_resume_state_after_modal == STATE_FINANCE_POPUP)
	_set_state(_resume_state_after_modal)


func can_open_battle_utility(page: String) -> bool:
	if page == "encyclopedia" and MobileProfile.is_mobile():
		return false
	if current_mode != MODE_BATTLE or battle_resolved or _transaction_busy:
		return false
	if page in ["settings", "encyclopedia"]:
		return current_state in [STATE_WAVE_COMBAT, STATE_BATTLE_PREPARE, STATE_ESC_OVERLAY, STATE_SHARED_REWARD_SHOP_POPUP, STATE_FINANCE_POPUP, STATE_SHOP_POPUP, STATE_WAVE_CHALLENGE]
	return false


func get_battle_display_state() -> String:
	return _utility_resume_state if current_state == STATE_BATTLE_UTILITY else current_state


func request_battle_utility(page: String) -> void:
	if not can_open_battle_utility(page):
		return
	# Keep the underlying reward/ESC return state intact when stacking settings.
	_utility_resume_state = current_state
	_utility_resume_paused = bool(GameGlobal.get_runtime_flag("battle_runtime_paused", false))
	_utility_page = page
	_set_battle_runtime_paused(true)
	_set_state(STATE_BATTLE_UTILITY)
	modal_requested.emit(STATE_BATTLE_UTILITY, {"page": page, "return_state": _utility_resume_state})


func request_combat_guide_replay() -> bool:
	if current_state != STATE_BATTLE_UTILITY or _utility_page != "settings" or battle_resolved or _first_guide_pending:
		return false
	_begin_combat_guide()
	return true


func _begin_combat_guide() -> void:
	# Settings may have changed while the player was choosing opening rewards.
	if _first_guide_pending and not CombatSettings.should_show_combat_guide():
		_first_guide_pending = false
		_set_state(STATE_BATTLE_PREPARE)
		request_next_wave()
		return
	_guide_resume_state = current_state
	_guide_resume_paused = bool(GameGlobal.get_runtime_flag("battle_runtime_paused", false))
	_set_battle_runtime_paused(true)
	_set_state(STATE_COMBAT_GUIDE)


func finish_combat_guide() -> void:
	if current_state != STATE_COMBAT_GUIDE:
		return
	CombatSettings.complete_combat_guide()
	if _first_guide_pending:
		_first_guide_pending = false
		_set_state(STATE_BATTLE_PREPARE)
		request_next_wave()
	else:
		_set_state(_guide_resume_state)
		_set_battle_runtime_paused(_guide_resume_paused)
		if _guide_resume_state == STATE_BATTLE_UTILITY:
			modal_requested.emit(STATE_BATTLE_UTILITY, {"page": "settings", "combat_tab": true})


func close_battle_utility() -> void:
	if current_state != STATE_BATTLE_UTILITY:
		return
	var resume_state := _utility_resume_state
	var resume_paused := _utility_resume_paused
	modal_closed.emit(STATE_BATTLE_UTILITY)
	_utility_page = ""
	_set_state(resume_state)
	_set_battle_runtime_paused(resume_paused)


func return_to_main_menu_from_settings() -> void:
	if current_state != STATE_BATTLE_UTILITY or _utility_page != "settings" or _transaction_busy:
		return
	_utility_page = ""
	present_battle_result(false, {"reason": "retreat"})


func purchase_all_shop_offers() -> Dictionary:
	if current_state != STATE_FINANCE_POPUP or _transaction_busy or _bulk_purchase_busy:
		return {"success": false, "reason": "shop_not_active"}
	if is_loan_dialog_open():
		return {"success": false, "reason": "loan_dialog_open"}
	_bulk_purchase_busy = true
	var purchased := 0
	var spent := 0
	# Snapshot IDs, not prices: each purchase can change prices and eligibility.
	var ids := _active_shop_offer_ids.duplicate()
	for id in ids:
		if not _active_shop_offers.has(id): continue
		var offer: Dictionary = _active_shop_offers[id]
		ShopPricing.apply(offer, _build_shop_pricing_context())
		if not get_offer_unavailable_reason(offer).is_empty(): continue
		var cost := int(offer.get("shop_cost", 0))
		var result := submit_shop_purchase(offer.duplicate(true), "shop")
		if bool(result.get("success", false)):
			purchased += 1
			spent += cost
	_bulk_purchase_busy = false
	_notify_preparation_changed()
	return {"success": true, "purchased": purchased, "spent": spent}


func submit_shop_purchase(offer: Dictionary, mode: String) -> Dictionary:
	if is_loan_dialog_open(): return {"success":false,"reason":"loan_dialog_open"}
	if current_state not in [STATE_FINANCE_POPUP, STATE_SHOP_POPUP, STATE_SHARED_REWARD_SHOP_POPUP] or _transaction_busy:
		return {"success": false, "reason": "shop_not_active"}
	var sanitized_mode := str(mode).strip_edges()
	var expected_mode := "free" if current_state == STATE_SHARED_REWARD_SHOP_POPUP else "shop"
	if sanitized_mode != expected_mode:
		return {"success": false, "reason": "invalid_shop_mode"}
	var offer_id := str(offer.get("offer_id", "")).strip_edges()
	if offer_id.is_empty() or not _active_shop_offers.has(offer_id):
		return {"success": false, "reason": "invalid_offer"}
	var canonical_offer: Dictionary = _active_shop_offers.get(offer_id, {})
	if sanitized_mode == "shop":
		var shown_cost := int(offer.get("shop_cost", 0))
		ShopPricing.apply(canonical_offer, _build_shop_pricing_context())
		if shown_cost != int(canonical_offer.get("shop_cost", 0)):
			_notify_preparation_changed()
			return {"success": false, "reason": "shop_price_changed"}
	var offer_type := str(canonical_offer.get("offer_type", ""))
	var target_id := str(canonical_offer.get("target_id", ""))
	if offer_type.is_empty() or target_id.is_empty():
		return {"success": false, "reason": "invalid_offer"}
	var unavailable := get_offer_unavailable_reason(canonical_offer, false)
	if not unavailable.is_empty():
		return {"success": false, "reason": unavailable}
	var previous_offer_count := _get_paid_shop_offer_count()
	_transaction_busy = true
	if sanitized_mode == "shop" and not _try_pay_shop_cost(canonical_offer):
		_transaction_busy = false
		return {"success": false, "reason": "insufficient_gold"}
	var applied := _apply_shop_offer(offer_type, target_id, canonical_offer, "gold" if sanitized_mode == "shop" else "free")
	if not applied:
		if sanitized_mode == "shop":
			_refund_shop_cost(canonical_offer)
		_transaction_busy = false
		return {"success": false, "reason": "purchase_failed"}
	if sanitized_mode == "shop" and _bound_loadout != null:
		var bought_weapon := _bound_loadout.get_weapon_instance(target_id)
		if bought_weapon != null:
			if offer_type == ShopOfferGenerator.OFFER_NEW_WEAPON:
				bought_weapon.trade_base_basis = int(canonical_offer.get("shop_cost", 0))
	_active_shop_offers.erase(offer_id)
	canonical_offer["purchased"] = true
	if sanitized_mode == "shop" and offer_type in [ShopOfferGenerator.OFFER_NEW_WEAPON, ShopOfferGenerator.OFFER_RELIC]:
		_paid_purchase_count += 1
	if sanitized_mode == "shop" and int(canonical_offer.get("shop_cost", 0)) > 0 and _bound_wave_manager != null:
		_bound_wave_manager.goblin_trades.record_paid_purchase(_bound_player)
	if sanitized_mode == "shop":
		_append_shop_bonus_offers(_get_paid_shop_offer_count() - previous_offer_count)
	_transaction_busy = false
	clear_stat_preview()
	if sanitized_mode == "free":
		if _active_relic_choice.is_empty() and is_instance_valid(_bound_player):
			_bound_player.grant_upgrade_protection()
		_relic_choice_selected = not _active_relic_choice.is_empty()
		close_shared_reward_shop_popup()
	else:
		cancel_goblin_trade()
		_notify_preparation_changed()
	return {"success": true, "action": "purchase", "offer_id": offer_id, "offer_type": offer_type, "target_id": target_id}


func mark_wave_end_ready() -> void:
	_wave_end_ready = true
	_pending_interest_payload = _bound_wave_manager.get_finance_snapshot() if _bound_wave_manager != null else {}
	_pending_interest_payload["settlement_results"] = _pending_interest_payload.get("last_settlement_results", [])
	_pending_interest_payload["combat_gold_earned"] = _bound_wave_manager.collected_gold_this_wave if _bound_wave_manager != null else 0
	if current_state == STATE_SHARED_REWARD_SHOP_POPUP:
		_resume_state_after_modal = STATE_SHOP_POPUP
		return
	_resume_state_after_modal = STATE_SHOP_POPUP
	if not _pending_level_up_levels.is_empty() and not battle_resolved:
		var next_level := int(_pending_level_up_levels.pop_front())
		_active_level_up_level = next_level
		_resume_state_after_modal = STATE_SHOP_POPUP
		_set_battle_runtime_paused(true)
		_set_state(STATE_SHARED_REWARD_SHOP_POPUP)
		modal_requested.emit(STATE_SHARED_REWARD_SHOP_POPUP, _build_shared_reward_shop_payload(next_level, "wave_end_absorb", false))
	elif _open_next_relic_choice():
		return
	elif not battle_resolved:
		_finish_wave_rewards()


func advance_wave_end_phase() -> void:
	if current_state == STATE_BUNKER_SETTLEMENT:
		close_bunker_settlement()
		return
	if current_state == STATE_INTEREST_SETTLEMENT:
		modal_closed.emit(STATE_INTEREST_SETTLEMENT)
		_request_wave_end_finance()
		return
	if current_state == STATE_SHOP_POPUP:
		close_shop_popup()
		return
	if current_state == STATE_FINANCE_POPUP:
		close_finance_popup()
		return


func present_battle_result(victory: bool, summary: Dictionary = {}) -> void:
	if battle_resolved: return
	battle_resolved = true
	_pending_death_run_id = ""
	var statistics := _bound_wave_manager.run_statistics if _bound_wave_manager != null else RunStatistics.new()
	current_battle_summary = RunSettlement.build(statistics.freeze(), victory, current_difficulty_id, str(summary.get("reason", "")) == "retreat")
	current_battle_summary["end_wave"] = maxi(current_wave_index + 1, 1)
	current_battle_summary["reason"] = str(summary.get("reason", ""))
	current_battle_summary["paid"] = CampProgression.apply_run_settlement(int(current_battle_summary.talent_points), str(current_battle_summary.run_id))
	if _bound_wave_manager != null:
		_bound_wave_manager.running = false
		_bound_wave_manager.clear_battle_entities()
	current_victory = victory
	for modal in [STATE_BATTLE_UTILITY, STATE_SHARED_REWARD_SHOP_POPUP, STATE_SHOP_POPUP, STATE_FINANCE_POPUP, STATE_QUICK_ENCHANTMENT, STATE_BUNKER_SETTLEMENT, STATE_INTEREST_SETTLEMENT, STATE_ESC_OVERLAY, STATE_WAVE_CHALLENGE]:
		modal_closed.emit(modal)
	_pending_level_up_levels.clear()
	_pending_relic_choices.clear()
	_active_relic_choice = ""
	_relic_choice_selected = false
	_wave_end_ready = false
	_set_mode(MODE_BATTLE)
	_set_battle_runtime_paused(true)
	_set_state(STATE_BATTLE_RESULT)
	battle_result_changed.emit(victory, current_battle_summary.duplicate(true))


func confirm_battle_result() -> void:
	if current_state != STATE_BATTLE_RESULT: return
	if not bool(current_battle_summary.get("paid", false)):
		current_battle_summary["paid"] = CampProgression.apply_run_settlement(int(current_battle_summary.talent_points), str(current_battle_summary.run_id))
		battle_result_changed.emit(current_victory, current_battle_summary.duplicate(true))
		if not bool(current_battle_summary.paid): return
	enter_start_page()


func set_stat_preview_from_offer(offer: Dictionary) -> void:
	var finance := _bound_wave_manager.finance_system if _bound_wave_manager != null else null
	var cost := 0 if current_state == STATE_SHARED_REWARD_SHOP_POPUP else int(offer.get("shop_cost", 0))
	_stat_preview = StatPreviewBuilder.build_offer_stat_preview(offer, _bound_player, finance, cost)


func clear_stat_preview() -> void:
	_stat_preview.clear()


func get_stat_preview() -> Dictionary:
	return _stat_preview.duplicate(true)


func get_bound_player() -> PlayerController:
	return _bound_player


func get_bound_loadout() -> WeaponLoadout:
	return _bound_loadout


func get_current_gold() -> int:
	return _bound_wave_manager.get_current_gold() if _bound_wave_manager != null else 0


func get_economy_journal() -> EconomyJournal:
	return _bound_wave_manager.economy_journal if _bound_wave_manager != null else null


func get_shop_refresh_cost() -> int:
	if has_strong_refresh() and current_state in [STATE_FINANCE_POPUP, STATE_SHOP_POPUP]: return 0
	if current_state in [STATE_FINANCE_POPUP, STATE_SHOP_POPUP] and get_free_shop_refreshes_remaining() > 0: return 0
	var wave_number := maxi(current_wave_index + 1, 1)
	# Restock rerolls are counted for history but do not advance paid pricing.
	var first_refresh_cost := 3.0 + float(wave_number) * 0.5 + float(_total_refresh_count - _total_free_shop_refresh_count) * 0.25
	var in_wave_refresh_count := float(_wave_refresh_count - _wave_free_shop_refresh_count)
	var in_wave_growth := in_wave_refresh_count * 4.0 + in_wave_refresh_count * in_wave_refresh_count * 2.0
	return int(ceil(first_refresh_cost + in_wave_growth))


func get_free_shop_refreshes_remaining() -> int:
	if not CampProgression.is_upgrade_visible("camp_upgrade_restock"): return 0
	var allowance := CampProgression.get_upgrade_option_level("camp_upgrade_restock")
	return maxi(0, allowance - _wave_free_shop_refresh_count)


func request_shop_refresh() -> Dictionary:
	if is_loan_dialog_open(): return {"success":false,"reason":"loan_dialog_open"}
	if current_state not in [STATE_FINANCE_POPUP, STATE_SHOP_POPUP, STATE_SHARED_REWARD_SHOP_POPUP] or _transaction_busy:
		return {"success": false, "reason": "shop_not_active"}
	var strong := has_strong_refresh() and current_state in [STATE_FINANCE_POPUP, STATE_SHOP_POPUP]
	var free := not strong and current_state in [STATE_FINANCE_POPUP, STATE_SHOP_POPUP] and get_free_shop_refreshes_remaining() > 0
	if strong and not _has_epic_trade_candidate(): return {"success": false, "reason": "strong_refresh_unavailable"}
	var cost := get_shop_refresh_cost()
	if _bound_wave_manager == null or _bound_wave_manager.get_current_gold() < cost:
		return {"success": false, "reason": "insufficient_gold_for_refresh"}
	_transaction_busy = true
	if not _bound_wave_manager.apply_gold_delta(-cost, "shop_refresh"):
		_transaction_busy = false
		return {"success": false, "reason": "insufficient_gold_for_refresh"}
	_wave_refresh_count += 1
	_total_refresh_count += 1
	if free:
		_wave_free_shop_refresh_count += 1
		_total_free_shop_refresh_count += 1
	var payload: Dictionary = {}
	if current_state == STATE_SHARED_REWARD_SHOP_POPUP:
		payload = _build_shared_reward_shop_payload(_active_level_up_level, "refresh", false, _active_shop_offer_ids)
	else:
		var previous_ids: Array = []
		for previous in _preparation_offers:
			previous_ids.append(str(previous.get("candidate_id", "")))
		payload = _build_shop_payload("shop", 0, previous_ids, strong)
	if strong:
		_bound_wave_manager.goblin_trades.strong_refresh = false
		_bound_wave_manager.finance_system.record_trade_activity(L10n.text("ui.reward.power_reroll.used_detail"))
		payload["refresh_cost"] = get_shop_refresh_cost()
		payload["strong_refresh"] = false
	cancel_goblin_trade()
	_transaction_busy = false
	clear_stat_preview()
	if current_state == STATE_FINANCE_POPUP:
		_preparation_offers = payload.get("offers", [])
		_notify_preparation_changed()
	else:
		modal_requested.emit(current_state, payload)
	return {"success": true, "cost": cost, "strong_refresh": strong, "free_refresh": free, "free_refreshes_remaining": get_free_shop_refreshes_remaining(), "refresh_count": _wave_refresh_count, "total_refresh_count": _total_refresh_count}


func get_current_mode() -> String:
	return current_mode


func get_current_state() -> String:
	return current_state


func get_state_snapshot() -> Dictionary:
	return {
		"mode": current_mode,
		"state": current_state,
		"wave_index": current_wave_index,
		"wave_id": current_wave_id,
		"wave_duration_seconds": current_wave_duration_seconds,
		"character_id": current_character_id,
		"difficulty_id": current_difficulty_id,
		"start_weapon_ids": current_start_weapon_ids.duplicate(),
		"outgame_modifiers": current_outgame_modifiers.duplicate(true),
		"battle_resolved": battle_resolved,
		"victory": current_victory,
		"wave_end_ready": _wave_end_ready,
		"active_shared_reward_shop_level": _active_level_up_level,
		"pending_shared_reward_shop_levels": _pending_level_up_levels.duplicate(),
		"weapon_upgrade_miss_count": _weapon_upgrade_miss_count,
		"pending_interest_payload": _pending_interest_payload.duplicate(true),
		"pending_finance_payload": _pending_finance_payload.duplicate(true),
		"pending_wave_start_after_finance": _pending_wave_start_after_finance,
		"finance_state": _bound_wave_manager.get_finance_snapshot() if _bound_wave_manager != null else {},
		"battle_specialization": _bound_wave_manager.battle_specialization.snapshot() if _bound_wave_manager != null else {},
	}


func _get_next_wave_number() -> int:
	return maxi(current_wave_index + 2, 1)


func _has_next_wave() -> bool:
	return current_wave_index + 1 < DataRegistry.get_table("waves").size()


func _start_prepared_wave() -> bool:
	if not _pending_wave_start_after_finance:
		return false
	if _bound_wave_manager == null:
		_pending_wave_start_after_finance = false
		return false
	if _bound_loadout != null: _bound_loadout.auto_equip_available_reserves()
	if _bound_wave_manager.start_next_wave():
		_pending_wave_start_after_finance = false
		return true
	_pending_wave_start_after_finance = false
	return false


func _request_wave_end_finance() -> bool:
	if current_mode != MODE_BATTLE or battle_resolved or _bound_wave_manager == null:
		return false
	if not _has_next_wave():
		return false
	var next_wave_number := _get_next_wave_number()
	_pending_wave_start_after_finance = true
	_pending_finance_payload = _bound_wave_manager.prepare_finance_for_wave(next_wave_number)
	_bound_wave_manager.goblin_loans.prepare(next_wave_number)
	_bound_wave_manager.wave_challenges.begin_preparation(next_wave_number, _bound_player, _bound_loadout)
	_preparation_offers = _build_shop_payload("shop", 0).get("offers", [])
	_prepare_goblin_trade()
	var shown_trade := _bound_wave_manager.goblin_trades.offer
	if not shown_trade.is_empty(): _bound_wave_manager.run_statistics.show_advice("trade", str(shown_trade.token), str(shown_trade.id))
	_set_battle_runtime_paused(true)
	_set_state(STATE_FINANCE_POPUP)
	modal_requested.emit(STATE_FINANCE_POPUP, get_preparation_payload())
	return true


func _on_wave_started(wave_id: String, duration_seconds: int) -> void:
	if current_mode != MODE_BATTLE or battle_resolved:
		return
	current_wave_index += 1
	_wave_refresh_count = 0
	_wave_free_shop_refresh_count = 0
	current_wave_id = wave_id
	current_wave_duration_seconds = duration_seconds
	_pending_finance_payload.clear()
	_pending_wave_start_after_finance = false
	_set_battle_runtime_paused(false)
	_set_state(STATE_WAVE_COMBAT)


func _on_wave_finished(wave_id: String) -> void:
	if current_mode != MODE_BATTLE or battle_resolved:
		return
	_restore_player_full_health()
	current_wave_id = wave_id
	mark_wave_end_ready()


func _on_wave_end_absorb_started(_wave_id: String) -> void:
	if current_mode == MODE_BATTLE and not battle_resolved:
		_set_state(STATE_WAVE_END_ABSORB)


func _on_shared_reward_shop_requested(level: int) -> void:
	request_shared_reward_shop_popup(level, "shared_reward_shop_requested")


func _on_player_died() -> void:
	if battle_resolved or not _pending_death_run_id.is_empty(): return
	if _bound_wave_manager == null:
		present_battle_result(false, {"reason": "player_died"})
		return
	_pending_death_run_id = _bound_wave_manager.run_statistics.run_id
	_bound_wave_manager.running = false
	_set_battle_runtime_paused(true)
	# Death signals from the same physics frame finish before the receipt freezes.
	_finalize_player_death.call_deferred(_pending_death_run_id)


func _finalize_player_death(run_id: String) -> void:
	if battle_resolved or run_id != _pending_death_run_id or _bound_wave_manager == null or _bound_wave_manager.run_statistics.run_id != run_id: return
	_bound_wave_manager.record_wave_income(false)
	present_battle_result(false, {"reason": "player_died"})


func _restore_player_full_health() -> void:
	if _bound_player != null and _bound_player.is_alive():
		_bound_player.restore_full_health()


func _set_mode(next_mode: String) -> void:
	var sanitized_mode := _sanitize_text(next_mode)
	if sanitized_mode.is_empty() or current_mode == sanitized_mode:
		return
	var previous_mode := current_mode
	current_mode = sanitized_mode
	GameGlobal.set_game_mode(current_mode)
	GameGlobal.set_runtime_flag("main_flow_mode", current_mode)
	mode_changed.emit(previous_mode, current_mode)


func _set_state(next_state: String) -> void:
	var sanitized_state := _sanitize_text(next_state)
	if sanitized_state.is_empty() or current_state == sanitized_state:
		return
	var previous_state := current_state
	current_state = sanitized_state
	GameGlobal.set_runtime_flag("main_flow_state", current_state)
	_sync_bgm_for_flow()
	state_changed.emit(previous_state, current_state)


func _sync_bgm_for_flow() -> void:
	if AudioManager == null:
		return
	var bgm_id := "menu"
	if current_mode == MODE_BATTLE and current_state != STATE_CHARACTER_SELECT:
		bgm_id = "battle"
	AudioManager.play_bgm(bgm_id)


func _set_battle_runtime_paused(paused: bool) -> void:
	_battle_runtime_pause_requested = paused
	GameGlobal.set_runtime_flag("battle_runtime_paused", paused or not TapTapSession.can_enter_game())


func _unbind_battle_context() -> void:
	if _bound_loadout != null:
		if _bound_loadout.weapon_attachment_changed.is_connected(_on_trade_attachment_changed):
			_bound_loadout.weapon_attachment_changed.disconnect(_on_trade_attachment_changed)
		if _bound_loadout.loadout_changed.is_connected(_on_trade_loadout_changed):
			_bound_loadout.loadout_changed.disconnect(_on_trade_loadout_changed)
	_unbind_player()
	_unbind_wave_manager()
	_bound_loadout = null


func _unbind_player() -> void:
	if _bound_player == null:
		return
	var player_callable := Callable(self, "_on_player_died")
	if _bound_player.died.is_connected(player_callable):
		_bound_player.died.disconnect(player_callable)
	if _bound_player.stats_changed.is_connected(_queue_economy_refresh):
		_bound_player.stats_changed.disconnect(_queue_economy_refresh)
	_bound_player = null


func _unbind_wave_manager() -> void:
	if _bound_wave_manager == null:
		return
	if _bound_wave_manager.has_method("clear_battle_entities"):
		_bound_wave_manager.clear_battle_entities()
	var wave_started_callable := Callable(self, "_on_wave_started")
	var wave_finished_callable := Callable(self, "_on_wave_finished")
	var shared_reward_callable := Callable(self, "_on_shared_reward_shop_requested")
	if _bound_wave_manager.wave_started.is_connected(wave_started_callable):
		_bound_wave_manager.wave_started.disconnect(wave_started_callable)
	if _bound_wave_manager.wave_finished.is_connected(wave_finished_callable):
		_bound_wave_manager.wave_finished.disconnect(wave_finished_callable)
	var wave_absorb_started_callable := Callable(self, "_on_wave_end_absorb_started")
	if _bound_wave_manager.wave_end_absorb_started.is_connected(wave_absorb_started_callable):
		_bound_wave_manager.wave_end_absorb_started.disconnect(wave_absorb_started_callable)
	if _bound_wave_manager.shared_reward_shop_requested.is_connected(shared_reward_callable):
		_bound_wave_manager.shared_reward_shop_requested.disconnect(shared_reward_callable)
	if _bound_wave_manager.relic_choice_requested.is_connected(_on_relic_choice_requested):
		_bound_wave_manager.relic_choice_requested.disconnect(_on_relic_choice_requested)
	_bound_wave_manager = null


func _sanitize_text(value: Variant) -> String:
	return str(value).strip_edges()


func _sanitize_string_array(values: Array[String]) -> Array[String]:
	var result: Array[String] = []
	for value in values:
		var sanitized := _sanitize_text(value)
		if sanitized.is_empty() or result.has(sanitized):
			continue
		result.append(sanitized)
	return result


func _build_shared_reward_shop_payload(level: int, source: String, queued: bool, exclude_offer_ids: Array = []) -> Dictionary:
	var payload := _build_shop_payload("free", level, exclude_offer_ids)
	payload["source"] = source
	payload["queued"] = queued
	payload["resume_state"] = _resume_state_after_modal
	if not _active_relic_choice.is_empty():
		payload["title"] = L10n.text("ui.reward.miniboss.title")
		payload["choice_id"] = _active_relic_choice
	return payload


func _get_paid_shop_offer_count() -> int:
	if _bound_wave_manager != null and _bound_wave_manager.goblin_trades.single_slot_wave == current_wave_index + 1:
		return 1
	return maxi(3, StatDefinitions.calculate_shop_offer_count(BASE_SHOP_OFFER_COUNT, _get_shop_stat("shop_offer_count_bonus")))


func _append_shop_bonus_offers(count: int) -> void:
	if count <= 0:
		return
	# Extend this shelf without rerolling existing goods or refilling sold slots.
	var context := _build_shop_context()
	if context.is_empty():
		return
	context["offer_mode"] = "shop"
	var generator := ShopOfferGenerator.new()
	var candidates := generator.build_shop_candidate_pool(context)
	context["candidate_pool"] = candidates
	var previous_ids: Array = []
	for id in _active_shop_offer_ids:
		var offer: Dictionary = _active_shop_offers.get(id, {})
		previous_ids.append(str(offer.get("candidate_id", "")))
	_shop_generation += 1
	var additions := generator.roll_paid_offers(generator.get_shop_rarity_weights(int(context.get("luck", 0))),
		generator.get_shop_type_weights(context), candidates, count, _shop_generation, previous_ids)
	for offer in additions:
		if str(offer.get("offer_type", "")) == ShopOfferGenerator.OFFER_WEAPON_UPGRADE:
			var weapon := _bound_loadout.get_weapon_instance(str(offer.get("target_id", "")))
			if weapon != null: offer["weapon_instance_id"] = weapon.instance_id
		var id := str(offer.offer_id)
		_active_shop_offer_ids.append(id)
		_active_shop_offers[id] = offer
		if current_state == STATE_FINANCE_POPUP:
			_preparation_offers.append(offer)


func _build_shop_payload(mode: String, level: int, exclude_offer_ids: Array = [], strong: bool = false) -> Dictionary:
	var context := _build_shop_context()
	if not context.is_empty(): context["offer_mode"] = mode
	if strong and not context.is_empty(): context["luck"] = float(context.luck) + float(_bound_wave_manager.goblin_trades.definition("strong_refresh").luck_bonus)
	var offers: Array = []
	var relic_only := mode == "free" and not _active_relic_choice.is_empty()
	# One shared guarantee per completed/combat wave, across level rewards and
	# its following paid shelf. Showing a weapon consumes it; buying is optional.
	var guarantee_weapon := not relic_only and current_wave_index in [0, 1] and not _early_wave_weapon_offered.has(current_wave_index)
	var offer_count := StatDefinitions.calculate_shop_offer_count(BASE_SHOP_OFFER_COUNT, _get_shop_stat("shop_offer_count_bonus"))
	_shop_generation += 1
	if mode == "shop":
		offer_count = _get_paid_shop_offer_count()
		if _bound_wave_manager != null and _bound_wave_manager.goblin_trades.single_slot_wave == current_wave_index + 1:
			offer_count = 1
			if strong: guarantee_weapon = false
	if not context.is_empty():
		var generator := ShopOfferGenerator.new()
		var candidates := generator.build_shop_candidate_pool(context)
		if relic_only:
			var relic_candidates: Array[Dictionary] = []
			for candidate in candidates:
				if str(candidate.get("offer_type", "")) == ShopOfferGenerator.OFFER_RELIC:
					relic_candidates.append(candidate)
			candidates = relic_candidates
		var exclude_set := {}
		for exclude_id in exclude_offer_ids:
			var exclude_text := str(_active_shop_offers.get(str(exclude_id), {}).get("base_offer_id", exclude_id)).strip_edges()
			if not exclude_text.is_empty():
				exclude_set[exclude_text] = true
		if mode == "free" and not exclude_set.is_empty():
			var filtered_candidates: Array[Dictionary] = []
			for candidate in candidates:
				if not exclude_set.has(str(candidate.get("offer_id", ""))):
					filtered_candidates.append(candidate)
			candidates = filtered_candidates
		var rarity_weights := generator.get_shop_rarity_weights(int(context.get("luck", 0)))
		context["candidate_pool"] = candidates
		var type_weights := generator.get_shop_type_weights(context)
		if mode == "shop":
			offers = generator.roll_paid_offers(rarity_weights, type_weights, candidates, offer_count, _shop_generation, exclude_offer_ids, "epic" if strong else "", guarantee_weapon)
		else:
			offers = generator.roll_shop_offers(rarity_weights, type_weights, candidates, offer_count, guarantee_weapon)
		if not relic_only:
			_update_weapon_upgrade_miss_count(candidates, offers)
			if guarantee_weapon and offers.any(func(offer: Dictionary): return str(offer.get("offer_type", "")) == ShopOfferGenerator.OFFER_NEW_WEAPON):
				_early_wave_weapon_offered[current_wave_index] = true
	_active_shop_offer_ids.clear()
	_active_shop_offers.clear()
	for offer in offers:
		if offer is Dictionary:
			if relic_only:
				offer["base_offer_id"] = str(offer.get("offer_id", ""))
				offer["offer_id"] = "%s:%d:%s" % [_active_relic_choice, _shop_generation, offer["base_offer_id"]]
			if mode == "shop" and str(offer.get("offer_type", "")) == ShopOfferGenerator.OFFER_WEAPON_UPGRADE:
				var weapon := _bound_loadout.get_weapon_instance(str(offer.get("target_id", "")))
				if weapon != null: offer["weapon_instance_id"] = weapon.instance_id
			var active_offer_id := str(offer.get("offer_id", ""))
			if not active_offer_id.is_empty():
				_active_shop_offer_ids.append(active_offer_id)
				_active_shop_offers[active_offer_id] = offer
	return {
		"mode": str(mode).strip_edges(),
		"level": maxi(0, level),
		"gold": _bound_wave_manager.get_current_gold() if _bound_wave_manager != null else 0,
		"offers": offers,
		"offer_count": offer_count,
		"resume_state": _resume_state_after_modal,
		"refresh_cost": get_shop_refresh_cost(),
		"free_refreshes_remaining": get_free_shop_refreshes_remaining() if mode == "shop" else 0,
		"strong_refresh": has_strong_refresh() if mode == "shop" else false,
		"refresh_count": _wave_refresh_count,
		"total_refresh_count": _total_refresh_count,
	}


func _build_shop_context() -> Dictionary:
	if _bound_player == null or _bound_loadout == null:
		return {}
	var owned_weapon_ids: Array[String] = []
	var equipped_weapons: Array[Dictionary] = []
	for weapon in _bound_loadout.get_owned_weapons():
		owned_weapon_ids.append(weapon.weapon_id)
		equipped_weapons.append({"weapon_id": weapon.weapon_id, "level": weapon.level})
	var relic_counts := _bound_player.get_relic_counts()
	return {
		"owned_weapon_ids": owned_weapon_ids,
		"equipped_weapons": equipped_weapons,
		"unlocked_weapon_ids": [],
		"unlocked_relic_ids": [],
		"owned_relic_counts": _bound_player.get_relic_counts(),
		"current_load": _bound_loadout.get_total_load_cost(),
		"load_capacity": _bound_loadout.get_load_capacity(),
		"reserve_slots_available": maxi(0, _bound_loadout.reserve_capacity - _bound_loadout.reserve_weapons.size()),
		"luck": _get_shop_stat("luck"),
		"weapon_upgrade_miss_count": _weapon_upgrade_miss_count,
		"shop_price_percent": _get_shop_stat("shop_price_percent"),
		"humanity": _get_shop_stat("humanity"),
		"shop_price_discounts": _get_shop_discount_layers(),
		"shop_wave_number": maxi(1, current_wave_index + 1),
		"paid_purchase_count": _paid_purchase_count,
		"wave_gold_earned": _bound_wave_manager.collected_gold_this_wave if _bound_wave_manager != null else 0,
		# Live stat values for the relic supply gates (soft limits and hard floors).
		"move_speed": _get_shop_stat("move_speed"),
		"pickup_radius": _get_shop_stat("pickup_radius"),
		"max_hp": _get_shop_stat("max_hp"),
		"projectile_count": _get_shop_stat("projectile_count"),
		"shop_offer_count_bonus": _get_shop_stat("shop_offer_count_bonus"),
		"interest_rate": _get_shop_stat("interest_rate"),
		"shield_regen": _get_shop_stat("shield_regen"),
	}


func _update_weapon_upgrade_miss_count(candidates: Array, offers: Array) -> void:
	var has_upgrade_candidate := false
	for candidate in candidates:
		if candidate is Dictionary and str(candidate.get("offer_type", "")) == ShopOfferGenerator.OFFER_WEAPON_UPGRADE:
			has_upgrade_candidate = true
			break
	if not has_upgrade_candidate:
		return
	for offer in offers:
		if offer is Dictionary and str(offer.get("offer_type", "")) == ShopOfferGenerator.OFFER_WEAPON_UPGRADE:
			_weapon_upgrade_miss_count = 0
			return
	_weapon_upgrade_miss_count += 1


func _get_shop_stat(stat_id: String) -> float:
	return _bound_player.get_stat(stat_id, 0.0) if _bound_player != null else 0.0


func _get_shop_discount_layers() -> Array[float]:
	if _bound_player == null:
		return []
	return _bound_player.get_shop_price_discount_layers()


func _try_pay_shop_cost(offer: Dictionary) -> bool:
	var cost := int(offer.get("shop_cost", 0))
	if cost <= 0:
		return true
	if _bound_wave_manager == null or _bound_wave_manager.get_current_gold() < cost:
		return false
	return _bound_wave_manager.apply_gold_delta(-cost, "shop_purchase")


func _build_shop_pricing_context() -> Dictionary:
	# Pricing needs no candidate pool, weapon snapshots or relic-count copies.
	return {"humanity": _get_shop_stat("humanity"), "shop_price_discounts": _get_shop_discount_layers(),
		"shop_wave_number": maxi(1, current_wave_index + 1), "paid_purchase_count": _paid_purchase_count,
		"wave_gold_earned": _bound_wave_manager.collected_gold_this_wave if _bound_wave_manager != null else 0}


func get_preparation_payload() -> Dictionary:
	var payload := _bound_wave_manager.get_finance_popup_payload("preparation") if _bound_wave_manager != null else {}
	var pricing_context := _build_shop_pricing_context()
	for offer in _preparation_offers:
		ShopPricing.apply(offer, pricing_context)
	payload["offers"] = _preparation_offers
	payload["offer_generation"] = _shop_generation
	payload["refresh_cost"] = get_shop_refresh_cost()
	payload["free_refreshes_remaining"] = get_free_shop_refreshes_remaining()
	payload["settlement_results"] = _pending_interest_payload.get("settlement_results", [])
	payload["combat_gold_earned"] = _pending_interest_payload.get("combat_gold_earned", 0)
	if _bound_wave_manager != null:
		payload["goblin_trade"] = _bound_wave_manager.goblin_trades.offer.duplicate(true)
		var specialization := _bound_wave_manager.battle_specialization
		if current_state == STATE_FINANCE_POPUP and not battle_resolved:
			specialization.prepare(_get_next_wave_number(), int(payload.get("principal", 0)), _has_next_wave())
		payload["battle_specialization"] = specialization.offer.duplicate(true)
		if not specialization.offer.is_empty() and not bool(specialization.offer.purchased):
			payload["battle_specialization"]["principal_after_payment"] = _bound_wave_manager.finance_system.project_specialization_principal(int(specialization.offer.price))
		payload["goblin_loan"] = _bound_wave_manager.goblin_loans.snapshot(get_current_gold())
		payload["strong_refresh"] = has_strong_refresh()
		payload["interest_pact"] = _bound_wave_manager.goblin_trades.interest_pact
		payload["interest_pact_terms"] = _bound_wave_manager.goblin_trades.get_interest_pact_terms()
	return payload


func _notify_preparation_changed() -> void:
	if _bulk_purchase_busy: return
	if current_state == STATE_QUICK_ENCHANTMENT:
		preparation_changed.emit({"quick_enchantment": true, "offers": []})
	elif current_state == STATE_FINANCE_POPUP:
		preparation_changed.emit(get_preparation_payload())
	elif current_state == STATE_SHOP_POPUP:
		var offers: Array = []
		var context := _build_shop_pricing_context()
		for id in _active_shop_offer_ids:
			if _active_shop_offers.has(id):
				var offer: Dictionary = _active_shop_offers[id]
				ShopPricing.apply(offer, context)
				offers.append(offer)
		modal_requested.emit(STATE_SHOP_POPUP, {"mode": "shop", "offers": offers, "gold": get_current_gold(), "refresh_cost": get_shop_refresh_cost(), "free_refreshes_remaining": get_free_shop_refreshes_remaining(), "strong_refresh": has_strong_refresh()})


func _queue_economy_refresh() -> void:
	if current_state != STATE_FINANCE_POPUP or _transaction_busy or _economy_refresh_queued:
		return
	_economy_refresh_queued = true
	_refresh_economy_ui.call_deferred()


func _refresh_economy_ui() -> void:
	_economy_refresh_queued = false
	_notify_preparation_changed()


func has_strong_refresh() -> bool:
	return _bound_wave_manager != null and _bound_wave_manager.goblin_trades.strong_refresh


func _has_epic_trade_candidate() -> bool:
	var context := _build_shop_context()
	if context.is_empty(): return false
	for candidate in ShopOfferGenerator.new().build_shop_candidate_pool(context):
		if str(candidate.get("offer_type", "")) == ShopOfferGenerator.OFFER_RELIC and str(candidate.get("rarity", "")) == "epic": return true
	return false


func _prepare_goblin_trade() -> void:
	var finance := _bound_wave_manager.finance_system
	var trades := _bound_wave_manager.goblin_trades
	var context := {"wave": current_wave_index + 1, "earned": _bound_wave_manager.collected_gold_this_wave,
		"has_next_wave": _has_next_wave(), "gold": get_current_gold(), "principal": finance.principal,
		"sanity": _bound_player.get_stat("humanity"), "can_bank": not finance.manual_operation_used,
		"epic_available": _has_epic_trade_candidate(),
		"struggling": bool(trades.pressure_snapshot.get("trade_struggling", false))}
	var pressure: Dictionary = _bound_wave_manager.wave_challenges.pressure
	context["high_pressure"] = bool(pressure.get("struggling", false))
	context["comfortable"] = bool(pressure.get("comfortable", false))
	context["minimum_health_ratio"] = float(pressure.get("minimum_health_ratio", 1))
	context["low_health_seconds"] = float(pressure.get("low_health_seconds", 0))
	context["remaining_waves"] = DataRegistry.get_table("waves").size() - _get_next_wave_number() + 1
	var prices: Array[int] = []
	for entry in _preparation_offers: prices.append(int(entry.get("shop_cost", 0)))
	prices.sort()
	context["shelf_median"] = prices[prices.size() / 2] if not prices.is_empty() else 0
	var epics: Array[Dictionary] = []
	for candidate in ShopOfferGenerator.new().build_shop_candidate_pool(_build_shop_context()):
		if str(candidate.get("offer_type", "")) == ShopOfferGenerator.OFFER_RELIC and str(candidate.get("rarity", "")) == "epic": epics.append(candidate)
	context["epic_candidates"] = epics
	var buyout := trades.definition("weapon_buyout")
	if not buyout.is_empty():
		context["weapon_quotes"] = GoblinSpecialTrades.best_weapon_quotes(_bound_loadout, _bound_player, _bound_wave_manager.weapon_damage_this_wave, float(buyout.price_multiplier))
	var sanity := trades.definition("sanity_buyback")
	if not sanity.is_empty() and float(context.sanity) <= float(sanity.maximum_sanity) and finance.principal >= int(sanity.minimum_principal):
		context["sanity_quote"] = GoblinSpecialTrades.sanity_quote(_bound_player, finance, sanity)
	var loss := 0.0
	var nominal := 0.0
	for settlement in finance.last_settlement_results:
		loss += float(settlement.get("humanity_loss", 0))
		nominal += float(settlement.get("gain", 0)) + float(settlement.get("humanity_loss", 0))
	context["interest_loss"] = loss
	context["interest_loss_ratio"] = loss / nominal if nominal > 0 else 0.0
	trades.prepare(context)


func cancel_goblin_trade() -> void:
	if _bound_wave_manager == null: return
	var proposal := _bound_wave_manager.goblin_trades.offer
	if not proposal.is_empty(): _bound_wave_manager.run_statistics.decide_advice("trade", str(proposal.token), false)
	_bound_wave_manager.goblin_trades.cancel()


func accept_goblin_trade(token: String) -> Dictionary:
	if is_loan_dialog_open(): return {"success":false,"reason":"loan_dialog_open"}
	if current_state != STATE_FINANCE_POPUP or _transaction_busy or _bound_player == null or _bound_wave_manager == null or not _has_next_wave():
		return {"success": false, "reason": "trade_expired"}
	_transaction_busy = true
	var result := _bound_wave_manager.goblin_trades.accept(token, _bound_player, _bound_wave_manager.finance_system, _bound_loadout)
	if bool(result.get("success", false)) and str(result.get("id", "")) == "exclusive_relic":
		_limit_current_shop_to_one()
	if bool(result.get("success", false)): _bound_wave_manager.run_statistics.decide_advice("trade", token, true)
	if bool(result.get("success", false)) and bool(result.get("start_wave", false)):
		clear_stat_preview()
		modal_closed.emit(STATE_FINANCE_POPUP)
		_pending_finance_payload.clear()
		_wave_end_ready = false
		_pending_wave_start_after_finance = true
		_start_prepared_wave()
	_transaction_busy = false
	_notify_preparation_changed()
	return result


func _limit_current_shop_to_one() -> void:
	if _preparation_offers.is_empty(): return
	var retained: Dictionary = _preparation_offers[0]
	_preparation_offers = [retained]
	_active_shop_offers.clear()
	_active_shop_offer_ids.clear()
	var id := str(retained.offer_id)
	_active_shop_offers[id] = retained
	_active_shop_offer_ids.append(id)
	_shop_generation += 1


func get_bank_stat_preview(action: String, amount: int) -> String:
	if _bound_player == null or _bound_wave_manager == null or _bound_wave_manager.finance_system == null:
		return ""
	var preview_player := _bound_player.create_stat_preview_copy()
	var finance := _bound_wave_manager.finance_system
	var preview := finance.create_preview_copy(preview_player)
	var result := preview.apply_finance_operation(action, amount)
	var lines: Array[String] = []
	if bool(result.get("success", false)):
		lines.append(L10n.text("ui.trade.preview.principal") % [finance.principal, preview.principal])
		if not is_equal_approx(finance.get_interest_rate(), preview.get_interest_rate()):
			lines.append(L10n.text("ui.trade.preview.interest_rate") % [HumanityEconomy.number(finance.get_interest_rate()), HumanityEconomy.number(preview.get_interest_rate())])
		for stat_id in ["max_hp", "armor", "attack_speed", "damage_percent", "area_size", "damage_area_size", "load_capacity", "currency_gain_percent", "humanity"]:
			var before := _bound_player.get_stat(stat_id)
			var after := preview_player.get_stat(stat_id)
			if not is_equal_approx(before, after):
				var name := StatDefinitions.get_display_name(stat_id)
				var unit := "%" if stat_id in ["damage_percent", "currency_gain_percent"] else ""
				lines.append("%s：%s%s → %s%s" % [name, HumanityEconomy.number(before), unit, HumanityEconomy.number(after), unit])
		if _bound_player.current_hp != preview_player.current_hp:
			lines.append(L10n.text("ui.trade.preview.health") % [_bound_player.current_hp, preview_player.current_hp])
		if not is_equal_approx(_bound_player.get_stat("humanity"), preview_player.get_stat("humanity")):
			lines.append(L10n.text("ui.trade.preview.after") + HumanityEconomy.describe(preview_player.get_stat("humanity")))
		var protection_before := finance.get_principal_revive_state()
		var protection_after := preview.get_principal_revive_state()
		if not protection_before.is_empty() and protection_before.available != protection_after.get("available", false):
			lines.append("%s：%s → %s" % [L10n.source(protection_before.display_name), FinanceUIStyle.principal_revive_status(protection_before), FinanceUIStyle.principal_revive_status(protection_after)])
	preview_player.free()
	return "\n".join(lines)


func is_loan_dialog_open() -> bool:
	return _bound_wave_manager != null and _bound_wave_manager.goblin_loans.dialog_open


func record_loan_purchase_attempt(offer: Dictionary) -> bool:
	if current_state != STATE_FINANCE_POPUP or battle_resolved or _transaction_busy or _bound_wave_manager == null or not _has_next_wave() or is_loan_dialog_open(): return false
	var id := str(offer.get("offer_id",""))
	if not _active_shop_offers.has(id) or not _active_shop_offer_ids.has(id): return false
	var canonical: Dictionary = _active_shop_offers[id]
	ShopPricing.apply(canonical,_build_shop_context())
	if get_offer_unavailable_reason(canonical) != "insufficient_gold": return false
	_transaction_busy = true
	var opened := _bound_wave_manager.goblin_loans.record_attempt(_bound_wave_manager.finance_system,_bound_wave_manager.run_statistics)
	_transaction_busy = false
	if opened:
		clear_stat_preview()
		_notify_preparation_changed()
	return opened


func reopen_goblin_loan() -> bool:
	if current_state != STATE_FINANCE_POPUP or battle_resolved or _transaction_busy or _bound_wave_manager == null: return false
	var opened := _bound_wave_manager.goblin_loans.reopen()
	if opened: _notify_preparation_changed()
	return opened


func dismiss_goblin_loan() -> void:
	if _bound_wave_manager == null: return
	_bound_wave_manager.goblin_loans.dismiss()
	_notify_preparation_changed()


func accept_goblin_loan(token: String, index: int) -> Dictionary:
	if current_state != STATE_FINANCE_POPUP or battle_resolved or _transaction_busy or _bound_wave_manager == null or not _has_next_wave():
		return {"success":false,"reason":"loan_expired"}
	_transaction_busy = true
	var result := _bound_wave_manager.goblin_loans.accept(token,index,_bound_wave_manager.finance_system,_bound_wave_manager.run_statistics)
	if bool(result.success): cancel_goblin_trade()
	_transaction_busy = false
	_notify_preparation_changed()
	return result


func repay_goblin_loan() -> Dictionary:
	if current_state != STATE_FINANCE_POPUP or battle_resolved or _transaction_busy or is_loan_dialog_open() or _bound_wave_manager == null:
		return {"success":false,"reason":"loan_not_active"}
	_transaction_busy = true
	var result := _bound_wave_manager.goblin_loans.repay(_bound_wave_manager.finance_system)
	_transaction_busy = false
	if bool(result.get("success", false)): cancel_goblin_trade()
	_notify_preparation_changed()
	return result


func get_offer_unavailable_reason(offer: Dictionary, check_gold: bool = true) -> String:
	if bool(offer.get("purchased", false)):
		return "already_purchased"
	var target := str(offer.get("target_id", ""))
	if str(offer.get("offer_type", "")) in [ShopOfferGenerator.OFFER_NEW_WEAPON, ShopOfferGenerator.OFFER_WEAPON_UPGRADE]:
		if bool(DataRegistry.get_record("weapons", target).get("release_locked", false)):
			return "release_locked"
		if str(offer.get("offer_type", "")) == ShopOfferGenerator.OFFER_NEW_WEAPON and not CampProgression.is_weapon_unlocked(target):
			return "weapon_not_unlocked"
	match str(offer.get("offer_type", "")):
		ShopOfferGenerator.OFFER_NEW_WEAPON:
			if _bound_loadout == null or _bound_loadout.has_weapon(target):
				return "weapon_already_owned"
			if not _bound_loadout.can_add_weapon(target, offer.get("weapon_variant", {})):
				return "load_capacity_exceeded"
		ShopOfferGenerator.OFFER_WEAPON_UPGRADE:
			var weapon := _bound_loadout.get_weapon_instance(target) if _bound_loadout != null else null
			if weapon == null or weapon.level != int(offer.get("from_level", 0)):
				return "upgrade_no_longer_available"
			if offer.has("weapon_instance_id") and str(offer["weapon_instance_id"]) != weapon.instance_id:
				return "upgrade_no_longer_available"
		ShopOfferGenerator.OFFER_RELIC:
			var record := DataRegistry.get_record("relics", target)
			var limit := int(record.get("max_stack", 0))
			if _bound_player != null and limit > 0 and _bound_player.get_relic_count(target) >= limit:
				return "relic_stack_limit"
	if check_gold and int(offer.get("shop_cost", 0)) > get_current_gold():
		return "insufficient_gold"
	return ""


func get_principal_weapon_upgrade_quote(weapon_id: String) -> Dictionary:
	if _bound_loadout == null or _bound_wave_manager == null or _bound_player == null:
		return {"success": false, "reason": "enchantment_page_required"}
	var weapon := _bound_loadout.get_weapon_instance(weapon_id)
	if weapon == null: return {"success": false, "reason": "item_not_found"}
	var finance := _bound_wave_manager.finance_system
	var target_level := weapon.level + 1
	var entry: Dictionary = weapon.weapon_data.get("level_upgrades", {}).get(str(target_level), {})
	var price := WeaponUpgradeRules.principal_cost(target_level)
	var quote := {"success": false, "reason": "", "weapon_id": weapon_id, "instance_id": weapon.instance_id,
		"from_level": weapon.level, "to_level": target_level, "price": price, "wave": finance.current_wave_number,
		"description": str(entry.get("description", ""))}
	quote["quote_token"] = str([weapon.instance_id, weapon.level, price, finance.current_wave_number].hash())
	if current_state != STATE_FINANCE_POPUP or battle_resolved or not _has_next_wave() or finance._started_wave_number >= finance.current_wave_number:
		quote.reason = "enchantment_page_required"
	elif is_loan_dialog_open(): quote.reason = "loan_dialog_open"
	elif _transaction_busy: quote.reason = "transaction_busy"
	elif weapon.level >= int(weapon.weapon_data.get("max_level", 1)):
		quote.reason = "principal_upgrade_max_level"
	elif entry.is_empty() or price <= 0: quote.reason = "upgrade_no_longer_available"
	elif _principal_weapon_upgrade_wave == finance.current_wave_number:
		quote.reason = "principal_upgrade_used"
	elif _get_shop_stat("luck") < ShopOfferGenerator.new().get_rarity_luck_requirement(str(entry.get("rarity", "common"))):
		quote.reason = "principal_upgrade_luck"
	elif finance.principal < price: quote.reason = "insufficient_principal"
	else: quote.success = true
	return quote


func purchase_principal_weapon_upgrade(weapon_id: String, quote_token: String) -> Dictionary:
	var quote := get_principal_weapon_upgrade_quote(weapon_id)
	if not bool(quote.get("success", false)): return quote
	if quote_token != str(quote.quote_token): return {"success": false, "reason": "sale_quote_changed"}
	var weapon := _bound_loadout.get_weapon_instance(weapon_id)
	var finance := _bound_wave_manager.finance_system
	# Weapon upgrades stage without signals. Restore all upgraded fields if payment
	# fails; finance observers only see the complete level, cost and wave reservation.
	var before := {}
	for field in ["level", "runtime_stats", "attack_interval_ms", "active_cooldown_ms", "grenade_blast_radius", "trade_upgrade_basis", "trade_upgrade_sources"]:
		var value: Variant = weapon.get(field)
		before[field] = value.duplicate(true) if value is Dictionary else value
	var previous_wave := _principal_weapon_upgrade_wave
	_transaction_busy = true
	_principal_weapon_upgrade_wave = int(quote.wave)
	var upgraded := weapon.upgrade(int(quote.price), "principal")
	if not upgraded or not finance.consume_specialization_principal(int(quote.price)):
		for field in before: weapon.set(field, before[field])
		_principal_weapon_upgrade_wave = previous_wave
		_transaction_busy = false
		return {"success": false, "reason": "transaction_busy"}
	_bound_loadout.weapon_upgraded.emit(weapon_id, weapon.level)
	_bound_loadout._notify_loadout_changed()
	finance.record_trade_activity(L10n.message("ui.enchantment.principal_upgrade_log", [str(weapon.weapon_data.get("display_name", weapon_id)), weapon.level, int(quote.price)]))
	cancel_goblin_trade()
	_transaction_busy = false
	clear_stat_preview()
	_notify_preparation_changed()
	return {"success": true, "weapon_id": weapon_id, "level": weapon.level, "price": int(quote.price)}


func submit_enchantment_operation(action: String, weapon_id: String, item_id: String, target_index: int = -1) -> Dictionary:
	if is_loan_dialog_open(): return {"success":false,"reason":"loan_dialog_open"}
	if current_state not in [STATE_FINANCE_POPUP, STATE_QUICK_ENCHANTMENT] or _bound_loadout == null or _transaction_busy:
		return {"success": false, "reason": "enchantment_page_required"}
	if action in ["attach", "replace"] and _bound_player != null:
		var weapon := _bound_loadout.get_weapon_instance(weapon_id)
		var item := _bound_player.item_inventory.find_item(item_id)
		if weapon != null:
			var incompatibility := weapon.get_attachment_incompatibility(item, target_index if action == "replace" else -1)
			if not incompatibility.is_empty():
				return {"success": false, "reason": "incompatible_enchantment", "message": incompatibility}
			if not _bound_loadout.can_afford_attachment(weapon, item, target_index if action == "replace" else -1):
				return {"success": false, "reason": "load_capacity_exceeded", "message": L10n.text("error.bank.insufficient_load")}
	_transaction_busy = true
	var success := false
	if action == "attach":
		success = _bound_loadout.request_manual_attachment(weapon_id, item_id)
	elif action == "detach":
		success = not _bound_loadout.request_manual_detachment(weapon_id, item_id).is_empty()
	elif action == "move":
		success = _bound_loadout.request_manual_attachment_move(weapon_id, item_id, target_index)
	elif action == "replace":
		success = _bound_loadout.request_manual_attachment_replacement(weapon_id, item_id, target_index)
	_transaction_busy = false
	if success: _invalidate_attachment_trade(weapon_id)
	clear_stat_preview()
	_notify_preparation_changed()
	return {"success": success, "reason": "" if success else "attachment_failed"}


func _invalidate_attachment_trade(weapon_id: String = "") -> void:
	if _bound_wave_manager == null or current_state != STATE_FINANCE_POPUP: return
	var proposal := _bound_wave_manager.goblin_trades.offer
	var id := str(proposal.get("id", ""))
	if id in ["exclusive_relic", "sanity_buyback", "preferred_customer", "capital_protection"]:
		cancel_goblin_trade()
	elif id == "weapon_buyout":
		var current := GoblinSpecialTrades.weapon_quote(_bound_loadout.get_weapon_instance(str(proposal.weapon_id)), _bound_player, float(proposal.price_multiplier))
		if str(proposal.weapon_id) == weapon_id or current.get("fingerprint", []) != proposal.fingerprint:
			cancel_goblin_trade()


func _on_trade_attachment_changed(weapon_id: String, _item_id: String) -> void:
	if _transaction_busy: return
	_invalidate_attachment_trade(weapon_id)
	_queue_economy_refresh()


func _on_trade_loadout_changed() -> void:
	if _transaction_busy: return
	_invalidate_attachment_trade()
	_queue_economy_refresh()


func get_inventory_sale_quote(kind: String, target_id: String) -> Dictionary:
	if current_state != STATE_FINANCE_POPUP or _bound_player == null or _bound_loadout == null:
		return {"success": false, "reason": "enchantment_page_required"}
	var quote: Dictionary = {}
	if kind == "weapon":
		if _bound_loadout.is_weapon_equipped(target_id) and _bound_loadout.get_weapon_instances().size() <= 1:
			return {"success": false, "reason": "last_weapon"}
		quote = _trade_service.quote_weapon(_bound_loadout.get_weapon_instance(target_id), _bound_player.get_stat("humanity"))
	elif kind == "enchantment":
		var item := _bound_player.item_inventory.find_item(target_id)
		if not str(item.get("equipped_weapon_id", "")).is_empty():
			return {"success": false, "reason": "detach_before_sale"}
		quote = _trade_service.quote_item(item, _bound_player.get_stat("humanity"))
	if quote.is_empty():
		return {"success": false, "reason": "item_not_found"}
	quote["success"] = true
	return quote


func submit_inventory_sale(kind: String, target_id: String, quote_token: String) -> Dictionary:
	if is_loan_dialog_open(): return {"success":false,"reason":"loan_dialog_open"}
	if _transaction_busy or _bound_wave_manager == null:
		return {"success": false, "reason": "transaction_busy"}
	var quote := get_inventory_sale_quote(kind, target_id)
	if not bool(quote.get("success", false)):
		return quote
	if str(quote.get("quote_token", "")) != quote_token:
		return {"success": false, "reason": "sale_quote_changed"}
	_transaction_busy = true
	var weapon: WeaponInstance = null
	var weapon_index := -1
	var item: Dictionary = {}
	if kind == "weapon":
		weapon_index = _bound_loadout.weapon_instances.find(_bound_loadout.get_weapon_instance(target_id))
		weapon = _bound_loadout.take_weapon_for_trade(target_id)
	else:
		item = _bound_player.item_inventory.take_unequipped_item_for_trade(target_id)
	var removed := weapon != null or not item.is_empty()
	var paid := removed and _bound_wave_manager.apply_gold_delta(int(quote.get("total", 0)), "inventory_sale")
	if not paid:
		if weapon != null:
			_bound_loadout.restore_traded_weapon(weapon, weapon_index)
		if not item.is_empty():
			_bound_player.item_inventory.restore_traded_item(item)
	elif weapon != null:
		_bound_loadout.finish_weapon_removal(weapon)
	else:
		_bound_player.item_inventory.items_changed.emit()
	_transaction_busy = false
	clear_stat_preview()
	if paid: cancel_goblin_trade()
	_notify_preparation_changed()
	return {"success": paid, "reason": "" if paid else "sale_failed", "gold_gained": int(quote.get("total", 0)) if paid else 0}


func _refund_shop_cost(offer: Dictionary) -> void:
	var cost := int(offer.get("shop_cost", 0))
	if cost <= 0 or _bound_wave_manager == null:
		return
	_bound_wave_manager.apply_gold_delta(cost, "shop_purchase_refund")


func _apply_shop_offer(offer_type: String, target_id: String, offer: Dictionary, payment_source: String = "free") -> bool:
	match offer_type:
		ShopOfferGenerator.OFFER_RELIC:
			return _bound_player != null and _bound_player.add_relic(target_id)
		ShopOfferGenerator.OFFER_NEW_WEAPON:
			return _bound_loadout != null and _bound_loadout.try_buy_weapon(target_id, offer.get("weapon_variant", {}))
		ShopOfferGenerator.OFFER_WEAPON_UPGRADE:
			if _bound_loadout == null:
				return false
			var weapon: WeaponInstance = _bound_loadout.get_weapon_instance(target_id)
			if weapon == null or weapon.level != int(offer.get("from_level", 0)):
				return false
			return _bound_loadout.upgrade_weapon(target_id, int(offer.get("shop_cost", 0)) if payment_source == "gold" else -1, payment_source)
		_:
			return false
