// Terrain lab noise library.
// ALU-only (no textures, no back buffer) so it runs on GL Compatibility.
// Every input is expected in GAME PIXEL space: callers snap first, so all
// structure lands on the pixel grid by construction.

float th_hash12(vec2 p, float seed) {
	vec3 p3 = fract(vec3(p.x, p.y, p.x) * 0.1031 + seed * 0.0731);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float th_value_noise(vec2 p, float seed) {
	vec2 i = floor(p);
	vec2 f = p - i;
	f = f * f * (3.0 - 2.0 * f);
	float a = th_hash12(i, seed);
	float b = th_hash12(i + vec2(1.0, 0.0), seed);
	float c = th_hash12(i + vec2(0.0, 1.0), seed);
	float d = th_hash12(i + vec2(1.0, 1.0), seed);
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

float th_fbm(vec2 p, int octaves, float seed, float gain) {
	float total = 0.0;
	float amp = 1.0;
	float norm = 0.0;
	vec2 q = p;
	for (int i = 0; i < 6; i++) {
		if (i >= octaves) {
			break;
		}
		total += amp * th_value_noise(q, seed + float(i) * 11.7);
		norm += amp;
		amp *= gain;
		q *= 2.0;
	}
	return total / max(norm, 0.00001);
}

// 4x4 ordered dither. Takes PIXEL coordinates; returns values in [0, 1).
float th_bayer2(vec2 a) {
	a = floor(a);
	return fract(a.x * 0.5 + a.y * a.y * 0.75);
}

float th_bayer4(vec2 a) {
	return th_bayer2(a * 0.5) * 0.25 + th_bayer2(a);
}
