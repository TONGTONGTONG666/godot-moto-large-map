#include "res://assets/weather/surface.gdshaderinc"

float ride_ground_footprint(vec2 at) {
	return max(length(dFdx(at)), length(dFdy(at)));
}

float ride_ground_noise(vec2 at, float footprint) {
	if (footprint >= 0.95) {
		return 0.5;
	}
	return mix(ride_weather_noise(at), 0.5, smoothstep(0.30, 0.95, footprint));
}

float ride_ground_relief(float footprint) {
	return 1.0 - smoothstep(0.06, 0.36, footprint);
}

vec3 ride_ground_normal(vec3 normal, vec2 relief) {
	vec3 planar = vec3(relief.x, 0.0, relief.y);
	return normalize(normal + planar - normal * dot(normal, planar));
}

vec2 ride_ground_scan_normal(sampler2D scan, vec2 uv) {
	return (texture(scan, uv).rg * 2.0 - 1.0) * vec2(1.0, -1.0);
}

vec3 ride_scrub_tint(vec2 at) {
	float shade = 0.5 + 0.5 * sin(at.x * 0.024 + at.y * 0.016) * cos(at.y * 0.021);
	return mix(vec3(0.72, 0.84, 0.64), vec3(0.98, 1.06, 0.79), shade);
}

float ride_frayed_edge(float across, float mottling, float grit) {
	return smoothstep(0.81, 1.02, across + (mottling - 0.5) * 0.14 + (grit - 0.5) * 0.09);
}

float ride_paint_coverage(vec2 at, float footprint, float mottling, float grit) {
	float islands = ride_ground_noise(at * 3.1 + vec2(14.0, 67.0), footprint * 3.1);
	float coating = islands * 0.46 + mottling * 0.24 + grit * 0.30;
	float intact = smoothstep(0.29, 0.53, coating);
	return mix(0.36 + intact * 0.62, 0.83, smoothstep(0.055, 0.33, footprint));
}

// Replace the scan's repeating long cracks with a displaced aggregate sample.
float ride_asphalt_scan_weight(float u) {
	float band = fract(u);
	return smoothstep(0.027, 0.063, abs(band - 0.123))
		* smoothstep(0.054, 0.100, abs(band - 0.782));
}

vec3 ride_asphalt_scan(sampler2D scan, vec2 uv, float footprint) {
	vec3 base = texture(scan, uv).rgb;
	if (footprint < 1.5) {
		vec2 alternate = mat2(vec2(0.866, 0.5), vec2(-0.5, 0.866)) * uv * 2.11 + vec2(0.32, 0.37);
		float base_weight = ride_asphalt_scan_weight(uv.x);
		base_weight *= 0.70 + smoothstep(0.10, 0.42, footprint) * 0.30;
		base = mix(texture(scan, alternate).rgb, base, base_weight);
	}
	return base;
}

// Width and length are measured in metres for both route and planar UVs.
vec2 ride_repair_mask(vec2 metres, float mottling, float grit, float footprint) {
	if (footprint >= 0.76) {
		return vec2(0.0);
	}
	vec2 grid = metres / vec2(4.1, 10.8);
	vec2 cell = floor(grid);
	float age = ride_weather_hash(cell + vec2(11.0, 23.0));
	float active = step(0.66, age) * (1.0 - smoothstep(0.18, 0.76, footprint));
	vec2 offset = (fract(grid) - vec2(mix(0.28, 0.72, fract(age * 17.0)), mix(0.30, 0.70, fract(age * 29.0))))
		* vec2(4.1, 10.8);
	vec2 size = vec2(mix(0.37, 0.87, fract(age * 11.0)), mix(0.62, 1.64, fract(age * 7.0)));
	vec2 bounds = abs(offset + vec2(offset.y * (age - 0.75) * 0.44, 0.0)) - size;
	float cut = max(bounds.x, bounds.y) + (grit - 0.5) * 0.14 + (mottling - 0.5) * 0.19;
	float aa = max(footprint * 0.65, 0.009);
	float fill = (1.0 - smoothstep(-aa, aa, cut)) * active;
	float seal = (1.0 - smoothstep(0.013, 0.025 + aa, abs(cut)))
		* (1.0 - smoothstep(0.035, 0.16, footprint)) * active;
	return vec2(fill, seal);
}

// The film darkens pavement as soon as rain starts. Standing water collects in
// broader depressions and survives longer at the verge and the sides of ruts.
vec2 ride_ground_wetness(vec2 at, float slope, float footprint, float mottling, float grit,
		float permeability, float drain_edge, float tire_track, float pooling,
		inout vec3 color, inout float roughness) {
	float wet = weather_surface_state.x;
	float film = 0.0;
	float water = 0.0;
	if (wet > 0.0001) {
		vec2 runoff = mat2(vec2(0.943, 0.333), vec2(-0.333, 0.943)) * at;
		vec2 bent = runoff + (mottling - 0.5) * vec2(0.91, -0.77);
		float basin = ride_ground_noise(bent * vec2(0.53, 0.39) + vec2(8.0, 13.0), footprint * 0.53);
		float flow = ride_ground_noise(runoff * vec2(2.25, 1.42) + vec2(31.0, 17.0), footprint * 2.25);
		float holding = basin * 0.63 + flow * 0.25 + mottling * 0.075 + grit * 0.045;
		holding += drain_edge * 0.108 - tire_track * 0.064;
		float lip = mix(0.75, 0.599, wet) + permeability * 0.10;
		float rim = clamp(0.010 + footprint * 0.26, 0.010, 0.074);
		float flatness = smoothstep(0.932, 0.992, slope);
		float snow_melt = 1.0 - weather_surface_state.y * 0.94;
		water = smoothstep(lip - rim, lip + rim, holding) * flatness
			* smoothstep(0.20, 0.78, wet) * (1.0 - permeability * 0.91) * snow_melt * pooling;
		float seepage = smoothstep(lip - 0.17, lip - 0.005, holding);
		film = pow(wet, 0.65) * clamp(0.57 + mottling * 0.22 + seepage * 0.20 - tire_track * 0.096,
			0.0, 1.0);
		film *= (1.0 - permeability * 0.26) * snow_melt;
		vec3 wet_stone = mix(vec3(0.26, 0.29, 0.32), vec3(0.48, 0.54, 0.60), permeability);
		color *= mix(vec3(1.0), wet_stone, film) * (1.0 - water * 0.20);
		roughness = mix(roughness, mix(0.366, 0.66, permeability) + (grit - 0.5) * 0.123, film);
		roughness = mix(roughness, 0.035 + grit * 0.025, smoothstep(0.0, 0.80, water));
	}
	return vec2(film, water);
}

// Ripple normals belong to real pools. Fade their spatial frequencies before
// they get smaller than a pixel, so they stay quiet on the road at speed.
vec2 ride_rain_ripple(vec2 at, float footprint, float time_phase) {
	vec2 cells = at * 2.45;
	vec2 cell = floor(cells);
	float seed = ride_weather_hash(cell);
	vec2 impact = mix(vec2(0.23), vec2(0.77),
		vec2(seed, ride_weather_hash(cell + vec2(29.0, 3.0))));
	vec2 radial = fract(cells) - impact;
	float distance_to_center = length(radial);
	float age = fract(time_phase * 1.63 + seed);
	float wave = distance_to_center - mix(0.013, 0.21, age);
	float envelope = smoothstep(0.03, 0.16, age) * (1.0 - smoothstep(0.32, 1.0, age));
	float band = sin(wave * 103.0) * (1.0 - smoothstep(0.008, 0.048, abs(wave)));
	float filtered = 1.0 - smoothstep(0.012, 0.048, footprint);
	return radial * (band * envelope * filtered / max(distance_to_center, 0.004));
}

float ride_field_corner(ivec2 cell) {
	// Integer corners give adjacent cells exactly the same edge samples.
	uint bits = uint(cell.x) * 0x8da6b343u ^ uint(cell.y) * 0xd8163841u;
	bits ^= bits >> 16u;
	bits *= 0x7feb352du;
	bits ^= bits >> 15u;
	bits *= 0x846ca68bu;
	bits ^= bits >> 16u;
	return float(bits >> 8u) / 16777216.0;
}

float ride_world_field(vec2 at) {
	ivec2 cell = ivec2(floor(at));
	vec2 blend = smoothstep(vec2(0.0), vec2(1.0), fract(at));
	float south = mix(ride_field_corner(cell), ride_field_corner(cell + ivec2(1, 0)), blend.x);
	float north = mix(ride_field_corner(cell + ivec2(0, 1)), ride_field_corner(cell + ivec2(1)), blend.x);
	return mix(south, north, blend.y);
}

// A shared world-space field carries banks across road and terrain meshes.
vec2 ride_snow_drift(vec2 at, float snow) {
	vec2 wind = mat2(vec2(0.89, 0.46), vec2(-0.46, 0.89)) * at;
	float banks = ride_world_field(wind * vec2(0.27, 0.41) + vec2(23.0, 17.0));
	float clumps = ride_world_field(wind * vec2(0.81, 1.12) + vec2(48.0, 19.0));
	float threshold = mix(0.71, 0.44, snow);
	float deposition = smoothstep(threshold - 0.19, threshold + 0.22, banks * 0.66 + clumps * 0.34);
	return vec2(deposition, clumps);
}

vec3 ride_snow_powder(float clumps) {
	return mix(vec3(0.46, 0.53, 0.57), vec3(0.67, 0.73, 0.77), clumps);
}

float ride_unpacked_snow(float snow, float deposition, float slope) {
	float holds_snow = mix(0.42, 1.0, smoothstep(0.25, 0.73, slope));
	return snow * holds_snow * (0.26 + deposition * 0.68);
}

// Returns diffuse film, standing water and snow. Shared by terrain and
// hardscape shaders. The road shader also accounts for traffic packing.
vec3 ride_ground_weather(vec2 at, float slope, float footprint, float mottling, float grit,
		float permeability, float drain_edge, float tire_track, inout vec3 color, inout float roughness) {
	vec2 wetness = ride_ground_wetness(at, slope, footprint, mottling, grit,
		permeability, drain_edge, tire_track, 1.0, color, roughness);
	float snow = weather_surface_state.y;
	if (snow <= 0.0001) {
		return vec3(wetness, 0.0);
	}
	vec2 drift = ride_snow_drift(at, snow);
	float cover = ride_unpacked_snow(snow, drift.x, slope)
		* clamp(0.71 + permeability * 0.30 + drain_edge * 0.08 - tire_track * 0.32, 0.0, 1.0);
	color = mix(color, ride_snow_powder(drift.y), cover);
	roughness = mix(roughness, 0.88, cover);
	return vec3(wetness, cover);
}

float ride_ground_coat(vec3 weather, float permeability, float grit) {
	return mix(weather.x * (0.26 + grit * 0.13) * (1.0 - permeability * 0.81),
		0.76, weather.y) * (1.0 - weather.z);
}

float ride_ground_coat_roughness(vec3 weather, float footprint, float grit) {
	float filtered = smoothstep(0.016, 0.31, footprint);
	return mix(0.50 - weather.x * 0.14 + filtered * 0.057,
		0.032 + grit * 0.018 + filtered * 0.015, smoothstep(0.0, 0.80, weather.y));
}

float ride_weather_relief(vec3 weather) {
	return (1.0 - weather.x * 0.23) * (1.0 - weather.y * 0.90) * (1.0 - weather.z * 0.83);
}
