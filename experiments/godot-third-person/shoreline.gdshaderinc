uniform bool shore_enabled = false;
uniform sampler2D shore_map : repeat_disable, filter_linear;
uniform float shore_height = 0.05;
uniform float shore_speed = 0.4;
uniform float shore_width = 2.0;
uniform float shore_spacing = 0.8;
uniform float shore_foam = 0.11;

float shore_phase(float distance_to_shore, float time) {
	return (distance_to_shore - time * shore_speed) * 6.2831853 / max(shore_spacing, 0.12);
}

float shore_wave(float distance_to_shore, float time) {
	float edge = 1.0 - smoothstep(0.0, shore_width, abs(distance_to_shore));
	return sin(shore_phase(distance_to_shore, time)) * shore_height * edge;
}
