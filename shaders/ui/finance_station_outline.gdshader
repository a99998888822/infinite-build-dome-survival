shader_type canvas_item;
render_mode unshaded;

uniform bool highlight = false;

void fragment() {
	vec4 art = texture(TEXTURE, UV);
	if (highlight && art.a < 0.01) {
		vec2 p = TEXTURE_PIXEL_SIZE;
		float edge = max(max(texture(TEXTURE, UV + vec2(p.x, 0.0)).a, texture(TEXTURE, UV - vec2(p.x, 0.0)).a),
			max(texture(TEXTURE, UV + vec2(0.0, p.y)).a, texture(TEXTURE, UV - vec2(0.0, p.y)).a));
		art = vec4(1.0, 1.0, 1.0, edge);
	}
	COLOR = art;
}
