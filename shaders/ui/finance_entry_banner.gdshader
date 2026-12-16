shader_type canvas_item;
render_mode unshaded;

uniform vec2 banner_size = vec2(1152.0, 64.0);

// Remove whole cells from one fixed checkerboard. Stagger the thresholds
// across rows so a change in density never removes an entire column at once.
float checker_cell(vec2 cell, float density) {
	float parity = mod(cell.x + cell.y, 2.0);
	vec2 checker_index = vec2(floor(cell.x * 0.5), cell.y);
	float threshold = mix(0.015, 1.0, fract(dot(checker_index, vec2(0.75487766, 0.56984029)) + 0.5));
	return (1.0 - parity) * step(threshold, density);
}

void fragment() {
	vec2 pixel = UV * banner_size;
	float from_center = abs(pixel.x - banner_size.x * 0.5);
	float from_edge = min(pixel.y, banner_size.y - pixel.y);
	float border = 1.0 - step(2.0, from_edge);
	float opacity = mix(0.4, 1.0, border);
	float core_width = round(banner_size.x * 0.2);
	if (from_center >= core_width) {
		float distance = from_center - core_width;
		float wing_width = banner_size.x * 0.5 - core_width;
		vec2 cell = floor(vec2(distance, from_edge - 2.0) / 2.0);
		float remaining = max(0.0, 1.0 - (cell.x * 2.0 + 1.0) / wing_width);
		float fill = checker_cell(cell, remaining * remaining);
		// Invert the cumulative linear density to place equally sized dots
		// with progressively wider gaps. The same positions drive both edges.
		float count = max(1.0, floor(wing_width / 8.0));
		float outward = clamp(distance / wing_width, 0.0, 1.0);
		float index = min(count - 1.0, floor(count * outward * (2.0 - outward)));
		float center = round(wing_width * (1.0 - sqrt(1.0 - (index + 0.5) / count)));
		float edge_dot = 1.0 - step(1.0, abs(distance - center));
		opacity *= mix(fill, edge_dot, border);
	}
	COLOR *= vec4(vec3(border), opacity);
}
