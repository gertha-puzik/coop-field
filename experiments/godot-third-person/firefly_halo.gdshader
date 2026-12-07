shader_type spatial;
render_mode unshaded, shadows_disabled, cull_disabled, blend_add, depth_draw_never;

void vertex() {
	mat4 facing = mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
	MODELVIEW_MATRIX = VIEW_MATRIX * facing;
}

void fragment() {
	float halo = 1.0 - smoothstep(0.0, 0.50, length(UV - vec2(0.5)));
	ALBEDO = vec3(0.72, 0.83, 0.2);
	ALPHA = halo * halo * COLOR.r * 0.62;
}
