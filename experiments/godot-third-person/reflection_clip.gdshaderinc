uniform bool reflection_clip = false;
uniform vec3 reflection_eye;
uniform float reflection_plane = 0.0;

bool below_reflection_plane(vec3 world_position, vec3 eye, float tolerance) {
	return reflection_clip && distance(eye, reflection_eye) < 0.015 &&
		world_position.y < reflection_plane - tolerance;
}
