shader_type spatial;
render_mode cull_disabled;

uniform bool painted;
uniform bool surface_painted;
uniform bool auto_stone;
uniform sampler2D surface_masks : filter_linear, repeat_disable;
uniform vec2 surface_size = vec2(1.0);
varying vec3 terrain_normal;
uniform bool show_sculpt_preview;
uniform sampler2D sculpt_preview : filter_linear, repeat_disable;
uniform vec2 sculpt_size = vec2(1.0);
uniform sampler2D map_paint : source_color, filter_linear_mipmap, repeat_disable;

uniform sampler2D grass : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
varying vec2 grass_uv;

void vertex() {
	if (show_sculpt_preview) {
		vec2 pixel_uv = (UV * (sculpt_size - vec2(1.0)) + vec2(0.5)) / sculpt_size;
		VERTEX.y += texture(sculpt_preview, pixel_uv).r;
	}
	grass_uv = VERTEX.xz / 3.5;
	terrain_normal = NORMAL;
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
	if (surface_painted || auto_stone) {
		float flecks = texture(grass, grass_uv * 2.1).r;
		vec3 stone = vec3(0.47, 0.45, 0.40) * (0.78 + flecks * 0.40);
		if (auto_stone) {
			ALBEDO = mix(ALBEDO, stone, 1.0 - smoothstep(0.65, 0.78, normalize(terrain_normal).y));
		}
		if (surface_painted) {
			vec2 mask_uv = (UV * (surface_size - vec2(1.0)) + vec2(0.5)) / surface_size;
			vec4 weights = texture(surface_masks, mask_uv);
			vec3 green_paint = vec3(0.44, 0.52, 0.27) * (0.73 + flecks * 0.4);
			vec3 dirt = vec3(0.50, 0.34, 0.22) * (0.83 + flecks * 0.36);
			vec3 sand = vec3(0.75, 0.65, 0.43) * (0.86 + flecks * 0.30);
			float total = dot(weights, vec4(1.0));
			ALBEDO = ALBEDO * (1.0 - clamp(total, 0.0, 1.0))
				+ (weights.x * green_paint + weights.y * dirt + weights.z * sand + weights.w * stone) / max(1.0, total);
		}
	}
	ROUGHNESS = 0.95;
}
