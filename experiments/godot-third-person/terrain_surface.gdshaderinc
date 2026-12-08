float terrain_hash(vec2 cell) {
	return fract(sin(dot(cell, vec2(127.1, 311.7))) * 43758.5453);
}

float terrain_noise(vec2 point) {
	vec2 cell = floor(point);
	vec2 edge = fract(point);
	edge = edge * edge * (3.0 - 2.0 * edge);
	return mix(
		mix(terrain_hash(cell), terrain_hash(cell + vec2(1.0, 0.0)), edge.x),
		mix(terrain_hash(cell + vec2(0.0, 1.0)), terrain_hash(cell + vec2(1.0)), edge.x),
		edge.y
	);
}

vec4 terrain_surface_weights(vec4 weights, vec2 world_xz) {
	float room = 1.0 - clamp(weights.z + weights.w, 0.0, 1.0);
	if (weights.y <= 0.0 || weights.y >= room) {
		return weights;
	}
	float dirt = weights.y / room;
	float uneven = terrain_noise(world_xz * 2.5) * 0.7 + terrain_noise(world_xz * 6.0) * 0.3;
	float edge = 4.0 * dirt * (1.0 - dirt);
	float next_dirt = clamp(dirt + (uneven - 0.5) * 0.48 * edge, 0.0, 1.0);
	weights.x *= (1.0 - next_dirt) / (1.0 - dirt);
	weights.y = next_dirt * room;
	return weights;
}
