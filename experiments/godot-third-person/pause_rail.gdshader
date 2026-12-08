shader_type canvas_item;
render_mode unshaded;
void fragment() {
	COLOR = vec4(0.13, 0.15, 0.075, 0.92 * (1.0 - smoothstep(0.05, 1.0, UV.y)));
}
