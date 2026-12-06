extends Node
## GPU review of the fully unlocked talent tree. Uses a transient save only and
## never touches the player's progression or unlock state.

var output := "res://artifacts/reviews/talent_tree_all_lit"
var game: GameRoot
var page: CampBlueprintUIController
var checks := 0
var failures := 0
var captures: Array[String] = []


func _ready() -> void:
	WindowSettings._startup_applied = true
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--capture-dir="): output = argument.trim_prefix("--capture-dir=")
	_run.call_deferred()


func frames(count := 12) -> void:
	for index in count: await get_tree().process_frame


func check(ok: bool, note: String) -> void:
	checks += 1
	if not ok: failures += 1
	print("PASS " if ok else "FAIL ", note)


func capture(id: String) -> void:
	await frames(14)
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		check(get_viewport().get_texture().get_image().save_png(output.path_join(id + ".png")) == OK, "saved " + id)
		captures.append(id + ".png")
	print("TALENT_ALL_LIT_CAPTURE ", id)


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(output)
	CampProgression.begin_transient_session()
	L10n.set_locale("zh_CN", false)
	CampProgression.state = CampProgression._build_default_state()
	# Every facility at its maximum tier and every node at its maximum level.
	for building: Dictionary in CampProgression.get_building_records():
		var building_id := str(building.id)
		CampProgression.state.building_levels[building_id] = CampProgression.get_building_max_level(building_id)
		for option: Dictionary in building.get("upgrade_options", []):
			CampProgression.state.upgrade_levels[str(option.id)] = int(option.max_level)
	CampProgression.set_camp_currency(888)
	get_tree().root.size = Vector2i(1920, 1080)
	game = load("res://scenes/core/game_root.tscn").instantiate() as GameRoot
	get_tree().root.add_child(game)
	get_tree().current_scene = game
	await frames(20)
	game.get_main_flow_coordinator().enter_talents_flow()
	await frames(20)
	page = game.get_node("UiRoot/CampBlueprintUIController") as CampBlueprintUIController
	page.show_talents_page()
	await frames(10)
	check(page.visible, "talent page opened")
	var lit := 0
	for id in page._nodes:
		if page._nodes[id].lit: lit += 1
	check(lit == page._nodes.size() and lit == 40, "all forty nodes lit: " + str(lit))
	_check_connections()
	page.select_node("")
	await capture("01_talents_all_lit_1920")
	page._summary_panel.hide()
	page._back_button.hide()
	page._hint.hide()
	_fit_tree()
	await capture("02_talents_tree_overview_1920")
	page._summary_panel.show()
	page._back_button.show()
	page._hint.show()
	page._zoom = 1.0
	page._pan = Vector2.ZERO
	page._apply_view()
	page.select_node("camp_upgrade_unlock_meteor_flail")
	await capture("03_weapon_unlock_detail_1920")
	page.select_node("camp_upgrade_weapon_damage")
	await capture("04_talent_detail_1920")
	FileAccess.open(output.path_join("verification.json"), FileAccess.WRITE).store_string(JSON.stringify({
		"checks": checks, "failures": failures, "captures": captures, "lit_nodes": lit,
		"note": "Transient save: every facility and talent at maximum level; currency set to 888 for display only.",
	}, "\t"))
	game.queue_free()
	await frames(8)
	AudioManager.stop_bgm()
	AudioManager.stop_combat_sfx()
	CampProgression.end_transient_session()
	print("TALENT_ALL_LIT_REVIEW checks=", checks, " failures=", failures)
	get_tree().quit(0 if failures == 0 else 1)


func _check_connections() -> void:
	var edges := page._tree.edges
	check(edges.size() == 34, "all 34 connections are drawn")
	var minimum_gap := INF
	var crosses_node := false
	for index in edges.size():
		var edge := edges[index]
		for other_index in range(index + 1, edges.size()):
			var other := edges[other_index]
			if Geometry2D.segment_intersects_segment(edge.from, edge.to, other.from, other.to) != null:
				minimum_gap = 0.0
			for pair: Array in [[edge.from, other.from, other.to], [edge.to, other.from, other.to],
					[other.from, edge.from, edge.to], [other.to, edge.from, edge.to]]:
				var point: Vector2 = pair[0]
				minimum_gap = minf(minimum_gap, point.distance_to(Geometry2D.get_closest_point_to_segment(point, pair[1], pair[2])))
		for node: TalentNodeButton in page._nodes.values():
			var center := node.position + node.size * 0.5
			var nearest := Geometry2D.get_closest_point_to_segment(center, edge.from, edge.to)
			crosses_node = crosses_node or center.distance_to(nearest) < node.size.x * 0.5 + 2.0
	check(minimum_gap > 4.0, "straight connections clear each other (%.1f px minimum)" % minimum_gap)
	check(not crosses_node, "connections stay outside every node frame")


func _fit_tree() -> void:
	# Fit the complete tree below the heading for the layout review.
	var minimum := Vector2(INF, INF)
	var maximum := Vector2(-INF, -INF)
	for id in page._records:
		var point: Array = page._records[id].get("tree_position", [0, 0])
		var center := Vector2(float(point[0]), float(point[1])) * CampBlueprintUIController.NODE_SPACING
		minimum = Vector2(minf(minimum.x, center.x), minf(minimum.y, center.y))
		maximum = Vector2(maxf(maximum.x, center.x), maxf(maximum.y, center.y))
	var extent := (maximum - minimum) + Vector2(150, 170)
	var viewport := page._content.size
	page._zoom = minf(viewport.x * 0.9 / extent.x, viewport.y * 0.83 / extent.y)
	var center := (minimum + maximum) * 0.5
	var desired := Vector2(viewport.x * 0.5, viewport.y * 0.55)
	var base := viewport * Vector2(0.47, 0.61) + Vector2(-0.733333, 0.133333)
	page._pan = desired - base - center * page._zoom
	page._apply_view()
