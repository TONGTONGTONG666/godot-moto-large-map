shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

uniform float coast_sunlight = 1.0;
#include "res://assets/weather/ground_finish.gdshaderinc"
#include "res://assets/coast/redbay_sand.gdshaderinc"

uniform int surface_kind : hint_enum("Asphalt", "Gravel", "Concrete", "Verge", "Paint") = 0;
uniform vec4 base_color : source_color = vec4(1.0);
uniform sampler2D base_map : source_color, hint_default_white, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D normal_map : hint_normal, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D roughness_map : hint_default_white, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D verge_map : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D gravel_map : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform vec3 uv_scale = vec3(0.27);
uniform vec3 uv_offset = vec3(0.0);
uniform bool use_source_color = true;
uniform bool use_asphalt_scan = true;
uniform float base_roughness = 0.89;
uniform float normal_strength = 0.42;
uniform float base_specular = 0.40;
uniform vec4 roughness_channel = vec4(1.0, 0.0, 0.0, 0.0);
uniform float weather_rainfall : hint_range(0.0, 1.0) = 0.0;

// x selects planar (0), legacy atlas (1), metres/4 in UV (2), or road UV2 (3).
// y is the width in UV for mode 2 and the road half width in metres for mode 3.
instance uniform vec2 ride_road_layout = vec2(0.0);
instance uniform vec2 practice_circle_center = vec2(0.0);
varying vec3 ride_surface_world;

void vertex() {
	ride_surface_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

float ride_road_snow(vec2 at, float slope, float edge, float packed, float soft_shoulder,
		inout vec3 color, inout float roughness) {
	float snow = weather_surface_state.y;
	if (snow <= 0.0001) {
		return 0.0;
	}
	vec2 drift = ride_snow_drift(at, snow);
	float verge = smoothstep(0.70, 1.03, edge + (drift.y - 0.5) * 0.23);
	float cover = 0.21 + drift.x * 0.37;
	if (surface_kind == 1) {
		cover = 0.16 + drift.x * 0.37;
	} else if (surface_kind == 3) {
		cover = 0.38 + drift.x * 0.48;
	} else if (surface_kind == 4) {
		cover = 0.09 + drift.x * 0.19;
	}
	float compacted = packed * mix(0.62, 1.0, drift.y);
	cover *= 1.0 - compacted * 0.48;
	if (surface_kind <= 2) {
		cover = mix(cover, 0.42 + drift.x * 0.39, verge);
	}
	cover *= snow * mix(0.58, 1.0, smoothstep(0.28, 0.75, slope));
	cover = mix(cover, ride_unpacked_snow(snow, drift.x, slope), soft_shoulder);
	vec3 powder = ride_snow_powder(drift.y);
	vec3 packed_snow = powder * vec3(0.75, 0.78, 0.80);
	color = mix(color, mix(powder, packed_snow, compacted * (1.0 - verge)), cover);
	roughness = mix(roughness, mix(0.90, 0.74, compacted), cover);
	return cover;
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
	vec2 at = ride_surface_world.xz;
	vec3 normal = normalize(mat3(INV_VIEW_MATRIX) * NORMAL);
	float footprint = ride_ground_footprint(at);
	float broad = ride_ground_noise(at * 0.052, footprint * 0.052);
	float mottling = ride_ground_noise(at * 0.51 + vec2(18.0, 7.0), footprint * 0.51);
	float grit = ride_ground_noise(at * 6.9, footprint * 6.9);
	vec2 uv = at * uv_scale.xz + uv_offset.xz;
	vec2 metres = mat2(vec2(0.932, 0.362), vec2(-0.362, 0.932)) * at;
	float edge = 0.0;
	float turf = 0.0;
	float track = 0.0;
	float packed = 0.37;
	float drainage = 0.0;
	float layout = ride_road_layout.x;
	if (layout == 1.0) {
		float shoulder = 1.0 - step(0.125, UV.x);
		edge = shoulder * clamp(1.0 - UV.x * 8.0, 0.0, 1.0);
		float lane = fract(UV.x * 8.0);
		track = (1.0 - smoothstep(0.038, 0.15, abs(abs(lane - 0.5) - 0.21))) * (1.0 - shoulder);
		packed = (1.0 - smoothstep(0.16, 0.47, abs(lane - 0.5))) * (1.0 - shoulder);
	} else if (layout == 2.0 || (layout == 3.0 && abs(UV2.x) <= 1.01)) {
		float axis = layout == 2.0 ? UV.x / max(ride_road_layout.y, 0.01) * 2.0 - 1.0 : UV2.x;
		metres = layout == 2.0 ? UV * 4.0 : vec2(axis * ride_road_layout.y, UV2.y);
		edge = abs(axis);
		track = 1.0 - smoothstep(0.035, 0.145, abs(abs(abs(axis) - 0.50) - 0.19));
		packed = 1.0 - smoothstep(0.11, 0.42, abs(edge - 0.48));
	} else {
		// Uncharted junctions and older regional chunks have planar UVs.
		track = smoothstep(0.56, 0.84, mottling) * 0.43;
	}
	track *= 0.62 + mottling * 0.38;
	drainage = smoothstep(0.54, 0.99, edge);
	float fringe = ride_frayed_edge(edge, mottling, grit);
	float soft_shoulder = 0.0;
	float relief_fade = ride_ground_relief(footprint);
	vec2 relief = vec2(0.0);
	vec3 color;
	float roughness = base_roughness;
	float permeability = 0.03;

	if (surface_kind == 0) {
		vec3 scan = use_asphalt_scan ? ride_asphalt_scan(base_map, uv, footprint) : texture(base_map, uv).rgb;
		color = scan * base_color.rgb * (0.90 + broad * 0.13 + mottling * 0.15);
		vec2 repair = ride_repair_mask(metres, mottling, grit, footprint);
		float traffic_polish = track * (0.078 + broad * 0.065);
		float gutter_dust = drainage * smoothstep(0.39, 0.91, mottling) * 0.17;
		color = mix(color, color * vec3(1.12, 0.99, 0.83), gutter_dust);
		color *= 1.0 - repair.x * (0.17 + mottling * 0.16) - repair.y * 0.31 - traffic_polish;
		float scanned_roughness = dot(texture(roughness_map, uv), roughness_channel);
		float facet = smoothstep(0.77, 0.98, ride_weather_hash(floor(at * 115.0)))
			* (1.0 - smoothstep(0.002, 0.009, footprint));
		roughness = clamp(roughness * (0.78 + scanned_roughness * 0.19)
			- repair.x * 0.047 - track * 0.055, 0.58, 0.95) - facet * 0.21;
		if (practice_circle_center.x != 0.0) {
			vec2 arc = at - practice_circle_center;
			float turn = atan(arc.y, arc.x);
			float radius = length(arc);
			float smear = 0.18 + min(footprint * 0.45, 0.25);
			float inner = 1.0 - smoothstep(0.08, smear, abs(radius - 12.46 - sin(turn * 2.0) * 1.32));
			float outer = 1.0 - smoothstep(0.12, smear + 0.14,
				abs(radius - 17.19 - cos(turn * 3.0 + 0.8) * 1.01));
			float streak = 1.0 - smoothstep(0.06, smear,
				abs(arc.y + 0.79 + sin(arc.x * 0.11) * 0.23));
			streak *= smoothstep(-71.0, -55.0, arc.x) * (1.0 - smoothstep(-29.0, -18.0, arc.x));
			float rubber = max(inner * (0.31 + 0.39 * cos(turn * 2.0 + 0.64) + 0.27),
				max(outer * (0.46 + 0.39 * sin(turn - 0.91)), streak * 0.51));
			rubber *= (0.61 + 0.39 * mottling) * (1.0 - smoothstep(0.35, 0.92, footprint));
			color *= 1.0 - rubber * 0.33;
			roughness -= rubber * 0.10;
			packed = max(packed, rubber * 0.84);
		}
		if (fringe > 0.001) {
			vec3 stones = texture(gravel_map, at * 0.68).rgb * vec3(0.83, 0.74, 0.63);
			color = mix(color, stones, fringe * (0.37 + grit * 0.33));
			roughness = mix(roughness, 0.93, fringe * 0.56);
		}
		if (layout == 1.0 && edge > 0.001) {
			turf = smoothstep(0.77, 1.01, edge + (mottling - 0.5) * 0.16);
			vec3 verge = texture(verge_map, at * 0.18).rgb * ride_scrub_tint(at);
			color = mix(color, verge, turf * (0.48 + grit * 0.39));
		}
		permeability += fringe * 0.29 + turf * 0.50;
	} else if (surface_kind == 1 || surface_kind == 3) {
		vec3 soil = texture(base_map, uv).rgb * base_color.rgb;
		color = soil * (0.82 + broad * 0.20 + mottling * 0.15);
		roughness = clamp(roughness * (0.84 + dot(texture(roughness_map, uv), roughness_channel) * 0.14)
			+ (grit - 0.5) * 0.09, 0.75, 0.98);
		if (surface_kind == 1) {
			soft_shoulder = smoothstep(0.83, 1.0, edge + (mottling - 0.5) * 0.06);
			turf = max(fringe * (0.30 + grit * 0.38), soft_shoulder * 0.81);
			if (turf > 0.001) {
				vec3 verge = texture(verge_map, at * 0.19).rgb * ride_scrub_tint(at);
				color = mix(color, verge, turf);
			}
			float sand_cover = ride_redbay_dunes(at);
			if (sand_cover > 0.0) {
				vec3 sand = ride_dune_sand(at, grit, footprint);
				float compaction = packed * (0.72 + mottling * 0.28);
				float sand_shoulder = smoothstep(0.55, 1.02, edge + (mottling - 0.5) * 0.17);
				vec3 track_sand = sand * (0.86 + sand_shoulder * 0.11 - compaction * 0.10 - track * 0.067);
				color = mix(color, track_sand, sand_cover * 0.97);
			}
		}
		permeability = surface_kind == 1 ? mix(0.79, 0.92, soft_shoulder) : 0.96;
		track *= surface_kind == 1 ? 0.42 : 0.0;
	} else if (surface_kind == 2) {
		vec3 mineral = texture(base_map, uv).rgb;
		float dust = dot(mineral, vec3(0.21, 0.72, 0.07));
		// Regional sidewalks use the scan's grain with their own concrete tint.
		bool sidewalk = layout == 3.0;
		color = base_color.rgb * (use_source_color && !sidewalk ? mineral : vec3(0.72 + dust * 0.65));
		color *= 0.87 + broad * 0.15 + mottling * 0.10;
		float station = (layout >= 2.0 ? metres.y : at.y) * 0.43;
		float gap = abs(fract(station) - 0.5);
		float joint = (1.0 - smoothstep(0.004, 0.013 + fwidth(station), gap))
			* (1.0 - smoothstep(0.05, 0.22, footprint));
		float roadside = layout >= 2.0 ? smoothstep(0.50, 0.98, edge) : 0.4;
		color *= 1.0 - joint * 0.24 - roadside * (0.052 + smoothstep(0.44, 0.81, mottling) * 0.21);
		if (sidewalk) {
			float curb = 1.0 - smoothstep(0.021, 0.068, edge);
			float seal = 1.0 - smoothstep(0.004, 0.021 + fwidth(edge), abs(edge - 0.075));
			float runoff = roadside * smoothstep(0.39, 0.76, mottling);
			color *= 0.91 + curb * 0.19 - seal * (0.16 + mottling * 0.13) - runoff * 0.093;
		}
		roughness = clamp(roughness * (0.83 + dust * 0.14 + mottling * 0.07), 0.63, 0.97);
		permeability = 0.44;
		track = 0.0;
	} else {
		float opaque = ride_paint_coverage(at, footprint, mottling, grit);
		vec3 substrate = ride_asphalt_scan(base_map, uv, footprint) * 0.80;
		color = mix(substrate, base_color.rgb * (0.77 + grit * 0.18), opaque);
		roughness = mix(0.86, 0.74, opaque);
		permeability = mix(0.09, 0.38, opaque);
		track = 0.35;
	}
	if (surface_kind != 4 && relief_fade > 0.0) {
		vec2 normal_uv = uv;
		if (surface_kind == 0 && use_asphalt_scan) {
			normal_uv.x += 0.20 * (1.0 - ride_asphalt_scan_weight(uv.x));
		}
		relief = ride_ground_scan_normal(normal_map, normal_uv) * normal_strength
			* (1.0 - turf * 0.76);
	}

	vec2 wetness = ride_ground_wetness(at, normal.y, footprint, mottling, grit, permeability,
		max(fringe, drainage * 0.69), track, 1.0, color, roughness);
	float snow_cover = ride_road_snow(at, normal.y, edge, packed, soft_shoulder, color, roughness);
	vec3 weather = vec3(wetness, snow_cover);
	relief *= ride_weather_relief(weather);
	relief += vec2(grit - 0.5, mottling - 0.5) * weather.y * 0.034;
	if (weather_rainfall > 0.05 && weather.y > 0.15 && footprint < 0.048) {
		relief += puddle_rings(at, TIME)
			* ((1.0 - smoothstep(0.012, 0.048, footprint)) * weather.y * weather_rainfall * 0.087);
	}
	NORMAL = normalize(mat3(VIEW_MATRIX) * ride_ground_normal(normal, relief * relief_fade));
	float cloud = ride_weather_noise((at + TIME * vec2(1.34, 0.57)) * 0.012);
	ALBEDO = color * mix(1.0, mix(0.78, 1.06, smoothstep(0.2, 0.8, cloud)), coast_sunlight);
	ROUGHNESS = roughness;
	SPECULAR = mix(mix(base_specular, 0.39, weather.x * 0.66), 0.50,
		smoothstep(0.0, 0.80, weather.y) * (1.0 - snow_cover));
	CLEARCOAT = ride_ground_coat(weather, permeability, grit);
	CLEARCOAT_ROUGHNESS = ride_ground_coat_roughness(weather, footprint, grit);
}
