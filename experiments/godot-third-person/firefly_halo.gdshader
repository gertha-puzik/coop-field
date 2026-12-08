shader_type spatial;
render_mode unshaded, shadows_disabled, cull_disabled, blend_add, depth_draw_never, skip_vertex_transform;

uniform float strength : hint_range(0.0, 1.0);
varying float pulse;

void vertex() {
	vec3 origin = MODEL_MATRIX[3].xyz;
	float index = float(INSTANCE_ID);
	float phase = fract(dot(origin.xz, vec2(0.748, 1.321))) * 6.283185;
	float t = TIME + index * 1.73 + phase;
	float radius = 0.42 + index * 0.13;
	vec3 flutter = vec3(cos(t * 0.77) * radius, 0.5 + 0.24 * sin(t * 1.15) + index * 0.085, sin(t * 0.6) * radius);
	pulse = strength * (0.32 + 0.68 * smoothstep(-0.9, 0.9, sin(t * (1.1 + index * 0.11))));
	VERTEX += (VIEW_MATRIX * vec4(origin + flutter, 1.0)).xyz;
}

void fragment() {
	float radius = length(UV - vec2(0.5));
	float halo = 1.0 - smoothstep(0.0, 0.5, radius);
	float aa = max(fwidth(radius), 0.01);
	float core = (1.0 - smoothstep(0.07, 0.09 + aa, radius)) * min(1.0, 0.09 / aa);
	ALBEDO = vec3(0.83, 0.91, 0.32);
	ALPHA = pulse * (0.34 * halo * halo + 0.66 * core * halo);
}
