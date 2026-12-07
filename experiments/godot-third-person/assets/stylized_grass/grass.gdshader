// Adapted from StayAtHomeDev's Stylized Grass (MIT), see LICENSE.txt.
shader_type spatial;
render_mode cull_disabled;

#include "res://terrain_surface.gdshaderinc"

uniform vec3 color : source_color = vec3(0.31, 0.45, 0.15);
uniform vec3 color2 : source_color = vec3(0.63, 0.74, 0.33);
uniform sampler2D noise : filter_linear, repeat_enable;
uniform float noiseScale = 20.0;
global uniform vec3 weather_wind;
uniform float wind = 0.45;
uniform float grass_height = 0.5;
uniform float grass_density = 1.0;
uniform bool manual_grass = false;
uniform sampler2D grass_colors : filter_linear, repeat_disable;
uniform sampler2D grass_settings : filter_linear, repeat_disable;
uniform vec2 paint_size = vec2(1.0);
uniform float bend_strength = 0.65;
uniform int contact_count = 0;
uniform vec4 grass_contacts[4];
uniform float fade_start = 16.0;
uniform float fade_end = 34.0;
uniform bool grass_editor_view = false;
uniform vec2 grass_editor_focus;
uniform float grass_editor_end = 34.0;
uniform bool surface_painted;
uniform bool auto_stone;
uniform sampler2D surface_masks : filter_linear, repeat_disable;
uniform vec2 surface_size = vec2(1.0);
uniform vec2 map_size = vec2(1.0);

varying vec3 worldPos;
varying float tuft_size;
varying vec4 brush_color;

void vertex() {
	vec3 root = MODEL_MATRIX[3].xyz;
	vec2 map_uv = root.xz / map_size;
	float base = INSTANCE_CUSTOM.r;
	if (auto_stone) {
		base *= smoothstep(0.65, 0.78, INSTANCE_CUSTOM.g);
	}
	float coverage = base;
	if (surface_painted) {
		vec2 mask_uv = (map_uv * (surface_size - vec2(1.0)) + vec2(0.5)) / surface_size;
		vec4 weights = terrain_surface_weights(texture(surface_masks, mask_uv), root.xz);
		coverage = base * (1.0 - clamp(dot(weights, vec4(1.0)), 0.0, 1.0)) + weights.x;
	}
	float density = coverage * grass_density;
	float height_scale = grass_height;
	brush_color = vec4(0.0);
	if (manual_grass) {
		vec2 brush_uv = (map_uv * (paint_size - vec2(1.0)) + vec2(0.5)) / paint_size;
		brush_color = texture(grass_colors, brush_uv);
		vec3 parameters = texture(grass_settings, brush_uv).rgb;
		density = (density * (1.0 - brush_color.a) + 2.0 * parameters.y) * (1.0 - parameters.z);
		height_scale = height_scale * (1.0 - brush_color.a) + 1.25 * parameters.x;
	}
	float view_distance = length(root - CAMERA_POSITION_WORLD);
	if (grass_editor_view) {
		float map_distance = distance(root.xz, grass_editor_focus);
		density *= 1.0 - smoothstep(grass_editor_end * 0.72, grass_editor_end, map_distance);
	} else {
		density *= 1.0 - smoothstep(fade_start, fade_end, view_distance);
	}
	float rank = INSTANCE_CUSTOM.b;
	float threshold = floor(rank) + fract(rank) * 0.82;
	tuft_size = smoothstep(threshold, threshold + 0.18, density);
	float tip = clamp(VERTEX.y / max(INSTANCE_CUSTOM.a, 0.001), 0.0, 1.0);
	VERTEX *= tuft_size;
	VERTEX.y *= height_scale;
	float height = max(VERTEX.y, 0.0);
	float sway = sin(TIME * (1.5 + wind * 0.6) + root.x * 0.31 + root.z * 0.26);
	VERTEX.xz += height * height * weather_wind.xz * (0.12 + sway * 0.16) * (0.8 + wind);
	vec3 push = vec3(0.0);
	float nearest = 0.0;
	for (int i = 0; i < contact_count; i++) {
		vec4 contact = grass_contacts[i];
		vec2 away = root.xz - contact.xz;
		float distance_to_paw = length(away);
		float weight = contact.w * (1.0 - smoothstep(0.12, 0.58, distance_to_paw));
		weight *= 1.0 - smoothstep(0.28, 0.60, abs(root.y - contact.y));
		if (weight > nearest) {
			nearest = weight;
			push.xz = away / max(distance_to_paw, 0.08) * 0.16;
		}
	}
	if (nearest > 0.0) {
		vec3 right = MODEL_MATRIX[0].xyz;
		vec3 up = MODEL_MATRIX[1].xyz;
		vec3 forward = MODEL_MATRIX[2].xyz;
		push.y = -height * length(up) * 0.62;
		vec3 local_push = vec3(dot(push, right) / dot(right, right),
			dot(push, up) / dot(up, up), dot(push, forward) / dot(forward, forward));
		VERTEX += local_push * nearest * bend_strength * tip * tip * tuft_size;
	}
	worldPos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	if (tuft_size <= 0.002) {
		discard;
	}
	float noiseLevel = texture(noise, worldPos.xz / noiseScale).r;
	vec3 blade = mix(color, color2, 1.0 - UV.y);
	vec3 tint = pow(brush_color.rgb / max(brush_color.a, 0.001), vec3(2.2));
	blade = blade * (1.0 - brush_color.a) + tint * brush_color.a * mix(0.62, 1.35, 1.0 - UV.y);
	ALBEDO = blade * mix(vec3(0.72, 0.78, 0.63), vec3(1.0), noiseLevel);
	ROUGHNESS = 1.0;
	if (!FRONT_FACING) {
		NORMAL = -NORMAL;
	}
}
