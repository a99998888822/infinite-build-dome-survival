extends Node
## Review harness: renders the game UI with the icon sheet and captures it.
##
## Usage (GPU, private desktop):
##   --scene res://scenes/tests/ui_icon_set_review.tscn -- --capture-dir=res://...
## Optional --mobile-ui switches the phone layout before the UI is built.
## Optional --canvas-scale=2.0 pins the window content scale factor for the run.
## Optional --window-size=3840x2160 emulates a larger display at that scale.

var capture_dir := ""
var canvas_scale := 0.0
var window_size := ""
var checks := 0
var failures := 0


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--capture-dir="): capture_dir = arg.trim_prefix("--capture-dir=")
		elif arg.begins_with("--canvas-scale="): canvas_scale = float(arg.trim_prefix("--canvas-scale="))
		elif arg.begins_with("--window-size="): window_size = arg.trim_prefix("--window-size=")
	_run.call_deferred()


func frames(count := 6) -> void:
	for i in count: await get_tree().process_frame


func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok: failures += 1
	print("PASS " if ok else "FAIL ", label)


func _run() -> void:
	L10n.set_locale("zh_CN", false)
	CampProgression.begin_transient_session()
	if not window_size.is_empty():
		var parts := window_size.split("x")
		if parts.size() == 2:
			get_tree().root.size = Vector2i(int(parts[0]), int(parts[1]))
	if canvas_scale > 0.0:
		get_tree().root.content_scale_factor = canvas_scale
		print("REVIEW canvas scale=%.2f window=%s logical=%s" % [canvas_scale, get_tree().root.size, get_tree().root.get_visible_rect().size])
	check(UiIconSheet.stat_size() > 0, "icon sheet ready")
	print("REVIEW stat=%d total=%d menu=%d" % [UiIconSheet.stat_size(), UiIconSheet.total_size(), UiIconSheet.menu_size()])
	CampProgression.set_camp_currency(1234)
	var game := load("res://scenes/core/game_root.tscn").instantiate() as GameRoot
	get_tree().root.add_child(game)
	get_tree().current_scene = game
	await frames(14)
	await capture("01_menu")
	var flow := game.get_main_flow_coordinator()
	flow.enter_talents_flow()
	await frames(10)
	var page := game.get_node("UiRoot/CampBlueprintUIController") as CampBlueprintUIController
	check(page != null and page.visible, "talent page open")
	await capture("02_talents")
	page._on_back_pressed()
	await frames(6)
	var report := RunSettlement.build({
		"run_id": "icon-set-review",
		"waves": 8, "kills": 1800, "gold": 120000, "interest": 16000,
		"max_hit": 4200, "damage": 1200000, "seconds": 600,
		"has_advice": true, "followed": true,
		"monsters": {"enemy_mutated_grub": 1400, "enemy_echo_bat": 370,
			"enemy_elite_rusher": 18, "enemy_underworld_wolf": 12},
	}, false, "2")
	report["end_wave"] = 9
	report["paid"] = true
	var panel := game.find_child("BattleResultPanel", true, false) as RunSettlementPanel
	check(panel != null, "settlement panel present")
	if panel != null:
		panel.show()
		panel.present(report)
		panel.skip()
		await frames(6)
		check(panel._total_icon.size == Vector2.ONE * UiIconSheet.total_display_size(), "total icon draws at its display size")
		check(panel._total_icon.texture.get_size() == Vector2.ONE * UiIconSheet.total_size(), "total icon region matches the sheet")
		check(panel._rows[0].icon.size == Vector2.ONE * UiIconSheet.stat_size(), "row icon is 1:1 with the set")
		await capture("03_settlement")
	print("ICON_SET_REVIEW_DONE checks=%d failures=%d" % [checks, failures])
	game.queue_free()
	CampProgression.end_transient_session()
	await frames(4)
	get_tree().quit(1 if failures else 0)


func capture(name: String) -> void:
	if capture_dir.is_empty() or DisplayServer.get_name() == "headless":
		return
	DirAccess.make_dir_recursive_absolute(capture_dir)
	await frames(2)
	await RenderingServer.frame_post_draw
	var path := capture_dir.path_join("%s.png" % name)
	check(get_tree().root.get_texture().get_image().save_png(path) == OK, "captured " + path)
