shader_type spatial;
render_mode cull_disabled;

uniform bool painted;
uniform sampler2D map_paint : source_color, filter_linear_mipmap, repeat_disable;

uniform sampler2D grass : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
varying vec2 grass_uv;

void vertex() {
	grass_uv = VERTEX.xz / 3.5;
}

void fragment() {
	vec3 tint = COLOR.rgb;
	if (painted && COLOR.a < 0.5) {
		vec4 brush = texture(map_paint, UV);
		tint = brush.rgb;
	}
	float green = smoothstep(-0.02, 0.07, tint.g - tint.r);
	float coverage = UV2.x * (painted ? green : 1.0);
	vec3 blades = texture(grass, grass_uv).rgb;
	ALBEDO = mix(tint, tint * mix(vec3(0.72), blades * 2.0, 0.72), coverage * 0.7);
	ROUGHNESS = 0.95;
}
