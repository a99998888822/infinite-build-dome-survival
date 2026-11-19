extends RefCounted
## Earth-hammer ground shatter. The approved rock spikes erupt exactly as before
## for ROCK_TIME; at that instant the very same rock frame is split into pieces,
## which slide apart, drop onto the floor and fade out slowly. Because the pieces
## are slices of the drawn rock frame, the first shatter frame matches the last
## rock frame pixel for pixel. A few baked gravel chunks scatter outward on top.

const FRAMES = preload("res://scripts/effects/hammer_rock_debris_frames.gd")
const APPROVED = preload("res://scripts/effects/approved_weapon_frames.gd")
const ROCK_VFX = preload("res://scripts/effects/approved_weapon_vfx.gd")
const PIXEL = preload("res://scripts/effects/pixel_effect_draw.gd")
## Rock art is fully grown here; it would start sinking at 0.5 s. Frame 11 of the
## 18 Hz rock clip is the last frame that is drawn at this time.
const ROCK_TIME := 0.62
const BREAK_FRAME := 11
const SLICES_MAIN := 7
const SLICES_BRANCH := 4
const GRAVEL_MAIN := 3
const GRAVEL_BRANCH := 2
const DEBRIS_LIFE := 1.9
const LIFETIME := ROCK_TIME + DEBRIS_LIFE
const FADE := 0.8
const GRAVITY := 640.0
const STEP := TAU / float(FRAMES.ROTATIONS)
const DUST_COLOR := Color(0.63, 0.53, 0.40)
const DUST_TIME := 0.4
const SPRITE_REFERENCE := 107.0


static func piece_count(rays: int, child: bool) -> int:
	## Multi-ray casts share one visual budget instead of multiplying debris.
	var base := SLICES_BRANCH if child else SLICES_MAIN
	if rays <= 2:
		return base
	return maxi(1, roundi(float(base) * 2.0 / float(rays)))


static func build(point: Vector2, direction: Vector2, length: float, child: bool, visual_scale: float, pieces: int = 0) -> Dictionary:
	## Point is the same weapon-local anchor used to draw the standing rock.
	var seed_value := floori(point.dot(direction) / maxf(length, 1.0))
	var key: String = ROCK_VFX.rock_key(point, direction, length, child)
	var definition: Dictionary = APPROVED.DEFINITIONS[key]
	var extent := Vector2(definition.size[0], definition.size[1])
	var origin := Vector2(definition.origin[0], definition.origin[1])
	var columns := int(definition.columns)
	var frame := mini(BREAK_FRAME, int(definition.count) - 1)
	var source_origin := Vector2(frame % columns, frame / columns) * extent
	var art_scale := Vector2(length / SPRITE_REFERENCE, 1.0) * visual_scale
	var slice_total := pieces if pieces > 0 else (SLICES_BRANCH if child else SLICES_MAIN)
	# Uneven cut lines: the rock splits into different sized pieces, not combs.
	var cuts: Array[float] = [0.0]
	for index in range(1, slice_total):
		var jitter := absf(sin(seed_value * 6.91 + index * 4.37))
		cuts.append(extent.x * (float(index) / float(slice_total) + (jitter - 0.5) * 0.7 / float(slice_total)))
	cuts.append(extent.x)
	var slices: Array = []
	for index in slice_total:
		var a := absf(sin(seed_value * 4.17 + index * 2.71))
		var b := absf(cos(seed_value * 3.13 + index * 5.41))
		var c := absf(sin(seed_value * 8.27 + index * 1.29))
		var d := absf(cos(seed_value * 2.11 + index * 6.43))
		var width: float = cuts[index + 1] - cuts[index]
		# Pieces stay next to their own crack: a short slide and a short drop,
		# with independent directions so the spread is irregular.
		slices.append({
			"source": Rect2(source_origin + Vector2(cuts[index], 0.0), Vector2(width, extent.y)),
			"local": Vector2(origin.x + cuts[index], origin.y) * art_scale,
			"size": Vector2(width, extent.y) * art_scale,
			"drift": lerpf(-13.0, 13.0, a),
			"drop": lerpf(4.0, 18.0, b),
			"delay": a * 0.05 + index * 0.004,
			"hold": lerpf(0.28, 0.52, c),
			"fall_time": lerpf(0.36, 0.6, c),
			# Standing rock tips over as it crumbles, by a different angle each time.
			"topple": (1.0 if d > 0.45 else -1.0) * lerpf(0.55, 1.75, a),
			"topple_delay": lerpf(0.0, 0.2, b),
			"topple_time": lerpf(0.22, 0.46, d),
		})
	var gravel: Array = []
	var gravel_total := GRAVEL_BRANCH if child else GRAVEL_MAIN
	var side := Vector2(-direction.y, direction.x)
	for index in gravel_total:
		var c := absf(sin(seed_value * 5.73 + index * 3.19))
		var d := absf(sin(seed_value * 7.13 + index * 1.77))
		gravel.append({
			"origin": direction * lerpf(-0.16, 0.3, c) * length + side * lerpf(-8.0, 8.0, d),
			"launch": direction.rotated(deg_to_rad(lerpf(-88.0, 88.0, c))),
			"speed": lerpf(10.0, 30.0, d),
			"up": lerpf(60.0, 120.0, c) * clampf(visual_scale, 0.9, 1.35),
			"spin": lerpf(2.0, 5.0, d) * (1.0 if c > 0.5 else -1.0),
			"start_step": posmod(seed_value + index * 5, FRAMES.ROTATIONS),
			"hold": lerpf(0.14, 0.3, c),
			"delay": index * 0.02 + c * 0.02,
			"variant": posmod(seed_value + index * 3, FRAMES.VARIANTS),
		})
	return {"key": key, "frame": frame, "slices": slices, "gravel": gravel}


static func draw(canvas: CanvasItem, point: Vector2, direction: Vector2, debris: Dictionary, elapsed: float, clearance: float) -> void:
	var break_age := elapsed - ROCK_TIME
	if break_age < 0.0 or elapsed > LIFETIME or debris.is_empty():
		return
	canvas.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_draw_dust(canvas, point, direction, break_age)
	var texture: Texture2D = APPROVED.TEXTURES[debris.key]
	var pose := Transform2D(direction.angle(), point)
	for slice in debris.slices:
		var age := break_age - float(slice.delay)
		if age <= 0.0:
			continue
		var fall_time: float = slice.fall_time
		var fall := clampf(age / fall_time, 0.0, 1.0)
		var eased := 1.0 - pow(1.0 - fall, 2.6)
		var drift := float(slice.drift) * eased
		var drop := float(slice.drop) * eased
		var settled := age - fall_time
		var fade := 1.0
		if settled > float(slice.hold):
			fade = 1.0 - clampf((settled - float(slice.hold)) / FADE, 0.0, 1.0)
		if fade <= 0.0:
			continue
		var topple_age := clampf((age - float(slice.topple_delay)) / maxf(float(slice.topple_time), 0.01), 0.0, 1.0)
		var tip := float(slice.topple) * (1.0 - pow(1.0 - topple_age, 2.0))
		var pivot: Vector2 = (slice.local as Vector2) + Vector2(slice.size.x * 0.5, slice.size.y)
		var around := Transform2D(0.0, pivot) * Transform2D(tip, Vector2.ZERO) * Transform2D(0.0, -pivot)
		canvas.draw_set_transform_matrix(pose * around)
		canvas.draw_texture_rect_region(texture,
			Rect2((slice.local as Vector2) + Vector2(drift, drop), slice.size),
			slice.source, Color(1.0, 1.0, 1.0, fade))
	canvas.draw_set_transform(Vector2.ZERO)
	for piece in debris.gravel:
		var age := break_age - float(piece.delay)
		if age <= 0.0:
			continue
		var up_speed: float = piece.up
		var land_time := 2.0 * up_speed / GRAVITY
		var flight := minf(age, land_time)
		var height := up_speed * flight - 0.5 * GRAVITY * flight * flight
		var ground: Vector2 = point + piece.origin + piece.launch * (float(piece.speed) * flight)
		if ground.dot(direction) < clearance:
			continue
		var landed := age - land_time
		var fade := 1.0
		if landed > float(piece.hold):
			fade = 1.0 - clampf((landed - float(piece.hold)) / FADE, 0.0, 1.0)
		if fade <= 0.0:
			continue
		var variant := int(piece.variant)
		var rotation := posmod(int(piece.start_step) + roundi(float(piece.spin) * age / STEP), FRAMES.ROTATIONS)
		var lift := float(FRAMES.SIZES[variant][1]) * 0.4 if height <= 0.0 else 0.0
		var center := ground + Vector2(0.0, -height - lift)
		var cell := Vector2(FRAMES.CELL, FRAMES.CELL)
		var region := Rect2(Vector2(rotation * FRAMES.CELL, variant * FRAMES.CELL), cell)
		canvas.draw_texture_rect_region(FRAMES.TEXTURE, Rect2((center - cell * 0.5).round(), cell), region, Color(1.0, 1.0, 1.0, fade))


static func _draw_dust(canvas: CanvasItem, point: Vector2, direction: Vector2, break_age: float) -> void:
	if break_age > DUST_TIME:
		return
	var progress := clampf(break_age / DUST_TIME, 0.0, 1.0)
	var alpha := (1.0 - progress) * 0.5
	var side := Vector2(-direction.y, direction.x)
	for index in 3:
		var spread := lerpf(-14.0, 14.0, float(index) / 2.0)
		var at := point + side * spread + direction * (5.0 + progress * 11.0) + Vector2(0.0, -4.0 - progress * 12.0)
		PIXEL.block(canvas, at, Vector2(4.0, 2.0), Color(DUST_COLOR, alpha))
