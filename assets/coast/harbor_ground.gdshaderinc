float harbor_ground_weight(vec2 at) {
	return smoothstep(4340.0, 4400.0, at.x) * (1.0 - smoothstep(5130.0, 5290.0, at.x))
		* smoothstep(-560.0, -400.0, at.y) * (1.0 - smoothstep(77.0, 130.0, at.y));
}

vec3 harbor_meadow(sampler2D map, vec2 at, vec3 original, float weight) {
	if (weight <= 0.0) {
		return original;
	}
	float field = 0.5 + 0.22 * sin(at.x * 0.049 + cos(at.y * 0.032) * 2.2)
		+ 0.19 * cos(at.y * 0.071 + sin(at.x * 0.034) * 3.2)
		+ 0.09 * sin(at.x * 0.21 + at.y * 0.16);
	vec3 fine = texture(map, vec2(at.x + at.y * 0.7, at.y - at.x * 0.7) * 0.39).rgb;
	vec3 ground = mix(texture(map, at * 0.081).rgb, fine, 0.62);
	ground *= mix(vec3(0.49, 0.66, 0.44), vec3(1.03, 1.02, 0.69), smoothstep(0.08, 0.93, field));
	return mix(original, ground, weight);
}
