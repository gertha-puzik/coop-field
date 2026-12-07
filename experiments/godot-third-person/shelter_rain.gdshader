shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled, depth_draw_never;

uniform int shelter_count = 0;
uniform vec4 shelter_x[24];
uniform vec4 shelter_y[24];
uniform vec4 shelter_z[24];
uniform float shelter_cover[24];
uniform vec4 drop_color : source_color = vec4(0.68, 0.81, 0.94, 0.43);
uniform bool fade_near_camera = false;
varying vec3 world_point;

void vertex() {
	world_point = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec4 point = vec4(world_point, 1.0);
	float cover = 0.0;
	for (int i = 0; i < shelter_count; i++) {
		vec3 local = vec3(dot(shelter_x[i], point), dot(shelter_y[i], point), dot(shelter_z[i], point));
		if (all(lessThanEqual(abs(local), vec3(1.0)))) {
			cover = max(cover, shelter_cover[i]);
		}
	}
	if (cover > 0.999) { discard; }
	ALBEDO = drop_color.rgb;
	ALPHA = drop_color.a * (1.0 - cover);
	if (fade_near_camera) {
		ALPHA *= smoothstep(0.3, 1.4, length(VERTEX));
	}
}
