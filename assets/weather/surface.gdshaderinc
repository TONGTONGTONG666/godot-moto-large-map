uniform vec2 weather_surface_state = vec2(0.0);

float ride_weather_hash(vec2 cell) {
	vec3 hash = fract(vec3(cell.xyx) * vec3(0.1031, 0.1030, 0.0973));
	hash += dot(hash, hash.yzx + 33.33);
	return fract((hash.x + hash.y) * hash.z);
}

float ride_weather_noise(vec2 position) {
	vec2 cell = floor(position);
	vec2 edge = fract(position);
	edge = edge * edge * (3.0 - 2.0 * edge);
	return mix(mix(ride_weather_hash(cell), ride_weather_hash(cell + vec2(1.0, 0.0)), edge.x),
		mix(ride_weather_hash(cell + vec2(0.0, 1.0)), ride_weather_hash(cell + vec2(1.0)), edge.x), edge.y);
}

void apply_ride_weather(vec3 world_position, float normal_y, float road_weight,
		inout vec3 albedo, inout float roughness) {
	float wet = weather_surface_state.x;
	float snow = weather_surface_state.y;
	if (max(wet, snow) <= 0.0001) {
		return;
	}
	float patch = ride_weather_noise(world_position.xz * 0.53);
	float level = smoothstep(0.71, 0.98, normal_y);
	float pooled = wet * level * smoothstep(0.57, 0.91, patch);
	albedo *= mix(vec3(1.0), vec3(0.64, 0.71, 0.75), wet * (0.76 + 0.24 * level));
	roughness = mix(roughness, mix(0.47, 0.12, pooled), wet * mix(0.45, 0.80, road_weight));
	if (snow > 0.0001) {
		float slope = smoothstep(0.30, 0.83, normal_y);
		float coverage = slope * snow * mix(0.79 + 0.21 * patch, 0.25 + 0.64 * patch, road_weight);
		float clumps = ride_weather_noise(world_position.xz * 3.2);
		vec3 snow_color = mix(vec3(0.69, 0.77, 0.83), vec3(0.87, 0.92, 0.96), clumps);
		albedo = mix(albedo, snow_color, coverage);
		roughness = mix(roughness, 0.84, coverage);
	}
}
