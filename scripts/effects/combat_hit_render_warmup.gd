extends RefCounted
## Render-only samples, owned by the opaque dungeon loading curtain.
const FIRE = preload("res://scripts/effects/pixel_fire_visual.gd")
const WHITE = preload("res://assets/shaders/enemy_hit_white.gdshader")

static func prepare(parent: Node2D, _weapons: Array, body_texture: Texture2D) -> void:
	# Status fire uses its own batch clock. Loading pauses the shared clock, so
	# explicitly submit the real fire batch.
	var fire := FIRE.new()
	parent.add_child(fire)
	fire.setup_single(Vector2(14, 22), 2)
	FIRE.clock.flush()
	# Hidden pooled Labels allocate nodes but never rasterize their glyphs.
	# Draw both sizes and every magnitude style before a crowd can be hit.
	for critical in [false, true]:
		for amount in [1, 100, 10000, 1000000]:
			var label := Label.new()
			label.theme = EnemyController._get_damage_number_theme(amount, critical)
			label.text = "0123456789"
			label.mouse_filter = Control.MOUSE_FILTER_IGNORE
			parent.add_child(label)
	if body_texture != null:
		var body := Sprite2D.new()
		body.texture = body_texture
		body.region_enabled = true
		body.region_rect = Rect2(Vector2.ZERO, body_texture.get_size().min(Vector2(96, 96)))
		var material := ShaderMaterial.new()
		material.shader = WHITE
		material.set_shader_parameter("white_amount", 1.0)
		body.material = material
		parent.add_child(body)
