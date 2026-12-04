// Production ground for the battle scene: procedural meadow matched to the reference.
//
// Shadow edges use the earlier ordered 50/50 checker band on each level boundary
// (band width = local gradient * light_edge_px, so it is a constant pixel width).
//
// The deep level is NOT a second threshold on `direct`: inside a cloud that value is
// clamped to its plateau, so any second threshold is all-or-nothing. Instead the deep
// core is where a LARGE-radius low pass of the light is still very dark, which only
// happens in the middle of a big shadow - giving a small, smooth core.
shader_type canvas_item;
render_mode unshaded;

#include "res://shaders/terrain/noise.gdshaderinc"
#include "res://shaders/terrain/ground_field.gdshaderinc"
#include "res://shaders/battle/meadow/sunlight/sunlight.gdshaderinc"

uniform vec2 view_size = vec2(1920.0, 1080.0);
uniform float fade_start = 95.0;
uniform float fade_end = 215.0;
uniform float art_px = 4.0;

uniform float shade_direct = 0.50;
// Deep core: low-pass radius and the blurred level counted as "deep".
uniform float deep_blur_px = 96.0;
uniform float deep_level = 0.16;
uniform float light_lit = 1.00;
uniform float light_shade = 0.85;
uniform float light_deep = 0.72;
// Half-width of the checker band, in screen pixels.
uniform float light_edge_px = 2.0;
uniform float patch_mix = 0.0;

// Debug: 0 = render, 1 = dither mask, 2 = grass/soil field mask.
uniform float debug_mode = 0.0;

varying vec2 world_point;

float shade_light(vec2 wp) {
	return sun_at(ground_plane(wp));
}

// Average of 8 samples on a ring.
float ring_blur(vec2 wp, float r) {
	const float K = 0.70710678;
	float s = shade_light(wp + vec2(r, 0.0));
	s += shade_light(wp + vec2(r * K, r * K));
	s += shade_light(wp + vec2(0.0, r));
	s += shade_light(wp + vec2(-r * K, r * K));
	s += shade_light(wp + vec2(-r, 0.0));
	s += shade_light(wp + vec2(-r * K, -r * K));
	s += shade_light(wp + vec2(0.0, -r));
	s += shade_light(wp + vec2(r * K, -r * K));
	return s * 0.125;
}

void vertex() {
	world_point = (MODEL_MATRIX * vec4(VERTEX, 0.0, 1.0)).xy;
}

void fragment() {
	float art = max(art_px, 1.0);
	vec2 p = floor(world_point / art);
	vec2 wp = (p + 0.5) * art;

	float direct = clamp(shade_light(wp), 0.0, 1.0);
	float direct_exact = clamp(sun_at(ground_plane(world_point)), 0.0, 1.0);
	float blur = ring_blur(wp, max(deep_blur_px, 1.0));
	float blur_exact = ring_blur(world_point, max(deep_blur_px, 1.0));

	float grad_shade = max(length(vec2(dFdx(direct_exact), dFdy(direct_exact))), 0.000001);
	float grad_deep = max(length(vec2(dFdx(blur_exact), dFdy(blur_exact))), 0.000001);
	float band_shade = clamp(grad_shade * max(light_edge_px, 0.0), 0.000001, 0.49);
	float band_deep = clamp(grad_deep * max(light_edge_px, 0.0), 0.000001, 0.49);
	float checker = step(th_bayer4(p), 0.5);

	bool is_shade = direct < shade_direct;
	bool is_deep = is_shade && blur < deep_level;

	float light = light_lit;
	float litter = 1.0;
	if (is_shade) {
		light = light_shade;
		litter = 0.85;
	}
	if (is_deep) {
		light = light_deep;
		litter = 0.7;
	}

	// Ordered checker on each real boundary, one band wide.
	bool near_shade = abs(direct - shade_direct) < band_shade;
	bool near_deep = abs(blur - deep_level) < band_deep;
	if (near_shade) {
		light = checker > 0.5 ? light_lit : light_shade;
		litter = checker > 0.5 ? 1.0 : 0.85;
	} else if (is_shade && near_deep) {
		light = checker > 0.5 ? light_shade : light_deep;
		litter = checker > 0.5 ? 0.85 : 0.7;
	}

	vec3 surface = th_ground_color(p, litter) * tone_dim;
	vec3 col = surface * light;

	float edge_fade = sin(SCREEN_UV.x * view_size.x / 129.0) * 5.0 + sin(SCREEN_UV.x * view_size.x / 47.0) * 2.0;
	float depth = smoothstep(fade_start + edge_fade, fade_end + edge_fade, SCREEN_UV.y * view_size.y);
	if (debug_mode > 1.5) {
		COLOR = vec4(th_field(p) > 0.0 ? 1.0 : 0.0, 0.0, 0.0, depth);
	} else if (debug_mode > 0.5) {
		COLOR = vec4(near_shade ? 1.0 : 0.0, light, near_deep ? 1.0 : 0.0, depth);
	} else {
		COLOR = vec4(col, depth);
	}
}
