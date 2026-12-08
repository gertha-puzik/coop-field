shader_type spatial;
render_mode cull_disabled;

#include "res://terrain_surface.gdshaderinc"
#include "res://shoreline.gdshaderinc"
#include "res://reflection_clip.gdshaderinc"

uniform bool trail_preview = false;
uniform sampler2D trail_mask : filter_nearest, repeat_disable;
uniform bool riverbed_shading = false;
uniform bool firefly_glow = false;
uniform vec4 firefly_spots[4];
varying vec3 ground_world;

uniform bool painted;
uniform bool surface_painted;
uniform bool auto_stone;
uniform bool grass_tint_enabled;
uniform sampler2D grass_tint_masks : filter_linear, repeat_disable;
uniform vec2 grass_paint_size = vec2(1.0);
uniform sampler2D surface_masks : filter_linear, repeat_disable;
uniform vec2 surface_size = vec2(1.0);
varying vec3 terrain_normal;
uniform bool show_sculpt_preview;
uniform sampler2D sculpt_preview : filter_linear, repeat_disable;
uniform vec2 sculpt_size = vec2(1.0);
uniform sampler2D map_paint : source_color, filter_linear_mipmap, repeat_disable;

uniform sampler2D grass : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D dirt_tile : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D stony_dirt_tile : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D sand_tile : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D stone_tile : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
varying vec2 grass_uv;

void vertex() {
	if (show_sculpt_preview) {
		vec2 pixel_uv = (UV * (sculpt_size - vec2(1.0)) + vec2(0.5)) / sculpt_size;
		VERTEX.y += texture(sculpt_preview, pixel_uv).r;
	}
	grass_uv = VERTEX.xz / 3.5;
	terrain_normal = NORMAL;
	ground_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	if (below_reflection_plane(ground_world, CAMERA_POSITION_WORLD, 0.035)) {
		discard;
	}
	vec3 tint = COLOR.rgb;
	if (painted && COLOR.a < 0.5) {
		vec4 brush = texture(map_paint, UV);
		tint = brush.rgb;
	}
	float green = smoothstep(-0.02, 0.07, tint.g - tint.r);
	float coverage = UV2.x * (painted ? green : 1.0);
	vec3 blades = texture(grass, grass_uv).rgb;
	float grain = texture(grass, grass_uv * 5.2).r;
	float blotch = texture(grass, grass_uv * 0.63).g;
	float soil_pattern = 0.89 + blotch * 0.14 + grain * 0.075;
	float drift = texture(grass, grass_uv * 0.27 + vec2(0.15)).r;
	float ripple = sin(dot(grass_uv, vec2(57.0, 81.0)) + drift * 8.0 + blotch * 2.5);
	float sand_pattern = 0.93 + ripple * (0.012 + 0.024 * drift) + grain * 0.07;
	float sand_color = painted ? smoothstep(0.55, 0.68, tint.r) : 0.0;
	vec3 base_ground = tint * mix(soil_pattern, sand_pattern, sand_color);
	vec3 green_ground = tint * mix(vec3(0.72), blades * 2.0, 0.72);
	ALBEDO = mix(base_ground, mix(tint, green_ground, 0.7), coverage);
	if (surface_painted || auto_stone) {
		float flecks = texture(grass, grass_uv * 2.1).r;
		vec3 stone = texture(stone_tile, grass_uv).rgb * (0.88 + flecks * 0.21);
		if (auto_stone) {
			ALBEDO = mix(ALBEDO, stone, 1.0 - smoothstep(0.65, 0.78, normalize(terrain_normal).y));
		}
		if (surface_painted) {
			vec2 mask_uv = (UV * (surface_size - vec2(1.0)) + vec2(0.5)) / surface_size;
			vec2 world_xz = grass_uv * 3.5;
			vec4 weights = terrain_surface_weights(texture(surface_masks, mask_uv), world_xz);
			vec3 green_paint = vec3(0.44, 0.52, 0.27) * (0.73 + flecks * 0.4);
			float patches = terrain_noise(world_xz * 0.83 + vec2(7.2));
			vec3 dirt = texture(dirt_tile, grass_uv).rgb;
			vec3 gravel = texture(stony_dirt_tile, grass_uv * 1.53 + vec2(0.37)).rgb;
			dirt = mix(dirt, gravel, smoothstep(0.22, 0.82, patches)) * soil_pattern;
			vec3 sand = texture(sand_tile, grass_uv * 0.88).rgb * sand_pattern;
			float total = dot(weights, vec4(1.0));
			ALBEDO = ALBEDO * (1.0 - clamp(total, 0.0, 1.0))
				+ (weights.x * green_paint + weights.y * dirt + weights.z * sand + weights.w * stone) / max(1.0, total);
		}
	}
	if (grass_tint_enabled) {
		vec2 brush_uv = (UV * (grass_paint_size - vec2(1.0)) + vec2(0.5)) / grass_paint_size;
		vec4 mask = texture(grass_tint_masks, brush_uv);
		if (mask.a > 0.0) {
			vec3 tint_color = pow(mask.rgb / mask.a, vec3(2.2));
			float texture_light = dot(blades, vec3(0.2126, 0.7152, 0.0722));
			vec3 tinted_grass = tint_color * (0.45 + 1.5 * texture_light);
			ALBEDO = mix(ALBEDO, tinted_grass, mask.a * 0.48);
		}
	}
	if (riverbed_shading) {
		vec2 shore = texture(shore_map, UV).rg;
		float depth = max(0.0, shore.y - ground_world.y);
		float riverbed = (1.0 - smoothstep(-0.06, 0.04, shore.x)) * smoothstep(0.015, 0.45, depth);
		ALBEDO *= mix(vec3(1.0), vec3(0.64, 0.75, 0.67), riverbed);
	}
	float shore_wetness = 0.0;
	if (shore_enabled) {
		vec2 shore = texture(shore_map, UV).rg;
		float height_over_water = ground_world.y - shore.y;
		float reach = min(shore_width, 0.35 + shore_height * 9.0);
		float crest = max(0.0, shore_surface_offset(shore.x, TIME - 0.55));
		shore_wetness = (1.0 - smoothstep(0.08, reach, abs(shore.x)));
		shore_wetness *= (1.0 - smoothstep(crest + 0.014, crest + 0.08, height_over_water));
		shore_wetness *= smoothstep(-0.12, -0.015, height_over_water);
		ALBEDO *= mix(1.0, 0.65, shore_wetness);
	}
	if (trail_preview) {
		ALBEDO = mix(ALBEDO, vec3(0.78, 0.72, 0.22), texture(trail_mask, UV).r * 0.46);
	}
	if (firefly_glow) {
		float glow = 0.0;
		for (int i = 0; i < 4; i++) {
			vec4 spot = firefly_spots[i];
			vec3 offset = ground_world - spot.xyz;
			offset.y *= 1.35;
			float falloff = max(0.0, 1.0 - dot(offset, offset) / 7.3);
			glow += falloff * falloff * spot.w;
		}
		EMISSION = vec3(0.12, 0.135, 0.044) * min(glow, 1.0);
	}
	ROUGHNESS = mix(0.95, 0.41, shore_wetness);
}
