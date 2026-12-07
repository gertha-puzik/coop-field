global uniform vec3 weather_wind;
uniform bool shore_enabled = false;
uniform sampler2D shore_map : repeat_disable, filter_linear;
uniform float shore_height = 0.05;
uniform float shore_speed = 0.4;
uniform float shore_width = 2.0;
uniform float shore_spacing = 0.8;
uniform float shore_foam = 0.11;

float shore_phase(float distance_to_shore, float time) {
	return (distance_to_shore - time * shore_speed * (1.0 + length(weather_wind) * 0.35)) * 6.2831853 / max(shore_spacing, 0.12);
}

float shore_wave(float distance_to_shore, float time) {
	float edge = 1.0 - smoothstep(0.0, shore_width, abs(distance_to_shore));
	return sin(shore_phase(distance_to_shore, time)) * shore_height * (1.0 + length(weather_wind) * 0.35) * edge;
}

// Keep the newly flooded strip connected to the pond. Inland run-up recedes
// monotonically, while crests still travel along the distance field in the water.
float shore_surface_offset(float distance_to_shore, float time) {
	float crest = 0.5 + 0.5 * sin(shore_phase(0.0, time));
	float apron = crest * shore_height * (1.0 + length(weather_wind) * 0.35) * (1.0 - smoothstep(0.0, 0.34, max(0.0, distance_to_shore)));
	float connected_edge = smoothstep(-0.7, -0.14, distance_to_shore);
	return mix(shore_wave(distance_to_shore, time), apron, connected_edge);
}
