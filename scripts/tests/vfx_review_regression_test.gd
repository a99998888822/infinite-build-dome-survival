extends "res://scripts/tests/weapon_trio_test.gd"
## Review regressions: rock-to-debris geometry and mixed-age batched numbers.
const ROCK_VFX = preload("res://scripts/effects/approved_weapon_vfx.gd")
const ROCK_FRAMES = preload("res://scripts/effects/approved_weapon_frames.gd")
const NUMBER_LAYER = preload("res://scripts/effects/damage_number_layer.gd")
var _pixel_comparison_completed := false


func _run() -> void:
	CampProgression.begin_transient_session()
	for cast_origin in [Vector2.ZERO, Vector2(1033, -537)]:
		for visual_scale in [0.5, 1.0, 2.0]:
			await fixture(HAMMER, [], ["scroll_split"])
			weapon.pattern_size_scale = visual_scale
			var quake := hammer()
			quake.global_position = cast_origin
			advance(quake, quake.appear + quake.slam + 0.01)
			check(quake.nodes.any(func(n): return bool(n.child)), "real hammer emits split branches")
			for node in quake.nodes:
				var key := ROCK_VFX.rock_key(node.point, node.direction, node.length, node.child)
				check(node.debris.key == key, "standing and broken rock share art at %s scale=%s" % [cast_origin, visual_scale])
				var definition: Dictionary = ROCK_FRAMES.DEFINITIONS[key]
				var total_width := 0.0
				var slices_match := true
				for piece in node.debris.slices:
					total_width += float(piece.size.x)
					slices_match = slices_match and is_equal_approx(piece.size.y, float(definition.size[1]) * visual_scale)
					slices_match = slices_match and is_equal_approx(piece.local.y, float(definition.origin[1]) * visual_scale)
				check(slices_match and is_equal_approx(total_width, float(definition.size[0]) * node.length / 107.0 * visual_scale), "slices preserve full scaled rock bounds")
	if DisplayServer.get_name() != "headless":
		await _mixed_numbers()
		check(_pixel_comparison_completed, "GPU comparison runs to completion")
	else:
		print("SKIP mixed-number pixel comparison requires GPU")
	host.queue_free()
	await frames()
	CampProgression.end_transient_session()
	print("VFX_REVIEW_REGRESSION checks=%d failures=%d" % [checks, failures])
	get_tree().quit(1 if failures else 0)


func _number(parent: Node, at: Vector2, pop_scale: float) -> void:
	var number := EnemyController._acquire_damage_number(parent, "99999", EnemyController._get_damage_number_theme(99999, false))
	EnemyController._copy_number_style(number, number.theme)
	number.display_text = number.text
	number.text = ""
	number.size = EnemyController.DAMAGE_NUMBER_SIZE
	number.position = at
	number.scale = Vector2.ONE * pop_scale
	number.active = true
	EnemyController.active_damage_numbers += 1
	NUMBER_LAYER.for_parent(parent)


func _mixed_numbers() -> void:
	var views: Array[SubViewport] = []
	for mixed in [false, true]:
		var view := SubViewport.new()
		view.size = Vector2i(640, 400)
		view.transparent_bg = true
		view.world_2d = World2D.new()
		view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		add_child(view)
		views.append(view)
		_number(view, Vector2(70, 80), 1.0)
		if mixed:
			_number(view, Vector2(420, 230), 0.85)
	await frames()
	await RenderingServer.frame_post_draw
	var rect := Rect2i(0, 0, 320, 180)
	var baseline := views[0].get_texture().get_image().get_region(rect)
	var mixed := views[1].get_texture().get_image().get_region(rect)
	check(not baseline.is_invisible(), "reference actually contains rendered number glyphs")
	check(baseline.get_data() == mixed.get_data(), "newborn scaled outlines never transform steady number fills")
	_pixel_comparison_completed = true
	for view in views:
		view.queue_free()
	await frames()
