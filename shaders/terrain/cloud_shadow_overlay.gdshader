// Terrain lab: pixel-stepped cloud shadow overlay.
// Drawn as a full-rect multiply pass above the ground AND above props, so the
// shadow darkens everything it passes over (the "一起压" choice).
//
// The pixel-art edge comes from quantising the cloud field to a few steps and
// ordered-dithering ONLY inside a band a couple of pixels wide around a level
// boundary. The band is found by sampling the stepped level at +-edge_px, which
// keeps the checker 2-3 px wide no matter how large the cloud is. (Deriving the
// band from a screen-space gradient instead is one clamp away from dithering the
// whole screen.)
shader_type canvas_item;
render_mode unshaded, blend_mul;

#include "res://shaders/terrain/noise.gdshaderinc"

uniform vec2 world_offset = vec2(0.0);
uniform float frag_pixel_scale = 1.0;
uniform float seed = 19.0;
// Ground tilt (AttackFootprint.ELLIPSE_RATIO). Shadows fall on the ground
// plane, so the cloud field is sampled in GROUND space and the shadow edges
// squash vertically with the rest of the terrain: 1.52:1 wide ellipses.
uniform float projection_y = 0.659091;

// Cloud shape
uniform float cloud_scale = 190.0;
uniform float cloud_threshold = 0.555;
uniform float cloud_softness = 0.16;
uniform float warp_ratio = 0.55;

// Steps and edge
uniform float cloud_steps = 3.0;
uniform float edge_px = 1.5;
uniform bool draw_contour = false;
uniform float contour_depth = 0.12;

// Shading
uniform float cloud_amount = 1.0;
uniform vec3 cloud_tint = vec3(0.70, 0.75, 0.87);

// Motion
uniform vec2 drift_main = vec2(9.0, 5.0);
uniform vec2 drift_detail = vec2(-24.0, -12.0);
uniform float time_override = -1.0;

float th_cloud_field(vec2 p, float t) {
	vec2 pm = p + drift_main * t;
	vec2 pd = p + drift_detail * t;
	float scale = max(cloud_scale, 8.0);
	float warp = th_fbm(pm / (scale * 1.1), 2, seed + 3.0, 0.5);
	vec2 wq = pm + (warp - 0.5) * scale * warp_ratio;
	float main_body = th_fbm(wq / scale, 3, seed + 5.0, 0.5);
	// Keep the second octave broad: a high-frequency detail layer turns the step
	// boundaries into noise instead of readable cloud silhouettes.
	float detail = th_fbm(pd / (scale * 0.55), 2, seed + 9.0, 0.5);
	return 0.85 * main_body + 0.15 * detail;
}

// Continuous shadow level in [0, cloud_steps]. p is in screen/world pixels; the
// field itself is evaluated on the ground plane.
float th_cloud_cont(vec2 p, float t) {
	vec2 ground = vec2(p.x, p.y / max(projection_y, 0.05));
	float m = th_cloud_field(ground, t);
	float v = clamp((m - cloud_threshold) / max(cloud_softness, 0.001), 0.0, 1.0);
	return v * max(cloud_steps, 1.0);
}

float th_cloud_step(vec2 p, float t) {
	return floor(th_cloud_cont(p, t) + 0.5);
}

void fragment() {
	vec2 px = floor(FRAGCOORD.xy / max(frag_pixel_scale, 0.001));
	vec2 p = px + world_offset;
	float t = time_override >= 0.0 ? time_override : TIME;

	float cont = th_cloud_cont(p, t);
	float hard = floor(cont + 0.5);

	// How many steps away is the nearest boundary within edge_px? 0 = interior.
	float e = max(edge_px, 0.5);
	float nx = max(abs(th_cloud_step(p + vec2(e, 0.0), t) - hard),
			abs(th_cloud_step(p - vec2(e, 0.0), t) - hard));
	float ny = max(abs(th_cloud_step(p + vec2(0.0, e), t) - hard),
			abs(th_cloud_step(p - vec2(0.0, e), t) - hard));
	float on_edge = max(nx, ny);

	// Checker between the two adjacent levels, only inside that band.
	float checker = step(th_bayer4(p), fract(cont));
	float level = mix(hard, floor(cont) + checker, step(0.5, on_edge));

	float amount = clamp(level / max(cloud_steps, 1.0), 0.0, 1.0) * cloud_amount;
	vec3 multiplied = mix(vec3(1.0), cloud_tint, amount);

	// Optional 1 px darker contour: reads like a drawn edge instead of a soft one.
	if (draw_contour) {
		multiplied *= 1.0 - step(0.5, on_edge) * contour_depth;
	}

	COLOR = vec4(multiplied, 1.0);
}
