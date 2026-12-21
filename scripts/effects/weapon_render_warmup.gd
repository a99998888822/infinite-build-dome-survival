extends RefCounted
## Render-only first-use resources, drawn beneath the dungeon entry curtain.
const COOLDOWN = preload("res://shaders/ui/weapon_cooldown.gdshader")
const KINDS: Array[String] = ["cooldown", "arrow"]


static func prepare(parent: Node2D, kind: String) -> void:
	if kind == "cooldown":
		# The HUD keeps this material hidden until the first cast. Submit its
		# real ColorRect path under the curtain without changing weapon state.
		var mask := ColorRect.new()
		mask.name = "CooldownRenderWarmup"
		mask.size = Vector2(48, 48)
		mask.mouse_filter = Control.MOUSE_FILTER_IGNORE
		mask.material = ShaderMaterial.new()
		mask.material.shader = COOLDOWN
		mask.material.set_shader_parameter("remaining", 0.5)
		parent.add_child(mask)
		return
	if kind == "arrow":
		var sprite := Sprite2D.new()
		sprite.texture = preload("res://assets/effects/approved_weapons/arrow.png")
		sprite.region_enabled = true
		sprite.region_rect = Rect2(Vector2.ZERO, Vector2(92, 20))
		sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		parent.add_child(sprite)
