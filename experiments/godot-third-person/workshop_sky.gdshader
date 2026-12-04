shader_type sky;

uniform vec4 zenith : source_color;
uniform vec4 horizon_color : source_color;
uniform vec3 disc_direction = vec3(0.4, 0.6, -0.7);
uniform vec4 sun_color : source_color = vec4(1.0, 0.87, 0.51, 1.0);
uniform float cloud_visibility = 1.0;
uniform float night;
uniform float cloud_density;
uniform float cloud_style;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(41.29, 113.15))) * 43758.5453);
}

float noise2(vec2 point) {
	vec2 cell = floor(point);
	vec2 f = fract(point);
	vec2 s = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(cell), hash(cell + vec2(1, 0)), s.x),
		mix(hash(cell + vec2(0, 1)), hash(cell + vec2(1)), s.x), s.y);
}

void sky() {
	vec3 ray = EYEDIR;
	float up = max(ray.y, 0.0);
	vec3 color = mix(horizon_color.rgb, zenith.rgb, smoothstep(0.0, 0.72, up));
	color = mix(color, zenith.rgb * 0.45, smoothstep(0.0, 0.35, -ray.y));
	if (night > 0.0) {
		vec2 sphere = vec2(atan(ray.z, ray.x), asin(clamp(ray.y, -1.0, 1.0)));
		vec2 stars = sphere * 90.0;
		float star = smoothstep(0.982, 1.0, hash(floor(stars))) *
			(1.0 - smoothstep(0.03, 0.17, length(fract(stars) - 0.5)));
		color += vec3(0.82, 0.9, 1.0) * star * night * smoothstep(0.05, 0.18, up);
	}
	float distance_to_disc = distance(ray, disc_direction);
	float disc = 1.0 - smoothstep(0.033, 0.040, distance_to_disc);
	vec3 disc_color = mix(sun_color.rgb, vec3(0.76, 0.87, 1.0), night);
	color += disc_color * (disc + 0.18 * exp(-distance_to_disc * 11.0));
	if (cloud_visibility > 0.0) {
		vec2 uv = ray.xz / max(0.15, ray.y + 0.22) * (2.3 + cloud_style * 0.15);
		uv += vec2(TIME * 0.012 + cloud_style * 5.1, TIME * 0.006);
		float field = noise2(uv) * 0.64 + noise2(uv * 2.1) * 0.26 + noise2(uv * 4.0) * 0.10;
		float cloud = smoothstep(0.71 - 0.34 * cloud_density, 0.79 - 0.26 * cloud_density, field) * smoothstep(0.02, 0.16, up);
		color = mix(color, mix(vec3(0.90, 0.93, 0.98), vec3(0.19, 0.24, 0.35), night), cloud * cloud_visibility * 0.81);
	}
	COLOR = color;
}
