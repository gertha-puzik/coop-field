shader_type spatial;
render_mode unshaded, cull_disabled;

uniform vec4 sky_tint : source_color = vec4(1.0);
uniform bool painted = false;
uniform sampler2D map_paint : source_color, filter_linear, repeat_disable;

void fragment() {
	if (painted) {
		vec4 ground = texture(map_paint, UV);
		if (ground.a < 0.5) {
			discard;
		}
		ALBEDO = mix(ground.rgb, COLOR.rgb, COLOR.a);
	} else {
		ALBEDO = COLOR.rgb;
	}
	ALBEDO *= sky_tint.rgb;
}
