class_name TerrainField
## CPU port of `shaders/terrain/ground_field.gdshaderinc`, so scene decoration can ask
## "is this world point grass?" and match what the ground shader draws.
##
## Only the parts that decide grass vs soil are ported: the domain warp, the two fBm
## fields and the per-block threshold. The seam clump / dither band is deliberately
## left out - callers keep a margin from the seam instead, which is simpler than
## reproducing the dither on the CPU.
##
## Keep in sync with the include: seed, ground_scale (150), block_scale (210),
## warp_px (22), threshold (0.45), threshold_var (0.30) and the ground tilt.

const GROUND_SCALE := 150.0
const BLOCK_SCALE := 210.0
const WARP_PX := 22.0
const THRESHOLD := 0.45
const THRESHOLD_VAR := 0.30


static func hash12(p: Vector2, seed_value: float) -> float:
	var offset := seed_value * 0.0731
	var a := _fract(p.x * 0.1031 + offset)
	var b := _fract(p.y * 0.1031 + offset)
	var c := a
	var d := a * (b + 33.33) + b * (c + 33.33) + c * (a + 33.33)
	a += d
	b += d
	c += d
	return _fract((a + b) * c)


static func value_noise(p: Vector2, seed_value: float) -> float:
	var i := p.floor()
	var f := p - i
	f = f * f * (Vector2.ONE * 3.0 - 2.0 * f)
	var a := hash12(i, seed_value)
	var b := hash12(i + Vector2(1, 0), seed_value)
	var c := hash12(i + Vector2(0, 1), seed_value)
	var d := hash12(i + Vector2(1, 1), seed_value)
	return lerpf(lerpf(a, b, f.x), lerpf(c, d, f.x), f.y)


static func fbm(p: Vector2, octaves: int, seed_value: float, gain: float) -> float:
	var total := 0.0
	var amp := 1.0
	var norm := 0.0
	var q := p
	for i in 6:
		if i >= octaves: break
		total += amp * value_noise(q, seed_value + float(i) * 11.7)
		norm += amp
		amp *= gain
		q *= 2.0
	return total / maxf(norm, 0.00001)


static func _fract(value: float) -> float:
	return value - floor(value)


## Signed distance to the grass/soil threshold: > 0 grass, < 0 soil.
## `point` is WORLD pixels; the shader works in ART pixels (world / art_px), which is the
## unit `ground_scale` / `block_scale` / `warp_px` are authored in - forgetting that
## divide makes the ported field four times too fine.
static func grass_amount(point: Vector2, seed_value: float, projection_y: float, art_px: float = 4.0) -> float:
	var p := point / maxf(art_px, 1.0)
	var ground := Vector2(p.x, p.y / maxf(projection_y, 0.05))
	var warp_a := fbm(ground / GROUND_SCALE, 2, seed_value, 0.5)
	var warp_b := fbm(ground / GROUND_SCALE, 2, seed_value + 41.0, 0.5)
	var warped := ground + (Vector2(warp_a, warp_b) - Vector2(0.5, 0.5)) * 2.0 * WARP_PX
	var field := fbm(warped / (GROUND_SCALE * 0.8), 4, seed_value + 7.0, 0.5)
	var block := fbm(ground / BLOCK_SCALE, 2, seed_value + 13.0, 0.5)
	var limit := THRESHOLD + (block - 0.5) * THRESHOLD_VAR
	return field - limit
