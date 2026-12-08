shader_type spatial;
render_mode cull_disabled;

#include "res://reflection_clip.gdshaderinc"

uniform vec4 stone_color : source_color = vec4(1.0);
uniform sampler2D stone_texture : source_color, hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float stone_roughness = 0.85;
uniform bool world_triplanar = false;
varying vec3 world_position;
varying vec3 world_normal;

void vertex() {
	world_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = MODEL_NORMAL_MATRIX * NORMAL;
}

void fragment() {
	if (below_reflection_plane(world_position, CAMERA_POSITION_WORLD, 0.002)) {
		discard;
	}
	vec3 stone;
	if (world_triplanar) {
		vec3 weights = abs(normalize(world_normal));
		weights /= max(dot(weights, vec3(1.0)), 0.001);
		vec3 p = world_position * 0.72;
		stone = texture(stone_texture, p.zy).rgb * weights.x +
			texture(stone_texture, p.xz).rgb * weights.y +
			texture(stone_texture, p.xy).rgb * weights.z;
	} else {
		stone = texture(stone_texture, UV).rgb;
	}
	ALBEDO = stone * stone_color.rgb;
	ROUGHNESS = stone_roughness;
}
