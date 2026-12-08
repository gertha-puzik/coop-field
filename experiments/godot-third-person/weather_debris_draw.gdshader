shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled;
varying float particle_kind;
void vertex() {
	particle_kind = INSTANCE_CUSTOM.y;
	float band = step(0.65, INSTANCE_CUSTOM.y);
	VERTEX.x *= mix(0.32, 2.35, band);
	VERTEX.y *= mix(0.46, 0.15, band);
}
void fragment() {
	vec2 p = abs(UV - 0.5);
	float leaf = 1.0 - smoothstep(0.32, 0.5, p.x + p.y);
	float stream = (1.0 - smoothstep(0.12, 0.49, p.x)) * (1.0 - smoothstep(0.08, 0.48, p.y));
	float thin = step(0.65, particle_kind);
	ALBEDO = mix(COLOR.rgb, vec3(0.86, 0.88, 0.81), thin);
	ALPHA = mix(leaf, stream * 0.24, thin) * COLOR.a;
}
