// Terrain lab entry point: draws the shared ground field into a 480x270 target.
// The field itself lives in ground_field.gdshaderinc so the battle scene can use
// exactly the same implementation.
shader_type canvas_item;
render_mode unshaded;

#include "res://shaders/terrain/noise.gdshaderinc"
#include "res://shaders/terrain/ground_field.gdshaderinc"

uniform vec2 world_offset = vec2(0.0);
uniform float frag_pixel_scale = 1.0;

void fragment() {
	// Snap to the game pixel grid: nothing below can move inside a pixel.
	vec2 p = floor(FRAGCOORD.xy / max(frag_pixel_scale, 0.001)) + world_offset;
	COLOR = vec4(th_ground_color(p, 1.0) * tone_dim, 1.0);
}
