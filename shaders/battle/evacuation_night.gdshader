shader_type canvas_item;
render_mode unshaded, blend_mul;
uniform float darkness = 0.0;
uniform vec2 view_size = vec2(1920.0,1080.0);
uniform vec2 hero;
uniform vec2 bank;
uniform vec2 lamp_left;
uniform vec2 lamp_right;
uniform vec2 entrance;
uniform bool bunker_light_enabled = false;
uniform float pixel_scale = 1.0;
uniform vec3 ambient_tint = vec3(.08,.12,.23);
uniform bool daylight_hero = false;
// Black fog: an elliptical wall around the bunker. The wall is dense (pure black)
// outside and thins toward the inside across one soft gradient; there is no hard rim
// and no silhouette noise, so the boundary stays a clean ellipse.
uniform bool fog_enabled = false;
uniform vec2 fog_center = vec2(0.0);
uniform vec2 fog_radius = vec2(1.0);
uniform float fog_softness = 0.30;
uniform float fog_time = 0.0;

float pool(vec2 p, vec2 center, vec2 radius) {
	return 1.0 - smoothstep(.15,1.0,length((p-center)/(radius*pixel_scale)));
}

// 1.0 = fully visible, 0.0 = swallowed by the fog.
float fog_reveal(vec2 p) {
	float radius_x = max(fog_radius.x,1.0);
	float radius_y = max(fog_radius.y,1.0);
	float ratio = length((p-fog_center)/vec2(radius_x,radius_y));
	// Breathing keeps the wall from looking like a frozen ring.
	float band = clamp(fog_softness,.06,.9)*(.94+.06*sin(fog_time*.35));
	// Dense outside, thin inside: one asymmetric gradient with a curved profile.
	float dense_edge = 1.0+band*.62;
	float thin_edge = 1.0-band;
	float density = smoothstep(thin_edge,dense_edge,ratio);
	density = pow(density,1.24);
	return clamp(1.0-density,0.0,1.0);
}

void fragment() {
	vec2 p = floor(UV*view_size/(3.0*pixel_scale))*3.0*pixel_scale;
	float hero_light = pool(p,hero,vec2(510.0,410.0));
	if (daylight_hero) {
		float distance_to_hero = length((p-hero)/(vec2(510.0,410.0)*pixel_scale));
		hero_light = 1.0-smoothstep(.25,1.0,distance_to_hero);
	}
	// Keep a faint shelter silhouette; concentrate the light at the entrance.
	float bank_light = pool(p,bank,vec2(320.0,225.0))*.28;
	float door_light = pool(p,entrance,vec2(180.0,105.0))*.62;
	float lamps = max(pool(p,lamp_left,vec2(78.0,96.0)),pool(p,lamp_right,vec2(78.0,96.0)))*.76;
	float bunker_light = bunker_light_enabled ? max(bank_light,max(door_light,lamps)) : 0.0;
	float reveal = max(hero_light,bunker_light);
	vec3 tint = mix(ambient_tint,vec3(.92,.96,1.0),reveal);
	if (daylight_hero) {
		// A neutral multiplier preserves daytime colors inside the player's pool.
		tint = mix(mix(ambient_tint,vec3(.92,.96,1.0),bunker_light),vec3(1.0),hero_light);
	}
	float fog_mask = fog_enabled ? fog_reveal(p) : 1.0;
	vec3 screen_tint = mix(vec3(0.0),tint,fog_mask);
	COLOR = vec4(mix(vec3(1.0),screen_tint,mix(1.0,darkness,fog_mask)),1.0);
}
