shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_always, cull_disabled;

#include "res://shoreline.gdshaderinc"

uniform bool reflection_enabled = false;
uniform sampler2D reflection_texture : filter_linear, repeat_disable;
uniform mat4 reflection_projection;
uniform float reflection_height = 0.0;
uniform float reflection_wave_distortion : hint_range(0.0, 1.0, 0.01) = 0.15;
uniform float reflection_blur : hint_range(0.0, 1.0, 0.01) = 0.19;
uniform bool rain_ripples = false;
uniform float weather_rain = 0.65;
uniform vec2 wind_uv_offset;
uniform float water_scene_light = 0.72;
uniform vec4 player_ripples[8];

varying float still_water_height;

float reflection_wave(float phase) {
	// Fade crests that are too far away to cover a pixel consistently.
	return sin(phase) * (1.0 - smoothstep(0.45, 1.6, fwidth(phase)));
}

vec2 reflection_ripple(vec2 world_xz, float time) {
	float across = dot(world_xz, vec2(2.1, 6.2)) - time * 1.7;
	float diagonal = dot(world_xz, vec2(-3.9, 4.2)) + time * 1.2;
	return vec2(
		reflection_wave(across) + 0.45 * reflection_wave(diagonal),
		0.4 * reflection_wave(diagonal) - 0.22 * reflection_wave(across)
	);
}

vec3 sample_reflection(vec2 uv) {
	vec3 center = texture(reflection_texture, uv).rgb;
	if (reflection_blur <= 0.0) {
		return center;
	}
	// Viewport captures have no mip chain. Filter in reflection texels.
	vec2 radius = (reflection_blur * 9.0) / vec2(textureSize(reflection_texture, 0));
	vec2 horizontal = vec2(radius.x, 0.0);
	vec2 vertical = vec2(0.0, radius.y);
	return center * 0.4 + 0.15 * (
		texture(reflection_texture, uv + horizontal).rgb +
		texture(reflection_texture, uv - horizontal).rgb +
		texture(reflection_texture, uv + vertical).rgb +
		texture(reflection_texture, uv - vertical).rgb
	);
}

vec2 ring_gradient(vec2 offset, float radius, float fade) {
	float d = length(offset);
	float ring = (d - radius) * 28.0;
	float band = 1.0 - smoothstep(0.0, 2.7, abs(ring));
	return offset / max(d, 0.01) * sin(ring * 2.2) * band * fade;
}

group_uniforms Colors;
uniform vec4 shallow_color : source_color = vec4(0.32, 0.52, 0.44, 0.18); // Verde musgo claro e cristalino
uniform vec4 deep_color : source_color = vec4(0.06, 0.19, 0.16, 0.92);   // Verde floresta escuro profundo
uniform float depth_distance : hint_range(0.1, 15.0, 0.1) = 3.2;
uniform float beer_factor : hint_range(0.1, 5.0, 0.1) = 1.4;             // Absorção exponencial (Lei de Beer)

group_uniforms Refraction_and_Caustics;
uniform float refraction_strength : hint_range(0.0, 0.5, 0.01) = 0.12;   // Escala em metros (independente da distância da câmera)
uniform vec3 caustic_color : source_color = vec3(0.85, 0.95, 0.65);      // Luz solar amarelada/esverdeada
uniform float caustic_strength : hint_range(0.0, 3.0, 0.05) = 0.95;
uniform float caustic_scale : hint_range(0.1, 10.0, 0.1) = 1.8;
uniform float caustic_speed : hint_range(0.01, 1.0, 0.01) = 0.12;
uniform float caustic_fade_depth : hint_range(0.5, 15.0, 0.1) = 4.5;

group_uniforms Foam;
uniform vec4 foam_color : source_color = vec4(0.92, 0.95, 0.88, 0.80);
uniform float foam_distance : hint_range(0.01, 2.0, 0.01) = 0.22;
uniform float foam_scale : hint_range(0.5, 20.0, 0.5) = 6.0;
uniform float foam_speed : hint_range(0.01, 2.0, 0.01) = 0.08;
uniform sampler2D foam_noise_texture : hint_default_white, filter_linear_mipmap, repeat_enable;

group_uniforms Surface_Waves;
uniform vec2 wave_speed = vec2(0.025, 0.018);
uniform float wave_scale : hint_range(0.5, 20.0, 0.5) = 4.5;
uniform sampler2D wave_noise_texture : hint_normal, filter_linear_mipmap, repeat_enable;
uniform float normal_strength : hint_range(0.0, 2.0, 0.05) = 0.55;

group_uniforms Surface_PBR;
uniform float fresnel_power : hint_range(0.5, 8.0, 0.1) = 3.5;
uniform vec3 fresnel_color : source_color = vec3(0.45, 0.58, 0.50);

// Buffers nativos da Godot 4 (filter_nearest no depth evita criar pontos fantasmas nas bordas!)
uniform sampler2D depth_texture : hint_depth_texture, repeat_disable, filter_nearest;
uniform sampler2D screen_texture : hint_screen_texture, repeat_disable, filter_linear_mipmap;

// Voronoi procedural para gerar malha de cáusticas luminosas no fundo do rio
vec2 hash2(vec2 p) {
	return fract(sin(vec2(dot(p, vec2(127.1, 311.7)), dot(p, vec2(269.5, 183.3)))) * 43758.5453);
}

float voronoi_caustics(vec2 uv, float time) {
	vec2 i_st = floor(uv);
	vec2 f_st = fract(uv);
	float m_dist1 = 1.0;
	float m_dist2 = 1.0;
	for (int y = -1; y <= 1; y++) {
		for (int x = -1; x <= 1; x++) {
			vec2 neighbor = vec2(float(x), float(y));
			vec2 point = hash2(i_st + neighbor);
			point = 0.5 + 0.5 * sin(time + 6.2831 * point);
			vec2 diff = neighbor + point - f_st;
			float dist = length(diff);
			if (dist < m_dist1) {
				m_dist2 = m_dist1;
				m_dist1 = dist;
			} else if (dist < m_dist2) {
				m_dist2 = dist;
			}
		}
	}
	float edge = m_dist2 - m_dist1;
	return pow(clamp(1.0 - edge * 2.2, 0.0, 1.0), 3.0);
}

// Reconstrói a posição View-Space a partir de um UV e do Depth Buffer (Reverse-Z da Godot 4.3+)
vec3 reconstruct_view_pos(vec2 uv, float raw_depth, mat4 inv_proj) {
	#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	vec4 clip = vec4(vec3(uv, raw_depth) * 2.0 - 1.0, 1.0);
#else
	vec4 clip = vec4(uv * 2.0 - 1.0, raw_depth, 1.0);
#endif
	vec4 view = inv_proj * clip;
	return view.xyz / view.w;
}

void vertex() {
	still_water_height = VERTEX.y;
	if (shore_enabled) {
		float edge_distance = texture(shore_map, UV).r;
		VERTEX.y += shore_surface_offset(edge_distance, TIME);
	}
}

void fragment() {
	// 1. Normais de superfície em duas camadas cruzadas
	vec2 uv_offset1 = UV * wave_scale + TIME * wave_speed + wind_uv_offset;
	vec2 uv_offset2 = UV * (wave_scale * 1.35) - TIME * (wave_speed * 0.75) + vec2(0.37, 0.61);
	vec3 n1 = texture(wave_noise_texture, uv_offset1).rgb;
	vec3 n2 = texture(wave_noise_texture, uv_offset2).rgb;
	vec3 blended_normal_map = normalize(mix(n1, n2, 0.5));
	vec2 normal_distortion = (blended_normal_map.xy * 2.0 - 1.0) * normal_strength * (1.0 + clamp(length(weather_wind), 0.0, 1.0) * 0.12);

	// 2. Posição 3D da superfície da água e do fundo REAL (sem distorção)
	float raw_depth_unrefracted = textureLod(depth_texture, SCREEN_UV, 0.0).r;
	vec3 view_pos_unrefracted = reconstruct_view_pos(SCREEN_UV, raw_depth_unrefracted, INV_PROJECTION_MATRIX);
	vec3 world_pos_unrefracted = (INV_VIEW_MATRIX * vec4(view_pos_unrefracted, 1.0)).xyz;
	vec3 surface_world_pos = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec2 wake = vec2(0.0);
	float wake_crest = 0.0;
	for (int i = 0; i < 8; i++) {
		vec4 ripple = player_ripples[i];
		if (ripple.w < 0.95 && abs(ripple.z - still_water_height) < 0.13) {
			vec2 offset = surface_world_pos.xz - ripple.xy;
			float distance_to_ring = length(offset) - ripple.w * 0.68;
			float fade = (1.0 - smoothstep(0.08, 0.95, ripple.w)) * smoothstep(0.0, 0.14, ripple.w);
			float softness = clamp(fwidth(length(offset)), 0.015, 0.06);
			wake_crest = max(wake_crest, (1.0 - smoothstep(0.005, 0.045 + softness * 0.6, abs(distance_to_ring))) * fade);
			wake += ring_gradient(offset, ripple.w * 0.68, fade * 0.24);
		}
	}
	vec2 rain_wake = vec2(0.0);
	float rain_crest = 0.0;
	if (rain_ripples) {
		// Keep drop positions fixed as precipitation changes.
		vec2 grid = surface_world_pos.xz * 2.8;
		vec2 seed = hash2(floor(grid));
		float age = fract(TIME * (1.5 + seed.x * 0.35) + seed.y);
		vec2 drop = fract(grid) - (vec2(0.33) + seed * 0.34);
		float radius = age * 0.29;
		float fade = smoothstep(0.015, 0.13, age) * (1.0 - smoothstep(0.32, 0.98, age));
		float edge = abs(length(drop) - radius);
		float footprint = max(length(dFdx(grid)), length(dFdy(grid)));
		rain_crest = (1.0 - smoothstep(0.009, 0.036 + min(footprint, 0.06), edge)) *
			fade * (1.0 - smoothstep(0.14, 0.30, footprint));
		rain_wake = ring_gradient(drop, radius, fade * 0.30 * weather_rain);
	}
	normal_distortion += wake + rain_wake;


	// Distância ao longo do raio de visão e distância vertical real em metros no mundo (independente do ângulo da câmera!)
	float ray_depth_unrefracted = max(0.0, VERTEX.z - view_pos_unrefracted.z);
	float vertical_depth_unrefracted = max(0.0, surface_world_pos.y - world_pos_unrefracted.y);
	// Usa uma combinação estável da profundidade vertical e do raio para que nem olhando de cima nem de lado dê saltos
	float water_depth = mix(vertical_depth_unrefracted, ray_depth_unrefracted, 0.35);

	// 3. Refração escalada pela distância da câmera (-VERTEX.z) e pela profundidade da água
	// Assim, quando você afasta a câmera, a refração diminui proporcionalmente na tela e não atravessa o pilar!
	float camera_dist = max(0.5, -VERTEX.z);
	float contact_fade = smoothstep(0.015, 0.18, vertical_depth_unrefracted);
	float refraction_depth_scale = clamp(water_depth / 0.5, 0.0, 1.0) * contact_fade;
	vec2 uv_offset = (normal_distortion * refraction_strength * refraction_depth_scale) / camera_dist;
	vec2 refracted_uv = clamp(SCREEN_UV + uv_offset, vec2(0.001), vec2(0.999));

	// 4. Verifica a profundidade do ponto refratado
	float raw_depth_refracted = textureLod(depth_texture, refracted_uv, 0.0).r;
	vec3 view_pos_refracted = reconstruct_view_pos(refracted_uv, raw_depth_refracted, INV_PROJECTION_MATRIX);
	vec3 world_pos_refracted = (INV_VIEW_MATRIX * vec4(view_pos_refracted, 1.0)).xyz;

	// Se o pixel refratado bater em algo ACIMA da superfície da água (ou mais perto da câmera que a água),
	// fazemos um fallback suave para o ponto sem refração
	float is_underwater = step(world_pos_refracted.y, surface_world_pos.y + 0.01) * step(view_pos_refracted.z, VERTEX.z + 0.01);
	refracted_uv = mix(SCREEN_UV, refracted_uv, is_underwater);
	vec3 final_bottom_world_pos = mix(world_pos_unrefracted, world_pos_refracted, is_underwater);

	float refracted_ray_depth = max(0.0, VERTEX.z - view_pos_refracted.z);
	float refracted_vert_depth = max(0.0, surface_world_pos.y - world_pos_refracted.y);
	float final_water_depth = mix(water_depth, mix(refracted_vert_depth, refracted_ray_depth, 0.35), is_underwater);

	// 5. Gradiente Água Rasa -> Profunda com absorção exponencial (Beer's Law)
	float depth_normalized = clamp(final_water_depth / depth_distance, 0.0, 1.0);
	float basin_depth = UV2.y;
	float deep_basin = smoothstep(0.27, 0.46, basin_depth);
	float water_absorption = max(1.0 - exp(-depth_normalized * beer_factor * 2.5), deep_basin * 0.47);
	vec4 water_tint = mix(shallow_color, deep_color, water_absorption);

	// 6. Cáusticas projetadas no fundo submerso
	// Atenua as cáusticas em paredes totalmente verticais (usando derivadas dFdx/dFdy da posição do mundo)
	vec3 bottom_dx = dFdx(final_bottom_world_pos);
	vec3 bottom_dy = dFdy(final_bottom_world_pos);
	vec3 bottom_normal_world = normalize(cross(bottom_dx, bottom_dy));
	float upward_surface_mask = clamp(abs(bottom_normal_world.y), 0.15, 1.0);

	vec2 caustic_uv = final_bottom_world_pos.xz * caustic_scale + normal_distortion * 0.12;
	float c1 = 0.0;
	float c2 = 0.0;
	if (caustic_strength > 0.0) {
		c1 = voronoi_caustics(caustic_uv, TIME * caustic_speed * 6.0);
		c2 = voronoi_caustics(caustic_uv * 1.4 + vec2(2.3, 1.7), -TIME * caustic_speed * 4.5);
	}
	float caustics = (c1 + c2 * 0.6) * upward_surface_mask;

	float caustic_depth_mask = smoothstep(0.05, 0.35, final_water_depth) * (1.0 - smoothstep(0.5, caustic_fade_depth, final_water_depth));
	vec3 caustic_light = caustic_color * caustics * caustic_strength * caustic_depth_mask;

	// 7. Cena refratada no fundo + Cáusticas + Absorção da água
	vec3 screen_bg = textureLod(screen_texture, refracted_uv, 0.0).rgb;
	vec3 underwater_color = screen_bg + caustic_light * screen_bg;
	vec3 final_water_color = mix(underwater_color, water_tint.rgb * water_scene_light, water_tint.a);

	// 8. Espuma orgânica e estável em qualquer ângulo/distância
	// Usamos coordenadas de mundo (surface_world_pos.xz) para o ruído e distância 3D euclidiana até o ponto submerso
	float distance_above_bottom = surface_world_pos.y - world_pos_unrefracted.y;
	vec2 world_uv = surface_world_pos.xz * (foam_scale * 0.15);
	vec2 foam_uv1 = world_uv + vec2(TIME * foam_speed, TIME * (foam_speed * 0.6));
	vec2 foam_uv2 = world_uv * 1.6 - vec2(TIME * (foam_speed * 0.5), TIME * foam_speed);
	float foam_noise = (texture(foam_noise_texture, foam_uv1).r + texture(foam_noise_texture, foam_uv2).r) * 0.5;

	float shore_factor = 1.0 - smoothstep(0.0, foam_distance, length(surface_world_pos - world_pos_unrefracted));
	float foam_mask = smoothstep(0.35, 0.85, shore_factor * (0.55 + 0.65 * foam_noise));
	foam_mask *= shore_factor * foam_color.a;

	if (shore_enabled) {
		float edge_distance = texture(shore_map, UV).r;
		float along_shore = 1.0 - smoothstep(0.02, min(0.42, shore_width), abs(edge_distance));
		float contact = 1.0 - smoothstep(0.018, foam_distance, max(distance_above_bottom, 0.0));
		float crest = 0.5 + 0.5 * sin(shore_phase(0.0, TIME));
		float breakup = smoothstep(0.22, 0.76, foam_noise);
		foam_mask = along_shore * contact * crest * shore_foam * breakup;
	}

	float fresnel = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), fresnel_power);
	final_water_color = mix(final_water_color, fresnel_color * water_scene_light, fresnel * 0.22);
	vec2 reflected_ripple = reflection_ripple(surface_world_pos.xz, TIME);
	if (reflection_enabled && abs(still_water_height - reflection_height) < 0.055) {
		vec4 clip = reflection_projection * vec4(surface_world_pos.x, still_water_height, surface_world_pos.z, 1.0);
		vec2 reflection_uv = clip.xy / max(clip.w, 0.001) * vec2(0.5, -0.5) + 0.5;
		reflection_uv += contact_fade * (
			(normal_distortion - wake) * mix(0.009, 0.014, weather_rain) * mix(1.0, 0.04, deep_basin) +
			reflected_ripple * reflection_wave_distortion * mix(0.019, 0.024, weather_rain) * mix(1.0, 0.04, deep_basin) +
			wake * 0.012
		);
		float edge = min(min(reflection_uv.x, reflection_uv.y), 1.0 - max(reflection_uv.x, reflection_uv.y));
		if (clip.w > 0.0 && edge > 0.0) {
			vec3 reflection = sample_reflection(reflection_uv);
			final_water_color = mix(final_water_color, reflection, (0.13 + fresnel * 0.53) * smoothstep(0.0, 0.06, edge));
		}
	}
	final_water_color += vec3(0.035, 0.046, 0.041) * wake_crest * (0.42 + 0.58 * water_scene_light);
	// Impacts remain visible even when the surface reflects little light, or
	// when the normal distortion is damped in deep water.
	final_water_color += vec3(0.075, 0.092, 0.104) * mix(0.0, 1.5, weather_rain) * rain_crest * (0.64 + 0.36 * water_scene_light);
	final_water_color += vec3(length(wake + rain_wake) * 0.03 * water_scene_light);
	vec3 result = mix(final_water_color, foam_color.rgb * water_scene_light, foam_mask);
	// The scene capture and the underwater buffer are already lit.
	float peak = max(result.r, max(result.g, result.b));
	float excess = max(peak - 0.52, 0.0);
	float limited = min(peak, 0.52) + excess / (1.0 + excess * 2.4);
	ALBEDO = result * (limited / max(peak, 0.001));
	ALPHA = 1.0;
}
