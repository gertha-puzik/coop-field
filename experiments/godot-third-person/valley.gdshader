shader_type spatial;
render_mode cull_disabled;

uniform bool painted;
uniform sampler2D map_paint : source_color, filter_linear_mipmap, repeat_disable;

void fragment() {
	vec3 tint = COLOR.rgb;
	if (painted && COLOR.a < 0.5) {
		vec4 brush = texture(map_paint, UV);
		tint = brush.rgb;
	}
	ALBEDO = tint;
	ROUGHNESS = 0.95;
}
