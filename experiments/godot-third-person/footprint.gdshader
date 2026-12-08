shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never;

uniform sampler2D paw : filter_linear_mipmap_anisotropic, repeat_disable;
varying float camera_distance;

void vertex() {
	vec4 view_position = MODELVIEW_MATRIX * vec4(VERTEX, 1.0);
	camera_distance = length(view_position.xyz);
	vec4 original = PROJECTION_MATRIX * view_position;
	// Offset only the depth so the sprite keeps its position on the ground.
	vec4 raised = PROJECTION_MATRIX * (view_position + vec4(0.0, 0.0, 0.025, 0.0));
	original.z = raised.z * original.w / raised.w;
	POSITION = original;
}

void fragment() {
	ALBEDO = COLOR.rgb;
	ALPHA = texture(paw, UV).a * COLOR.a * (1.0 - smoothstep(7.0, 12.0, camera_distance));
}
