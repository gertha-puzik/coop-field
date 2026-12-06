shader_type spatial;
render_mode cull_disabled, diffuse_lambert;

uniform sampler2D sprite_texture : source_color, filter_linear, repeat_disable;

void fragment() {
	vec4 texel = texture(sprite_texture, UV);
	ALBEDO = texel.rgb;
	ALPHA = texel.a;
	ALPHA_SCISSOR_THRESHOLD = 0.12;
	EMISSION = texel.rgb * 0.45 + vec3(0.10, 0.085, 0.045);
}
