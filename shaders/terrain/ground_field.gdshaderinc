// Shared ground-field logic: procedural grass / earth blocks, ragged seam, grass
// and sand litter. Used by both the tuning lab and the battle scene, so there is
// exactly one implementation to keep in sync.
//
// REQUIRES `res://shaders/terrain/noise.gdshaderinc` to be included FIRST.
//
// The caller is responsible for pixel snapping and for the final COLOR:
//   vec3 th_ground_color(vec2 world_pixel, float litter)   // p integer; litter 0..1
// then multiply by `tone_dim` and set alpha.

// Ground tilt: matches AttackFootprint.ELLIPSE_RATIO (145/220). A circle on the
// ground reads as a 1.52:1 wide ellipse, so all macro features are sampled in
// GROUND space (y / projection_y) and squash vertically like the rest of the world.
uniform float projection_y = 0.659091;

// Block field
uniform float seed = 7.0;
uniform float ground_scale = 150.0;
uniform float block_scale = 210.0;
uniform float warp_px = 22.0;
uniform float threshold = 0.5;
uniform float threshold_var = 0.30;

// Seam
uniform float clump_cell = 3.0;
uniform float clump_amp = 0.09;
uniform float clump_window = 0.026;
// Seam band width in FIELD units (not pixels). The battle runs this shader on a
// 4x4 art-pixel grid, where a screen-space derivative is zero inside a block and
// explodes at its edge, so the band must not depend on dFdx.
uniform float seam_band = 0.022;
// Seam style: 0 = ordered Bayer checker, 1 = random speckle (messier, closer to the
// reference path edge). Kept as a switch while the look is being chosen.
uniform float seam_mode = 0.0;
// Pale sand patches (reference: the path has lighter and darker sand areas).
uniform float sand_patch_scale = 300.0;
uniform float sand_patch_threshold = 0.54;
uniform float sand_patch_soft = 0.10;
uniform float rim_width = 0.006;
// Off by default: a lit rim lands exactly where the eye checks the seam, and it
// reads as stray bright-green pixels on the grass/earth boundary.
uniform bool show_seam_rim = false;
uniform float stray_radius = 0.030;
uniform float stray_threshold = 0.88;
uniform float stray_amount = 0.03;

// Grass litter
uniform bool show_tufts = true;
uniform float tuft_cell = 9.0;
uniform float tuft_rate = 0.92;
// Tufts are brighter than the field, so they must stay clear of the seam band or
// they look like part of the boundary (field units).
uniform float tuft_seam_clear = 0.025;
// Shape size multiplier.
uniform float mark_scale = 1.0;
// One grass tone or two. The battle scene runs a single tone so the field reads as
// flat blocks with pixel dots instead of tonal patches.
uniform bool grass_tone_blocks = true;

// Sand litter: fine 1 px grit, no chunky shapes.
uniform bool show_grains = true;
uniform float grain_rate = 0.05;
// Sparse bright specks on grass, using the highlight colour of the tuft art. Density
// stays far below the soil grain (0.04) so they read as occasional single pixels.
uniform float spark_rate = 0.0015;
uniform vec4 spark_color = vec4(0.204, 0.314, 0.157, 1.0);
uniform float speck_rate = 0.015;

// Palette (sRGB). Warm loess sand + meadow green. Do NOT re-hue these toward the
// battle scene's pit-ground greys: that turned the sand grey and killed the
// litter contrast. Darken with `tone_dim` instead, which keeps hue.
uniform vec4 grass_hi = vec4(0.400, 0.575, 0.310, 1.0);
uniform vec4 grass_mid = vec4(0.330, 0.495, 0.255, 1.0);
uniform vec4 grass_low = vec4(0.275, 0.420, 0.212, 1.0);
uniform vec4 grass_deep = vec4(0.216, 0.341, 0.165, 1.0);
uniform vec4 dirt_mid = vec4(0.545, 0.480, 0.330, 1.0);
uniform vec4 dirt_pale = vec4(0.610, 0.545, 0.395, 1.0);
uniform vec4 dirt_low = vec4(0.460, 0.400, 0.270, 1.0);
uniform vec4 dirt_deep = vec4(0.380, 0.335, 0.235, 1.0);

// Global brightness. 1.0 = palette as authored. The battle scene already has its
// own light/dark pass, so it runs this lower (or at 1.0 if it dims elsewhere) -
// never both.
uniform float tone_dim = 0.60;

vec3 th_grass_color(float block) {
	// One dominant tone plus one rare accent. Accents stay rare so the field never
	// reads as camouflage.
	vec3 col = grass_low.rgb;
	if (!grass_tone_blocks) {
		return grass_low.rgb;
	}
	if (block > 0.80) {
		col = grass_hi.rgb;
	} else if (block > 0.56) {
		col = grass_mid.rgb;
	} else if (block < 0.16) {
		col = grass_deep.rgb;
	}
	return col;
}

// `litter` (0..1) is the local light level supplied by the caller: at 0 the marks
// blend back into the base colour, so nothing bright survives inside a cloud shadow
// where it would read as a dot floating in the dark.
vec3 th_dirt_color(vec2 p, float litter) {
	// Single base sand tone on purpose. Two sand tones drew a readable boundary
	// straight through the middle of the field. Depth comes from grit and shadow.
	vec3 col = dirt_mid.rgb;
	// Pale sand patches with a scattered edge, so the path is not one flat tone.
	float patch = th_fbm(p / max(sand_patch_scale, 8.0), 2, seed + 57.0, 0.5);
	float soft = max(sand_patch_soft, 0.001);
	float ramp = clamp((patch - (sand_patch_threshold - soft)) / (2.0 * soft), 0.0, 1.0);
	if (th_hash12(p, seed + 59.0) < ramp * ramp) {
		col = dirt_pale.rgb;
	}
	float grit = th_value_noise(p / 2.6, seed + 23.0);
	float grain = th_hash12(p, seed + 19.0);
	float w = clamp(litter, 0.0, 1.0);
	if (grain < grain_rate && grit > 0.50) {
		col = mix(col, dirt_low.rgb, w);
	}
	if (grain < speck_rate && grit > 0.60) {
		col = mix(col, dirt_deep.rgb, w);
	}
	return col;
}

// Grass litter: six shapes from 2 px to a 2x2 clump, mostly lighter than the
// field so they read on dark grass.
vec3 th_tufts(vec3 col, vec2 p, float seam_dist, float litter) {
	if (!show_tufts || seam_dist < tuft_seam_clear) {
		return col;
	}
	vec2 cell = floor(p / tuft_cell);
	vec2 local = p - cell * tuft_cell;
	if (th_hash12(cell, seed + 3.0) <= tuft_rate) {
		return col;
	}
	vec2 anchor = floor(vec2(th_hash12(cell, seed + 11.0), th_hash12(cell, seed + 13.0)) * 5.0) + vec2(1.0);
	// Dividing the local offset enlarges every shape below by mark_scale without
	// touching the shape table.
	vec2 d = (local - anchor) / max(mark_scale, 1.0);
	int variant = int(th_hash12(cell, seed + 17.0) * 6.0);
	float mark = 0.0;
	// One tone only: the brightest tone stayed visible inside cloud shadows and read
	// as dots floating in the dark.
	vec3 tone = grass_mid.rgb;
	if (variant == 0) {
		// short 2 px sprout
		mark = step(abs(d.y), 0.5) * step(abs(d.x - 0.5), 1.01);
	} else if (variant == 1) {
		// 2 px dash
		mark = step(abs(d.y), 0.5) * step(abs(d.x - 0.5), 1.01);
		tone = grass_mid.rgb;
	} else if (variant == 2) {
		// 3 px dash
		mark = step(abs(d.y), 0.5) * step(abs(d.x - 1.0), 1.51);
		tone = grass_mid.rgb;
	} else if (variant == 3) {
		// 2 px dash with a raised tip on the right
		mark = max(step(abs(d.y), 0.5) * step(abs(d.x - 0.5), 1.01),
				step(abs(d.y + 1.0), 0.5) * step(abs(d.x - 1.5), 0.51));
	} else if (variant == 4) {
		// 3 px upright stem
		mark = step(abs(d.x), 0.5) * step(abs(d.y - 1.0), 1.51);
		tone = grass_mid.rgb;
	} else {
		// 2x2 clump. Kept on the LIGHT side: a dark clump reads as a stain on the
		// grass once the surface is a single flat tone.
		mark = step(abs(d.x - 0.5), 1.01) * step(abs(d.y - 0.5), 1.01);
		tone = grass_mid.rgb;
	}
	return mark > 0.5 ? mix(col, tone, clamp(litter, 0.0, 1.0)) : col;
}

// Signed field value for one pixel: > 0 grass, < 0 soil. This is the single source of
// truth for the material split; `terrain_field.gd` ports the same maths for placement
// and is validated against this through the debug mask.
float th_field(vec2 p) {
	// Ground-plane coordinates: features squash vertically like the 41 deg view.
	vec2 ground = vec2(p.x, p.y / max(projection_y, 0.05));

	float scale = max(ground_scale, 4.0);
	float warp_a = th_fbm(ground / scale, 2, seed, 0.5);
	float warp_b = th_fbm(ground / scale, 2, seed + 41.0, 0.5);
	vec2 warped = ground + (vec2(warp_a, warp_b) - 0.5) * 2.0 * warp_px;

	float field = th_fbm(warped / (scale * 0.8), 4, seed + 7.0, 0.5);
	float block = th_fbm(ground / max(block_scale, 8.0), 2, seed + 13.0, 0.5);

	// Per-block threshold: this is what makes two neighbouring patches read as
	// "a different piece of ground" instead of one global noise.
	float t = threshold + (block - 0.5) * threshold_var;
	float d = field - t;

	// Ragged seam: coarse clump noise nudges the iso-line, then a dense ordered
	// dither band (2-3 px) knits the two materials together.
	float clump = th_value_noise(p / max(clump_cell, 1.0), seed + 23.0);
	float falloff = exp(-pow(d / max(clump_window, 0.001), 2.0));
	float d2 = d + (clump - 0.5) * clump_amp * falloff;
	bool is_grass = d2 > 0.0;

	// Dense ordered-dither band that knits the two materials together. The width is
	// a FIELD constant, so it survives the battle scene's 4x4 art-pixel grid where a
	// screen-space derivative would be zero inside a block.
	// Ordered 4x4 Bayer checker band: the reference border is a pixel checker, not a
	// spray of independent specks. Width is a field constant so it survives the battle's
	// 4x4 art-pixel grid (a screen derivative would be zero inside a block).
	if (seam_band > 0.00001 && abs(d2) < seam_band) {
		float inside = clamp((d2 + seam_band) / (2.0 * seam_band), 0.0, 1.0);
		if (seam_mode > 2.5) {
			// Reference-like border: a wide band where a 2-3 px noise field pushes the
			// material decision around, so sand and grass interlock in blobs instead of
			// a regular per-pixel pattern.
			float t = clamp(d2 / seam_band * 0.5 + 0.5, 0.0, 1.0);
			float blob = th_value_noise(p / 2.5, seed + 251.0);
			is_grass = (t + (blob - 0.5) * 1.5) > 0.5;
		} else if (seam_mode > 1.5) {
			// Dense speckle band: the inner 60% of the band is a 50/50 random mix, so the
			// border reads as a solid ragged fringe rather than a fading gradient.
			float core = step(0.2, inside) * step(inside, 0.8);
			is_grass = core > 0.5 ? (th_hash12(p, seed + 211.0) < 0.5) : (inside > 0.5);
		} else if (seam_mode > 0.5) {
			// Random speckle: individual pixels flip with a probability that fades
			// outward, which reads as the messy grain of the reference path edge.
			is_grass = th_hash12(p, seed + 211.0) < inside;
		} else {
			is_grass = th_bayer4(p) < inside;
		}
	} else if (seam_mode > 0.5 && seam_band > 0.00001 && abs(d2) < seam_band * 2.4) {
		// A few stray pixels just outside the band, only in speckle mode.
		float far = 1.0 - clamp((abs(d2) - seam_band) / (seam_band * 1.4), 0.0, 1.0);
		if (th_hash12(p, seed + 233.0) < far * 0.18) {
			is_grass = !is_grass;
		}
	}

	// A handful of sprouts clinging to the seam; nothing thrown across the field.
	float scatter = th_value_noise(p / 1.7, seed + 31.0);
	float near = exp(-pow(d / max(stray_radius, 0.001), 2.0));
	if (abs(d) > 0.006 && scatter > stray_threshold && near > 0.45
			&& th_hash12(p, seed + 37.0) < stray_amount) {
		is_grass = !is_grass;
	}

	// The seam dither / stray sprouts above only re-colour a few pixels on the border,
	// so the signed distance stays the authoritative grass/soil answer.
	return d2;
}

// Full ground colour for one pixel. p is world pixels and must be integer.
vec3 th_ground_color(vec2 p, float litter) {
	float signed_field = th_field(p);
	vec2 ground = vec2(p.x, p.y / max(projection_y, 0.05));
	float block = th_fbm(ground / max(block_scale, 8.0), 2, seed + 13.0, 0.5);
	float seam_dist = abs(signed_field);
	vec3 col;
	if (signed_field > 0.0) {
		col = th_grass_color(block);
		if (show_seam_rim && seam_dist < rim_width) {
			col = grass_mid.rgb;
		}
		col = th_tufts(col, p, seam_dist, litter);
		if (th_hash12(p, seed + 401.0) < spark_rate) {
			col = mix(col, spark_color.rgb, clamp(litter, 0.0, 1.0));
		}
	} else {
		col = th_dirt_color(p, litter);
	}
	// Reference border detail: a two-way spray of high-contrast pixels across the
	// transition zone - pale sand dots on the grass side, dark green dots on the sand
	// side. This is what makes the reference border read as "messy pixels".
	if (seam_mode > 2.5 && seam_dist < seam_band * 1.5) {
		float near = 1.0 - clamp(seam_dist / max(seam_band * 1.5, 0.0001), 0.0, 1.0);
		float roll = th_hash12(p, seed + 271.0);
		if (roll < near * 0.15) {
			// pale sand dot
			col = mix(col, dirt_pale.rgb, clamp(litter, 0.0, 1.0) * 0.9);
		} else if (roll > 1.0 - near * 0.18) {
			// dark grass dot
			col = mix(col, grass_mid.rgb, clamp(litter, 0.0, 1.0) * 0.9);
		}
	}
	return col;
}
