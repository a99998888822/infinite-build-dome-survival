extends Sprite2D
class_name MobilityAtlasEffect
## Shared imported PNGs. One sprite per effect, no procedural particles or polygons.
const CLIPS := {
	"dash_trail": [preload("res://assets/sprites/weapons/mobility/dash_trail.png"), Vector2(128,64), 8, 24.0, Vector2(118,32)],
	"dash_circle": [preload("res://assets/sprites/weapons/mobility/dash_circle.png"), Vector2(160,160), 10, 48.0, Vector2(80,80)],
	"pellet_hit": [preload("res://assets/sprites/weapons/effects/block_vfx/pellet_hit.png"), Vector2(64,64), 6, 24.0, Vector2(32,32)],
	"recoil_dust": [preload("res://assets/sprites/weapons/mobility/recoil_dust.png"), Vector2(128,64), 8, 20.0, Vector2(64,32)],
	"star_depart": [preload("res://assets/sprites/weapons/mobility/star_depart.png"), Vector2(96,128), 8, 24.0, Vector2(48,64)],
	"star_arrive": [preload("res://assets/sprites/weapons/mobility/star_arrive.png"), Vector2(96,128), 8, 24.0, Vector2(48,64)],
	"star_return": [preload("res://assets/sprites/weapons/mobility/star_return.png"), Vector2(96,128), 8, 24.0, Vector2(48,64)],
	"star_shockwave": [preload("res://assets/sprites/weapons/mobility/star_shockwave.png"), Vector2(160,160), 10, 24.0, Vector2(80,80)],
	"star_anchor": [preload("res://assets/sprites/weapons/mobility/star_anchor.png"), Vector2(128,128), 12, 12.0, Vector2(64,64)],
}
var weapon: WeaponInstance
var cancelled := false
var looping := false
var age := 0.0
var clip: Array
var follow: WeakRef

static func spawn(parent: Node, source: WeaponInstance, key: String, point: Vector2, angle: float = 0.0, dimensions: Vector2 = Vector2.ONE, loop: bool = false) -> MobilityAtlasEffect:
	var effect := MobilityAtlasEffect.new()
	effect.weapon = source
	effect.clip = CLIPS[key]
	effect.texture = effect.clip[0]
	effect.hframes = effect.clip[2]
	effect.offset = effect.clip[1] * 0.5 - effect.clip[4]
	effect.looping = loop
	effect.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	if key in ["dash_circle", "star_shockwave", "star_anchor", "recoil_dust"]:
		CombatRenderWorld.set_effect_layer(effect, -2)
	else:
		CombatRenderWorld.set_world_layer(effect, CombatRenderWorld.BACK_Z if key == "dash_trail" else CombatRenderWorld.IMPACT_Z)
	parent.add_child(effect)
	effect.add_to_group("weapon_runtime_effects")
	effect.global_position = point
	effect.rotation = angle
	effect.scale = dimensions
	preload("res://scripts/effects/aligned_atlas.gd").configure_sprite(effect,2.0)
	return effect

func _physics_process(delta: float) -> void:
	var profiled := FrameProfiler.begin()
	_physics_process_body(delta)
	FrameProfiler.finish(&"fx_mobility_atlas", profiled)


func _physics_process_body(delta: float) -> void:
	if cancelled: return
	if not is_instance_valid(weapon.owner_player) or not weapon.owner_player.alive:
		cancel()
		return
	if bool(GameGlobal.get_runtime_flag("battle_runtime_paused", false)): return
	age += delta
	var next := int(age * float(clip[3]))
	if not looping and next >= hframes:
		cancel()
		return
	if follow != null and is_instance_valid(follow.get_ref()):
		global_position = follow.get_ref().global_position
	next %= hframes
	if frame != next: frame = next
	preload("res://scripts/effects/aligned_atlas.gd").configure_sprite(self,2.0)

func cancel() -> void:
	cancelled = true
	hide()
	set_physics_process(false)
	queue_free()
