extends Node
## Payout table for the four-line Talent Point settlement and its production panel.
## Runs only the production settlement formula and its production panel.

const CASES := [
	{"label": "第2波阵亡 0金币 / 900单次 / 3千总伤", "waves": 1, "gold": 0, "interest": 0, "max_hit": 900, "damage": 3000, "victory": false, "difficulty": "1"},
	{"label": "第4波阵亡 1.2万金币 / 5千单次 / 12万总伤", "waves": 3, "gold": 9000, "interest": 3000, "max_hit": 5400, "damage": 120000, "victory": false, "difficulty": "1"},
	{"label": "第8波阵亡 4万金币 / 1.2万单次 / 120万总伤", "waves": 7, "gold": 40000, "interest": 0, "max_hit": 12345, "damage": 1234567, "victory": false, "difficulty": "1"},
	{"label": "通关12波 12万金币 / 3万单次 / 300万总伤", "waves": 12, "gold": 120000, "interest": 0, "max_hit": 30000, "damage": 3000000, "victory": true, "difficulty": "1"},
	{"label": "第1波阵亡（难度3）", "waves": 0, "gold": 0, "interest": 0, "max_hit": 900, "damage": 3000, "victory": false, "difficulty": "3"},
	{"label": "通关12波（难度3）", "waves": 12, "gold": 120000, "interest": 0, "max_hit": 30000, "damage": 3000000, "victory": true, "difficulty": "3"},
]

var output := ""
var checks := 0
var failures := 0
var rows: Array[Dictionary] = []


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--capture-dir="): output = arg.trim_prefix("--capture-dir=")
	_run.call_deferred()


func frames(count := 4) -> void:
	for i in count: await get_tree().process_frame


func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok: failures += 1
	print("PASS " if ok else "FAIL ", label)


func _run() -> void:
	CampProgression.begin_transient_session()
	L10n.set_locale("zh_CN", false)
	var panel: RunSettlementPanel = null
	if not output.is_empty():
		DirAccess.make_dir_recursive_absolute(output)
		panel = _make_panel()
	for entry in CASES:
		var stats := {"run_id": "payout_" + str(rows.size()), "waves": int(entry.waves), "gold": int(entry.gold),
			"interest": int(entry.interest), "max_hit": int(entry.max_hit), "damage": int(entry.damage),
			"seconds": 0.0, "has_advice": false}
		var report := RunSettlement.build(stats, bool(entry.victory), str(entry.difficulty))
		var base := int(report.base_talent_points)
		var multiplier := float(report.reward_multiplier)
		var row := {"label": String(entry.label), "base": base, "multiplier": multiplier,
			"waves": int(report.contributions[0]), "gold": int(report.contributions[1]),
			"max_hit": int(report.contributions[2]), "damage": int(report.contributions[3]),
			"talent_points": int(report.talent_points), "victory": bool(report.victory),
			"difficulty": String(entry.difficulty), "tier": int(report.difficulty_tier)}
		rows.append(row)
		print("PAYOUT %s | tier=%d waves=%d gold=%d hit=%d dmg=%d | base=%d x%.2f | now=%d" % [
			row.label, row.tier, row.waves, row.gold, row.max_hit, row.damage, base, multiplier, row.talent_points])
		check(int(report.talent_points) == roundi(float(base) * multiplier), "outcome multiplier applies once to the subtotal: " + row.label)
		check(int(report.contributions[0]) == int(entry.waves) * RunSettlement.points_per_wave(RunSettlement.configuration()) * int(report.difficulty_tier), "waves pay per-wave points x difficulty x waves: " + row.label)
		check(not report.has("compensation"), "receipt carries no compensation: " + row.label)
		var retreat := RunSettlement.build(stats, false, str(entry.difficulty), true)
		check(int(retreat.talent_points) == roundi(float(base) * 0.6), "retreat matches a defeat of the same run: " + row.label)
		if bool(entry.victory):
			check(int(report.talent_points) == base, "victory keeps the whole subtotal: " + row.label)
		else:
			check(int(report.talent_points) == roundi(float(base) * 0.6), "defeat keeps sixty percent: " + row.label)
		if not output.is_empty() and panel != null:
			report["paid"] = true
			panel.present(report)
			panel.seek(30)
			await frames(3)
			await capture(panel, "payout_" + str(rows.size()))
	var first := rows[0]
	var clear_case := rows[3]
	var hard_clear := rows[5]
	check(int(first.talent_points) < int(clear_case.talent_points) and int(clear_case.talent_points) < int(hard_clear.talent_points), "a later clear and a harder difficulty always pay more")
	check(int(clear_case.gold) == 480 and int(clear_case.max_hit) == 168 and int(clear_case.damage) == 240, "six-digit gold, five-digit hit and seven-digit damage pay 480 / 168 / 240")
	_report()
	if panel != null: panel.queue_free()
	await frames(2)
	CampProgression.end_transient_session()
	print("SETTLEMENT_PAYOUT_REVIEW checks=%d failures=%d rows=%d" % [checks, failures, rows.size()])
	get_tree().quit(0 if failures == 0 else 1)


func _make_panel() -> RunSettlementPanel:
	var layer := CanvasLayer.new()
	layer.layer = 95
	add_child(layer)
	var panel := RunSettlementPanel.new()
	panel.sound_enabled = false
	panel.set_process(false)
	layer.add_child(panel)
	return panel


func capture(panel: RunSettlementPanel, name: String) -> void:
	if output.is_empty() or DisplayServer.get_name() == "headless": return
	await RenderingServer.frame_post_draw
	check(get_tree().root.get_texture().get_image().save_png(output.path_join(name + ".png")) == OK, "GPU " + name + " " + panel._conversion.text)


func _report() -> void:
	if output.is_empty(): return
	var file := FileAccess.open(output.path_join("payout_review.json"), FileAccess.WRITE)
	var config := RunSettlement.configuration()
	file.store_string(JSON.stringify({"difficulty": config.get("difficulty", {}), "gradients": config.get("gradients", {}),
		"outcome_multipliers": config.get("outcome_multipliers", {}), "rows": rows}, "\t"))
