extends Node

var checks := 0
var failures := 0


func _ready() -> void:
	_run.call_deferred()


func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
	print("PASS " if ok else "FAIL ", label)


func make_player() -> PlayerController:
	var p := PlayerController.new()
	p.auto_initialize_on_ready = false
	add_child(p)
	p.initialize_from_character("character_void_hunter")
	p.set_physics_process(false)
	return p


func make_bank(p: PlayerController) -> BattleFinanceSystem:
	var bank := BattleFinanceSystem.new()
	var wallet := {"value": 2000}
	bank.initialize(p, func(): return wallet.value, func(delta, _reason): wallet.value += delta; return true)
	p.relic_added.connect(bank.on_relic_added)
	bank.prepare_wave(1)
	return bank


func hit_expectation(w: WeaponInstance) -> float:
	var chance := w.get_stat("crit_chance") / 100.0
	var original: float = w.runtime_stats.get("crit_chance", 0.0)
	w.runtime_stats["crit_chance"] = -1000.0
	var normal := w.calculate_damage_events()[0].damage
	var critical := w.calculate_damage_events(true)[0].damage
	w.runtime_stats["crit_chance"] = original
	return normal * (1.0 - chance) + critical * chance


func _run() -> void:
	_test_revive_consumption()
	_test_contract()
	_test_combat_and_limits()
	_test_offer_weight_decay()
	_test_validation()
	print("RELIC_BALANCE_COMPLETE checks=%d failures=%d" % [checks, failures])
	await get_tree().process_frame
	get_tree().quit(1 if failures else 0)


func _test_revive_consumption() -> void:
	var p := make_player()
	var bank := make_bank(p)
	p.add_relic("relic_costly_seed_of_life")
	check(p.remaining_revives == 1, "seed grants one available revive")
	p.take_damage(99999)
	check(p.alive and p.remaining_revives == 0 and p.get_stat("divinity") == 20, "seed revive is consumed and still costs erosion")
	for id in ["relic_piggy_bank", "relic_coin_heart", "relic_compound_interest_tome", "relic_high_yield_contract"]:
		var prediction := StatPreviewBuilder.build_offer_stat_preview({"offer_type": "relic", "target_id": id}, p, bank)
		check(not prediction.has("revive_count") and p.remaining_revives == 0, "preview cannot replenish spent revive: " + id)
		p.add_relic(id)
		check(p.remaining_revives == 0, "purchase cannot replenish spent revive: " + id)
	p.sync_relic_weapon_ids(["weapon_void_blade", "weapon_plasma_cannon"])
	check(p.remaining_revives == 0, "weapon and bond refresh cannot replenish spent revive")
	bank.apply_finance_operation("deposit", 50)
	bank.begin_wave(1)
	bank.settle_interest()
	check(p.remaining_revives == 0, "finance and derived-stat refresh cannot replenish spent revive")
	# A genuinely new source must still grant its charge after the seed is spent.
	bank.prepare_wave(2)
	p.add_relic("relic_bankruptcy_reorg")
	bank.apply_finance_operation("withdraw", bank.principal)
	check(p.remaining_revives == 1, "new bankruptcy reward grants one new revive")
	p._invincibility_timer = 0.0
	p.take_damage(99999)
	check(p.alive and p.remaining_revives == 0 and p.get_stat("divinity") == 40, "second genuine charge is consumed normally")
	p.relic_system.refresh_effects()
	check(p.remaining_revives == 0, "refresh preserves both spent charges")
	p._invincibility_timer = 0.0
	p.take_damage(99999)
	check(not p.alive, "no unearned third revive")
	p.free()
	p = make_player()
	p.add_relic("relic_costly_seed_of_life")
	check(p.remaining_revives == 1, "new run can acquire a fresh seed charge")
	p.free()


func _test_contract() -> void:
	for amount in [0, 49, 50]:
		var p := make_player()
		var bank := make_bank(p)
		bank.deposit(1000, true, "gift")
		p.add_relic("relic_high_yield_contract")
		check(bank.get_interest_rate() == 5 and bank.get_estimated_interest() == 50, "gift principal never qualifies contract")
		var preview_player := p.create_stat_preview_copy()
		var preview := bank.create_preview_copy(preview_player)
		if amount > 0:
			preview.apply_finance_operation("deposit", amount)
			bank.apply_finance_operation("deposit", amount)
		check(preview.get_interest_rate() == bank.get_interest_rate() and preview.principal == bank.principal, "deposit preview matches committed conditional rate")
		preview_player.free()
		var payload := bank.build_finance_popup_payload()
		check(payload.has_high_yield_contract and payload.deposit_bonus_rate == 6 and payload.deposit_bonus_active == (amount >= 50), "contract UI exposes bonus eligibility")
		check(bank.get_interest_rate() == (11 if amount >= 50 else 5), "contract exact 49/50 boundary")
		var popup := load("res://scenes/ui/finance/finance_popup.tscn").instantiate() as FinancePopup
		add_child(popup)
		popup.configure(payload)
		check(popup._contract.text.contains("已 +6") if amount >= 50 else popup._contract.text.contains("仍正常结息"), "finance UI describes the actual bonus rule")
		popup.free()
		bank.begin_wave(1)
		var result := bank.settle_interest()
		check(result.success and not result.blocked and result.gain == (116 if amount >= 50 else (53 if amount == 49 else 50)), "qualified bonus or ordinary interest pays correctly")
		bank.prepare_wave(2)
		check(bank.get_interest_rate() == 5 and not bank.build_finance_popup_payload().deposit_bonus_active, "new wave clears conditional bonus without changing permanent rates")
		bank.begin_wave(2)
		bank.deposit(50)
		check(bank.get_interest_rate() == 5, "deposit after combat starts cannot qualify retroactively")
		p.free()
	var p := make_player()
	var bank := make_bank(p)
	bank.apply_finance_operation("deposit", 50)
	p.add_relic("relic_high_yield_contract")
	check(bank.get_interest_rate() == 11, "buying contract after a valid preparatory deposit qualifies")
	p.free()


func _test_combat_and_limits() -> void:
	for record in DataRegistry.get_table("weapons"):
		var p := make_player()
		var w := WeaponInstance.new()
		w.initialize(str(record.id), p)
		var before := hit_expectation(w)
		p.add_relic("relic_judgment_eye_pendant")
		check(hit_expectation(w) > before, "judgment eye improves base expected hit: " + str(record.id))
		p.free()
		p = make_player()
		w = WeaponInstance.new()
		w.initialize(str(record.id), p)
		before = hit_expectation(w)
		var interval := w.get_actual_attack_interval_seconds()
		p.add_relic("relic_gale_roulette")
		check(w.get_stat("damage_percent") == -5 and w.get_stat("attack_speed") == 18 and w.get_actual_attack_interval_seconds() < interval, "confirmed gale speed and cost reach every damage type: " + str(record.id))
		check(hit_expectation(w) <= before, "gale shorter cooldown retains its per-hit damage tradeoff: " + str(record.id))
		p.free()
	var p := make_player()
	var bank := make_bank(p)
	bank.prepare_wave(10)
	p.add_relic("relic_fixed_deposit_certificate")
	check(bank.principal == 200, "first certificate pays 200 at wave ten")
	var available := ShopOfferGenerator.new().build_shop_candidate_pool({"owned_relic_counts": p.get_relic_counts()})
	check(available.any(func(offer): return offer.get("target_id", "") == "relic_fixed_deposit_certificate"), "certificate remains obtainable below five copies")
	for copy in range(2, 6):
		check(p.add_relic("relic_fixed_deposit_certificate") and bank.principal == copy * 200, "certificate acquisition pays once for copy %d" % copy)
	check(not p.add_relic("relic_fixed_deposit_certificate") and bank.principal == 1000, "sixth certificate is rejected without granting principal")
	check(bank.apply_finance_operation("withdraw", 1000).success, "certificate principal remains normally withdrawable")
	check(p.add_relic("relic_split_crystal_warhead") and not p.add_relic("relic_split_crystal_warhead"), "split warhead cannot accumulate damage penalties through extra copies")
	var pool := ShopOfferGenerator.new().build_shop_candidate_pool({"owned_relic_counts": p.get_relic_counts()})
	check(pool.all(func(offer): return offer.get("target_id", "") not in ["relic_split_crystal_warhead", "relic_fixed_deposit_certificate"]), "both new limits remove owned relics from shop candidates")
	p.free()


func _test_offer_weight_decay() -> void:
	var generator := ShopOfferGenerator.new()
	# The duplicate decay rule is data-optional, so the formula is covered directly.
	var synthetic := {"offer_weight_decay_percent": 75, "offer_weight_floor": 10}
	check(generator.get_relic_offer_weight(synthetic, 0) == 100, "unowned duplicate keeps the full candidate weight")
	for expected in [[1, 75], [2, 56], [3, 42], [5, 24], [8, 10], [12, 10]]:
		check(generator.get_relic_offer_weight(synthetic, int(expected[0])) == int(expected[1]), "duplicate weight decays to %d at %d copies" % [int(expected[1]), int(expected[0])])
	var previous := 1000
	for owned in range(0, 13):
		var weight := generator.get_relic_offer_weight(synthetic, owned)
		check(weight <= previous and weight >= 10, "duplicate weight never rises and respects the floor at %d copies" % owned)
		previous = weight
	var plain := DataRegistry.get_record("relics", "relic_piggy_bank")
	check(generator.get_relic_offer_weight(plain, 0) == 100 and generator.get_relic_offer_weight(plain, 9) == 100, "unconfigured relic keeps a flat candidate weight")
	# Shipped hold caps bound the structural stats.
	for expected_cap in [
		["relic_twin_chamber_magazine", 1], ["relic_split_crystal_warhead", 1],
		["relic_goblin_trade_charter", 2], ["relic_void_market_key", 2],
		["relic_expanded_backpack_strap", 4], ["relic_void_storage_casket", 4],
	]:
		check(int(DataRegistry.get_record("relics", str(expected_cap[0])).get("max_stack", -1)) == int(expected_cap[1]), "shipped hold cap: " + str(expected_cap[0]))
	# Soft limits: a relic that raises the stat loses weight as the live value grows.
	var charter := DataRegistry.get_record("relics", "relic_goblin_trade_charter")
	check(generator.get_relic_offer_weight(charter, 0, {"shop_offer_count_bonus": 0.0}) == 100, "shop bonus keeps full weight at zero")
	var raised_weight := generator.get_relic_offer_weight(charter, 0, {"shop_offer_count_bonus": 2.0})
	check(raised_weight >= 1 and raised_weight < 100, "shop bonus loses weight as the bonus grows")
	var manager := DataRegistry.get_record("relics", "relic_finance_manager")
	check(generator.get_relic_offer_weight(manager, 0, {"interest_rate": 15.0}) < generator.get_relic_offer_weight(manager, 0, {"interest_rate": 6.0}), "interest relic loses weight as the rate grows")
	# 每秒护盾同样只压供给，不压数值：叠得越高，相关遗物越难再刷出来。
	var crystal := DataRegistry.get_record("relics", "relic_barrier_crystal")
	var tentacle := DataRegistry.get_record("relics", "relic_void_tentacle")
	check(generator.get_soft_stat_gate_percent(crystal, {"shield_regen": 0.2}) == 100, "first barrier crystal keeps full candidate weight")
	check(generator.get_soft_stat_gate_percent(tentacle, {"shield_regen": 0.5}) == 100, "one void tentacle keeps full candidate weight")
	check(generator.get_soft_stat_gate_percent(tentacle, {"shield_regen": 1.0}) == 70, "shield regen relics lose 15 percent per 0.25/s past the knee")
	check(generator.get_soft_stat_gate_percent(crystal, {"shield_regen": 2.0}) == 10, "stacked shield regen rests on the 10 percent supply floor")
	var shield_weights := []
	for value in [0.0, 0.5, 0.75, 1.0, 1.5, 2.0, 4.0]:
		shield_weights.append(generator.get_relic_offer_weight(tentacle, 0, {"shield_regen": value}))
	var shield_decreasing := true
	for index in range(1, shield_weights.size()):
		shield_decreasing = shield_decreasing and int(shield_weights[index]) <= int(shield_weights[index - 1])
	check(shield_decreasing and int(shield_weights[0]) == 100 and int(shield_weights[-1]) == 10, "shield regen supply shrinks monotonically as the stat stacks")
	check(generator.get_relic_offer_weight(crystal, 0, {"shield_regen": 0.4}) == 100, "low shield regen never starts the supply decay")
	check(ShopOfferGenerator.SOFT_STAT_GATE_RULES.has("shield_regen"), "shield regen stays registered as a soft supply limit")
	check((crystal.get("tags", []) as Array).has("stat_gate") and (tentacle.get("tags", []) as Array).has("stat_gate"), "both shield regen relics opt into the supply gate")
	# Relics that LOWER a listed stat are excluded from the soft rule on purpose.
	var cup := DataRegistry.get_record("relics", "relic_holy_silver_cup")
	var ledger := DataRegistry.get_record("relics", "relic_travelers_ledger")
	check(generator.get_soft_stat_gate_percent(cup, {"interest_rate": 30.0}) == 100, "rate penalty relic keeps its flat weight")
	check(generator.get_soft_stat_gate_percent(ledger, {"load_capacity": 300.0}) == 100, "load penalty relic keeps its flat weight")
	# Hard floors: predicted value below the floor removes the relic from the pool.
	var floor_pool := generator.build_shop_candidate_pool({"luck": 350, "move_speed": 80.0})
	check(floor_pool.all(func(offer): return str(offer.get("target_id", "")) != "relic_expanded_backpack_strap"), "backpack strap is withheld at the move speed floor")
	var healthy_pool := generator.build_shop_candidate_pool({"luck": 350, "move_speed": 140.0})
	check(healthy_pool.any(func(offer): return str(offer.get("target_id", "")) == "relic_expanded_backpack_strap"), "backpack strap stays available above the floor")
	var pickup_pool := generator.build_shop_candidate_pool({"luck": 350, "pickup_radius": 105.0})
	check(pickup_pool.all(func(offer): return str(offer.get("target_id", "")) != "relic_cracked_stone_bullet"), "stone bullet is withheld when pickup would drop below its floor")
	var hp_pool := generator.build_shop_candidate_pool({"luck": 350, "max_hp": 8.0})
	check(hp_pool.all(func(offer): return str(offer.get("target_id", "")) != "relic_corroded_blowpipe"), "blowpipe is withheld when max health would drop below its floor")
	var legacy_pool := generator.build_shop_candidate_pool({"luck": 350})
	check(legacy_pool.any(func(offer): return str(offer.get("target_id", "")) == "relic_corroded_blowpipe"), "missing live stats keep the previous offer behaviour")
	var gated_pool := generator.build_shop_candidate_pool({"interest_rate": 15.0})
	var gated_manager := gated_pool.filter(func(offer): return str(offer.get("target_id", "")) == "relic_finance_manager")
	check(gated_manager.size() == 1 and int(gated_manager[0].get("weight", 0)) < 100, "candidate pool applies the soft interest weight")
	# Interest multipliers are capped so the bank build cannot snowball forever.
	var dividend := DataRegistry.get_record("relics", "relic_dividend_check")
	check(int(dividend.get("max_stack", 0)) == 8 and int(dividend.runtime_effects[0].get("double_chance_percent", 0)) == 10, "dividend ticket caps at eight copies and rolls ten percent per copy")
	check(int(DataRegistry.get_record("relics", "relic_compound_interest_tome").get("max_stack", 0)) == 8, "compound tome caps at eight copies")


func _test_validation() -> void:
	for bad in [
		{"trigger": "derived", "effect": "interest_rate_on_wave_deposit", "value": 6},
		{"trigger": "derived", "effect": "interest_rate_on_wave_deposit", "minimum_deposit": 0, "value": 6},
		{"trigger": "wave_end", "effect": "interest_rate_on_wave_deposit", "minimum_deposit": 50, "value": 6},
	]:
		var validator := DataValidator.new()
		validator._validate_relic_runtime_effect(bad, "contract")
		check(not validator.errors.is_empty(), "reject malformed conditional interest configuration")
	for bad_rule in [
		{"offer_weight_decay_percent": 0},
		{"offer_weight_decay_percent": 100},
		{"offer_weight_decay_percent": 60, "offer_weight_floor": 0},
		{"offer_weight_decay_percent": "60"},
		{"offer_weight_decay_percent": 60.5},
	]:
		var rule_validator := DataValidator.new()
		rule_validator._validate_relic_offer_weight_rule(bad_rule, "relic")
		check(not rule_validator.errors.is_empty(), "reject malformed duplicate weight rule: " + JSON.stringify(bad_rule))
	var good_rule := DataValidator.new()
	good_rule._validate_relic_offer_weight_rule({"offer_weight_decay_percent": 75, "offer_weight_floor": 10}, "relic")
	check(good_rule.errors.is_empty() and good_rule.warnings.is_empty(), "accept the shipped duplicate weight rule")
	good_rule = DataValidator.new()
	good_rule._validate_relic_offer_weight_rule({"offer_weight_floor": 4}, "relic")
	check(good_rule.warnings.size() == 1, "warn about a floor without a decay")
