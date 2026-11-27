shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

#include "res://assets/weather/ground_finish.gdshaderinc"
#include "res://assets/coast/harbor_ground.gdshaderinc"

uniform int surface_kind : hint_enum("Asphalt", "Shoulder") = 0;
uniform sampler2D asphalt_albedo : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D asphalt_normal : hint_normal, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D asphalt_roughness : repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D gravel_albedo : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D gravel_normal : hint_normal, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D gravel_roughness : hint_default_white, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D verge_albedo : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D verge_normal : hint_normal, repeat_enable, filter_linear_mipmap_anisotropic;

uniform vec4 asphalt_tint : source_color = vec4(1.0);
uniform vec4 shoulder_tint : source_color = vec4(1.0);
uniform float road_half_width_m : hint_range(1.0, 12.0, 0.01) = 3.65;
uniform float repair_density : hint_range(0.0, 1.0, 0.01) = 0.54;
uniform float pooling : hint_range(0.0, 1.0, 0.01) = 0.88;
uniform float rain_ripples : hint_range(0.0, 1.0, 0.01) = 0.68;
uniform float weather_rainfall : hint_range(0.0, 1.0) = 0.0;
uniform samplerCube cape_overcast : filter_linear_mipmap;
uniform samplerCube cape_night : filter_linear_mipmap;
uniform float evening = 0.0;
uniform float coast_sunlight = 1.0;
uniform vec3 reflection_origin;

group_uniforms Markings;
uniform bool edge_markings = false;
uniform int center_markings : hint_enum("None", "Dashed", "Double solid") = 0;
uniform vec4 edge_paint : source_color = vec4(0.79, 0.78, 0.73, 1.0);
uniform vec4 center_paint : source_color = vec4(0.78, 0.59, 0.28, 1.0);
uniform float marking_width_m : hint_range(0.05, 0.3, 0.005) = 0.105;
uniform float edge_inset_m : hint_range(0.06, 1.0, 0.01) = 0.18;
uniform float dash_length_m : hint_range(0.25, 12.0, 0.01) = 2.8;
uniform float dash_period_m : hint_range(0.5, 30.0, 0.01) = 8.0;
group_uniforms;

varying vec3 paving_position;

void vertex() {
	paving_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

float band_coverage(float distance_to_center, float half_width, float pixel_radius) {
	float radius = max(pixel_radius, 0.001);
	float front = clamp((half_width + radius - distance_to_center) / (2.0 * radius), 0.0, 1.0);
	float back = clamp((-half_width + radius - distance_to_center) / (2.0 * radius), 0.0, 1.0);
	return front - back;
}

vec3 utility_repair(vec2 road, float half_width, float disruption, float footprint) {
	float lane = step(0.0, road.x);
	float station = road.y + lane * 5.4;
	float row = floor(station / 11.8);
	vec2 seed = vec2(row + 47.0, lane + 19.0);
	float presence = ride_weather_hash(seed);
	float placement = ride_weather_hash(seed + vec2(0.0, 3.0));
	float length_seed = ride_weather_hash(seed + vec2(1.0, 11.0));
	float age = ride_weather_hash(seed + vec2(2.0, 23.0));
	vec2 center = vec2((lane * 2.0 - 1.0) * half_width * mix(0.32, 0.70, placement),
		mix(3.0, 8.8, age));
	vec2 dimensions = vec2(mix(0.38, 1.24, length_seed), mix(0.57, 1.93, placement));
	vec2 offset = vec2(road.x, station - row * 11.8) - center;
	float skew = (length_seed - 0.5) * 0.24;
	offset = mat2(vec2(1.0, skew), vec2(-skew, 1.0)) * offset;
	vec2 box = abs(offset) - dimensions;
	float cut = length(max(box, vec2(0.0))) + min(max(box.x, box.y), 0.0);
	cut += disruption;
	float edge_aa = clamp(footprint * 0.63, 0.010, 0.23);
	float active = (1.0 - step(repair_density, presence)) * (1.0 - smoothstep(0.43, 1.40, footprint));
	float fill = (1.0 - smoothstep(-edge_aa, edge_aa, cut)) * active;
	float seal = band_coverage(abs(cut - 0.010), mix(0.012, 0.022, age), edge_aa) * active;
	return vec3(fill, seal, age);
}

vec2 puddle_rings(vec2 position_xz, float seconds) {
	vec2 grid = position_xz * 2.3;
	vec2 slope = vec2(0.0);
	for (int corner = 0; corner < 4; corner++) {
		vec2 offset = vec2(float(corner % 2), float(corner / 2));
		float seed = ride_weather_hash(floor(grid) + offset);
		vec2 jitter = (fract(seed * vec2(13.7, 31.1)) - 0.5) * 0.44;
		vec2 radial = fract(grid) - offset - jitter;
		float radius = length(radial);
		float age = fract(seconds * (1.15 + 0.46 * seed) + seed);
		float trail = age * 0.72 - radius;
		float packet = smoothstep(-0.025, 0.025, trail) * (1.0 - smoothstep(0.035, 0.28, trail));
		slope += radial * (sin(trail * 71.0) * packet * (1.0 - age) / max(radius, 0.012));
	}
	return slope;
}

void fragment() {
	vec2 world_xz = paving_position.xz;
	vec3 geometric_normal = normalize(mat3(INV_VIEW_MATRIX) * NORMAL);
	float footprint = ride_ground_footprint(world_xz);
	float relief_fade = ride_ground_relief(footprint);
	vec2 road = vec2(UV2.x * road_half_width_m, UV2.y);
	vec2 road_pixel = max(fwidth(road) * 0.5, vec2(0.001));
	float across = clamp(UV2.x, -1.0, 1.0);
	float edge = smoothstep(0.66, 1.0, abs(across));
	float broad = ride_weather_noise(world_xz * 0.079);
	float mottling = ride_ground_noise(world_xz * 0.64 + vec2(8.0, 17.0), footprint * 0.64);
	float grit = ride_ground_noise(world_xz * 9.7, footprint * 9.7);
	float track = 0.0;
	float fill = 0.0;
	float verge = 0.0;
	float dry_roughness;
	vec3 color;
	vec2 stone_slope = vec2(0.0);

	if (surface_kind == 0) {
		mat2 rotation = mat2(vec2(0.781, 0.6245), vec2(-0.6245, 0.781));
		vec2 base_uv = world_xz * 0.34 + vec2(0.27, 0.61);
		vec2 grit_uv = rotation * world_xz * 0.97 + vec2(0.31, 0.18);
		vec2 clean_uv = grit_uv + vec2(0.196, 0.37);
		float coarse_mix = mix(0.43, 0.64, mottling);
		float base_valid = ride_asphalt_scan_weight(base_uv.x);
		float grit_valid = ride_asphalt_scan_weight(grit_uv.x);
		vec3 weights = vec3(coarse_mix * base_valid, (1.0 - coarse_mix) * grit_valid,
			(1.0 - base_valid) * (1.0 - grit_valid));
		weights /= dot(weights, vec3(1.0));
		vec3 base_scan = texture(asphalt_albedo, base_uv).rgb;
		vec3 grit_scan = texture(asphalt_albedo, grit_uv).rgb;
		vec2 scan_dx = dFdx(clean_uv);
		vec2 scan_dy = dFdy(clean_uv);
		color = base_scan * weights.x + grit_scan * weights.y;
		if (weights.z > 0.0) {
			color += textureGrad(asphalt_albedo, clean_uv, scan_dx, scan_dy).rgb * weights.z;
		}
		color = mix(color, vec3(0.109, 0.108, 0.104), 0.12) * asphalt_tint.rgb;
		color *= 0.68 + broad * 0.22 + mottling * 0.15;
		if (relief_fade > 0.0) {
			stone_slope = ride_ground_scan_normal(asphalt_normal, base_uv) * weights.x
				+ transpose(rotation) * ride_ground_scan_normal(asphalt_normal, grit_uv) * weights.y;
			if (weights.z > 0.0) {
				vec2 alternate = textureGrad(asphalt_normal, clean_uv, scan_dx, scan_dy).rg * 2.0 - 1.0;
				stone_slope += transpose(rotation) * (alternate * vec2(1.0, -1.0)) * weights.z;
			}
			stone_slope *= 0.52;
		}
		dry_roughness = mix(0.72, 0.88, texture(asphalt_roughness, base_uv).r);

		float track_distance = abs(abs(abs(across) - 0.50 + (broad - 0.5) * 0.045) - 0.205);
		track = (1.0 - smoothstep(0.032, 0.129, track_distance)) * mix(0.56, 1.0, mottling);
		float fracture = ride_ground_noise(world_xz * 2.5 + vec2(11.0, 38.0), footprint * 2.5);
		float chip = (grit - 0.5) * 0.041 + (fracture - 0.5) * 0.21 + (mottling - 0.5) * 0.079;
		vec3 repair = utility_repair(road, road_half_width_m, chip, max(road_pixel.x, road_pixel.y) * 2.0);
		fill = repair.x;
		vec3 infill = color * mix(vec3(0.51, 0.56, 0.62), vec3(0.89, 0.88, 0.84), repair.z);
		color = mix(color, infill, fill * (0.82 + 0.18 * grit));
		float join_position = 0.16 + 0.052 * sin(road.y * 0.71) + chip * 0.58;
		float seam = band_coverage(abs(road.x - join_position), 0.010 + 0.006 * grit, road_pixel.x)
			* smoothstep(0.34, 0.72, mottling);
		color *= 1.0 - repair.y * (0.23 + grit * 0.19) - seam * 0.31;
		color *= 1.0 - track * (0.070 + mottling * 0.090);
		float facet = smoothstep(0.77, 0.98, ride_weather_hash(floor(world_xz * 115.0)))
			* (1.0 - smoothstep(0.002, 0.009, footprint));
		dry_roughness -= track * 0.050 + facet * 0.21 + fill * (0.047 - repair.z * 0.032);

		float frayed = ride_frayed_edge(abs(across), mottling, grit);
		if (frayed > 0.001) {
			vec3 roadside_stone = texture(gravel_albedo, world_xz * 0.68).rgb * vec3(0.95, 0.86, 0.74);
			color = mix(color, roadside_stone, frayed * (0.25 + 0.27 * mottling));
			dry_roughness = mix(dry_roughness, 0.94, frayed * 0.48);
		}

		if (edge_markings || center_markings != 0) {
			float chip_offset = (grit - 0.5) * 0.013;
			float half_line = marking_width_m * 0.5;
			float edge_distance = abs(road_half_width_m - edge_inset_m - abs(road.x) + chip_offset);
			float edge_line = edge_markings ? band_coverage(edge_distance, half_line, road_pixel.x) : 0.0;
			float center_line = 0.0;
			if (center_markings == 1) {
				float period = max(dash_period_m, 0.5);
				float dash_width = min(dash_length_m, period);
				float station = abs(mod(road.y, period) - period * 0.5);
				float dash = band_coverage(station, dash_width * 0.5, road_pixel.y);
				dash = mix(dash, dash_width / period, smoothstep(period * 0.18, period * 0.49, road_pixel.y));
				center_line = band_coverage(abs(road.x + chip_offset), half_line, road_pixel.x) * dash;
			} else if (center_markings == 2) {
				float offset = half_line + 0.071;
				center_line = band_coverage(abs(road.x + chip_offset - offset), half_line, road_pixel.x)
					+ band_coverage(abs(road.x + chip_offset + offset), half_line, road_pixel.x);
			}
			float worn = ride_paint_coverage(world_xz, footprint, mottling, grit);
			worn *= 1.0 - repair.y * 0.20;
			color = mix(color, center_paint.rgb * (0.80 + grit * 0.27), center_line * worn);
			color = mix(color, edge_paint.rgb * (0.80 + grit * 0.27), edge_line * worn);
			dry_roughness = mix(dry_roughness, 0.75, max(edge_line, center_line) * worn);
		}
	} else {
		float shoulder_across = clamp(UV2.x, 0.0, 1.0);
		vec3 turf = texture(verge_albedo, world_xz * 0.19).rgb * ride_scrub_tint(world_xz);
		turf = harbor_meadow(verge_albedo, world_xz, turf, harbor_ground_weight(world_xz));
		verge = smoothstep(0.21, 0.97, shoulder_across + (mottling - 0.5) * 0.43 + (grit - 0.5) * 0.13);
		verge = mix(verge, 1.0, smoothstep(0.85, 1.0, shoulder_across));
		vec2 stone_uv = world_xz * 0.68;
		vec3 gravel = texture(gravel_albedo, stone_uv).rgb * shoulder_tint.rgb;
		gravel *= mix(vec3(0.91, 0.83, 0.72), vec3(1.07, 0.97, 0.84), broad);
		color = mix(gravel, turf, verge);
		if (relief_fade > 0.0) {
			stone_slope = mix(ride_ground_scan_normal(gravel_normal, stone_uv) * 0.58,
				ride_ground_scan_normal(verge_normal, world_xz * 0.19) * 0.42, verge);
		}
		dry_roughness = mix(0.82 + texture(gravel_roughness, stone_uv).r * 0.14, 0.95, verge);
		edge = 1.0 - smoothstep(0.0, 0.55, shoulder_across);
	}

	float snow = clamp(weather_surface_state.y, 0.0, 1.0);
	float roughness = dry_roughness;
	float permeability = surface_kind == 0 ? mix(0.035, 0.13, fill) : mix(0.68, 0.93, verge);
	vec2 wetness = ride_ground_wetness(world_xz, geometric_normal.y, footprint, mottling, grit,
		permeability, edge, track, pooling, color, roughness);
	float film = wetness.x;
	float water = wetness.y;
	vec2 water_slope = vec2(0.0);
	if (weather_rainfall > 0.05 && water > 0.15 && footprint < 0.048 && rain_ripples > 0.0) {
		water_slope = puddle_rings(world_xz, TIME)
			* ((1.0 - smoothstep(0.012, 0.048, footprint)) * water * rain_ripples * weather_rainfall * 0.095);
	}

	float cover = snow * smoothstep(0.61, 0.96, geometric_normal.y);
	cover *= surface_kind == 0 ? clamp(0.23 + mottling * 0.61 + edge * 0.21 - track * 0.33, 0.0, 1.0)
		: clamp(0.53 + verge * 0.23 + mottling * 0.24, 0.0, 1.0);
	color = mix(color, mix(vec3(0.55, 0.63, 0.69), vec3(0.78, 0.84, 0.89), grit), cover);
	roughness = mix(roughness, 0.86, cover);

	vec2 detail = stone_slope * (1.0 - film * 0.28) * (1.0 - water * 0.93)
		* (1.0 - cover * 0.83) * relief_fade + water_slope;
	NORMAL = normalize(mat3(VIEW_MATRIX) * ride_ground_normal(geometric_normal, detail));
	RADIANCE = vec4(0.0);
	vec3 offset = paving_position - reflection_origin;
	if (surface_kind == 0 && water > 0.015 && dot(offset.xz, offset.xz) < 83.0 * 83.0) {
		float local_weight = 1.0 - smoothstep(44.0, 83.0, length(offset.xz));
		vec3 ray = mat3(INV_VIEW_MATRIX) * reflect(-VIEW, NORMAL);
		vec3 direction = normalize(ray * 52.0 + offset);
		float lod = 0.65 + 2.0 * (1.0 - water);
		vec3 reflected = vec3(0.0);
		if (evening < 1.0) {
			reflected += textureLod(cape_overcast, direction, lod).rgb * (1.0 - evening);
		}
		if (evening > 0.0) {
			reflected += textureLod(cape_night, direction, lod).rgb * evening;
		}
		float sky_weight = evening * smoothstep(0.10, 0.48, ray.y);
		RADIANCE = vec4(reflected, local_weight * smoothstep(0.015, 0.65, water) * (1.0 - cover) * (1.0 - sky_weight));
	}
	float cloud = ride_weather_noise((world_xz + TIME * vec2(1.34, 0.57)) * 0.012);
	ALBEDO = max(color, vec3(0.0)) * mix(1.0, mix(0.78, 1.06, smoothstep(0.2, 0.8, cloud)), coast_sunlight);
	ROUGHNESS = clamp(roughness, 0.03, 0.98);
	SPECULAR = mix(0.43 - film * 0.055, 0.50, smoothstep(0.0, 0.80, water) * (1.0 - cover));
	vec3 condition = vec3(film, water, cover);
	CLEARCOAT = ride_ground_coat(condition, permeability, grit);
	CLEARCOAT_ROUGHNESS = ride_ground_coat_roughness(condition, footprint, grit);
}
