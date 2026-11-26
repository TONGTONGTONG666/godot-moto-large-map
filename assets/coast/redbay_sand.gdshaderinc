float ride_redbay_dunes(vec2 at) {
	return 1.0 - smoothstep(0.45, 1.0, length((at - vec2(3440.0, 938.0)) / vec2(286.0, 83.0)));
}

vec3 ride_dune_sand(vec2 at, float grain, float footprint) {
	float wind = ride_ground_noise(at * vec2(0.28, 0.46), footprint * 0.46);
	float ripples = 0.5 + 0.5 * cos(at.y * 24.0 + at.x * 9.0 + wind * 2.6);
	ripples = mix(ripples, 0.5, smoothstep(0.03, 0.21, footprint));
	return vec3(0.57, 0.43, 0.28) * (0.86 + wind * 0.14 + grain * 0.12 + ripples * 0.055);
}
