shader_type canvas_item;
render_mode unshaded;
uniform sampler2D scene : hint_screen_texture, repeat_disable, filter_linear_mipmap;

void fragment() {
	vec3 softened = textureLod(scene, SCREEN_UV, 3.25).rgb;
	float rail = 1.0 - smoothstep(0.12, 0.44, SCREEN_UV.x);
	vec3 tint = mix(vec3(0.18, 0.18, 0.105), vec3(0.12, 0.125, 0.072), rail);
	COLOR = vec4(mix(softened, tint, 0.45 + rail * 0.23), 1.0);
}
