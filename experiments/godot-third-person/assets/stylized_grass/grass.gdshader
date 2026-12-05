// Adapted from StayAtHomeDev's Stylized Grass (MIT), see LICENSE.txt.
shader_type spatial;
render_mode cull_disabled;

uniform vec3 color : source_color = vec3(0.31, 0.45, 0.15);
uniform vec3 color2 : source_color = vec3(0.63, 0.74, 0.33);
uniform sampler2D noise : filter_linear, repeat_enable;
uniform float noiseScale = 20.0;
uniform float wind = 0.45;
uniform bool surface_painted;
uniform bool auto_stone;
uniform sampler2D surface_masks : filter_linear, repeat_disable;
uniform vec2 surface_size = vec2(1.0);
uniform vec2 map_size = vec2(1.0);

varying vec3 worldPos;
varying float coverage;
varying float random_value;

void vertex() {
	vec3 root = MODEL_MATRIX[3].xyz;
	vec2 map_uv = root.xz / map_size;
	float base = INSTANCE_CUSTOM.r;
	if (auto_stone) {
		base *= smoothstep(0.65, 0.78, INSTANCE_CUSTOM.g);
	}
	coverage = base;
	if (surface_painted) {
		vec2 mask_uv = (map_uv * (surface_size - vec2(1.0)) + vec2(0.5)) / surface_size;
		vec4 weights = texture(surface_masks, mask_uv);
		coverage = base * (1.0 - clamp(dot(weights, vec4(1.0)), 0.0, 1.0)) + weights.x;
	}
	random_value = INSTANCE_CUSTOM.b;
	float height = max(VERTEX.y, 0.0);
	float sway = sin(TIME * (1.5 + wind * 0.6) + root.x * 0.31 + root.z * 0.26);
	VERTEX.x += height * height * sway * wind * 0.09;
	worldPos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	if (coverage <= random_value) {
		discard;
	}
	float noiseLevel = texture(noise, worldPos.xz / noiseScale).r;
	vec3 blade = mix(color, color2, 1.0 - UV.y);
	ALBEDO = blade * mix(vec3(0.72, 0.78, 0.63), vec3(1.0), noiseLevel);
	ROUGHNESS = 1.0;
	if (!FRONT_FACING) {
		NORMAL = -NORMAL;
	}
}
