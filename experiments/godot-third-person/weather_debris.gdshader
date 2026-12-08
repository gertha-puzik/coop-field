shader_type particles;
render_mode disable_force;

global uniform vec3 weather_wind;
uniform float layers : hint_range(0.0, 1.0) = 0.7;

void start() {
	float seed = float(NUMBER + 1u);
	vec3 spread = fract(sin(seed * vec3(127.1, 35.3, 91.7)) * 4375.7);
	TRANSFORM = EMISSION_TRANSFORM;
	TRANSFORM[3].xyz += (spread - vec3(0.5)) * vec3(20.0, 3.8, 20.0);
	CUSTOM.x = spread.x;
	CUSTOM.y = spread.y;
	CUSTOM.z = 0.0;
}

void process() {
	CUSTOM.z += DELTA / LIFETIME;
	float wobble = sin(CUSTOM.z * 11.0 + CUSTOM.x * 6.28);
	VELOCITY = weather_wind * (3.2 + 3.5 * CUSTOM.x) + vec3(0.0, 0.17 * wobble - 0.18, 0.0);
	float a = wobble + CUSTOM.z * 5.0;
	TRANSFORM[0].xyz = vec3(cos(a), sin(a), 0.0);
	TRANSFORM[1].xyz = vec3(-sin(a), cos(a), 0.0);
	float fade = smoothstep(0.0, 0.18, CUSTOM.z) * (1.0 - smoothstep(0.68, 1.0, CUSTOM.z));
	vec3 color = mix(vec3(0.52, 0.55, 0.22), vec3(0.76, 0.67, 0.46), CUSTOM.y);
	COLOR = vec4(color, fade * min(length(weather_wind) * 1.2, 0.78) * layers);
}
