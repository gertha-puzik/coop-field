shader_type canvas_item;
render_mode unshaded;
uniform sampler2D screen : hint_screen_texture, repeat_disable, filter_linear_mipmap;

void fragment() {
	vec3 softened = textureLod(screen, SCREEN_UV, 2.55).rgb;
	COLOR = vec4(mix(softened, vec3(0.17, 0.18, 0.09), 0.23), 1.0);
}
