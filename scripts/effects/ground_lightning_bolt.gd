extends "res://scripts/effects/lightning_pixel_bolt.gd"
## Ground-only accents share the bolt clock and own no damage or timers.
## The strike is one trunk: side branches are gone, and every row rectangle gains
## one pixel so a 2px cell reads as a 3px stroke (1.5x) on the same grid.

## Pixels added to each merged row; 2px cell + 1px = 3px stroke.
const STROKE_EXTRA_PX := 1
var echo := false
## Kept so callers can still iterate accents; the strike no longer builds any.
var forks: Array[Node2D] = []
var impact: Node2D


func build(instanced := false) -> void:
	stroke_extra_px = STROKE_EXTRA_PX
	super.build(instanced)
	if points.size() < 3 or echo:
		return
	impact = Node2D.new()
	impact.name = "GroundLightningCore"
	impact.position = points[-1]
	CombatRenderWorld.set_world_layer(impact, CombatRenderWorld.IMPACT_Z)
	add_child(impact)
	impact.draw.connect(_draw_impact)


func advance_flash(age: float) -> void:
	if is_instance_valid(impact):
		impact.modulate.a = 1.0 - smoothstep(0.025, 0.10, age)


func _draw_impact() -> void:
	var edge := Color(0.60, 0.84, 1.0, 0.72 * base_alpha)
	impact.draw_rect(Rect2(-7, -2, 14, 4), edge)
	impact.draw_rect(Rect2(-2, -7, 4, 14), edge)
	impact.draw_rect(Rect2(-3, -3, 6, 6), Color(1.0, 1.0, 1.0, base_alpha))
