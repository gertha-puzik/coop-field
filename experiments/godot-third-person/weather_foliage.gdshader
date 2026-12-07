shader_type spatial;
render_mode cull_disabled;

global uniform vec3 weather_wind;
uniform sampler2D leaf_color : source_color, hint_default_white, filter_linear_mipmap_anisotropic;
uniform sampler2D leaf_normal : hint_normal, filter_linear_mipmap;
uniform bool has_normal = false;
uniform vec4 tint : source_color = vec4(1.0);
uniform float cutoff = 0.01;
uniform float roughness = 0.85;
uniform vec2 heights = vec2(0.0, 1.0);
uniform float sway = 0.15;

void vertex() {
	float weight = clamp((VERTEX.y - heights.x) / max(heights.y, 0.01), 0.0, 1.0);
	vec3 world = MODEL_MATRIX[3].xyz;
	float oscillation = 0.58 + 0.42 * sin(TIME * 2.1 + dot(world.xz, vec2(0.39, 0.32)));
	VERTEX += transpose(MODEL_NORMAL_MATRIX) * (weather_wind * sway * weight * weight * oscillation);
}
void fragment() {
	vec4 texel = texture(leaf_color, UV) * tint;
	ALBEDO = texel.rgb;
	ALPHA = texel.a;
	ALPHA_SCISSOR_THRESHOLD = cutoff;
	ROUGHNESS = roughness;
	if (has_normal) {
		NORMAL_MAP = texture(leaf_normal, UV).rgb;
	}
}
