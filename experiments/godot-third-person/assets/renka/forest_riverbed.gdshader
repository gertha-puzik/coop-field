shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

uniform vec3 earth_color : source_color = vec3(0.35, 0.28, 0.20);
uniform vec3 pebble_color : source_color = vec3(0.48, 0.42, 0.34);
uniform vec3 moss_color : source_color = vec3(0.20, 0.35, 0.12);
uniform vec3 deep_mud_color : source_color = vec3(0.14, 0.19, 0.13);
uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap, repeat_enable;

varying float v_height;
varying vec3 v_world_pos;

void vertex() {
	// The workshop supplies its own terrain. Preserve the mesh's elevation.
	v_height = VERTEX.y;
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 uv_world = v_world_pos.xz * 0.22;
	float n1 = texture(noise_tex, uv_world).r;
	float n2 = texture(noise_tex, uv_world * 3.5 + vec2(0.4, 0.7)).r;

	// Mistura terra, cascalho claro e manchas vibrantes de musgo nas margens
	vec3 base = mix(earth_color, pebble_color, smoothstep(0.28, 0.72, n2));
	float moss_mask = smoothstep(0.35, 0.65, n1) * smoothstep(-0.35, 0.25, v_height);
	base = mix(base, moss_color, moss_mask * 0.9);

	// Escurece o fundo mais profundo do leito do rio (efeito de solo molhado/lodo)
	float wet_mask = 1.0 - smoothstep(-0.75, 0.08, v_height);
	base = mix(base, deep_mud_color, wet_mask * 0.55);

	ALBEDO = base;
	NORMAL_MAP = texture(normal_tex, uv_world * 2.5).rgb;
	NORMAL_MAP_DEPTH = 0.9;
	ROUGHNESS = mix(0.85, 0.3, wet_mask);
	SPECULAR = 0.4;
}
